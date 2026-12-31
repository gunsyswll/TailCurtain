import Cocoa
import SwiftUI   // only for its continuous corner path
// Renders the TailCurtain mark: preview sheet + app iconset + docs assets.
//   swiftc Sources/Icon.swift tools/make-icons/main.swift -o build/make-icons && build/make-icons <outdir>
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/icons"
try? FileManager.default.createDirectory(atPath: out + "/TailCurtain.iconset", withIntermediateDirectories: true)

func png(_ size: Int, _ draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let velvet = IconPalette(rod: NSColor(calibratedRed: 0.55, green: 0.57, blue: 0.62, alpha: 1),     // rail + cord
                         drape: NSColor(calibratedRed: 0.92, green: 0.90, blue: 0.86, alpha: 1),   // warm white slats
                         fold: .clear,                                                             // no stripes on a black cat
                         tail: NSColor(calibratedRed: 0.07, green: 0.07, blue: 0.08, alpha: 1),    // black cat
                         catRim: NSColor(calibratedRed: 0.50, green: 0.53, blue: 0.60, alpha: 1),  // moonlit edge
                         eye: NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.20, alpha: 1))     // amber eye

func appIcon(_ r: NSRect) {
    // macOS icon grid: 824/1024 rounded square, dark night-room gradient
    let inset = r.width * 100 / 1024
    let body = r.insetBy(dx: inset, dy: inset)
    let shape = SwiftUI.Path(roundedRect: body, cornerRadius: body.width * 0.225, style: .continuous).cgPath
    let cg = NSGraphicsContext.current!.cgContext
    cg.saveGState(); cg.addPath(shape); cg.clip()
    NSGradient(starting: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.14, alpha: 1),
               ending: NSColor(calibratedRed: 0.03, green: 0.035, blue: 0.05, alpha: 1))!.draw(in: body, angle: -90)
    cg.restoreGState()
    drawTailCurtain(in: body.insetBy(dx: body.width * 0.12, dy: body.width * 0.12), pose: .closed, palette: velvet, flipped: false)
}

for (size, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"),
                     (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")] {
    try! png(size, appIcon).write(to: URL(fileURLWithPath: "\(out)/TailCurtain.iconset/icon_\(name).png"))
}
try! png(512, appIcon).write(to: URL(fileURLWithPath: "\(out)/app-icon-512.png"))

// preview: template icons on light and dark menu bars at 1x/2x, plus big versions
let sheet = png(1, { _ in })   // placeholder to keep API symmetric
_ = sheet
let W = 900, H = 420
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(white: 0.5, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
for (row, (bg, fg)) in [(NSColor(white: 0.93, alpha: 1), NSColor.black), (NSColor(white: 0.12, alpha: 1), NSColor.white)].enumerated() {
    let y = CGFloat(H - 70 - row * 70)
    bg.setFill(); NSRect(x: 0, y: y, width: CGFloat(W), height: 44).fill()
    var x: CGFloat = 20
    for pose in [IconPose.asleep, .open] {
        for scale in [1, 2] as [CGFloat] {
            let sz = 18 * scale
            let r = NSRect(x: x, y: y + (44 - sz) / 2, width: sz, height: sz)
            let p = IconPalette(rod: fg, drape: fg, fold: .clear, tail: fg)
            drawTailCurtain(in: r, pose: pose, palette: p, flipped: false)
            x += sz + 24
        }
        x += 30
    }
}
drawTailCurtain(in: NSRect(x: 20, y: 20, width: 220, height: 220), pose: .asleep, palette: IconPalette(rod: .black, drape: .black, fold: .clear, tail: .black), flipped: false)
drawTailCurtain(in: NSRect(x: 260, y: 20, width: 220, height: 220), pose: .open, palette: IconPalette(rod: .black, drape: .black, fold: .clear, tail: .black), flipped: false)
appIcon(NSRect(x: 520, y: 0, width: 260, height: 260))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/preview.png"))
try! tailCurtainSVG(.asleep).write(toFile: "\(out)/mark-closed.svg", atomically: true, encoding: .utf8)
try! tailCurtainSVG(.open).write(toFile: "\(out)/mark-open.svg", atomically: true, encoding: .utf8)
for pose in [IconPose.closed, .asleep, .open] {
    let sh = tailCurtainShapes(pose)
    var all = sh.rod + sh.drapes + sh.catParts
    if all.isEmpty { all = [] }
    let box = all.map { $0.bounds }.reduce(NSRect.null) { $0.union($1) }
    print("bounds \(pose): x \(String(format: "%.2f", box.minX))…\(String(format: "%.2f", box.maxX))  y \(String(format: "%.2f", box.minY))…\(String(format: "%.2f", box.maxY))  (square 0…18)")
}
// filmstrip: rest, two moments of the wag, then the visit; large, plus 2x and 1x on both bar colours
let moments: [OpenScene] = [OpenScene(), TailScene.wag(0.75), TailScene.wag(1.25)] +
    [0.3, 1.6, 1.8, 2.6, 2.85, 3.3, 3.8, 4.3, 5.3, 6.15, 6.8, 7.3, 7.8].map(TailScene.visit)
let film = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1240, pixelsHigh: 520, bitsPerSample: 8, samplesPerPixel: 4,
                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: film)
NSColor(white: 0.93, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1240, height: 520).fill()
for (i, sc) in moments.enumerated() {
    let x = CGFloat(10 + (i % 8) * 154), y = CGFloat(260 * (1 - i / 8))
    let k = IconPalette(rod: .black, drape: .black, fold: .clear, tail: .black), l = IconPalette(rod: .white, drape: .white, fold: .clear, tail: .white)
    NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: x, y: y + 4, width: 140, height: 44).fill()
    drawTailCurtain(in: NSRect(x: x, y: y + 102, width: 144, height: 144), pose: .open, palette: k, flipped: false, scene: sc)
    drawTailCurtain(in: NSRect(x: x + 10, y: y + 56, width: 36, height: 36), pose: .open, palette: k, flipped: false, scene: sc)
    drawTailCurtain(in: NSRect(x: x + 70, y: y + 65, width: 18, height: 18), pose: .open, palette: k, flipped: false, scene: sc)
    drawTailCurtain(in: NSRect(x: x + 10, y: y + 8, width: 36, height: 36), pose: .open, palette: l, flipped: false, scene: sc)
    drawTailCurtain(in: NSRect(x: x + 70, y: y + 17, width: 18, height: 18), pose: .open, palette: l, flipped: false, scene: sc)
}
NSGraphicsContext.restoreGraphicsState()
try! film.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/scene.png"))
// in every frame the cat and tail must stay above the floor, inside the square and clear of the pull cord
var swept = NSRect.null, hits = 0
let clips = stride(from: 0, to: TailScene.wagTime, by: 1 / TailScene.fps).map(TailScene.wag) +
            stride(from: 0, to: TailScene.visitTime, by: 1 / TailScene.fps).map(TailScene.visit)
for sc in clips {
    let sh = tailCurtainShapes(.open, scene: sc), cord = sh.rod.dropFirst().map { $0.bounds.insetBy(dx: -0.3, dy: -0.3) }
    for part in sh.catParts + sh.head {
        swept = swept.union(part.bounds)
        if cord.contains(where: { $0.intersects(part.bounds) }) { hits += 1 }
    }
}
print("scene: \(clips.count) frames  x …\(String(format: "%.2f", swept.maxX))  y \(String(format: "%.2f", swept.minY))…\(String(format: "%.2f", swept.maxY))  touching the cord: \(hits)")
if hits > 0 || swept.maxX > 17.4 || swept.minY < 2.4 || swept.maxY > 16.85 { print("FAIL: the cat leaves its space"); exit(1) }
print("wrote \(out)")
