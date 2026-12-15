import AppKit

/// The small round web the pet weaves while you type: one thread for each key. She turns it as she goes, so the
/// newest thread is always by her paws. A finished one glints and drifts away, and she starts another.
final class PetWeaving {
    private struct Thread {
        let from: CGPoint, to: CGPoint, bend: CGPoint
        /// Which way round the web its middle is.
        let angle: CGFloat
        /// 0 for the spokes, then which ring.
        let ring: Int
    }

    /// One pattern: how many spokes, how the rings hang between them and how far out each corner is.
    private struct Pattern {
        let spokes: Int
        let sag: CGFloat
        let reach: (Int) -> CGFloat
        let colors: [Int]

        static let all = [
            Pattern(spokes: 12, sag: 0.16, reach: { _ in 1 }, colors: [0, 1, 0, 2, 0, 1]),
            // A star.
            Pattern(spokes: 10, sag: 0, reach: { $0 % 2 == 0 ? 1 : 0.68 }, colors: [1, 1, 2, 0, 1, 2]),
            // A flower: the rings bulge out.
            Pattern(spokes: 8, sag: -0.3, reach: { _ in 0.86 }, colors: [2, 0, 2, 1, 2, 0]),
            // Snowflake.
            Pattern(spokes: 12, sag: 0.3, reach: { $0 % 2 == 0 ? 1 : 0.82 }, colors: [0, 0, 1, 0, 0, 2]),
            Pattern(spokes: 16, sag: 0.08, reach: { $0 % 4 == 0 ? 1 : $0 % 2 == 0 ? 0.9 : 0.8 }, colors: [1, 2, 0, 1, 2, 0]),
        ]
    }

    let layer = CALayer()
    private let wheel = CALayer()
    private let inks = CAShapeLayer(), lines: [CAShapeLayer], knots = CAShapeLayer()
    private let radius: CGFloat
    private let k: CGFloat
    private var threads: [Thread] = []
    private var pattern = Int.random(in: 0..<Pattern.all.count)
    /// Keys pressed for this web, and how much of it is drawn. The drawing catches up smoothly.
    private var keys = 0
    private var drawn: CGFloat = 0
    private var turn: CGFloat = 0
    private var shown: CGFloat = 0
    private var pluck: CGFloat = 0
    private var gone: [(layer: CALayer, age: Double, at: CGPoint, turn: CGFloat)] = []
    /// Seconds since one was finished, for a moment of pride.
    private(set) var sinceDone = 60.0

    static let rings = 6
    private static let colors = [ComicBurst.white, ComicBurst.cyan, ComicBurst.magenta, ComicBurst.palettes[0].fill]

    init(size: CGFloat) {
        k = size
        radius = 37 * size
        lines = PetWeaving.colors.map { _ in CAShapeLayer() }
        for (l, color, width) in [(inks, ComicBurst.ink, 3.5)] + zip(lines, PetWeaving.colors).map({ ($0, $1, 1.7) }) as [(CAShapeLayer, CGColor, CGFloat)] {
            l.strokeColor = color
            l.fillColor = nil
            l.lineWidth = width * size
            l.lineCap = .round
            l.lineJoin = .round
            wheel.addSublayer(l)
        }
        knots.fillColor = ComicBurst.white
        knots.strokeColor = ComicBurst.ink
        knots.lineWidth = size
        wheel.addSublayer(knots)
        layer.addSublayer(wheel)
        wheel.isHidden = true
        begin()
    }

    /// Whether there's anything to see.
    var busy: Bool { shown > 0.01 || !gone.isEmpty }

    private func begin() {
        pattern = (pattern + .random(in: 1..<Pattern.all.count)) % Pattern.all.count
        let p = Pattern.all[pattern]
        func point(_ spoke: Int, _ share: CGFloat) -> CGPoint {
            ComicBurst.polar(CGFloat(spoke) / CGFloat(p.spokes) * 2 * .pi, radius * p.reach(spoke % p.spokes) * share)
        }
        threads = (0..<p.spokes).map { i in
            let end = point(i, 1.06)
            return Thread(from: .zero, to: end, bend: CGPoint(x: end.x / 2, y: end.y / 2), angle: CGFloat(i) / CGFloat(p.spokes) * 2 * .pi, ring: 0)
        }
        // Round and round, from the middle out.
        for ring in 1...PetWeaving.rings {
            let share = 0.16 + 0.84 * CGFloat(ring) / CGFloat(PetWeaving.rings)
            for i in 0..<p.spokes {
                let a = point(i, share), b = point(i + 1, share)
                let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                threads.append(Thread(from: a, to: b, bend: CGPoint(x: mid.x * (1 - p.sag), y: mid.y * (1 - p.sag)),
                                      angle: (CGFloat(i) + 0.5) / CGFloat(p.spokes) * 2 * .pi, ring: ring))
            }
        }
        keys = 0
        drawn = 0
    }

    /// Moves it on. `side` is which side of her it's on, and `centre` where.
    func update(_ dt: Double, keys pressed: Int, weaving: Bool, centre: CGPoint, side: CGFloat) {
        sinceDone += dt
        keys += pressed
        if pressed > 0 {
            pluck = 1
        }
        pluck *= CGFloat(exp(-dt * 9))
        shown += ((weaving ? 1 : 0) - shown) * CGFloat(1 - exp(-dt * (weaving ? 9 : 7)))
        // It follows the keys without jumping, and quicker the further behind it is.
        let before = drawn
        drawn = min(min(CGFloat(keys), CGFloat(threads.count)), drawn + CGFloat(dt) * max(5, (CGFloat(keys) - drawn) * 9))

        let current = threads[min(threads.count - 1, Int(drawn))]
        var off = (side > 0 ? .pi : 0) - current.angle - turn
        off -= (off / (2 * .pi)).rounded() * 2 * .pi
        turn += off * CGFloat(1 - exp(-dt * 7))

        if drawn != before || wheel.isHidden {
            redraw()
        }
        wheel.isHidden = shown < 0.01
        layer.position = .zero
        wheel.position = centre
        let s = shown * (1 + 0.035 * pluck)
        wheel.transform = CATransform3DScale(CATransform3DMakeRotation(turn, 0, 0, 1), s, s, 1)
        if drawn >= CGFloat(threads.count) {
            letGo(at: centre)
            begin()
            redraw()
            shown = 0.02
        }
        drift(dt)
    }

    private func redraw() {
        let ink = CGMutablePath(), colored = lines.map { _ in CGMutablePath() }, dots = CGMutablePath()
        let p = Pattern.all[pattern]
        for (i, t) in threads.enumerated() {
            let part = min(1, drawn - CGFloat(i))
            guard part > 0 else {
                break
            }
            let bend = CGPoint(x: t.from.x + (t.bend.x - t.from.x) * part, y: t.from.y + (t.bend.y - t.from.y) * part)
            let far = CGPoint(x: t.bend.x + (t.to.x - t.bend.x) * part, y: t.bend.y + (t.to.y - t.bend.y) * part)
            let tip = CGPoint(x: bend.x + (far.x - bend.x) * part, y: bend.y + (far.y - bend.y) * part)
            let color = t.ring == 0 ? 0 : p.colors[t.ring - 1] + 1
            for path in [ink, colored[color]] {
                path.move(to: t.from)
                path.addQuadCurve(to: tip, control: bend)
            }
            // A drop of dew where the outer threads are tied.
            if part == 1, t.ring == PetWeaving.rings || (t.ring == 3 && i % 2 == 0) {
                let r = (t.ring == 3 ? 1.5 : 2.1) * k
                dots.addEllipse(in: CGRect(x: t.to.x - r, y: t.to.y - r, width: 2 * r, height: 2 * r))
            }
        }
        inks.path = ink
        zip(lines, colored).forEach { $0.path = $1 }
        knots.path = dots
    }

    /// The finished web leaves as it is, on its own.
    private func letGo(at p: CGPoint) {
        sinceDone = 0
        let copy = CALayer()
        for l in [inks] + lines + [knots] {
            let c = CAShapeLayer()
            c.path = l.path
            c.strokeColor = l.strokeColor
            c.fillColor = l.fillColor
            c.lineWidth = l.lineWidth
            c.lineCap = .round
            c.lineJoin = .round
            copy.addSublayer(c)
        }
        // The glint that runs over it.
        let glint = CAShapeLayer()
        glint.path = inks.path
        glint.strokeColor = ComicBurst.white
        glint.fillColor = nil
        glint.lineWidth = 3 * k
        glint.lineCap = .round
        copy.addSublayer(glint)
        layer.addSublayer(copy)
        gone.append((copy, 0, p, turn))
    }

    private func drift(_ dt: Double) {
        for i in gone.indices {
            gone[i].age += dt
            let g = gone[i], t = CGFloat(g.age)
            // Holds still for the glint, then floats up, slowly turning.
            let up = max(0, t - 0.35)
            g.layer.position = CGPoint(x: g.at.x + 10 * k * sin(up * 2.2), y: g.at.y + 46 * k * up * up)
            let s = 1 + 0.14 * max(0, 1 - t / 0.3) + 0.12 * up
            g.layer.transform = CATransform3DScale(CATransform3DMakeRotation(g.turn + 0.5 * up, 0, 0, 1), s, s, 1)
            g.layer.opacity = Float(min(1, max(0, (2 - t) / 0.9)))
            g.layer.sublayers?.last?.opacity = Float(max(0, 1 - t / 0.35))
        }
        gone.removeAll { g in
            guard g.age > 2 else {
                return false
            }
            g.layer.removeFromSuperlayer()
            return true
        }
    }
}
