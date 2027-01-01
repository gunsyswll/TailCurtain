import Cocoa
import CryptoKit

// Updates, without a framework: a hardened app without an Apple team cannot load one unless it gives up library
// validation, and this app holds the Accessibility permission.
//
// Each GitHub release carries `update.json` (version, size, SHA-256 and notes of `TailCurtain.zip`), signed with a
// key that is not on GitHub: whoever takes over the account or the connection still cannot hand out an update.

/// A release, as `update.json` describes it.
struct Release: Codable, Equatable {
    var version: String
    var minimumSystem: String
    var size: Int
    var sha256: String
    var notes: [String]

    private struct Signed: Decodable { var release: Data, signature: Data }

    /// Nothing in the file counts before its signature has been checked.
    static func read(_ file: Data, key: String) throws -> Release {
        guard let k = Data(base64Encoded: key).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }),
              let s = try? JSONDecoder().decode(Signed.self, from: file), k.isValidSignature(s.signature, for: s.release)
        else { throw Problem("The update information is not signed by TailCurtain.") }
        guard let r = try? JSONDecoder().decode(Release.self, from: s.release), wellFormed(r.version)
        else { throw Problem("The update information could not be read.") }
        return r
    }

    /// Goes into a web address, so digits and dots only.
    static func wellFormed(_ v: String) -> Bool { v.range(of: #"^\d{1,4}(\.\d{1,4}){1,2}$"#, options: .regularExpression) != nil }
    func isNewer(than v: String) -> Bool { version.compare(v, options: .numeric) == .orderedDescending }

    var runsHere: Bool {
        let p = minimumSystem.split(separator: ".").map { Int($0) ?? 0 }
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: p.first ?? 0, minorVersion: p.count > 1 ? p[1] : 0, patchVersion: p.count > 2 ? p[2] : 0))
    }
}

struct Problem: LocalizedError {
    let text: String
    init(_ t: String) { text = t }
    var errorDescription: String? { text }
}

/// What the old version leaves for the new one. It also counts the starts: a version that keeps crashing is undone.
struct Handover: Codable {
    var from: String, to: String
    var starts = 0
    var undone = false
    var at: Date
    var paused: Bool, pausedByDesk: Bool, pauseUntil: Date?

    static let folder = home.appendingPathComponent("Library/Application Support/TailCurtain")
    static let file = folder + "/update.json"
    static let previous = folder + "/previous.app"

    func write() -> Bool {
        try? FileManager.default.createDirectory(atPath: Self.folder, withIntermediateDirectories: true)
        return (try? JSONEncoder().encode(self).write(to: URL(fileURLWithPath: Self.file), options: .atomic)) != nil
    }
    static func clear() { for f in [file, previous] { try? FileManager.default.removeItem(atPath: f) } }

    /// First thing at every start.
    static func take() -> Handover? {
        guard let d = FileManager.default.contents(atPath: file) else { return nil }
        guard var h = try? JSONDecoder().decode(Handover.self, from: d), h.undone ? h.from == appVersion : h.to == appVersion else { clear(); return nil }
        if h.undone { clear(); return h }
        h.starts += 1
        if h.starts > 3, FileManager.default.fileExists(atPath: previous) {
            log("update: \(h.to) keeps stopping, going back to \(h.from)")
            h.undone = true
            if h.write(), exchange(previous, Bundle.main.bundlePath) { exit(75) }   // launchd starts the old one
            log("update: could not go back: \(String(cString: strerror(errno)))")
            clear()
            return nil
        }
        _ = h.write()
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { clear(); log("update: \(appVersion) runs well, \(h.from) deleted") }
        return h
    }
}

/// Both names change in one step: there is no moment without an app.
func exchange(_ a: String, _ b: String) -> Bool { renamex_np(a, b, UInt32(RENAME_SWAP)) == 0 }

final class Updater {
    enum State: Equatable {
        case idle, checking, upToDate, failed(String)
        case available(Release), downloading(Release)
        case ready(Release, sameSigner: Bool)   // downloaded and checked
    }
    private(set) var state = State.idle { didSet { if state != oldValue { onChange() } } }
    var onChange: () -> Void = {}

    static let website = "https://github.com/gunsyswll/TailCurtain"
    private static let publicKey = "cr4xKcdecI50SA2kjgXueSFysreRfLD6fld034Rgz/0="
    #if TEST_HOOKS
    private let site = env["TC_UPDATE_SITE"] ?? Updater.website
    private let key = env["TC_UPDATE_KEY"] ?? Updater.publicKey     // not in one `let`: Swift 6.4 then uses the first default for both
    private let firstCheck: TimeInterval = env["TC_UPDATE_SITE"] == nil ? 60 : 3
    #else
    private let site = Updater.website, key = Updater.publicKey
    private let firstCheck: TimeInterval = 60
    #endif

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral   // no cookies, nothing kept
        c.httpAdditionalHeaders = ["User-Agent": "TailCurtain/\(appVersion)"]
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()
    private let memory = UserDefaults.standard
    private let started = Date()
    private var lastTry = Date.distantPast, pause: TimeInterval = 0     // the first check comes soon after the start
    private var staged: URL?                    // the unpacked, checked new version
    private var installWhenReady = false        // somebody pressed Install
    private var notByItself: String?            // this version needs a person: another signer, or a failed try

    var lastCheck: Date? { memory.object(forKey: "lastUpdateCheck") as? Date }
    var skipped: String? { get { memory.string(forKey: "skippedVersion") } set { memory.set(newValue, forKey: "skippedVersion") } }
    var busy: Bool { switch state { case .checking, .downloading: return true; default: return false } }
    var offer: Release? { switch state { case .available(let r), .ready(let r, _): return r; default: return nil } }

    /// Once a second.
    func tick() {
        guard config.setupDone, !busy, started.timeIntervalSinceNow < -firstCheck else { return }
        if config.installUpdates, let r = offer, r.version != skipped, r.version != notByItself {
            if case .ready = state { if canRestartUnseen { install() } } else { download(r) }
            return
        }
        // once per version, when somebody is at the desk; the menu has it all the time
        if let r = offer, r.version != skipped, r.version != memory.string(forKey: "shownVersion"), curtain.pausedByDesk, canRestartUnseen {
            memory.set(r.version, forKey: "shownVersion")
            menuBar.updateWindow.show(quietly: true)
        }
        if config.checkUpdates, lastTry.timeIntervalSinceNow < -pause { check() }
    }

    /// The display and the input are free for a second while the app restarts. By itself it only does that while
    /// they are free anyway, and not under the hands of somebody using one of its windows.
    private var canRestartUnseen: Bool {
        (curtain.tap == nil || curtain.paused) && !curtain.prompting && curtain.trial == nil && !curtain.locking
            && !menuBar.isOpen && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    func check(asked: Bool = false) {
        guard !busy else { return }
        let before = state
        lastTry = Date(); pause = 24 * 3600
        state = .checking
        session.dataTask(with: URL(string: site + "/releases/latest/download/update.json")!) { data, answer, error in
            let result = Result<Release, Error> { try Release.read(Self.body(data, answer, error), key: self.key) }
            DispatchQueue.main.async {
                switch result {
                case .success(let r):
                    self.memory.set(Date(), forKey: "lastUpdateCheck")
                    let new = r.isNewer(than: appVersion)
                    log("update check: newest is \(r.version)\(!new ? ", up to date" : r.runsHere ? "" : ", needs macOS \(r.minimumSystem)")")
                    if !asked, new, r.version == self.skipped { self.state = before; return }   // not offered again
                    self.state = !new ? .upToDate : r.runsHere ? .available(r) : .failed("TailCurtain \(r.version) needs macOS \(r.minimumSystem) or later.")
                case .failure(let e):
                    log("update check failed: \(e.localizedDescription)")
                    self.pause = 6 * 3600
                    self.state = asked ? .failed(e.localizedDescription) : .idle
                }
            }
        }.resume()
    }

    private static func body(_ data: Data?, _ answer: URLResponse?, _ error: Error?) throws -> Data {
        if let error { throw error }
        if let code = (answer as? HTTPURLResponse)?.statusCode, code != 200 { throw Problem("GitHub answered with error \(code).") }
        guard let data else { throw Problem("GitHub sent nothing.") }
        return data
    }

    /// Install was pressed. Asks again when the new version has another signer: see `UpdateWindow`.
    func installNow() {
        switch state {
        case .available(let r): installWhenReady = true; download(r)
        case .ready: install()
        default: break
        }
    }

    private func download(_ r: Release) {
        state = .downloading(r)
        session.dataTask(with: URL(string: site + "/releases/download/v\(r.version)/TailCurtain.zip")!) { data, answer, error in
            let result = Result<(URL, Bool), Error> { try Self.unpack(Self.body(data, answer, error), r) }
            DispatchQueue.main.async {
                let asked = self.installWhenReady
                self.installWhenReady = false
                switch result {
                case .success(let (app, same)):
                    log("update: \(r.version) downloaded and checked\(same ? "" : ", signed differently from this copy")")
                    self.staged = app
                    if !same { self.notByItself = r.version }
                    self.state = .ready(r, sameSigner: same)
                    if asked && same { self.install() }
                case .failure(let e):
                    log("update: \(r.version) not installed: \(e.localizedDescription)")
                    self.notByItself = r.version
                    self.state = asked ? .failed(e.localizedDescription) : .available(r)
                }
            }
        }.resume()
    }

    /// Off the main thread. Returns the new app, next to the old one's disk so that they can trade places, and whether
    /// macOS will see it as the same app and keep its permissions.
    private static func unpack(_ zip: Data, _ r: Release) throws -> (URL, Bool) {
        guard zip.count == r.size, SHA256.hash(data: zip).map({ String(format: "%02x", $0) }).joined() == r.sha256
        else { throw Problem("The download is damaged.") }
        let fm = FileManager.default
        let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
        do {
            let file = dir.appendingPathComponent("update.zip"), app = dir.appendingPathComponent("TailCurtain.app")
            try zip.write(to: file)
            guard run("/usr/bin/ditto", ["-x", "-k", file.path, dir.path]) != nil else { throw Problem("The download could not be unpacked.") }
            try? fm.removeItem(at: file)
            var code: SecStaticCode?, mine: SecCode?, myStatic: SecStaticCode?, rule: SecRequirement?
            let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code, SecStaticCodeCheckValidity(code, strict, nil) == errSecSuccess,
                  let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                  info["CFBundleIdentifier"] as? String == Launch.label, info["CFBundleShortVersionString"] as? String == r.version
            else { throw Problem("The download is not TailCurtain \(r.version).") }
            // does it start on this macOS at all?
            guard run(app.appendingPathComponent("Contents/MacOS/tailcurtain").path, ["--help"])?.hasPrefix("TailCurtain \(r.version)\n") == true
            else { throw Problem("TailCurtain \(r.version) does not start on this Mac.") }
            let same = SecCodeCopySelf([], &mine) == errSecSuccess && SecCodeCopyStaticCode(mine!, [], &myStatic) == errSecSuccess
                && SecCodeCopyDesignatedRequirement(myStatic!, [], &rule) == errSecSuccess && SecStaticCodeCheckValidity(code, strict, rule) == errSecSuccess
            return (app, same)
        } catch { try? fm.removeItem(at: dir); throw error }
    }

    /// The output, or nil if it failed or took longer than 10 seconds.
    private static func run(_ program: String, _ args: [String]) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if p.isRunning { p.terminate() } }
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        p.waitUntilExit()
        return p.terminationStatus == 0 ? text : nil
    }

    private func install() {
        guard case .ready(let r, _) = state, let staged, !curtain.prompting else { return }
        let app = Bundle.main.bundlePath, fm = FileManager.default
        let note = Handover(from: appVersion, to: r.version, at: Date(), paused: curtain.paused, pausedByDesk: curtain.pausedByDesk, pauseUntil: curtain.menuPauseUntil)
        Handover.clear()
        guard note.write(), exchange(staged.path, app) else {
            let why = String(cString: strerror(errno))
            log("update: could not replace \(app): \(why)")
            Handover.clear()
            try? fm.removeItem(at: staged.deletingLastPathComponent())
            notByItself = r.version
            state = .failed("TailCurtain could not replace itself in \((app as NSString).deletingLastPathComponent) (\(why)).")
            return
        }
        // the old version is where the new one was; kept until the new one has run for a minute
        if (try? fm.moveItem(atPath: staged.path, toPath: Handover.previous)) == nil { log("update: the old version could not be kept") }
        try? fm.removeItem(at: staged.deletingLastPathComponent())
        log("update: \(appVersion) → \(r.version), restarting")
        // No restoreDisplays(): if the curtain is on, the backlight stays off until the new version has it.
        if env["XPC_SERVICE_NAME"] == Launch.label { exit(75) }   // not 0: launchd starts it again at once
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; exec /usr/bin/open \"$0\"", app]
        try? p.run()
        exit(0)
    }

    /// At the start, with what `Handover.take` found.
    func begin(_ h: Handover?) {
        guard let h else { return }
        if h.undone {
            skipped = h.to
            state = .failed("TailCurtain \(h.to) kept stopping on this Mac. You have \(h.from) again.")
        } else {
            log("update: now \(h.to), was \(h.from)")
        }
        // whoever had the desk keeps it
        guard h.paused, h.at.timeIntervalSinceNow > -120, config.setupDone else { return }
        curtain.pausedByDesk = h.pausedByDesk
        curtain.menuPauseUntil = h.pauseUntil
        curtain.lastDeskInput = Date()
        curtain.paused = true
        writeState("paused")
    }
}

/// One window for the whole way: checking, nothing new, the offer, the download, a failure.
final class UpdateWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let title = NSTextField(wrappingLabelWithString: ""), text = NSTextField(wrappingLabelWithString: "")
    private let notes = NSTextField(wrappingLabelWithString: ""), bar = NSProgressIndicator()
    private let auto = NSButton(checkboxWithTitle: "Install updates automatically from now on", target: nil, action: nil)
    private let skip = NSButton(title: "Skip This Version", target: nil, action: nil)
    private let later = NSButton(title: "Later", target: nil, action: nil), go = NSButton(title: "", target: nil, action: nil)
    private let width: CGFloat = 380

    /// `quietly`: in front, but without taking the keyboard from the app in use.
    func show(quietly: Bool = false) {
        if window == nil { build() }
        refresh()
        if quietly { window?.orderFrontRegardless(); return }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        text.textColor = .secondaryLabelColor
        for l in [title, text, notes] {
            l.preferredMaxLayoutWidth = width
            l.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        bar.isIndeterminate = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: width).isActive = true
        for (b, s) in [(skip, #selector(skipClicked)), (later, #selector(laterClicked)), (go, #selector(goClicked)), (auto, #selector(autoClicked))] { b.target = self; b.action = s }
        later.keyEquivalent = "\u{1b}"
        go.keyEquivalent = "\r"
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [skip, gap, later, go])
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: width).isActive = true
        let right = NSStackView(views: [title, text, notes, bar, auto, buttons])
        right.orientation = .vertical
        right.alignment = .leading
        right.spacing = 10
        right.setCustomSpacing(4, after: title)
        right.setCustomSpacing(18, after: auto)
        right.translatesAutoresizingMaskIntoConstraints = false
        let all = NSView()
        all.addSubview(icon); all.addSubview(right)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: all.leadingAnchor, constant: 24),
            icon.topAnchor.constraint(equalTo: all.topAnchor, constant: 20),
            right.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 18),
            right.trailingAnchor.constraint(equalTo: all.trailingAnchor, constant: -24),
            right.topAnchor.constraint(equalTo: all.topAnchor, constant: 22),
            right.bottomAnchor.constraint(equalTo: all.bottomAnchor, constant: -20),
        ])
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Software Update"
        w.contentView = all
        w.isReleasedWhenClosed = false
        w.delegate = self
        window = w
    }

    func refresh() {
        guard let window else { return }
        var (t, s, list, action, close) = ("", "", [String](), "", "Close")
        var offering = false
        switch updater.state {
        case .idle, .checking: t = "Checking for updates…"
        case .upToDate: t = "TailCurtain is up to date"; s = "Version \(appVersion) is the newest."; action = "OK"
        case .downloading(let r): t = "Installing TailCurtain \(r.version)…"; s = "TailCurtain restarts by itself."
        case .failed(let why): t = "No update was installed"; s = why; action = "Open Download Page"
        case .ready(let r, sameSigner: false):
            t = "macOS will ask for the permission again"
            s = "TailCurtain \(r.version) is signed differently from this copy, for example because you built this one yourself. After the update the curtain stays off until you allow it again; the setup window opens and takes you there."
            action = "Install Anyway"; close = "Cancel"
        case .available(let r), .ready(let r, _):
            t = "TailCurtain \(r.version) is available"
            s = "You have \(appVersion)." + (curtain.curtained ? " The curtain is on: while TailCurtain restarts, the desktop can show for about a second." : "")
            list = r.notes; action = "Install Update"; close = "Later"; offering = true
        }
        title.stringValue = t
        text.stringValue = s
        let hanging = NSMutableParagraphStyle()
        hanging.headIndent = 14
        hanging.tabStops = [NSTextTab(textAlignment: .left, location: 14)]
        hanging.paragraphSpacing = 4
        notes.attributedStringValue = NSAttributedString(string: list.map { "•\t" + $0 }.joined(separator: "\n"), attributes: [
            .paragraphStyle: hanging, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor])
        go.title = action
        later.title = close
        text.isHidden = s.isEmpty
        notes.isHidden = list.isEmpty
        skip.isHidden = !offering
        auto.isHidden = !offering
        auto.state = config.installUpdates ? .on : .off
        go.isHidden = action.isEmpty
        later.isHidden = action == "OK"
        bar.isHidden = !(updater.busy || updater.state == .idle)
        if bar.isHidden { bar.stopAnimation(nil) } else { bar.startAnimation(nil) }
        // resize around the top edge
        let top = window.isVisible ? window.frame.maxY : nil
        window.contentView!.layoutSubtreeIfNeeded()
        window.setContentSize(window.contentView!.fittingSize)
        if let top { window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top)) } else { window.center() }
    }

    @objc private func goClicked() {
        switch updater.state {
        case .failed: NSWorkspace.shared.open(URL(string: Updater.website + "/releases/latest")!); window?.close()
        case .upToDate: window?.close()
        default: updater.installNow()
        }
    }
    @objc private func laterClicked() { window?.close() }
    @objc private func skipClicked() { updater.skipped = updater.offer?.version; window?.close() }
    @objc private func autoClicked() { config.installUpdates = auto.state == .on; saveConfig("install_updates = \(config.installUpdates ? "on" : "off")"); menuBar.settings.refresh() }
}
