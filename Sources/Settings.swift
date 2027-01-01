import Cocoa

// Settings window (menu → Settings…, ⌘,), laid out like a standard macOS settings window: toolbar
// tabs, "Label:" column on the left, checkboxes with a grey explanation underneath. Each change is
// written to ~/.config/tailcurtain/config and applied at once; the file stays the single source.

final class SettingsWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private var window: NSWindow?
    private var fields: [String: NSTextField] = [:]
    private var boxes: [String: NSButton] = [:]
    private let codeStatus = NSTextField(labelWithString: "")
    private var codeButton: NSButton?
    private let updateStatus = NSTextField(wrappingLabelWithString: "")
    private var updateButton: NSButton?
    private let tabs = NSTabViewController()

    func show(about: Bool = false) {
        if window == nil { build() }
        // the menu leads to About; Settings… does not stay there
        let last = tabs.tabViewItems.count - 1
        if about { tabs.selectedTabViewItemIndex = last } else if window?.isVisible == false, tabs.selectedTabViewItemIndex == last { tabs.selectedTabViewItemIndex = 0 }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)   // no field pre-selected
    }

    // MARK: building blocks

    private let rightWidth: CGFloat = 380

    private func checkbox(_ key: String, _ title: String) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: #selector(ticked(_:)))
        b.identifier = NSUserInterfaceItemIdentifier(key)
        boxes[key] = b
        return b
    }

    private func note(_ text: String) -> NSView {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        l.textColor = .secondaryLabelColor
        l.preferredMaxLayoutWidth = rightWidth - 20
        return indent(l)
    }

    private func noteFlat(_ text: String) -> NSView {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        l.textColor = .secondaryLabelColor
        l.preferredMaxLayoutWidth = rightWidth
        return l
    }

    private func indent(_ v: NSView, by x: CGFloat = 20) -> NSView {
        let s = NSStackView(views: [v])
        s.edgeInsets = NSEdgeInsets(top: 0, left: x, bottom: 0, right: 0)
        return s
    }

    private func field(_ key: String, width: CGFloat, placeholder: String = "") -> NSTextField {
        let f = NSTextField(string: "")
        f.placeholderString = placeholder
        f.identifier = NSUserInterfaceItemIdentifier(key)
        f.target = self; f.action = #selector(edited(_:)); f.delegate = self
        f.translatesAutoresizingMaskIntoConstraints = false
        f.widthAnchor.constraint(equalToConstant: width).isActive = true
        fields[key] = f
        return f
    }

    /// "before [ field ] after", indented under the checkbox it belongs to
    private func inline(_ before: String, _ f: NSTextField, _ after: String, indentBy x: CGFloat = 20) -> NSView {
        var views: [NSView] = []
        if !before.isEmpty { views.append(NSTextField(labelWithString: before)) }
        views.append(f)
        if !after.isEmpty { views.append(NSTextField(labelWithString: after)) }
        let s = NSStackView(views: views)
        s.spacing = 6
        s.alignment = .firstBaseline
        return indent(s, by: x)
    }

    private func column(_ views: [NSView], spacing: CGFloat = 6) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = spacing
        return s
    }

    private func button(_ title: String, _ sel: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: sel)
        b.bezelStyle = .rounded
        b.controlSize = .regular
        return b
    }

    /// One tab: rows of ("Label:", controls), label column right-aligned like System Settings' older panes.
    private func page(_ rows: [(String, NSView)]) -> NSViewController {
        let grid = NSGridView(views: rows.map { [NSTextField(labelWithString: $0.0.isEmpty ? "" : $0.0 + ":"), $0.1] })
        grid.rowSpacing = 18
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        grid.column(at: 1).width = rightWidth
        grid.translatesAutoresizingMaskIntoConstraints = false
        let v = NSView()
        v.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 30),
            grid.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -30),
            grid.topAnchor.constraint(equalTo: v.topAnchor, constant: 24),
            grid.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -24),
        ])
        let vc = NSViewController()
        vc.view = v
        vc.preferredContentSize = v.fittingSize
        return vc
    }

    private func tab(_ vc: NSViewController, _ title: String, _ symbol: String) -> NSTabViewItem {
        vc.title = title   // the window title follows the selected tab
        let t = NSTabViewItem(viewController: vc)
        t.label = title
        t.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return t
    }

    // MARK: window

    private func build() {
        let code = button("Set Up…", #selector(authenticatorClicked))
        codeButton = code
        let codeRow = NSStackView(views: [codeStatus, code])
        codeRow.spacing = 10
        codeRow.alignment = .firstBaseline
        let general = page([
            ("Desk", column([
                checkbox("touch_id", "Unlock with Touch ID"),
                note("A key or trackpad touch at the desk opens a Touch ID prompt on the cover."),
            ])),
            ("Authenticator", column([
                codeRow,
                noteFlat("Unlock at the desk with the 6-digit code from Google Authenticator or a similar app. Only digits, Delete, Return and esc are read there. Five wrong codes stop it for a while."),
            ])),
            ("Unlock prompt", column([
                inline("Closes after", field("prompt_timeout", width: 50), "seconds", indentBy: 0),
            ])),
            ("After unlocking", column([
                inline("Curtain returns after", field("pause_idle", width: 50), "minutes without desk input", indentBy: 0),
            ])),
            ("Shortcuts", column([
                checkbox("block_system_shortcuts", "Block system shortcuts"),
                note("Catch desk input before macOS acts on it: screenshots (⇧⌘3/4/5), Force Quit, Spotlight, Mission Control."),
            ])),
            ("Cover", column([
                checkbox("show_cover_message", "Show a message on the cover"),
                indent(field("cover_message", width: rightWidth - 20, placeholder: "e.g. Server at work, please do not touch")),
            ])),
            ("Menu bar", column([
                checkbox("tail_wag", "Let the cat move while the curtain is paused"),
                note("Stays still when Reduce Motion is on in System Settings."),
            ])),
            ("Setup", column([
                button("Check Setup…", #selector(checkSetup)),
                noteFlat("The permission, the login item, Touch ID and your remote app, step by step, with a 15-second trial."),
            ])),
        ])
        let alerts = page([
            ("Desk alerts", column([
                checkbox("desk_alerts", "Run a command when someone uses the desk"),
                note("Sent when someone touches the desk, unlocks it, fails to unlock it, uses ⌃⌥⌘L, or types there while a password field is open. Also when a screen does not go black."),
                note("At most one alert of each kind every 5 minutes."),
            ])),
            ("Command", column([
                field("notify_command", width: rightWidth, placeholder: "/path/to/script"),
                noteFlat("A script or program of yours. It gets the message as its only argument."),
                NSStackView(views: [button("Choose…", #selector(chooseCommand)), button("Send Test Alert", #selector(testAlert))]),
            ])),
        ])
        let remote = page([
            ("Remote app", column([
                field("remote_bundle", width: 260, placeholder: "com.example.app"),
                note("Bundle ID of the remote-desktop app whose viewers the menu counts. The curtain does not depend on it."),
            ])),
            ("Port", column([field("remote_port", width: 80)])),
            ("Diagnostics", column([
                checkbox("learn", "Log input sources"),
                note("Write each new kind of input and its sender to the log. Use once on a new Mac to check the filter."),
                indent(NSStackView(views: [button("Show Log", #selector(showLogFile)), button("Open Settings File", #selector(openFile))])),
            ])),
        ])
        let check = button("Check Now", #selector(updateClicked))
        updateButton = check
        updateStatus.preferredMaxLayoutWidth = rightWidth
        let updates = page([
            ("Updates", column([
                checkbox("check_updates", "Check for updates automatically"),
                note("At the start and once a day, from GitHub. Only this version number is sent."),
                checkbox("install_updates", "Install updates automatically"),
                note("Only while the curtain is open, because TailCurtain restarts for a second. While it is closed the update waits in the menu."),
            ])),
            ("This Mac", column([updateStatus, check], spacing: 10)),
        ])
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true
        let name = NSTextField(labelWithString: "TailCurtain")
        name.font = .systemFont(ofSize: 20, weight: .semibold)
        let version = NSTextField(labelWithString: "Version \(appVersion)")
        version.textColor = .secondaryLabelColor
        let blurb = NSTextField(wrappingLabelWithString: "Lock the desk, not the Mac. The local screen stays black and desk input is blocked; remote-desktop and automation input passes. Quitting or a crash gives the display back.")
        blurb.alignment = .center
        blurb.textColor = .secondaryLabelColor
        blurb.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        blurb.translatesAutoresizingMaskIntoConstraints = false
        blurb.widthAnchor.constraint(equalToConstant: 340).isActive = true
        let aboutStack = NSStackView(views: [icon, name, version, blurb, button("GitHub", #selector(openGitHub))])
        aboutStack.orientation = .vertical
        aboutStack.alignment = .centerX
        aboutStack.spacing = 8
        aboutStack.setCustomSpacing(14, after: version)
        aboutStack.setCustomSpacing(16, after: blurb)
        aboutStack.translatesAutoresizingMaskIntoConstraints = false
        let aboutView = NSView()
        aboutView.addSubview(aboutStack)
        NSLayoutConstraint.activate([
            aboutStack.centerXAnchor.constraint(equalTo: aboutView.centerXAnchor),
            aboutStack.topAnchor.constraint(equalTo: aboutView.topAnchor, constant: 24),
            aboutStack.bottomAnchor.constraint(equalTo: aboutView.bottomAnchor, constant: -24),
            aboutView.widthAnchor.constraint(equalToConstant: 440),
        ])
        let about = NSViewController()
        about.view = aboutView
        about.preferredContentSize = aboutView.fittingSize

        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab(general, "General", "gearshape"))
        tabs.addTabViewItem(tab(alerts, "Alerts", "bell"))
        tabs.addTabViewItem(tab(remote, "Remote", "display"))
        tabs.addTabViewItem(tab(updates, "Updates", "arrow.triangle.2.circlepath"))
        tabs.addTabViewItem(tab(about, "About", "info.circle"))

        let w = NSWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable]
        w.toolbarStyle = .preference
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
    }

    /// Fill the controls from the current settings.
    func refresh() {
        let on: [String: Bool] = ["touch_id": config.touchID, "block_system_shortcuts": config.blockSystemShortcuts,
                                  "show_cover_message": config.showCoverMessage, "desk_alerts": config.deskAlerts,
                                  "tail_wag": config.tailWag, "learn": config.learn,
                                  "check_updates": config.checkUpdates, "install_updates": config.installUpdates]
        for (k, b) in boxes { b.state = on[k] == true ? .on : .off }
        let text: [String: String] = [
            "prompt_timeout": "\(Int(config.promptTimeout))",
            "pause_idle": minutes(config.pauseIdle),
            "cover_message": config.coverMessage,
            "notify_command": config.notifyCommand,
            "remote_bundle": config.remoteBundle,
            "remote_port": "\(config.remotePort)",
        ]
        for (k, f) in fields where f.currentEditor() == nil { f.stringValue = text[k] ?? "" }
        fields["cover_message"]?.isEnabled = config.showCoverMessage
        fields["prompt_timeout"]?.isEnabled = config.touchID || authenticator.enabled
        codeStatus.stringValue = authenticator.enabled ? "On" : "Not set up"
        codeButton?.title = authenticator.enabled ? "Remove…" : "Set Up…"
        boxes["install_updates"]?.isEnabled = config.checkUpdates
        let (status, offer): (String, Bool) = {
            switch updater.state {
            case .checking: return ("Checking…", false)
            case .downloading(let r): return ("Installing \(r.version)…", false)
            case .available(let r), .ready(let r, _): return ("TailCurtain \(r.version) is available. You have \(appVersion).", true)
            case .failed(let why): return (why, false)
            case .upToDate, .idle: return ("TailCurtain \(appVersion)" + (updater.state == .upToDate ? " is up to date." : "."), false)
            }
        }()
        updateStatus.stringValue = status + (updater.lastCheck.map { "\nLast checked \(day($0))." } ?? "")
        updateButton?.title = offer ? "Install Update…" : "Check Now"
        updateButton?.isEnabled = !updater.busy
    }

    private func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateStyle = .medium; f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f.string(from: d).replacingOccurrences(of: "Today", with: "today").replacingOccurrences(of: "Yesterday", with: "yesterday")
    }

    private func minutes(_ seconds: Double) -> String {
        let m = seconds / 60
        return m == m.rounded() ? "\(Int(m))" : String(format: "%.1f", m)
    }

    // MARK: actions

    @objc private func ticked(_ b: NSButton) {
        let v = b.state == .on
        switch b.identifier?.rawValue {
        case "touch_id": config.touchID = v
        case "block_system_shortcuts": config.blockSystemShortcuts = v
        case "show_cover_message": config.showCoverMessage = v
        case "desk_alerts": config.deskAlerts = v
        case "tail_wag": config.tailWag = v
        case "learn": config.learn = v
        case "check_updates": config.checkUpdates = v
        case "install_updates": config.installUpdates = v
        default: return
        }
        commit("\(b.identifier!.rawValue) = \(v ? "on" : "off")")
    }

    @objc private func edited(_ f: NSTextField) {
        let key = f.identifier?.rawValue ?? ""
        let s = f.stringValue.trimmingCharacters(in: .whitespaces)
        let before = config
        switch key {
        case "prompt_timeout": if let v = Double(s) { config.promptTimeout = min(max(v, 5), 300) }
        case "pause_idle": if let v = Double(s) { config.pauseIdle = min(max(v, 0.5), 24 * 60) * 60 }
        case "cover_message": config.coverMessage = s
        case "notify_command": config.notifyCommand = (s as NSString).expandingTildeInPath
        case "remote_bundle": if !s.isEmpty { config.remoteBundle = s }
        case "remote_port": if let v = Int32(s), v > 0 { config.remotePort = v }
        default: return
        }
        if "\(before)" != "\(config)" { commit("\(key) changed") }
        refresh()   // shows the clamped value, or puts back an invalid entry
    }

    func controlTextDidEndEditing(_ n: Notification) {
        if let f = n.object as? NSTextField { edited(f) }
    }

    private func commit(_ what: String) {
        saveConfig(what)
        curtain.apply()
        refresh()
    }

    @objc private func authenticatorClicked() {
        guard authenticator.enabled else { authenticatorWindow.show { [weak self] in self?.refresh() }; return }
        guard let w = window else { return }
        let a = NSAlert()
        a.messageText = "Remove the authenticator code?"
        a.informativeText = "Codes stop working at the desk at once. Delete the TailCurtain entry in the phone app too."
        a.addButton(withTitle: "Remove")
        a.addButton(withTitle: "Cancel")
        a.beginSheetModal(for: w) { r in
            guard r == .alertFirstButtonReturn else { return }
            let gone = authenticator.remove()
            self.refresh()
            if gone { return }
            let b = NSAlert()
            b.alertStyle = .warning
            b.messageText = "The key is still in the keychain"
            b.informativeText = "Codes are off now but would work again after a restart. Open Keychain Access, search for “TailCurtain authenticator key” and delete it."
            DispatchQueue.main.async { b.beginSheetModal(for: w) }
        }
    }

    @objc private func updateClicked() { if updater.offer != nil { menuBar.showUpdate() } else { updater.check(asked: true) } }

    @objc private func chooseCommand() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        guard let w = window else { return }
        p.beginSheetModal(for: w) { r in
            guard r == .OK, let url = p.url else { return }
            config.notifyCommand = url.path
            self.commit("notify_command changed")
        }
    }

    @objc private func testAlert() {
        guard !config.notifyCommand.isEmpty else { NSSound.beep(); return }
        let rc = runCommand(config.notifyCommand, ["TailCurtain test alert from Settings at \(clock(Date()))."])
        if rc == 0 { log("test alert sent from Settings") } else { log("test alert failed: \(String(cString: strerror(rc)))"); NSSound.beep() }
    }

    @objc private func openFile() {
        if !FileManager.default.fileExists(atPath: configFile) { config.save() }
        NSWorkspace.shared.open(URL(fileURLWithPath: configFile))
    }
    @objc private func showLogFile() { NSWorkspace.shared.open(URL(fileURLWithPath: logFile)) }
    @objc private func openGitHub() { NSWorkspace.shared.open(URL(string: Updater.website)!) }
    @objc private func checkSetup() { setup.show() }

    func windowWillClose(_ n: Notification) { window?.makeFirstResponder(nil) }   // commit a field being edited
}

/// Ask for a custom pause length in minutes. nil = cancelled.
func askPauseMinutes() -> Double? {
    let a = NSAlert()
    a.messageText = "Pause the curtain"
    a.informativeText = "Minutes until the curtain comes back (1 to 1440)."
    let f = NSTextField(string: "60")
    f.frame = NSRect(x: 0, y: 0, width: 120, height: 24)
    a.accessoryView = f
    a.addButton(withTitle: "Pause")
    a.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    a.window.initialFirstResponder = f
    guard a.runModal() == .alertFirstButtonReturn, let v = Double(f.stringValue.trimmingCharacters(in: .whitespaces)), v > 0 else { return nil }
    return min(v, 1440)
}
