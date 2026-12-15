import AppKit

/// A full-screen window that shows things over your apps and never takes a click.
final class StageWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// `depth` 1 is just under the hand, 2 under that.
    init(frame: CGRect, depth: Int) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2 - depth)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }
}

extension NSScreen {
    static var underMouse: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? main
    }
}

/// The desk pet: a little ink spider that lives on the screen the pointer is on.
final class Pet {
    private var window: StageWindow?
    private var brain: PetBrain?
    private let drawing = PetDrawing()
    private var timer: Timer?
    private var lastTick = 0.0
    private var screenFrame = CGRect.zero
    private var elsewhereSince: TimeInterval?
    var play: ((TapSoundChoice) -> Void)?

    var isOut: Bool { window != nil }

    func setOut(_ out: Bool) {
        out ? show() : hide()
    }

    private func show() {
        guard window == nil, let screen = NSScreen.underMouse else {
            return
        }
        let w = StageWindow(frame: screen.frame, depth: 1)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.layer = CALayer()
        view.wantsLayer = true
        view.layer?.addSublayer(drawing.layer)
        w.contentView = view
        window = w
        arrive(on: screen)
        w.orderFrontRegardless()
        run(every: 1.0 / 30)
    }

    private func hide() {
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window = nil
        brain = nil
    }

    private func arrive(on screen: NSScreen) {
        screenFrame = screen.frame
        window?.setFrame(screen.frame, display: false)
        elsewhereSince = nil
        var new = PetBrain(in: CGRect(origin: .zero, size: screen.frame.size), mouse: local(NSEvent.mouseLocation))
        new.onEvent = { [weak self] event in
            self?.drawing.show(event)
            if event == .boop {
                self?.play?(.squeak)
            }
        }
        brain = new
        drawing.reset(to: new)
        lastTick = ProcessInfo.processInfo.systemUptime
    }

    private func local(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - screenFrame.minX, y: p.y - screenFrame.minY)
    }

    private func run(every interval: TimeInterval) {
        guard timer?.timeInterval != interval else {
            return
        }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        // It follows you to another display, but only once you've settled there. The same goes for a display
        // that was unplugged or resized.
        if let screen = NSScreen.underMouse, screen.frame != screenFrame {
            let since = elsewhereSince ?? now
            elsewhereSince = since
            if now - since > 1.5 {
                arrive(on: screen)
            }
        } else {
            elsewhereSince = nil
        }
        // After a sleep of the Mac, carry on as if nothing happened.
        let dt = min(0.15, now - lastTick)
        lastTick = now
        let mouse = local(NSEvent.mouseLocation)
        brain?.update(dt, mouse: mouse)
        guard let brain = brain else {
            return
        }
        drawing.draw(brain, mouse: mouse, dt)
        // A sleeping pet barely moves, so it hardly uses the processor.
        run(every: brain.asleep ? 1.0 / 8 : 1.0 / 30)
    }

    /// A click at a point in screen coordinates.
    func click(at p: CGPoint, level: Int) {
        guard screenFrame.contains(p) else {
            return
        }
        brain?.click(at: local(p), level: level)
    }

    func celebrate() {
        brain?.celebrate()
    }
}

/// Draws the pet as a comic sticker: white rim, ink lines, off-register colour.
final class PetDrawing {
    private struct Leg {
        let side: CGFloat
        let rest: CGPoint, hip: CGPoint
        let pair: Int
        var foot = CGPoint.zero
        var from = CGPoint.zero
        /// 0 to 1 through a step, nil while the foot is planted.
        var step: CGFloat?
    }

    private struct Scrap {
        let path: CGPath
        let color: CGColor
        var position: CGPoint
        let drift: CGVector
        let life: Double
        var age = 0.0
        let layer = CAShapeLayer()
    }

    let layer = CALayer()
    private let thread = CAShapeLayer(), threadInk = CAShapeLayer()
    private let legsRim = CAShapeLayer(), legsCyan = CAShapeLayer(), legsMagenta = CAShapeLayer(), legs = CAShapeLayer(), socks = CAShapeLayer()
    private let body = CALayer()
    private let eyes = CAShapeLayer(), pupils = CAShapeLayer(), lines = CAShapeLayer()
    private var limbs: [Leg] = []
    private var scraps: [Scrap] = []
    private var clock = 0.0
    private var nextBlink = 2.0
    private var position = CGPoint.zero

    private static let size: CGFloat = 1.15
    private static let round: CGFloat = 17 * size

    init() {
        for side in [-1, 1] as [CGFloat] {
            for i in 0..<4 {
                let rest = CGPoint(x: side * [25, 36, 37, 27][i], y: [19, 6, -10, -25][i])
                let hip = CGPoint(x: side * [10, 14, 14, 10][i], y: [7, 2, -4, -9][i])
                limbs.append(Leg(side: side, rest: PetDrawing.sized(rest), hip: PetDrawing.sized(hip), pair: (i + (side > 0 ? 1 : 0)) % 2))
            }
        }
        for (l, color, width) in [(threadInk, ComicBurst.ink, 3.2), (thread, ComicBurst.white, 1.6), (legsCyan, ComicBurst.cyan, 7.5),
                                  (legsMagenta, ComicBurst.magenta, 7.5), (legsRim, ComicBurst.white, 7.5), (legs, ComicBurst.ink, 4.2)] as [(CAShapeLayer, CGColor, CGFloat)] {
            l.strokeColor = color
            l.fillColor = nil
            l.lineWidth = width
            l.lineCap = .round
            l.lineJoin = .round
            layer.addSublayer(l)
        }
        legsCyan.position.x = -2.5
        legsMagenta.position.x = 2.5
        socks.fillColor = ComicBurst.palettes[0].fill
        socks.strokeColor = ComicBurst.ink
        socks.lineWidth = 1.6
        layer.addSublayer(socks)
        layer.addSublayer(body)
        buildBody()
    }

    private static func sized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * size, y: p.y * size)
    }

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
    }

    private func buildBody() {
        let r = PetDrawing.round
        func add(_ path: CGPath, fill: CGColor?, stroke: CGColor? = nil, width: CGFloat = 0, dx: CGFloat = 0) {
            let l = CAShapeLayer()
            l.path = path
            l.fillColor = fill
            l.strokeColor = stroke
            l.lineWidth = width
            l.position.x = dx
            body.addSublayer(l)
        }
        let ball = PetDrawing.circle(.zero, r)
        let rim = PetDrawing.circle(.zero, r + 4)
        add(rim, fill: ComicBurst.cyan, dx: -3)
        add(rim, fill: ComicBurst.magenta, dx: 3)
        add(rim, fill: ComicBurst.white)
        add(ball, fill: ComicBurst.palettes[4].fill, stroke: ComicBurst.ink, width: 3)
        // Halftone shading on the side away from the light.
        let shade = CGMutablePath()
        for i in -6...6 {
            for j in -6...6 {
                let p = CGPoint(x: CGFloat(i) * 4.6 + CGFloat(j % 2) * 2.3, y: CGFloat(j) * 4)
                let dark = (p.x - p.y) / (2 * r) + 0.1
                let dot = min(2.2, max(0, dark * 3.6))
                if dot > 0.4, hypot(p.x, p.y) + dot < r - 2 {
                    shade.addEllipse(in: CGRect(x: p.x - dot, y: p.y - dot, width: 2 * dot, height: 2 * dot))
                }
            }
        }
        add(shade, fill: ComicBurst.palettes[4].dots)
        eyes.fillColor = ComicBurst.white
        eyes.strokeColor = ComicBurst.ink
        eyes.lineWidth = 2
        pupils.fillColor = ComicBurst.ink
        lines.strokeColor = ComicBurst.ink
        lines.fillColor = nil
        lines.lineWidth = 2.4
        lines.lineCap = .round
        [eyes, pupils, lines].forEach { body.addSublayer($0) }
    }

    func reset(to brain: PetBrain) {
        position = brain.position
        for i in limbs.indices {
            limbs[i].foot = rest(limbs[i], brain)
            limbs[i].step = nil
        }
        scraps.forEach { $0.layer.removeFromSuperlayer() }
        scraps = []
    }

    private func turned(_ p: CGPoint, _ angle: CGFloat, _ origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + p.x * cos(angle) - p.y * sin(angle), y: origin.y + p.x * sin(angle) + p.y * cos(angle))
    }

    private func rest(_ leg: Leg, _ brain: PetBrain) -> CGPoint {
        let tuck: CGFloat = brain.hanging ? 0.74 : 1
        return turned(CGPoint(x: leg.rest.x * tuck, y: leg.rest.y * tuck), brain.angle, brain.position)
    }

    func draw(_ brain: PetBrain, mouse: CGPoint, _ dt: Double) {
        clock += dt
        position = brain.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        step(brain, dt)

        let legPath = CGMutablePath(), sockPath = CGMutablePath()
        for leg in limbs {
            let hip = turned(leg.hip, brain.angle, brain.position)
            // Knees bend up and out, like a spider's.
            let bend = turned(CGPoint(x: leg.side * 7, y: 13), brain.angle, .zero)
            let knee = CGPoint(x: (hip.x + leg.foot.x) / 2 + bend.x, y: (hip.y + leg.foot.y) / 2 + bend.y)
            legPath.move(to: hip)
            legPath.addLine(to: knee)
            legPath.addLine(to: leg.foot)
            sockPath.addEllipse(in: CGRect(x: leg.foot.x - 3.6, y: leg.foot.y - 3.6, width: 7.2, height: 7.2))
        }
        [legsRim, legsCyan, legsMagenta, legs].forEach { $0.path = legPath }
        socks.path = sockPath

        if let anchor = brain.anchor {
            let line = CGMutablePath()
            line.move(to: anchor)
            line.addLine(to: turned(CGPoint(x: 0, y: -PetDrawing.round), brain.angle, brain.position))
            thread.path = line
            threadInk.path = line
        } else {
            thread.path = nil
            threadInk.path = nil
        }

        let speed = hypot(brain.velocity.dx, brain.velocity.dy)
        var bob = sin(clock * 26) * min(1, speed / 200) * 1.6
        var squash = 1 + 0.025 * sin(clock * (brain.asleep ? 1.6 : 3.2))
        if brain.mood == .happy {
            bob = abs(sin(clock * 11)) * 9
            squash = 1 + 0.09 * sin(clock * 22)
        }
        body.transform = CATransform3DConcat(
            CATransform3DConcat(CATransform3DMakeScale(2 - squash, squash, 1), CATransform3DMakeRotation(brain.angle, 0, 0, 1)),
            CATransform3DMakeTranslation(brain.position.x, brain.position.y + bob, 0))
        drawFace(brain, mouse: mouse)
        driftScraps(dt)
    }

    /// Each foot stays where it's planted until the body has moved too far from it, then steps ahead.
    /// Neighbouring legs take turns.
    private func step(_ brain: PetBrain, _ dt: Double) {
        let speed = hypot(brain.velocity.dx, brain.velocity.dy)
        let stepTime = speed > 300 ? 0.07 : 0.11
        for i in limbs.indices {
            let rest = self.rest(limbs[i], brain)
            if brain.hanging {
                limbs[i].step = nil
                let ease = CGFloat(1 - exp(-dt * 24))
                let sway = CGFloat(sin(clock * 2.2 + Double(i) * 1.7)) * 2.5
                limbs[i].foot.x += (rest.x + sway - limbs[i].foot.x) * ease
                limbs[i].foot.y += (rest.y - limbs[i].foot.y) * ease
                continue
            }
            if let done = limbs[i].step {
                let now = min(1, done + CGFloat(dt / stepTime))
                // Aims at where the foot will be needed, which moves along with the body.
                let a = limbs[i].from, b = CGPoint(x: rest.x + brain.velocity.dx * 0.05, y: rest.y + brain.velocity.dy * 0.05)
                limbs[i].foot = CGPoint(x: a.x + (b.x - a.x) * now, y: a.y + (b.y - a.y) * now + 7 * sin(.pi * now))
                limbs[i].step = now < 1 ? now : nil
                limbs[i].foot = PetDrawing.within(22, of: rest, limbs[i].foot)
                continue
            }
            let off = hypot(limbs[i].foot.x - rest.x, limbs[i].foot.y - rest.y)
            let otherPairBusy = limbs.contains { $0.pair != limbs[i].pair && $0.step != nil }
            if off > 22 || (off > 11 && !otherPairBusy) {
                limbs[i].from = limbs[i].foot
                limbs[i].step = 0
            }
            limbs[i].foot = PetDrawing.within(22, of: rest, limbs[i].foot)
        }
    }

    /// `p`, or the nearest point to it that a leg can reach, so running fast never stretches them.
    private static func within(_ reach: CGFloat, of rest: CGPoint, _ p: CGPoint) -> CGPoint {
        let dx = p.x - rest.x, dy = p.y - rest.y, far = hypot(dx, dy)
        return far <= reach ? p : CGPoint(x: rest.x + dx / far * reach, y: rest.y + dy / far * reach)
    }

    private func drawFace(_ brain: PetBrain, mouse: CGPoint) {
        let k = PetDrawing.size
        let left = CGPoint(x: -6.6 * k, y: 2.5 * k), right = CGPoint(x: 6.6 * k, y: 2.5 * k)
        let eyePath = CGMutablePath(), pupilPath = CGMutablePath(), linePath = CGMutablePath()
        if clock > nextBlink + 0.12 {
            nextBlink = clock + .random(in: 2...5)
        }
        let blinking = clock > nextBlink
        if brain.asleep || brain.mood == .happy || blinking {
            for c in [left, right] {
                // Closed: curved down asleep, up when happy.
                let curve: CGFloat = brain.mood == .happy ? 6 : -5
                linePath.move(to: CGPoint(x: c.x - 4.5 * k, y: c.y - curve * 0.2))
                linePath.addQuadCurve(to: CGPoint(x: c.x + 4.5 * k, y: c.y - curve * 0.2), control: CGPoint(x: c.x, y: c.y + curve * k))
            }
        } else {
            let scared = brain.mood == .startled
            let look = turned(CGPoint(x: mouse.x - brain.position.x, y: mouse.y - brain.position.y), -brain.angle, .zero)
            let far = max(1, hypot(look.x, look.y))
            let reach = min(2.8, far / 12) * k
            for c in [left, right] {
                eyePath.addPath(PetDrawing.circle(c, (scared ? 7.4 : 6.2) * k))
                pupilPath.addPath(PetDrawing.circle(CGPoint(x: c.x + look.x / far * reach, y: c.y + look.y / far * reach), (scared ? 1.7 : 3) * k))
            }
        }
        eyes.path = eyePath
        pupils.path = pupilPath
        // A mouth: a small smile, wider when happy, round when startled.
        if brain.mood == .startled {
            linePath.addPath(PetDrawing.circle(CGPoint(x: 0, y: -8.5 * k), 2.2 * k))
        } else if !brain.asleep {
            let wide: CGFloat = brain.mood == .happy ? 4.6 : 2.8
            linePath.move(to: CGPoint(x: -wide * k, y: -7.4 * k))
            linePath.addQuadCurve(to: CGPoint(x: wide * k, y: -7.4 * k), control: CGPoint(x: 0, y: (-7.4 - wide * 1.1) * k))
        }
        lines.path = linePath
    }

    // MARK: Hearts, snores and alarm

    func show(_ event: PetBrain.Event) {
        let scrap: Scrap?
        switch event {
        case .heart, .boop:
            scrap = Scrap(path: PetDrawing.heart(.random(in: 8...12)), color: ComicBurst.magenta,
                          position: CGPoint(x: position.x + .random(in: -22...22), y: position.y + 26),
                          drift: CGVector(dx: .random(in: -14...14), dy: 62), life: 1)
        case .snore:
            scrap = ComicBurst.lettering("Z", size: .random(in: 15...24), maxWidth: 100).map {
                Scrap(path: $0, color: ComicBurst.cyan, position: CGPoint(x: position.x + 24, y: position.y + 8),
                      drift: CGVector(dx: 11, dy: 24), life: 2.4)
            }
        case .alarm:
            scrap = ComicBurst.lettering("!", size: 44, maxWidth: 100).map {
                Scrap(path: $0, color: ComicBurst.palettes[0].fill, position: CGPoint(x: position.x, y: position.y + 50),
                      drift: CGVector(dx: 0, dy: 26), life: 0.8)
            }
        }
        guard let scrap = scrap else {
            return
        }
        scrap.layer.path = scrap.path
        scrap.layer.fillColor = scrap.color
        scrap.layer.strokeColor = ComicBurst.ink
        scrap.layer.lineWidth = 2
        scrap.layer.lineJoin = .round
        layer.addSublayer(scrap.layer)
        scraps.append(scrap)
        if scraps.count > 12 {
            scraps.removeFirst().layer.removeFromSuperlayer()
        }
    }

    private func driftScraps(_ dt: Double) {
        for i in scraps.indices {
            scraps[i].age += dt
            scraps[i].position.x += scraps[i].drift.dx * dt
            scraps[i].position.y += scraps[i].drift.dy * dt
            let t = scraps[i].age / scraps[i].life
            scraps[i].layer.position = scraps[i].position
            scraps[i].layer.opacity = Float(min(1, max(0, (1 - t) * 3)))
            let s = min(1, 0.4 + t * 5)
            scraps[i].layer.transform = CATransform3DMakeScale(s, s, 1)
        }
        scraps.removeAll { scrap in
            guard scrap.age >= scrap.life else {
                return false
            }
            scrap.layer.removeFromSuperlayer()
            return true
        }
    }

    private static func heart(_ r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -r))
        path.addCurve(to: CGPoint(x: 0, y: r * 0.55), control1: CGPoint(x: -r * 1.9, y: r * 0.15), control2: CGPoint(x: -r * 0.8, y: r * 1.5))
        path.addCurve(to: CGPoint(x: 0, y: -r), control1: CGPoint(x: r * 0.8, y: r * 1.5), control2: CGPoint(x: r * 1.9, y: r * 0.15))
        path.closeSubpath()
        return path
    }
}
