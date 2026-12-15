import AppKit

/// A sheet of comic bubble wrap over the screen, for popping while you wait. Popped bubbles turn see-through,
/// so what's underneath comes back bit by bit. Your apps get no clicks while it's open.
final class BubbleWrap {
    /// Takes clicks and Esc without bringing Kapow to the front, so your app stays as it was.
    private final class Panel: NSPanel {
        var onEscape: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) {
            onEscape?()
        }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 {
                onEscape?()
            }
        }
    }

    private var panel: Panel?
    private var screensObserver: NSObjectProtocol?
    var play: ((TapSoundChoice) -> Void)?
    var onChanged: (() -> Void)?

    var isOpen: Bool { panel != nil }
    var frame: CGRect? { panel?.frame }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        guard panel == nil, let screen = NSScreen.underMouse else {
            return
        }
        let p = Panel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.onEscape = { [weak self] in self?.close() }
        let sheet = BubbleSheet(frame: CGRect(origin: .zero, size: screen.frame.size))
        sheet.play = { [weak self] in self?.play?($0) }
        p.contentView = sheet
        panel = p
        p.makeKeyAndOrderFront(nil)
        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.close() }
        Log.write("bubble wrap open")
        onChanged?()
    }

    func close() {
        guard let p = panel else {
            return
        }
        panel = nil
        if let observer = screensObserver {
            NotificationCenter.default.removeObserver(observer)
            screensObserver = nil
        }
        (p.contentView as? BubbleSheet)?.stop()
        p.orderOut(nil)
        Log.write("bubble wrap closed")
        onChanged?()
    }
}

final class BubbleSheet: NSView {
    private struct Bubble {
        let center: CGPoint
        let layer: CALayer
        var look: Int
        var popped = false
        var gold: Bool { look == BubbleSheet.goldLook }
    }

    private static let goldLook = ComicBurst.palettes.count
    private static let words = ["POP!", "PLOP!", "SNAP!", "PAF!"]

    private var bubbles: [Bubble] = []
    private let fx = ComicFX()
    private let counter = CATextLayer(), counterBack = CALayer()
    private let pitch: CGFloat
    private var full: [CGImage] = [], flat: [CGImage] = []
    private var lastPoint: CGPoint?
    private var refilling = false
    /// Goes up with each fresh sheet, so late pops from a chain don't hit the new one.
    private var sheet = 0
    private(set) var total = 0
    private var lastSound = 0.0
    var play: ((TapSoundChoice) -> Void)?
    /// Off in tests, which step the effects themselves.
    var animated = true

    var left: Int { bubbles.reduce(0) { $0 + ($1.popped ? 0 : 1) } }
    var count: Int { bubbles.count }

    override init(frame: NSRect) {
        pitch = min(96, max(58, frame.height / 12.5))
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        // Just enough tint to set the bubbles apart from a busy screen. It also makes every pixel take clicks.
        layer?.backgroundColor = ComicBurst.ink.copy(alpha: 0.16)
        full = (0...BubbleSheet.goldLook).map { drawBubble(look: $0, popped: false) }
        flat = (0...BubbleSheet.goldLook).map { drawBubble(look: $0, popped: true) }
        layOut()
        layer?.addSublayer(fx.layer)
        setUpCounter()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func stop() {
        sheet += 1
        fx.clear()
    }

    private func layOut() {
        let rowHeight = pitch * 0.866
        let columns = Int((bounds.width / pitch).rounded(.up)) + 1, rows = Int((bounds.height / rowHeight).rounded(.up)) + 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for row in 0..<rows {
            for column in 0..<columns {
                let p = CGPoint(x: (CGFloat(column) + (row % 2 == 0 ? 0.25 : 0.75)) * pitch, y: (CGFloat(row) + 0.35) * rowHeight)
                // Only bubbles you can get at: one that's mostly off the screen could never be popped.
                guard bounds.insetBy(dx: pitch * 0.2, dy: pitch * 0.2).contains(p) else {
                    continue
                }
                let l = CALayer()
                l.bounds = CGRect(x: 0, y: 0, width: pitch, height: pitch)
                l.position = p
                l.contentsScale = 2
                layer?.addSublayer(l)
                bubbles.append(Bubble(center: p, layer: l, look: 0))
            }
        }
        fill()
        CATransaction.commit()
    }

    /// Blows every bubble up again, with the colours in diagonal bands and a few gold ones.
    private func fill() {
        let shift = Int.random(in: 0..<ComicBurst.palettes.count)
        for i in bubbles.indices {
            let c = bubbles[i].center
            let band = Int((c.x + c.y * 0.6) / (pitch * 2.2)) + shift
            bubbles[i].look = Int.random(in: 0..<45) == 0 ? BubbleSheet.goldLook : band % ComicBurst.palettes.count
            bubbles[i].popped = false
            bubbles[i].layer.contents = full[bubbles[i].look]
        }
    }

    // MARK: Popping

    func pop(_ i: Int, loud: Bool = true) {
        guard bubbles.indices.contains(i), !bubbles[i].popped, !refilling else {
            return
        }
        bubbles[i].popped = true
        total += 1
        let bubble = bubbles[i]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bubble.layer.contents = flat[bubble.look]
        CATransaction.commit()
        let squash = CAKeyframeAnimation(keyPath: "transform.scale")
        squash.values = [1.22, 0.8, 1.06, 1]
        squash.calculationMode = .discrete
        squash.duration = 4 * ComicFX.frameTime
        bubble.layer.add(squash, forKey: "pop")

        // One in every twenty or so gets a word. The rest get ticks, unless a chain has enough going on.
        if bubble.gold {
            burst(4, at: bubble.center)
            spread(from: bubble.center, reach: pitch * 2.2)
        } else if total % 20 == 0 {
            burst(3, at: bubble.center)
        } else if loud {
            burst(1, at: bubble.center)
        }
        sound(bubble.gold ? .bam : Bool.random() ? .bubble : .pop)
        updateCounter()
        if left == 0 {
            finish()
        }
    }

    private func burst(_ level: Int, at p: CGPoint) {
        fx.fire(.hit(level: level), at: p, in: bounds, strength: CGFloat(Preferences.comicStrength), animated: animated,
                word: level >= 3 ? BubbleSheet.words.randomElement() : nil)
    }

    private func sound(_ choice: TapSoundChoice) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSound > 0.03 else {
            return
        }
        lastSound = now
        play?(choice)
    }

    /// Pops everything within `reach`, rippling outwards.
    func spread(from p: CGPoint, reach: CGFloat) {
        later(bubbles.indices.compactMap { i in
            let d = hypot(bubbles[i].center.x - p.x, bubbles[i].center.y - p.y)
            return d <= reach && !bubbles[i].popped ? (i, Double(d / pitch) * 0.055) : nil
        })
    }

    private func later(_ pops: [(index: Int, delay: Double)]) {
        let now = sheet
        for (i, delay) in pops {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.sheet == now else {
                    return
                }
                self.pop(i, loud: false)
            }
        }
    }

    /// Pops what a finger dragged from `a` to `b` would run over.
    func rub(from a: CGPoint, to b: CGPoint) {
        let dx = b.x - a.x, dy = b.y - a.y, length = max(0.001, dx * dx + dy * dy)
        for i in bubbles.indices where !bubbles[i].popped {
            let c = bubbles[i].center
            let t = min(1, max(0, ((c.x - a.x) * dx + (c.y - a.y) * dy) / length))
            if hypot(a.x + dx * t - c.x, a.y + dy * t - c.y) < pitch * 0.46 {
                pop(i)
            }
        }
    }

    /// The last one popped: a big finish, then a fresh sheet.
    private func finish() {
        refilling = true
        sheet += 1
        let now = sheet
        fx.cancelCharge()
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fx.fire(.hit(level: calm ? 3 : 5), at: CGPoint(x: bounds.midX, y: bounds.midY), in: bounds, strength: CGFloat(Preferences.comicStrength) * 1.8,
                animated: animated, word: "ALL POPPED!", hold: 8)
        play?(.boom)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            guard let self = self, self.sheet == now else {
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.fill()
            CATransaction.commit()
            for bubble in self.bubbles {
                let swell = CAKeyframeAnimation(keyPath: "transform.scale")
                swell.values = [0.01, 0.6, 1.15, 1]
                swell.calculationMode = .discrete
                swell.duration = 4 * ComicFX.frameTime
                swell.beginTime = CACurrentMediaTime() + Double(bubble.center.x / self.bounds.width) * 0.5
                swell.fillMode = .backwards
                bubble.layer.add(swell, forKey: "pop")
            }
            self.refilling = false
            self.updateCounter()
        }
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        lastPoint = p
        rub(from: p, to: p)
        fx.beginCharge(at: p, in: bounds, strength: CGFloat(Preferences.comicStrength))
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        if let start = fx.charge?.center, hypot(p.x - start.x, p.y - start.y) > 5 {
            fx.cancelCharge()
        }
        rub(from: lastPoint ?? p, to: p)
        lastPoint = p
    }

    override func mouseUp(with event: NSEvent) {
        lastPoint = nil
        guard let p = fx.charge?.center, let level = fx.releaseCharge() else {
            return
        }
        burst(level, at: p)
        sound(level == 5 ? .boom : .bam)
        spread(from: p, reach: pitch * [0, 0, 2, 3, 4.5][level - 1])
    }

    /// A right click runs along the whole row, both ways from the pointer.
    override func rightMouseDown(with event: NSEvent) {
        let p = point(event)
        guard let y = bubbles.map(\.center.y).min(by: { abs($0 - p.y) < abs($1 - p.y) }) else {
            return
        }
        fx.fire(.web, at: p, in: bounds, strength: CGFloat(Preferences.comicStrength), animated: animated)
        sound(.fwip)
        later(bubbles.indices.compactMap { i in
            abs(bubbles[i].center.y - y) < 1 && !bubbles[i].popped ? (i, Double(abs(bubbles[i].center.x - p.x) / pitch) * 0.03) : nil
        })
    }

    // MARK: Looks

    private func setUpCounter() {
        counterBack.backgroundColor = ComicBurst.ink
        counterBack.borderColor = ComicBurst.white
        counterBack.borderWidth = 2.5
        counterBack.cornerRadius = 6
        counter.font = NSFont(name: "Impact", size: 18) ?? NSFont.boldSystemFont(ofSize: 18)
        counter.fontSize = 18
        counter.foregroundColor = ComicBurst.white
        counter.alignmentMode = .center
        counter.contentsScale = 2
        layer?.addSublayer(counterBack)
        layer?.addSublayer(counter)
        // Below the menu bar, and the camera on screens that have one.
        counterBack.frame = CGRect(x: bounds.midX - 130, y: bounds.maxY - 82, width: 260, height: 34)
        counter.frame = counterBack.frame.insetBy(dx: 6, dy: 5)
        updateCounter()
    }

    private func updateCounter() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        counter.string = "\(total) POPPED  ·  ESC TO STOP"
        CATransaction.commit()
    }

    private func drawBubble(look: Int, popped: Bool) -> CGImage {
        let gold = look == BubbleSheet.goldLook
        let fill = gold ? Ink.hex(0xFFC400) : ComicBurst.palettes[look].fill
        let dots = gold ? Ink.hex(0xFF7A00) : ComicBurst.palettes[look].dots
        let px = Int(pitch * 2)
        let ctx = CGContext.rgba(width: px, height: px)!
        ctx.scaleBy(x: 2, y: 2)
        ctx.translateBy(x: pitch / 2, y: pitch / 2)
        let r = pitch * 0.42
        func disc(_ dx: CGFloat, _ radius: CGFloat) -> CGRect {
            CGRect(x: dx - radius, y: -radius, width: 2 * radius, height: 2 * radius)
        }
        if popped {
            // Flat and torn: a faint ring with a few creases.
            ctx.setAlpha(0.5)
            ctx.setStrokeColor(ComicBurst.white)
            ctx.setLineWidth(4.5)
            ctx.strokeEllipse(in: disc(0, r * 0.86))
            ctx.setStrokeColor(ComicBurst.ink)
            ctx.setLineWidth(2)
            ctx.strokeEllipse(in: disc(0, r * 0.86))
            for k in 0..<4 {
                let a = CGFloat(k) * 1.7 + CGFloat(look)
                ctx.move(to: ComicBurst.polar(a, r * 0.12))
                ctx.addLine(to: ComicBurst.polar(a + 0.35, r * 0.38))
                ctx.addLine(to: ComicBurst.polar(a + 0.1, r * 0.64))
            }
            ctx.setLineJoin(.round)
            ctx.strokePath()
            return ctx.makeImage()!
        }
        for (dx, color) in [(-2.6, ComicBurst.cyan), (2.6, ComicBurst.magenta), (0, ComicBurst.ink)] as [(CGFloat, CGColor)] {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: disc(dx, r + 1.5))
        }
        ctx.setFillColor(fill)
        ctx.fillEllipse(in: disc(0, r - 1.5))
        ctx.saveGState()
        ctx.addEllipse(in: disc(0, r - 1.5))
        ctx.clip()
        ctx.setFillColor(dots)
        let grid = pitch * 0.078
        for i in -9...9 {
            for j in -9...9 {
                let p = CGPoint(x: (CGFloat(i) + CGFloat(abs(j) % 2) / 2) * grid, y: CGFloat(j) * grid * 0.866)
                let dot = grid * min(0.56, max(0, (p.x - p.y) / (2.2 * r) + 0.02))
                ctx.fillEllipse(in: CGRect(x: p.x - dot, y: p.y - dot, width: 2 * dot, height: 2 * dot))
            }
        }
        ctx.restoreGState()
        // The comic shine: a curved glint and a spot.
        ctx.setStrokeColor(ComicBurst.white)
        ctx.setLineCap(.round)
        ctx.setLineWidth(pitch * 0.065)
        ctx.addArc(center: .zero, radius: r * 0.66, startAngle: 1.85, endAngle: 2.6, clockwise: false)
        ctx.strokePath()
        ctx.addArc(center: .zero, radius: r * 0.66, startAngle: 2.95, endAngle: 2.98, clockwise: false)
        ctx.strokePath()
        if gold {
            ctx.addPath(ComicBurst.star(points: 5, outer: r * 0.5, inner: r * 0.22, wobble: 0))
            ctx.setFillColor(ComicBurst.white)
            ctx.setStrokeColor(ComicBurst.ink)
            ctx.setLineWidth(2)
            ctx.drawPath(using: .fillStroke)
        }
        return ctx.makeImage()!
    }
}

/// A word that bursts across the middle of the screen, such as when a build is done.
enum Announcement {
    private static var window: StageWindow?

    static func show(_ word: String) {
        guard let screen = NSScreen.underMouse else {
            return
        }
        window?.orderOut(nil)
        let w = StageWindow(frame: screen.frame, depth: 1)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.layer = CALayer()
        view.wantsLayer = true
        w.contentView = view
        let fx = ComicFX()
        view.layer?.addSublayer(fx.layer)
        window = w
        w.orderFrontRegardless()
        // Without the speed lines for those who'd rather not have the motion.
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fx.fire(.hit(level: calm ? 3 : 5), at: CGPoint(x: view.bounds.midX, y: view.bounds.midY - 60), in: view.bounds, strength: 2.4, word: word, hold: 20)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            // Holds on to the effects until they're over.
            fx.clear()
            w.orderOut(nil)
            if window === w {
                window = nil
            }
        }
    }
}
