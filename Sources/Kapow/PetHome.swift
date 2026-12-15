import AppKit

/// The pet's home: a hammock of silk below the notch, or the middle of the menu bar on a screen without one. She
/// makes it bit by bit over several visits, and hangs up flies in it for later.
struct PetHome {
    enum Ornament: Equatable {
        case flag(Int)
        case lamp
    }

    private struct Piece {
        let from: CGPoint, bend: CGPoint, to: CGPoint
        var width: CGFloat
        var ornament: Ornament?
        let length: CGFloat
        /// In front of her when she lies in it.
        var front = false
    }

    static let larderRoom = 6

    let center: CGFloat
    let top: CGFloat
    /// Half the width of the notch.
    let half: CGFloat
    /// Whether there's a notch to hide in.
    let notched: Bool
    let size: CGFloat
    private let depth: CGFloat
    private var pieces: [Piece] = []
    private let total: CGFloat
    /// From when on there's something to lie in.
    let restful: CGFloat

    /// How much of it there is, 0 to 1.
    var built: CGFloat
    /// Flies put by for later.
    var larder: Int
    /// It comes out when she does, and goes with her.
    var shown: CGFloat = 0
    /// How far she weighs it down, and how fast that's changing.
    private(set) var load: CGFloat = 0
    private var loadSpeed: CGFloat = 0
    private var clock = 0.0
    private var rocking: CGFloat = 0

    init(center: CGFloat, top: CGFloat, notch: CGFloat?, size: CGFloat, built: CGFloat, larder: Int) {
        self.center = center
        self.top = top
        self.size = size
        self.built = built
        self.larder = larder
        notched = notch != nil
        let half = (notch ?? 150) / 2, depth = 76 * size, reach = half + 5 * size
        self.half = half
        self.depth = depth

        var all: [Piece] = []
        func add(_ a: CGPoint, _ bend: CGPoint?, _ b: CGPoint, _ width: CGFloat) {
            all.append(Piece(from: a, bend: bend ?? CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), to: b, width: width, length: max(8, hypot(b.x - a.x, b.y - a.y))))
        }
        /// On the `deep`th of the curves that hang from one side of the notch to the other.
        func rope(_ t: CGFloat, _ deep: CGFloat) -> CGPoint {
            CGPoint(x: center - reach + 2 * reach * t, y: top - 4 * depth * deep * t * (1 - t))
        }
        func hang(_ deep: CGFloat, _ width: CGFloat) {
            add(rope(0, deep), CGPoint(x: center, y: top - 2 * depth * deep), rope(1, deep), width)
        }
        // What she lies in comes first: two strong ones, laced together.
        hang(1, 1.5)
        hang(1.13, 1.05)
        for i in 0..<10 {
            let t = 0.2 + 0.6 * CGFloat(i) / 9
            add(rope(t, 1), nil, rope(t + (i % 2 == 0 ? 0.045 : -0.045), 1.13), 0.55)
        }
        let bed = all.reduce(0) { $0 + $1.length }
        for i in all.indices {
            all[i].front = true
        }
        // Roots at both ends.
        for side in [-1, 1] as [CGFloat] {
            for (t, out) in [(0.1, 13), (0.17, 27)] as [(CGFloat, CGFloat)] {
                let a = rope(side < 0 ? t : 1 - t, 1), b = CGPoint(x: center + side * (reach + out * size), y: top)
                add(a, CGPoint(x: b.x - side * out * 0.3 * size, y: (a.y + b.y) / 2 - 3 * size), b, 0.85)
            }
        }
        // The web behind her.
        for t in [0.3, 0.42, 0.58, 0.7] as [CGFloat] {
            add(CGPoint(x: center + (t - 0.5) * half * 2.6, y: top), nil, rope(t, 1), 0.75)
        }
        hang(0.72, 0.7)
        hang(0.42, 0.65)
        // Threads out to the sides, with a few across.
        for side in [-1, 1] as [CGFloat] {
            func at(_ i: Int) -> (CGPoint, CGPoint, CGPoint) {
                let a = rope(side < 0 ? [0.17, 0.24, 0.32][i] : 1 - [0.17, 0.24, 0.32][i], 1), b = CGPoint(x: center + side * (reach + [27, 47, 70][i] * size), y: top)
                return (a, CGPoint(x: (a.x + b.x) / 2 - side * 2 * size, y: (a.y + b.y) / 2 - CGFloat(4 + 3 * i) * size), b)
            }
            func point(_ i: Int, _ t: CGFloat) -> CGPoint {
                let (a, m, b) = at(i), u = 1 - t
                return CGPoint(x: u * u * a.x + 2 * u * t * m.x + t * t * b.x, y: u * u * a.y + 2 * u * t * m.y + t * t * b.y)
            }
            for i in 1...2 {
                let (a, m, b) = at(i)
                add(a, m, b, i == 2 ? 1 : 0.8)
            }
            for t in [0.3, 0.55, 0.78] as [CGFloat] {
                for i in 0..<2 {
                    let p = point(i, t), q = point(i + 1, t)
                    add(p, CGPoint(x: (p.x + q.x) / 2 - side * 2 * size, y: (p.y + q.y) / 2 + 3 * size), q, 0.5)
                }
            }
        }
        // And then it gets cosy.
        func put(_ o: Ornament, _ p: CGPoint, _ length: CGFloat) {
            all.append(Piece(from: p, bend: p, to: p, width: 0, ornament: o, length: length * size))
        }
        for (i, t) in ([0.13, 0.2, 0.27, 0.34, 0.66, 0.73, 0.8, 0.87] as [CGFloat]).enumerated() {
            put(.flag(i % 3), rope(t, 1.13), 26)
        }
        put(.lamp, CGPoint(x: center + reach + 37 * size, y: top - 19 * size), 70)
        pieces = all
        total = all.reduce(0) { $0 + $1.length }
        restful = bed / total
    }

    var finished: Bool { built >= 1 }
    var canRest: Bool { built >= restful }
    /// Where her feet are when she's in it.
    var seat: CGPoint { moved(CGPoint(x: center, y: top - depth + 3 * size)) }
    /// All of it, roughly.
    var frame: CGRect { CGRect(x: center - half - 75 * size, y: top - depth - 38 * size, width: 2 * half + 150 * size, height: depth + 38 * size) }

    private var spun: CGFloat { total * built * min(1, shown) }

    /// Where it is now, with her in it.
    private func moved(_ p: CGPoint) -> CGPoint {
        let s = (top - p.y) / depth, x = (p.x - center) / (half + 5 * size)
        return CGPoint(x: p.x + CGFloat(sin(clock * 1.7)) * 5 * size * rocking * s, y: p.y - load * 8 * size * s * max(0, 1 - x * x * 0.8))
    }

    /// Adds so much thread. Gives back where it's being laid.
    mutating func spin(_ length: CGFloat) -> CGPoint {
        built = min(1, built + length / total)
        var left = total * built
        for p in pieces {
            if left <= p.length {
                let t = left / p.length, u = 1 - t
                return moved(CGPoint(x: u * u * p.from.x + 2 * u * t * p.bend.x + t * t * p.to.x, y: u * u * p.from.y + 2 * u * t * p.bend.y + t * t * p.to.y))
            }
            left -= p.length
        }
        return seat
    }

    /// Something landed in it, or left.
    mutating func shake(_ force: CGFloat) {
        loadSpeed += force * 9
    }

    mutating func update(_ dt: Double, occupied: Bool) {
        clock += dt
        for _ in 0..<2 {
            let h = CGFloat(dt) / 2
            loadSpeed += ((occupied ? 1 : 0) - load) * 190 * h - loadSpeed * 5 * h
            load += loadSpeed * h
        }
        load = min(2, max(-1, load))
        rocking += ((occupied ? 1 : 0) - rocking) * CGFloat(1 - exp(-dt * 1.2))
    }

    /// Changes whenever it has to be drawn again.
    var look: [CGFloat] {
        [spun.rounded(), (load * 50).rounded(), rocking < 0.02 ? 0 : CGFloat(clock), CGFloat(larder)]
    }

    // MARK: Looks

    func silk(front: Bool) -> Silk {
        let silk = Silk(unit: size)
        var left = spun
        for (i, p) in pieces.enumerated() where left > 0 {
            let part = min(1, left / p.length)
            left -= p.length
            guard p.ornament == nil, p.front == front else {
                continue
            }
            let a = moved(p.from), b = moved(p.to)
            silk.thread(a, moved(p.bend), b, width: p.width, part: part)
            if part == 1, p.width > 0.6, i % 3 == 2 {
                silk.drop(CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 1.5 * size), 1.5 * size)
            }
        }
        for (p, _) in bundles where front {
            silk.thread(CGPoint(x: p.x, y: p.y), CGPoint(x: p.x, y: p.y - 8 * size), width: 0.7)
        }
        return silk
    }

    /// The finished flags and the lamp, with how far they've unfolded.
    var ornaments: [(kind: Ornament, at: CGPoint, grown: CGFloat)] {
        var left = spun, found: [(kind: Ornament, at: CGPoint, grown: CGFloat)] = []
        for p in pieces where left > 0 {
            if let o = p.ornament {
                found.append((o, moved(p.from), min(1, left / p.length)))
            }
            left -= p.length
        }
        return found
    }

    /// Where the wrapped flies hang, and how big each one is.
    var bundles: [(CGPoint, CGFloat)] {
        guard shown > 0.95 else {
            return []
        }
        return ([0.36, 0.64, 0.45, 0.56, 0.28, 0.72] as [CGFloat]).prefix(larder).enumerated().map { i, t in
            let reach = half + 5 * size
            let p = moved(CGPoint(x: center - reach + 2 * reach * t, y: top - 4 * depth * 1.13 * t * (1 - t)))
            return (CGPoint(x: p.x, y: p.y), 0.85 + 0.25 * Silk.noise(i, 80))
        }
    }
}

/// Draws the home, with everything in it that isn't silk.
final class HomeLayer {
    let layer = CALayer()
    /// What goes over her when she lies in it.
    let front = CALayer()
    private let silk: SilkLayer, edge: SilkLayer
    private var clear: CGFloat = 0
    private let flags: [CAShapeLayer]
    private let glow = CAShapeLayer(), lamp = CAShapeLayer(), cap = CAShapeLayer()
    private let packs = CAShapeLayer(), wraps = CAShapeLayer()
    private let k: CGFloat
    private var drawn: [CGFloat]?
    private var light: CGFloat = 0

    init(unit: CGFloat) {
        k = unit
        silk = SilkLayer(unit: unit, outline: 0.95)
        silk.place()
        edge = SilkLayer(unit: unit, outline: 0.95)
        edge.place()
        flags = [ComicBurst.palettes[0].fill, ComicBurst.palettes[1].fill, ComicBurst.cyan].map { color in
            let l = CAShapeLayer()
            l.fillColor = color
            return l
        }
        glow.fillColor = Ink.hex(0xFFE11A)
        cap.fillColor = ComicBurst.ink
        packs.fillColor = Ink.hex(0xF3EFFF)
        wraps.fillColor = nil
        layer.addSublayer(glow)
        layer.addSublayer(silk.layer)
        front.addSublayer(edge.layer)
        for l in flags + [packs, wraps, lamp, cap] {
            l.strokeColor = ComicBurst.ink
            l.lineWidth = (l === wraps ? 0.8 : 1.4) * unit
            l.lineJoin = .round
            l.lineCap = .round
            (l === lamp || l === cap ? layer : front).addSublayer(l)
        }
    }

    private func pack(_ p: CGPoint, _ scale: CGFloat, to shape: CGMutablePath, _ lines: CGMutablePath) {
        let w = 6 * k * scale, h = 8 * k * scale
        shape.addEllipse(in: CGRect(x: p.x - w, y: p.y - h, width: 2 * w, height: 2 * h))
        for (y, lean) in [(0.5, 0.25), (0.08, -0.3), (-0.38, 0.28)] as [(CGFloat, CGFloat)] {
            let half = w * sqrt(1 - y * y) * 0.92
            lines.move(to: CGPoint(x: p.x - half, y: p.y + (y - lean * 0.5) * h))
            lines.addQuadCurve(to: CGPoint(x: p.x + half, y: p.y + (y + lean * 0.5) * h), control: CGPoint(x: p.x, y: p.y + (y - 0.3) * h))
        }
    }

    /// `carried` is where she has flies with her on the way home.
    func draw(_ home: PetHome?, atHome: Bool, carried: [CGPoint], pointer: CGPoint, _ dt: Double) {
        layer.isHidden = home == nil
        front.isHidden = home == nil
        guard let home = home else {
            drawn = nil
            return
        }
        // Lets you see what's behind it when you go there.
        clear += ((home.frame.contains(pointer) ? 1 : 0) - clear) * CGFloat(1 - exp(-dt * 9))
        layer.opacity = Float(1 - 0.7 * clear)
        front.opacity = layer.opacity
        light += ((atHome ? 1 : 0) - light) * CGFloat(1 - exp(-dt * 6))
        let now = home.look + [light > 0.01 && light < 0.99 ? light : light.rounded()] + carried.flatMap { [$0.x, $0.y] }
        guard now != drawn else {
            return
        }
        drawn = now
        silk.show(home.silk(front: false))
        edge.show(home.silk(front: true))

        let cloth = flags.map { _ in CGMutablePath() }, shade = CGMutablePath(), top = CGMutablePath(), shine = CGMutablePath()
        for o in home.ornaments {
            switch o.kind {
            case .flag(let color):
                let w = 5.5 * k, h = 12 * k * o.grown
                cloth[color].addLines(between: [CGPoint(x: o.at.x - w, y: o.at.y), CGPoint(x: o.at.x + w, y: o.at.y), CGPoint(x: o.at.x, y: o.at.y - h)])
                cloth[color].closeSubpath()
            case .lamp:
                // On its own short thread.
                let y = o.at.y - 13 * k * o.grown
                top.move(to: o.at)
                top.addLine(to: CGPoint(x: o.at.x, y: y))
                top.addRect(CGRect(x: o.at.x - 4 * k, y: y - 2.5 * k, width: 8 * k, height: 3 * k))
                shade.addRoundedRect(in: CGRect(x: o.at.x - 6 * k, y: y - 15 * k, width: 12 * k, height: 13 * k), cornerWidth: 5 * k, cornerHeight: 5 * k)
                let r = 21 * k * light
                shine.addEllipse(in: CGRect(x: o.at.x - r, y: y - 9 * k - r, width: 2 * r, height: 2 * r))
            }
        }
        zip(flags, cloth).forEach { $0.path = $1 }
        lamp.path = shade
        lamp.fillColor = light > 0.5 ? Ink.hex(0xFFE11A) : Ink.hex(0x8E86AD)
        cap.path = top
        glow.path = shine
        glow.opacity = 0.28

        let shape = CGMutablePath(), lines = CGMutablePath()
        for (p, scale) in home.bundles {
            pack(CGPoint(x: p.x, y: p.y - 15 * k), scale, to: shape, lines)
        }
        carried.forEach { pack($0, 1, to: shape, lines) }
        packs.path = shape
        wraps.path = lines
    }
}
