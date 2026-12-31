import Cocoa
import CoreImage.CIFilterBuiltins
import CryptoKit
import Security

// Desk unlock with a 6-digit code from Google Authenticator or any other TOTP app (RFC 6238: SHA-1,
// 6 digits, 30 s). Works offline. The digits are read from the input tap, so they never reach
// another app, and nothing else typed at the desk is let through. Off until someone scans the QR code
// in Settings and proves it with a correct code. The key lives in the login keychain.

enum TOTP {
    static func code(_ secret: Data, step: UInt64) -> String {
        let counter = withUnsafeBytes(of: step.bigEndian) { Data($0) }
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: counter, using: SymmetricKey(data: secret)))
        let o = Int(mac[19] & 0x0f)
        let n = (UInt32(mac[o] & 0x7f) << 24) | (UInt32(mac[o + 1]) << 16) | (UInt32(mac[o + 2]) << 8) | UInt32(mac[o + 3])
        return String(format: "%06u", n % 1_000_000)
    }

    static func step(_ d: Date) -> UInt64 { UInt64(max(0, d.timeIntervalSince1970) / 30) }

    /// The 30-second step a code belongs to. One step either way allows for clock drift and slow typing.
    static func match(_ code: String, _ secret: Data, _ now: Date) -> UInt64? {
        let s = step(now)
        return [s, s &- 1, s + 1].first { self.code(secret, step: $0) == code }
    }

    static func base32(_ d: Data) -> String {
        let abc = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var out = "", buffer = 0, bits = 0
        for b in d {
            buffer = (buffer << 8 | Int(b)) & 0xffff; bits += 8
            while bits >= 5 { bits -= 5; out.append(abc[(buffer >> bits) & 31]) }
        }
        if bits > 0 { out.append(abc[(buffer << (5 - bits)) & 31]) }
        return out
    }

    /// What the QR code holds.
    static func uri(_ secret: Data, name: String) -> String {
        let n = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "Mac"
        return "otpauth://totp/TailCurtain:\(n)?secret=\(base32(secret))&issuer=TailCurtain&algorithm=SHA1&digits=6&period=30"
    }
}

/// The key in the login keychain. macOS ties it to this app's signature.
enum KeyStore {
    static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "local.tailcurtain") + ".authenticator",
        kSecAttrAccount as String: "desk-unlock",
    ]

    static func exists() -> Bool { SecItemCopyMatching(item as CFDictionary, nil) == errSecSuccess }

    static func read() -> (Data?, OSStatus) {
        // Never let macOS put up a "wants to use your keychain" panel: nobody could answer it behind the
        // curtain. A build with another signature gets an error here and has to be set up again.
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(true) }
        var q = item, out: CFTypeRef?
        q[kSecReturnData as String] = true
        let rc = SecItemCopyMatching(q as CFDictionary, &out)
        return (rc == errSecSuccess ? out as? Data : nil, rc)
    }

    static func write(_ d: Data) -> OSStatus {
        _ = delete()
        var q = item
        q[kSecValueData as String] = d
        q[kSecAttrLabel as String] = "TailCurtain authenticator key"
        return SecItemAdd(q as CFDictionary, nil)
    }

    /// SecItemDelete refuses (-25244) when an earlier build made the item, even with the same certificate:
    /// the key would stay and work again after a restart. The older call deletes it.
    static func delete() -> OSStatus {
        var q = item, out: CFTypeRef?
        q[kSecReturnRef as String] = true
        let rc = SecItemCopyMatching(q as CFDictionary, &out)
        guard rc == errSecSuccess, let ref = out else { return rc }
        return SecKeychainItemDelete(ref as! SecKeychainItem)
    }
}

final class Authenticator {
    enum Answer: Equatable { case ok, alreadyUsed, wrong(left: Int), blocked(until: Date) }
    static let tries = 5

    private(set) var secret: Data?
    private var lastStep: UInt64 = 0      // a code works once
    private var wrong = 0, rounds = 0
    private var blocked: Date?

    var enabled: Bool { secret != nil }

    func load() {
        let (d, rc) = KeyStore.read()
        secret = d
        if d == nil && rc != errSecItemNotFound {
            log("authenticator: the key in the keychain cannot be read (\(rc)); set it up again in Settings")
        }
    }

    func blockedUntil(_ now: Date = Date()) -> Date? { blocked.flatMap { $0 > now ? $0 : nil } }

    /// Five wrong codes stop codes for 5 minutes, then 10, 20, 40 and at most 60, until a right one.
    func check(_ code: String, now: Date = Date()) -> Answer {
        if let b = blockedUntil(now) { return .blocked(until: b) }
        guard let secret else { return .wrong(left: 0) }
        if let s = TOTP.match(code, secret, now) {
            guard s > lastStep else { return .alreadyUsed }
            lastStep = s; wrong = 0; rounds = 0; blocked = nil
            return .ok
        }
        wrong += 1
        if wrong < Self.tries { return .wrong(left: Self.tries - wrong) }
        let until = now.addingTimeInterval(min(300 * pow(2, Double(rounds)), 3600))
        wrong = 0; rounds += 1; blocked = until
        return .blocked(until: until)
    }

    /// Turn codes on, once `code` shows that the phone has the key. nil = done, else what to tell the user.
    func enable(_ new: Data, code: String, now: Date = Date()) -> String? {
        guard let s = TOTP.match(code, new, now) else {
            return "That code does not match. Type the one showing now, and check that the clocks on the phone and this Mac are right."
        }
        let rc = KeyStore.write(new)
        guard rc == errSecSuccess else {
            log("authenticator: saving to the keychain failed (\(rc))")
            return "The key could not be saved in the keychain (error \(rc))."
        }
        secret = new; lastStep = s; wrong = 0; rounds = 0; blocked = nil
        log("authenticator: set up")
        return nil
    }

    /// false = the key is still in the keychain and would work again after a restart
    func remove() -> Bool {
        let rc = KeyStore.delete()
        secret = nil; wrong = 0; rounds = 0; blocked = nil
        let gone = !KeyStore.exists()
        log("authenticator: \(gone ? "removed" : "off, but the keychain item could not be deleted (\(rc))")")
        return gone
    }
}

/// The only keys the code prompt reads. By position, so they work on every layout; number row and keypad.
enum CodeKey: Equatable {
    case digit(Int), delete, enter
    private static let row: [Int64] = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]
    private static let pad: [Int64] = [82, 83, 84, 85, 86, 87, 88, 89, 91, 92]
    init?(keycode k: Int64) {
        if let d = Self.row.firstIndex(of: k) ?? Self.pad.firstIndex(of: k) { self = .digit(d) }
        else if k == 51 { self = .delete }
        else if k == 36 || k == 76 { self = .enter }
        else { return nil }
    }
}

// MARK: - set-up window (Settings → Authenticator → Set Up…)

final class AuthenticatorWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private var window: NSWindow?
    private var secret = Data()
    private let field = NSTextField(string: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private var turnOn: NSButton?
    private var done: () -> Void = {}

    /// A new key each time; it only counts after Turn On.
    func show(key: Data? = nil, _ done: @escaping () -> Void = {}) {
        self.done = done
        window?.close()
        secret = key ?? SymmetricKey(size: .init(bitCount: 160)).withUnsafeBytes { Data($0) }
        let w = build()
        window = w
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(field)
    }

    static func qr(_ text: String, side: CGFloat) -> NSImage {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let ci = f.outputImage else { return NSImage() }
        let k = (side * 2 / ci.extent.width).rounded(.down)    // whole pixels per module, sharp on Retina
        let rep = NSCIImageRep(ciImage: ci.samplingNearest().transformed(by: .init(scaleX: k, y: k)))
        let img = NSImage(size: NSSize(width: rep.size.width / 2, height: rep.size.height / 2))
        rep.size = img.size
        img.addRepresentation(rep)
        return img
    }

    private func text(_ s: String, bold: Bool = false, grey: Bool = false, width: CGFloat = 400) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = bold ? .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold) : .systemFont(ofSize: grey ? NSFont.smallSystemFontSize + 1 : NSFont.systemFontSize)
        l.textColor = grey ? .secondaryLabelColor : .labelColor
        l.isSelectable = false
        l.preferredMaxLayoutWidth = width
        return l
    }

    private func build() -> NSWindow {
        let image = Self.qr(TOTP.uri(secret, name: computerName), side: 190)
        let qr = NSImageView(image: image)
        let plate = NSView()                     // white margin, or phones cannot read it in dark mode
        plate.wantsLayer = true
        plate.layer?.backgroundColor = .white
        plate.layer?.cornerRadius = 8
        plate.layer?.cornerCurve = .continuous
        plate.addSubview(qr)
        for v in [plate, qr] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            qr.widthAnchor.constraint(equalToConstant: image.size.width), qr.heightAnchor.constraint(equalToConstant: image.size.height),
            qr.centerXAnchor.constraint(equalTo: plate.centerXAnchor), qr.centerYAnchor.constraint(equalTo: plate.centerYAnchor),
            plate.widthAnchor.constraint(equalToConstant: 214), plate.heightAnchor.constraint(equalToConstant: 214),
        ])
        let raw = Array(TOTP.base32(secret))
        let groups = stride(from: 0, to: raw.count, by: 4).map { String(raw[$0..<min($0 + 4, raw.count)]) }.joined(separator: " ")
        let key = NSTextField(labelWithString: groups)
        key.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        key.isSelectable = true

        field.stringValue = ""
        field.placeholderString = "000000"
        field.font = .monospacedDigitSystemFont(ofSize: 20, weight: .medium)
        field.alignment = .center
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 120).isActive = true
        status.stringValue = ""
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        status.textColor = .systemRed
        status.isSelectable = false
        status.preferredMaxLayoutWidth = 400

        let on = NSButton(title: "Turn On", target: self, action: #selector(confirm)); on.keyEquivalent = "\r"; on.isEnabled = false
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(close)); cancel.keyEquivalent = "\u{1b}"
        turnOn = on
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [gap, cancel, on])

        let s = NSStackView(views: [
            text("1.  Scan this with Google Authenticator", bold: true),
            text("Any app that makes 6-digit codes works. In Google Authenticator: + → Scan a QR code.", grey: true),
            plate,
            text("Cannot scan? Choose “Enter a setup key” in the app, time based, and type:", grey: true),
            key,
            text("2.  Type the 6 digits the app shows", bold: true),
            field, status, foot,
        ])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 8
        s.setCustomSpacing(3, after: s.arrangedSubviews[0])
        s.setCustomSpacing(12, after: s.arrangedSubviews[1])
        s.setCustomSpacing(12, after: plate)
        s.setCustomSpacing(3, after: s.arrangedSubviews[3])
        s.setCustomSpacing(20, after: key)
        s.edgeInsets = NSEdgeInsets(top: 22, left: 26, bottom: 20, right: 26)
        s.translatesAutoresizingMaskIntoConstraints = false
        foot.widthAnchor.constraint(equalToConstant: 400).isActive = true
        status.heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        let v = NSView()
        v.addSubview(s)
        NSLayoutConstraint.activate([
            s.leadingAnchor.constraint(equalTo: v.leadingAnchor), s.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            s.topAnchor.constraint(equalTo: v.topAnchor), s.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            v.widthAnchor.constraint(equalToConstant: 452),
        ])
        let vc = NSViewController()
        vc.view = v
        let w = NSWindow(contentViewController: vc)
        w.styleMask = [.titled, .closable]
        w.title = "Authenticator App"
        w.isReleasedWhenClosed = false
        w.delegate = self
        return w
    }

    func controlTextDidChange(_ n: Notification) {
        field.stringValue = String(field.stringValue.filter { ("0"..."9").contains($0) }.prefix(6))
        turnOn?.isEnabled = field.stringValue.count == 6
        status.stringValue = ""
    }

    @objc private func confirm() {
        if let problem = authenticator.enable(secret, code: field.stringValue) {
            status.stringValue = problem
            field.stringValue = ""
            turnOn?.isEnabled = false
            window?.makeFirstResponder(field)
            return
        }
        close()
    }

    @objc private func close() { window?.close() }

    func windowWillClose(_ n: Notification) {
        guard n.object as? NSWindow === window else { return }
        window?.contentViewController = nil     // the QR code does not stay in memory
        window = nil
        secret = Data()
        done()
    }
}
