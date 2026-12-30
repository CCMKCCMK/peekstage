import AppKit
var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { bad += 1 } }
let home = CGRect(x: 0, y: 0, width: 1512, height: 982), screen = CGRect(x: 1512, y: 982, width: 1512, height: 950)
let small = CGRect(x: 276.14, y: 142, width: 959.72, height: 603), full = CGRect(x: 0, y: 32, width: 1512, height: 950)

/// A mouse and two displays that behave like macOS: edges stop the pointer, jumps drop fractions.
struct Desk {
    var real = CGPoint(x: 100, y: 900), s = Portal(), pic = small, jumps = 0
    var frozen = false  // after a click elsewhere: the pointer is held inside, only the counts arrive
    var race = false, count = 0, held: CGVector?
    /// Counts of a mouse for a movement, by the acceleration measured on a Mac. `sharp`: a mouse with more counts.
    static var sharp: CGFloat = 1
    static func raw(_ dx: CGFloat, _ dy: CGFloat) -> CGVector {
        let d = max(hypot(dx, dy), 0.001), c = min((0.0576 + 0.144 * d).squareRoot() - 0.24, 5.6) / 0.072 * sharp
        return CGVector(dx: (dx / d * c).rounded(), dy: (dy / d * c).rounded())
    }
    /// Where the user sees the pointer.
    var eye: CGPoint { s.inside ? s.seen : real }
    /// With `race` every fifth movement happens right before the jump that answers the one before it.
    mutating func move(_ dx: CGFloat, _ dy: CGFloat, drag: Bool = false) {
        count += 1
        if race, count % 5 == 0, held == nil { held = CGVector(dx: dx, dy: dy); return }
        if let h = held { held = nil; step(h.dx, h.dy, then: CGVector(dx: dx, dy: dy)) } else { step(dx, dy) }
    }
    mutating func step(_ dx: CGFloat, _ dy: CGFloat, then: CGVector? = nil, drag: Bool = false) {
        let to = frozen && s.inside ? real : CGPoint(x: real.x + dx, y: real.y + dy)
        if home.contains(to) || screen.contains(to) { real = to } else {
            let r = home.contains(real) ? home : screen
            real = CGPoint(x: min(max(to.x, r.minX), r.maxX - 0.01), y: min(max(to.y, r.minY), r.maxY - 0.01))
        }
        let was = s.inside
        if let j = s.moved(to: real, raw: Desk.raw(dx, dy), dragging: drag,
                           onPicture: !s.inside && pic.contains(real), picture: pic, screen: screen, home: home) {
            let late = then.map { CGPoint(x: real.x + $0.dx, y: real.y + $0.dy) }
            real = CGPoint(x: j.x.rounded(.down), y: j.y.rounded(.down))
            if let late, s.inside, let k = s.moved(to: late, raw: Desk.raw(then!.dx, then!.dy), dragging: false,
                                                             onPicture: false, picture: pic, screen: screen, home: home) {
                real = CGPoint(x: k.x.rounded(.down), y: k.y.rounded(.down))
            } else if !s.inside { real = CGPoint(x: real.x + (then?.dx ?? 0), y: real.y + (then?.dy ?? 0)) }
        } else if let then { step(then.dx, then.dy) }
        if was != s.inside { jumps += 1 }
    }
    mutating func go(_ x: CGFloat, _ y: CGFloat) { for _ in 0..<400 where hypot(x - eye.x, y - eye.y) > 0.6 { move(max(-15, min(15, x - eye.x)), max(-15, min(15, y - eye.y))) } }
}
do {
    for (name, x, y) in [("middle", 756.0, 440.0), ("bottom edge", 756, 745), ("top edge", 756, 142), ("left edge", 276, 440), ("right edge", 1235, 440), ("bottom left corner", 276, 745), ("top right corner", 1235, 142)] {
        for (r, steps) in [(60.0, 40), (60, 90), (20, 60)] {
            var d = Desk(); d.go(x + r, y)
            let start = d.eye
            for i in 1...(steps * 30) {
                let a = Double(i - 1) / Double(steps) * 2 * .pi, b = Double(i) / Double(steps) * 2 * .pi
                d.move(r * (cos(b) - cos(a)), r * (sin(b) - sin(a)))
            }
            let off = hypot(d.eye.x - start.x, d.eye.y - start.y)
            check(off < 10, "30 circles r\(Int(r)) at the \(name): off by \((off * 10).rounded() / 10), \(d.jumps) crossings")
        }
    }
}
for (name, x, y) in [("middle", 756.0, 440.0), ("bottom left corner", 276, 745)] {
    for sharp in [1.0, 2, 0.6] {
    Desk.sharp = sharp; defer { Desk.sharp = 1 }
    var d = Desk(); d.go(x + 60, y); d.race = true; let start = d.eye
    for i in 1...1200 { let a = Double(i - 1) / 40 * 2 * .pi, b = Double(i) / 40 * 2 * .pi; d.move(60 * (cos(b) - cos(a)), 60 * (sin(b) - sin(a))) }
    let off = hypot(d.eye.x - start.x, d.eye.y - start.y)
    check(off < 20, "30 circles at the \(name) with badly timed movements, mouse x\(sharp): off by \((off * 10).rounded() / 10)")
    }
}
for sharp in [1.0, 2, 0.6] {
    Desk.sharp = sharp; defer { Desk.sharp = 1 }
    var d = Desk(); d.go(816, 440); d.frozen = true; let start = d.eye; var least = 1e9, far = 0.0, path = 0.0
    for i in 1...1200 {
        let a = Double(i - 1) / 40 * 2 * .pi, b = Double(i) / 40 * 2 * .pi, was = d.eye; d.move(60 * (cos(b) - cos(a)), 60 * (sin(b) - sin(a)))
        let step = hypot(d.eye.x - was.x, d.eye.y - was.y); least = min(least, step); path += step; far = max(far, hypot(d.eye.x - 756, d.eye.y - 440))
    }
    let off = hypot(d.eye.x - start.x, d.eye.y - start.y)
    check(d.s.inside && off < 25 && least > 3 && (sharp != 1 || abs(path / 11290 - 1) < 0.15), "held by the system, mouse x\(sharp): never stands still, speed \((path / 112.9).rounded())%, off by \((off * 10).rounded() / 10)")
}
for (name, x, y) in [("right", 9.0, 0.0), ("left", -9, 0), ("top", 0, -9), ("bottom", 0, 9), ("right, slowly", 0.4, 0), ("bottom, slowly", 0, 0.4)] {
    do {
        var d = Desk(); d.go(756, 440); let was = d.s.inside; var n = 0
        while d.s.inside, n < 3000 { d.move(x, y); n += 1 }
        check(was && !d.s.inside && !small.contains(d.eye) && home.contains(d.eye), "leaves at the \(name) after \(n) moves")
    }
}
var d = Desk(); d.go(756, 440); let a = d.eye
d.move(50, 0); check(abs(d.eye.x - a.x - 50) < 0.01 && abs(d.real.x - 2268 - 78) < 3, "as fast as outside; the real pointer goes farther")
for _ in 0..<500 { d.step(-9, 0, drag: true) }; check(d.s.inside && screen.contains(d.real), "a dragged window stays on its display")
d = Desk(); d.move(0, 0); d.real = CGPoint(x: 756, y: 440); d.step(1, 0, drag: true); check(!d.s.inside, "a drag over the picture is left alone")
d = Desk(); d.pic = full; d.real = CGPoint(x: 700, y: 10); d.move(0, 30); check(d.s.inside, "full screen: enters")
for _ in 0..<200 where d.s.inside { d.move(9, 0) }; check(!d.s.inside && home.contains(d.real), "full screen: free at the edge")
d.move(-20, 0); check(!d.s.inside, "full screen: still free near the edge"); d.move(-30, 0); check(d.s.inside, "full screen: farther in enters again")
d = Desk(); d.go(756, 440); let at = d.eye
_ = d.s.moved(to: CGPoint(x: 30, y: 30), raw: CGVector(dx: 1, dy: 0), dragging: false, onPicture: false, picture: small, screen: screen, home: home)
check(d.s.inside && hypot(d.eye.x - at.x, d.eye.y - at.y) < 1, "an impossible leap is ignored")
d = Desk(); d.go(756, 440); let q = d.s.leave(picture: small, home: home); check(abs(q.x - 756) < 2 && abs(q.y - 440) < 2, "a hidden window brings the pointer back to the same spot")

// Where the stage goes: touching the main display in one point only.
let mainScreen = CGRect(x: 0, y: 0, width: 1512, height: 982), size = CGSize(width: 1512, height: 944)
func names(_ others: [CGRect], _ hot: Set<String> = []) -> [String] { MainActor.assumeIsolated { Stage.corners(main: mainScreen, size: size, others: others, hot: hot).map(\.name) } }
check(names([]) == ["br", "bl", "tr", "tl"], "one screen: every corner is free")
check(names([], ["br", "tr"]) == ["bl", "tl", "br", "tr"], "corners with a hot corner come last")
check(names([CGRect(x: 1512, y: 0, width: 1920, height: 1080)]) == ["bl", "tl"], "never next to a second real screen")
for c in MainActor.assumeIsolated({ Stage.corners(main: mainScreen, size: size, others: [], hot: []) }) {
    let both = CGRect(origin: c.origin, size: size).intersection(mainScreen)
    check(both.width == 0 && both.height == 0, "\(c.name) shares no edge")
}
print(bad == 0 ? "all passed" : "\(bad) failed")
exit(bad == 0 ? 0 : 1)
