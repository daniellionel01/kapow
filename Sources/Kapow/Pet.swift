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
    private var clickCount: UInt32 = 0
    var play: ((TapSoundChoice) -> Void)?
    /// Whether `click(at:level:)` gets called for clicks at the moment.
    var hearsClicks: () -> Bool = { false }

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
        // Below the menu bar, so it never hides what's in there.
        let room = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.visibleFrame.maxY - screen.frame.minY)
        var new = PetBrain(in: room, mouse: local(NSEvent.mouseLocation), size: Preferences.petSize.scale)
        new.onEvent = { [weak self] event in
            self?.drawing.show(event)
            switch event {
            case .boop: self?.play?(.squeak)
            case .fwip: self?.play?(.fwip)
            default: break
            }
        }
        new.ledges = { [weak self] in self?.ledges() ?? [] }
        brain = new
        drawing.layer.removeFromSuperlayer()
        drawing = PetDrawing(size: Preferences.petSize.scale)
        window?.contentView?.layer?.addSublayer(drawing.layer)
        applySettings()
        drawing.reset(to: new)
        keyCount = Pet.keysPressed()
        clickCount = Pet.clicks()
        lastTick = ProcessInfo.processInfo.systemUptime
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
        brain?.calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// How many keys were pressed since the Mac started. Only the number: which ones, it can't tell.
    private static func keysPressed() -> UInt32 {
        CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
    }

    private static func clicks() -> UInt32 {
        CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown)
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
        // Asleep, she stays where she is, as long as that display is there.
        let sleepsOn = brain?.act == .sleep && NSScreen.screens.contains { $0.frame == screenFrame }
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
        // Clicks come from the pointer, but waking her has to work with that off too.
        let clicks = Pet.clicks()
        if clicks != clickCount {
            clickCount = clicks
            if let b = brain, b.act == .sleep, !hearsClicks(), hypot(mouse.x - b.body.x, mouse.y - b.body.y) < 46 * b.size {
                brain?.poke()
            }
        }
        guard let brain = brain else {
            return
        }
        drawing.draw(brain, dt)
        // Animated on twos, like the rest of the comic effects, unless it's going somewhere. A sleeping pet
        // barely moves.
        switch brain.act {
        case .sleep: run(every: 1.0 / 8)
        case .walk, .fly, .arrive: run(every: 1.0 / 30)
        default: run(every: 1.0 / 15)
        }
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
