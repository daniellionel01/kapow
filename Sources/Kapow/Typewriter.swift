import AppKit
import Carbon.HIToolbox

/// A typewriter in every app: a carriage rides under the line you're typing on, each key strikes its letter in
/// with comic ink, and Return rings the bell and throws the carriage back. It's all drawn on top, so the app's own
/// text is never touched, and nothing you type is kept.
final class Typewriter {
    enum Stroke: Equatable {
        case letter(String), space, back, ret, move
    }

    var play: ((TapSoundChoice) -> Void)?
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var leave: Any?
    private let queue = DispatchQueue(label: "Kapow typewriter caret", qos: .userInteractive)
    /// Keys waiting for the caret to be looked up, and whether their sound has played.
    private var pending: [(stroke: Stroke, sounded: Bool)] = []
    private var inFlight = 0
    private var stage: TypewriterStage?
    private var lastKeySound = 0.0
    private var lastFound: Bool?
    private var lastElement: AXUIElement?

    var isOn: Bool { monitor != nil }

    func setOn(_ on: Bool) {
        guard on != isOn else {
            return
        }
        if on {
            // Password fields turn on secure input, and then no keys come here at all.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] in self?.keyDown($0) }
            activation = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                self?.wake(app.processIdentifier)
                self?.stage?.lost()
            }
            // A click or a scroll moves the text or the cursor away from where the carriage is.
            leave = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] _ in
                self?.stage?.lost()
            }
            NSWorkspace.shared.frontmostApplication.map { wake($0.processIdentifier) }
            Log.write("typewriter on, key monitor \(monitor == nil ? "refused" : "installed"), trusted=\(AXIsProcessTrusted())")
        } else if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
            activation.map(NSWorkspace.shared.notificationCenter.removeObserver)
            activation = nil
            leave.map(NSEvent.removeMonitor)
            leave = nil
            pending = []
            stage?.close()
            stage = nil
        }
    }

    private func wake(_ pid: pid_t) {
        guard pid != getpid() else {
            return
        }
        queue.async {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            Caret.wake(app, pid)
        }
    }

    private func keyDown(_ event: NSEvent) {
        guard let stroke = Typewriter.stroke(for: event) else {
            return
        }
        // While the carriage is out you're typing in text, so the key sounds at once. Otherwise it waits to find
        // out, so keys in games and players stay quiet.
        let live = stage?.isShowing == true
        if live {
            sound(stroke, isRepeat: event.isARepeat)
        }
        pending.append((stroke, live))
        lookUp()
    }

    private static func stroke(for event: NSEvent) -> Stroke? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.intersection([.command, .control]).isEmpty else {
            return nil
        }
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: return .ret
        case kVK_Delete, kVK_ForwardDelete: return .back
        case kVK_Space, kVK_Tab: return .space
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown:
            return .move
        case kVK_Escape: return nil
        default:
            // Function keys come as characters in the private use area.
            guard let chars = event.characters, let first = chars.unicodeScalars.first,
                  !CharacterSet.controlCharacters.contains(first), !(0xF700...0xF8FF).contains(first.value) else {
                return nil
            }
            return .letter(chars)
        }
    }

    private func sound(_ stroke: Stroke, isRepeat: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        switch stroke {
        case .letter:
            guard !isRepeat || now - lastKeySound > 0.09 else {
                return
            }
            lastKeySound = now
            play?(.typewriter)
        case .space: play?(.thock)
        case .back: play?(.clack)
        case .ret:
            play?(.ding)
            play?(.carriage)
        case .move: break
        }
    }

    /// One lookup at a time. It waits a moment, so the app has taken the key and moved its cursor.
    private func lookUp() {
        guard inFlight == 0, !pending.isEmpty else {
            return
        }
        inFlight = pending.count
        let screens = NSScreen.screens.map { TypewriterStage.topLeft($0.frame) }
        // The system-wide element often can't say which app has the focus, but the workspace always can.
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? getpid()
        queue.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            let caret = Caret.find(in: pid, skipping: getpid(), screens: screens)
            DispatchQueue.main.async { self?.land(caret) }
        }
    }

    private func land(_ caret: Caret?) {
        let strokes = Array(pending.prefix(inFlight))
        pending.removeFirst(min(inFlight, pending.count))
        inFlight = 0
        guard isOn else {
            return
        }
        // Logged when it goes from finding the cursor to not, or back, and for each new field.
        let found = caret != nil
        let newField = caret.map { c in lastElement.map { !CFEqual($0, c.element) } ?? true } ?? false
        lastElement = caret?.element ?? lastElement
        if found != lastFound || newField {
            Log.write("typewriter: \(Caret.lastLookup)")
            lastFound = found
        }
        if let caret = caret, !strokes.isEmpty {
            if let last = strokes.last, !last.sounded {
                sound(last.stroke, isRepeat: false)
            }
            let stage = self.stage ?? TypewriterStage()
            self.stage = stage
            stage.show(strokes.map(\.stroke), at: caret)
        } else if caret == nil {
            stage?.lost()
        }
        lookUp()
    }
}

/// The look of one universe. The carriage drops into another one now and then at the end of a line.
enum TypeUniverse: CaseIterable {
    case home, noir, punk, pixel

    var caption: String {
        switch self {
        case .home: return "BACK HOME"
        case .noir: return "UNIVERSE: NOIR"
        case .punk: return "UNIVERSE: PUNK"
        case .pixel: return "UNIVERSE: 8-BIT"
        }
    }

    var ink: CGColor { self == .noir ? Ink.hex(0x000000) : ComicBurst.ink }
    var rail: CGColor {
        switch self {
        case .home, .pixel: return Ink.hex(0x46506A)
        case .noir: return Ink.hex(0x3A3A3A)
        case .punk: return Ink.hex(0x111111)
        }
    }
    var head: CGColor {
        switch self {
        case .home, .pixel: return Ink.hex(0xF0233C)
        case .noir: return Ink.hex(0xE6E6E6)
        case .punk: return Ink.hex(0xFF4FA3)
        }
    }
    var dots: CGColor {
        switch self {
        case .home, .pixel: return Ink.hex(0x7A0B26)
        case .noir: return Ink.hex(0x5A5A5A)
        case .punk: return Ink.hex(0x7CFF3A)
        }
    }
    /// The two misprinted copies behind everything. Noir has only a grey shadow.
    var ghosts: (CGColor, CGColor?) {
        switch self {
        case .home, .pixel: return (ComicBurst.cyan, ComicBurst.magenta)
        case .noir: return (Ink.hex(0x7A7A7A), nil)
        case .punk: return (Ink.hex(0x7CFF3A), Ink.hex(0xFFE11A))
        }
    }
    var letter: CGColor {
        switch self {
        case .home, .pixel: return ComicBurst.ink
        case .noir: return Ink.hex(0x000000)
        case .punk: return [Ink.hex(0xFF4FA3), Ink.hex(0x7CFF3A), Ink.hex(0xFFE11A), Ink.hex(0x19D3F3)].randomElement()!
        }
    }
    var burst: (fill: CGColor, dots: CGColor) {
        switch self {
        case .home, .pixel: return (Ink.hex(0xFFE11A), Ink.hex(0xFF5A1F))
        case .noir: return (Ink.hex(0xFFFFFF), Ink.hex(0x8A8A8A))
        case .punk: return (Ink.hex(0x7CFF3A), Ink.hex(0xFF4FA3))
        }
    }
    var accent: CGColor {
        switch self {
        case .home, .pixel: return Ink.hex(0xF0233C)
        case .noir: return Ink.hex(0xFFFFFF)
        case .punk: return Ink.hex(0xFF4FA3)
        }
    }

    /// Big, blocky pixels for the 8-bit universe.
    func dress(_ layer: CALayer) {
        layer.shouldRasterize = self == .pixel
        layer.rasterizationScale = 0.3
        layer.magnificationFilter = self == .pixel ? .nearest : .linear
    }
}

private protocol TypeEffect: AnyObject {
    var layer: CALayer { get }
    /// Draws the next frame. False once it's over.
    func advance() -> Bool
}

/// Draws the carriage and the strikes. Everything moves a drawing at a time, twelve a second, like an animated
/// comic shot on twos.
final class TypewriterStage {
    private static let fps = 12.0
    private static let idleSeconds = 4.0

    private var window: StageWindow?
    private var screen = CGRect.zero
    private let root = CALayer()
    private let carriage = Carriage()
    private var effects: [TypeEffect] = []
    private var timer: Timer?
    private var lastActivity = 0.0
    private var fade = 0
    private var boil = false
    private var universe = TypeUniverse.home
    private var caret: CGRect?
    private var element: AXUIElement?

    var isShowing: Bool { carriage.visible && fade == 0 }

    /// A rectangle in Cocoa's global coordinates (origin at the bottom left of the main screen) in Accessibility's
    /// (origin at the top left), and back: the same flip both ways.
    static func topLeft(_ r: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
    }

    func show(_ strokes: [Typewriter.Stroke], at found: Caret) {
        let global = TypewriterStage.topLeft(found.rect)
        let middle = CGPoint(x: global.midX, y: global.midY)
        guard let frame = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(middle) })?.frame else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(on: frame)
        let c = local(global)
        let h = max(8, c.height)
        let s = min(2.4, max(0.75, h / 18))
        let field = local(TypewriterStage.topLeft(found.field))
        let sameField = element.map { CFEqual($0, found.element) } ?? false
        let old = sameField ? caret : nil
        caret = c
        element = found.element

        if strokes.contains(.ret) {
            if let o = old {
                add(Ding(at: CGPoint(x: o.maxX + 30 * s, y: o.midY + 16 * s), s: s, universe: universe))
            }
            maybeJump(s: s)
        }
        let letters: [String] = strokes.compactMap {
            if case let .letter(text) = $0 {
                return text
            }
            return nil
        }
        let glyph = found.previous.map { local(TypewriterStage.topLeft($0)) }
            ?? CGRect(x: c.minX - 0.55 * h, y: c.minY, width: 0.55 * h, height: h)
        for (i, text) in letters.enumerated() {
            let back = CGFloat(letters.count - 1 - i)
            add(LetterStrike(text, in: glyph.offsetBy(dx: -back * glyph.width, dy: 0), s: s, universe: universe))
        }
        if strokes.contains(.back) {
            add(XOut(in: CGRect(x: c.minX, y: c.minY, width: 0.55 * h, height: h), s: s, universe: universe))
        }
        carriage.aim(caret: c, field: field, bounds: CGRect(origin: .zero, size: screen.size), s: s,
                     universe: universe, fresh: !sameField)
        carriage.layer.opacity = 1
        fade = 0
        lastActivity = ProcessInfo.processInfo.systemUptime
        CATransaction.commit()
        window?.orderFrontRegardless()
        run()
    }

    /// The focus isn't in text any more, so the carriage goes.
    func lost() {
        lastActivity = 0
        caret = nil
        element = nil
    }

    func close() {
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window = nil
    }

    /// At the end of a line, now and then, the carriage drops into another universe for a line or two.
    private func maybeJump(s: CGFloat) {
        guard Preferences.universeGlitch else {
            if universe != .home {
                switchTo(.home, s: s)
            }
            return
        }
        let next: TypeUniverse
        if universe != .home {
            next = Bool.random() ? .home : universe
        } else {
            next = Int.random(in: 0..<6) == 0 ? [.noir, .punk, .pixel].randomElement()! : .home
        }
        if next != universe {
            switchTo(next, s: s)
        }
    }

    private func switchTo(_ next: TypeUniverse, s: CGFloat) {
        universe = next
        if let c = caret {
            let y = min(c.maxY + 30 * s, screen.height - 60 * s)
            add(Caption(next.caption, at: CGPoint(x: max(8 * s, c.minX - 40 * s), y: y), s: s, scale: window?.backingScaleFactor ?? 2))
        }
    }

    private func add(_ effect: TypeEffect) {
        root.addSublayer(effect.layer)
        _ = effect.advance()
        effects.append(effect)
    }

    private func place(on frame: CGRect) {
        if window == nil {
            let w = StageWindow(frame: frame, depth: 2)
            let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
            view.wantsLayer = true
            view.layer?.addSublayer(root)
            root.addSublayer(carriage.layer)
            w.contentView = view
            window = w
            screen = frame
        }
        guard frame != screen else {
            return
        }
        screen = frame
        window?.setFrame(frame, display: false)
        effects.forEach { $0.layer.removeFromSuperlayer() }
        effects = []
        carriage.hide()
        caret = nil
    }

    private func local(_ global: CGRect) -> CGRect {
        global.offsetBy(dx: -screen.minX, dy: -screen.minY)
    }

    private func run() {
        guard timer == nil else {
            return
        }
        let t = Timer(timeInterval: 1 / TypewriterStage.fps, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effects = effects.filter { e in
            let alive = e.advance()
            if !alive {
                e.layer.removeFromSuperlayer()
            }
            return alive
        }
        boil.toggle()
        carriage.step(boil: boil)
        if carriage.visible, ProcessInfo.processInfo.systemUptime - lastActivity > TypewriterStage.idleSeconds {
            fade += 1
            carriage.layer.opacity = [0.66, 0.33, 0][min(fade - 1, 2)]
            if fade >= 3 {
                carriage.hide()
            }
        }
        CATransaction.commit()
        if effects.isEmpty && !carriage.visible {
            timer?.invalidate()
            timer = nil
            window?.orderOut(nil)
        }
    }
}

// MARK: Drawing

private func shape(_ fill: CGColor? = nil, stroke: CGColor? = nil, width: CGFloat = 0) -> CAShapeLayer {
    let l = CAShapeLayer()
    l.fillColor = fill
    l.strokeColor = stroke
    l.lineWidth = width
    l.lineJoin = .round
    l.lineCap = .round
    return l
}

/// Halftone dots on a slanted grid inside `box`. `size` gives a dot's radius as a share of the pitch.
private func halftone(in box: CGPath, pitch: CGFloat, size: (CGPoint) -> CGFloat) -> CGPath {
    let path = CGMutablePath()
    let b = box.boundingBoxOfPath
    let c = cos(CGFloat.pi / 9), s = sin(CGFloat.pi / 9)
    let n = Int((max(b.width, b.height) / pitch).rounded(.up)) + 1
    for i in -n...n {
        for j in -n...n {
            let x = CGFloat(i) * pitch, y = CGFloat(j) * pitch
            let p = CGPoint(x: b.midX + x * c - y * s, y: b.midY + x * s + y * c)
            let r = size(p) * pitch
            guard r > 0.3, box.contains(p) else {
                continue
            }
            path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }
    }
    return path
}

/// The rail under the line and the carriage head that rides it, pointing up at the cursor.
private final class Carriage {
    let layer = CALayer()
    private let railA = shape(), railB = shape(), rail = shape(), grooves = shape()
    private let head = CALayer()
    private let headA = shape(), headB = shape(), body = shape(), dots = shape(), details = shape(), guide = shape()
    private let speed = shape()
    private(set) var visible = false
    private var s: CGFloat = 1
    private var line: CGRect?
    private var universe = TypeUniverse.home
    private var shock = 0
    private var speedFrames = 0
    private var speedLines: [(y: CGFloat, from: CGFloat, to: CGFloat)] = []

    init() {
        [railA, railB, rail, grooves, speed].forEach(layer.addSublayer)
        [headA, headB, body, dots, details, guide].forEach(head.addSublayer)
        layer.addSublayer(head)
        layer.isHidden = true
    }

    func hide() {
        visible = false
        layer.isHidden = true
        line = nil
    }

    func aim(caret c: CGRect, field: CGRect, bounds: CGRect, s: CGFloat, universe: TypeUniverse, fresh: Bool) {
        let y = max(6 * s, c.minY - 8 * s)
        var minX = field.minX + 6 * s, maxX = field.maxX - 6 * s
        if maxX - minX < 8 * c.height || c.minX < minX - c.height || c.minX > maxX + c.height {
            minX = c.minX - 12 * c.height
            maxX = c.minX + 12 * c.height
        }
        minX = max(bounds.minX + 6 * s, minX)
        maxX = min(bounds.maxX - 6 * s, maxX)
        let newLine = CGRect(x: minX, y: y, width: maxX - minX, height: 0)
        let restyle = universe != self.universe || s != self.s
        let oldX = head.position.x
        let moved = line == nil || fresh || restyle || abs((line?.minY ?? 0) - y) > 0.5
            || abs((line?.minX ?? 0) - minX) > 0.5 || abs((line?.maxX ?? 0) - maxX) > 0.5
        self.universe = universe
        self.s = s
        if restyle || line == nil {
            drawHead()
        }
        if moved {
            if visible && line != nil && !fresh && abs(c.minX - oldX) > 4 * c.height {
                slide(from: oldX, to: c.minX, y: y)
            }
            line = newLine
            drawRail()
            shock = restyle || !visible || fresh ? 3 : 1
        } else if abs(c.minX - oldX) > 4 * c.height {
            slide(from: oldX, to: c.minX, y: y)
        }
        head.position = CGPoint(x: min(max(c.minX, minX), maxX), y: y)
        universe.dress(layer)
        visible = true
        layer.isHidden = false
        step(boil: false)
    }

    /// Speed lines behind the head when it's thrown along the rail.
    private func slide(from: CGFloat, to: CGFloat, y: CGFloat) {
        let dir: CGFloat = from > to ? 1 : -1
        speedLines = [(-3.5, 0.9), (0, 1), (3.5, 0.7)].map { dy, k in
            (y: y + dy * s, from: to + dir * 18 * s, to: to + dir * (18 * s + abs(from - to) * k))
        }
        speedFrames = 3
    }

    private func drawRail() {
        guard let l = line else {
            return
        }
        let t = 4.4 * s
        let path = CGMutablePath()
        path.addRoundedRect(in: CGRect(x: l.minX, y: l.minY - t / 2, width: l.width, height: t), cornerWidth: t / 2, cornerHeight: t / 2)
        let groove = CGMutablePath()
        // A shine along the top, so the rail shows on dark pages too.
        groove.move(to: CGPoint(x: l.minX + 5 * s, y: l.minY + t * 0.16))
        groove.addLine(to: CGPoint(x: l.maxX - 5 * s, y: l.minY + t * 0.16))
        for x in [l.minX, l.maxX] {
            path.addRoundedRect(in: CGRect(x: x - 3 * s, y: l.minY - 5.5 * s, width: 6 * s, height: 11 * s),
                                cornerWidth: 1.4 * s, cornerHeight: 1.4 * s)
            for dx in [-1.2, 1.2] as [CGFloat] {
                groove.move(to: CGPoint(x: x + dx * s, y: l.minY - 3.5 * s))
                groove.addLine(to: CGPoint(x: x + dx * s, y: l.minY + 3.5 * s))
            }
        }
        let (a, b) = universe.ghosts
        railA.path = path
        railA.fillColor = a
        railB.path = path
        railB.fillColor = b
        railB.isHidden = b == nil
        rail.path = path
        rail.fillColor = universe.rail
        rail.strokeColor = universe.ink
        rail.lineWidth = 1.2 * s
        grooves.path = groove
        grooves.strokeColor = Ink.hex(0xC3CADA)
        grooves.lineWidth = 0.8 * s
        speed.strokeColor = universe.ink
        speed.lineWidth = 1.1 * s
    }

    private func drawHead() {
        let w = 30 * s, h = 11 * s
        let pill = CGPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)
        let (a, b) = universe.ghosts
        headA.path = pill
        headA.fillColor = a
        headB.path = pill
        headB.fillColor = b
        headB.isHidden = b == nil
        body.path = pill
        body.fillColor = universe.head
        body.strokeColor = universe.ink
        body.lineWidth = 1.4 * s
        let clip = CGRect(x: -w / 2, y: -h / 2, width: w, height: h * 0.55)
        dots.path = halftone(in: pill, pitch: 2.4 * s) { p in clip.contains(p) ? 0.18 + 0.22 * (1 - (p.y - clip.minY) / clip.height) : 0 }
        dots.fillColor = universe.dots

        let d = CGMutablePath()
        d.addRoundedRect(in: CGRect(x: -3.5 * s, y: -1.3 * s, width: 7 * s, height: 2.6 * s), cornerWidth: 1.3 * s, cornerHeight: 1.3 * s)
        d.addEllipse(in: CGRect(x: 8 * s, y: -1.1 * s, width: 2.2 * s, height: 2.2 * s))
        for i in 0..<3 {
            d.addRect(CGRect(x: (-11 + CGFloat(i) * 1.8) * s, y: -0.4 * s, width: 0.9 * s, height: 0.8 * s))
        }
        details.path = d
        details.fillColor = universe.ink

        let g = CGMutablePath()
        g.move(to: CGPoint(x: 0, y: h / 2))
        g.addLine(to: CGPoint(x: 0, y: 7.2 * s))
        g.move(to: CGPoint(x: -3 * s, y: 7.2 * s))
        g.addLine(to: CGPoint(x: 3 * s, y: 7.2 * s))
        guide.path = g
        guide.strokeColor = universe.ink
        guide.lineWidth = 1.4 * s
    }

    /// The misprint wobbles a little every other drawing, like a line that's been redrawn, and jumps when the
    /// carriage lands somewhere new.
    func step(boil: Bool) {
        guard visible else {
            return
        }
        let k = 1 + CGFloat(shock) * 1.6
        shock = max(0, shock - 1)
        let j: () -> CGFloat = { boil ? .random(in: -0.4...0.4) * self.s : 0 }
        let a = CGPoint(x: (-1.4 * k) * s + j(), y: (0.9 * k) * s + j())
        let b = CGPoint(x: (1.4 * k) * s + j(), y: (-0.9 * k) * s + j())
        let noir = universe == .noir
        railA.position = noir ? CGPoint(x: 1.6 * s, y: -1.6 * s) : a
        railB.position = b
        headA.position = noir ? CGPoint(x: 1.6 * s, y: -1.6 * s) : a
        headB.position = b

        guard speedFrames > 0 else {
            speed.path = nil
            return
        }
        let shrink = CGFloat(3 - speedFrames) * 0.4
        let p = CGMutablePath()
        for l in speedLines {
            p.move(to: CGPoint(x: l.from, y: l.y))
            p.addLine(to: CGPoint(x: l.to + (l.from - l.to) * shrink, y: l.y))
        }
        speed.path = p
        speedFrames -= 1
    }
}

/// A key's letter slams down onto the page, misprinted, and settles where the app drew it.
private final class LetterStrike: TypeEffect {
    let layer = CALayer()
    private let a = shape(), b = shape(), letter = shape(), ticks = shape(), splat = shape()
    private let s: CGFloat, h: CGFloat
    private let universe: TypeUniverse
    private let rays: [CGFloat]
    private let drops: [(angle: CGFloat, size: CGFloat)]
    private var frame = 0

    init(_ text: String, in glyph: CGRect, s: CGFloat, universe: TypeUniverse) {
        self.s = s
        h = glyph.height
        self.universe = universe
        rays = [0.35, 0.95, 1.55, 2.2, 2.75].map { $0 + .random(in: -0.15...0.15) }
        drops = (0..<5).map { _ in (.random(in: -0.3...(.pi + 0.3)), .random(in: 0.6...1.3)) }
        layer.position = CGPoint(x: glyph.midX, y: glyph.midY)
        let path = LetterStrike.path(text, size: h * 0.78)
        let baseline = h * 0.24 - h / 2
        var t = CGAffineTransform(translationX: -(path?.advance ?? 0) / 2, y: baseline)
        let p = path.flatMap { $0.path.copy(using: &t) }
        let (ga, gb) = universe.ghosts
        a.path = p
        a.fillColor = ga
        b.path = p
        b.fillColor = gb
        b.isHidden = gb == nil
        letter.path = p
        letter.fillColor = universe.letter
        letter.strokeColor = Ink.hex(0xFFFFFF)
        letter.lineWidth = 1.1 * s
        ticks.strokeColor = universe.ink
        ticks.lineWidth = 1.3 * s
        splat.fillColor = universe.ink
        [a, b, letter, ticks, splat].forEach(layer.addSublayer)
        universe.dress(layer)
    }

    private static func path(_ text: String, size: CGFloat) -> (path: CGPath, advance: CGFloat)? {
        let base = CTFontCreateWithName("AmericanTypewriter-Bold" as CFString, size, nil)
        let path = CGMutablePath()
        var x: CGFloat = 0
        for char in text {
            let units = Array(String(char).utf16)
            let font = CTFontCreateForString(base, String(char) as CFString, CFRange(location: 0, length: units.count))
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            guard CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count), var glyph = glyphs.first else {
                continue
            }
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            if let letter = CTFontCreatePathForGlyph(font, glyph, nil) {
                path.addPath(letter, transform: CGAffineTransform(translationX: x, y: 0))
            }
            x += advance.width
        }
        return path.isEmpty ? nil : (path, x)
    }

    func advance() -> Bool {
        defer { frame += 1 }
        let scales: [CGFloat] = [1.75, 1.0, 1.0, 1.0]
        let lift: [CGFloat] = [0.45, 0, 0, 0]
        let spread: [CGFloat] = [4, 2.2, 1, 0]
        guard frame < scales.count else {
            return false
        }
        let k = scales[frame]
        let tilt: CGFloat = universe == .punk ? .random(in: -0.3...0.3) : (frame == 0 ? -0.12 : 0)
        let t = CATransform3DMakeAffineTransform(CGAffineTransform(translationX: 0, y: lift[frame] * h).rotated(by: tilt).scaledBy(x: k, y: k))
        [a, b, letter].forEach { $0.transform = t }
        let g = spread[frame] * s
        a.position = universe == .noir ? CGPoint(x: g * 0.8, y: -g * 0.8) : CGPoint(x: -g, y: g * 0.6)
        b.position = CGPoint(x: g, y: -g * 0.6)
        a.isHidden = frame == 3
        b.isHidden = frame == 3 || universe.ghosts.1 == nil
        letter.opacity = frame == 3 ? 0.35 : 1

        // Impact: ticks fly off the top of the letter and ink spatters out.
        let r = h * [0, 0.62, 0.8, 0.95][frame]
        let len = h * [0, 0.28, 0.2, 0][frame]
        let tp = CGMutablePath()
        if len > 0 {
            for angle in rays {
                tp.move(to: ComicBurst.polar(angle, r))
                tp.addLine(to: ComicBurst.polar(angle, r + len))
            }
        }
        ticks.path = tp
        let sp = CGMutablePath()
        let dr = h * [0, 0.55, 0.85, 1.05][frame]
        let ds = s * [0, 1.4, 1.0, 0.6][frame]
        if ds > 0 {
            for d in drops {
                let c = ComicBurst.polar(d.angle, dr * d.size)
                let size = ds * d.size
                sp.addEllipse(in: CGRect(x: c.x - size, y: c.y - size, width: 2 * size, height: 2 * size))
            }
        }
        splat.path = sp
        return true
    }
}

/// Backspace crosses the letter out, like typing x's over it.
private final class XOut: TypeEffect {
    let layer = CALayer()
    private let under = shape(), over = shape()
    private let box: CGRect
    private var frame = 0

    init(in box: CGRect, s: CGFloat, universe: TypeUniverse) {
        self.box = box.insetBy(dx: 0, dy: box.height * 0.12)
        under.strokeColor = universe.ink
        under.lineWidth = 4 * s
        over.strokeColor = universe.accent
        over.lineWidth = 2.1 * s
        [under, over].forEach(layer.addSublayer)
        universe.dress(layer)
    }

    func advance() -> Bool {
        defer { frame += 1 }
        guard frame < 3 else {
            return false
        }
        let p = CGMutablePath()
        p.move(to: CGPoint(x: box.minX, y: box.maxY))
        p.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        if frame > 0 {
            p.move(to: CGPoint(x: box.minX, y: box.minY))
            p.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        }
        under.path = p
        over.path = p
        layer.opacity = frame == 2 ? 0.5 : 1
        return true
    }
}

/// The bell at the end of the line, as a burst.
private final class Ding: TypeEffect {
    let layer = CALayer()
    private let a = shape(), b = shape(), star = shape(), dots = shape()
    private let wordA = shape(), wordB = shape(), word = shape()
    private let s: CGFloat
    private let noir: Bool
    private var frame = 0

    init(at p: CGPoint, s: CGFloat, universe: TypeUniverse) {
        self.s = s
        noir = universe == .noir
        layer.position = p
        let r = 22 * s
        let starPath = ComicBurst.star(points: 11, outer: r, inner: r * 0.66, wobble: 0.06)
        let (ga, gb) = universe.ghosts
        a.path = starPath
        a.fillColor = ga
        b.path = starPath
        b.fillColor = gb
        b.isHidden = gb == nil
        star.path = starPath
        star.fillColor = universe.burst.fill
        star.strokeColor = universe.ink
        star.lineWidth = 1.6 * s
        dots.path = halftone(in: starPath, pitch: 3.2 * s) { q in 0.34 * min(1, hypot(q.x, q.y) / r) }
        dots.fillColor = universe.burst.dots
        let text = ComicBurst.lettering("DING!", size: 13 * s, maxWidth: r * 1.5)
        for (l, color) in [(wordA, ga), (wordB, gb)] {
            l.path = text
            l.fillColor = color
            l.isHidden = color == nil
        }
        word.path = text
        word.fillColor = Ink.hex(0xFFFFFF)
        word.strokeColor = universe.ink
        word.lineWidth = 1.3 * s
        [a, b, star, dots, wordA, wordB, word].forEach(layer.addSublayer)
        universe.dress(layer)
    }

    func advance() -> Bool {
        defer { frame += 1 }
        let scales: [CGFloat] = [0.55, 1.15, 0.97, 1.0, 1.0, 0.94]
        let spread: [CGFloat] = [6, 3, 1.6, 1.6, 1, 0]
        guard frame < scales.count else {
            return false
        }
        layer.transform = CATransform3DMakeScale(scales[frame], scales[frame], 1)
        let g = spread[frame] * s
        a.position = noir ? CGPoint(x: g, y: -g) : CGPoint(x: -g, y: g * 0.6)
        b.position = CGPoint(x: g, y: -g * 0.6)
        wordA.position = a.position
        wordB.position = b.position
        layer.opacity = frame == scales.count - 1 ? 0.5 : 1
        return true
    }
}

/// A caption box, the way a comic tells you where you are.
private final class Caption: TypeEffect {
    let layer = CALayer()
    private var frame = 0

    init(_ text: String, at p: CGPoint, s: CGFloat, scale: CGFloat) {
        let font = NSFont(name: "Impact", size: 11 * s) ?? .boldSystemFont(ofSize: 11 * s)
        let size = (text as NSString).size(withAttributes: [.font: font])
        let box = CGRect(x: 0, y: 0, width: size.width + 12 * s, height: size.height + 6 * s)
        layer.bounds = box
        layer.anchorPoint = .zero
        layer.position = p
        layer.backgroundColor = Ink.hex(0xFFE11A)
        layer.borderColor = ComicBurst.ink
        layer.borderWidth = 1.5 * s
        layer.shadowColor = ComicBurst.ink
        layer.shadowOpacity = 1
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 2.5 * s, height: -2.5 * s)
        let label = CATextLayer()
        label.string = text
        label.font = font
        label.fontSize = font.pointSize
        label.foregroundColor = ComicBurst.ink
        label.contentsScale = scale
        label.frame = CGRect(x: 6 * s, y: 3 * s, width: size.width, height: size.height)
        layer.addSublayer(label)
    }

    func advance() -> Bool {
        defer { frame += 1 }
        guard frame < 20 else {
            return false
        }
        let k: CGFloat = frame == 0 ? 1.25 : 1
        layer.transform = CATransform3DMakeAffineTransform(CGAffineTransform(rotationAngle: frame == 0 ? 0.08 : 0.025).scaledBy(x: k, y: k))
        layer.opacity = frame >= 18 ? 0.5 : 1
        return true
    }
}

// MARK: Test

extension TypewriterStage {
    /// Renders a strike frame by frame in each universe on a line of fake text, on light and dark, and a bell,
    /// a crossed-out letter and a caption at the end of each row.
    static func renderTest(to path: String) {
        _ = NSApplication.shared
        let size = CGSize(width: 560, height: 150), frames = 5
        let rows = TypeUniverse.allCases.flatMap { [($0, true), ($0, false)] }
        let ctx = CGContext.rgba(width: Int(size.width) * frames, height: Int(size.height) * rows.count)!
        let font = NSFont(name: "Courier New Bold", size: 22) ?? .monospacedSystemFont(ofSize: 22, weight: .bold)
        let text = "this is pretty cool" as NSString
        let lineSize = text.size(withAttributes: [.font: font])
        let origin = CGPoint(x: 60, y: 80)
        let charWidth = lineSize.width / CGFloat(text.length)
        let caret = CGRect(x: origin.x + lineSize.width, y: origin.y, width: 0, height: lineSize.height)
        let glyph = CGRect(x: caret.minX - charWidth, y: caret.minY, width: charWidth, height: caret.height)
        let s = caret.height / 18
        for (row, (universe, light)) in rows.enumerated() {
            let root = CALayer()
            root.frame = CGRect(origin: .zero, size: size)
            let carriage = Carriage()
            root.addSublayer(carriage.layer)
            carriage.aim(caret: caret, field: CGRect(x: 20, y: 0, width: size.width - 40, height: size.height),
                         bounds: root.bounds, s: s, universe: universe, fresh: false)
            let strike = LetterStrike("l", in: glyph, s: s, universe: universe)
            root.addSublayer(strike.layer)
            var extras: [TypeEffect] = []
            for column in 0..<frames {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                _ = strike.advance()
                carriage.step(boil: column % 2 == 1)
                if column == frames - 1 {
                    extras = [Ding(at: CGPoint(x: caret.maxX + 30 * s, y: caret.midY + 16 * s), s: s, universe: universe),
                              XOut(in: CGRect(x: origin.x + charWidth * 5, y: caret.minY, width: charWidth, height: caret.height), s: s, universe: universe),
                              Caption(universe.caption, at: CGPoint(x: origin.x, y: caret.maxY + 14 * s), s: s, scale: 1)]
                    extras.forEach { root.addSublayer($0.layer); _ = $0.advance(); _ = $0.advance() }
                }
                CATransaction.commit()
                let cell = CGRect(x: CGFloat(column) * size.width, y: CGFloat(rows.count - 1 - row) * size.height, width: size.width, height: size.height)
                ctx.saveGState()
                ctx.clip(to: cell)
                ctx.setFillColor(CGColor(gray: light ? 0.93 : 0.12, alpha: 1))
                ctx.fill(cell)
                ctx.translateBy(x: cell.minX, y: cell.minY)
                let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = ns
                text.draw(at: origin, withAttributes: [.font: font, .foregroundColor: light ? NSColor.black : NSColor.white])
                NSGraphicsContext.restoreGraphicsState()
                root.render(in: ctx)
                ctx.restoreGState()
            }
            extras.forEach { $0.layer.removeFromSuperlayer() }
        }
        writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: path)
    }
}
