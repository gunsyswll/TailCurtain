import Cocoa

/// Opened from Finder, TailCurtain adds itself as a login item and lets launchd start it: that way it comes back
/// after a restart and after a crash. `install.sh` does the same through `--install`.
enum Launch {
    static let label = "local.tailcurtain"
    static let agent = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    private static let target = "gui/\(getuid())/\(label)"

    /// launchd puts the job's label here; for an app opened from Finder it is "application.<bundle id>.…".
    /// Programs started by another app inherit that app's value, so the bundle ID has to be ours.
    static func fromFinder(_ service: String?) -> Bool { service?.hasPrefix("application.\(label).") == true }

    /// Not from the disk image, Downloads, or the hidden copy macOS runs a freshly downloaded app from: the login
    /// item and the Accessibility grant would point to a place that disappears.
    static func inApplications(_ path: String) -> Bool {
        path.hasPrefix("/Applications/") || path.hasPrefix(home.appendingPathComponent("Applications") + "/")
    }

    static func plist(program: String, learn: Bool) -> [String: Any] {
        var p: [String: Any] = [
            "Label": label,
            "ProgramArguments": [program],
            "RunAtLoad": true,
            // restart after a crash; "Quit TailCurtain" in the menu (exit 0) stays quit until next login
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            "StandardErrorPath": logFile,
            "StandardOutPath": logFile,
        ]
        if learn { p["EnvironmentVariables"] = ["TC_LEARN": "1"] }
        return p
    }

    @discardableResult private static func launchctl(_ args: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    private static var loaded: Bool { launchctl("print", target) }

    /// Writes the login item for this copy of the app and (re)starts it from there.
    static func install() -> Bool {
        guard let program = Bundle.main.executablePath else { return false }
        let fm = FileManager.default
        for f in [agent, logFile] {
            try? fm.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist(program: program, learn: env["TC_LEARN"] == "1"), format: .xml, options: 0),
              (try? data.write(to: URL(fileURLWithPath: agent), options: .atomic)) != nil else { return false }
        // bootout returns before the old job is gone, and bootstrapping too early fails with
        // "Bootstrap failed: 5: Input/output error": wait for it, then retry.
        launchctl("bootout", target)
        for _ in 0..<20 where loaded { usleep(250_000) }
        for _ in 0..<3 {
            if launchctl("bootstrap", "gui/\(getuid())", agent), loaded { return true }
            sleep(1)
        }
        return false
    }

    /// Called when Finder started this process. Returns only if launchd could not take over (for example because
    /// the login item is switched off in System Settings): then the app runs on in this process.
    static func handOver() {
        guard inApplications(Bundle.main.bundlePath) else {
            let a = NSAlert()
            a.messageText = "Move TailCurtain to your Applications folder"
            a.informativeText = "Drag it there first, then open it from Applications."
            a.addButton(withTitle: "Quit")
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
            exit(0)
        }
        let old = NSDictionary(contentsOfFile: agent)?["ProgramArguments"] as? [String]
        // quit from the menu and opened again: the login item is still there, start it
        if old?.first == Bundle.main.executablePath, loaded, launchctl("kickstart", target) { exit(0) }
        if install() { exit(0) }
        log("login item could not be started: running without it")
    }
}

/// Opening the app again while it runs: the menu bar icon may be hidden, so show a window.
final class ReopenDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        config.setupDone ? menuBar.openSettings() : setup.show()
        return false
    }
}
