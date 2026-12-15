import AppKit

/// What the pet weaves while you type: a picture out of one long thread, a stitch at a time, and you only find out
/// what it is as you go. She shoots the thread to the next corner, ties it there and laces the middle. When it's
/// finished it pops into colour. Then she pulls the end, it all comes undone, and she eats the thread.
final class PetWeaving {
    /// Corners are marked with a *, and the thread goes round everything else in a curve. A line that ends in z
    /// closes. The first one is the outline, which gets laced.
    struct Picture {
        let name: String
        let color: UInt32
        let lines: [String]
        var eyes: [CGPoint] = []
        var eye: CGFloat = 10
        var laced = true

        static let all = [
            Picture(name: "heart", color: 0xFF3B5C, lines: ["0,-92* -55,-38 -92,12 -88,62 -50,88 -12,70 0,44* 12,70 50,88 88,62 92,12 55,-38 z"]),
            Picture(name: "star", color: 0xFFD91A, lines: ["0,98* -26,36* -94,30* -42,-14* -58,-80* 0,-44* 58,-80* 42,-14* 94,30* 26,36* z"]),
            Picture(name: "moon", color: 0xFFD91A, lines: ["30,92* -35,85 -80,35 -85,-25 -45,-80 20,-92 76,-52* 15,-52 -20,-5 -12,50 z",
                                                           "55,62* 63,38* 86,30* 63,22* 55,-2* 47,22* 24,30* 47,38* z"]),
            Picture(name: "bolt", color: 0xFFD91A, lines: ["20,98* -62,-10* -10,-10* -34,-98* 64,24* 10,24* 56,98* z"]),
            Picture(name: "cat", color: 0x9B5CFF, lines: ["-82,92* -40,60 0,64 40,60 82,92* 86,20 70,-38 30,-72 -30,-72 -70,-38 -86,20 z",
                                                          "-18,-36 -9,-45 0,-34* 9,-45 18,-36", "46,-16* 104,-6*", "44,-30* 102,-38*", "-46,-16* -104,-6*", "-44,-30* -102,-38*"],
                    eyes: [CGPoint(x: -34, y: 2), CGPoint(x: 34, y: 2)], eye: 13),
            Picture(name: "ghost", color: 0xB9F3FF, lines: ["-62,-90* -68,-10 -62,45 -32,86 0,94 32,86 62,45 68,-10 62,-90* 40,-66 20,-90* 0,-66 -20,-90* -40,-66 z"],
                    eyes: [CGPoint(x: -22, y: 36), CGPoint(x: 22, y: 36), CGPoint(x: 0, y: 4)], eye: 11),
            Picture(name: "fish", color: 0xFF8A1F, lines: ["92,0* 70,30 28,54 -20,46 -56,12 -94,52* -78,0 -94,-52* -56,-12 -20,-46 28,-54 70,-30 z", "34,40 20,0 34,-40"],
                    eyes: [CGPoint(x: 58, y: 12)], eye: 10),
            Picture(name: "mug", color: 0xFF3B5C, lines: ["-72,46* -64,-84* 36,-84* 44,46* z", "43,26* 84,24 86,-34 38,-38*", "-42,60 -52,74 -36,88 -44,102", "-8,60 -18,74 -2,88 -10,102"]),
            Picture(name: "crown", color: 0xFFD91A, lines: ["-84,-66* -96,52* -46,2* 0,82* 46,2* 96,52* 84,-66* z", "-86,-42* 86,-42*"]),
            Picture(name: "butterfly", color: 0xFF4FB0, lines: ["0,26* 36,84 86,82 88,26 42,0* 70,-28 60,-78 22,-72 0,-34* -22,-72 -60,-78 -70,-28 -42,0* -88,26 -86,82 -36,84 z",
                                                                "0,26* 0,-34*", "0,26* 8,60 26,78", "0,26* -8,60 -26,78"]),
            Picture(name: "mushroom", color: 0xFF3B5C, lines: ["-92,-4* -82,46 -42,82 0,90 42,82 82,46 92,-4* 46,-16 0,-18 -46,-16 z", "-30,-17* -28,-52 -38,-84 0,-92 38,-84 28,-52 30,-17*",
                                                               "-40,18 -24,32 -40,48 -56,32 z", "16,40 32,55 16,70 0,55 z", "48,6 60,18 48,30 36,18 z"], laced: false),
            Picture(name: "rocket", color: 0x2F9BFF, lines: ["0,98* 34,58 42,10 34,-40* 72,-80* 26,-64* -26,-64* -72,-80* -34,-40* -42,10 -34,58 z", "0,8 18,26 0,44 -18,26 z", "-18,-65* -16,-84 0,-108* 16,-84 18,-65*"]),
            Picture(name: "gem", color: 0x35E0F5, lines: ["-52,72* 52,72* 96,20* 0,-92* -96,20* z", "-96,20* -34,20* 34,20* 96,20*", "-52,72* -34,20* 0,-92* 34,20* 52,72*", "-34,20* 0,72* 34,20*"], laced: false),
        ]
    }

    private struct Stitch {
        let from: CGPoint, bend: CGPoint, to: CGPoint
        /// The knots it's tied to, which take it along.
        let a: Int, b: Int
        let width: CGFloat
        let tied: Bool
    }

    private struct Knot {
        let at: CGPoint
        var off = CGPoint.zero, speed = CGPoint.zero
        var age: Double?
    }

    /// The parts of finishing one, in seconds from the last stitch.
    private static let shown = 1.25, undone = 2.0
    /// How many keys a picture takes.
    private static let keys: CGFloat = 60

    let layer = CALayer()
    private let silk: SilkLayer
    private let fill = CAShapeLayer(), dots = CAShapeLayer(), eyes = CAShapeLayer(), shines = CAShapeLayer()
    private let radius: CGFloat
    private let k: CGFloat
    private let only: Int?
    private var bag: [Int] = []
    private var picture = Picture.all[0]
    private var stitches: [Stitch] = []
    private var knots: [Knot] = []
    private var outline = 0
    private var dotting = CGMutablePath()
    /// How far the keys have got with this one, in stitches, and how much of it is there. That catches up smoothly.
    private var earned: CGFloat = 0
    private var drawn: CGFloat = 0
    private var pluck: CGFloat = 0
    private var sway: CGFloat = 0, swaySpeed: CGFloat = 0
    private var clock = 0.0
    /// Seconds since the last stitch went in, and whether it's all been eaten since.
    private var finished: Double?
    private(set) var sinceEaten = 60.0

    /// `only` is for looking at one of them.
    init(size: CGFloat, only: Int? = nil) {
        k = size
        radius = 47 * size
        self.only = only
        silk = SilkLayer(unit: size, outline: 0.9)
        dots.fillColor = CGColor(gray: 0, alpha: 0.16)
        eyes.fillColor = ComicBurst.ink
        shines.fillColor = ComicBurst.white
        [fill, dots, silk.layer, eyes, shines].forEach { layer.addSublayer($0) }
        begin()
    }

    /// Pleased with a finished one.
    var proud: Bool { finished.map { $0 < PetWeaving.shown } ?? false }
    var reeling: Bool { finished.map { $0 >= PetWeaving.shown } ?? false }

    // MARK: The pattern

    private func begin() {
        if bag.isEmpty {
            bag = Picture.all.indices.shuffled()
        }
        picture = Picture.all[only ?? bag.removeLast()]
        stitches = []
        knots = []
        for (i, line) in picture.lines.enumerated() {
            stitch(line, width: i == 0 ? 1.7 : 1.15)
            if i == 0 {
                outline = stitches.count
                if picture.laced {
                    // The details go on top of the lace.
                    lace()
                }
            }
        }
        fill.fillColor = Ink.hex(picture.color)
        dot()
        earned = 0
        drawn = 0
        finished = nil
    }

    private func knot(_ p: CGPoint) -> Int {
        if let i = knots.firstIndex(where: { hypot($0.at.x - p.x, $0.at.y - p.y) < 0.5 }) {
            return i
        }
        knots.append(Knot(at: p))
        return knots.count - 1
    }

    private func stitch(_ line: String, width: CGFloat) {
        var parts = line.split(separator: " ")
        let closed = parts.last == "z"
        if closed {
            parts.removeLast()
        }
        let points: [(CGPoint, Bool)] = parts.map { part in
            let xy = part.filter { $0 != "*" }.split(separator: ",").map { CGFloat(Double($0) ?? 0) / 100 * radius }
            return (CGPoint(x: xy[0], y: xy[1]), part.hasSuffix("*"))
        }
        let n = points.count
        for i in 0..<(closed ? n : n - 1) {
            let (a, aSharp) = points[i], (b, bSharp) = points[(i + 1) % n]
            let before = aSharp || (!closed && i == 0) ? nil : points[(i + n - 1) % n].0
            let after = bSharp || (!closed && i == n - 2) ? nil : points[(i + 2) % n].0
            // So that it runs on smoothly from the one before and into the next.
            let p = before ?? CGPoint(x: 2 * a.x - b.x, y: 2 * a.y - b.y), q = after ?? CGPoint(x: 2 * b.x - a.x, y: 2 * b.y - a.y)
            let bend = CGPoint(x: (5 * (a.x + b.x) - p.x - q.x) / 8, y: (5 * (a.y + b.y) - p.y - q.y) / 8)
            stitches.append(Stitch(from: a, bend: bend, to: b, a: knot(a), b: knot(b), width: width, tied: true))
        }
    }

    /// The outline as short straight lines.
    private var edge: [CGPoint] {
        stitches.prefix(outline).flatMap { s in
            (0..<6).map { i in
                let t = CGFloat(i) / 6, u = 1 - t
                return CGPoint(x: u * u * s.from.x + 2 * u * t * s.bend.x + t * t * s.to.x, y: u * u * s.from.y + 2 * u * t * s.bend.y + t * t * s.to.y)
            }
        }
    }

    /// To and fro across the outline, one way and then the other.
    private func lace() {
        let edge = edge, tied = knots.indices
        func nearest(_ p: CGPoint) -> Int {
            tied.min { hypot(knots[$0].at.x - p.x, knots[$0].at.y - p.y) < hypot(knots[$1].at.x - p.x, knots[$1].at.y - p.y) } ?? 0
        }
        for (way, angle) in [CGFloat.pi * 0.3, .pi * 0.7].enumerated() {
            let along = CGPoint(x: cos(angle), y: sin(angle)), gap = radius * 0.36
            var back = false
            for row in -3...3 {
                let off = (CGFloat(row) + 0.07) * gap
                // How far along this row it crosses the outline.
                var crossings: [CGFloat] = []
                for i in edge.indices {
                    let p = edge[i], q = edge[(i + 1) % edge.count]
                    let dp = p.y * along.x - p.x * along.y - off, dq = q.y * along.x - q.x * along.y - off
                    guard (dp < 0) != (dq < 0) else {
                        continue
                    }
                    let x = Silk.mix(p, q, dp / (dp - dq))
                    crossings.append(x.x * along.x + x.y * along.y)
                }
                crossings.sort()
                var runs = stride(from: 0, to: crossings.count - 1, by: 2).map { (crossings[$0], crossings[$0 + 1]) }.filter { $0.1 - $0.0 > radius * 0.22 }
                if back {
                    runs = runs.reversed().map { ($0.1, $0.0) }
                }
                back.toggle()
                for (s, t) in runs {
                    func at(_ d: CGFloat) -> CGPoint {
                        CGPoint(x: along.x * d - along.y * off, y: along.y * d + along.x * off)
                    }
                    let a = at(s), b = at(t), m = at((s + t) / 2), slack = abs(t - s) * (way == 0 ? 0.05 : 0.03)
                    stitches.append(Stitch(from: a, bend: CGPoint(x: m.x, y: m.y - slack), to: b, a: nearest(a), b: nearest(b), width: 0.5, tied: false))
                }
            }
        }
    }

    /// Print dots for the colour, bigger towards the bottom.
    private func dot() {
        dotting = CGMutablePath()
        let shape = CGMutablePath(), pitch = radius * 0.115
        shape.addLines(between: edge)
        shape.closeSubpath()
        for row in -10...10 {
            for column in -10...10 {
                let p = CGPoint(x: (CGFloat(column) + (row % 2 == 0 ? 0 : 0.5)) * pitch, y: CGFloat(row) * pitch)
                let r = pitch * min(0.48, max(0, 0.22 - p.y / radius * 0.42))
                guard r > 0.4, [(-r, 0), (r, 0), (0, -r), (0, r)].allSatisfy({ shape.contains(CGPoint(x: p.x + $0.0, y: p.y + $0.1)) }) else {
                    continue
                }
                dotting.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            }
        }
    }

    // MARK: Weaving

    /// Moves it on. `paw` is where she holds the thread, and `centre` where the picture goes.
    func update(_ dt: Double, keys: Int, weaving: Bool, centre: CGPoint, paw: CGPoint) {
        clock += dt
        sinceEaten += dt
        let count = CGFloat(stitches.count)
        earned += CGFloat(keys) * count / PetWeaving.keys
        if keys > 0 {
            pluck = 1
        }
        pluck *= CGFloat(exp(-dt * 7))
        let before = Int(drawn), hold = CGPoint(x: paw.x - centre.x, y: paw.y - centre.y)
        if let t = finished {
            let now = t + dt
            finished = now
            if now > PetWeaving.shown {
                // Slowly at first, then all at once.
                let u = CGFloat(min(1, (now - PetWeaving.shown) / (PetWeaving.undone - PetWeaving.shown)))
                drawn = count * (1 - u * u * (1.5 - 0.5 * u))
            }
            if now >= PetWeaving.undone {
                // What you typed meanwhile goes into the next one.
                let ahead = max(0, earned - count)
                begin()
                earned = min(ahead, 5)
                sinceEaten = 0
            }
        } else if weaving {
            // It follows the keys without jumping, and quicker the further behind it is.
            drawn = min(min(earned, count), drawn + CGFloat(dt) * max(3, (earned - drawn) * 11))
            for i in before..<max(before, min(stitches.count, Int(drawn))) {
                tie(stitches[i], pulledTo: hold)
            }
            if drawn >= count {
                finished = 0
                // Everything jumps outwards.
                for i in knots.indices {
                    let p = knots[i].at, d = max(1, hypot(p.x, p.y))
                    knots[i].speed = CGPoint(x: p.x / d * 190 * k, y: p.y / d * 190 * k)
                }
            }
        } else {
            // She takes it along, and gets it out again next time.
            drawn = max(0, drawn - CGFloat(dt) * max(14, drawn * 8))
        }

        for _ in 0..<4 {
            let h = CGFloat(dt) / 4
            for i in knots.indices {
                knots[i].speed.x += (-knots[i].off.x * 1250 - knots[i].speed.x * 9) * h
                knots[i].speed.y += (-knots[i].off.y * 1250 - knots[i].speed.y * 9) * h
                knots[i].off.x += knots[i].speed.x * h
                knots[i].off.y += knots[i].speed.y * h
            }
            swaySpeed += (-sway * 60 - swaySpeed * 3.5) * h
            sway += swaySpeed * h
        }
        for i in knots.indices {
            knots[i].age = knots[i].age.map { $0 + dt }
        }

        layer.isHidden = drawn <= 0.01
        guard !layer.isHidden else {
            return
        }
        redraw(at: centre, hold: hold)
    }

    /// The thread got there. It twangs, and so does what's next to it.
    private func tie(_ s: Stitch, pulledTo hold: CGPoint) {
        let p = knots[s.b].at, d = max(1, hypot(hold.x - p.x, hold.y - p.y))
        let pull = CGPoint(x: (hold.x - p.x) / d, y: (hold.y - p.y) / d), force = (s.tied ? 150 : 110) * k
        for (i, share) in [(s.b, 1), (s.a, 0.45)] as [(Int, CGFloat)] {
            knots[i].speed.x += pull.x * force * share
            knots[i].speed.y += pull.y * force * share
        }
        knots[s.b].age = 0
        knots[s.a].age = knots[s.a].age ?? 0
        swaySpeed += (p.x * pull.y - p.y * pull.x) / radius * 0.5
    }

    private func redraw(at centre: CGPoint, hold: CGPoint) {
        let t = finished ?? 0, pop = finished == nil || reeling ? 0 : CGFloat(exp(-t * 5) * sin(t * 21)) * 0.2
        let angle = sway + 0.025 * CGFloat(sin(clock * 1.6)), size = 1 + pop
        let turned = CGAffineTransform(rotationAngle: angle).scaledBy(x: size, y: size)
        func moved(_ p: CGPoint, _ i: Int) -> CGPoint {
            CGPoint(x: p.x + knots[i].off.x, y: p.y + knots[i].off.y).applying(turned)
        }
        let web = Silk(unit: k)
        var tip: CGPoint?
        for (i, s) in stitches.enumerated() {
            let part = min(1, drawn - CGFloat(i))
            guard part > 0 else {
                break
            }
            let a = moved(s.from, s.a), b = moved(s.to, s.b), offA = knots[s.a].off, offB = knots[s.b].off
            let bend = CGPoint(x: s.bend.x + (offA.x + offB.x) / 2, y: s.bend.y + (offA.y + offB.y) / 2).applying(turned)
            web.thread(a, bend, b, width: s.width, part: part, flare: s.tied ? 0.3 : 1)
            let u = 1 - part
            tip = CGPoint(x: u * u * a.x + 2 * u * part * bend.x + part * part * b.x, y: u * u * a.y + 2 * u * part * bend.y + part * part * b.y)
        }
        // A drop of dew on each corner that's there.
        let there = stitches.prefix(outline).enumerated().reduce(into: Set<Int>()) { found, s in
            if CGFloat(s.offset) < drawn {
                found.insert(s.element.a)
            }
            if CGFloat(s.offset + 1) <= drawn {
                found.insert(s.element.b)
            }
        }
        for i in there {
            let n = knots[i]
            if let age = n.age {
                web.drop(CGPoint(x: n.at.x + n.off.x, y: n.at.y + n.off.y).applying(turned), (1.5 + 2.4 * CGFloat(exp(-age * 8))) * k)
            }
        }
        if let tip = tip, !proud {
            // From her paw to where she is: tight when a key comes, then it goes slack.
            let slack = (reeling ? 0.02 : 0.2 * (1 - pluck)) * hypot(tip.x - hold.x, tip.y - hold.y)
            web.thread(hold, CGPoint(x: (hold.x + tip.x) / 2, y: (hold.y + tip.y) / 2 - slack), tip, width: 0.85)
        } else if let near = knots.filter({ $0.age != nil }).min(by: { hypot($0.at.x - hold.x, $0.at.y - hold.y) < hypot($1.at.x - hold.x, $1.at.y - hold.y) }) {
            web.thread(hold, CGPoint(x: near.at.x + near.off.x, y: near.at.y + near.off.y).applying(turned), width: 0.85)
        }
        silk.show(web)
        // The colours slip further apart as it pops.
        silk.place(at: centre, apart: 0.8 + (proud ? 1.6 * CGFloat(exp(-t * 6)) : 0))

        let color = proud ? min(1, CGFloat(t) / 0.07) : finished == nil ? 0 : max(0, 1 - CGFloat(t - PetWeaving.shown) / 0.12)
        for l in [fill, dots, eyes, shines] {
            l.isHidden = color == 0
            l.opacity = Float(color)
            l.position = centre
        }
        guard color > 0 else {
            return
        }
        let shape = CGMutablePath()
        for (i, s) in stitches.prefix(outline).enumerated() {
            if i == 0 {
                shape.move(to: moved(s.from, s.a))
            }
            let offA = knots[s.a].off, offB = knots[s.b].off
            shape.addQuadCurve(to: moved(s.to, s.b), control: CGPoint(x: s.bend.x + (offA.x + offB.x) / 2, y: s.bend.y + (offA.y + offB.y) / 2).applying(turned))
        }
        fill.path = shape
        var change = turned
        dots.path = dotting.copy(using: &change)
        let dark = CGMutablePath(), light = CGMutablePath()
        // They blink once.
        let open = t > 0.75 && t < 0.87 ? 0.15 : min(1, CGFloat(t) / 0.12)
        for e in picture.eyes {
            let p = CGPoint(x: e.x / 100 * radius, y: e.y / 100 * radius), r = picture.eye / 100 * radius
            dark.addEllipse(in: CGRect(x: p.x - r, y: p.y - r * 1.25 * open, width: 2 * r, height: 2.5 * r * open), transform: turned)
            if open > 0.5 {
                light.addEllipse(in: CGRect(x: p.x - r * 0.5, y: p.y + r * 0.2, width: r * 0.7, height: r * 0.7), transform: turned)
            }
        }
        eyes.path = dark
        shines.path = light
    }
}
