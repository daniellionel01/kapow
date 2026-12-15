import AppKit

/// The small round web the pet weaves while you type, a bit more of it with each key. She turns it as she goes, so
/// the newest thread is always by her paws. When it's finished she plucks it, reels it back in and eats it, as
/// spiders do, and starts another.
final class PetWeaving {
    private struct Thread {
        let from: CGPoint, to: CGPoint, bend: CGPoint
        /// Which way round the web its middle is.
        let angle: CGFloat
        let outermost: Bool
    }

    /// How many spokes and rings, how the rings hang between the spokes and how far out each corner is.
    private struct Pattern {
        let spokes: Int, rings: Int
        let sag: CGFloat
        let reach: (Int) -> CGFloat

        static let all = [
            Pattern(spokes: 8, rings: 3, sag: 0.2, reach: { _ in 1 }),
            // A star.
            Pattern(spokes: 10, rings: 2, sag: 0, reach: { $0 % 2 == 0 ? 1.04 : 0.62 }),
            // Snowflake.
            Pattern(spokes: 6, rings: 3, sag: 0.24, reach: { _ in 1.02 }),
            // Lopsided, like a real one.
            Pattern(spokes: 9, rings: 3, sag: 0.16, reach: { 0.94 + 0.12 * sin(CGFloat($0) * 2.3) }),
        ]
    }

    /// The parts of finishing one, in seconds from the last thread.
    private static let ripple = 0.5, reeled = 1.3
    /// How much of a thread a key is good for.
    private static let share: CGFloat = 0.5

    let layer = CALayer()
    private let cyan = CAShapeLayer(), magenta = CAShapeLayer(), ink = CAShapeLayer(), white = CAShapeLayer(), dew = CAShapeLayer()
    private let radius: CGFloat
    private let k: CGFloat
    private var threads: [Thread] = []
    private var pattern = Int.random(in: 0..<Pattern.all.count)
    /// How far the keys have got with this web, in threads, and how much of it is drawn. The drawing catches up smoothly.
    private var earned: CGFloat = 0
    private var drawn: CGFloat = 0
    private var turn: CGFloat = 0
    private var pluck: CGFloat = 0
    /// Seconds since the last thread went in, and whether it's all been eaten since.
    private var finished: Double?
    private(set) var sinceEaten = 60.0

    init(size: CGFloat) {
        k = size
        radius = 43 * size
        for (l, color, width) in [(cyan, ComicBurst.cyan, 1.3), (magenta, ComicBurst.magenta, 1.3), (ink, ComicBurst.ink, 2.7),
                                  (white, ComicBurst.white, 1.3)] as [(CAShapeLayer, CGColor, CGFloat)] {
            l.strokeColor = color
            l.fillColor = nil
            l.lineWidth = width * size
            l.lineCap = .round
            l.lineJoin = .round
            layer.addSublayer(l)
        }
        dew.fillColor = ComicBurst.white
        dew.strokeColor = ComicBurst.ink
        dew.lineWidth = 0.9 * size
        layer.addSublayer(dew)
        begin()
    }

    /// Pleased with a finished one.
    var proud: Bool { finished.map { $0 < PetWeaving.ripple } ?? false }
    var reeling: Bool { finished.map { $0 >= PetWeaving.ripple } ?? false }

    private func begin() {
        pattern = (pattern + .random(in: 1..<Pattern.all.count)) % Pattern.all.count
        let p = Pattern.all[pattern]
        func point(_ spoke: Int, _ share: CGFloat) -> CGPoint {
            ComicBurst.polar(CGFloat(spoke) / CGFloat(p.spokes) * 2 * .pi, radius * p.reach(spoke % p.spokes) * share)
        }
        func thread(_ a: CGPoint, _ b: CGPoint, sag: CGFloat, at spoke: CGFloat, outermost: Bool = false) -> Thread {
            let mid = CGPoint(x: (a.x + b.x) / 2 * (1 - sag), y: (a.y + b.y) / 2 * (1 - sag))
            return Thread(from: a, to: b, bend: mid, angle: spoke / CGFloat(p.spokes) * 2 * .pi, outermost: outermost)
        }
        threads = (0..<p.spokes).map { thread(.zero, point($0, 1.08), sag: 0, at: CGFloat($0)) }
        // Round and round from the middle out, with wider gaps further out.
        for ring in 1...p.rings {
            let share = 0.14 + 0.84 * pow(CGFloat(ring) / CGFloat(p.rings), 1.15)
            threads += (0..<p.spokes).map { thread(point($0, share), point($0 + 1, share), sag: p.sag, at: CGFloat($0) + 0.5, outermost: ring == p.rings) }
        }
        earned = 0
        drawn = 0
        finished = nil
    }

    /// Moves it on. `side` is which side of her it's on, and `centre` where.
    func update(_ dt: Double, keys: Int, weaving: Bool, centre: CGPoint, side: CGFloat) {
        sinceEaten += dt
        earned += CGFloat(keys) * PetWeaving.share
        if keys > 0 {
            pluck = 1
        }
        pluck *= CGFloat(exp(-dt * 9))
        let count = CGFloat(threads.count)
        if let t = finished {
            let now = t + dt
            finished = now
            if now > PetWeaving.ripple {
                // Slowly at first, then all at once.
                let u = CGFloat(min(1, (now - PetWeaving.ripple) / (PetWeaving.reeled - PetWeaving.ripple)))
                drawn = count * (1 - u * u * (1.6 - 0.6 * u))
            }
            if now >= PetWeaving.reeled {
                // What you typed meanwhile goes into the next one.
                let ahead = max(0, earned - count)
                begin()
                earned = min(ahead, 12)
                sinceEaten = 0
            }
        } else if weaving {
            // It follows the keys without jumping, and quicker the further behind it is.
            drawn = min(min(earned, count), drawn + CGFloat(dt) * max(4, (earned - drawn) * 8))
            if drawn >= count {
                finished = 0
            }
        } else {
            // She takes it along, and gets it out again next time.
            drawn = max(0, drawn - CGFloat(dt) * max(14, drawn * 8))
        }

        guard drawn > 0.01, !threads.isEmpty else {
            layer.isHidden = true
            return
        }
        layer.isHidden = false
        let current = threads[min(threads.count - 1, Int(drawn))]
        var off = (side > 0 ? .pi : 0) - current.angle - turn
        off -= (off / (2 * .pi)).rounded() * 2 * .pi
        turn += off * CGFloat(1 - exp(-dt * (reeling ? 16 : 7)))
        redraw(at: centre)
    }

    private func redraw(at centre: CGPoint) {
        // The pluck runs from the middle to the rim, and everything it passes swings out and back.
        let wave = finished.map { CGFloat($0 / PetWeaving.ripple) * 1.5 - 0.2 }
        func moved(_ p: CGPoint) -> CGPoint {
            guard let wave = wave, wave < 1.4 else {
                return p
            }
            let x = (hypot(p.x, p.y) / radius - wave) / 0.2, s = 1 + 0.17 * exp(-x * x)
            return CGPoint(x: p.x * s, y: p.y * s)
        }
        let lines = CGMutablePath(), dots = CGMutablePath()
        for (i, t) in threads.enumerated() {
            let part = min(1, drawn - CGFloat(i))
            guard part > 0 else {
                break
            }
            let a = moved(t.from), b = moved(t.bend), c = moved(t.to)
            let bend = CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
            let far = CGPoint(x: b.x + (c.x - b.x) * part, y: b.y + (c.y - b.y) * part)
            lines.move(to: a)
            lines.addQuadCurve(to: CGPoint(x: bend.x + (far.x - bend.x) * part, y: bend.y + (far.y - bend.y) * part), control: bend)
            // A drop of dew where the rim is tied.
            if part == 1, t.outermost {
                let r = 1.7 * k
                dots.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
        }
        // The colours slip further apart as the ripple goes through.
        let slip = (1.5 + 2.5 * (wave.map { max(0, 1 - abs($0 - 0.5) / 0.7) } ?? 0)) * k, s = 1 + 0.025 * pluck
        for (l, off) in [(cyan, -slip), (magenta, slip), (ink, 0), (white, 0), (dew, 0)] as [(CAShapeLayer, CGFloat)] {
            l.path = l === dew ? dots : lines
            l.position = CGPoint(x: centre.x + off, y: centre.y)
            l.transform = CATransform3DScale(CATransform3DMakeRotation(turn, 0, 0, 1), s, s, 1)
        }
    }
}
