import CoreGraphics
import Foundation

/// A web, strand by strand: one in a corner to sleep in, or a round one in mid-air to catch flies with.
struct PetWeb {
    struct Strand {
        let from: CGPoint, to: CGPoint, bend: CGPoint
        let length: CGFloat
    }

    let corner: CGPoint
    let spokes: Int
    let hub: CGPoint
    let strands: [Strand]
    let length: CGFloat
    /// How much of it is spun, in points of thread.
    var spun: CGFloat = 0
    /// Seconds since the pet left it.
    var empty = 0.0
    var keepFor = 40.0
    /// Threads she shoots out from the middle, all at once, and how far they are.
    private(set) var struts: [Strand] = []
    var shot: CGFloat = 0
    private(set) var radius: CGFloat = 0
    /// Seconds since something last landed in it, and how hard.
    var jolt = (age: 9.0, force: CGFloat(0))
    /// How much bigger or smaller the shaking makes it for now.
    var shake: CGFloat {
        1 + 0.09 * jolt.force * CGFloat(cos(jolt.age * 21) * exp(-jolt.age * 4.5))
    }

    /// `side` is -1 for the left corner, 1 for the right one.
    init(corner: CGPoint, side: CGFloat, reach: CGFloat) {
        self.corner = corner
        let spokes = 5
        self.spokes = spokes
        let lengths: [CGFloat] = [1.08, 0.94, 0.88, 0.96, 1.12]
        func point(_ spoke: Int, _ share: CGFloat) -> CGPoint {
            let a = CGFloat(spoke) / CGFloat(spokes - 1) * .pi / 2
            let r = reach * lengths[spoke] * share
            return CGPoint(x: corner.x - side * cos(a) * r, y: corner.y - sin(a) * r)
        }
        hub = point(2, 0.62)
        var all: [Strand] = []
        func add(_ a: CGPoint, _ b: CGPoint, sag: CGFloat) {
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let bend = CGPoint(x: mid.x + (corner.x - mid.x) * sag, y: mid.y + (corner.y - mid.y) * sag)
            all.append(Strand(from: a, to: b, bend: bend, length: hypot(b.x - a.x, b.y - a.y)))
        }
        // Spokes out and back, then rings from the outside in, each starting where the last one ended.
        for i in 0..<spokes {
            i % 2 == 0 ? add(corner, point(i, 1), sag: 0) : add(point(i, 1), corner, sag: 0)
        }
        for (ring, share) in ([0.97, 0.8, 0.63, 0.46, 0.29] as [CGFloat]).enumerated() {
            for i in 0..<spokes - 1 {
                let a = ring % 2 == 0 ? spokes - 1 - i : i, b = ring % 2 == 0 ? a - 1 : a + 1
                add(point(a, share), point(b, share), sag: 0.2)
            }
        }
        strands = all
        length = all.reduce(0) { $0 + $1.length }
    }

    /// A round one, held by two threads from the top of the screen.
    init(around hub: CGPoint, radius: CGFloat, top: CGFloat) {
        corner = hub
        self.hub = hub
        self.radius = radius
        keepFor = 11
        let spokes = 11, turns = 4
        self.spokes = spokes
        func point(_ spoke: Int, _ share: CGFloat) -> CGPoint {
            let i = spoke % spokes, a = (CGFloat(i) + 0.18 * sin(CGFloat(i) * 2.4)) / CGFloat(spokes) * 2 * .pi + .pi / 2
            let r = radius * share * (1 + 0.07 * sin(CGFloat(i) * 3.7))
            return CGPoint(x: hub.x + cos(a) * r, y: hub.y + sin(a) * r)
        }
        func straight(_ a: CGPoint, _ b: CGPoint) -> Strand {
            Strand(from: a, to: b, bend: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), length: hypot(b.x - a.x, b.y - a.y))
        }
        struts = (0..<spokes).map { straight(hub, point($0, 1.08)) }
        for i in [1, spokes - 1] {
            let rim = point(i, 1.08)
            struts.append(straight(point(i, 1), CGPoint(x: rim.x + (rim.x - hub.x) * 0.9, y: top)))
        }
        // One thread round and round, from the middle to the rim.
        let count = spokes * turns
        strands = (0..<count).map { i in
            let a = point(i, 0.2 + 0.78 * CGFloat(i) / CGFloat(count)), b = point(i + 1, 0.2 + 0.78 * CGFloat(i + 1) / CGFloat(count))
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            return Strand(from: a, to: b, bend: CGPoint(x: mid.x + (hub.x - mid.x) * 0.16, y: mid.y + (hub.y - mid.y) * 0.16), length: hypot(b.x - a.x, b.y - a.y))
        }
        length = strands.reduce(0) { $0 + $1.length }
    }

    var done: Bool { spun >= length }

    /// Nobody's used it for `seconds`. In the end it comes apart the way it was made, only faster.
    mutating func leave(for seconds: Double) {
        empty = seconds
        let left = CGFloat(max(0, keepFor - seconds))
        if left < 1.1 {
            spun = min(spun, length * max(0, (left - 0.3) / 0.8))
            shot = min(shot, left / 0.3)
        }
    }

    /// What's spun so far, and where the thread is being laid.
    func path() -> (path: CGPath, tip: CGPoint) {
        let path = CGMutablePath()
        for s in struts where shot > 0 {
            path.move(to: s.from)
            path.addLine(to: CGPoint(x: s.from.x + (s.to.x - s.from.x) * shot, y: s.from.y + (s.to.y - s.from.y) * shot))
        }
        var left = spun, tip = corner
        for s in strands {
            guard left > 0 else {
                break
            }
            let t = min(1, left / s.length)
            // The first part of a curve is a curve itself.
            let bend = CGPoint(x: s.from.x + (s.bend.x - s.from.x) * t, y: s.from.y + (s.bend.y - s.from.y) * t)
            let far = CGPoint(x: s.bend.x + (s.to.x - s.bend.x) * t, y: s.bend.y + (s.to.y - s.bend.y) * t)
            tip = CGPoint(x: bend.x + (far.x - bend.x) * t, y: bend.y + (far.y - bend.y) * t)
            path.move(to: s.from)
            path.addQuadCurve(to: tip, control: bend)
            left -= s.length
        }
        return (path, tip)
    }
}
