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
    private var drawing = PetDrawing()
    private var timer: Timer?
    private var lastTick = 0.0
    private var screenFrame = CGRect.zero
    private var elsewhereSince: TimeInterval?
    private var keyCount: UInt32 = 0
    private var handle: Handle?
    var play: ((TapSoundChoice) -> Void)?
    /// The frame and window number of a game that's open, for her to sit on.
    var game: () -> (frame: CGRect, id: Int)? = { nil }
    /// While this is true she can't be clicked or dragged, as what's under her needs the clicks.
    var handsOff: () -> Bool = { false }
    /// Where she takes clicks herself, so they shouldn't go anywhere else.
    var frame: CGRect? { handle?.ignoresMouseEvents == false ? handle?.frame : nil }

    var isOut: Bool { window != nil && !leaving }
    private var leaving = false

    func setOut(_ out: Bool) {
        out ? show() : hide()
    }

    private func show() {
        if leaving {
            leaving = false
            brain?.comeBack()
        }
        guard window == nil, let screen = NSScreen.underMouse else {
            return
        }
        let w = StageWindow(frame: screen.frame, depth: 1)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.layer = CALayer()
        view.wantsLayer = true
        w.contentView = view
        window = w
        arrive(on: screen)
        w.orderFrontRegardless()
        let h = Handle()
        h.onGrab = { [weak self] in
            self?.brain?.grab()
            self?.run(every: 1.0 / 30)
        }
        h.onHold = { [weak self] in
            guard self?.brain?.load() == true else {
                return false
            }
            self?.run(every: 1.0 / 60)
            return true
        }
        h.onRelease = { [weak self] in self?.brain?.release() }
        h.onTap = { [weak self] in
            self?.brain?.tap()
            self?.run(every: 1.0 / 30)
        }
        h.orderFrontRegardless()
        handle = h
        run(every: 1.0 / 30)
    }

    /// She goes home first, if she has one.
    private func hide() {
        guard brain != nil, !leaving else {
            return
        }
        brain?.sendHome()
        leaving = true
        run(every: 1.0 / 30)
        if brain?.gone == true {
            close()
        }
    }

    private func close() {
        leaving = false
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window = nil
        handle?.orderOut(nil)
        handle = nil
        brain = nil
    }

    private func arrive(on screen: NSScreen) {
        screenFrame = screen.frame
        window?.setFrame(screen.frame, display: false)
        elsewhereSince = nil
        // Below the menu bar, so it never hides what's in there.
        let room = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.visibleFrame.maxY - screen.frame.minY)
        var new = PetBrain(in: room, mouse: local(NSEvent.mouseLocation), size: Preferences.petSize.scale, home: home(on: screen))
        new.onEvent = { [weak self] event in
            self?.drawing.show(event)
            switch event {
            case .boop: self?.play?(.squeak)
            case .fwip, .zip: self?.play?(.fwip)
            case .nom: self?.play?(.bubble)
            // You feel the threads stretch, on a trackpad that can do that.
            case .notch: NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            case .twang:
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                self?.play?(.snap)
            case .thud(_, let force): self?.play?(force > 0.55 ? .bam : .boop)
            default: break
            }
        }
        new.ledges = { [weak self] in [self?.seat()].compactMap { $0 } + (self?.ledges() ?? []) }
        new.seat = { [weak self] in self?.seat() }
        brain = new
        drawing.layer.removeFromSuperlayer()
        drawing = PetDrawing(size: Preferences.petSize.scale)
        window?.contentView?.layer?.addSublayer(drawing.layer)
        applySettings()
        drawing.reset(to: new)
        keyCount = Pet.keysPressed()
        lastTick = ProcessInfo.processInfo.systemUptime
    }

    /// Below the notch, or in the middle where there is none.
    private func home(on screen: NSScreen) -> PetHome? {
        guard Preferences.petHome else {
            return nil
        }
        var notch: CGRect?
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = CGRect(x: left.maxX, y: left.minY, width: right.minX - left.maxX, height: left.height)
        }
        return PetHome(center: notch.map { $0.midX - screen.frame.minX } ?? screen.frame.width / 2, top: screen.visibleFrame.maxY - screen.frame.minY,
                       notch: notch?.width, size: Preferences.petSize.scale, built: CGFloat(Preferences.petHomeBuilt), larder: Preferences.petLarder)
    }

    func visitHome() {
        brain?.visitHome()
        run(every: 1.0 / 30)
    }

    /// Takes up what changed in the settings. A new size means a new spider, which drops in again.
    func applySettings() {
        guard let now = brain else {
            return
        }
        if now.size != Preferences.petSize.scale, let screen = NSScreen.underMouse {
            arrive(on: screen)
            return
        }
        brain?.energy = Preferences.petEnergy
        if Preferences.petHome != (now.home != nil), let screen = NSScreen.screens.first(where: { $0.frame == screenFrame }) {
            brain?.home = home(on: screen)
        }
        brain?.calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// How many keys were pressed since the Mac started. Only the number: which ones, it can't tell.
    private static func keysPressed() -> UInt32 {
        CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
    }

    private func seat() -> PetBrain.Ledge? {
        guard let g = game(), screenFrame.intersects(g.frame) else {
            return nil
        }
        // The board's rim starts a little inside its window.
        return PetBrain.Ledge(id: g.id, frame: CGRect(origin: local(g.frame.origin), size: g.frame.size).insetBy(dx: 5, dy: 5))
    }

    /// The front window, if it isn't hidden behind another.
    private func ledges() -> [PetBrain.Ledge] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let top = NSScreen.screens.first?.frame.height ?? 0
        var found: [PetBrain.Ledge] = []
        for info in list where (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let id = info[kCGWindowNumber as String] as? Int, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bounds as CFDictionary), r.width > 100, r.height > 60 else {
                continue
            }
            let corner = local(CGPoint(x: r.minX, y: top - r.maxY))
            found.append(PetBrain.Ledge(id: id, frame: CGRect(origin: corner, size: r.size)))
        }
        return found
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
        // Asleep or put somewhere, she stays where she is, as long as that display is there.
        let sleepsOn = brain?.staysPut == true && NSScreen.screens.contains { $0.frame == screenFrame }
        if let screen = NSScreen.underMouse, screen.frame != screenFrame, !sleepsOn {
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
        let keys = Pet.keysPressed(), pressed = min(6, Int(keys &- keyCount))
        keyCount = keys
        brain?.update(dt, mouse: mouse, keys: pressed)
        guard let brain = brain else {
            return
        }
        drawing.draw(brain, dt)
        if let home = brain.home, home.larder != Preferences.petLarder || abs(Double(home.built) - Preferences.petHomeBuilt) > (brain.act == .furnish ? 0.03 : 0.0001) {
            Preferences.petHomeBuilt = Double(home.built)
            Preferences.petLarder = home.larder
        }
        if leaving, brain.gone {
            close()
            return
        }
        let off = handsOff()
        if handle?.ignoresMouseEvents != off {
            handle?.ignoresMouseEvents = off
        }
        handle?.follow(CGPoint(x: screenFrame.minX + brain.body.x, y: screenFrame.minY + brain.body.y), size: brain.size)
        // Animated on twos, like the rest of the comic effects, unless it's going somewhere. A sleeping pet
        // barely moves.
        switch brain.act {
        case .aim, .shot: run(every: 1.0 / 60)
        case _ where !brain.bugs.isEmpty: run(every: 1.0 / 30)
        case _ where brain.typing: run(every: 1.0 / 30)
        case _ where !brain.strands.isEmpty: run(every: 1.0 / 30)
        case .sleep: run(every: 1.0 / 8)
        case .walk, .fly, .arrive, .held, .bungee, .sling, .tightrope, .build, .lurk, .furnish, .stash, .peek, .leave: run(every: 1.0 / 30)
        case .hang where hypot(brain.velocity.dx, brain.velocity.dy) > 60: run(every: 1.0 / 30)
        default: run(every: 1.0 / 15)
        }
    }

    /// A click at a point in screen coordinates.
    func click(at p: CGPoint, level: Int) {
        guard screenFrame.contains(p), frame?.contains(p) != true else {
            return
        }
        brain?.click(at: local(p), level: level)
    }

    /// Lets a fly go at the pointer.
    func feed() {
        brain?.feed(at: local(NSEvent.mouseLocation))
        run(every: 1.0 / 30)
    }

    func celebrate() {
        brain?.celebrate()
    }
}

/// An invisible patch over the pet that you can click and drag. Everything else on the screen stays clickable.
private final class Handle: NSPanel {
    private final class Grip: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { (window as? Handle)?.press() }
        override func mouseDragged(with event: NSEvent) { (window as? Handle)?.pull() }
        override func mouseUp(with event: NSEvent) { (window as? Handle)?.letGo() }
    }

    var onGrab: (() -> Void)?
    var onRelease: (() -> Void)?
    var onTap: (() -> Void)?
    /// Pressed and held still. False if nothing comes of it, and it's still a click or a drag.
    var onHold: (() -> Bool)?
    private var pressed: CGPoint?
    private var dragging = false
    private var holding = false
    private var hold: DispatchWorkItem?
    private static let holdTime = 0.28

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: CGRect(x: -200, y: -200, width: 60, height: 50), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        // Fully clear would let clicks through.
        backgroundColor = NSColor(white: 0, alpha: 0.005)
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = false
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = Grip()
    }

    func follow(_ p: CGPoint, size: CGFloat) {
        let f = CGRect(x: (p.x - 32 * size).rounded(), y: (p.y - 24 * size).rounded(), width: (64 * size).rounded(), height: (50 * size).rounded())
        if f != frame {
            setFrame(f, display: false)
        }
    }

    private func press() {
        pressed = NSEvent.mouseLocation
        dragging = false
        holding = false
        hold?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.pressed != nil, !self.dragging else {
                return
            }
            self.holding = self.onHold?() ?? false
        }
        hold = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Handle.holdTime, execute: work)
    }

    private func pull() {
        let p = NSEvent.mouseLocation
        guard !dragging, !holding, let from = pressed, hypot(p.x - from.x, p.y - from.y) > 5 else {
            return
        }
        dragging = true
        hold?.cancel()
        onGrab?()
    }

    private func letGo() {
        guard pressed != nil else {
            return
        }
        pressed = nil
        hold?.cancel()
        dragging || holding ? onRelease?() : onTap?()
        dragging = false
        holding = false
    }
}
