// Draws the background of the disk image window: background.swift <out.png> <scale> [note]
import Cocoa

let out = CommandLine.arguments[1], scale = CGFloat(Double(CommandLine.arguments[2])!)
let note = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : ""
let size = NSSize(width: 600, height: 420)     // taller than the window, so no edge shows
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(white: 0.955, alpha: 1).setFill()
NSRect(origin: .zero, size: size).fill()

func text(_ s: String, top: CGFloat, size pt: CGFloat, weight: NSFont.Weight, white: CGFloat) {
    let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineSpacing = 2
    let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: pt, weight: weight), .foregroundColor: NSColor(white: white, alpha: 1), .paragraphStyle: p])
    let w = size.width - 80, h = a.boundingRect(with: NSSize(width: w, height: 200), options: .usesLineFragmentOrigin).height
    a.draw(with: NSRect(x: 40, y: size.height - top - h, width: w, height: h), options: .usesLineFragmentOrigin)
}
text("Drag TailCurtain to Applications", top: 34, size: 20, weight: .semibold, white: 0.12)
text("Then open it from there. A setup window does the rest.", top: 64, size: 13, weight: .regular, white: 0.38)
if !note.isEmpty { text(note, top: 300, size: 12, weight: .regular, white: 0.38) }

// The cat walks from the app to Applications: paw prints between the two icons (centres at y = 200 from the top),
// left and right in turn, toes pointing the way, darker with each step.
let paw = NSBezierPath()      // toes up, about 1 × 1, centred on 0
paw.move(to: NSPoint(x: 0, y: 0.13))
paw.curve(to: NSPoint(x: 0.36, y: -0.27), controlPoint1: NSPoint(x: 0.17, y: 0.13), controlPoint2: NSPoint(x: 0.31, y: -0.07))
paw.curve(to: NSPoint(x: 0.17, y: -0.45), controlPoint1: NSPoint(x: 0.39, y: -0.40), controlPoint2: NSPoint(x: 0.29, y: -0.48))
paw.curve(to: NSPoint(x: -0.17, y: -0.45), controlPoint1: NSPoint(x: 0.07, y: -0.42), controlPoint2: NSPoint(x: -0.07, y: -0.42))
paw.curve(to: NSPoint(x: -0.36, y: -0.27), controlPoint1: NSPoint(x: -0.29, y: -0.48), controlPoint2: NSPoint(x: -0.39, y: -0.40))
paw.curve(to: NSPoint(x: 0, y: 0.13), controlPoint1: NSPoint(x: -0.31, y: -0.07), controlPoint2: NSPoint(x: -0.17, y: 0.13))
paw.close()
for (x, y, tilt) in [(-0.43, 0.07, 24.0), (-0.16, 0.33, 8.0), (0.16, 0.33, -8.0), (0.43, 0.07, -24.0)] as [(CGFloat, CGFloat, CGFloat)] {
    let toe = NSBezierPath(ovalIn: NSRect(x: -0.105, y: -0.155, width: 0.21, height: 0.31))
    var t = AffineTransform(translationByX: x, byY: y); t.rotate(byDegrees: tilt)
    toe.transform(using: t); paw.append(toe)
}
for (i, x) in [CGFloat(236), 276, 316, 356].enumerated() {
    let left: CGFloat = i % 2 == 0 ? 1 : -1
    var t = AffineTransform(translationByX: x, byY: size.height - 198 + left * 13)
    t.rotate(byDegrees: -90 + left * 9)       // walking to the right, each foot turned out a little
    t.scale(30)
    let p = paw.copy() as! NSBezierPath
    p.transform(using: t)
    NSColor(white: [0.74, 0.62, 0.50, 0.38][i], alpha: 1).setFill()
    p.fill()
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
