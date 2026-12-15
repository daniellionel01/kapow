import AppKit

/// The shapes of some spider silk. Threads get thick where they meet, so they grow into each other; heavy ones are
/// twisted from several, with fibres coming loose; and where they stick to something they split up into roots.
///
/// Everything is drawn from the same numbers each time, so silk that doesn't move doesn't flicker.
struct Silk {
    /// The size of things, 1 for the pet at her normal size.
    let unit: CGFloat
    /// All of the silk as one shape, the side of it in the shade, the lines of its twist, and the dew with its shine.
    let body = CGMutablePath(), shade = CGMutablePath(), twist = CGMutablePath(), dew = CGMutablePath(), shine = CGMutablePath()

    init(unit: CGFloat) {
        self.unit = unit
    }

    /// A number from 0 to 1 that's always the same for the same `i` and `salt`.
    static func noise(_ i: Int, _ salt: Int = 0) -> CGFloat {
        let x = sin(Double(i) * 127.1 + Double(salt) * 311.7 + 17.3) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }

    static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    // MARK: Shapes

    /// The start of the curve from `a` to `b`, up to `part` of the way.
    private func curve(_ a: CGPoint, _ bend: CGPoint, _ b: CGPoint, part: CGFloat = 1) -> [CGPoint] {
        let length = hypot(b.x - a.x, b.y - a.y) * part
        let n = max(3, min(90, Int(length / (3.5 * unit))))
        return (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n) * part
            return Silk.mix(Silk.mix(a, bend, t), Silk.mix(bend, b, t), t)
        }
    }

    /// A band along `points`. `half` gives half its width, from how far along it is and how long it is in all.
    private func band(_ points: [CGPoint], shaded: Bool = true, _ half: (CGFloat, CGFloat) -> CGFloat) {
        guard points.count > 1 else {
            return
        }
        var along: [CGFloat] = [0]
        for i in 1..<points.count {
            along.append(along[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        let total = along[along.count - 1]
        guard total > 0.5 else {
            return
        }
        var left: [CGPoint] = [], right: [CGPoint] = [], lit: [CGPoint] = []
        let first = points[0], last = points[points.count - 1]
        // The light comes from the top left.
        let dark: CGFloat = -(last.y - first.y) * 0.5 - (last.x - first.x) * 0.85 > 0 ? 1 : -1
        for (i, p) in points.enumerated() {
            let a = points[max(0, i - 1)], b = points[min(points.count - 1, i + 1)], d = max(0.001, hypot(b.x - a.x, b.y - a.y))
            let n = CGPoint(x: -(b.y - a.y) / d, y: (b.x - a.x) / d), w = half(along[i], total)
            left.append(CGPoint(x: p.x + n.x * w, y: p.y + n.y * w))
            right.append(CGPoint(x: p.x - n.x * w, y: p.y - n.y * w))
            lit.append(CGPoint(x: p.x + n.x * w * 0.15 * dark, y: p.y + n.y * w * 0.15 * dark))
        }
        // Always the same way round, or places where two bands overlap would cancel out.
        body.addLines(between: left + right.reversed())
        body.closeSubpath()
        if shaded {
            shade.addLines(between: lit + (dark > 0 ? left : right).reversed())
            shade.closeSubpath()
        }
    }

    /// A lump, such as where several threads come together.
    func lump(_ p: CGPoint, _ r: CGFloat, seed: Int = 0) {
        let n = 10
        body.addLines(between: (0..<n).map { i in
            ComicBurst.polar(-CGFloat(i) / CGFloat(n) * 2 * .pi, r * (0.85 + 0.35 * Silk.noise(i, seed)))
        }.map { CGPoint(x: p.x + $0.x, y: p.y + $0.y) })
        body.closeSubpath()
    }

    func drop(_ p: CGPoint, _ r: CGFloat) {
        dew.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        shine.addEllipse(in: CGRect(x: p.x - r * 0.6, y: p.y + r * 0.02, width: r * 0.7, height: r * 0.6))
    }

    /// A single thread, stretched thin in the middle and thick where it's attached. `flare` is how much thicker.
    func thread(_ a: CGPoint, _ bend: CGPoint, _ b: CGPoint, width: CGFloat, part: CGFloat = 1, loose: Bool = false, flare: CGFloat = 1) {
        let w = width * unit, reach = 5 * unit
        let points = curve(a, bend, b, part: part)
        band(points, shaded: width > 0.6) { s, total in
            let grip = min(1, total / (4 * reach))
            let end: CGFloat = loose ? -0.5 : part < 1 ? 0 : 1.5 * flare
            return w * max(0.3, 0.75 + grip * (1.5 * flare * exp(-s / reach) + end * exp(-(total - s) / reach)))
        }
    }

    func thread(_ a: CGPoint, _ b: CGPoint, width: CGFloat, part: CGFloat = 1, loose: Bool = false) {
        thread(a, Silk.mix(a, b, 0.5), b, width: width, part: part, loose: loose)
    }

    /// A heavy one, twisted from several, from where it's stuck to its other end. `swing` bends it sideways, for
    /// one that has come loose.
    func cord(_ a: CGPoint, _ b: CGPoint, width: CGFloat, swing: CGFloat = 0, seed: Int = 0) {
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 2 * unit else {
            return
        }
        let w = width * unit, swing = min(swing, length * 0.16), d = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length), n = CGPoint(x: -d.y, y: d.x)
        let steps = max(3, min(260, Int(length / (4 * unit))))
        func at(_ s: CGFloat, _ off: CGFloat) -> CGPoint {
            let sway = swing * sin(s / length * 2.6 * .pi) * s / length + 0.5 * unit * sin(s / (31 * unit))
            return CGPoint(x: a.x + d.x * s + n.x * (off + sway), y: a.y + d.y * s + n.y * (off + sway))
        }
        func line(_ off: (CGFloat) -> CGFloat) -> [CGPoint] {
            (0...steps).map { i in
                let s = CGFloat(i) / CGFloat(steps) * length
                return at(s, off(s))
            }
        }
        // Thicker at both ends, where the others have all joined it.
        func near(_ s: CGFloat) -> CGFloat { min(1, min(s, length - s) / (16 * unit)) }
        band(line { _ in 0 }) { s, _ in w * (1.25 - 0.4 * near(s) + 0.12 * sin(s / (8 * self.unit))) }
        // Thinner ones wound around it, not quite in step, so they come apart and join it again.
        for (i, wave) in [15, 19, 27].enumerated() {
            let way: CGFloat = i == 0 ? 1 : -1, phase = Silk.noise(i, seed) * 6
            band(line { s in
                let loose = 0.6 + 0.4 * sin(s / (71 * unit) + phase * 2)
                return way * near(s) * (w * 0.9 + 4.2 * unit * loose) * sin(s / (CGFloat(wave) * unit) + phase)
            }) { _, _ in max(0.5 * unit, w * 0.3) }
        }
        // The twist.
        var s = 5 * unit, i = 0
        while s < length - 3 * unit {
            let lean = 2.3 * unit, p = at(s - lean, w * 0.8), q = at(s + lean, -w * 0.8)
            twist.move(to: p)
            twist.addQuadCurve(to: q, control: at(s + lean * 0.9, w * 0.35))
            // Every now and then a fibre has come loose, some with a drop at the end.
            let chance = Silk.noise(i, seed + 5)
            if chance > 0.9, s > 24 * unit, s < length - 34 * unit {
                let way: CGFloat = Silk.noise(i, seed + 6) > 0.5 ? 1 : -1, far = (9 + 9 * Silk.noise(i, seed + 7)) * unit
                let tip = at(s + far * 1.3, way * far)
                thread(at(s, 0), at(s + far * 0.9, way * far * 0.15), tip, width: 0.55, loose: true)
                if chance > 0.96 {
                    drop(tip, 1.9 * unit)
                }
            }
            s += (6.5 + 2 * Silk.noise(i, seed + 8)) * unit
            i += 1
        }
    }

    /// Where a cord coming from `from` holds on to the edge of the screen at `p`: it splits into roots with a little
    /// web between them. `grown` is how far they've spread. Gives back where the cord begins.
    func roots(at p: CGPoint, from: CGPoint, width: CGFloat, grown: CGFloat = 1, seed: Int = 0) -> CGPoint {
        let length = max(1, hypot(from.x - p.x, from.y - p.y)), full = min(78 * unit, length * 0.45), deep = full * grown
        let split = CGPoint(x: p.x + (from.x - p.x) / length * deep, y: p.y + (from.y - p.y) / length * deep)
        let spots: [CGFloat] = [-62, -37, -14, 11, 35, 64]
        let roots = spots.enumerated().map { i, x -> (CGPoint, CGPoint) in
            let end = CGPoint(x: p.x + (x + 9 * (Silk.noise(i, seed) - 0.5)) * unit * grown * full / (78 * unit), y: p.y)
            let mid = Silk.mix(split, p, 0.5 + 0.12 * Silk.noise(i, seed + 1))
            return (CGPoint(x: mid.x + (end.x - p.x) * 0.22, y: mid.y), end)
        }
        func at(_ i: Int, _ t: CGFloat) -> CGPoint {
            Silk.mix(Silk.mix(split, roots[i].0, t), Silk.mix(roots[i].0, roots[i].1, t), t)
        }
        for (i, r) in roots.enumerated() {
            thread(split, r.0, r.1, width: width * (i == 2 || i == 3 ? 0.62 : 0.45))
        }
        for i in 0..<roots.count - 1 {
            for (n, t) in ([0.55, 0.8] as [CGFloat]).enumerated() where Silk.noise(i * 2 + n, seed + 3) > 0.15 {
                let a = at(i, t), b = at(i + 1, t + 0.05 * (Silk.noise(i + n, seed + 4) - 0.5)), m = Silk.mix(a, b, 0.5)
                thread(a, Silk.mix(m, split, 0.16), b, width: 0.42)
            }
        }
        lump(split, width * 1.15 * unit, seed: seed)
        return split
    }

    /// Where a thread has hit something in mid-air: a patch of web, splashed out around `p`.
    func splat(_ p: CGPoint, radius: CGFloat, width: CGFloat, grown: CGFloat = 1, seed: Int = 0) {
        let n = radius > 14 ? 8 : 6, r = radius * unit * grown
        let ends = (0..<n).map { i -> CGPoint in
            let e = ComicBurst.polar((CGFloat(i) + 0.7 * (Silk.noise(i, seed) - 0.5)) / CGFloat(n) * 2 * .pi + 0.3, r * (0.62 + 0.6 * Silk.noise(i, seed + 1)))
            return CGPoint(x: p.x + e.x, y: p.y + e.y)
        }
        for (i, e) in ends.enumerated() {
            // Some run out thin, some end in a blob.
            let thin = Silk.noise(i, seed + 2) > 0.45
            thread(p, e, width: width * 0.5, loose: thin)
            if !thin {
                lump(e, 0.6 * width * unit, seed: i)
            }
        }
        for t in radius > 14 ? [0.42, 0.74] : [0.55] as [CGFloat] {
            for i in 0..<n where Silk.noise(i, seed + Int(t * 10)) > 0.12 {
                let a = Silk.mix(p, ends[i], t), b = Silk.mix(p, ends[(i + 1) % n], t)
                thread(a, Silk.mix(Silk.mix(a, b, 0.5), p, 0.22), b, width: 0.42)
            }
        }
        lump(p, width * 1.2 * unit, seed: seed)
    }

    /// The end of a thread stuck to the screen: it forks, with a thread or two across.
    func fork(_ p: CGPoint, from: CGPoint, width: CGFloat, seed: Int = 0) {
        let a = atan2(p.y - from.y, p.x - from.x)
        let ends = ([-0.55, 0.02, 0.5] as [CGFloat]).enumerated().map { i, turn -> CGPoint in
            let e = ComicBurst.polar(a + turn + 0.3 * (Silk.noise(i, seed) - 0.5), (9 + 20 * Silk.noise(i, seed + 1)) * unit)
            return CGPoint(x: p.x + e.x, y: p.y + e.y)
        }
        for e in ends {
            thread(p, e, width: width * 0.55, loose: true)
        }
        for i in 0..<2 where Silk.noise(i, seed + 2) > 0.4 {
            let x = Silk.mix(p, ends[i], 0.6), y = Silk.mix(p, ends[i + 1], 0.6)
            thread(x, Silk.mix(Silk.mix(x, y, 0.5), p, 0.2), y, width: 0.4)
        }
        lump(p, width * 0.9 * unit, seed: seed)
    }

    /// The tip of a thread on its way, spread like a hand.
    func grasp(_ tip: CGPoint, from: CGPoint, width: CGFloat) {
        let a = atan2(tip.y - from.y, tip.x - from.x)
        for (i, turn) in ([-0.75, -0.3, 0.2, 0.7] as [CGFloat]).enumerated() {
            let e = ComicBurst.polar(a + turn, (13 + 7 * Silk.noise(i, 40)) * unit)
            thread(tip, CGPoint(x: tip.x + e.x, y: tip.y + e.y), width: width * 0.5, loose: true)
        }
        lump(tip, width * unit)
    }
}

/// Shows some silk in the comic look: colour off register, ink around it, shade and twist inside.
final class SilkLayer {
    let layer = CALayer()
    private let cyan = CAShapeLayer(), magenta = CAShapeLayer(), ink = CAShapeLayer(), white = CAShapeLayer()
    private let shade = CAShapeLayer(), twist = CAShapeLayer(), dew = CAShapeLayer(), shine = CAShapeLayer()
    private let slip: CGFloat

    private var all: [CAShapeLayer] { [cyan, magenta, ink, white, shade, twist, dew, shine] }

    /// `outline` is how thick the ink around it is.
    init(unit: CGFloat, outline: CGFloat = 1.05) {
        slip = 2 * unit
        for (l, fill, stroke, width) in [(cyan, ComicBurst.cyan, ComicBurst.cyan, outline), (magenta, ComicBurst.magenta, ComicBurst.magenta, outline),
                                         (ink, ComicBurst.ink, ComicBurst.ink, outline * 2), (white, ComicBurst.white, nil, 0),
                                         (shade, Ink.hex(0xB9ACE6), nil, 0), (twist, nil, ComicBurst.ink, 0.75),
                                         (dew, Ink.hex(0xBFF3FF), ComicBurst.ink, 0.9), (shine, ComicBurst.white, nil, 0)]
            as [(CAShapeLayer, CGColor?, CGColor?, CGFloat)] {
            l.fillColor = fill
            l.strokeColor = stroke
            l.lineWidth = width * unit
            l.lineJoin = .round
            l.lineCap = .round
            layer.addSublayer(l)
        }
    }

    func show(_ silk: Silk?) {
        layer.isHidden = silk == nil
        for (l, path) in [(cyan, silk?.body), (magenta, silk?.body), (ink, silk?.body), (white, silk?.body), (shade, silk?.shade),
                          (twist, silk?.twist), (dew, silk?.dew), (shine, silk?.shine)] as [(CAShapeLayer, CGPath?)] {
            l.path = path
        }
    }

    /// Puts what's drawn around `origin` at `p`, turned and stretched by `change`. The colours slip by `apart`
    /// times as much as usual.
    func place(_ origin: CGPoint = .zero, at p: CGPoint = .zero, _ change: CGAffineTransform = .identity, apart: CGFloat = 1) {
        for l in all {
            let off = l === cyan ? -slip * apart : l === magenta ? slip * apart : 0
            l.setAffineTransform(CGAffineTransform(translationX: -origin.x, y: -origin.y).concatenating(change)
                .concatenating(CGAffineTransform(translationX: p.x + off, y: p.y)))
        }
    }
}

extension PetWeb {
    /// What's spun so far, as silk.
    func silk(_ unit: CGFloat) -> Silk {
        let silk = Silk(unit: unit)
        func middle(_ s: Strand) -> CGPoint {
            CGPoint(x: (s.from.x + s.to.x) / 4 + s.bend.x / 2, y: (s.from.y + s.to.y) / 4 + s.bend.y / 2)
        }
        // The round one's spokes, then the two it hangs from.
        for (i, s) in struts.enumerated() where shot > 0 {
            // The ones it hangs from start at the rim, once the spokes are out there.
            let far = i < spokes ? shot : max(0, shot * 2 - 1), end = CGPoint(x: s.from.x + (s.to.x - s.from.x) * far, y: s.from.y + (s.to.y - s.from.y) * far)
            if i < spokes {
                silk.thread(s.from, s.to, width: 1.15, part: shot)
                // Where it hangs from something, that's what holds it.
                if shot == 1, i != 1, i != spokes - 1 {
                    silk.fork(s.to, from: s.from, width: 1.15, seed: i)
                }
            } else if shot == 1 {
                silk.cord(silk.roots(at: s.to, from: s.from, width: 1.7, seed: i), s.from, width: 1.35, seed: i)
            } else if far > 0 {
                silk.cord(s.from, end, width: 1.35, seed: i)
                silk.grasp(end, from: s.from, width: 1.35)
            }
        }
        var left = spun, ready: [Bool] = []
        for (i, s) in strands.enumerated() where left > 0 {
            let part = min(1, left / s.length), spoke = struts.isEmpty && i < spokes
            left -= s.length
            ready.append(part == 1)
            silk.thread(s.from, s.bend, s.to, width: spoke ? 1.3 : 0.72, part: part)
            guard part == 1 else {
                break
            }
            if spoke {
                let out = i % 2 == 0
                silk.fork(out ? s.to : s.from, from: out ? s.from : s.to, width: 1.3, seed: i)
                continue
            }
            let chance = Silk.noise(i, 60), m = middle(s)
            if chance < 0.3 {
                // Laid double, with a gap between the two.
                let flat = CGPoint(x: (s.from.x + s.to.x) / 2, y: (s.from.y + s.to.y) / 2)
                silk.thread(s.from, CGPoint(x: s.bend.x + (s.bend.x - flat.x) * 1.1, y: s.bend.y + (s.bend.y - flat.y) * 1.1), s.to, width: 0.45)
            } else if chance < 0.52, let j = inward(of: i), j < ready.count, ready[j] {
                // Tied to the one before it.
                silk.thread(m, middle(strands[j]), width: 0.45)
            } else if chance > 0.9 {
                // A loose end, hanging.
                let long = (10 + 16 * Silk.noise(i, 61)) * unit, tip = CGPoint(x: m.x + 2 * unit, y: m.y - long)
                silk.thread(m, tip, width: 0.5, loose: true)
                silk.drop(tip, 2 * unit)
            }
            if Silk.noise(i, 62) > 0.72 {
                silk.drop(CGPoint(x: (m.x + s.to.x) / 2, y: (m.y + s.to.y) / 2 - 1.5 * unit), (1.2 + 1.1 * Silk.noise(i, 63)) * unit)
            }
        }
        if !struts.isEmpty, shot == 1 {
            // The zigzag band some spiders put in the middle of theirs.
            let much = max(0, min(1, (spun / length - 0.8) / 0.2))
            for way in [-1, 1] as [CGFloat] where much > 0 {
                var last = hub
                for i in 1...9 where CGFloat(i) / 9 <= much {
                    let side: CGFloat = i % 2 == 0 ? 1 : -1, y = CGFloat(i) * radius * 0.055
                    let next = CGPoint(x: hub.x + side * (6 - abs(CGFloat(i) - 4) * 0.5) * unit, y: hub.y + way * (y + 4 * unit))
                    silk.thread(last, next, width: 0.8)
                    last = next
                }
            }
            silk.lump(hub, 3 * unit)
        }
        return silk
    }

    /// The strand next to number `i` on the side of the middle, for the round one, or of the rim, in the corner.
    private func inward(of i: Int) -> Int? {
        if !struts.isEmpty {
            return i >= spokes ? i - spokes : nil
        }
        // Back and forth, so the neighbour is counted from the other end.
        let n = i - spokes, row = spokes - 1
        return n >= row ? spokes + (n / row - 1) * row + (row - 1 - n % row) : nil
    }
}
