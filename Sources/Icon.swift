import Cocoa

// The TailCurtain mark: a cat and a curtain. App icon: the cat peeks out from behind it. Menu bar:
// curtain on = it is fully closed and the cat sleeps behind it, showing through; paused = the
// curtain is drawn back, a short tail shows from behind it, and now and then the cat walks out). Vector shapes in an 18×18 design space (y down), so
// the same geometry makes the menu bar template icon, the coloured app icon and the docs SVG.

struct IconPalette {
    var rod: NSColor
    var drape: NSColor
    var fold: NSColor          // fold lines on the drapes and stripes on the tail (.clear = none)
    var tail: NSColor
    var catRim: NSColor = .clear   // outline around the cat, so a black cat shows on a dark background
    var eye: NSColor = .clear
    static let template = IconPalette(rod: .black, drape: .black, fold: .clear, tail: .black)
}

/// asleep = menu bar, curtain on; open = menu bar, paused; closed = the app icon (cat peeking out)
enum IconPose { case closed, asleep, open }
/// How dark the closed curtain is in front of the sleeping cat: see-through, so the cat shows.
let sheerCurtain: CGFloat = 0.32

struct TailCurtainShapes {
    var rod: [NSBezierPath] = []
    var tail: NSBezierPath?           // drawn before the drapes, so the hem covers its base
    var catParts: [NSBezierPath] = [] // filled one by one: overlapping parts in one path can cancel out
    var head: [NSBezierPath] = []     // open scene: the walking cat's head, drawn over its body
    var eyes: [NSBezierPath] = []     // open scene: cut out of the head
    var tailStripes: [(CGPoint, CGPoint)] = []
    var eye: NSBezierPath?            // the one eye that shows past the last slat (colour icon only)
    var pupil: NSBezierPath?
    var drapes: [NSBezierPath] = []
    var folds: [(CGPoint, CGPoint)] = []
}

/// A tapering tail along a centre line, with a round tip. Also returns both edges (for stripes).
private func tailRibbon(_ pts: [CGPoint], from w0: CGFloat, to w1: CGFloat) -> (path: NSBezierPath, left: [CGPoint], right: [CGPoint]) {
    var l: [CGPoint] = [], r: [CGPoint] = []
    for (i, p) in pts.enumerated() {
        let a = pts[max(i - 1, 0)], b = pts[min(i + 1, pts.count - 1)]
        var nx = -(b.y - a.y), ny = b.x - a.x
        let len = max(hypot(nx, ny), 0.0001); nx /= len; ny /= len
        let w = (w0 + (w1 - w0) * CGFloat(i) / CGFloat(pts.count - 1)) / 2
        l.append(CGPoint(x: p.x + nx * w, y: p.y + ny * w))
        r.append(CGPoint(x: p.x - nx * w, y: p.y - ny * w))
    }
    let t = NSBezierPath()
    t.move(to: l[0])
    for p in l.dropFirst() { t.line(to: p) }
    let tip = pts.last!
    t.appendArc(withCenter: tip, radius: w1 / 2,
                startAngle: atan2(l.last!.y - tip.y, l.last!.x - tip.x) * 180 / .pi,
                endAngle: atan2(r.last!.y - tip.y, r.last!.x - tip.x) * 180 / .pi, clockwise: true)
    for p in r.reversed() { t.line(to: p) }
    t.close()
    return (t, l, r)
}

// MARK: the open curtain's little scene: a short tail that wags, and now and then
// the cat walks out to see what is going on

/// One moment of the scene. The default is the icon at rest: nobody about, only the tail showing.
struct OpenScene {
    var tailOut: CGFloat = 1        // idle tail: 0 pulled in behind the slats, 1 all the way out
    var swing: CGFloat = 0          // idle tail: −1…1
    var catX: CGFloat?              // body centre of the walking cat; nil = behind the curtain
    var facing: CGFloat = 1         // 1 right, −1 left, in between while turning round
    var step: CGFloat = 0           // walk phase
    var stride: CGFloat = 0         // 0 standing, 1 walking
    var look: CGFloat = 0           // eyes −1 left … 1 right
    var tilt: CGFloat = 0           // head tilt, radians
    var eyesOpen: CGFloat = 1
    var tailSway: CGFloat = 0       // the walking cat's own tail
}

/// Clips for the scene. Between clips the icon stands still and no timer runs.
enum TailScene {
    static let fps = 15.0
    static let wagTime = 2.6, visitTime = 8.6
    private static func ease(_ t: Double, _ a: Double, _ b: Double) -> CGFloat {
        let c = min(max((t - a) / (b - a), 0), 1); return CGFloat(c * c * (3 - 2 * c))
    }
    /// two swings of the tail
    static func wag(_ t: Double) -> OpenScene {
        var s = OpenScene()
        s.swing = ease(t, 0, 0.3) * (1 - ease(t, wagTime - 0.7, wagTime)) * CGFloat(sin(2 * .pi * t / 1.0))
        return s
    }
    /// tail slips in → the head peeks out → walks out → looks right, left, blinks → turns → walks back → tail
    static func visit(_ t: Double) -> OpenScene {
        var s = OpenScene()
        s.tailOut = 1 - ease(t, 0, 0.45) + ease(t, 8.1, 8.6)
        guard t > 0.8, t < 8.1 else { return s }
        let hidden: CGFloat = 0.6, peek: CGFloat = 4.4, out: CGFloat = 10.4
        s.catX = hidden + (peek - hidden) * ease(t, 0.8, 1.2) + (out - peek) * ease(t, 2.1, 3.7) - (out - hidden) * ease(t, 6.4, 8.1)
        s.stride = ease(t, 2.1, 2.3) * (1 - ease(t, 3.5, 3.7)) + ease(t, 6.4, 6.6) * (1 - ease(t, 7.9, 8.1))
        s.step = CGFloat(2 * .pi * t / 0.5)
        s.facing = 1 - 2 * ease(t, 6.0, 6.35)
        s.look = ease(t, 1.3, 1.4) * (1 - ease(t, 3.9, 4.0)) - ease(t, 3.9, 4.0) * (1 - ease(t, 4.75, 4.85)) + ease(t, 4.75, 4.85) * (1 - ease(t, 5.6, 5.7)) - ease(t, 6.05, 6.3)
        s.tilt = 0.20 * (ease(t, 4.8, 5.0) - ease(t, 5.6, 5.8))
        for b in [1.75, 4.35, 5.7] where t >= b && t < b + 0.14 { s.eyesOpen = 0 }
        s.tailSway = CGFloat(sin(2 * .pi * t / 1.1))
        return s
    }
}

/// The idle tail: short, out from behind the slats along the floor, tip curled up.
private func idleTail(_ sc: OpenScene) -> NSBezierPath {
    let n = 30, length: CGFloat = 6.0
    var p = CGPoint(x: 5.0 - 5.6 * (1 - sc.tailOut), y: 15.75), pts = [p]
    for i in 1...n {
        let s = CGFloat(i) / CGFloat(n)
        let heading = -2.0 * pow(s, 1.8) - 0.55 * sc.swing * s
        p.x += cos(heading) * length / CGFloat(n)
        p.y += sin(heading) * length / CGFloat(n)
        pts.append(p)
    }
    return tailRibbon(pts, from: 1.6, to: 1.25).path
}

/// The cat's face and ears around (0, 0); the walking and the sleeping cat share it.
private func catHead() -> [NSBezierPath] {
    let face = NSBezierPath(ovalIn: NSRect(x: -2.35, y: -1.95, width: 4.7, height: 3.9))
    let ears = NSBezierPath()
    ears.move(to: NSPoint(x: -2.2, y: -0.5)); ears.line(to: NSPoint(x: -2.0, y: -3.1)); ears.line(to: NSPoint(x: -0.35, y: -1.7)); ears.close()
    ears.move(to: NSPoint(x: 0.35, y: -1.7)); ears.line(to: NSPoint(x: 2.0, y: -3.1)); ears.line(to: NSPoint(x: 2.2, y: -0.5)); ears.close()
    return [face, ears]
}

/// Asleep behind the closed curtain: curled up with the tail tucked round the body, chin on the
/// paws. One plain silhouette, no lines or eyes, at the walking cat's size.
private func sleepingCat() -> [NSBezierPath] {
    let x: CGFloat = 5.2, floor: CGFloat = 16.6      // x = middle of the head
    let head = catHead()
    var m = AffineTransform(translationByX: x, byY: floor - 2.25); m.rotate(byDegrees: -5)
    head.forEach { $0.transform(using: m) }
    let body = NSBezierPath()                        // starts low behind the head, so the two stay distinct
    body.move(to: NSPoint(x: x + 0.6, y: floor))
    body.line(to: NSPoint(x: x + 1.6, y: floor - 1.7))
    body.curve(to: NSPoint(x: x + 4.9, y: floor - 3.45), controlPoint1: NSPoint(x: x + 2.3, y: floor - 2.7), controlPoint2: NSPoint(x: x + 3.4, y: floor - 3.45))
    body.curve(to: NSPoint(x: x + 7.2, y: floor - 1.6), controlPoint1: NSPoint(x: x + 6.4, y: floor - 3.45), controlPoint2: NSPoint(x: x + 7.2, y: floor - 2.9))
    body.curve(to: NSPoint(x: x + 5.7, y: floor), controlPoint1: NSPoint(x: x + 7.2, y: floor - 0.6), controlPoint2: NSPoint(x: x + 6.6, y: floor))
    body.close()
    let paw = NSBezierPath(roundedRect: NSRect(x: x - 1.9, y: floor - 1.1, width: 5, height: 1.1), xRadius: 0.55, yRadius: 0.55)
    return head + [body, paw]
}

private struct WalkingCat { var back: [NSBezierPath]; var head: [NSBezierPath]; var eyes: [NSBezierPath] }

/// The cat out on the floor: a big head on a small body, seen from the side with its face to us.
private func walkingCat(_ sc: OpenScene, x: CGFloat) -> WalkingCat {
    let f = sc.facing, floor: CGFloat = 16.6
    let bob = -0.25 * sc.stride * abs(sin(sc.step))
    var back: [NSBezierPath] = []
    for (i, dx) in ([-1.75, -0.75, 0.75, 1.75] as [CGFloat]).enumerated() {      // four short legs
        let swing = 0.42 * sc.stride * sin(sc.step + (i % 2 == 0 ? 0 : .pi))
        let leg = NSBezierPath(roundedRect: NSRect(x: -0.48, y: -0.4, width: 0.96, height: 2.6), xRadius: 0.48, yRadius: 0.48)
        var m = AffineTransform(translationByX: x + dx, byY: floor - 2.2)
        m.rotate(byRadians: swing); leg.transform(using: m); back.append(leg)
    }
    back.append(NSBezierPath(roundedRect: NSRect(x: x - 2.35, y: 12.0 + bob, width: 4.7, height: 3.3), xRadius: 1.6, yRadius: 1.6))
    var p = CGPoint(x: x - 1.8 * f, y: 12.9 + bob), pts = [p]                       // tail up, swaying
    for i in 1...20 {
        let s = CGFloat(i) / 20
        let heading = -.pi / 2 - f * (0.75 - 1.1 * s) + 0.35 * sc.tailSway * s
        p.x += cos(heading) * 3.7 / 20; p.y += sin(heading) * 3.7 / 20
        pts.append(p)
    }
    back.append(tailRibbon(pts, from: 1.2, to: 0.95).path)

    let c = CGPoint(x: x + 1.9 * f, y: 11.2 + bob)
    let head = catHead()
    let h = 1.25 * max(sc.eyesOpen, 0.2)
    let eyes = [-1.0, 1.0].map { (dx: CGFloat) in
        NSBezierPath(ovalIn: NSRect(x: dx + 0.42 * sc.look - 0.45, y: 0.15 - h / 2, width: 0.9, height: h))
    }
    var m = AffineTransform(translationByX: c.x, byY: c.y); m.rotate(byRadians: sc.tilt)
    (head + eyes).forEach { $0.transform(using: m) }
    return WalkingCat(back: back, head: head, eyes: eyes)
}

func tailCurtainShapes(_ pose: IconPose, scene: OpenScene = OpenScene()) -> TailCurtainShapes {
    // Vertical blinds: head rail, vertical slats on the left, a pull cord
    // with a weight on the right. Closed: a cat peeks out from behind the last slat (ears, head,
    // sitting body) and its tail runs along the floor and curls up. Open: the slats are
    // drawn together on the left, with a short tail (or the cat) coming out from behind them.
    var sh = TailCurtainShapes()
    // Everything stays inside the 18×18 square: rail at the
    // top, slats down to y 16.6, the tail on that floor line, the cord inside the right edge.
    sh.rod = [NSBezierPath(roundedRect: NSRect(x: 0.6, y: 0.9, width: 16.8, height: 1.5), xRadius: 0.5, yRadius: 0.5)]
    // pull cord: the weight hangs low with the blinds closed and rides up when they are opened
    let weightTop: CGFloat = pose == .open ? 6.4 : 11.0
    sh.rod.append(NSBezierPath(roundedRect: NSRect(x: 16.62, y: 2.2, width: 0.45, height: weightTop - 2.0), xRadius: 0.22, yRadius: 0.22))
    sh.rod.append(NSBezierPath(roundedRect: NSRect(x: 16.25, y: weightTop, width: 1.15, height: 2.4), xRadius: 0.5, yRadius: 0.5))

    if pose == .asleep {           // closed all the way across, the cat showing through
        for i in 0..<7 {
            sh.drapes.append(NSBezierPath(roundedRect: NSRect(x: 0.8 + CGFloat(i) * 2.17, y: 2.9, width: 1.77, height: 13.7), xRadius: 0.3, yRadius: 0.3))
        }
        sh.catParts = sleepingCat()
        return sh
    }
    guard pose == .closed else {   // slats turned edge-on and pushed to one side
        for x in [1.0, 2.3, 3.6, 4.9] as [CGFloat] {
            sh.drapes.append(NSBezierPath(roundedRect: NSRect(x: x, y: 2.9, width: 0.85, height: 13.7), xRadius: 0.35, yRadius: 0.35))
        }
        if scene.tailOut > 0.02 { sh.catParts = [idleTail(scene)] }
        if let x = scene.catX { let c = walkingCat(scene, x: x); sh.catParts += c.back; sh.head = c.head; sh.eyes = c.eyes }
        return sh
    }
    for x in [1.0, 3.3, 5.6, 7.9] as [CGFloat] {
        sh.drapes.append(NSBezierPath(roundedRect: NSRect(x: x, y: 2.9, width: 1.75, height: 13.7), xRadius: 0.35, yRadius: 0.35))
    }

    // the cat (raised: head just under the rail), drawn before the slats so the last slat hides
    // its far side; only about 2/5 of it shows
    let cat = NSBezierPath()
    let head = NSRect(x: 8.10, y: 4.4, width: 3.2, height: 2.8)
    cat.append(NSBezierPath(ovalIn: head))
    let ears = NSBezierPath()
    ears.move(to: NSPoint(x: 8.55, y: 5.2)); ears.line(to: NSPoint(x: 8.85, y: 3.25)); ears.line(to: NSPoint(x: 9.95, y: 4.55)); ears.close()
    ears.move(to: NSPoint(x: 9.80, y: 4.5)); ears.line(to: NSPoint(x: 11.05, y: 3.2)); ears.line(to: NSPoint(x: 11.25, y: 5.2)); ears.close()
    cat.append(ears)
    let body = NSBezierPath()                                                                  // sitting body, chest out
    body.move(to: NSPoint(x: 8.20, y: 6.5))
    body.curve(to: NSPoint(x: 11.55, y: 11.0), controlPoint1: NSPoint(x: 10.40, y: 7.1), controlPoint2: NSPoint(x: 11.75, y: 8.9))
    body.curve(to: NSPoint(x: 10.90, y: 16.6), controlPoint1: NSPoint(x: 11.40, y: 13.0), controlPoint2: NSPoint(x: 11.50, y: 15.9))
    body.line(to: NSPoint(x: 8.20, y: 16.6))
    body.close()
    cat.append(body)
    sh.tail = cat

    // tail: from the haunch along the floor line, then up into a curl, all inside the square
    func cubic(_ t: CGFloat, _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                       y: u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y)
    }
    let segs: [(CGPoint, CGPoint, CGPoint, CGPoint)] = [
        (CGPoint(x: 10.4, y: 15.9), CGPoint(x: 12.0, y: 16.0), CGPoint(x: 13.6, y: 16.0), CGPoint(x: 14.6, y: 15.3)),
        (CGPoint(x: 14.6, y: 15.3), CGPoint(x: 15.4, y: 14.6), CGPoint(x: 15.4, y: 13.4), CGPoint(x: 14.8, y: 12.9)),
    ]
    var pts: [CGPoint] = []
    for (i, sg) in segs.enumerated() {
        for k in 0...20 where !(i > 0 && k == 0) { pts.append(cubic(CGFloat(k) / 20, sg.0, sg.1, sg.2, sg.3)) }
    }
    let (t, l, r) = tailRibbon(pts, from: 1.25, to: 0.75)   // half-width 0.62 → 0.37
    cat.append(t)
    sh.catParts = [NSBezierPath(ovalIn: head), ears, body, t]
    sh.eye = NSBezierPath(ovalIn: NSRect(x: 10.25, y: 5.25, width: 0.85, height: 1.0))
    sh.pupil = NSBezierPath(ovalIn: NSRect(x: 10.57, y: 5.35, width: 0.22, height: 0.8))
    sh.tailStripes = [0.35, 0.6, 0.82].map { f in let i = Int(f * CGFloat(pts.count - 1)); return (l[i], r[i]) }
    return sh
}

/// Draw the mark into `rect` (any size; the 18-unit design is scaled to fit).
func drawTailCurtain(in rect: NSRect, pose: IconPose, palette: IconPalette, flipped: Bool,
                     scene: OpenScene = OpenScene()) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    let s = min(rect.width, rect.height) / 18
    ctx.translateBy(x: rect.minX + (rect.width - 18 * s) / 2, y: rect.minY + (rect.height - 18 * s) / 2)
    if !flipped { ctx.translateBy(x: 0, y: 18 * s); ctx.scaleBy(x: 1, y: -1) }   // design space is y-down
    ctx.scaleBy(x: s, y: s)
    let sh = tailCurtainShapes(pose, scene: scene)
    func line(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat) { let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; p.stroke() }

    ctx.beginTransparencyLayer(auxiliaryInfo: nil)   // the slat gap below clears only inside this layer
    palette.rod.setFill(); sh.rod.forEach { $0.fill() }
    if sh.tail != nil {
        if palette.catRim != .clear {   // stroke every part, then fill over it: only the outer edge stays
            palette.catRim.setStroke(); sh.catParts.forEach { $0.lineWidth = 0.6; $0.lineJoinStyle = .round; $0.stroke() }
        }
        palette.tail.setFill(); sh.catParts.forEach { $0.fill() }
        if palette.eye != .clear, let eye = sh.eye, let pupil = sh.pupil {
            palette.eye.setFill(); eye.fill()
            palette.tail.setFill(); pupil.fill()
        }
        if palette.fold != .clear { palette.fold.withAlphaComponent(0.55).setStroke(); sh.tailStripes.forEach { line($0.0, $0.1, 0.32) } }
        // a thin gap where a slat stands in front of the cat, so it reads as hiding behind it
        ctx.saveGState(); ctx.setBlendMode(.clear)
        sh.drapes.forEach { $0.lineWidth = 0.7; $0.stroke() }
        ctx.restoreGState()
    }
    if pose == .open {
        // whoever is there comes out from behind the last slat: nothing shows left of it
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 5.3, y: 2.4, width: 12.1, height: 14.4))
        palette.tail.setFill(); sh.catParts.forEach { $0.fill() }
        if !sh.head.isEmpty {
            sh.head.forEach { $0.fill() }   // one silhouette with the body: no gap at the neck
            ctx.setBlendMode(.clear); sh.eyes.forEach { $0.fill() }
        }
        ctx.setBlendMode(.clear); sh.drapes.last.map { $0.lineWidth = 0.9; $0.stroke() }   // thin gap at the slat
        ctx.restoreGState()
    }
    palette.drape.withAlphaComponent(pose == .asleep ? sheerCurtain : 1).setFill(); sh.drapes.forEach { $0.fill() }
    if pose == .asleep {
        palette.tail.setFill(); sh.catParts.forEach { $0.fill() }
        // the slats' edges run faintly over the cat, so it lies behind the curtain, not in front
        ctx.saveGState(); ctx.setBlendMode(.destinationOut); ctx.setFillColor(CGColor(gray: 0, alpha: 0.3))
        for (a, b) in zip(sh.drapes, sh.drapes.dropFirst()) {
            ctx.fill(CGRect(x: a.bounds.maxX, y: 2.9, width: b.bounds.minX - a.bounds.maxX, height: 13.7))
        }
        ctx.restoreGState()
    }
    if palette.fold != .clear { palette.fold.setStroke(); sh.folds.forEach { line($0.0, $0.1, 0.35) } }
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

/// Menu bar template image for a pose.
func tailCurtainTemplate(_ pose: IconPose, size: CGFloat = 18, scene: OpenScene = OpenScene()) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
        drawTailCurtain(in: r, pose: pose, palette: .template, flipped: false, scene: scene)
        return true
    }
    img.isTemplate = true
    return img
}

/// SVG path data ("d") for a bezier path in the 18-unit design space.
func svgPathData(_ p: NSBezierPath) -> String {
    var d = "", pts = [NSPoint](repeating: .zero, count: 3)
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    for i in 0..<p.elementCount {
        switch p.element(at: i, associatedPoints: &pts) {
        case .moveTo: d += "M\(f(pts[0].x)) \(f(pts[0].y))"
        case .lineTo: d += "L\(f(pts[0].x)) \(f(pts[0].y))"
        case .curveTo, .cubicCurveTo: d += "C\(f(pts[0].x)) \(f(pts[0].y)) \(f(pts[1].x)) \(f(pts[1].y)) \(f(pts[2].x)) \(f(pts[2].y))"
        case .quadraticCurveTo: d += "Q\(f(pts[0].x)) \(f(pts[0].y)) \(f(pts[1].x)) \(f(pts[1].y))"
        case .closePath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

/// One-colour SVG of the mark (currentColor), for the docs.
func tailCurtainSVG(_ pose: IconPose) -> String {
    let sh = tailCurtainShapes(pose)
    func path(_ p: NSBezierPath, _ attr: String = "") -> String { "<path\(attr) d=\"\(svgPathData(p))\"/>" }
    let sheer = pose == .asleep ? " opacity=\"\(sheerCurtain)\"" : ""
    let cat = sh.catParts.map { path($0) }, slats = sh.drapes.map { path($0, sheer) }, rod = sh.rod.map { path($0) }
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 18 18\" fill=\"currentColor\">" +
        (pose == .asleep ? slats + cat + rod : cat + rod + slats).joined() + "</svg>"
}
