// Decides when the real pointer jumps between the picture and the display it shows.
// All points are in global display coordinates with the origin at the top left.
//
// `seen` is where the user sees the pointer in the window. It is the truth and moves
// exactly as far as the mouse does, also across the edges of the picture. The real
// pointer on the other display only follows it. Every other way loses a little at each
// jump, and a hand drawing circles over an edge then drifts away.
import CoreGraphics

struct Portal {
    private(set) var inside = false
    private(set) var seen = CGPoint.zero
    private var last = CGPoint.zero  // where the real pointer was put
    private var before = CGPoint.zero  // the place named by the previous event
    private var older: CGPoint?  // where the real pointer was put the time before
    /// Points per count of the mouse by speed, after the system's acceleration. Starts with values
    /// measured on a Mac and follows the mouse in use.
    private var gains = (0..<32).map { min(0.24 + 0.036 * CGFloat($0 * $0) / 4, 3.05) }
    private var settled = [Int](repeating: 0, count: 32)  // how well each of them is known by now
    private var justLeft = false
    private var armed = true
    private var releasedAt = CGPoint.zero

    static func map(_ p: CGPoint, _ a: CGRect, _ b: CGRect) -> CGPoint {
        CGPoint(x: b.minX + (p.x - a.minX) / a.width * b.width, y: b.minY + (p.y - a.minY) / a.height * b.height)
    }
    static func clamp(_ p: CGPoint, _ r: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, r.minX), r.maxX - 1), y: min(max(p.y, r.minY), r.maxY - 1))
    }

    /// Returns where the real pointer has to go, or nil when it may stay.
    /// `now` is the place named by the event, `raw` the counts of the mouse
    /// itself, which our jumps do not touch, `picture` the visible picture, `screen` the display it shows, `home` the display with the window.
    mutating func moved(to now: CGPoint, raw: CGVector, dragging: Bool, onPicture: Bool,
                        picture: CGRect, screen: CGRect, home: CGRect) -> CGPoint? {
        defer { before = now }
        guard inside else {
            // Outside nothing disturbs the measurement, except our own jump right after leaving.
            if justLeft { justLeft = false } else { learn(CGVector(dx: now.x - before.x, dy: now.y - before.y), raw, certain: true) }
            if !armed, !onPicture || hypot(now.x - releasedAt.x, now.y - releasedAt.y) > 40 { armed = true }
            guard armed, onPicture, !dragging else { return nil }
            inside = true
            seen = now
            _ = follow(picture, screen)
            older = nil
            return last
        }
        // A dragged window may cross over to a neighbouring display.
        if dragging, !screen.contains(now) { inside = false; armed = false; releasedAt = now; return nil }
        // An event counts from the last jump, or, when that has not taken effect yet, from the
        // place before it or from the jump before it (one event in five, measured). The movement
        // an event names does not help, since macOS includes our jumps in it, but the counts of
        // the mouse tell which one it was.
        let ways = ([last, before] + (older.map { [$0] } ?? [])).map { CGVector(dx: now.x - $0.x, dy: now.y - $0.y) }
        let counts = hypot(raw.dx, raw.dy), gain = self.gain(counts)
        let expected = CGVector(dx: raw.dx * gain, dy: raw.dy * gain)
        let known = settled[Self.slot(counts)] >= 6
        func off(_ v: CGVector) -> CGFloat {
            if known { return hypot(v.dx - expected.dx, v.dy - expected.dy) }
            // A mouse not known yet: its direction is always right.
            let along = (v.dx * raw.dx + v.dy * raw.dy) / counts, across = (v.dx * raw.dy - v.dy * raw.dx) / counts
            return abs(across) + max(0, -along)
        }
        // No hand moves 700 points between two events: that is one of our own jumps, never follow it.
        let likely = ways.filter { hypot($0.dx, $0.dy) < 700 }
        var d: CGVector
        if counts > 0 {
            d = likely.min { off($0) < off($1) } ?? .zero
            if let first = likely.first, off(first) < off(d) + 0.5 { d = first }
            // The system holds the pointer for a quarter of a second after a jump while another
            // app is active, that is after every click on the other display. The mouse goes on
            // counting, so follow the counts.
            if hypot(d.dx, d.dy) < 0.01 { return go(expected, dragging, picture, screen, home) }
            // None fits: trust the mouse.
            if known, off(d) > 5 + counts * gain * 0.35 { return go(expected, dragging, picture, screen, home) }
            if likely.isEmpty { return follow(picture, screen) }
        } else {
            guard let first = likely.first else { return follow(picture, screen) }  // no counts from this device
            d = first
        }
        if settled[Self.slot(counts)] >= 6 { learn(d, raw) }
        return d.dx == 0 && d.dy == 0 ? nil : go(d, dragging, picture, screen, home)
    }

    private mutating func go(_ d: CGVector, _ dragging: Bool, _ picture: CGRect, _ screen: CGRect, _ home: CGRect) -> CGPoint? {
        seen = CGPoint(x: seen.x + d.dx, y: seen.y + d.dy)
        if dragging { seen = Self.clamp(seen, picture) }
        return picture.contains(seen) ? follow(picture, screen) : leave(picture: picture, home: home)
    }

    private static func slot(_ counts: CGFloat) -> Int { min(Int((counts.squareRoot() * 2).rounded()), 31) }
    private func gain(_ counts: CGFloat) -> CGFloat {
        let at = min(counts.squareRoot() * 2, 30.99), i = Int(at)
        return gains[i] + (gains[i + 1] - gains[i]) * (at - CGFloat(i))
    }
    private mutating func learn(_ d: CGVector, _ raw: CGVector, certain: Bool = false) {
        let moved = hypot(d.dx, d.dy), counts = hypot(raw.dx, raw.dy), i = Self.slot(counts)
        guard counts >= 1, moved > 0, moved < 700 else { return }
        if certain, settled[i] < 6 {
let ratio = moved / counts / gains[i]; for j in gains.indices where settled[j] == 0 { gains[j] *= pow(ratio, 0.5) }; gains[i] *= settled[i] == 0 ? 1 : pow(ratio, 0.4); settled[i] += 2
            return
        }
        // Small steps toward the middle value, so that a few wrong ones do not matter.
        gains[i] *= moved / counts > gains[i] ? 1.04 : 1 / 1.04
        settled[i] = abs(moved / counts / gains[i] - 1) < 0.25 ? min(settled[i] + 1, 12) : max(settled[i] - 2, 0)
    }

    /// Whole points only, because the system drops fractions. A few points stay free at each
    /// edge, so that a movement outward is always noticed.
    private mutating func follow(_ picture: CGRect, _ screen: CGRect) -> CGPoint {
        let p = Self.clamp(Self.map(seen, picture, screen), screen.insetBy(dx: 3, dy: 3))
        older = last
        last = CGPoint(x: p.x.rounded(.down), y: p.y.rounded(.down))
        return last
    }

    /// Puts the real pointer where it is seen.
    mutating func leave(picture: CGRect, home: CGRect) -> CGPoint {
        var q = CGPoint(x: seen.x.rounded(), y: seen.y.rounded())
        if !picture.contains(seen), picture.contains(q) {  // rounding must not put it back in
            if seen.x < picture.minX { q.x -= 1 } else if seen.x >= picture.maxX { q.x += 1 }
            if seen.y < picture.minY { q.y -= 1 } else if seen.y >= picture.maxY { q.y += 1 }
        }
        q = Self.clamp(q, home)
        inside = false
        armed = false
        justLeft = true
        releasedAt = q
        return q
    }
}
