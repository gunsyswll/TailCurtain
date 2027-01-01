import Carbon
import Cocoa
import IOKit
import SystemConfiguration

// Parts that exist because someone tried to get past the curtain.

/// What the input filter needs. The filter runs on its own thread, so a busy main thread cannot make macOS
/// time the filter out and let desk input through (measured: half the keys got past a 3 s stall).
final class Gate {
    struct State {
        var paused = false, prompting = false, codeOpen = false, learn = false
        var blocked = 0, passedBots = 0
        var lastDeskInput = Date.distantPast
        var learned = Set<String>()
        var tap: CFMachPort?, gestures: CFMachPort?
        var listener: CFMachPort?            // in place of the two while the Mac is locked
        var away = false                     // it is, and they are off
        var helpers = Set<String>()          // lowercased names and bundle IDs
        var helperPID: [Int64: Bool] = [:]
    }
    private var state = State()
    private let lock = NSLock()
    func with<T>(_ f: (inout State) -> T) -> T { lock.lock(); defer { lock.unlock() }; return f(&state) }

    /// Apps that turn a touch on this Mac's trackpad into events of their own (MiddleClick reads the trackpad
    /// directly). Those events carry the app's process ID, like automation, but they are the desk.
    func isHelper(_ pid: Int64) -> Bool {
        if let known = with({ $0.helperPID[pid] }) { return known }
        let app = NSRunningApplication(processIdentifier: pid_t(truncatingIfNeeded: pid))
        let names = [app?.bundleIdentifier, app?.localizedName].compactMap { $0?.lowercased() }
        return with { s in
            if s.helperPID.count > 500 { s.helperPID = [:] }
            let yes = names.contains { s.helpers.contains($0) }
            s.helperPID[pid] = yes
            return yes
        }
    }
}

/// The filter's own run loop.
let filterLoop: CFRunLoop = {
    var loop: CFRunLoop?
    let ready = DispatchSemaphore(value: 0)
    let t = Thread {
        loop = CFRunLoopGetCurrent()
        // an empty run loop returns at once: keep it alive with a timer that never fires
        CFRunLoopAddTimer(loop, CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, 0, 0, 0) { _ in }, .commonModes)
        ready.signal()
        while true { CFRunLoopRun() }
    }
    t.name = "input filter"
    t.qualityOfService = .userInteractive
    t.start()
    ready.wait()
    return loop!
}()

/// Is another app's active HID-level filter in front of ours? The newest tap sees events first, and an app in
/// front could swallow desk input and send it again under its own name.
func filterAhead() -> pid_t? {
    var n: UInt32 = 0
    guard CGGetEventTapList(0, nil, &n) == .success, n > 0 else { return nil }
    var taps = [CGEventTapInformation](repeating: .init(), count: Int(n))
    guard CGGetEventTapList(n, &taps, &n) == .success else { return nil }
    for t in taps.prefix(Int(n)) where t.tapPoint == .cghidEventTap && t.enabled && t.options == .defaultTap {
        if t.tappingProcess != getpid() { return t.tappingProcess }
        if t.eventsOfInterest & (1 << CGEventType.keyDown.rawValue) != 0 { return nil }   // ours (not the gesture one)
    }
    return nil
}

/// The Touch ID button is the power button. macOS counts its press as a key, but no keyboard here reports it. After it has woken the Mac, macOS gives
/// "smc.sysState.Wake(0x70070000) pwrbtn SMC.OutboxNotEmpty" as the reason. Nobody can press it remotely.
enum PowerButton {
    private static let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))

    /// When it woke the Mac, if that was in the last 10 seconds.
    static func woke(now: Date, wake: Date? = lastWake(), reason: () -> String? = wakeReason) -> Date? {
        guard let wake, abs(now.timeIntervalSince(wake)) < 10, (reason() ?? "").split(separator: " ").contains("pwrbtn") else { return nil }
        return wake
    }
    static func lastWake() -> Date? {
        var t = timeval(), size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.waketime", &t, &size, nil, 0) == 0, t.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1e6)
    }
    static func wakeReason() -> String? {
        IORegistryEntryCreateCFProperty(root, "Wake Reason" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }
}

/// While a password field has the focus macOS hides keys from every event tap, so the filter cannot drop
/// them. The keyboard's driver still says how long ago a physical key was pressed; injected keys do not count.
enum DeskKeyboards {
    private static var services: [io_service_t] = []
    private static var listed = Date.distantPast

    static func list() {
        services.forEach { IOObjectRelease($0) }
        services = []; listed = Date()
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &it) == KERN_SUCCESS else { return }
        while case let s = IOIteratorNext(it), s != 0 {
            let pairs = IORegistryEntryCreateCFProperty(s, "DeviceUsagePairs" as CFString, nil, 0)?.takeRetainedValue() as? [[String: Int]] ?? []
            if pairs.contains(where: { $0["DeviceUsagePage"] == 1 && [6, 7].contains($0["DeviceUsage"] ?? 0) }) { services.append(s) } else { IOObjectRelease(s) }
        }
        IOObjectRelease(it)
    }

    /// Seconds since a key was last pressed on any physical keyboard. nil = no keyboard tells.
    static func idle() -> TimeInterval? {
        if Date().timeIntervalSince(listed) > 3 { list() }
        return services.compactMap { s -> TimeInterval? in
            let d = IORegistryEntryCreateCFProperty(s, "DebugState" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            return (d?["LastReportTime"] as? NSNumber).map { $0.doubleValue / 1e9 }
        }.min()
    }
}

/// Name of the app that has secure input on.
func secureInputHolder() -> String {
    let pid = (CGSessionCopyCurrentDictionary() as? [String: Any])?["kCGSSessionSecureInputPID"] as? Int32 ?? 0
    return NSRunningApplication(processIdentifier: pid)?.localizedName ?? "An app"
}

let computerName: String = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"   // Host.current() can block for seconds

/// Run a command without handing it TailCurtain's own permissions: a child normally counts as part of the app
/// that started it, Accessibility grant included. No shell.
func runCommand(_ path: String, _ args: [String]) -> Int32 {
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var defaults = sigset_t()
    sigemptyset(&defaults)
    for s in [SIGTERM, SIGUSR1, SIGUSR2] { sigaddset(&defaults, s) }     // ignored here, must not be in the child
    posix_spawnattr_setsigdefault(&attr, &defaults)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT))
    var files: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&files)
    defer { posix_spawn_file_actions_destroy(&files) }
    posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addinherit_np(&files, 1)
    posix_spawn_file_actions_addinherit_np(&files, 2)
    typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim"),
          unsafeBitCast(f, to: Disclaim.self)(&attr, 1) == 0 else { log("command not run: cannot drop permissions"); return ENOTSUP }
    var argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    var pid: pid_t = 0
    let rc = posix_spawn(&pid, path, &files, &attr, &argv, environ)
    if rc == 0 { let child = pid; DispatchQueue.global().async { var s: Int32 = 0; waitpid(child, &s, 0) } }
    return rc
}
