import AppKit
import ApplicationServices

/// The argument `offset` places after `flag`, if there is one.
func argument(after flag: String, _ offset: Int = 1) -> String? {
    let arguments = CommandLine.arguments
    guard let i = arguments.firstIndex(of: flag), arguments.indices.contains(i + offset) else {
        return nil
    }
    return arguments[i + offset]
}

/// Saves a test mode's image as a PNG.
func writePNG(_ image: NSBitmapImageRep?, to path: String) {
    guard let data = image?.representation(using: .png, properties: [:]) else {
        return
    }
    try? data.write(to: URL(fileURLWithPath: path))
    print("rendered \(path)")
}

if CommandLine.arguments.contains("--render-test") {
    RenderTest.run(outPath: argument(after: "--render-test") ?? "/tmp/armtest.png")
    exit(0)
}

// Renders each level of the comic effects and the web, frame by frame, on light and dark.
if CommandLine.arguments.contains("--comic-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 640, height: 480), frames = 8
    let kinds: [ComicFX.Kind] = [.hit(level: 1), .hit(level: 2), .hit(level: 3), .hit(level: 4), .hit(level: 5), .web]
    let ctx = CGContext.rgba(width: Int(size.width) * frames, height: Int(size.height) * kinds.count)!
    var slowest = 0.0
    for (row, kind) in kinds.enumerated() {
        let view = ArmView(frame: NSRect(origin: .zero, size: size))
        view.setStyle(PointerStyle.builtInHands[row % 4])
        let spot = CGPoint(x: 300, y: 230)
        view.aim(cursor: spot)
        view.strike(kind, at: spot, animated: false)
        for column in 0..<frames {
            let cell = CGRect(x: CGFloat(column) * size.width, y: CGFloat(kinds.count - 1 - row) * size.height, width: size.width, height: size.height)
            ctx.saveGState()
            ctx.clip(to: cell)
            ctx.setFillColor(CGColor(gray: row % 2 == 0 ? 0.95 : 0.13, alpha: 1))
            ctx.fill(cell)
            ctx.translateBy(x: cell.minX, y: cell.minY)
            view.aim(cursor: spot)
            view.layer?.render(in: ctx)
            ctx.restoreGState()
            let began = CACurrentMediaTime()
            view.comic.step()
            slowest = max(slowest, CACurrentMediaTime() - began)
            Thread.sleep(forTimeInterval: ComicFX.frameTime)
        }
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--comic-test") ?? "/tmp/comic.png")
    print(String(format: "slowest frame: %.1f ms", slowest * 1000))
    // The level each click reaches at a steady pace.
    for rate in [1.0, 2, 4, 5, 6, 8] {
        var combo = ClickCombo()
        print("\(rate) clicks/s:", (0..<12).map { String(combo.hit(at: Double($0) / rate)) }.joined(separator: " "))
    }
    exit(0)
}

// Renders the burst that says a wait is over: --done-test file.png
if CommandLine.arguments.contains("--done-test") {
    let bounds = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let fx = ComicFX()
    fx.fire(.hit(level: 5), at: CGPoint(x: bounds.midX, y: bounds.midY - 60), in: bounds, strength: 2.4, animated: false, word: "DONE!", hold: 20)
    for _ in 0..<6 {
        fx.step()
    }
    let ctx = CGContext.rgba(width: Int(bounds.width), height: Int(bounds.height))!
    ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
    ctx.fill(bounds)
    fx.layer.render(in: ctx)
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--done-test") ?? "/tmp/done.png")
    exit(0)
}

// Pops a sheet of bubble wrap in each way there is and renders it, then pops the rest for the fresh sheet.
if CommandLine.arguments.contains("--bubble-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 1512, height: 982)
    let began = CACurrentMediaTime()
    let sheet = BubbleSheet(frame: CGRect(origin: .zero, size: size))
    sheet.animated = false
    print(String(format: "%d bubbles, ready in %.0f ms", sheet.count, (CACurrentMediaTime() - began) * 1000))
    func wait(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
    sheet.rub(from: CGPoint(x: 120, y: 760), to: CGPoint(x: 700, y: 620))
    print("dragged across: \(sheet.total) popped")
    sheet.spread(from: CGPoint(x: 1120, y: 380), reach: 260)
    wait(0.5)
    print("blasted a patch: \(sheet.total) popped")
    sheet.rub(from: CGPoint(x: 430, y: 250), to: CGPoint(x: 431, y: 250))
    let ctx = CGContext.rgba(width: Int(size.width), height: Int(size.height))!
    // Something to see through to.
    ctx.setFillColor(CGColor(gray: 0.96, alpha: 1))
    ctx.fill(CGRect(origin: .zero, size: size))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    for line in 0..<30 {
        NSAttributedString(string: "[\(line + 1)/30] Compiling something that takes a while, line after line after line, file_\(line).swift … ok",
                           attributes: [.font: NSFont.monospacedSystemFont(ofSize: 17, weight: .regular), .foregroundColor: NSColor.darkGray])
            .draw(at: CGPoint(x: 60, y: 930 - CGFloat(line) * 31))
    }
    sheet.layer?.render(in: ctx)
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--bubble-test") ?? "/tmp/bubbles.png")
    sheet.spread(from: CGPoint(x: 700, y: 500), reach: 5000)
    wait(1.6)
    print("popped the lot: \(sheet.total) popped, \(sheet.left) left")
    wait(1.5)
    print("fresh sheet: \(sheet.left) left")

    // The same again with mouse events, in a window that's never shown.
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = sheet
    sheet.animated = true
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        switch type {
        case .leftMouseDown: sheet.mouseDown(with: event)
        case .leftMouseDragged: sheet.mouseDragged(with: event)
        case .leftMouseUp: sheet.mouseUp(with: event)
        default: sheet.rightMouseDown(with: event)
        }
        wait(0.02)
    }
    func report(_ what: String, _ action: () -> Void) {
        let before = sheet.total
        action()
        wait(0.9)
        print("\(what): \(sheet.total - before) popped")
    }
    report("click") {
        mouse(.leftMouseDown, 300, 300)
        mouse(.leftMouseUp, 300, 300)
    }
    report("fast drag") {
        mouse(.leftMouseDown, 100, 500)
        mouse(.leftMouseDragged, 700, 520)
        mouse(.leftMouseDragged, 1300, 540)
        mouse(.leftMouseUp, 1300, 540)
    }
    report("hold") {
        mouse(.leftMouseDown, 900, 250)
        wait(1.6)
        mouse(.leftMouseUp, 900, 250)
    }
    report("right click") { mouse(.rightMouseDown, 700, 800) }
    exit(0)
}

// Plays out a scene with the desk pet and renders moments of it: arriving, walking, sitting, being petted,
// startled, and asleep. Prints its mood as it changes.
if CommandLine.arguments.contains("--pet-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 900, height: 600), bounds = CGRect(origin: .zero, size: size)
    let shots = [0.5, 2.0, 2.6, 5.0, 7.3, 8.75, 45]
    let cell = CGSize(width: 260, height: 220)
    let ctx = CGContext.rgba(width: Int(cell.width) * shots.count * 2, height: Int(cell.height) * 2)!
    ctx.scaleBy(x: 2, y: 2)
    func mouse(_ t: Double) -> CGPoint {
        switch t {
        case ..<1.6: return CGPoint(x: 560, y: 330)
        case ..<3.2: return CGPoint(x: 560 - (t - 1.6) * 290, y: 330 - (t - 1.6) * 60)
        case ..<6: return CGPoint(x: 96, y: 234)
        default: return CGPoint(x: 96, y: 234)
        }
    }
    var brain = PetBrain(in: bounds, mouse: mouse(0))
    let drawing = PetDrawing()
    brain.onEvent = { drawing.show($0) }
    drawing.reset(to: brain)
    var column = 0, mood: PetBrain.Mood?
    for i in 0..<(30 * 62) {
        let t = Double(i) / 30
        // From six to seven and a half seconds, stroke it; then a big hit next to it; at the end, use the mouse again.
        var p = mouse(t)
        if t > 6, t < 7.5 {
            p = CGPoint(x: brain.position.x + 14 * sin(t * 12), y: brain.position.y)
        } else if t > 50 {
            p.x += (t - 50) * 120
        }
        if i == Int(8.6 * 30) {
            brain.click(at: CGPoint(x: brain.position.x - 60, y: brain.position.y - 20), level: 4)
        }
        brain.update(1.0 / 30, mouse: p)
        drawing.draw(brain, mouse: p, 1.0 / 30)
        if brain.mood != mood {
            mood = brain.mood
            print(String(format: "%5.1f s  %@ at %.0f,%.0f", t, "\(brain.mood)", brain.position.x, brain.position.y))
        }
        guard column < shots.count, t >= shots[column] else {
            continue
        }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(column) * cell.width, y: 0)
        ctx.clip(to: CGRect(origin: .zero, size: cell))
        ctx.setFillColor(CGColor(gray: column % 2 == 0 ? 0.95 : 0.13, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: cell))
        ctx.translateBy(x: cell.width / 2 - brain.position.x, y: cell.height / 2 - brain.position.y)
        drawing.layer.render(in: ctx)
        ctx.restoreGState()
        column += 1
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--pet-test") ?? "/tmp/pet.png")
    exit(0)
}

// Flicks the pointer across a screen and renders the swing. Also prints how quick a move has to be at each
// setting, and how soon the hand is back on the pointer.
if CommandLine.arguments.contains("--swing-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 1440, height: 900)
    /// A flick to the right: quick off the mark, then slowing down, the way a hand moves.
    func path(_ t: Double, _ seconds: Double, _ distance: Double = 900) -> CGPoint {
        let u = min(1, max(0, t / seconds)), e = 1 - pow(1 - u, 3) * (1 + 3 * u)
        return CGPoint(x: 220 + distance * e, y: 330 + 130 * e)
    }
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    for effort in SwingEffort.allCases {
        for distance in [100.0, 250, 450, 900] {
            // A mouse reporting 60 times a second, read 120 times a second.
            let swung = [0.1, 0.15, 0.2, 0.3, 0.4, 0.6, 0.8, 1.2].filter { seconds in
                var motion = SwingMotion()
                return (0..<240).contains { i in
                    motion.update(to: path(Double(i / 2) / 60, seconds, distance), at: 100 + Double(i) / 120, in: screen, allowed: true, effort: effort)
                }
            }
            print("\(effort.title), \(Int(distance)) pt: swings when done within", swung.max().map { "\($0) s" } ?? "never")
        }
    }
    for fps in [120.0, 60] {
        var motion = SwingMotion(), over: Double?
        for i in 0..<Int(fps * 3) {
            _ = motion.update(to: path(Double(i) / fps, 0.3), at: 100 + Double(i) / fps, in: screen, allowed: true)
            if case .lettingGo = motion.phase, over == nil {
                over = Double(i) / fps
            }
        }
        print(String(format: "at %.0f fps, on the spot %.2f s after stopping", fps, (over ?? 9) - 0.3))
    }
    let view = ArmView(frame: NSRect(origin: .zero, size: size))
    view.setStyle(.comicRed)
    view.canSwing = true
    let shots = [0.07, 0.14, 0.24, 0.4]
    let ctx = CGContext.rgba(width: Int(size.width) * shots.count, height: Int(size.height))!
    var now = 0.0, column = 0
    view.swingClock = { 100 + now }
    for i in 0..<120 {
        now = Double(i) / 120
        view.aim(cursor: path(now, 0.2))
        guard column < shots.count, now >= shots[column] else {
            continue
        }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(column) * size.width, y: 0)
        ctx.clip(to: CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(gray: column % 2 == 0 ? 0.95 : 0.13, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        view.layer?.render(in: ctx)
        // The true pointer position.
        let p = path(now, 0.2)
        ctx.setFillColor(CGColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
        ctx.restoreGState()
        column += 1
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--swing-test") ?? "/tmp/swing.png")
    exit(0)
}

// Renders a hit that glitches the hand into each other universe in turn, then back.
if CommandLine.arguments.contains("--glitch-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 640, height: 480)
    let spot = CGPoint(x: 300, y: 230)
    let others = PointerStyle.comicRed.otherUniverses
    let ctx = CGContext.rgba(width: Int(size.width) * (others.count + 1), height: Int(size.height))!
    let view = ArmView(frame: NSRect(origin: .zero, size: size))
    view.setStyle(.comicRed)
    view.aim(cursor: spot)
    for column in 0...others.count {
        if column < others.count, let asset = others[column].assetName.flatMap(HandAsset.read) {
            view.glitch(into: asset)
            view.comic.step()
        }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(column) * size.width, y: 0)
        ctx.clip(to: CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(gray: column % 2 == 0 ? 0.95 : 0.13, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        view.aim(cursor: spot)
        view.layer?.render(in: ctx)
        ctx.restoreGState()
        let glitched = view.isGlitched
        RunLoop.main.run(until: Date().addingTimeInterval(1.8))
        print("column \(column): glitched=\(glitched), a moment later=\(view.isGlitched), style=\(view.style.rawValue)")
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--glitch-test") ?? "/tmp/glitch.png")
    exit(0)
}

// Renders a charge building up and its blast, and prints the level at each frame.
if CommandLine.arguments.contains("--charge-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 640, height: 480), columns = 6
    let ctx = CGContext.rgba(width: Int(size.width) * columns, height: Int(size.height))!
    let view = ArmView(frame: NSRect(origin: .zero, size: size))
    view.setStyle(PointerStyle.builtInHands[0])
    let spot = CGPoint(x: 300, y: 230)
    view.held = true
    view.press()
    view.charge(at: spot, animated: false)
    var column = 0, levels: [String] = []
    func shoot() {
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(column) * size.width, y: 0)
        ctx.clip(to: CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(gray: column % 2 == 0 ? 0.95 : 0.13, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        view.aim(cursor: spot)
        view.layer?.render(in: ctx)
        ctx.restoreGState()
        column += 1
    }
    for frame in 1...26 {
        view.comic.step()
        levels.append(view.comic.charge?.level.map(String.init) ?? "-")
        if [8, 13, 19, 26].contains(frame) {
            shoot()
        }
    }
    print("level by frame:", levels.joined(separator: " "))
    let level = view.comic.releaseCharge() ?? 1
    view.strike(.hit(level: level), at: spot, animated: false)
    for _ in 0..<2 {
        view.comic.step()
        view.comic.step()
        shoot()
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--charge-test") ?? "/tmp/charge.png")
    exit(0)
}

if CommandLine.arguments.contains("--demo-shots") {
    MainActor.assumeIsolated { DemoShots.run(folder: argument(after: "--demo-shots") ?? "/tmp/kapow-shots") }
    exit(0)
}

if CommandLine.arguments.contains("--ax-status") {
    let out = argument(after: "--ax-status") ?? "/tmp/kapow-ax.txt"
    let mask: CGEventMask = 1 << CGEventType.leftMouseDown.rawValue
    let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, _, e, _ in Unmanaged.passUnretained(e) }, userInfo: nil)
    let text = "trusted=\(AXIsProcessTrusted()) tap=\(tap != nil) bundle=\(Bundle.main.bundlePath)\n"
    try? text.write(toFile: out, atomically: true, encoding: .utf8)
    exit(0)
}

// Draws sample text at 1x and shows it as the loupe magnifies it: plainly stretched on the left, as the
// loupe draws it on the right (through an IOSurface, as on screen).
if CommandLine.arguments.contains("--loupe-test") {
    let out = argument(after: "--loupe-test") ?? "/tmp/loupe.png"
    let m = CGFloat(argument(after: "--loupe-test", 2).flatMap(Double.init) ?? 2)
    let w = 400, h = 200
    let ctx = CGContext.rgba(width: w, height: h)!
    ctx.setFillColor(CGColor(gray: 0.13, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    for (i, size) in [11.0, 13.0, 15.0, 20.0].enumerated() {
        NSAttributedString(string: "Andrew Morrison 9:20 AM – Kapow 0.2.0", attributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor(white: 0.92, alpha: 1),
        ]).draw(at: CGPoint(x: 8, y: 160 - CGFloat(i) * 40))
    }
    let source = CIImage(cgImage: ctx.makeImage()!)
    let side: CGFloat = 300
    let centre = CGPoint(x: 120, y: 110)
    let imaging = CIContext()
    let stretched = source.cropped(to: CGRect(x: centre.x - side / m / 2, y: centre.y - side / m / 2, width: side / m, height: side / m))
        .transformed(by: CGAffineTransform(translationX: -(centre.x - side / m / 2), y: -(centre.y - side / m / 2)))
        .transformed(by: CGAffineTransform(scaleX: m, y: m))
    let lens = Loupe.lensImage(source, centre: centre, diameter: side, magnification: m)
    let surface = IOSurfaceCreate([kIOSurfaceWidth: Int(side), kIOSurfaceHeight: Int(side), kIOSurfaceBytesPerElement: 4,
                                   kIOSurfacePixelFormat: kCVPixelFormatType_32BGRA] as [CFString: Any] as CFDictionary)!
    _ = try? imaging.startTask(toRender: lens, to: CIRenderDestination(ioSurface: surface)).waitUntilCompleted()
    let back = CIImage(ioSurface: surface)
    let sheet = stretched.composited(over: back.transformed(by: CGAffineTransform(translationX: side + 10, y: 0)))
    let image = imaging.createCGImage(sheet, from: CGRect(x: 0, y: 0, width: 2 * side + 10, height: side))
    writePNG(image.map { NSBitmapImageRep(cgImage: $0) }, to: out)
    exit(0)
}

if CommandLine.arguments.contains("--toolbar-test") {
    _ = NSApplication.shared
    let bar = Toolbar()
    bar.select(.lavender)
    bar.select(InkTool.pen)
    bar.setNeedsPermission(CommandLine.arguments.contains("--needs-permission"))
    let out = argument(after: "--toolbar-test") ?? "/tmp/toolbar.png"
    writePNG(bar.snapshot(.bar), to: out)
    if CommandLine.arguments.contains("--hint") {
        bar.showHint([("Click", "to tap"), ("Drag", "to draw"), ("Hold ⌥", "to click for real"), ("Esc", "to exit")], for: 10)
        writePNG(bar.snapshot(.hint), to: out.replacingOccurrences(of: ".png", with: "-hint.png"))
    }
    if CommandLine.arguments.contains("--ink") {
        writePNG(bar.snapshot(.inkTray), to: out.replacingOccurrences(of: ".png", with: "-ink.png"))
    }
    if CommandLine.arguments.contains("--fade") {
        writePNG(bar.snapshot(.fadeTray), to: out.replacingOccurrences(of: ".png", with: "-fade.png"))
    }
    if CommandLine.arguments.contains("--tip") {
        writePNG(bar.snapshot(.tip), to: out.replacingOccurrences(of: ".png", with: "-tip.png"))
        for i in 0..<4 {
            writePNG(bar.snapshot(.tipAfter(i)), to: out.replacingOccurrences(of: ".png", with: "-tip\(i).png"))
        }
    }
    if CommandLine.arguments.contains("--shapes") {
        writePNG(bar.snapshot(.shapeTray), to: out.replacingOccurrences(of: ".png", with: "-shapes.png"))
    }
    if CommandLine.arguments.contains("--whiteboard") {
        bar.setWhiteboard(.glass)
        writePNG(bar.snapshot(.whiteboardTray), to: out.replacingOccurrences(of: ".png", with: "-whiteboard.png"))
    }
    if CommandLine.arguments.contains("--hands") {
        writePNG(bar.snapshot(.handsTray), to: out.replacingOccurrences(of: ".png", with: "-hands.png"))
    }
    exit(0)
}

// Prints the labels of sample shortcuts on the current keyboard layout, and renders the pill showing the last few.
if CommandLine.arguments.contains("--keystroke-test") {
    _ = NSApplication.shared
    let strokes: [Keystroke] = [
        .key(code: 40, flags: .maskCommand, isRepeat: false),                          // ⌘K
        .key(code: 4, flags: [.maskControl, .maskAlternate], isRepeat: false),         // ⌃⌥H
        .key(code: 6, flags: [.maskCommand, .maskShift], isRepeat: false),             // ⇧⌘Z
        .key(code: 27, flags: .maskCommand, isRepeat: false),                          // ⌘ and the key left of =
        .key(code: 49, flags: .maskCommand, isRepeat: false),                          // ⌘ Space
        .key(code: 53, flags: [], isRepeat: false),                                    // Esc
        .key(code: 123, flags: [.maskAlternate, .maskShift], isRepeat: false),         // ⌥⇧←
        .key(code: 116, flags: .maskAlternate, isRepeat: false),                       // ⌥ Page Up
        .key(code: 120, flags: .maskControl, isRepeat: false),                         // ⌃F2
        .key(code: 0, flags: [], isRepeat: false),                                     // a: typing, hidden
        .key(code: 0, flags: .maskShift, isRepeat: false),                             // A: typing, hidden
        .key(code: 19, flags: .maskAlternate, isRepeat: false),                        // ⌥2 (@ in Norwegian): typing, hidden
        .key(code: 49, flags: .maskAlternate, isRepeat: false),                        // ⌥ Space: typing, hidden
        .click(right: false, flags: .maskControl),                                     // ⌃ Click
        .click(right: false, flags: [.maskCommand, .maskShift]),                       // ⇧⌘ Click
        .click(right: true, flags: .maskAlternate),                                    // ⌥ Right Click
        .click(right: false, flags: []),                                               // plain click: hidden
    ]
    for stroke in strokes {
        print(stroke.label ?? "(hidden)")
    }
    let display = KeystrokeDisplay()
    let out = argument(after: "--keystroke-test") ?? "/tmp/keystrokes.png"
    writePNG(display.snapshot([strokes[0], strokes[2], strokes[2], strokes[2], strokes[13]]), to: out)
    exit(0)
}

// Prints the highlighter's lines of text between two points, given top-left screen coordinates.
if CommandLine.arguments.contains("--text-lines-test") {
    let n = (1...4).compactMap { argument(after: "--text-lines-test", $0).flatMap(Double.init) }
    if n.count == 4 {
        let t0 = Date()
        let lines = TextLines.lines(from: CGPoint(x: n[0], y: n[1]), to: CGPoint(x: n[2], y: n[3]), skipping: getpid())
        print("\(Int(Date().timeIntervalSince(t0) * 1000)) ms: \(lines.map { $0.map { "\($0.integral)" }.joined(separator: "\n") } ?? "no text")")
    }
    exit(0)
}

if CommandLine.arguments.contains("--settings-test") {
    _ = NSApplication.shared
    let section = argument(after: "--settings-test", 2).flatMap(SettingsSection.init(rawValue:)) ?? .general
    let settings = SettingsWindow()
    if let image = settings.snapshot(section, dark: ProcessInfo.processInfo.environment["POINTY_DARK"] != nil) {
        writePNG(NSBitmapImageRep(cgImage: image), to: argument(after: "--settings-test") ?? "/tmp/settings.png")
    }
    exit(0)
}

if CommandLine.arguments.contains("--welcome-test") {
    _ = NSApplication.shared
    let welcome = WelcomeWindow()
    welcome.simulateUntrusted = CommandLine.arguments.contains("--untrusted")
    writePNG(welcome.snapshot(), to: argument(after: "--welcome-test") ?? "/tmp/welcome.png")
    exit(0)
}

if let input = argument(after: "--make-hand"), let output = argument(after: "--make-hand", 2) {
    do {
        let made = try HandMaker.make(from: URL(fileURLWithPath: input))
        try HandMaker.write(made.image, to: URL(fileURLWithPath: output))
        print(String(format: "ok %06X", made.ink))
    } catch let problem as HandMaker.Problem {
        print("rejected: \(problem.message)")
        exit(1)
    } catch {
        print("failed: \(error)")
        exit(1)
    }
    exit(0)
}

if CommandLine.arguments.contains("--e2e-test") {
    E2ETest.run()
    exit(0)
}

if CommandLine.arguments.contains("--click-test") {
    E2ETest.runClickTest()
    exit(0)
}

TinyHandMigration.runOnce()

// A test flag this build doesn't know must not start a second pointer.
if let flag = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("--") && $0.hasSuffix("-test") }) {
    print("unknown test: \(flag)")
    exit(1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
