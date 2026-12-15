import AppKit

/// Comic Minesweeper in a small window over everything else. Only clicks on the board go to it, so you can keep
/// an eye on what you're waiting for, or keep working.
final class Minesweeper {
    private final class Panel: NSPanel {
        var onKey: ((NSEvent) -> Void)?
        override var canBecomeKey: Bool { true }
        override func keyDown(with event: NSEvent) {
            onKey?(event)
        }
        override func cancelOperation(_ sender: Any?) {}
    }

    private var panel: Panel?
    /// Over the whole screen, for effects that are bigger than the board.
    private var stage: StageWindow?
    private let fx = ComicFX()
    private var screensObserver: NSObjectProtocol?
    var play: ((TapSoundChoice) -> Void)?
    var onChanged: (() -> Void)?
    var onWin: (() -> Void)?
    /// Where on the screen it went off.
    var onBoom: ((CGPoint) -> Void)?

    var isOpen: Bool { panel != nil }
    var frame: CGRect? { panel?.frame }
    var windowNumber: Int? { panel?.windowNumber }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        guard panel == nil, let screen = NSScreen.underMouse else {
            return
        }
        let s = StageWindow(frame: screen.frame, depth: 1)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.layer = CALayer()
        view.wantsLayer = true
        view.layer?.addSublayer(fx.layer)
        s.contentView = view
        stage = s

        let p = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.onKey = { [weak self] in self?.key($0) }
        panel = p
        deal(Preferences.minesLevel, on: screen)
        p.makeKeyAndOrderFront(nil)
        s.orderFrontRegardless()
        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.close() }
        Log.write("minesweeper open")
        onChanged?()
    }

    func close() {
        guard let p = panel else {
            return
        }
        (p.contentView as? MinesBoard)?.stop()
        panel = nil
        if let observer = screensObserver {
            NotificationCenter.default.removeObserver(observer)
            screensObserver = nil
        }
        fx.clear()
        p.orderOut(nil)
        stage?.orderOut(nil)
        stage = nil
        Log.write("minesweeper closed")
        onChanged?()
    }

    /// Lays out a board for a level, around where the last one was.
    private func deal(_ level: MinesLevel, on screen: NSScreen? = nil) {
        guard let p = panel, let screen = screen ?? p.screen ?? NSScreen.main else {
            return
        }
        (p.contentView as? MinesBoard)?.stop()
        Preferences.minesLevel = level
        let room = screen.visibleFrame.insetBy(dx: 20, dy: 20)
        let board = MinesBoard(level: level, room: room.size)
        let middle = p.frame.isEmpty ? CGPoint(x: room.midX, y: room.midY) : CGPoint(x: p.frame.midX, y: p.frame.midY)
        let size = board.frame.size
        let origin = CGPoint(x: min(max(middle.x - size.width / 2, room.minX), room.maxX - size.width).rounded(),
                             y: min(max(middle.y - size.height / 2, room.minY), room.maxY - size.height).rounded())
        board.onLevel = { [weak self] in self?.deal($0) }
        board.onClose = { [weak self] in self?.close() }
        board.play = { [weak self] in self?.play?($0) }
        board.onWin = { [weak self] in self?.onWin?() }
        board.onBurst = { [weak self] level, word, strength, hold, at in
            self?.burst(level, word, strength, hold, at)
        }
        board.onBoom = { [weak self] at in
            guard let self = self, let frame = self.panel?.frame else {
                return
            }
            self.onBoom?(CGPoint(x: frame.minX + at.x, y: frame.minY + at.y))
        }
        p.contentView = board
        p.setFrame(CGRect(origin: origin, size: size), display: true)
        p.makeFirstResponder(board)
    }

    private func burst(_ level: Int, _ word: String?, _ strength: CGFloat, _ hold: Int, _ at: CGPoint) {
        guard let p = panel, let s = stage else {
            return
        }
        // The board may have been dragged to another display.
        if let screen = p.screen, screen.frame != s.frame {
            s.setFrame(screen.frame, display: false)
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fx.fire(.hit(level: calm ? min(3, level) : level), at: CGPoint(x: p.frame.minX + at.x - s.frame.minX, y: p.frame.minY + at.y - s.frame.minY),
                in: CGRect(origin: .zero, size: s.frame.size), strength: strength, word: word, hold: hold)
    }

    private func key(_ event: NSEvent) {
        switch event.keyCode {
        case 53: close()
        case 49, 36: (panel?.contentView as? MinesBoard)?.restart()
        default:
            let levels = MinesLevel.allCases
            if let n = event.characters.flatMap(Int.init), levels.indices.contains(n - 1) {
                deal(levels[n - 1])
            }
        }
    }
}

/// The board: a header to drag it by, and the field.
final class MinesBoard: NSView {
    private enum Look: Hashable {
        case hidden(dark: Bool), pressed, open(Int), flag(dark: Bool), wrongFlag, mine, hit
    }

    private let level: MinesLevel
    private(set) var field: Minefield
    private let cell: CGFloat
    private let grid: CGRect
    private var tiles: [CALayer] = []
    private var images: [Look: CGImage] = [:]
    private let glow = CAShapeLayer()
    private let face = CALayer(), flagsText = CATextLayer(), timeText = CATextLayer(), bestText = CATextLayer()
    private var levelButtons: [(MinesLevel, CGRect)] = []
    private var faceRect = CGRect.zero, closeRect = CGRect.zero
    private var faces: [PetDrawing.Portrait: CGImage] = [:]
    private var timer: Timer?
    private var seconds = 0
    private var pressed: Int?
    private var flagged = false
    private var holdTimer: Timer?
    /// Goes up with each new game, so what's still rippling from the last one doesn't hit this one.
    private var game = 0

    var play: ((TapSoundChoice) -> Void)?
    var onLevel: ((MinesLevel) -> Void)?
    var onClose: (() -> Void)?
    var onWin: (() -> Void)?
    var onBoom: ((CGPoint) -> Void)?
    var onBurst: ((Int, String?, CGFloat, Int, CGPoint) -> Void)?

    static let numbers = [0x0A7FE0, 0x0E9B45, 0xF0243C, 0x5B1FCF, 0xD14400, 0x00838C, 0x120E1C, 0x8A2E6B].map { Ink.hex(UInt32($0)) }
    private static let paper = Ink.hex(0xFFF8E7)
    private static let header: CGFloat = 78, edge: CGFloat = 16

    init(level: MinesLevel, room: CGSize) {
        self.level = level
        field = Minefield(level)
        let e = MinesBoard.edge, h = MinesBoard.header
        cell = max(18, min(level == .easy ? 44 : 34, (room.width - 2 * e) / CGFloat(level.columns), (room.height - 2 * e - h) / CGFloat(level.rows))).rounded(.down)
        let width = max(cell * CGFloat(level.columns), 396), height = cell * CGFloat(level.rows)
        grid = CGRect(x: e + (width - cell * CGFloat(level.columns)) / 2, y: e, width: cell * CGFloat(level.columns), height: height)
        super.init(frame: CGRect(x: 0, y: 0, width: width + 2 * e, height: height + 2 * e + h))
        layer = CALayer()
        wantsLayer = true
        for mood in PetDrawing.Portrait.allCases {
            faces[mood] = PetDrawing(size: 1.1).portrait(mood)
        }
        setUp()
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func stop() {
        game += 1
        timer?.invalidate()
        timer = nil
        holdTimer?.invalidate()
    }

    func restart() {
        stop()
        field = Minefield(level)
        seconds = 0
        pressed = nil
        quietly {
            for i in tiles.indices {
                tiles[i].removeAllAnimations()
                tiles[i].contents = image(look(i))
            }
        }
        refresh()
    }

    private func quietly(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }

    // MARK: Playing

    private func look(_ i: Int) -> Look {
        let c = field.cells[i], dark = (i % field.columns + i / field.columns) % 2 == 0
        if field.state == .lost {
            if i == field.hit {
                return .hit
            }
            if c.mine, !c.flagged {
                return .mine
            }
            if c.flagged, !c.mine {
                return .wrongFlag
            }
        }
        return c.open ? .open(c.near) : c.flagged ? .flag(dark: dark) : .hidden(dark: dark)
    }

    func centre(_ i: Int) -> CGPoint {
        CGPoint(x: grid.minX + (CGFloat(i % field.columns) + 0.5) * cell, y: grid.maxY - (CGFloat(i / field.columns) + 0.5) * cell)
    }

    private func index(at p: CGPoint) -> Int? {
        guard grid.contains(p) else {
            return nil
        }
        let x = min(field.columns - 1, Int((p.x - grid.minX) / cell)), y = min(field.rows - 1, Int((grid.maxY - p.y) / cell))
        return y * field.columns + x
    }

    /// Turns a tile over after `delay`, with a little jump.
    private func show(_ i: Int, after delay: Double) {
        let l = tiles[i], now = game, new = image(look(i))
        let jump = CAKeyframeAnimation(keyPath: "transform.scale")
        jump.values = [1, 1.28, 0.86, 1.06, 1]
        jump.calculationMode = .discrete
        jump.duration = 5 * ComicFX.frameTime
        func turn() {
            guard game == now else {
                return
            }
            quietly { l.contents = new }
            l.add(jump, forKey: "jump")
        }
        delay > 0 ? DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: turn) : turn()
    }

    func open(_ i: Int) {
        let wasReady = field.state == .ready
        let opened = field.cells[i].open ? field.chord(i) : field.open(i)
        guard !opened.isEmpty else {
            return
        }
        if wasReady {
            startClock()
        }
        if field.state == .lost {
            lose()
            return
        }
        for (c, steps) in opened {
            show(c, after: Double(steps) * 0.032)
        }
        play?(opened.count > 1 ? .bubble : .pop)
        if opened.count > 14 {
            onBurst?(3, opened.count > 40 ? "WHOOSH!" : "FWOOP!", 0.8, 0, centre(i))
        } else {
            onBurst?(1, nil, 0.7, 0, centre(i))
        }
        if field.state == .won {
            win(after: Double(opened.map(\.steps).max() ?? 0) * 0.032)
        }
        refresh()
    }

    func flag(_ i: Int) {
        guard field.flag(i) else {
            return
        }
        show(i, after: 0)
        play?(.fwip)
        refresh()
    }

    /// Plays a bit, for a picture: opens what's safe, flags some mines and maybe steps on one.
    func demo(lose: Bool) {
        open(field.cells.count / 2 + field.columns / 2)
        var left = lose ? 12 : 70
        for i in field.cells.indices where left > 0 && !field.cells[i].mine && !field.cells[i].open
            && field.neighbours(of: i).contains(where: { field.cells[$0].open }) {
            open(i)
            left -= 1
        }
        for i in field.cells.indices where field.cells[i].mine && i % 3 != 0 && field.neighbours(of: i).contains(where: { field.cells[$0].open }) {
            flag(i)
        }
        seconds = 42
        if lose, let mine = field.cells.indices.last(where: { field.cells[$0].mine && !field.cells[$0].flagged }) {
            if let wrong = field.cells.indices.first(where: { !field.cells[$0].mine && !field.cells[$0].open }) {
                flag(wrong)
            }
            open(mine)
        }
        refresh()
    }

    private func lose() {
        stopClock()
        guard let hit = field.hit else {
            return
        }
        let at = centre(hit)
        show(hit, after: 0)
        play?(.boom)
        onBurst?(5, "BOOM!", 1.5, 10, at)
        onBoom?(at)
        // The rest go off one after the other, the nearest first.
        let rest = field.cells.indices.filter { $0 != hit && (field.cells[$0].mine != field.cells[$0].flagged) }
            .map { ($0, hypot(centre($0).x - at.x, centre($0).y - at.y)) }.sorted { $0.1 < $1.1 }
        let now = game
        for (n, (i, far)) in rest.enumerated() {
            let delay = 0.25 + Double(far) / 700
            show(i, after: delay)
            if n % max(1, rest.count / 10) == 0, field.cells[i].mine {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self = self, self.game == now else {
                        return
                    }
                    self.onBurst?(2, nil, 0.8, 0, self.centre(i))
                }
            }
        }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation")
            shake.values = (0..<8).map { n in
                let far = CGFloat(8 - n) * 1.1
                return NSValue(size: CGSize(width: .random(in: -far...far), height: .random(in: -far...far)))
            } + [NSValue(size: .zero)]
            shake.calculationMode = .discrete
            shake.duration = 9 * ComicFX.frameTime / 1.5
            layer?.sublayers?.forEach { $0.add(shake, forKey: "shake") }
        }
        refresh()
    }

    private func win(after delay: Double) {
        stopClock()
        let best = Preferences.minesBest(level), record = best == nil || seconds < best!
        if record {
            Preferences.setMinesBest(seconds, level)
        }
        let now = game
        for i in field.cells.indices where field.cells[i].mine {
            show(i, after: delay + Double(i % field.columns) * 0.02)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.15) { [weak self] in
            guard let self = self, self.game == now else {
                return
            }
            self.play?(.bam)
            self.onBurst?(5, record && best != nil ? "NEW RECORD!" : "YOU WIN!", 1.7, 16, CGPoint(x: self.grid.midX, y: self.grid.midY - 30))
            self.onWin?()
        }
        refresh()
    }

    private func startClock() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else {
                return
            }
            self.seconds = min(999, self.seconds + 1)
            self.refresh()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopClock() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func hover(_ i: Int?) {
        quietly {
            guard let i = i, !field.over, !field.cells[i].open else {
                glow.isHidden = true
                return
            }
            glow.isHidden = false
            glow.position = centre(i)
        }
    }

    private func press(_ i: Int?) {
        let old = pressed
        pressed = i
        quietly {
            if let old = old, !field.cells[old].open {
                tiles[old].contents = image(look(old))
            }
            if let i = i, !field.over, !field.cells[i].open, !field.cells[i].flagged {
                tiles[i].contents = image(.pressed)
            }
        }
        refresh()
    }

    override func mouseMoved(with event: NSEvent) {
        hover(index(at: point(event)))
    }

    override func mouseExited(with event: NSEvent) {
        hover(nil)
    }

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        if closeRect.contains(p) {
            onClose?()
        } else if faceRect.contains(p) {
            play?(.squeak)
            restart()
        } else if let (choice, _) = levelButtons.first(where: { $0.1.contains(p) }) {
            play?(.pop)
            choice == level ? restart() : onLevel?(choice)
        } else if let i = index(at: p) {
            if event.modifierFlags.contains(.control) {
                flag(i)
                return
            }
            press(i)
            flagged = false
            // Holding a tile flags it, for a trackpad.
            let t = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
                guard let self = self, self.pressed == i, !self.field.cells[i].open else {
                    return
                }
                self.press(nil)
                self.flagged = true
                self.flag(i)
            }
            RunLoop.main.add(t, forMode: .common)
            holdTimer = t
        } else if p.y > grid.maxY {
            window?.performDrag(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !flagged, pressed != nil else {
            return
        }
        let i = index(at: point(event))
        if i != pressed {
            holdTimer?.invalidate()
            press(i)
        }
        hover(i)
    }

    override func mouseUp(with event: NSEvent) {
        holdTimer?.invalidate()
        let i = pressed
        press(nil)
        if let i = i, !flagged, index(at: point(event)) == i {
            open(i)
        }
        hover(index(at: point(event)))
    }

    override func rightMouseDown(with event: NSEvent) {
        if let i = index(at: point(event)) {
            field.cells[i].open ? open(i) : flag(i)
            hover(i)
        }
    }

    // MARK: Looks

    private func text(_ l: CATextLayer, size: CGFloat, _ color: CGColor, _ rect: CGRect, _ align: CATextLayerAlignmentMode) {
        l.font = NSFont(name: "Impact", size: size) ?? NSFont.boldSystemFont(ofSize: size)
        l.fontSize = size
        l.foregroundColor = color
        l.alignmentMode = align
        l.contentsScale = 2
        l.frame = rect
        layer?.addSublayer(l)
    }

    private func setUp() {
        let back = CALayer()
        back.frame = bounds
        back.contentsScale = 2
        back.contents = background()
        layer?.addSublayer(back)
        for i in field.cells.indices {
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: cell, height: cell)
            l.position = centre(i)
            l.contentsScale = 2
            l.contents = image(look(i))
            layer?.addSublayer(l)
            tiles.append(l)
        }
        let g = cell / 2 - 1.5
        glow.path = CGPath(roundedRect: CGRect(x: -g, y: -g, width: 2 * g, height: 2 * g), cornerWidth: 5, cornerHeight: 5, transform: nil)
        glow.fillColor = ComicBurst.white.copy(alpha: 0.22)
        glow.strokeColor = ComicBurst.palettes[0].fill
        glow.lineWidth = 2.5
        glow.isHidden = true
        layer?.addSublayer(glow)

        let top = grid.maxY + MinesBoard.header / 2 + 1
        faceRect = CGRect(x: bounds.midX - 34, y: top - 32, width: 68, height: 62)
        face.frame = CGRect(x: bounds.midX - 36, y: top - 36, width: 72, height: 72)
        face.contentsGravity = .resizeAspect
        face.contentsScale = 2
        layer?.addSublayer(face)
        text(flagsText, size: 26, ComicBurst.palettes[0].fill, CGRect(x: bounds.midX - 128, y: top - 2, width: 80, height: 32), .right)
        text(timeText, size: 26, ComicBurst.palettes[0].fill, CGRect(x: bounds.midX + 48, y: top - 2, width: 80, height: 32), .left)
        text(bestText, size: 12, ComicBurst.white, CGRect(x: bounds.midX + 49, y: top - 22, width: 100, height: 16), .left)
        refresh()
    }

    private func refresh() {
        let mood: PetDrawing.Portrait = field.state == .won ? .proud : field.state == .lost ? .dizzy : pressed != nil ? .scared : .awake
        let best = Preferences.minesBest(level)
        quietly {
            face.contents = faces[mood]
            flagsText.string = "\(field.mines - (field.state == .won ? field.mines : field.flags))"
            timeText.string = String(format: "%03d", seconds)
            bestText.string = best.map { "BEST \($0)" } ?? "NO BEST YET"
        }
    }

    private func background() -> CGImage {
        let ctx = CGContext.rgba(width: Int(bounds.width * 2), height: Int(bounds.height * 2))!
        ctx.scaleBy(x: 2, y: 2)
        func card(_ inset: CGFloat, dx: CGFloat = 0) -> CGPath {
            CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset).offsetBy(dx: dx, dy: 0), cornerWidth: 14, cornerHeight: 14, transform: nil)
        }
        for (dx, color) in [(-3, ComicBurst.cyan), (3, ComicBurst.magenta), (0, ComicBurst.white)] as [(CGFloat, CGColor)] {
            ctx.addPath(card(4, dx: dx))
            ctx.setFillColor(color)
            ctx.fillPath()
        }
        let inside = card(7)
        ctx.saveGState()
        ctx.addPath(inside)
        ctx.clip()
        ctx.setFillColor(Ink.hex(0x2B1463))
        ctx.fill(bounds)
        // Halftone that fades down from the top.
        ctx.setFillColor(Ink.hex(0xFF1F8F))
        var row = 0
        var y = bounds.maxY
        while y > 0 {
            let r = 4.6 * max(0, 1 - (bounds.maxY - y) / (MinesBoard.header * 1.35))
            var x = row % 2 == 0 ? CGFloat(0) : 5
            while x < bounds.maxX, r > 0.3 {
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                x += 10
            }
            y -= 8.66
            row += 1
        }
        ctx.restoreGState()
        ctx.addPath(inside)
        ctx.setStrokeColor(ComicBurst.ink)
        ctx.setLineWidth(3)
        ctx.strokePath()

        let top = grid.maxY + MinesBoard.header / 2 + 1
        func plate(_ r: CGRect, _ color: CGColor) {
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil))
            ctx.setFillColor(color)
            ctx.setStrokeColor(ComicBurst.white)
            ctx.setLineWidth(2)
            ctx.drawPath(using: .fillStroke)
        }
        plate(CGRect(x: bounds.midX - 136, y: top - 24, width: 98, height: 54), ComicBurst.ink)
        plate(CGRect(x: bounds.midX + 38, y: top - 24, width: 98, height: 54), ComicBurst.ink)
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX - 112, y: top + 15)
        drawFlag(ctx, 19)
        ctx.restoreGState()
        label("MINES", 12, ComicBurst.white, CGPoint(x: bounds.midX - 87, y: top - 14), ctx)

        // Levels on the left, the way out on the right.
        for (n, choice) in MinesLevel.allCases.enumerated() {
            let r = CGRect(x: 18, y: top + 12 - CGFloat(n) * 20, width: 54, height: 18)
            plate(r, choice == level ? ComicBurst.palettes[0].fill : ComicBurst.ink)
            label(choice.title, 11.5, choice == level ? ComicBurst.ink : ComicBurst.white, CGPoint(x: r.midX, y: r.midY), ctx)
            levelButtons.append((choice, r.insetBy(dx: -3, dy: -1)))
        }
        let shut = CGRect(x: bounds.maxX - 46, y: top - 2, width: 28, height: 28)
        closeRect = shut.insetBy(dx: -5, dy: -5)
        plate(shut, ComicBurst.palettes[1].fill)
        ctx.setStrokeColor(ComicBurst.white)
        ctx.setLineWidth(4)
        ctx.setLineCap(.round)
        for d in [-1, 1] as [CGFloat] {
            ctx.move(to: CGPoint(x: shut.midX - 5.5, y: shut.midY - 5.5 * d))
            ctx.addLine(to: CGPoint(x: shut.midX + 5.5, y: shut.midY + 5.5 * d))
        }
        ctx.strokePath()

        ctx.addPath(CGPath(roundedRect: grid.insetBy(dx: -3, dy: -3), cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.setFillColor(ComicBurst.ink)
        ctx.fillPath()
        return ctx.makeImage()!
    }

    private func label(_ s: String, _ size: CGFloat, _ color: CGColor, _ at: CGPoint, _ ctx: CGContext) {
        let font = NSFont(name: "Impact", size: size) ?? NSFont.boldSystemFont(ofSize: size)
        let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color) ?? .white])
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        t.draw(at: CGPoint(x: at.x - t.size().width / 2, y: at.y - t.size().height / 2))
        NSGraphicsContext.current = before
    }

    private func drawFlag(_ ctx: CGContext, _ s: CGFloat) {
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let pole = CGMutablePath(), cloth = CGMutablePath()
        pole.move(to: CGPoint(x: -s * 0.24, y: -s * 0.46))
        pole.addLine(to: CGPoint(x: -s * 0.24, y: s * 0.46))
        cloth.addLines(between: [CGPoint(x: -s * 0.24, y: s * 0.46), CGPoint(x: s * 0.44, y: s * 0.2), CGPoint(x: -s * 0.24, y: -s * 0.06)])
        cloth.closeSubpath()
        for (color, width) in [(ComicBurst.white, s * 0.36), (ComicBurst.ink, s * 0.17)] as [(CGColor, CGFloat)] {
            ctx.setStrokeColor(color)
            ctx.setLineWidth(width)
            ctx.addPath(pole)
            ctx.strokePath()
            ctx.addPath(cloth)
            ctx.strokePath()
        }
        ctx.addPath(cloth)
        ctx.setFillColor(ComicBurst.palettes[1].fill)
        ctx.fillPath()
    }

    private func drawBomb(_ ctx: CGContext, _ s: CGFloat) {
        let ball = CGRect(x: -s * 0.36, y: -s * 0.42, width: s * 0.72, height: s * 0.72)
        let fuse = CGMutablePath()
        fuse.move(to: CGPoint(x: s * 0.14, y: s * 0.22))
        fuse.addQuadCurve(to: CGPoint(x: s * 0.36, y: s * 0.36), control: CGPoint(x: s * 0.18, y: s * 0.42))
        ctx.setLineCap(.round)
        ctx.setStrokeColor(ComicBurst.ink)
        ctx.setLineWidth(s * 0.1)
        ctx.addPath(fuse)
        ctx.strokePath()
        ctx.setFillColor(ComicBurst.ink)
        ctx.fillEllipse(in: ball)
        ctx.setFillColor(ComicBurst.cyan)
        ctx.fillEllipse(in: CGRect(x: s * 0.05, y: -s * 0.3, width: s * 0.12, height: s * 0.12))
        ctx.setFillColor(ComicBurst.white)
        ctx.fillEllipse(in: CGRect(x: -s * 0.2, y: s * 0.0, width: s * 0.17, height: s * 0.17))
        ctx.saveGState()
        ctx.translateBy(x: s * 0.37, y: s * 0.37)
        ctx.addPath(ComicBurst.star(points: 6, outer: s * 0.17, inner: s * 0.07, wobble: 0))
        ctx.setFillColor(ComicBurst.palettes[0].fill)
        ctx.setStrokeColor(ComicBurst.palettes[0].dots)
        ctx.setLineWidth(s * 0.035)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }

    private func image(_ look: Look) -> CGImage {
        if let done = images[look] {
            return done
        }
        let px = Int(cell * 2)
        let ctx = CGContext.rgba(width: px, height: px)!
        ctx.scaleBy(x: 2, y: 2)
        ctx.translateBy(x: cell / 2, y: cell / 2)
        let half = cell / 2 - 1
        func tile(_ color: CGColor, dots: CGColor?, shine: Bool) {
            let shape = CGPath(roundedRect: CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half), cornerWidth: 5, cornerHeight: 5, transform: nil)
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half))
            if let dots = dots {
                ctx.setFillColor(dots)
                let pitch = cell / 10
                for i in -6...6 {
                    for j in -6...6 {
                        let p = CGPoint(x: (CGFloat(i) + CGFloat(abs(j) % 2) / 2) * pitch, y: CGFloat(j) * pitch)
                        let r = pitch * min(0.55, max(0, (p.x - p.y) / (4 * half) + 0.02))
                        ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    }
                }
            }
            if shine {
                ctx.setStrokeColor(ComicBurst.white.copy(alpha: 0.75)!)
                ctx.setLineWidth(cell * 0.07)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: -half * 0.68, y: half * 0.1))
                ctx.addLine(to: CGPoint(x: -half * 0.68, y: half * 0.68))
                ctx.addLine(to: CGPoint(x: half * 0.1, y: half * 0.68))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
        func raised(_ dark: Bool) {
            tile(dark ? Ink.hex(0x7430F5) : Ink.hex(0x8B4DFF), dots: Ink.hex(0x3A12A8), shine: true)
        }
        switch look {
        case .hidden(let dark):
            raised(dark)
        case .flag(let dark):
            raised(dark)
            drawFlag(ctx, cell * 0.62)
        case .pressed:
            tile(Ink.hex(0x4A1FB8), dots: nil, shine: false)
        case .open(let n):
            tile(MinesBoard.paper, dots: nil, shine: false)
            if n > 0 {
                let font = CTFontCreateWithName("Impact" as CFString, cell * 0.66, nil)
                var character = UniChar(48 + n), glyph = CGGlyph()
                CTFontGetGlyphsForCharacters(font, &character, &glyph, 1)
                if let path = CTFontCreatePathForGlyph(font, glyph, nil) {
                    let box = path.boundingBoxOfPath
                    ctx.translateBy(x: -box.midX, y: -box.midY)
                    // Printed slightly out of line, like everything else.
                    for (dx, color) in [(1.3, ComicBurst.magenta.copy(alpha: 0.35)!), (-1.3, ComicBurst.cyan.copy(alpha: 0.5)!), (0, MinesBoard.numbers[n - 1])] as [(CGFloat, CGColor)] {
                        ctx.saveGState()
                        ctx.translateBy(x: dx, y: 0)
                        ctx.addPath(path)
                        ctx.setFillColor(color)
                        ctx.fillPath()
                        ctx.restoreGState()
                    }
                }
            }
        case .wrongFlag:
            tile(Ink.hex(0xB9A9D9), dots: nil, shine: false)
            drawFlag(ctx, cell * 0.56)
            ctx.setStrokeColor(ComicBurst.ink)
            ctx.setLineWidth(cell * 0.1)
            for d in [-1, 1] as [CGFloat] {
                ctx.move(to: CGPoint(x: -half * 0.7, y: -half * 0.7 * d))
                ctx.addLine(to: CGPoint(x: half * 0.7, y: half * 0.7 * d))
            }
            ctx.strokePath()
        case .mine:
            tile(ComicBurst.palettes[0].fill, dots: ComicBurst.palettes[0].dots, shine: false)
            drawBomb(ctx, cell * 0.84)
        case .hit:
            tile(ComicBurst.palettes[1].fill, dots: ComicBurst.palettes[1].dots, shine: false)
            ctx.addPath(ComicBurst.star(points: 9, outer: half * 0.98, inner: half * 0.62, wobble: 0))
            ctx.setFillColor(ComicBurst.palettes[0].fill)
            ctx.setStrokeColor(ComicBurst.ink)
            ctx.setLineWidth(1.6)
            ctx.drawPath(using: .fillStroke)
            drawBomb(ctx, cell * 0.66)
        }
        let done = ctx.makeImage()!
        images[look] = done
        return done
    }
}
