// TailCurtain — `vlock -a` for the Mac desktop: an always-on privacy curtain for a Mac that
// works as a server.
//
// The display is blacked out and desk keyboard/trackpad input is dropped all the time, so a
// passer-by sees a black screen and nothing they press does anything. Remote and automation input
// keeps working: remote-desktop apps inject with sourceStateID 0, local bots such as
// agent-desktop --headed carry stateID 1 plus their own pid. Only stateID 1 with pid 0 counts as
// the desk. The remote view stays normal: gamma is applied after the framebuffer that screen
// capture reads (measured 2026-12-30 through TailRemote).
//
// Desk use: any key or trackpad touch opens the system Touch ID prompt over a black cover;
// success pauses the curtain without locking. With an authenticator app set up, its 6-digit code does
// the same (Authenticator.swift). ⌃⌥⌘L locks the Mac and pauses (password fallback).
// The curtain returns after `pause_idle` seconds without desk input.
//
// Options (menu → Settings…, or ~/.config/tailcurtain/config), borrowed from vlock(1):
//   block_system_shortcuts  vlock -s: catch input at the HID level, before WindowServer acts on
//                           system shortcuts (screenshots, Force Quit, Spotlight, Mission Control)
//   desk_alerts             run notify_command when someone at the desk wakes the curtain
//   cover_message           VLOCK_MESSAGE: text shown on the cover when the desk is touched
//   touch_id                the Touch ID prompt (off: the desk only sees the cover message)
//
// Fails open: gamma tables and event taps belong to this process, so if it exits or crashes
// macOS restores the display and input on its own. It never blacks out without a live input tap.
// The exception is the backlight of the built-in screen: see Backlight.swift.
//
// Derived from acamarata/curtain (MIT, © Aric Camarata, commit 0b2295f): the gamma-zero blackout
// and the event-source input filter; see NOTICE.

import Carbon
import Cocoa
import Darwin
import LocalAuthentication
import LocalAuthenticationEmbeddedUI

let appVersion = "1.1.12"   // the build scripts read it from here
let env = ProcessInfo.processInfo.environment
let home = NSHomeDirectory() as NSString
let stateFile = home.appendingPathComponent(".cache/tailcurtain.state")
let logFile = home.appendingPathComponent("Library/Logs/TailCurtain/tailcurtain.log")
let configFile = home.appendingPathComponent(".config/tailcurtain/config")
// Test hooks, only in builds with -D TEST_HOOKS: in a release build TC_NO_LOCK would turn ⌃⌥⌘L into an unlock
// without a password.
#if TEST_HOOKS
let noLock = env["TC_NO_LOCK"] == "1"          // the combo pauses without locking
let testHooks = env["TC_TEST_HOOKS"] == "1"    // SIGUSR1 = desk wake, SIGUSR2 = desk wake + failed Touch ID
#else
let noLock = false, testHooks = false
#endif

func log(_ s: String) {
    let ts = ISO8601DateFormatter().string(from: Date())
    FileHandle.standardError.write("\(ts) tailcurtain: \(s)\n".data(using: .utf8)!)
}

func writeState(_ s: String) {
    try? FileManager.default.createDirectory(atPath: (stateFile as NSString).deletingLastPathComponent,
                                             withIntermediateDirectories: true)
    try? "\(s) \(Int(Date().timeIntervalSince1970))\n".write(toFile: stateFile, atomically: true, encoding: .utf8)
}

// MARK: - config (~/.config/tailcurtain/config, key = value; TC_<KEY> env vars override)

struct Config {
    var touchID = true
    var blockSystemShortcuts = true
    var deskAlerts = false
    var notifyCommand = ""
    var coverMessage = ""
    var showCoverMessage = true
    var pauseIdle: Double = 300
    var promptTimeout: Double = 30
    var tailWag = true
    var checkUpdates = true
    var installUpdates = false
    var learn = false
    var setupDone = false       // new install: no blackout until the setup window says so
    var remoteBundle = "com.reddawn.tailremote"
    var remotePort: Int32 = 17581
    // apps that turn trackpad touches into events of their own: desk, not automation
    var deskHelpers = "MiddleClick, BetterTouchTool, Swish, Jitouch, Multitouch"

    static func load() -> Config {
        var c = Config()
        var kv: [String: String] = [:]
        if let text = try? String(contentsOfFile: configFile, encoding: .utf8) {
            for raw in text.split(separator: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
                kv[line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()] =
                    line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            }
        }
        for (k, v) in env where k.hasPrefix("TC_") { kv[String(k.dropFirst(3)).lowercased()] = v }
        func flag(_ k: String, _ d: Bool) -> Bool {
            guard let v = kv[k]?.lowercased() else { return d }
            return ["1", "on", "yes", "true"].contains(v)
        }
        c.touchID = flag("touch_id", c.touchID)
        c.blockSystemShortcuts = flag("block_system_shortcuts", c.blockSystemShortcuts)
        c.deskAlerts = flag("desk_alerts", c.deskAlerts)
        c.notifyCommand = (kv["notify_command"] ?? "").replacingOccurrences(of: "~", with: home as String)
        c.coverMessage = kv["cover_message"] ?? ""
        c.showCoverMessage = flag("show_cover_message", c.showCoverMessage)
        c.pauseIdle = Double(kv["pause_idle"] ?? "") ?? c.pauseIdle
        c.promptTimeout = Double(kv["prompt_timeout"] ?? "") ?? c.promptTimeout
        c.tailWag = flag("tail_wag", c.tailWag)
        c.checkUpdates = flag("check_updates", c.checkUpdates)
        c.installUpdates = flag("install_updates", c.installUpdates)
        c.learn = flag("learn", c.learn)
        // a config file without the key is from before 1.8: that Mac is already set up
        c.setupDone = flag("setup_done", FileManager.default.fileExists(atPath: configFile))
        c.remoteBundle = kv["remote_bundle"] ?? c.remoteBundle
        c.remotePort = Int32(kv["remote_port"] ?? "") ?? c.remotePort
        c.deskHelpers = kv["desk_helpers"] ?? c.deskHelpers
        return c
    }

    func save() {
        func b(_ x: Bool) -> String { x ? "on" : "off" }
        let text = """
        # TailCurtain settings. Edit here or in Settings (menu → Settings…); changes apply within a second.
        # Environment variables TC_<KEY> (for example TC_PAUSE_IDLE=60) override this file.

        # Touch ID prompt when the desk is touched (off: the desk only sees the cover message)
        touch_id = \(b(touchID))
        # vlock -s: catch input before WindowServer acts on system shortcuts
        # (screenshots ⇧⌘3/4/5, Force Quit, Spotlight, Mission Control, Siri)
        block_system_shortcuts = \(b(blockSystemShortcuts))
        # run notify_command "<message>" when someone at the desk wakes the curtain
        desk_alerts = \(b(deskAlerts))
        notify_command = \(notifyCommand)
        # vlock's VLOCK_MESSAGE: shown on the cover when the desk is touched
        show_cover_message = \(b(showCoverMessage))
        cover_message = \(coverMessage)
        # seconds of no desk input before a desk pause ends / before the Touch ID prompt gives up
        pause_idle = \(Int(pauseIdle))
        prompt_timeout = \(Int(promptTimeout))
        # animate the menu bar icon while the curtain is paused (still when macOS Reduce Motion is on)
        tail_wag = \(b(tailWag))
        # ask GitHub once a day for a new version / install it without asking, while the curtain is open
        check_updates = \(b(checkUpdates))
        install_updates = \(b(installUpdates))
        # log every distinct (event source, sender pid) pair: use once on a new Mac
        learn = \(b(learn))
        # off: the setup window opens at launch and the screen never goes black
        setup_done = \(b(setupDone))
        # remote-desktop app whose viewers are counted in the menu
        remote_bundle = \(remoteBundle)
        remote_port = \(remotePort)
        # apps that turn trackpad touches into clicks or keys of their own (names or bundle IDs): their events count
        # as the desk, not as automation
        desk_helpers = \(deskHelpers)

        """
        try? FileManager.default.createDirectory(atPath: (configFile as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        try? text.write(toFile: configFile, atomically: true, encoding: .utf8)
    }
}

var config = Config.load()
var configStamp: Date? = (try? FileManager.default.attributesOfItem(atPath: configFile))?[.modificationDate] as? Date

/// Write the settings and remember the file's date, so the next tick does not reload our own change.
func saveConfig(_ what: String) {
    config.save()
    configStamp = (try? FileManager.default.attributesOfItem(atPath: configFile))?[.modificationDate] as? Date
    log("setting changed: \(what)")
}

// MARK: - remote viewer count (libproc, same-user process) — status only

func remotePID() -> pid_t? {
    NSRunningApplication.runningApplications(withBundleIdentifier: config.remoteBundle).first?.processIdentifier
}

func establishedViewerSockets(pid: pid_t) -> Int {
    let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return 0 }
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride)
    let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, bytes)
    guard got > 0 else { return 0 }
    var count = 0
    for fd in fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
        var si = socket_fdinfo()
        let r = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &si, Int32(MemoryLayout<socket_fdinfo>.size))
        guard r == Int32(MemoryLayout<socket_fdinfo>.size), si.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
        let tcp = si.psi.soi_proto.pri_tcp
        let lport = Int32(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
        if tcp.tcpsi_state == TSI_S_ESTABLISHED && lport == config.remotePort { count += 1 }
    }
    return count
}

// MARK: - display blackout (gamma zero; applied after the framebuffer capture reads)

let zeros = [CGGammaValue](repeating: 0, count: 256)

func onlineDisplays() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var n: UInt32 = 0
    guard CGGetOnlineDisplayList(16, &ids, &n) == .success else { return [] }
    return Array(ids.prefix(Int(n)))
}

/// Every screen with a picture of its own (a mirror shows a covered one), in AppKit's coordinates.
func screenFrames() -> [(id: CGDirectDisplayID, frame: CGRect)] {
    let top = CGDisplayBounds(CGMainDisplayID()).height   // CoreGraphics counts down from here, AppKit up
    return onlineDisplays().filter { CGDisplayIsActive($0) != 0 && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }.map {
        let b = CGDisplayBounds($0)
        return ($0, CGRect(x: b.minX, y: top - b.maxY, width: b.width, height: b.height))
    }
}

func isBlack(_ d: CGDirectDisplayID) -> Bool {
    var r = [CGGammaValue](repeating: 1, count: 256), g = r, b = r
    var count: UInt32 = 0
    guard CGGetDisplayTransferByTable(d, 256, &r, &g, &b, &count) == .success, count > 0 else { return false }
    let last = Int(count) - 1
    return r[last] <= 0.001 && g[last] <= 0.001 && b[last] <= 0.001
}

func blackOut() {
    for d in onlineDisplays() where !isBlack(d) { CGSetDisplayTransferByTable(d, 256, zeros, zeros, zeros) }
    backlight.off()
}
func restoreDisplays() { CGDisplayRestoreColorSyncSettings(); backlight.on() }

/// `restoreDisplays` only takes back this process's own colours. If another app (a display tool that saved and
/// restored the black, say) keeps a screen black, normal colours have to be written over it.
func forceVisible() {
    restoreDisplays()
    let normal = (0..<256).map { CGGammaValue($0) / 255 }
    for d in onlineDisplays() where isBlack(d) { CGSetDisplayTransferByTable(d, 256, normal, normal, normal) }
}

/// Is a black screen a leftover while the curtain is open? Shortly after the curtain or a wake from sleep, yes.
/// Later a single one is someone's choice in a display tool, but nobody wants every screen black.
func isLeftover(black: Int, of active: Int, recently: Bool) -> Bool { black > 0 && (recently || black == active) }

// Gamma changes and window changes reach the panel on different frames. To never show the desktop
// for even one frame: put the black cover up first and lift the gamma only once it has been drawn;
// going back, black out first and take the cover down a few frames later.
let frameSafety: TimeInterval = 0.12

func screenIsLocked() -> Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
}

/// Key presses so far in this login session, injected ones included. Counted under a password field too.
func keyPresses() -> Int { Int(CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)) }

/// Tells `f` whether the lock screen came up within `limit` seconds.
func whenLocked(limit: TimeInterval = 3, _ f: @escaping (Bool) -> Void) {
    let start = Date()
    func poll() {
        if screenIsLocked() {
            DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { f(true) }
        } else if Date().timeIntervalSince(start) > limit {
            f(false)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
        }
    }
    poll()
}

// MARK: - lock screen, alerts

func lockScreen() {
    typealias LockFn = @convention(c) () -> Int32
    guard let h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
          let sym = dlsym(h, "SACLockScreenImmediate") else { log("lock: SACLockScreenImmediate unavailable"); return }
    log("lock: SACLockScreenImmediate rc=\(unsafeBitCast(sym, to: LockFn.self)())")
}

/// desk_alerts: run notify_command with one argument. No shell, rate-limited per kind.
var lastAlert: [String: Date] = [:]
func deskAlert(_ kind: String, _ message: String) {
    guard config.deskAlerts, !config.notifyCommand.isEmpty, curtain.trial == nil else { return }
    if let t = lastAlert[kind], Date().timeIntervalSince(t) < 300 { return }
    lastAlert[kind] = Date()
    let rc = runCommand(config.notifyCommand, ["[TailCurtain · \(computerName)] \(message)"])
    log(rc == 0 ? "alert sent (\(kind))" : "alert failed: \(String(cString: strerror(rc)))")
}

func clock(_ d: Date) -> String { DateFormatter.localizedString(from: d, dateStyle: .none, timeStyle: .short) }

// MARK: - cover (black window shown while the desk is being answered)
// While the cover is up the display has to be visible, so the gamma blackout is lifted and a black
// window hides the desktop instead. A remote viewer sees this window for those seconds: macOS 27
// lets no window hide from screen capture.

/// Borderless windows cannot become key by default; the embedded Touch ID view wants a key window.
/// A non-activating panel: the only kind of window that gets the keyboard while another app is in front.
/// macOS refuses to activate a background app, and an ordinary window would hide the desktop but leave the
/// keys going to the app behind it.
final class CoverWindow: NSPanel {
    var display: CGDirectDisplayID = 0        // the screen it covers
    override var canBecomeKey: Bool { true }
    // Keys get here only when macOS hides them from the filter (secure input still on). Digits, delete,
    // return, esc and ⌃⌥⌘L from a physical keyboard work as usual; the rest ends here.
    override func keyDown(with e: NSEvent) { take(e) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { take(e); return true }
    private func take(_ e: NSEvent) {
        guard e.type == .keyDown, !e.isARepeat, IsSecureEventInputEnabled(),
              e.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return }
        let f = e.modifierFlags.intersection([.control, .option, .command]), k = Int64(e.keyCode)
        if k == keycodeL, f == [.control, .option, .command] { curtain.deskCombo() }
        else if k == keycodeEsc { curtain.cancelPrompt() }
        else if f.isEmpty, let c = CodeKey(keycode: k) { curtain.codeKey(c) }
    }
}

final class Cover {
    var windows: [CoverWindow] = []
    var isUp: Bool { !windows.isEmpty }

    /// Is any part of a screen not behind the cover: plugged in, moved or resized after it went up, or a window
    /// in the wrong place? Compares real positions, so a cover that misses its screen counts as a gap.
    var hasGap: Bool {
        guard isUp else { return false }
        return screenFrames().contains { (_, screen) in !windows.contains { $0.isVisible && $0.frame.contains(screen) } }
    }

    /// The screens changed while the cover is up. macOS moves the cover of an unplugged monitor to a screen that is
    /// left: on top of that screen's own cover and still in the monitor's size, so the prompt sits off centre.
    /// Back to one per screen. The first one always stays: it has the keyboard and Touch ID.
    func fit(to screens: [(id: CGDirectDisplayID, frame: CGRect)] = screenFrames()) {
        guard isUp, let main = screens.first(where: { $0.frame.origin == .zero }) ?? screens.first else { return }
        var taken = Set<CGDirectDisplayID>()
        windows = windows.enumerated().filter { i, w in
            guard let s = screens.first(where: { $0.id == w.display }) ?? (i == 0 ? main : nil),
                  taken.insert(s.id).inserted else { w.orderOut(nil); return false }
            w.display = s.id
            if w.frame != s.frame { w.setFrame(s.frame, display: true) }
            return true
        }.map(\.element)
    }
    private var slots: [[NSTextField]] = []        // the six digits, per screen
    private var notes: [NSTextField] = []
    private var titles: [NSTextField] = []
    private var glyph: NSView?                     // the embedded Touch ID view

    /// What has been typed so far, and a line under it.
    func update(code: String, note: String) {
        let d = Array(code)
        for row in slots { for (i, s) in row.enumerated() { s.stringValue = i < d.count ? String(d[i]) : "" } }
        notes.forEach { $0.stringValue = note }
    }

    /// Touch ID gave up; the code still works.
    func codeOnly() {
        if let glyph, let stack = glyph.superview as? NSStackView {
            stack.insertArrangedSubview(symbol("lock.fill"), at: 0)
            glyph.removeFromSuperview()
        }
        glyph = nil
        titles.forEach { $0.stringValue = "Enter the authenticator code" }
    }

    private func symbol(_ name: String) -> NSImageView {
        let icon = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 44, weight: .light)
        icon.contentTintColor = NSColor(white: 0.75, alpha: 1)
        return icon
    }

    private func codeRow() -> NSStackView {
        let row = (0..<6).map { _ -> NSTextField in
            let t = NSTextField(labelWithString: "")
            t.font = .monospacedDigitSystemFont(ofSize: 26, weight: .medium)
            t.textColor = NSColor(white: 0.92, alpha: 1)
            t.alignment = .center
            return t
        }
        slots.append(row)
        let boxes = row.map { t -> NSView in
            let box = NSView()
            box.wantsLayer = true
            box.layer?.cornerRadius = 7
            box.layer?.cornerCurve = .continuous
            box.layer?.borderWidth = 1
            box.layer?.borderColor = NSColor(white: 0.32, alpha: 1).cgColor
            t.translatesAutoresizingMaskIntoConstraints = false
            box.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(t)
            NSLayoutConstraint.activate([
                box.widthAnchor.constraint(equalToConstant: 38), box.heightAnchor.constraint(equalToConstant: 48),
                t.leadingAnchor.constraint(equalTo: box.leadingAnchor), t.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                t.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            ])
            return box
        }
        let s = NSStackView(views: boxes)
        s.spacing = 8
        s.setCustomSpacing(18, after: boxes[2])
        return s
    }

    /// With a context, the fingerprint glyph is Apple's embedded Touch ID view inside the cover on the
    /// first screen, and macOS shows no separate Touch ID panel (LAAuthenticationView, macOS 12+).
    func show(touchID: Bool, context: LAContext? = nil, code: Bool = false) {
        guard windows.isEmpty else { return }
        let message = config.showCoverMessage && !config.coverMessage.isEmpty ? config.coverMessage : nil
        for (i, screen) in NSScreen.screens.enumerated() {
            // Not init(…screen:): that reads the rectangle relative to the screen, and the cover would miss
            // every screen but the first.
            let w = CoverWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.hidesOnDeactivate = false          // a panel would otherwise vanish when another app comes forward
            w.isReleasedWhenClosed = false
            w.setFrame(screen.frame, display: false)
            w.display = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            w.hasShadow = false                  // it draws a thin light line around the window
            w.level = .screenSaver               // above the menu bar, Dock and notifications
            w.backgroundColor = .black
            w.isOpaque = true
            w.ignoresMouseEvents = false          // swallow clicks so nothing behind it is reachable
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 14
            if let context, i == 0 {   // one embedded view per context
                let v = LAAuthenticationView(context: context, controlSize: .large)
                v.translatesAutoresizingMaskIntoConstraints = false
                stack.addArrangedSubview(v)
                glyph = v
            } else {
                stack.addArrangedSubview(symbol(touchID ? "touchid" : "lock.fill"))
            }
            if let message {
                let m = NSTextField(wrappingLabelWithString: message)
                m.font = .systemFont(ofSize: 24, weight: .semibold)
                m.textColor = NSColor(white: 0.92, alpha: 1)
                m.alignment = .center
                m.preferredMaxLayoutWidth = min(720, screen.frame.width - 80)
                stack.addArrangedSubview(m)
            }
            let t = NSTextField(labelWithString: touchID ? (code ? "Touch ID or authenticator code" : "Touch ID to unlock")
                                                         : code ? "Enter the authenticator code" : "This Mac is in use")
            t.font = .systemFont(ofSize: message == nil ? 22 : 15, weight: .medium)
            t.textColor = NSColor(white: message == nil ? 0.85 : 0.6, alpha: 1)
            stack.addArrangedSubview(t)
            titles.append(t)
            if code {
                stack.addArrangedSubview(codeRow())
                let n = NSTextField(labelWithString: " ")
                n.font = .systemFont(ofSize: 13.5, weight: .medium)
                n.textColor = NSColor(white: 0.75, alpha: 1)
                stack.addArrangedSubview(n)
                notes.append(n)
            }
            let hint = NSTextField(labelWithString: (code ? "6 digits, then return  ·  " : "") + (touchID || code ? "esc cancels  ·  " : "") +
                                   "⌃⌥⌘L locks and lets you use the password")
            hint.font = .systemFont(ofSize: 12.5)
            hint.textColor = NSColor(white: 0.42, alpha: 1)
            stack.addArrangedSubview(hint)
            stack.translatesAutoresizingMaskIntoConstraints = false
            w.contentView!.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: w.contentView!.centerXAnchor),
                // a share of the height, not points: the window can move to a screen of another size
                NSLayoutConstraint(item: stack, attribute: .centerY, relatedBy: .equal, toItem: w.contentView!, attribute: .bottom, multiplier: 0.68, constant: 0),
            ])
            if i == 0 { w.makeKeyAndOrderFront(nil) } else { w.orderFrontRegardless() }
            windows.append(w)
        }
        NSCursor.hide()
    }

    func hide() {
        guard isUp else { return }
        windows.forEach { $0.orderOut(nil) }
        windows = []; slots = []; notes = []; titles = []; glyph = nil
        NSCursor.unhide()                         // the app in front was never deactivated: it has the keyboard again
    }
}

// MARK: - shield

/// Black windows for the moments when screens change (lid, monitor plugged in or out, wake). macOS then puts
/// the normal colours back on every screen, and the blackout can only be repeated once that has happened: a
/// flash of up to 0.1 s. These windows go up at the first sign of a change and do not depend on colours.
/// They show up in the remote view too, so they come down again as soon as things are quiet.
final class Shield {
    private let wide: NSWindow               // far beyond every screen: also covers one that is only just arriving
    private var fitted: [NSWindow] = []      // one per screen
    private var layout: [CGRect] = []
    var isUp: Bool { wide.isVisible }

    /// Built and shown once (invisible) ahead of time: when a screen changes, every millisecond counts.
    init() {
        wide = Shield.window(CGRect(x: -16000, y: -16000, width: 32000, height: 32000))
        fitted = (0..<3).map { _ in Shield.window(CGRect(x: 0, y: 0, width: 100, height: 100)) }
        for w in [wide] + fitted { w.alphaValue = 0; w.orderFrontRegardless() }
        CATransaction.flush()
        for w in [wide] + fitted { w.orderOut(nil); w.alphaValue = 1 }
    }

    private static func window(_ frame: CGRect) -> NSWindow {
        let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.setFrame(frame, display: false)
        w.isReleasedWhenClosed = false
        w.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        w.backgroundColor = .clear           // the layer is black: a window this size must not need a bitmap
        w.isOpaque = false
        w.hasShadow = false
        w.contentView!.wantsLayer = true
        w.contentView!.layer!.backgroundColor = .black
        w.ignoresMouseEvents = true          // remote clicks go through
        w.canHide = false
        w.animationBehavior = .none
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return w
    }

    /// Up, or up to date with the screens as they are now. Cheap when nothing changed.
    func raise() {
        // First the big one, and no questions to the window server before it: while it rearranges the screens
        // it answers only afterwards, when the colours are already back.
        let wasUp = isUp
        if !wasUp { wide.orderFrontRegardless(); CATransaction.flush() }
        let top = CGDisplayBounds(CGMainDisplayID()).height
        let now = onlineDisplays().filter { CGDisplayIsActive($0) != 0 }.map(CGDisplayBounds)
        guard !wasUp || now != layout else { return }
        layout = now
        while fitted.count < now.count { fitted.append(Shield.window(.zero)) }
        for (i, w) in fitted.enumerated() {
            guard i < now.count else { w.orderOut(nil); continue }
            let b = now[i]   // with a margin: AppKit may still count from the old main screen
            w.setFrame(CGRect(x: b.minX, y: top - b.maxY, width: b.width, height: b.height).insetBy(dx: -200, dy: -200), display: true)
            w.orderFrontRegardless()
        }
        CATransaction.flush()
    }

    func lower() {
        guard isUp else { return }
        wide.orderOut(nil)
        fitted.forEach { $0.orderOut(nil) }
    }
}

// MARK: - curtain

/// What the 15-second trial in the setup window showed.
struct TrialResult: Equatable {
    var black: Bool, blocked: Int, unlocked: Bool
    var worked: Bool { black }
    var summary: String {
        guard black else { return "The screen did not go black. Try again, or look in the log (menu → Activity → Show Log)." }
        return "Worked: the screen went black" + (blocked > 0 ? " and desk input was blocked" : "") +
            (unlocked ? ", and you unlocked it at the desk." : ", then it came back by itself.")
    }
}

extension Date {
    /// Not `Date() >= self`: built with the macOS 27.3 SDK, that calls an operator in Foundation that the SDK says
    /// is in macOS 27.2, but the 27.2 beta 26B5091g does not have it, and the app crashes.
    var hasPassed: Bool { timeIntervalSinceNow <= 0 }
}

final class Curtain {
    let gate = Gate()                   // shared with the filter thread
    var tap: CFMachPort? { didSet { let t = tap; gate.with { $0.tap = t } } }
    private var gestureTap: CFMachPort? { didSet { let t = gestureTap; gate.with { $0.gestures = t } } }
    var tapAtHID = false
    var paused = false {                // display back, desk input passes
        didSet {
            let p = paused
            gate.with { $0.paused = p }
            if let g = gestureTap { CGEvent.tapEnable(tap: g, enable: !p) }
        }
    }
    private(set) var locking = false    // ⌃⌥⌘L pressed, lock screen not up yet: still black, still blocked
    private(set) var secureSince: Date? // a password field hides keys from the filter
    let shield = Shield()
    private var quietSince = Date.distantPast
    private var burst: DispatchSourceTimer?
    private var burstUntil = Date.distantPast
    private var pushedBack = Set<pid_t>()
    private var stubborn: [CGDirectDisplayID: Int] = [:]
    var pausedByDesk = false            // returns after pause_idle without desk input
    var menuPauseUntil: Date?           // menu pause: returns at this time (distantFuture = until resumed)
    var lastDeskInput: Date { get { gate.with { $0.lastDeskInput } } set { gate.with { $0.lastDeskInput = newValue } } }
    var lastDeskActivity: Date?         // last time the desk touched the curtain (menu "Activity")
    var blocked: Int { get { gate.with { $0.blocked } } set { gate.with { $0.blocked = newValue } } }
    var passedBots: Int { gate.with { $0.passedBots } }
    var failedUnlocks = 0
    var prompting = false { didSet { let p = prompting; gate.with { $0.prompting = p } } }   // cover is up (unlock prompt or message)
    var promptContext: LAContext?
    private(set) var codeOpen = false { didSet { let c = codeOpen; gate.with { $0.codeOpen = c } } }   // the prompt also takes an authenticator code
    private var typed = ""
    private var promptID = 0
    private var promptOpened = Date.distantPast
    private var promptDeadline = Date.distantPast
    var cooldownUntil = Date.distantPast
    private var settleEnd = Date.distantPast
    private var cancelledBy = ""
    let cover = Cover()
    private let awake = Awake()
    var held = false                    // new install, setup not finished: never black out
    private var aside: Aside? {         // the Mac is locked, and its own lock screen has the desk
        didSet { if (aside == nil) != (oldValue == nil) { switchFilter() } }
    }
    var lidOpened = Date.distantPast    // somebody is at the desk, even if the next thing is only a fingerprint
    private var darkSince: Date?        // a screen has been black without the curtain
    private var rescued = false         // logged once per curtain
    var lightUntil = Date.distantPast   // until then any black screen is a leftover of the curtain
    private(set) var trial: Trial?      // the setup window's 15-second try
    private(set) var lastTrial: TrialResult?

    struct Trial {
        let was: (paused: Bool, byDesk: Bool, until: Date?)
        let blockedBefore: Int
        let ends: Date
        var black = false
        let done: () -> Void
    }

    /// New install: stay out of the way until the setup window's Turn On.
    func holdForSetup() {
        held = true; paused = true; pausedByDesk = false; menuPauseUntil = .distantFuture
        log("setup not finished: the curtain stays off")
        writeState("setup")
    }

    func finishSetup() {
        guard held else { return }
        held = false; paused = false; menuPauseUntil = nil
        letGo()
        log("setup finished: curtain ON")
        tick()
    }

    /// Black for 15 s, then back to how it was. Ends early on an unlock; a prompt that is up may finish.
    func startTrial(_ done: @escaping () -> Void) {
        guard trial == nil, tap != nil, paused, !prompting else { return }
        trial = Trial(was: (paused, pausedByDesk, menuPauseUntil), blockedBefore: blocked, ends: Date().addingTimeInterval(15), done: done)
        paused = false; pausedByDesk = false; menuPauseUntil = nil
        cooldownUntil = Date().addingTimeInterval(2)
        log("trial: black for 15 s")
        blackOut()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.trial?.black = onlineDisplays().allSatisfy(isBlack) }
        watchTrial()
    }

    private func watchTrial() {
        guard let t = trial else { return }
        if t.ends.hasPassed && !prompting { endTrial(unlocked: false); return }   // a prompt closes by itself
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.watchTrial() }
    }

    func endTrial(unlocked: Bool) {
        guard let t = trial else { return }
        trial = nil
        closeCover()
        (paused, pausedByDesk, menuPauseUntil) = t.was
        lastDeskInput = Date()
        restoreDisplays()
        let r = TrialResult(black: t.black, blocked: blocked - t.blockedBefore, unlocked: unlocked)
        lastTrial = r
        log("trial over: black=\(r.black) desk events blocked=\(r.blocked) unlocked=\(r.unlocked)")
        writeState(held ? "setup" : "paused")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: t.done)
    }

    func installTap(again: Bool = false) -> Bool {
        if tap != nil && !again { return true }
        guard accessGranted() else { return false }   // quiet until the grant (tick retries every second)
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .mouseMoved,
                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
                                    .otherMouseDragged, .scrollWheel]
        // 14 = NX_SYSDEFINED: media / brightness / volume keys (CGEventType has no case for it)
        let mask = types.reduce(CGEventMask(1) << 14) { $0 | (CGEventMask(1) << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        // HID level = before WindowServer acts on system shortcuts (vlock -s). Session level is the
        // fallback when the HID tap cannot be created.
        var t: CFMachPort?
        var atHID = false
        if config.blockSystemShortcuts {
            t = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                  eventsOfInterest: mask, callback: tapCallback, userInfo: me)
            atHID = t != nil
            if t == nil { log("HID-level tap unavailable; falling back to session level") }
        }
        if t == nil {
            t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                  eventsOfInterest: mask, callback: tapCallback, userInfo: me)
        }
        guard let t else { return false }
        syncGate()
        CFRunLoopAddSource(filterLoop, CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: !gate.with { $0.away })
        let old = tap
        tap = t
        if let old { CGEvent.tapEnable(tap: old, enable: false); CFMachPortInvalidate(old) }   // never a moment without a filter
        tapAtHID = atHID
        if !again { log("input tap installed at \(tapAtHID ? "HID level (system shortcuts blocked)" : "session level")") }
        // Trackpad gestures (Mission Control, Spaces, pinch, force click) and tablets, by raw NSEvent/CGS type.
        // A tap of their own, off while paused, so the owner's gestures are never touched.
        if gestureTap == nil {
            let g = [18, 19, 20, 23, 24, 29, 30, 31, 32, 33, 34, 37].reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1) }
            if let t = CGEvent.tapCreate(tap: atHID ? .cghidEventTap : .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                         eventsOfInterest: g, callback: tapCallback, userInfo: me) {
                CFRunLoopAddSource(filterLoop, CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0), .commonModes)
                CGEvent.tapEnable(tap: t, enable: !paused)
                gestureTap = t
            } else { log("trackpad gestures cannot be blocked on this Mac") }
        }
        return true
    }

    /// While the Mac is locked the filter is off, so that nothing of ours handles what goes to the lock screen: with
    /// it on, a password typed from a remote viewer was seen not to get through while a hand moved on the trackpad.
    /// Whether someone is at the desk is then only listened to (pointer only; `DeskKeyboards` knows about keys).
    private func switchFilter() {
        guard let tap else {   // the next filter must come up switched on
            gate.with { $0.away = false; if let l = $0.listener { CGEvent.tapEnable(tap: l, enable: false) } }
            return
        }
        if aside != nil, gate.with({ $0.listener }) == nil {
            let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .scrollWheel]
            let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
            guard let l = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
                                            callback: listenCallback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
                log("desk input cannot be listened to: the filter stays on while the Mac is locked")
                return
            }
            CFRunLoopAddSource(filterLoop, CFMachPortCreateRunLoopSource(kCFAllocatorDefault, l, 0), .commonModes)
            gate.with { $0.listener = l }
        }
        guard let l = gate.with({ $0.listener }) else { return }
        let away = aside != nil
        gate.with { $0.away = away }
        CGEvent.tapEnable(tap: tap, enable: !away)
        CGEvent.tapEnable(tap: l, enable: away)
    }

    private func syncGate() {
        let names = Set(config.deskHelpers.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        gate.with { $0.learn = config.learn; if $0.helpers != names { $0.helpers = names; $0.helperPID = [:] } }
    }

    func removeTap() {
        guard let t = tap else { return }
        CGEvent.tapEnable(tap: t, enable: false)
        CFMachPortInvalidate(t)
        tap = nil
        if let g = gestureTap { CFMachPortInvalidate(g); gestureTap = nil }
    }

    /// The lid moved, or a screen is about to be or was plugged in, unplugged or woken up. macOS then puts the
    /// normal colours back on every screen, at some point in the next second and after its own notification:
    /// shield up, look every 4 ms, and shield down after 2 s without a change or a colour coming back.
    func displaysChanged() {
        if curtained || prompting || aside != nil { shield.raise() }
        checkDisplays()
        lightUntil = Date().addingTimeInterval(30)
        burstUntil = Date().addingTimeInterval(4)
        quietSince = Date()
        guard burst == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: 0.004, leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            if self.shield.isUp {
                if self.curtained || self.prompting || self.aside != nil { self.shield.raise() } else { self.shield.lower() }
                let active = onlineDisplays().filter { CGDisplayIsActive($0) != 0 }
                if active.isEmpty || (self.curtained && !active.allSatisfy(isBlack)) { self.quietSince = Date() }
            }
            self.checkDisplays()
            if self.aside == nil, Date().timeIntervalSince(self.quietSince) > 2 { self.shield.lower() }
            if Date() > self.burstUntil, self.aside != nil || !self.shield.isUp { self.burst?.cancel(); self.burst = nil }
        }
        burst = t
        t.resume()
    }

    func checkDisplays() {
        // Only behind the shield, so right after the screens changed. A cover that moves at any other time is a
        // gap, and that means black.
        if prompting, shield.isUp { cover.fit() }
        if curtained { blackOut() } else if prompting, cover.hasGap {
            blackOut()
            log("a screen was not fully behind the cover (plugged in or changed?): curtain back")
            promptContext?.invalidate()
            promptDone(false, NSError(domain: LAErrorDomain, code: LAError.systemCancel.rawValue))
        }
    }

    /// 10 Hz
    func poll() {
        watchLock()
        checkDisplays()
        watchColours()
        watchSecureInput()
    }

    /// Is someone typing at the desk where the filter cannot see it?
    private func watchSecureInput() {
        guard tap != nil, !paused, IsSecureEventInputEnabled() else { secureSince = nil; return }
        if secureSince == nil {
            secureSince = Date()
            log("\(secureInputHolder()) has a password field open: macOS hides keys from the filter until it closes")
        }
        guard let idle = DeskKeyboards.idle(), idle < 0.3, !locking else { return }
        secureDeskKey()
    }

    /// Put the cover up at once. It takes the keyboard (see CoverWindow), so the password field gets no more keys.
    func secureDeskKey() {
        if screenIsLocked(), !locking { standAside(); return }
        if prompting {
            if let w = cover.windows.first, !w.isKeyWindow { w.makeKeyAndOrderFront(nil) }
            return
        }
        guard curtained else { return }
        log("desk typing while a password field is open: covering")
        deskAlert("secure", "Someone typed at the desk at \(clock(Date())) while \(secureInputHolder()) had a password field open. The first keys may have reached it.")
        cooldownUntil = .distantPast
        deskWake(mustCover: true)
    }

    /// While the Mac is locked.
    private struct Aside {
        let since = Date()
        var touched: Bool                   // no alert, or already sent
        var keys = keyPresses()             // so far, from a keyboard here or not
        var remoteKey = Date.distantPast    // the last one that no keyboard here sent
        var remoteKeys = 0                  // how many, for the log
        var buttonUntil = Date.distantPast  // until then, such a key is the power button that has just woken the Mac
        var unlocked: Date?
    }

    /// The Mac is locked. Its lock screen hides the desktop by itself, and the cover with its Touch ID prompt cannot
    /// get in front of it: with the curtain up the desk would be black and take no password. Display tools also work
    /// against a black colour table after sleep. So the curtain stands aside: normal colours, and desk input passes.
    /// Black windows wait behind the lock screen, in case the Mac is unlocked from somewhere else.
    private func standAside(touched: Bool = false) {
        if trial != nil { endTrial(unlocked: true); return }
        aside = Aside(touched: touched || paused)
        shield.raise()
        closeCover()
        paused = true; pausedByDesk = true; menuPauseUntil = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { [weak self] in
            if let self, !self.curtained { restoreDisplays() }
        }
        log("the Mac is locked: the curtain stands aside")
        writeState("paused")
    }

    /// 10 Hz: stand aside once the Mac is locked. When it is unlocked, the desk keeps the screen only if that was done
    /// at the desk, and not because someone there moves the mouse: keys that no keyboard here sent give that away.
    private func watchLock() {
        guard tap != nil else {
            if aside != nil { aside = nil; shield.lower() }
            return
        }
        guard !locking else { return }
        let locked = screenIsLocked()
        guard var a = aside else {
            // paused from the menu, or not set up yet: nothing to take away
            if locked, trial != nil || (!held && menuPauseUntil == nil) { standAside() }
            return
        }
        let now = Date(), deskKey = DeskKeyboards.idle() ?? .infinity, keys = keyPresses()
        if let woken = PowerButton.woke(now: now), woken > lidOpened {   // asked here: a finger can be faster than the wake notification
            lidOpened = woken
            a.buttonUntil = now.addingTimeInterval(1.5)
            a.remoteKey = .distantPast
            a.remoteKeys = 0
            log("woken with the power button")
        }
        if keys != a.keys {
            if deskKey > 1 {
                if now < a.buttonUntil { log("keys counted with the power button: \(keys - a.keys)") } else { a.remoteKey = now; a.remoteKeys += keys - a.keys }
            }
            a.keys = keys
        }
        let deskIdle = min(now.timeIntervalSince(max(lastDeskInput, lidOpened)), deskKey)
        if locked {
            a.unlocked = nil
            if !a.touched, now.timeIntervalSince(a.since) > deskIdle + 1 {
                a.touched = true
                lastDeskActivity = now
                log("desk touched at the lock screen")
                deskAlert("wake", "Someone touched the desk at \(clock(now)). The Mac is locked and shows its lock screen.")
            }
            aside = a
            shield.raise()
            return
        }
        if now.timeIntervalSince(a.remoteKey) < 30 || deskIdle > 10 {
            let typed = now.timeIntervalSince(a.remoteKey) < 30 ? "\(a.remoteKeys) keys from elsewhere, the last \(String(format: "%.1f", now.timeIntervalSince(a.remoteKey))) s ago" : "no key from elsewhere"
            resume("unlocked, but not at the desk: \(typed), desk \(deskIdle < 3600 ? "used \(String(format: "%.1f", deskIdle)) s ago" : "not used for an hour")")
            checkDisplays()   // black first, then the windows go
            DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { [weak self] in
                if let self, self.aside == nil, self.burst == nil { self.shield.lower() }
            }
            return
        }
        // The system counts a key up to half a second late.
        if let u = a.unlocked, now.timeIntervalSince(u) >= 0.5 {
            aside = nil
            lastDeskInput = now
            shield.lower()
            log("unlocked at the desk: PAUSED (curtain returns after \(Int(config.pauseIdle)) s without desk input)")
            return
        }
        if a.unlocked == nil { a.unlocked = now }
        aside = a
    }

    /// 10 Hz: the curtain must not leave a screen black. A moment is normal: the cover is being drawn.
    private func watchColours() {
        if curtained { lightUntil = Date().addingTimeInterval(30); darkSince = nil; rescued = false; return }
        let active = onlineDisplays().filter { CGDisplayIsActive($0) != 0 }
        guard isLeftover(black: active.filter(isBlack).count, of: active.count, recently: darkSince != nil || !lightUntil.hasPassed) else { darkSince = nil; return }
        guard let d = darkSince else { darkSince = Date(); return }
        guard Date().timeIntervalSince(d) >= 0.5 else { return }
        darkSince = Date()   // not more often than that: another app may be working against it
        if !rescued { rescued = true; log("a screen is still black without the curtain: restoring it again") }
        forceVisible()
    }

    var curtained: Bool { tap != nil && !paused && !prompting }

    func menuPause(minutes: Double?) {
        closeCover()
        if aside != nil { aside = nil; shield.lower() }
        paused = true; pausedByDesk = false
        menuPauseUntil = minutes.map { Date().addingTimeInterval($0 * 60) } ?? .distantFuture
        restoreDisplays()
        log("PAUSED from menu (\(minutes.map { "\(Int($0.rounded())) min" } ?? "until resumed"))")
        writeState("paused")
    }

    func resume(_ why: String) {
        guard paused, !held else { return }
        paused = false; pausedByDesk = false; menuPauseUntil = nil
        aside = nil
        log("curtain back ON (\(why))")
    }

    /// Turned on by hand: that hand is still on the trackpad, and the prompt would come up at once, also in the
    /// remote view. So desk input opens it only after 1.5 s without any, or after 10 s. It is blocked all the same.
    func letGo() {
        settleEnd = Date().addingTimeInterval(10)
        cooldownUntil = Date().addingTimeInterval(1.5)
    }

    /// `f` runs once the cover windows have been drawn to the screen.
    func afterCoverDrawn(_ f: @escaping () -> Void) {
        cover.windows.forEach { $0.displayIfNeeded() }
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { [weak self] in
            if let self, self.cover.hasGap { self.checkDisplays() }   // a screen arrived in the meantime
            f()
        }
    }

    func closeCover() {
        if prompting { promptContext?.invalidate() }
        prompting = false
        promptContext = nil
        codeOpen = false; typed = ""
        cover.hide()
    }

    /// Desk input while curtained: cover + (optionally) the Touch ID prompt. Success pauses the
    /// curtain without locking (bots keep running); anything else puts the blackout back.
    func deskWake(simulateFailure: Bool = false, mustCover: Bool = false) {
        guard curtained, !locking else { return }
        if screenIsLocked(), !locking { standAside(); return }
        if !settleEnd.hasPassed && !cooldownUntil.hasPassed {   // still the hand that turned it on
            cooldownUntil = min(Date().addingTimeInterval(1.5), settleEnd)
            return
        }
        guard cooldownUntil.hasPassed else { return }
        lastDeskActivity = Date()
        let code = authenticator.enabled
        var ctx: LAContext?
        if config.touchID {
            let c = LAContext()
            c.localizedFallbackTitle = ""        // biometrics only: no password field to type into
            var err: NSError?
            if simulateFailure || c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) { ctx = c } else {
                log("desk wake: Touch ID unavailable (\(err?.localizedDescription ?? "?")); \(code ? "asking for the authenticator code" : "⌃⌥⌘L still works")")
            }
        }
        if ctx == nil && !code {
            if config.touchID && !mustCover { cooldownUntil = Date().addingTimeInterval(10); return }
            // vlock-style message only: show the cover for a few seconds, then black again
            prompting = true
            promptID += 1
            let id = promptID
            cover.show(touchID: false)
            afterCoverDrawn { [weak self] in if self?.prompting == true { restoreDisplays() } }
            log("desk wake: cover message")
            deskAlert("wake", "Someone touched the desk at \(clock(Date())). The curtain stayed up.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.prompting, self.promptID == id else { return }
                self.cooldownUntil = Date().addingTimeInterval(3); blackOut()
                self.prompting = false
                DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { if !self.prompting { self.cover.hide() } }
            }
            return
        }
        prompting = true
        promptContext = ctx
        codeOpen = code; typed = ""
        promptID += 1
        promptOpened = Date()
        promptDeadline = promptOpened.addingTimeInterval(config.promptTimeout)
        cover.show(touchID: ctx != nil, context: simulateFailure ? nil : ctx, code: code)
        if code, let until = authenticator.blockedUntil() { cover.update(code: "", note: blockedNote(until)) }
        afterCoverDrawn { [weak self] in if self?.prompting == true { restoreDisplays() } }
        writeState(ctx != nil ? "touchid-prompt" : "code-prompt")
        log("desk wake: \(ctx == nil ? "code" : code ? "Touch ID or code" : "Touch ID") prompt (gives up after \(Int(config.promptTimeout)) s)")
        watchPrompt(promptID)
        guard let ctx else { return }
        if simulateFailure {   // test hook: behave as if a wrong finger was used
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.touchIDAnswered(false, NSError(domain: LAErrorDomain, code: LAError.authenticationFailed.rawValue,
                                                    userInfo: [NSLocalizedDescriptionKey: "simulated failure"]))
            }
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "unlock this Mac's screen") { [weak ctx] ok, e in
            DispatchQueue.main.async {
                guard let ctx, ctx === self.promptContext else { return }   // a prompt cancelled with esc answers late
                self.touchIDAnswered(ok, e)
            }
        }
    }

    /// Close an unanswered prompt. Typing a code moves the deadline.
    private func watchPrompt(_ id: Int) {
        guard prompting, id == promptID else { return }
        let left = promptDeadline.timeIntervalSinceNow
        if left > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + left) { [weak self] in self?.watchPrompt(id) }; return }
        promptContext?.invalidate()
        promptDone(false, NSError(domain: LAErrorDomain, code: LAError.systemCancel.rawValue))
    }

    /// Touch ID is out of tries or locked by macOS: with an authenticator set up, the code can still be typed.
    func touchIDAnswered(_ ok: Bool, _ e: Error?) {
        let gaveUp = [LAError.authenticationFailed.rawValue, LAError.biometryLockout.rawValue, LAError.biometryNotAvailable.rawValue]
        guard !ok, prompting, codeOpen, gaveUp.contains((e as NSError?)?.code ?? 0) else { promptDone(ok, e); return }
        promptContext = nil
        failedUnlocks += 1
        promptDeadline = Date().addingTimeInterval(config.promptTimeout)
        cover.codeOnly()
        cover.update(code: typed, note: authenticator.blockedUntil().map(blockedNote) ?? "Touch ID did not work. Type the code instead.")
        log("Touch ID not accepted (\(e?.localizedDescription ?? "?")): the code still works")
        deskAlert("fail", "Touch ID was not accepted at the desk at \(clock(Date())). The curtain stayed up.")
    }

    private func blockedNote(_ until: Date) -> String { "Too many wrong codes. Codes work again at \(clock(until))." }

    /// A digit, delete or return at the desk while the prompt is up.
    func codeKey(_ k: CodeKey) {
        guard prompting, codeOpen else { return }
        // at most 2 minutes in all, so nobody can keep the prompt open by typing
        promptDeadline = max(promptDeadline, min(Date().addingTimeInterval(config.promptTimeout), promptOpened.addingTimeInterval(120)))
        if let until = authenticator.blockedUntil() { typed = ""; cover.update(code: "", note: blockedNote(until)); return }
        var note = ""
        switch k {
        case .digit(let d): if typed.count < 6 { typed += String(d) }
        case .delete: _ = typed.popLast()
        case .enter where typed.count < 6: note = "The code has 6 digits."
        case .enter:
            let answer = authenticator.check(typed)
            typed = ""
            switch answer {
            case .ok:
                promptContext?.invalidate()
                promptDone(true, nil, with: "an authenticator code")
                return
            case .alreadyUsed: note = "That code was already used. Wait for the next one."
            case .wrong(let left):
                failedUnlocks += 1
                note = "Wrong code. \(left) \(left == 1 ? "try" : "tries") left."
                log("authenticator code not accepted (\(left) left)")
            case .blocked(let until):
                failedUnlocks += 1
                note = blockedNote(until)
                log("authenticator codes stopped until \(clock(until)): too many wrong codes")
                deskAlert("codes", "\(Authenticator.tries) wrong authenticator codes at the desk. Codes are off until \(clock(until)). The curtain stayed up.")
            }
        }
        cover.update(code: typed, note: note)
    }

    /// esc at the desk: there is no system panel to receive it, so cancel the prompt here.
    func cancelPrompt(_ who: String = "cancelled at the desk") {
        guard prompting, promptContext != nil || codeOpen else { return }
        cancelledBy = who
        let ctx = promptContext
        promptContext = nil
        ctx?.invalidate()
        promptDone(false, NSError(domain: LAErrorDomain, code: LAError.userCancel.rawValue))
    }

    func promptDone(_ ok: Bool, _ e: Error?, with method: String = "Touch ID") {
        guard prompting else { return }
        prompting = false
        promptContext = nil
        codeOpen = false; typed = ""
        if ok, trial != nil { endTrial(unlocked: true); return }
        if ok {
            restoreDisplays()   // done when the cover went up; once more, in case that was during a wake from sleep
            cover.hide()
            paused = true; pausedByDesk = true; menuPauseUntil = nil
            lastDeskInput = Date()
            log("unlocked with \(method): PAUSED (curtain returns after \(Int(config.pauseIdle)) s without desk input)")
            deskAlert("unlock", "Unlocked at the desk with \(method) at \(clock(Date())).")
            writeState("paused")
        } else {
            let code = (e as NSError?)?.code ?? 0
            let reason: String
            switch code {
            case LAError.authenticationFailed.rawValue: reason = "fingerprint not recognised"; failedUnlocks += 1
            case LAError.userCancel.rawValue: reason = cancelledBy
            case LAError.systemCancel.rawValue, LAError.appCancel.rawValue: reason = "no answer in time"
            case LAError.biometryLockout.rawValue: reason = "Touch ID locked out after too many attempts"; failedUnlocks += 1
            default: reason = e?.localizedDescription ?? "not accepted"
            }
            cooldownUntil = Date().addingTimeInterval(3)
            blackOut()   // before the cover comes down, so the desktop never shows
            DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { [weak self] in
                if self?.prompting == false { self?.cover.hide() }
            }
            log("not unlocked (\(reason)): curtain back")
            deskAlert("fail", "Someone at the desk tried to unlock at \(clock(Date())): \(reason). The curtain stayed up.")
            writeState("curtained")
        }
    }

    /// ⌃⌥⌘L: lock, then hand the desk over. Until the lock screen is really up the display stays black and
    /// desk input stays blocked; if it does not come up, so does the curtain.
    func deskCombo() {
        guard !paused, !locking else { return }
        if prompting {   // the display is lit behind the cover: black first, then take the cover down
            blackOut()
            promptContext?.invalidate()
            prompting = false; promptContext = nil; codeOpen = false; typed = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + frameSafety) { [weak self] in
                if self?.prompting == false { self?.cover.hide() }
            }
        }
        lastDeskActivity = Date()
        let inTrial = trial != nil
        if noLock { log("lock skipped (TC_NO_LOCK)"); handOver(inTrial); return }
        locking = true
        lockScreen()
        whenLocked { [weak self] locked in
            guard let self else { return }
            self.locking = false
            if locked { self.handOver(inTrial); return }
            self.cooldownUntil = Date().addingTimeInterval(3)
            log("⌃⌥⌘L at the desk, but the Mac did not lock: the curtain stays up")
            deskAlert("combo", "⌃⌥⌘L pressed at the desk at \(clock(Date())), but the Mac did not lock. The curtain stayed up.")
        }
    }

    private func handOver(_ inTrial: Bool) {
        if inTrial { endTrial(unlocked: true); return }
        lastDeskInput = Date()
        standAside(touched: true)   // anyone can press the combo: what counts is who unlocks the Mac then
        log("⌃⌥⌘L at the desk: locked")
        deskAlert("combo", "⌃⌥⌘L pressed at the desk at \(clock(Date())): the Mac locked.")
        writeState("paused")
    }

    /// Settings changed (menu or file): re-install the tap if its level should change.
    func apply() {
        syncGate()
        if tap != nil && tapAtHID != config.blockSystemShortcuts { _ = installTap(again: true) }
    }

    /// 1 Hz: reload settings, keep the tap alive, keep the blackout applied, end pauses.
    func tick() {
        defer { awake.set(tap != nil && !paused && !screenIsLocked()) }   // locked: nothing to keep going, sleep as usual
        let stamp = (try? FileManager.default.attributesOfItem(atPath: configFile))?[.modificationDate] as? Date
        if stamp != configStamp { configStamp = stamp; config = Config.load(); log("settings reloaded"); apply() }
        if tap == nil {
            if installTap() { log(held || paused ? "input filter ready" : "curtain ON") } else {
                // no Accessibility grant: never black out without a way to see the desk
                restoreDisplays()
                writeState("no-accessibility")
                return
            }
        }
        if let t = tap, !gate.with({ $0.away }), !CGEvent.tapIsEnabled(tap: t) { CGEvent.tapEnable(tap: t, enable: true); log("tap re-enabled") }
        if held && config.setupDone { finishSetup(); return }   // switched on in the config file
        if aside == nil, paused {   // not while the Mac is locked
            let why = pausedByDesk && Date().timeIntervalSince(lastDeskInput) >= config.pauseIdle ? "\(Int(config.pauseIdle)) s desk idle"
                : menuPauseUntil?.hasPassed == true ? "menu pause ended" : nil
            if let why { if screenIsLocked() { standAside() } else { resume(why) } }
        }
        if !paused, tapAtHID, let p = filterAhead(), installTap(again: true), pushedBack.insert(p).inserted {
            log("\(NSRunningApplication(processIdentifier: p)?.localizedName ?? "pid \(p)") had its input filter in front: moved ours back to the front")
        }
        if prompting { checkDisplays() }
        if !curtained { backlight.on(); backlight.notice() }   // left off by a crash, or the lid was closed when it should have come on
        if curtained {
            blackOut()
            backlight.hold()
            writeState("curtained")
            for d in onlineDisplays() where CGDisplayIsActive(d) != 0 {
                stubborn[d] = isBlack(d) ? 0 : (stubborn[d] ?? 0) + 1
                if stubborn[d] == 3 {
                    log("display \(d) does not go black")
                    deskAlert("display", "A screen on this Mac does not go black. Unplug it, or turn it off.")
                }
            }
        }
    }

    enum Mode { case off, on, cover, paused }
    var mode: Mode { tap == nil ? .off : prompting ? .cover : paused ? .paused : .on }

    var detail: String {
        switch mode {
        case .off: return "Needs a permission in System Settings"
        case .on: return secureSince == nil ? "Screen black · desk input blocked" : "Screen black · \(secureInputHolder()) has a password field open"
        case .cover: return "Desk is being asked to unlock"
        case .paused:
            if held { return "Setup not finished" }
            if pausedByDesk { return "Desk in use · back after \(Int(config.pauseIdle / 60)) min idle" }
            if let u = menuPauseUntil, u != .distantFuture { return "Paused · back at \(clock(u))" }
            return "Paused until resumed"
        }
    }
}

let comboMask: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
let keycodeL: Int64 = 37, keycodeEsc: Int64 = 53

/// While the Mac is locked: is anyone at the desk? Changes nothing.
let listenCallback: CGEventTapCallBack = { _, type, event, refcon in   // on the filter thread
    let pass = Unmanaged.passUnretained(event)
    guard let refcon else { return pass }
    let c = Unmanaged<Curtain>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        c.gate.with { s in if s.away, let l = s.listener { CGEvent.tapEnable(tap: l, enable: true) } }
        return pass
    }
    let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
    if (event.getIntegerValueField(.eventSourceStateID) == 1 && pid == 0) || (pid != 0 && c.gate.isHelper(pid)) {
        c.gate.with { $0.lastDeskInput = Date() }
    }
    return pass
}

let tapCallback: CGEventTapCallBack = { _, type, event, refcon in   // on the filter thread
    let pass = Unmanaged.passUnretained(event)
    guard let refcon else { return pass }
    let c = Unmanaged<Curtain>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        c.gate.with { s in
            if s.away { return }   // switched off on purpose
            if let t = s.tap { CGEvent.tapEnable(tap: t, enable: true) }
            if let t = s.gestures, !s.paused { CGEvent.tapEnable(tap: t, enable: true) }
        }
        return pass
    }
    let sid = event.getIntegerValueField(.eventSourceStateID)
    let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
    let s = c.gate.with { s -> (paused: Bool, prompting: Bool, codeOpen: Bool) in
        if s.learn, s.learned.insert("type=\(type.rawValue) stateID=\(sid) pid=\(pid)").inserted {
            DispatchQueue.main.async { log("learn: type=\(type.rawValue) stateID=\(sid) pid=\(pid)") }
        }
        return (s.paused, s.prompting, s.codeOpen)
    }
    // Events an app makes out of touches on this trackpad are the desk, whatever source they claim.
    let helper = pid != 0 && c.gate.isHelper(pid)
    let gesture = type.rawValue >= 18 && ![22, 25, 26, 27].contains(type.rawValue)
    guard sid == 1 || helper || (gesture && pid == 0) else {   // injected (remote desktop etc.)
        // A remote viewer sees the cover too, and esc takes it away. That only ever puts the black back.
        if s.prompting, type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == keycodeEsc {
            DispatchQueue.main.async { c.cancelPrompt("closed by a remote viewer") }
            return nil
        }
        return pass
    }

    // The combo is honoured from any stateID-1 source, not only pid 0: if desk input ever turned
    // out to carry a pid, the person at the desk must still be able to get the screen back.
    if type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == keycodeL,
       event.flags.intersection(comboMask) == comboMask {
        DispatchQueue.main.async { c.deskCombo() }
        return nil
    }
    guard pid == 0 || helper else { c.gate.with { $0.passedBots += 1 }; return pass }  // local automation

    if s.paused { c.gate.with { $0.lastDeskInput = Date() }; return pass }  // owner using the desk
    c.gate.with { $0.blocked += 1 }
    if s.prompting {
        // Touch ID needs no input. esc cancels the prompt; digits, delete and return go to the code
        // field and nowhere else. Everything, including clicks that could reach the menu bar, is dropped.
        if type == .keyDown {
            let k = event.getIntegerValueField(.keyboardEventKeycode)
            if k == keycodeEsc { DispatchQueue.main.async { c.cancelPrompt() } }
            else if s.codeOpen, event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
                    event.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty, let key = CodeKey(keycode: k) {
                DispatchQueue.main.async { c.codeKey(key) }
            }
        }
        return nil
    }
    // a key, click, scroll or trackpad touch at the desk wakes the cover
    if [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved].contains(type) {
        DispatchQueue.main.async { c.deskWake() }
    }
    return nil   // desk input while curtained: dropped
}

// MARK: - probe

askForAccessAndExit()
if CommandLine.arguments.contains("--probe") {   // one-shot status, changes nothing
    let pid = remotePID()
    print("remote_pid=\(pid.map(String.init) ?? "none") viewer_sockets=\(pid.map(establishedViewerSockets) ?? 0) " +
          "accessibility=\(accessGranted()) displays_black=\(onlineDisplays().map(isBlack)) " +
          "login_item=\(SetupStatus.readLoginItem()) touch_id=\(SetupStatus.readTouchID()) authenticator=\(KeyStore.exists()) setup_done=\(config.setupDone)")
    exit(0)
}

if CommandLine.arguments.contains("--install") {   // install.sh: add the login item and start from there
    exit(Launch.install() ? 0 : 1)
}

if let odd = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("--") }) {   // must not start a second curtain
    print("TailCurtain \(appVersion)\n  --probe     print the current state and exit\n  --install   add the login item and start from there")
    exit(odd == "--help" ? 0 : 2)
}

let handover = Handover.take()   // may put the previous version back and start that one
let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // menu bar item, no Dock icon (LSUIElement in Info.plist too)
if Launch.fromFinder(env["XPC_SERVICE_NAME"]) { Launch.handOver() }
let reopen = ReopenDelegate()
app.delegate = reopen
let authenticator = Authenticator()
let curtain = Curtain()

// MARK: - menu bar

final class MenuBar: NSObject, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    var lastSymbol = ""
    private(set) var isOpen = false
    func menuWillOpen(_ m: NSMenu) { isOpen = true }
    func menuDidClose(_ m: NSMenu) { isOpen = false }

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        refreshIcon()
    }

    // MARK: the cat while paused: tail wags with rests between them, and now and then a walk out for
    // a look. One timer at a time: the frames of a clip, or the rest until the next one.

    private var sceneTimer: DispatchSourceTimer?
    private var nextVisit = Date.distantFuture
    private func frames(_ length: Double, _ clip: (Double) -> OpenScene) -> [NSImage] {
        stride(from: 0, to: length, by: 1 / TailScene.fps).map { pausedIcon(clip($0)) }
    }
    private func pausedIcon(_ scene: OpenScene) -> NSImage {
        let i = tailCurtainTemplate(.open, scene: scene)
        i.accessibilityDescription = "TailCurtain: paused"
        return i
    }
    private lazy var wagFrames = frames(TailScene.wagTime, TailScene.wag)
    private lazy var visitFrames = frames(TailScene.visitTime, TailScene.visit)
    private lazy var restIcon = pausedIcon(OpenScene())

    /// Called every second with whether the cat should be moving; starts or stops it on a change.
    private func setMoving(_ on: Bool) {
        guard on != (sceneTimer != nil) else { return }
        if on {
            nextVisit = Date().addingTimeInterval(5)   // comes out soon after the curtain opens
            play()
        } else {
            sceneTimer?.cancel(); sceneTimer = nil
            if lastSymbol == "paused" { item.button?.image = restIcon }
        }
    }

    private func play() {
        let visiting = nextVisit.hasPassed
        if visiting { nextVisit = Date().addingTimeInterval(.random(in: 30...50)) }
        let clip = visiting ? visitFrames : wagFrames
        let start = DispatchTime.now().uptimeNanoseconds
        schedule(every: 1 / TailScene.fps) { [weak self] in
            guard let self else { return }
            // by the clock, not by counting: a late frame is skipped instead of slowing the cat down
            let i = Int(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 * TailScene.fps)
            if i < clip.count { self.item.button?.image = clip[i]; return }
            self.item.button?.image = self.restIcon
            self.schedule(after: .random(in: 4...7)) { [weak self] in self?.play() }
        }
    }

    private func schedule(every: Double? = nil, after: Double = 0, _ f: @escaping () -> Void) {
        sceneTimer?.cancel()
        // macOS slows run-loop timers of a background app to 5 a second (measured 2026-12-31), which
        // turns the walk into slow motion; a strict dispatch timer keeps 15 fps.
        let t = DispatchSource.makeTimerSource(flags: every != nil ? .strict : [], queue: .main)
        if let every { t.schedule(deadline: .now(), repeating: every, leeway: .milliseconds(5)) }
        else { t.schedule(deadline: .now() + after, leeway: .milliseconds(500)) }
        t.setEventHandler(handler: f)
        t.resume()
        sceneTimer = t
    }

    // on = the curtain is closed, the cat asleep behind it; paused = the curtain is open, its tail shows
    // and now and then it walks out
    func refreshIcon() {
        defer {
            setMoving(lastSymbol == "paused" && config.tailWag && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        let (key, tip): (String, String) = {
            switch curtain.mode {
            case .off: return ("off", "TailCurtain: needs a permission")
            case .on: return ("on", "TailCurtain: on")
            case .cover: return ("cover", "TailCurtain: desk asked for Touch ID")
            case .paused: return ("paused", "TailCurtain: paused")
            }
        }()
        guard key != lastSymbol else { return }
        lastSymbol = key
        let img: NSImage?
        switch key {
        case "on": img = tailCurtainTemplate(.asleep)
        case "paused": img = restIcon
        default:
            img = NSImage(systemSymbolName: key == "off" ? "exclamationmark.triangle.fill" : "touchid",
                          accessibilityDescription: tip)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
            img?.isTemplate = true
        }
        img?.accessibilityDescription = tip
        item.button?.image = img
        item.button?.toolTip = tip
    }

    func symbol(_ name: String) -> NSImage? {
        let i = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        i?.isTemplate = true
        return i
    }

    func header() -> NSMenuItem {
        let (label, color): (String, NSColor) = {
            switch curtain.mode {
            case .off: return ("Off", .systemOrange)
            case .on: return ("On", .systemGreen)
            case .cover: return ("Desk prompt", .systemBlue)
            case .paused: return ("Paused", .systemYellow)
            }
        }()
        let s = NSMutableAttributedString()
        s.append(NSAttributedString(string: "●  ", attributes: [.foregroundColor: color, .font: NSFont.systemFont(ofSize: 11)]))
        s.append(NSAttributedString(string: "TailCurtain  ", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]))
        s.append(NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor]))
        s.append(NSAttributedString(string: "\n" + curtain.detail,
                                    attributes: [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor.secondaryLabelColor]))
        let i = NSMenuItem()
        i.attributedTitle = s
        i.isEnabled = false
        return i
    }

    func action(_ title: String, _ icon: String, _ sel: Selector, tag: Int = 0, on: Bool? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self
        i.tag = tag
        i.image = symbol(icon)
        if let on { i.state = on ? .on : .off }
        return i
    }

    func info(_ title: String, _ icon: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.image = symbol(icon)
        i.isEnabled = false
        return i
    }

    // rebuilt each time it opens, so state and numbers are current
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(header())
        m.addItem(.separator())
        switch curtain.mode {
        case .off:
            m.addItem(action(curtain.held ? "Finish Setup…" : "Check Setup…", "checklist", #selector(openSetup)))
        case .paused where curtain.held:
            m.addItem(action("Finish Setup…", "checklist", #selector(openSetup)))
        case .paused:
            let r = action("Resume Curtain", "eye.slash", #selector(resumeNow)); r.image = tailCurtainTemplate(.asleep, size: 15); m.addItem(r)
        case .on, .cover:
            break
        }
        if curtain.mode != .off && !curtain.held {
            // also while paused: a desk pause can be turned into a timed one
            let p = NSMenu()
            p.autoenablesItems = false
            for (t, title) in [(5, "5 Minutes"), (15, "15 Minutes"), (30, "30 Minutes"), (60, "1 Hour"), (120, "2 Hours")] {
                p.addItem(action(title, "timer", #selector(pause), tag: t))
            }
            p.addItem(action("Until Resumed", "pause.circle.fill", #selector(pause), tag: 0))
            p.addItem(.separator())
            p.addItem(action("Custom…", "slider.horizontal.below.rectangle", #selector(pauseCustom)))
            let pi = NSMenuItem(title: curtain.mode == .paused ? "Pause For" : "Pause", action: nil, keyEquivalent: "")
            pi.image = symbol("pause.circle")
            pi.submenu = p
            m.addItem(pi)
        }
        m.addItem(action("Lock Screen Now", "lock", #selector(lockNow)))
        m.addItem(.separator())

        let st = action("Settings…", "gearshape", #selector(openSettings))
        st.keyEquivalent = ","
        m.addItem(st)
        if curtain.mode != .off && !curtain.held { m.addItem(action("Check Setup…", "checklist", #selector(openSetup))) }
        if config.deskAlerts && config.notifyCommand.isEmpty { m.addItem(info("Desk alerts need a command (Settings → Alerts)", "exclamationmark.circle")) }
        if curtain.tap != nil && config.blockSystemShortcuts && !curtain.tapAtHID {
            m.addItem(info("HID level unavailable: using session level", "exclamationmark.circle"))
        }

        let act = NSMenu()
        act.autoenablesItems = false
        let viewers = remotePID().map(establishedViewerSockets) ?? 0
        act.addItem(info("Remote viewers: \(viewers)", "display"))
        act.addItem(info("Desk events blocked: \(curtain.blocked)", "hand.raised.slash"))
        act.addItem(info("Automation events passed: \(curtain.passedBots)", "gearshape.2"))
        act.addItem(info("Failed desk unlocks: \(curtain.failedUnlocks)", "xmark.shield"))
        act.addItem(info("Last desk activity: \(curtain.lastDeskActivity.map(clock) ?? "none")", "clock"))
        act.addItem(info("Input caught at: \(curtain.tap == nil ? "—" : curtain.tapAtHID ? "HID level" : "session level")", "cpu"))
        act.addItem(.separator())
        act.addItem(action("Show Log", "doc.plaintext", #selector(showLog)))
        let a = NSMenuItem(title: "Activity", action: nil, keyEquivalent: "")
        a.image = symbol("chart.bar")
        a.submenu = act
        m.addItem(a)

        m.addItem(.separator())
        m.addItem(info("Desk: any key + Touch ID · ⌃⌥⌘L locks", "keyboard"))
        m.addItem(action("About TailCurtain \(appVersion)", "info.circle", #selector(about)))
        if let r = updater.offer { m.addItem(action("Install Update \(r.version)…", "arrow.down.circle", #selector(showUpdate))) }
        else { m.addItem(action("Check for Updates…", "arrow.triangle.2.circlepath", #selector(checkForUpdates))) }
        m.addItem(action("Quit TailCurtain", "power", #selector(quit)))
    }

    @objc func pause(_ s: NSMenuItem) { curtain.menuPause(minutes: s.tag == 0 ? nil : Double(s.tag)); refreshIcon() }
    @objc func pauseCustom() {
        guard let m = askPauseMinutes() else { return }
        curtain.menuPause(minutes: m); refreshIcon()
    }
    let settings = SettingsWindow()
    @objc func openSettings() { settings.show() }
    @objc func resumeNow() { curtain.resume("menu"); curtain.letGo(); curtain.tick(); refreshIcon() }
    @objc func lockNow() { lockScreen() }
    @objc func openSetup() { setup.show() }
    @objc func showLog() { NSWorkspace.shared.open(URL(fileURLWithPath: logFile)) }
    @objc func about() { NSWorkspace.shared.open(URL(string: "https://github.com/gunsyswll/TailCurtain")!) }
    let updateWindow = UpdateWindow()
    @objc func checkForUpdates() { updater.check(asked: true); updateWindow.show() }
    @objc func showUpdate() { updateWindow.show() }
    @objc func quit() {
        curtain.closeCover()
        restoreDisplays()
        log("quit from menu: desk events blocked \(curtain.blocked), automation events passed \(curtain.passedBots)")
        writeState("stopped")
        exit(0)   // KeepAlive is SuccessfulExit=false, so a menu quit stays quit until next login
    }
}
let setup = SetupWindow()
let authenticatorWindow = AuthenticatorWindow()
let updater = Updater()
let menuBar = MenuBar()
updater.onChange = { menuBar.updateWindow.refresh(); menuBar.settings.refresh() }
var signalSources: [DispatchSourceSignal] = []

func onSignal(_ sig: Int32, _ handler: @escaping () -> Void) {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler(handler: handler)
    s.resume()
    signalSources.append(s)
}

onSignal(SIGTERM) {
    curtain.closeCover()
    restoreDisplays()
    log("stop (SIGTERM): desk events blocked \(curtain.blocked), automation events passed \(curtain.passedBots)")
    writeState("stopped")
    exit(0)
}
if testHooks {
    onSignal(SIGUSR1) { log("test hook: SIGUSR1 → desk wake"); curtain.deskWake() }
    onSignal(SIGUSR2) { log("test hook: SIGUSR2 → desk wake + failed Touch ID"); curtain.deskWake(simulateFailure: true) }
}
if !FileManager.default.fileExists(atPath: configFile) { config.save(); configStamp = (try? FileManager.default.attributesOfItem(atPath: configFile))?[.modificationDate] as? Date }
CGDisplayRegisterReconfigurationCallback({ _, _, _ in curtain.displaysChanged() }, nil)
// Early signs. The colours come back in the same step that rearranges the screens, and the callback above is
// not reliably ahead of it. The shield needs a head start of about 1 ms; these give it.
let powerPort = IONotificationPortCreate(kIOMainPortDefault)
CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(powerPort).takeUnretainedValue(), .commonModes)
// Monitor cables (Apple silicon): the port knows about 0.9 s before a monitor comes on, 0.15 s before it goes.
var cableNotes = [io_iterator_t]()
for name in ["IOPortTransportStateDisplayPort", "IOPortTransportStateHDMI"] {
    for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
        var it: io_iterator_t = 0
        guard IOServiceAddMatchingNotification(powerPort, kind, IOServiceMatching(name), { _, it in
            curtain.displaysChanged()
            while case let s = IOIteratorNext(it), s != 0 { IOObjectRelease(s) }
        }, nil, &it) == KERN_SUCCESS else { continue }
        while case let s = IOIteratorNext(it), s != 0 { IOObjectRelease(s) }   // what is there already; this also arms it
        cableNotes.append(it)
    }
}
// The lid: about 2 ms before the window server reacts, 0.1 s before the screens change.
var lidNote: io_object_t = 0
let powerRoot = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
var lidClosed = false
IOServiceAddInterestNotification(powerPort, powerRoot, kIOGeneralInterest, { _, _, message, state in
    guard message == 0xE003_4100 else { return }   // kIOPMMessageClamshellStateChange
    curtain.displaysChanged()
    let closed = UInt(bitPattern: state) & 1 != 0
    if lidClosed, !closed { curtain.lidOpened = Date() }
    lidClosed = closed
}, nil, &lidNote)
IOObjectRelease(powerRoot)
for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
    // a display that wakes up starts with its normal colours
    NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { _ in
        curtain.displaysChanged()
    }
}
log("start \(appVersion): accessibility=\(accessGranted()) touch_id=\(config.touchID) block_system_shortcuts=\(config.blockSystemShortcuts) desk_alerts=\(config.deskAlerts) learn=\(config.learn)")
updater.begin(handover)
authenticator.load()
log("authenticator code: \(authenticator.enabled ? "on" : "not set up")")
// .common: also while a menu or dialog is open, or leaving one open would keep the curtain away
RunLoop.main.add(Timer(timeInterval: 1, repeats: true) { _ in curtain.tick(); menuBar.refreshIcon(); setup.refresh(); updater.tick() }, forMode: .common)
// 10 Hz: colours put back by something else, and desk typing the filter cannot see
let fastTimer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
fastTimer.schedule(deadline: .now() + 1, repeating: 0.1, leeway: .milliseconds(20))
fastTimer.setEventHandler { curtain.poll() }
fastTimer.resume()
if !config.setupDone {
    curtain.holdForSetup()
    DispatchQueue.main.async { setup.show() }
} else {   // a missing grant (new build, reset, migrated Mac) would otherwise be only a small ⚠
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        if !accessGranted() { log("Accessibility missing: showing the setup window"); setup.show() }
    }
}
app.run()
