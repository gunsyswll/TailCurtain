import Cocoa
import LocalAuthentication
import ServiceManagement
import UniformTypeIdentifiers

// Setup window: what a new user has to do after installing, one step at a time, each one checked
// live. It opens by itself on the first run and when the Accessibility grant is missing, and from the
// menu (Finish Setup… / Check Setup…) at any time. Until "Turn On the Curtain" is pressed on a new
// install the screen never goes black, whatever has been granted.

/// The permission that `AXIsProcessTrusted` is about. Apple keeps renaming it; the page in System Settings is the same.
let accessName: String = {
    if #available(macOS 27.3, *) { return "System & App Protection Override" }
    if #available(macOS 27.0, *) { return "Device Control and Data Access" }
    return "Accessibility"
}()
/// Since macOS 27.3 it can be given for single apps only.
let choosesApps: Bool = { if #available(macOS 27.3, *) { return true } else { return false } }()

/// Everything the window shows, read fresh each second.
struct SetupStatus: Equatable {
    enum LoginItem { case on, switchedOff, missing }
    enum TouchID { case ready, notEnrolled, unavailable, switchedOff }
    var setupDone = false
    var trusted = false              // the Accessibility grant
    var filterRunning = false        // the event tap the grant is for
    var loginItem = LoginItem.missing
    var touchID = TouchID.unavailable
    var code = false                 // an authenticator app is set up
    var remoteApp: String?           // name of the running remote-desktop app
    var viewers = 0
    var curtainOn = false            // on now, with the display measured black
    var trialRunning = false
    var trial: TrialResult?

    static func read() -> SetupStatus {
        var s = SetupStatus()
        s.setupDone = config.setupDone
        s.trusted = AXIsProcessTrusted()
        s.filterRunning = curtain.tap != nil
        s.loginItem = readLoginItem()
        s.touchID = readTouchID()
        s.code = authenticator.enabled
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: config.remoteBundle).first {
            s.remoteApp = app.localizedName ?? config.remoteBundle
            s.viewers = establishedViewerSockets(pid: app.processIdentifier)
        }
        s.trialRunning = curtain.trial != nil
        s.curtainOn = !s.trialRunning && curtain.curtained && onlineDisplays().allSatisfy(isBlack)
        s.trial = curtain.lastTrial
        return s
    }

    static func readLoginItem() -> LoginItem {
        guard FileManager.default.fileExists(atPath: Launch.agent) else { return .missing }
        return SMAppService.statusForLegacyPlist(at: URL(fileURLWithPath: Launch.agent)) == .requiresApproval ? .switchedOff : .on
    }

    static func readTouchID() -> TouchID {
        guard config.touchID else { return .switchedOff }
        var e: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &e) { return .ready }
        return e?.code == LAError.biometryNotEnrolled.rawValue ? .notEnrolled : .unavailable
    }
}

final class SetupWindow: NSObject, NSWindowDelegate {
    private struct Step {
        var title: String
        var done: Bool
        var line: String                 // one line under the title, always shown
        var how: [String] = []           // numbered instructions, shown while this is the current step
        var note: String?
        var buttons: [(String, Selector)] = []
        var canSkip = true
    }

    private var window: NSWindow?
    private let body = NSStackView()
    private var skipped = Set<Int>()
    private var openedAccessibility: Date?
    private var drawn: (SetupStatus, Set<Int>, Bool)?
    var status: () -> SetupStatus = SetupStatus.read     // replaced in tests
    private let textWidth: CGFloat = 430

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.delegate = self
            body.orientation = .vertical
            body.alignment = .leading
            body.spacing = 16
            body.edgeInsets = NSEdgeInsets(top: 22, left: 26, bottom: 20, right: 26)
            body.translatesAutoresizingMaskIntoConstraints = false
            let v = NSView()
            v.addSubview(body)
            NSLayoutConstraint.activate([
                body.leadingAnchor.constraint(equalTo: v.leadingAnchor), body.trailingAnchor.constraint(equalTo: v.trailingAnchor),
                body.topAnchor.constraint(equalTo: v.topAnchor), body.bottomAnchor.constraint(equalTo: v.bottomAnchor),
                body.widthAnchor.constraint(equalToConstant: 540),
            ])
            w.contentView = v
            window = w
            refresh(force: true)
            w.center()
        }
        refresh(force: true)
        if let s = drawn?.0 { log("setup window: accessibility=\(s.trusted) filter=\(s.filterRunning) login_item=\(s.loginItem) touch_id=\(s.touchID) remote=\(s.remoteApp ?? "none") viewers=\(s.viewers)") }
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Called every second; redraws only when something changed.
    func refresh(force: Bool = false) {
        guard let window, force || window.isVisible else { return }
        let s = status()
        // switched on in System Settings but still not trusted: usually a grant for an older build
        let stuck = !s.trusted && openedAccessibility.map { Date().timeIntervalSince($0) > 25 } == true
        if !force, let d = drawn, d.0 == s, d.1 == skipped, d.2 == stuck { return }
        drawn = (s, skipped, stuck)
        draw(s, stuck: stuck)
        window.title = s.setupDone ? "Check Setup" : "Set Up TailCurtain"
        body.layoutSubtreeIfNeeded()
        let top = window.frame.maxY
        window.setContentSize(NSSize(width: 540, height: body.fittingSize.height))
        window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
    }

    // MARK: the steps

    private func steps(_ s: SetupStatus, stuck: Bool) -> [Step] {
        let access = Step(
            title: "Allow \(accessName)", done: s.trusted && s.filterRunning,
            line: s.trusted ? (s.filterRunning ? "Allowed. Desk input can be blocked." : "Allowed. Starting the input filter…")
                            : "Required. This is what lets TailCurtain block the keyboard and trackpad at the desk.",
            how: ["Click Open System Settings.",
                  choosesApps ? "Allow TailCurtain and choose Override System Protections, not single apps: the curtain blocks the keyboard for all of them."
                              : "Find TailCurtain in the list and switch it on.",
                  "Confirm with Touch ID or your password. The tick here appears by itself."],
            note: stuck ? "Already switched on there? That entry is for an older build: select TailCurtain, remove it with “−”, then click the button again." : nil,
            buttons: [("Open System Settings", #selector(openAccessibility))], canSkip: false)

        var login = Step(title: "Start at Login", done: s.loginItem == .on, line: "On. The curtain comes back after a restart.")
        if s.loginItem == .switchedOff {
            login.line = "Switched off in System Settings, so after a restart the screen would stay visible."
            login.how = ["Click Open Login Items.", "In the list of background items, switch TailCurtain on. It can be listed under the developer’s name."]
            login.buttons = [("Open Login Items", #selector(openLoginItems))]
        } else if s.loginItem == .missing {
            login.line = "No login item found, so after a restart the screen would stay visible."
            login.note = "Quit TailCurtain and open it again from Applications: that adds it."
        }

        var touch = Step(title: "Unlock at the Desk", done: s.touchID != .notEnrolled || s.code, line: "")
        switch s.touchID {
        case .ready where s.code: touch.line = "Touch ID and the authenticator code are ready. At the desk, press any key, then use either."
        case .ready: touch.line = "Touch ID is ready. At the desk, press any key and touch the sensor."
        case _ where s.code: touch.line = "The authenticator code is ready. At the desk, press any key, then type the 6 digits."
        case .switchedOff: touch.line = "Touch ID is switched off in Settings. At the desk, press ⌃⌥⌘L and use your password."
        case .unavailable: touch.line = "Touch ID is not available on this Mac right now. At the desk, press ⌃⌥⌘L and use your password."
        case .notEnrolled:
            touch.line = "This Mac has no fingerprint yet."
            touch.how = ["Click Open Touch ID Settings.", "Add a fingerprint."]
            touch.note = "No Touch ID? A 6-digit code from Google Authenticator works too. Or skip this: ⌃⌥⌘L locks the Mac and your password unlocks it."
            touch.buttons = [("Open Touch ID Settings", #selector(openTouchID)), ("Use an Authenticator…", #selector(openAuthenticator))]
        }

        var remote = Step(title: "Check Your Way In", done: s.remoteApp != nil, line: "")
        if let app = s.remoteApp {
            remote.line = s.viewers > 0 ? "\(app) is running and a device is connected now."
                                        : "\(app) is running. Connect once from your other device to be sure."
        } else {
            remote.line = "No remote-desktop app is running. Without one you can only use this Mac at the desk."
            remote.how = ["Open the app you use to see this Mac from another device.", "Connect from that device and check that you can move the mouse."]
            remote.note = "Using another app? Choose it here. The app needs its own Screen Recording and \(accessName) permissions."
            remote.buttons = [("Choose App…", #selector(chooseRemote))]
        }

        var trial = Step(title: "Try It for 15 Seconds", done: s.curtainOn || s.trial?.worked == true, line: "The screen goes black, then comes back by itself.")
        if s.trialRunning { trial.line = "Running now…" }
        else if s.curtainOn { trial.line = "The curtain is on now and the screen is black." }
        else {
            if let r = s.trial { trial.line = r.summary } else if s.setupDone { trial.line = "The curtain is off now. You can try it here." }
            trial.how = ["Click Try Now. The screen goes black.",
                         s.touchID == .ready ? "Press any key, then touch the Touch ID sensor. Or just wait."
                         : s.code ? "Press any key, then type the 6 digits. Or just wait." : "Press a few keys: nothing should happen. Then wait."]
            trial.buttons = s.trusted && s.filterRunning ? [(s.trial == nil ? "Try Now" : "Try Again", #selector(tryIt))] : []
        }
        return [access, login, touch, remote, trial]
    }

    // MARK: drawing

    private func label(_ text: String, size: CGFloat = NSFont.systemFontSize, weight: NSFont.Weight = .regular,
                       color: NSColor = .labelColor, width: CGFloat? = nil) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.isSelectable = false
        l.preferredMaxLayoutWidth = width ?? textWidth
        return l
    }

    private func button(_ title: String, _ sel: Selector, main: Bool = false) -> NSButton {
        let b = NSButton(title: title, target: self, action: sel)
        b.bezelStyle = .rounded
        if main { b.keyEquivalent = "\r" }
        return b
    }

    private func column(_ views: [NSView], _ spacing: CGFloat) -> NSStackView {
        let v = NSStackView(views: views)
        v.orientation = .vertical; v.alignment = .leading; v.spacing = spacing
        return v
    }

    private func draw(_ s: SetupStatus, stuck: Bool) {
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let all = steps(s, stuck: stuck)
        let open = all.indices.filter { !all[$0].done && !skipped.contains($0) }
        let current = s.trialRunning ? nil : open.first
        let small = NSFont.smallSystemFontSize + 1

        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true
        let intro = !s.setupDone ? "Five short steps. The screen stays on until you turn the curtain on at the end."
            : open.allSatisfy({ $0 == all.count - 1 }) ? "Everything TailCurtain needs is in place." : "Something below needs your attention."
        let head = NSStackView(views: [icon, column([label(s.setupDone ? "Check setup" : "Set up TailCurtain", size: 19, weight: .semibold),
                                                     label(intro, color: .secondaryLabelColor, width: 400)], 3)])
        head.spacing = 14
        body.addArrangedSubview(head)

        for (i, step) in all.enumerated() {
            let isCurrent = i == current
            let (symbol, color): (String, NSColor) =
                step.done ? ("checkmark.circle.fill", .systemGreen)
                : skipped.contains(i) ? ("minus.circle", .tertiaryLabelColor)
                : isCurrent ? ("\(i + 1).circle.fill", .controlAccentColor) : ("\(i + 1).circle", .secondaryLabelColor)
            let mark = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: step.done ? "Done" : "Step \(i + 1)") ?? NSImage())
            mark.symbolConfiguration = .init(pointSize: 19, weight: .regular)
            mark.contentTintColor = color
            mark.translatesAutoresizingMaskIntoConstraints = false
            mark.widthAnchor.constraint(equalToConstant: 26).isActive = true

            var views: [NSView] = [label(step.title, weight: .semibold), label(step.line, size: small, color: .secondaryLabelColor)]
            if isCurrent {
                for (n, t) in step.how.enumerated() { views.append(label("\(n + 1).  \(t)", size: small)) }
                if let note = step.note { views.append(label(note, size: small, color: .secondaryLabelColor)) }
                var bs: [NSView] = step.buttons.enumerated().map { button($1.0, $1.1, main: $0 == 0) }
                if step.canSkip && i < all.count - 1 { let b = button("Skip", #selector(skip(_:))); b.tag = i; bs.append(b) }
                if !bs.isEmpty { let row = NSStackView(views: bs); row.spacing = 8; views.append(row); }
            }
            let text = column(views, 4)
            if isCurrent { text.setCustomSpacing(8, after: views[1]); if views.count > 3 { text.setCustomSpacing(9, after: views[views.count - 2]) } }
            let row = NSStackView(views: [mark, text])
            row.alignment = .top
            row.spacing = 10
            body.addArrangedSubview(row)
        }

        let line = NSBox(); line.boxType = .separator
        body.addArrangedSubview(line)
        line.widthAnchor.constraint(equalToConstant: 488).isActive = true
        let tip = label("Back at the desk: \(s.touchID == .ready || s.code ? "press any key, then \(s.touchID == .ready ? "Touch ID" : "the 6-digit code"). Or " : "")⌃⌥⌘L, then your password.", size: small, color: .secondaryLabelColor, width: 290)
        let end: NSButton
        if s.setupDone { end = button("Done", #selector(close), main: current == nil) } else {
            end = button("Turn On the Curtain", #selector(turnOn), main: current == nil)
            end.isEnabled = s.trusted && s.filterRunning && !s.trialRunning
        }
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [tip, gap, end])
        body.addArrangedSubview(foot)
        foot.widthAnchor.constraint(equalToConstant: 488).isActive = true
    }

    // MARK: actions

    @objc private func openAccessibility() {
        // the first time, let macOS ask too: that is what puts TailCurtain in the list
        if openedAccessibility == nil {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        openedAccessibility = openedAccessibility ?? Date()
        openPane("com.apple.preference.security?Privacy_Accessibility")
    }
    @objc private func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func openTouchID() { openPane("com.apple.Touch-ID-Settings.extension") }
    @objc private func openAuthenticator() { authenticatorWindow.show { [weak self] in self?.refresh(force: true) } }
    private func openPane(_ id: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(id)")!) }
    @objc private func skip(_ b: NSButton) { skipped.insert(b.tag); refresh(force: true) }
    @objc private func close() { window?.close() }

    @objc private func chooseRemote() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        guard let window else { return }
        p.beginSheetModal(for: window) { r in
            guard r == .OK, let url = p.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
            config.remoteBundle = id
            saveConfig("remote_bundle = \(id)")
            self.refresh(force: true)
        }
    }

    @objc private func tryIt() {
        curtain.startTrial { [weak self] in self?.show() }
        refresh(force: true)
    }

    @objc private func turnOn() {
        window?.close()
        config.setupDone = true
        saveConfig("setup_done = on")
        curtain.finishSetup()
        menuBar.refreshIcon()
    }
}
