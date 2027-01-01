import Cocoa

/// The backlight of the built-in screen. An LCD shows black as dark grey, in some places lighter than in others,
/// because its backlight stays lit; at brightness 0 it is off. Programs and remote viewers see no difference.
///
/// When this process dies, macOS puts the colours back but not the brightness. So the old value goes into a file
/// first, and the next start finds it there. Until then the brightness keys work: the input filter is gone too.
final class Backlight {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetAuto = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
    private var get: Get?, set: Set?
    private var getAuto: GetAuto?
    private let file: String, lightFile: String
    private var saved: Float?       // the brightness to go back to
    private var isOff = false
    private var cameOn = Date.distantPast
    private var guess: Float?       // what `on` set without knowing better
    private var before: Float = 0, mine: Float = 0      // from before the curtain, and what was set after it
    private var memory: LightMemory
    private var last: (step: Int, value: Float)?
    private lazy var sensors = Self.findSensors()

    init(file: String, lightFile: String) {
        self.file = file
        self.lightFile = lightFile
        memory = LightMemory((try? String(contentsOfFile: lightFile, encoding: .utf8)) ?? "")
        saved = (try? String(contentsOfFile: file, encoding: .utf8)).flatMap { Float($0) }.flatMap { $0 > 0 && $0 <= 1 ? $0 : nil }
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let g = dlsym(h, "DisplayServicesGetBrightness"), let s = dlsym(h, "DisplayServicesSetBrightness") else {
            log("backlight: DisplayServices unavailable, it stays on")
            return
        }
        get = unsafeBitCast(g, to: Get.self)
        set = unsafeBitCast(s, to: Set.self)
        getAuto = dlsym(h, "DisplayServicesAmbientLightCompensationEnabled").map { unsafeBitCast($0, to: GetAuto.self) }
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
        guard let old = saved, let id = screen else { return }
        let auto = isAutomatic(id), lux = auto ? light() : nil
        // at least 5 %: at the lock screen something other than this app was seen to lift 0 to 1 %, and that must not
        // be what comes back
        let (b, known) = auto ? memory.brightness(in: lux, before: old) : (max(old, 0.05), true)
        guard set?(id, b) == 0 else { return }
        saved = nil
        cameOn = Date()
        guess = known ? nil : b
        try? FileManager.default.removeItem(atPath: file)
        log("backlight on (brightness \(b)\(auto ? ", automatic, light \(lux.map { "\(Int($0)) lux" } ?? "unknown")" : ""))")
        guard auto else { return }
        // the sensor may still have the light of a moment ago, and it reads far too low just after the lid opens
        before = old
        mine = b
        for s in [0.4, 1, 2] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in self?.lookAgain() } }
    }

    private func lookAgain() {
        // changed since by the user or macOS: leave it alone
        guard !isOff, saved == nil, let now = brightness(), abs(now.value - mine) < 0.02 else { return }
        let lux = light(), (better, known) = memory.brightness(in: lux, before: before)
        guard abs(better - mine) > 0.05, set?(now.id, better) == 0 else { return }
        mine = better
        guess = known ? nil : better
        log("backlight \(better): the light is \(lux.map { "\(Int($0)) lux" } ?? "unknown") now")
    }

    /// Once a second while the curtain is not up: which brightness goes with this light?
    func notice() {
        guard !isOff, saved == nil, Date().timeIntervalSince(cameOn) > 3, let now = brightness(), now.value >= 0.05,
              isAutomatic(now.id), let lux = light() else { last = nil; return }
        // the app's own guess is nothing to remember, until the user or macOS has changed it
        if let g = guess { if abs(g - now.value) < 0.02 { return }; guess = nil }
        let this = (step: LightMemory.step(lux), value: now.value)
        defer { last = this }
        // not while macOS is still moving towards it
        guard let last, last.step == this.step, abs(last.value - this.value) < 0.005, memory.note(this.step, this.value) else { return }
        try? memory.text.write(toFile: lightFile, atomically: true, encoding: .utf8)
    }

    private func isAutomatic(_ id: CGDirectDisplayID) -> Bool {
        var auto = false
        guard let getAuto, getAuto(id, &auto) == 0 else { return false }
        return auto
    }

    private func light() -> Double? {
        let lux = readLight()
        if let lux, lux > 0, memory.sensorWorks() { try? memory.text.write(toFile: lightFile, atomically: true, encoding: .utf8) }
        return lux
    }
    private func readLight() -> Double? {
        sensors.compactMap { (IORegistryEntryCreateCFProperty($0, "CurrentLux" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue }.max()
    }

    private static func findSensors() -> [io_service_t] {
        var it: io_iterator_t = 0, found: [io_service_t] = []
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 {
            if IORegistryEntryCreateCFProperty(s, "CurrentLux" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() != nil { found.append(s) } else { IOObjectRelease(s) }
        }
        return found
    }
}

/// With "Automatically adjust brightness" on, macOS takes any brightness an app sets for the user's own choice in
/// this light, and learns from it. Going back to the brightness from before the curtain, perhaps from a dark room,
/// made the screen dim, and dimmer from then on. So it goes back to what the screen last had in the light there is
/// now: that teaches macOS nothing new.
struct LightMemory {
    private(set) var seen: [Int: Float] = [:]       // half octaves of lux
    private(set) var works = false                  // the sensor has reported some light: its 0 means dark

    init(_ text: String = "") {
        for l in text.split(separator: "\n") {
            let p = l.split(separator: " ")
            if l == "sensor works" { works = true }
            if p.count == 2, let k = Int(p[0]), let v = Float(p[1]), v >= 0.05, v <= 1 { seen[k] = v; if k > 0 { works = true } }
        }
    }
    var text: String { (works ? "sensor works\n" : "") + seen.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)\n" }.joined() }

    static func step(_ lux: Double) -> Int { Int((log2(max(lux, 0) + 1) * 2).rounded()) }

    /// True if that is news.
    mutating func sensorWorks() -> Bool {
        defer { works = true }
        return !works
    }

    /// True if that is news.
    mutating func note(_ step: Int, _ value: Float) -> Bool {
        if let v = seen[step], abs(v - value) < 0.02 { return false }
        seen[step] = value
        if step > 0 { works = true }
        return true
    }

    /// known: the screen has been like that in about this light, within an octave and a half.
    func brightness(in lux: Double?, before old: Float) -> (value: Float, known: Bool) {
        let guess = max(old, 0.4)                   // bright enough to read
        // a Mac that has never reported any light: its 0 says nothing
        guard let lux, lux > 0 || works else { return (guess, false) }
        let here = Self.step(lux)
        guard let near = seen.min(by: { (abs($0.key - here), -$0.key) < (abs($1.key - here), -$1.key) }) else { return (guess, false) }
        if abs(near.key - here) <= 3 { return (near.value, true) }
        return (near.key < here ? max(near.value, guess) : min(near.value, guess), false)
    }
}

let backlight = Backlight(file: home.appendingPathComponent(".cache/tailcurtain.brightness"),
                          lightFile: home.appendingPathComponent(".cache/tailcurtain.light"))
