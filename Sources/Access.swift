import Cocoa

// The one permission TailCurtain needs, the one `AXIsProcessTrusted` is about. Only the user can give it.
// What the app can do is take every other step away: be in the list already, clear an entry left by an
// older build, and open the right page.

/// Apple keeps renaming it; the page in System Settings is the same.
let accessName: String = {
    if #available(macOS 27.3, *) { return "System & App Protection Override" }
    if #available(macOS 27.0, *) { return "Device Control and Data Access" }
    return "Accessibility"
}()
/// Since macOS 27.3 it can be given for single apps only, and an app is added with the + button.
let choosesApps: Bool = { if #available(macOS 27.3, *) { return true } else { return false } }()

/// Allowed for every app. Since macOS 27.3 `AXIsProcessTrusted` is true as soon as one single app is
/// allowed, so ask about all of them. Older systems do not have the two names, so look them up.
func accessGranted() -> Bool {
    guard AXIsProcessTrusted() else { return false }
    func name(_ symbol: String) -> CFString? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbol)?.assumingMemoryBound(to: CFString.self).pointee   // -2: RTLD_DEFAULT
    }
    guard choosesApps, let target = name("kAXTrustedCheckOptionTargetBundleIdentifier"),
          let allApps = name("kAXTrustedCheckTargetAllApplications") else { return true }
    return AXIsProcessTrustedWithOptions([target: allApps] as CFDictionary)
}

/// Gets TailCurtain ready in the list, then calls `open` on the main thread to show the page.
func prepareAccess(then open: @escaping () -> Void) {
    func run(_ path: String, _ arguments: [String]) -> Int32? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        return p.terminationStatus
    }
    DispatchQueue.global(qos: .userInitiated).async {
        // An entry for an older build looks switched on and does nothing. Forget it, so there is a fresh one.
        // Never without the bundle identifier: that would reset every app on this Mac.
        if !accessGranted(), let id = Bundle.main.bundleIdentifier, id.hasPrefix("local.tailcurtain"), let me = Bundle.main.executablePath {
            let cleared = run("/usr/bin/tccutil", ["reset", "Accessibility", id])
            // macOS answers a process that has asked before from memory and does not list it again: a new one asks
            let asked = run(me, [askArgument])
            log("permission: old entry cleared (\(cleared ?? -1)), asked again (\(asked ?? -1))")
        }
        DispatchQueue.main.async(execute: open)
    }
}
private let askArgument = "--ask-for-access"

/// The short-lived second process: asks, which puts TailCurtain in the list, and ends.
func askForAccessAndExit() {
    guard CommandLine.arguments.dropFirst().first == askArgument else { return }
    if #available(macOS 27.0, *), !choosesApps {
        _ = AXIsProcessTrusted()     // asking is enough to be listed, without another dialog
    } else {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    exit(0)
}
