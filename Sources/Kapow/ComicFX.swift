import AppKit

/// How worked up the clicking is. Every click adds heat and heat fades with time, so clicking faster
/// climbs from level 1 to level 5 and a pause brings it back down.
struct ClickCombo {
    private var heat = 0.0
    private var last: TimeInterval?

    mutating func hit(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Int {
        if let last = last {
            heat *= exp(-(now - last) / 0.65)
        }
        last = now
        heat += 1
        switch heat {
        case ..<1.45: return 1
        case ..<2.1: return 2
        case ..<2.9: return 3
        case ..<3.8: return 4
        default: return 5
        }
    }
}

/// Comic-book click effects: ink ticks, halftone bursts, sound-effect words, webs and focus lines.
/// They move at 15 frames a second and are redrawn on each frame, like hand-drawn animation.
final class ComicFX {
    enum Kind: Equatable {
        case hit(level: Int)
        case web
    }

    static let frameTime = 1.0 / 15
    private static let maxBursts = 5

    let layer = CALayer()
    /// Called on each frame with the number of frames since the last hit, to shake the hand in step.
    var onFrame: (() -> Void)?

    private var bursts: [ComicBurst] = []
    private var timer: Timer?
    private var lastFocus: TimeInterval = 0
    private var lastPalette = -1

    var isRunning: Bool { !bursts.isEmpty || settling > 0 }

    /// Frames to keep going with nothing left to draw, so the hand can finish shaking.
    private var settling = 0

    func settle(animated: Bool = true) {
        settling = 8
        if animated {
            run()
        }
    }

    /// The charge building up while the button is held, if any.
    private(set) var charge: ComicCharge?

    func beginCharge(at p: CGPoint, in bounds: CGRect, strength: CGFloat, animated: Bool = true) {
        cancelCharge()
        let charge = ComicCharge(at: p, in: bounds, strength: strength)
        self.charge = charge
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.addSublayer(charge.layer)
        CATransaction.commit()
        if animated {
            run()
        }
    }

    /// The button came up: ends the charge, and returns the level of its blast if it was held long enough.
    func releaseCharge() -> Int? {
        let level = charge?.level
        cancelCharge()
        return level
    }

    func cancelCharge() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        charge?.layer.removeFromSuperlayer()
        CATransaction.commit()
        charge = nil
    }

    /// Starts an effect at `p`. With `animated` off nothing moves until `step()` is called, for tests.
    /// `word` takes the place of a random one, and `hold` keeps the effect up for that many more frames.
    func fire(_ kind: Kind, at p: CGPoint, in bounds: CGRect, strength: CGFloat, animated: Bool = true, word: String? = nil, hold: Int = 0) {
        while bursts.count >= ComicFX.maxBursts {
            bursts.removeFirst().layer.removeFromSuperlayer()
        }
        // At most one set of focus lines a second, so fast clicking never makes the screen flicker.
        let now = ProcessInfo.processInfo.systemUptime
        let focus = kind == .hit(level: 5) && now - lastFocus > 1
        if focus {
            lastFocus = now
        }
        var palette = Int.random(in: 0..<ComicBurst.palettes.count)
        if palette == lastPalette {
            palette = (palette + 1) % ComicBurst.palettes.count
        }
        lastPalette = palette
        let burst = ComicBurst(kind, at: p, in: bounds, strength: strength, palette: palette, focus: focus, word: word, hold: hold)
        bursts.append(burst)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.addSublayer(burst.layer)
        CATransaction.commit()
        if animated {
            run()
        }
    }

    private func run() {
        guard timer == nil else {
            return
        }
        let t = Timer(timeInterval: ComicFX.frameTime, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func step() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bursts.removeAll { burst in
            guard burst.advance() else {
                burst.layer.removeFromSuperlayer()
                return true
            }
            return false
        }
        charge?.advance()
        settling = max(0, settling - 1)
        onFrame?()
        CATransaction.commit()
        if !isRunning && charge == nil {
            timer?.invalidate()
            timer = nil
        }
    }

    func clear() {
        cancelCharge()
        bursts.forEach { $0.layer.removeFromSuperlayer() }
        bursts = []
        settling = 0
        timer?.invalidate()
        timer = nil
        onFrame?()
    }
}

/// Halftone dots sucked into the fingertip while the button is held, around a star that swells until it's full.
final class ComicCharge {
    /// Frames before anything shows, so ordinary clicks never start one, and frames from there to full.
    private static let delay = 6
    private static let build = 18

    let layer = CALayer()
    let center: CGPoint
    private let unit: CGFloat
    private var frame = 0
    private let specks: [(angle: CGFloat, phase: CGFloat, speed: CGFloat, color: Int)]
    private let dots = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]
    private let ghostCyan = CAShapeLayer(), ghostMagenta = CAShapeLayer(), core = CAShapeLayer()

    /// 0 until it starts to show, 1 when full.
    var amount: CGFloat {
        min(1, max(0, CGFloat(frame - ComicCharge.delay) / CGFloat(ComicCharge.build)))
    }

    /// The level of the blast if the button came up now. Nil while the charge is too small to count.
    var level: Int? {
        switch amount {
        case ..<0.15: return nil
        case ..<0.5: return 3
        case ..<1: return 4
        default: return 5
        }
    }

    init(at p: CGPoint, in bounds: CGRect, strength: CGFloat) {
        center = p
        unit = max(0.7, bounds.height / 1000) * strength
        specks = (0..<34).map { i in
            (CGFloat.random(in: 0..<2 * .pi), .random(in: 0..<1), .random(in: 0.07...0.13), i % 3)
        }
        for (l, color) in zip(dots, [ComicBurst.cyan, ComicBurst.magenta, ComicBurst.palettes[0].fill]) {
            l.fillColor = color
            l.strokeColor = ComicBurst.ink
            l.lineWidth = 1.4 * unit
            l.position = p
            layer.addSublayer(l)
        }
        for (l, color) in [(ghostCyan, ComicBurst.cyan), (ghostMagenta, ComicBurst.magenta), (core, ComicBurst.white)] {
            l.fillColor = color
            l.position = p
            layer.addSublayer(l)
        }
        core.strokeColor = ComicBurst.ink
    }

    func advance() {
        frame += 1
        guard amount > 0 else {
            return
        }
        let paths = dots.map { _ in CGMutablePath() }
        let reach = unit * (55 + 75 * amount)
        for speck in specks {
            // Each dot falls in again and again, spiralling and shrinking as it gets close.
            let t = (speck.phase + CGFloat(frame) * speck.speed).truncatingRemainder(dividingBy: 1)
            let r = reach * (1 - t * t)
            let p = ComicBurst.polar(speck.angle + t * 1.4, r)
            let size = unit * (3 + 8 * amount) * min(1, t * 4) * (1 - 0.6 * t)
            paths[speck.color].addEllipse(in: CGRect(x: p.x - size, y: p.y - size, width: 2 * size, height: 2 * size))
        }
        for (l, path) in zip(dots, paths) {
            l.path = path
        }
        let full = amount >= 1
        let r = unit * (7 + 27 * amount) * (full && frame % 2 == 0 ? 1.22 : 1)
        let star = ComicBurst.star(points: full ? 12 : 8, outer: r, inner: r * 0.58, wobble: 0.1 + 0.12 * amount)
        for l in [ghostCyan, ghostMagenta, core] {
            l.path = star
        }
        core.fillColor = full ? ComicBurst.palettes[0].fill : ComicBurst.white
        core.lineWidth = unit * (2 + 2 * amount)
        let off = unit * (2 + 6 * amount)
        ghostCyan.position = CGPoint(x: center.x - off, y: center.y)
        ghostMagenta.position = CGPoint(x: center.x + off, y: center.y)
    }
}

/// One click's effect. Each frame sets its shapes afresh; nothing is tweened.
final class ComicBurst {
    struct Palette {
        let fill: CGColor, dots: CGColor, word: CGColor
    }

    static let ink = Ink.hex(0x120E1C)
    static let cyan = Ink.hex(0x00E5FF)
    static let magenta = Ink.hex(0xFF1F8F)
    static let white = Ink.hex(0xFFFFFF)
    static let palettes = [
        Palette(fill: Ink.hex(0xFFE11A), dots: Ink.hex(0xFF5A1F), word: Ink.hex(0xFFFFFF)),
        Palette(fill: Ink.hex(0xF0233C), dots: Ink.hex(0x4A1370), word: Ink.hex(0xFFE11A)),
        Palette(fill: Ink.hex(0x19D3F3), dots: Ink.hex(0x3A2BD9), word: Ink.hex(0xFFE11A)),
        Palette(fill: Ink.hex(0xFF4FA3), dots: Ink.hex(0x7A1FD0), word: Ink.hex(0xFFFFFF)),
        Palette(fill: Ink.hex(0x7A3BFF), dots: Ink.hex(0x12E0D0), word: Ink.hex(0xFFE11A)),
    ]
    private static let words: [Int: [String]] = [
        3: ["POW", "ZAP", "BAM", "BOP", "TAP!"],
        4: ["WHAM", "KRAK", "THWACK", "BONK!"],
        5: ["KAPOW!", "KRAKOOM!", "BOOOM!", "WHAMMO!"],
    ]
    private static var lastWord: String?

    /// A word for a hit: one of your own if you set any, else a built-in one. Never the same twice in a row.
    private static func word(for level: Int) -> String? {
        guard let builtIn = words[level] else {
            return nil
        }
        let own = Preferences.comicWordList
        let choices = own.isEmpty ? builtIn : own
        lastWord = choices.filter { $0 != lastWord }.randomElement() ?? choices.first
        return lastWord
    }

    private static let frames = [1: 5, 2: 6, 3: 8, 4: 9, 5: 11]
    private static let pop: [CGFloat] = [0.62, 1.2, 0.97, 1.05, 1.0]

    let layer = CALayer()
    private let kind: ComicFX.Kind
    private let bounds: CGRect
    private let center: CGPoint
    private let palette: Palette
    private let radius: CGFloat
    private let unit: CGFloat
    private let focusLines: Bool
    private let frameCount: Int
    private let wordPath: CGPath?
    private let webAngles: [(angle: CGFloat, length: CGFloat)]
    private let silk: SilkLayer?
    private let debris: [(angle: CGFloat, speed: CGFloat, size: CGFloat, star: Bool)]
    private var frame = 0

    private let focus = CAShapeLayer(), focusLight = CAShapeLayer()
    private let ghostCyan = CAShapeLayer(), ghostMagenta = CAShapeLayer()
    private let body = CAShapeLayer(), dots = CAShapeLayer(), core = CAShapeLayer()
    private let ticks = CAShapeLayer(), bits = CAShapeLayer()
    private let wordCyan = CAShapeLayer(), wordMagenta = CAShapeLayer(), wordBack = CAShapeLayer(), word = CAShapeLayer()

    private var level: Int {
        if case .hit(let level) = kind {
            return level
        }
        return 0
    }

    init(_ kind: ComicFX.Kind, at p: CGPoint, in bounds: CGRect, strength: CGFloat, palette: Int, focus focusLines: Bool,
         word text: String? = nil, hold: Int = 0) {
        self.kind = kind
        self.bounds = bounds
        self.focusLines = focusLines
        self.palette = ComicBurst.palettes[palette]
        center = p
        let unit = max(0.7, bounds.height / 1000) * strength
        self.unit = unit
        switch kind {
        case .hit(let level):
            radius = unit * [26, 40, 58, 78, 104][level - 1]
            frameCount = (ComicBurst.frames[level] ?? 6) + hold
            wordPath = (text ?? ComicBurst.word(for: level)).flatMap {
                ComicBurst.lettering($0, size: unit * [0, 0, 52, 72, 98][level - 1], maxWidth: bounds.width * 0.6)
            }
            webAngles = []
            silk = nil
            debris = (0..<[0, 4, 7, 11, 16][level - 1]).map { i in
                (CGFloat.random(in: 0..<2 * .pi), .random(in: 0.7...1.5), .random(in: 0.06...0.13), i % 3 == 0)
            }
        case .web:
            radius = unit * 92
            frameCount = 9
            wordPath = ComicBurst.lettering("FWIP!", size: unit * 40, maxWidth: bounds.width * 0.6)
            silk = SilkLayer(unit: unit * 1.5)
            let n = 11
            let turn = CGFloat.random(in: 0..<1)
            webAngles = (0..<n).map { i in
                ((CGFloat(i) + turn + .random(in: -0.24...0.24)) / CGFloat(n) * 2 * .pi, .random(in: 0.8...1.15))
            }
            debris = []
        }
        if let silk = silk {
            layer.addSublayer(silk.layer)
        }
        for l in [focus, focusLight, ghostCyan, ghostMagenta, body, dots, core, ticks, bits, wordCyan, wordMagenta, wordBack, word] {
            l.lineJoin = .miter
            l.miterLimit = 4
            l.fillColor = nil
            layer.addSublayer(l)
        }
        for l in [ghostCyan, ghostMagenta, body, dots, core, ticks, bits] {
            l.position = p
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        draw()
        CATransaction.commit()
    }

    /// Draws the next frame. False when the effect is over.
    func advance() -> Bool {
        frame += 1
        guard frame < frameCount else {
            return false
        }
        draw()
        return true
    }

    private func draw() {
        if kind == .web {
            drawWeb()
        } else if level == 1 {
            drawTicks(count: 7, from: 0.75, to: 1.35)
        } else {
            drawBurst()
        }
        drawDebris()
        drawWord()
        drawFocus()
    }

    // MARK: Parts

    /// How far into its ending the effect is: 0 until the last three frames, then up to 1.
    private var ending: CGFloat {
        max(0, CGFloat(frame - (frameCount - 4)) / 3)
    }

    private var scale: CGFloat {
        ComicBurst.pop[min(frame, ComicBurst.pop.count - 1)]
    }

    /// Short tapered strokes around the spot, flying out and thinning.
    private func drawTicks(count: Int, from: CGFloat, to: CGFloat) {
        let t = CGFloat(frame) / CGFloat(frameCount - 1)
        let path = CGMutablePath()
        let turn = CGFloat.random(in: -0.12...0.12)
        for i in 0..<count {
            let a = (CGFloat(i) / CGFloat(count) + turn / CGFloat(count)) * 2 * .pi + 0.35
            let inner = radius * (from + 0.7 * t)
            let outer = radius * (to + 0.75 * sqrt(t)) * .random(in: 0.92...1.1)
            ComicBurst.wedge(path, angle: a, from: inner, to: max(inner + 1, outer), width: radius * 0.32 * (1 - 0.7 * t))
        }
        ticks.path = path
        ticks.fillColor = palette.fill
        ticks.strokeColor = ComicBurst.ink
        ticks.lineWidth = 1.6 * unit
        let off = unit * (3.5 - 2 * t)
        place(ghostCyan, path, dx: -off, color: ComicBurst.cyan)
        place(ghostMagenta, path, dx: off, color: ComicBurst.magenta)
    }

    private func drawBurst() {
        let points = [0, 0, 9, 11, 13, 16][level]
        let r = radius * scale
        let star = ComicBurst.star(points: points, outer: r, inner: r * 0.6, wobble: 0.16)
        if ending > 0 {
            // The colour lifts off and leaves its halftone dots, which shrink away.
            for l in [body, core, ghostCyan, ghostMagenta, ticks] {
                l.path = nil
            }
            dots.path = ComicBurst.halftone(in: star, radius: r, pitch: r * 0.16) { _ in 0.62 * (1 - ending) + 0.08 }
            dots.fillColor = palette.fill
            dots.strokeColor = ComicBurst.ink
            dots.lineWidth = unit
            return
        }
        body.path = star
        body.fillColor = palette.fill
        body.strokeColor = ComicBurst.ink
        body.lineWidth = unit * (2.5 + CGFloat(level) * 0.7)
        dots.path = ComicBurst.halftone(in: star, radius: r, pitch: r * 0.13) { d in min(0.6, max(0, d - 0.25) * 0.85) }
        dots.fillColor = palette.dots
        dots.strokeColor = nil
        core.path = ComicBurst.star(points: max(7, points - 3), outer: r * 0.4, inner: r * 0.22, wobble: 0.2)
        core.fillColor = ComicBurst.white
        let off = unit * CGFloat([0, 0, 4, 6, 8, 11][level]) * (frame % 2 == 0 ? 1 : 0.7)
        place(ghostCyan, star, dx: -off, color: ComicBurst.cyan)
        place(ghostMagenta, star, dx: off, color: ComicBurst.magenta)
        if level >= 3 {
            let lines = CGMutablePath()
            let n = 10 + level * 3
            for i in 0..<n {
                let a = (CGFloat(i) + .random(in: -0.35...0.35)) / CGFloat(n) * 2 * .pi
                let inner = r * .random(in: 1.15...1.3) + CGFloat(frame) * unit * 6
                ComicBurst.wedge(lines, angle: a, from: inner, to: inner + r * .random(in: 0.25...0.7), width: unit * .random(in: 4...9))
            }
            ticks.path = lines
            ticks.fillColor = ComicBurst.ink
            ticks.strokeColor = ComicBurst.white
            ticks.lineWidth = unit
        }
    }

    private func drawWeb() {
        let grow: [CGFloat] = [0.3, 0.8, 1.12, 0.98, 1.02, 1.0]
        let r = radius * grow[min(frame, grow.count - 1)]
        let thin = 1 - ending
        guard thin > 0, let silk = silk else {
            self.silk?.show(nil)
            return
        }
        let web = Silk(unit: unit * 1.5)
        func at(_ i: Int, _ share: CGFloat) -> CGPoint {
            let spoke = webAngles[i % webAngles.count]
            return ComicBurst.polar(spoke.angle, r * share * spoke.length)
        }
        for i in webAngles.indices {
            web.thread(.zero, at(i, 1), width: 1.3 * thin)
            web.fork(at(i, 1), from: .zero, width: 1.2 * thin, seed: i)
        }
        for (n, ring) in ([0.24, 0.45, 0.68, 0.92] as [CGFloat]).enumerated() {
            for i in webAngles.indices {
                let a = at(i, ring), b = at(i + 1, ring), id = n * 20 + i
                // Threads sag towards the middle between spokes, and some are laid double or tied together.
                let bend = CGPoint(x: (a.x + b.x) * 0.4, y: (a.y + b.y) * 0.4)
                web.thread(a, bend, b, width: 0.85 * thin)
                if n > 0, Silk.noise(id, 70) < 0.3 {
                    web.thread(a, CGPoint(x: bend.x * 0.84, y: bend.y * 0.84), b, width: 0.5 * thin)
                } else if n > 1, Silk.noise(id, 70) > 0.8 {
                    let m = CGPoint(x: (a.x + b.x) * 0.45, y: (a.y + b.y) * 0.45)
                    web.thread(m, CGPoint(x: m.x * 0.72, y: m.y * 0.72), width: 0.5 * thin)
                }
                if n > 1, Silk.noise(id, 71) > 0.75 {
                    web.drop(a, 2.2 * unit * 1.5 * thin)
                }
            }
        }
        web.lump(.zero, 3.2 * unit * 1.5 * thin)
        silk.show(web)
        silk.place(at: center, apart: 1.3 * thin)
    }

    /// Scraps of ink and little stars thrown out of the burst.
    private func drawDebris() {
        guard !debris.isEmpty else {
            return
        }
        let t = CGFloat(frame + 1) / CGFloat(frameCount)
        let path = CGMutablePath()
        for (i, bit) in debris.enumerated() {
            let p = ComicBurst.polar(bit.angle, radius * (0.8 + bit.speed * sqrt(t)))
            let size = radius * bit.size * (1.15 - t)
            let shape = bit.star
                ? ComicBurst.star(points: 5, outer: size * 1.5, inner: size * 0.65, wobble: 0)
                : ComicBurst.star(points: 3, outer: size, inner: size * 0.55, wobble: 0.2)
            let spin = CGFloat(i + frame) * 0.7
            path.addPath(shape, transform: CGAffineTransform(translationX: p.x, y: p.y - 30 * unit * t * t).rotated(by: spin))
        }
        bits.path = path
        bits.fillColor = palette.word
        bits.strokeColor = ComicBurst.ink
        bits.lineWidth = 1.8 * unit
    }

    private func drawWord() {
        let layers = [wordCyan, wordMagenta, wordBack, word]
        // It lands a frame after the burst and stays until the last one.
        guard let path = wordPath, frame >= 1, ending < 1 else {
            layers.forEach { $0.path = nil }
            return
        }
        let box = path.boundingBoxOfPath
        // Above the spot, clear of the hand, and never off the screen.
        let margin = 12 * unit
        let x = min(max(center.x - radius * 0.25, bounds.minX + box.width / 2 + margin), bounds.maxX - box.width / 2 - margin)
        var y = center.y + radius * 0.8 + box.height * 0.4
        if y + box.height / 2 + margin > bounds.maxY {
            y = center.y - radius * 0.8 - box.height * 0.4
        }
        let s: CGFloat = frame == 1 ? 1.35 : frame == 2 ? 0.94 : 1
        var t = CGAffineTransform(scaleX: s, y: s)
        let shape = path.copy(using: &t) ?? path
        let off = unit * (frame % 2 == 0 ? 5 : 3)
        for (l, dx, dy, fill) in [(wordCyan, -off, 0, ComicBurst.cyan), (wordMagenta, off, 0, ComicBurst.magenta),
                                  (wordBack, off * 0.8, -off, ComicBurst.ink), (word, 0, 0, palette.word)] as [(CAShapeLayer, CGFloat, CGFloat, CGColor)] {
            l.path = shape
            l.position = CGPoint(x: x + dx, y: y + dy)
            l.fillColor = fill
            l.lineJoin = .round
        }
        wordBack.strokeColor = ComicBurst.ink
        wordBack.lineWidth = 8 * unit
        word.strokeColor = ComicBurst.ink
        word.lineWidth = 2.4 * unit
    }

    /// Lines rushing in from the edges of the screen, for the biggest hits. The middle stays clear.
    private func drawFocus() {
        guard focusLines, frame < 4 else {
            focus.path = nil
            focusLight.path = nil
            return
        }
        let far = hypot(bounds.width, bounds.height)
        let dark = CGMutablePath(), light = CGMutablePath()
        let n = 64
        for i in 0..<n {
            let a = (CGFloat(i) + .random(in: -0.4...0.4)) / CGFloat(n) * 2 * .pi
            let clear = bounds.height * .random(in: 0.36...0.58) + CGFloat(frame) * bounds.height * 0.07
            let tip = ComicBurst.polar(a, clear)
            let spread = CGFloat.random(in: 0.004...0.013)
            let p = i % 3 == 0 ? light : dark
            p.move(to: tip)
            p.addLine(to: ComicBurst.polar(a - spread, far))
            p.addLine(to: ComicBurst.polar(a + spread, far))
            p.closeSubpath()
        }
        for (l, path, color) in [(focus, dark, ComicBurst.ink), (focusLight, light, ComicBurst.white)] {
            l.path = path
            l.position = center
            l.fillColor = color
            l.opacity = 0.85
        }
    }

    private func place(_ l: CAShapeLayer, _ path: CGPath, dx: CGFloat, color: CGColor) {
        l.path = path
        l.fillColor = color
        l.position = CGPoint(x: center.x + dx, y: center.y)
    }

    // MARK: Shapes

    static func polar(_ angle: CGFloat, _ r: CGFloat) -> CGPoint {
        CGPoint(x: cos(angle) * r, y: sin(angle) * r)
    }

    private static func wedge(_ path: CGMutablePath, angle: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat) {
        let near = polar(angle, from), far = polar(angle, to)
        let nx = -sin(angle) * width / 2, ny = cos(angle) * width / 2
        path.move(to: near)
        path.addLine(to: CGPoint(x: far.x + nx, y: far.y + ny))
        path.addLine(to: CGPoint(x: far.x - nx, y: far.y - ny))
        path.closeSubpath()
    }

    static func star(points: Int, outer: CGFloat, inner: CGFloat, wobble: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for i in 0..<points * 2 {
            let shift = wobble > 0 ? CGFloat.random(in: -wobble...wobble) : 0
            let a = (CGFloat(i) + shift) / CGFloat(points * 2) * 2 * .pi + .pi / 2
            let p = polar(a, (i % 2 == 0 ? outer : inner) * (1 + (wobble > 0 ? .random(in: -wobble...wobble) : 0)))
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }

    /// Dots on a slanted grid inside `shape`. `size` gives a dot's radius as a share of the grid's pitch,
    /// from how far out it is (0 in the middle, 1 at `radius`).
    private static func halftone(in shape: CGPath, radius: CGFloat, pitch: CGFloat, size: (CGFloat) -> CGFloat) -> CGPath {
        let path = CGMutablePath()
        let n = Int((radius * 1.25 / pitch).rounded(.up))
        let c = cos(CGFloat.pi / 9), s = sin(CGFloat.pi / 9)
        for i in -n...n {
            for j in -n...n {
                let x = CGFloat(i) * pitch, y = CGFloat(j) * pitch
                let p = CGPoint(x: x * c - y * s, y: x * s + y * c)
                let d = hypot(p.x, p.y) / radius
                let r = size(d) * pitch
                // Tested a little further out, so dots stay off the ink line.
                guard r > 0.4, shape.contains(CGPoint(x: p.x * 1.1, y: p.y * 1.1)) else {
                    continue
                }
                path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            }
        }
        return path
    }

    /// Hand-lettered capitals: slanted, each a little off in size, height and tilt, on a rising line.
    /// Shrinks to fit `maxWidth`. Nil when nothing in `text` can be drawn as an outline, such as only emoji.
    static func lettering(_ text: String, size: CGFloat, maxWidth: CGFloat) -> CGPath? {
        let impact = CTFontCreateWithName("Impact" as CFString, size, nil)
        let path = CGMutablePath()
        var x: CGFloat = 0
        for char in text.precomposedStringWithCanonicalMapping {
            // Letters Impact doesn't have come from a font that does.
            let units = Array(String(char).utf16)
            let font = CTFontCreateForString(impact, String(char) as CFString, CFRange(location: 0, length: units.count))
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            guard CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count), var glyph = glyphs.first else {
                continue
            }
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            let k = CGFloat.random(in: 0.9...1.16)
            let t = CGAffineTransform(a: 1, b: 0, c: 0.16, d: 1, tx: x, ty: .random(in: -0.07...0.07) * size)
                .rotated(by: .random(in: -0.1...0.1)).scaledBy(x: k, y: k)
            if let letter = CTFontCreatePathForGlyph(font, glyph, nil) {
                path.addPath(letter, transform: t)
            }
            x += advance.width * k + size * 0.05
        }
        guard !path.isEmpty else {
            return nil
        }
        let box = path.boundingBoxOfPath
        let fit = min(1, maxWidth / box.width)
        // Long words tilt less, so they don't climb off the screen.
        let tilt = CGFloat.random(in: 0.06...0.2) * min(1, size * 4 / box.width)
        var centred = CGAffineTransform(rotationAngle: tilt).scaledBy(x: fit, y: fit).translatedBy(x: -box.midX, y: -box.midY)
        return path.copy(using: &centred) ?? path
    }
}
