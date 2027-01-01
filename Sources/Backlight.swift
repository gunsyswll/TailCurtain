import Cocoa

/// The backlight of the built-in screen. An LCD shows black as dark grey, in some places lighter than in others,
/// because its backlight stays lit; at brightness 0 it is off. Programs and remote viewers see no difference.
///
/// When this process dies, macOS puts the colours back but not the brightness. So the old value goes into a file
/// first, and the next start finds it there. Until then the brightness keys work: the input filter is gone too.
final class Backlight {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private var get: Get?, set: Set?
    private let file: String
    private var saved: Float?       // the brightness to go back to
    private var isOff = false

    init(file: String) {
        self.file = file
        saved = (try? String(contentsOfFile: file, encoding: .utf8)).flatMap { Float($0) }.flatMap { $0 > 0 && $0 <= 1 ? $0 : nil }
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let g = dlsym(h, "DisplayServicesGetBrightness"), let s = dlsym(h, "DisplayServicesSetBrightness") else {
            log("backlight: DisplayServices unavailable, it stays on")
            return
        }
        get = unsafeBitCast(g, to: Get.self)
        set = unsafeBitCast(s, to: Set.self)
        _ = brightness()            // the first call takes up to 50 ms, later ones 0.05 ms
    }

    private var screen: CGDirectDisplayID? { onlineDisplays().first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 } }

    private func brightness() -> (id: CGDirectDisplayID, value: Float)? {
        var b: Float = 0
        guard let get, let id = screen, get(id, &b) == 0 else { return nil }
        return (id, b)
    }

    /// Cheap to repeat: `blackOut` runs every 4 ms while screens change.
    func off() { if !isOff { hold() } }

    /// Once a second while black: the lid may have been opened, or something turned the brightness up.
    func hold() {
        isOff = true
        guard let now = brightness(), now.value > 0 else { return }
        if saved == nil {
            guard (try? String(now.value).write(toFile: file, atomically: true, encoding: .utf8)) != nil else { return }
            saved = now.value
            log("backlight off (brightness was \(now.value))")
        }
        _ = set?(now.id, 0)
    }

    /// With the lid closed there is nothing to set: the value is kept, and `tick` tries again.
    func on() {
        isOff = false
        // at least 5 %: at the lock screen something other than this app was seen to lift 0 to 1 %, and that must not
        // be what comes back
        guard let b = saved.map({ max($0, 0.05) }), let id = screen, set?(id, b) == 0 else { return }
        saved = nil
        try? FileManager.default.removeItem(atPath: file)
        log("backlight on (brightness \(b))")
    }
}

let backlight = Backlight(file: home.appendingPathComponent(".cache/tailcurtain.brightness"))
