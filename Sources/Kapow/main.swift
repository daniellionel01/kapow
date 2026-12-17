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

if CommandLine.arguments.contains("--typewriter-test") {
    TypewriterStage.renderTest(to: argument(after: "--typewriter-test") ?? "/tmp/typewriter.png")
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

// Checks the rules of Minesweeper on a lot of games, then renders a board: --mines-test file.png
if CommandLine.arguments.contains("--mines-test") {
    _ = NSApplication.shared
    var won = 0, lost = 0
    func expect(_ ok: Bool, _ what: String) {
        guard !ok else {
            return
        }
        print("WRONG: \(what)")
        exit(1)
    }
    for n in 0..<600 {
        let level = MinesLevel.allCases[n % 3]
        var f = Minefield(level)
        let first = Int.random(in: 0..<f.cells.count)
        _ = f.open(first)
        expect(f.state != .lost && f.cells[first].near == 0, "the first click has nothing near it")
        expect(f.cells.filter(\.mine).count == level.mines, "the number of mines")
        if n % 2 == 0 {
            // Someone who never gets it wrong: flags and chords where that works.
            for i in f.cells.indices where f.cells[i].mine {
                _ = f.flag(i)
            }
            for i in f.cells.indices.shuffled() where !f.over && !f.cells[i].mine {
                _ = f.cells[i].open ? f.chord(i) : f.open(i)
            }
            expect(f.state == .won && f.cells.allSatisfy { $0.mine != $0.open }, "opening all the rest wins")
            won += 1
        } else {
            let mine = f.cells.indices.filter { f.cells[$0].mine }.randomElement()!
            _ = f.flag(mine)
            expect(f.open(mine).isEmpty && f.state == .playing, "a flag keeps a mine from going off")
            _ = f.flag(mine)
            _ = f.open(mine)
            expect(f.state == .lost && f.hit == mine && f.open(0).isEmpty, "a mine ends it")
            lost += 1
        }
    }
    print("\(won) games won and \(lost) lost by the rules")

    // The same with mouse events, in a window that's never shown.
    let live = MinesBoard(level: .easy, room: CGSize(width: 1400, height: 880))
    let window = NSWindow(contentRect: live.frame, styleMask: .borderless, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = live
    func mouse(_ type: NSEvent.EventType, _ i: Int) {
        let event = NSEvent.mouseEvent(with: type, location: live.centre(i), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        type == .leftMouseDown ? live.mouseDown(with: event) : type == .leftMouseUp ? live.mouseUp(with: event) : live.rightMouseDown(with: event)
    }
    mouse(.leftMouseDown, 40)
    mouse(.leftMouseUp, 40)
    let after = live.field.cells.filter(\.open).count
    expect(after >= 9, "a click opens at least nine")
    let shut = live.field.cells.indices.filter { !live.field.cells[$0].open }
    mouse(.rightMouseDown, shut[0])
    expect(live.field.cells[shut[0]].flagged, "a right click flags")
    mouse(.leftMouseDown, shut[0])
    mouse(.leftMouseUp, shut[0])
    expect(!live.field.cells[shut[0]].open, "a click on a flag does nothing")
    mouse(.leftMouseDown, shut[1])
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    mouse(.leftMouseUp, shut[1])
    expect(live.field.cells[shut[1]].flagged && !live.field.cells[shut[1]].open, "holding flags")
    live.restart()
    expect(live.field.state == .ready && live.field.flags == 0, "a new game is empty")
    print("click, right click, hold and restart work")

    let board = MinesBoard(level: .normal, room: CGSize(width: 1400, height: 880)), easy = MinesBoard(level: .easy, room: CGSize(width: 1400, height: 880))
    let hard = MinesBoard(level: .hard, room: CGSize(width: 1400, height: 880))
    print("sizes: \(easy.frame.size) \(board.frame.size) \(hard.frame.size)")
    board.demo(lose: false)
    easy.demo(lose: true)
    RunLoop.main.run(until: Date().addingTimeInterval(2.5))
    let size = CGSize(width: board.frame.width + easy.frame.width + 60, height: board.frame.height + 40)
    let ctx = CGContext.rgba(width: Int(size.width) * 2, height: Int(size.height) * 2)!
    ctx.scaleBy(x: 2, y: 2)
    ctx.setFillColor(Ink.hex(0xF4F1EA))
    ctx.fill(CGRect(origin: .zero, size: size))
    ctx.translateBy(x: 20, y: 20)
    board.layer?.render(in: ctx)
    ctx.translateBy(x: board.frame.width + 20, y: (board.frame.height - easy.frame.height) / 2)
    easy.layer?.render(in: ctx)
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--mines-test") ?? "/tmp/mines.png")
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

// Renders every kind of silk up close: --silk-test file.png
if CommandLine.arguments.contains("--silk-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 1000, height: 620)
    let ctx = CGContext.rgba(width: 2000, height: 2480)!
    for (row, gray) in [0.95, 0.14].enumerated() {
        let silk = Silk(unit: 1.15)
        let a = CGPoint(x: 110, y: 620), b = CGPoint(x: 190, y: 330)
        silk.cord(silk.roots(at: a, from: b, width: 2), b, width: 1.7)
        let c = CGPoint(x: 260, y: 420), d = CGPoint(x: 330, y: 560)
        silk.cord(c, d, width: 1.7)
        silk.grasp(d, from: c, width: 1.7)
        let e = CGPoint(x: 60, y: 90), f = CGPoint(x: 330, y: 200)
        silk.splat(e, radius: 24, width: 1.7)
        silk.cord(e, f, width: 1.7, seed: 3)
        var round = PetWeb(around: CGPoint(x: 560, y: 330), radius: 132, top: 620), corner = PetWeb(corner: CGPoint(x: 1000, y: 620), side: 1, reach: 213)
        round.shot = 1
        round.spun = .infinity
        corner.spun = .infinity
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(1 - row) * 1240)
        ctx.scaleBy(x: 2, y: 2)
        ctx.setFillColor(CGColor(gray: gray, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        for s in [silk, round.silk(1.15), corner.silk(1.15)] {
            let l = SilkLayer(unit: 1.15)
            l.show(s)
            l.place()
            l.layer.render(in: ctx)
        }
        ctx.restoreGState()
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--silk-test") ?? "/tmp/silk.png")
    exit(0)
}

// Renders the desk pet in each of its acts, one picture each: --pet-test file.png
if CommandLine.arguments.contains("--pet-test") {
    _ = NSApplication.shared
    let cell = CGSize(width: 300, height: 250), columns = 6
    let acts: [(String, Double, (inout PetBrain) -> Void)] = [
        ("sit", 1, { _ in }), ("wave", 0.8, { $0.wave() }), ("flip", 0.36, { $0.flip() }), ("hunt", 2.2, { $0.hunt() }),
        ("crouch", 0.5, { $0.playPounce() }), ("pounce", 1.0, { $0.playPounce() }), ("clicked", 0.9, { $0.tap() }), ("scared", 0.9, { $0.click(at: CGPoint(x: $0.body.x - 40, y: $0.body.y), level: 4) }),
        ("dance", 1.3, { $0.celebrate() }), ("type", 1.5, { _ in }), ("dizzy", 0, { _ in }), ("walk", 0.6, { _ in }),
        ("swing", 0.62, { _ in }), ("release", 1.22, { _ in }), ("spin", 5.5, { $0.nap() }), ("sleep", 15, { $0.nap() }),
        ("poked", 15.5, { $0.nap() }), ("woken", 16.3, { $0.nap() }),
        ("fed", 1.2, { b in (0..<3).forEach { b.feed(at: CGPoint(x: b.body.x + 60 + CGFloat($0) * 30, y: b.body.y + 20)) } }), ("cast", 0.3, { _ in }), ("stuffed", 16, { _ in }),
        ("busy", 6, { _ in }), ("blazing", 9, { _ in }), ("pause", 14, { _ in }), ("hangtype", 4, { $0.grab() }),
        ("held", 0.7, { $0.grab() }), ("hang", 3.4, { $0.grab() }), ("doze", 34, { $0.grab() }),
        ("perch", 1.6, { $0.climb(onto: PetBrain.Ledge(id: 1, frame: CGRect(x: 500, y: 200, width: 600, height: 220))) }),
    ]
    let rows = (acts.count + columns - 1) / columns
    let ctx = CGContext.rgba(width: Int(cell.width) * columns * 2, height: Int(cell.height) * rows * 2)!
    ctx.scaleBy(x: 2, y: 2)
    var slowest = 0.0
    for (n, (name, when, start)) in acts.enumerated() {
        var mouse = CGPoint(x: 560, y: 330)
        let bounds = CGRect(x: 0, y: 0, width: 1400, height: 800)
        var brain = PetBrain(in: bounds, mouse: mouse)
        brain.hasIdeas = false
        brain.ledges = { [PetBrain.Ledge(id: 1, frame: CGRect(x: 500, y: 200, width: 600, height: 220))] }
        let drawing = PetDrawing()
        brain.onEvent = { drawing.show($0) }
        drawing.reset(to: brain)
        for i in 0..<(30 * 5) {
            mouse.x = 560 + (i % 2 == 0 ? 2 : 0)
            brain.update(1.0 / 30, mouse: mouse)
            drawing.draw(brain, 1.0 / 30)
        }
        start(&brain)
        for i in 0..<Int((name == "dizzy" || name == "cast" ? 40 : when) * 30) + 1 {
            let t = Double(i) / 30
            var keys = 0
            switch name {
            case "held", "hang", "doze":
                let end = name == "held" ? 99 : 1.0
                mouse = t < end ? CGPoint(x: 730 - 300 * sin(min(t, 1) * 2.2), y: 320 + 140 * min(t, 1)) : CGPoint(x: 900, y: 100)
                if t >= end, brain.act == .held {
                    brain.release()
                }
            case "type": keys = i % 6 == 0 ? 1 : 0
            case "busy": keys = i % 4 == 0 ? 1 : 0
            case "blazing": keys = i % 3 == 0 ? 1 : 0
            case "pause": keys = i % 2 == 0 ? 1 : 0
            case "stuffed", "cast":
                if i % 60 == 0, i < 360 {
                    brain.feed(at: CGPoint(x: brain.body.x + 90, y: brain.body.y + 40))
                }
            case "hangtype":
                mouse = CGPoint(x: 730, y: 420)
                if t > 1, brain.act == .held {
                    brain.release()
                }
                keys = i % 5 == 0 ? 1 : 0
            case "walk": mouse = CGPoint(x: 1120, y: 300)
            case "swing", "release": mouse = CGPoint(x: 1395, y: 300)
            case "dizzy": mouse = CGPoint(x: brain.body.x + 100 * cos(t * 9), y: brain.body.y + 100 * sin(t * 9))
            case "poked", "woken":
                if i == 15 * 30 || i == Int(15.6 * 30) {
                    brain.tap()
                }
            case "spin": break
            case "sleep": mouse.x = 560 + 300 * sin(t) * (brain.act == .sleep ? 1 : 0)
            default: mouse.x += i % 2 == 0 ? 2 : -2
            }
            brain.update(1.0 / 30, mouse: mouse, keys: keys)
            let began = CACurrentMediaTime()
            drawing.draw(brain, 1.0 / 30)
            slowest = max(slowest, CACurrentMediaTime() - began)
            if name == "cast", let c = brain.catching.first, c.time > 0.22 {
                break
            }
            if name == "dizzy", brain.act == .dizzy, brain.time > 0.6 {
                break
            }
        }
        print("\(name): \(brain.act) at \(Int(brain.body.x)),\(Int(brain.body.y))")
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(n % columns) * cell.width, y: CGFloat(rows - 1 - n / columns) * cell.height)
        ctx.clip(to: CGRect(origin: .zero, size: cell))
        ctx.setFillColor(CGColor(gray: (n + n / columns) % 2 == 0 ? 0.95 : 0.16, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: cell))
        ctx.translateBy(x: cell.width / 2 - brain.body.x, y: cell.height / 2 - 14 - brain.body.y)
        drawing.layer.render(in: ctx)
        ctx.restoreGState()
    }
    print(String(format: "slowest frame %.1f ms", slowest * 1000))
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--pet-test") ?? "/tmp/pet.png")
    exit(0)
}

// Each of the pet's longer routines as a row of pictures: --pet-moves-test file.png
if CommandLine.arguments.contains("--pet-moves-test") {
    _ = NSApplication.shared
    let moves: [(String, Double, (inout PetBrain) -> Void)] = PetBrain.Hunt.allCases.map { way in
        ("\(way)", way == .web ? 0.75 : 0.27, { $0.hunt(by: way, flies: way == .pounce || way == .cast || way == .sling ? 1 : 4) })
    } + [("tour", 0.4, { $0.tour() }), ("hang out", 0.5, { $0.hangOut() }), ("relax", 0.9, { $0.relax() }), ("tightrope", 0.45, { $0.walkTheLine() })]
    let size = CGSize(width: 1100, height: 640), scale: CGFloat = 0.3, shots = 10
    let ctx = CGContext.rgba(width: Int(size.width * scale) * shots, height: Int(size.height * scale) * moves.count)!
    for (row, (name, every, start)) in moves.enumerated() {
        let mouse = CGPoint(x: 250, y: 260)
        var brain = PetBrain(in: CGRect(origin: .zero, size: size), mouse: mouse)
        brain.hasIdeas = false
        let drawing = PetDrawing()
        brain.onEvent = { drawing.show($0) }
        drawing.reset(to: brain)
        for i in 0..<150 {
            brain.update(1.0 / 30, mouse: CGPoint(x: mouse.x + (i % 2 == 0 ? 2 : 0), y: mouse.y))
            drawing.draw(brain, 1.0 / 30)
        }
        start(&brain)
        var column = 0, acts: [String] = [], farthest: CGFloat = 0, at = brain.body
        for i in 0..<(30 * 14) {
            brain.update(1.0 / 30, mouse: CGPoint(x: mouse.x + (i % 2 == 0 ? 2 : 0), y: mouse.y))
            drawing.draw(brain, 1.0 / 30)
            farthest = max(farthest, hypot(brain.body.x - at.x, brain.body.y - at.y))
            at = brain.body
            if acts.last != "\(brain.act)" {
                acts.append("\(brain.act)")
            }
            guard column < shots, Double(i) / 30 >= Double(column + 1) * every else {
                continue
            }
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(column) * (size.width * scale).rounded(.down), y: CGFloat(moves.count - 1 - row) * size.height * scale)
            ctx.clip(to: CGRect(x: 0, y: 0, width: size.width * scale - 2, height: size.height * scale - 2))
            ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.scaleBy(x: scale, y: scale)
            drawing.layer.render(in: ctx)
            ctx.restoreGState()
            column += 1
        }
        print("\(name): \(acts.joined(separator: " ")), \(brain.bugs.count) flies left, at most \(Int(farthest)) pt a frame")
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--pet-moves-test") ?? "/tmp/moves.png")
    exit(0)
}

// Everything she weaves while you type, half done and finished, and one from start to end: --pet-weave-test file.png
if CommandLine.arguments.contains("--pet-weave-test") {
    _ = NSApplication.shared
    let cell = CGSize(width: 300, height: 190), scale: CGFloat = 1.5, columns = 6, all = PetWeaving.Picture.all
    let steps: [(Int, Double)] = all.indices.flatMap { [($0, -0.55), ($0, 0.5)] } + [(4, -0.1), (4, -0.25), (4, -0.7), (4, 0.08), (4, 1.5), (4, 1.75)]
    let rows = (steps.count + columns - 1) / columns
    let ctx = CGContext.rgba(width: Int(cell.width * scale) * columns, height: Int(cell.height * scale) * rows)!
    var slowest = 0.0
    for (n, (which, until)) in steps.enumerated() {
        let weaving = PetWeaving(size: 1.2, only: which)
        var i = 0, done: Double?
        // Below 0 it's how much of it, above it's seconds after the last stitch.
        while i < 900 {
            i += 1
            let typed = until < 0 && Double(i / 4) >= -until * 60 ? 0 : i % 4 == 0 ? 1 : 0
            let began = CACurrentMediaTime()
            weaving.update(1.0 / 30, keys: typed, weaving: true, centre: CGPoint(x: 185, y: 90), paw: CGPoint(x: 114, y: 68))
            slowest = max(slowest, CACurrentMediaTime() - began)
            if weaving.proud || weaving.reeling {
                done = (done ?? 0) + 1.0 / 30
            }
            if let d = done, d >= until || until < 0 {
                break
            }
            if until < 0, Double(i / 4) >= -until * 60 + 2 {
                break
            }
        }
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: CGFloat(n % columns) * cell.width, y: CGFloat(rows - 1 - n / columns) * cell.height)
        ctx.clip(to: CGRect(origin: .zero, size: cell))
        ctx.setFillColor(CGColor(gray: (n / 2 + n / columns) % 2 == 0 ? 0.95 : 0.16, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: cell))
        weaving.layer.render(in: ctx)
        ctx.restoreGState()
    }
    print(String(format: "slowest frame %.1f ms", slowest * 1000))
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--pet-weave-test") ?? "/tmp/weave.png")
    exit(0)
}

// The pet's home as it grows, and what she does there: --pet-home-test file.png
if CommandLine.arguments.contains("--pet-home-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 1512, height: 949), cell = CGSize(width: 460, height: 260), scale: CGFloat = 1.4, columns = 4
    let scenes: [(String, CGFloat, CGFloat?, Int, Double, (inout PetBrain) -> Void)] = [
        ("starting", 0, 185, 0, 1.6, { $0.visitHome() }), ("first bed", 0.34, 185, 0, 4, { $0.visitHome() }),
        ("working", 0.6, 185, 0, 2.2, { $0.visitHome() }), ("finishing", 0.97, 185, 0, 4, { $0.visitHome() }),
        ("at home", 1, 185, 0, 4, { $0.nap() }), ("with food", 1, 185, 5, 2.5, { $0.nap() }),
        ("no notch", 1, nil, 2, 3, { $0.nap() }), ("empty", 1, 185, 3, 0.1, { _ in }),
        ("asleep", 1, 185, 2, 90, { $0.nap() }), ("up", 1, 185, 1, -1, { $0.look() }),
        ("peek", 1, 185, 1, -3, { $0.look() }), ("leaving", 1, 185, 1, 2.2, { $0.sendHome() }),
    ]
    let rows = (scenes.count + columns - 1) / columns
    let ctx = CGContext.rgba(width: Int(cell.width * scale) * columns, height: Int(cell.height * scale) * rows)!
    var slowest = 0.0
    for (n, (name, built, notch, larder, after, start)) in scenes.enumerated() {
        var mouse = CGPoint(x: 1000, y: 500)
        let home = PetHome(center: 756, top: size.height, notch: notch, size: 1.2, built: built, larder: larder)
        var brain = PetBrain(in: CGRect(origin: .zero, size: size), mouse: mouse, size: 1.2, home: home)
        brain.hasIdeas = false
        let drawing = PetDrawing(size: 1.2)
        brain.onEvent = { drawing.show($0) }
        drawing.reset(to: brain)
        func step(_ still: Bool = false) {
            mouse.x += still ? 0 : brain.time.truncatingRemainder(dividingBy: 0.07) > 0.035 ? 1 : -1
            brain.update(1.0 / 30, mouse: mouse)
            let began = CACurrentMediaTime()
            drawing.draw(brain, 1.0 / 30)
            slowest = max(slowest, CACurrentMediaTime() - began)
        }
        (0..<120).forEach { _ in step() }
        start(&brain)
        if after < 0 {
            var left = 600
            while left > 0, brain.act != .peek || brain.time < -after {
                step()
                left -= 1
            }
        } else {
            (0..<Int(after * 30)).forEach { _ in step(after > 60) }
        }
        print("\(name): \(brain.act), \(Int((brain.home?.built ?? 0) * 100)) %, at \(Int(brain.body.x)),\(Int(brain.body.y))")
        let dark = (n + n / columns) % 2 == 1
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(n % columns) * cell.width * scale, y: CGFloat(rows - 1 - n / columns) * cell.height * scale)
        ctx.scaleBy(x: scale, y: scale)
        ctx.clip(to: CGRect(origin: .zero, size: cell))
        ctx.setFillColor(CGColor(gray: dark ? 0.16 : 0.95, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: cell))
        ctx.setFillColor(CGColor(gray: dark ? 0.24 : 0.86, alpha: 1))
        ctx.fill(CGRect(x: 0, y: cell.height - 33, width: cell.width, height: 33))
        ctx.saveGState()
        ctx.translateBy(x: cell.width / 2 - 756, y: cell.height - 33 - size.height)
        drawing.layer.render(in: ctx)
        ctx.restoreGState()
        if notch != nil {
            // The screen has a hole here, so it covers everything.
            ctx.setFillColor(.black)
            ctx.addPath(CGPath(roundedRect: CGRect(x: cell.width / 2 - 92.5, y: cell.height - 32, width: 185, height: 60), cornerWidth: 9, cornerHeight: 9, transform: nil))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }
    print(String(format: "slowest frame %.1f ms", slowest * 1000))
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--pet-home-test") ?? "/tmp/home.png")
    exit(0)
}

// Hours of random use in a few seconds: the pet must never get stuck, leave the screen or lose its numbers.
if CommandLine.arguments.contains("--pet-soak-test") {
    var seen: [String: Int] = [:], trail: [String] = [], problems = 0, neverIn = 0, finished = 0
    for energy in PetEnergy.allCases {
        for size in PetSize.allCases {
            for (calm, screen) in [(false, CGSize(width: 1512, height: 949)), (false, CGSize(width: 800, height: 575)), (true, CGSize(width: 1512, height: 949))] {
                let bounds = CGRect(origin: .zero, size: screen)
                var mouse = CGPoint(x: screen.width / 2, y: screen.height / 2), goal = mouse, pause = 0.0, typing = 0.0
                // With a notch, without one, and with no home at all.
                let homeless = (PetEnergy.allCases.firstIndex(of: energy)! + PetSize.allCases.firstIndex(of: size)!) % 3 == 0
                let home = homeless ? nil : PetHome(center: screen.width / 2, top: screen.height, notch: screen.width > 1000 ? 185 : nil, size: size.scale, built: 0, larder: 0)
                var brain = PetBrain(in: bounds, mouse: mouse, size: size.scale, home: home)
                brain.energy = energy
                brain.calm = calm
                var away = 0.0, away0 = 0.0
                var window = CGRect(x: 200, y: 100, width: 500, height: 300)
                var gaming = 0.0
                let board = PetBrain.Ledge(id: 2, frame: CGRect(x: screen.width / 2 - 200, y: 60, width: 400, height: 380))
                brain.ledges = { (gaming > 0 ? [board] : []) + (window.isEmpty ? [] : [PetBrain.Ledge(id: 1, frame: window)]) }
                brain.seat = { gaming > 0 ? board : nil }
                var inAct = 0.0, last = brain.act, restless = 0.0, hungry = 0.0, flies = 0
                for _ in 0..<(30 * 60 * 40) {
                    let dt = 1.0 / 30
                    pause -= dt
                    typing -= dt
                    gaming = Int.random(in: 0..<20000) == 0 ? 120 : gaming - dt
                    if pause < 0 {
                        goal = CGPoint(x: .random(in: 0...screen.width), y: .random(in: 0...screen.height))
                        pause = Int.random(in: 0..<12) == 0 ? 70 : .random(in: 0.3...9)
                        typing = Int.random(in: 0..<4) == 0 ? .random(in: 1...12) : 0
                        if Int.random(in: 0..<8) == 0 {
                            window = Bool.random() ? .zero : CGRect(x: .random(in: -300...900), y: .random(in: -200...500), width: 500, height: 300)
                        }
                    }
                    mouse.x += (goal.x - mouse.x) * 0.15
                    mouse.y += (goal.y - mouse.y) * 0.15
                    if brain.act == .sleep, inAct > 90 {
                        brain.tap()
                    }
                    let feeds = Int.random(in: 0..<9) == 0
                    switch Int.random(in: 0..<6000) {
                    case 0, 1: brain.grab()
                    case 2...40: brain.release()
                    case 41...50: brain.tap()
                    case 63...70: _ = brain.load()
                    case 51...62 where feeds: (0...Int.random(in: 0...9)).forEach { _ in brain.feed(at: CGPoint(x: .random(in: 0...screen.width), y: .random(in: 0...screen.height))) }
                    default: break
                    }
                    if Int.random(in: 0..<900) == 0 {
                        brain.click(at: mouse, level: .random(in: 1...5))
                    }
                    if Int.random(in: 0..<9000) == 0 {
                        brain.celebrate()
                    }
                    if Int.random(in: 0..<9000) == 0 {
                        brain.visitHome()
                    }
                    // Sent home, and called back before or after she's in.
                    if away > 0 {
                        away -= dt
                        if away <= 0 {
                            neverIn += brain.gone || away0 < 8 ? 0 : 1
                            brain.comeBack()
                        }
                    } else if Int.random(in: 0..<20000) == 0, !homeless, !calm {
                        away0 = .random(in: 0.2...12)
                        away = away0
                        brain.sendHome()
                    }
                    brain.update(dt, mouse: mouse, keys: typing > 0 && Int.random(in: 0..<4) == 0 ? 1 : 0)
                    inAct = brain.act == last ? inAct + dt : 0
                    if brain.act != last {
                        trail = (trail + ["\(brain.act)"]).suffix(14)
                        seen["\(brain.act)", default: 0] += 1
                    }
                    // Changing its mind many times a second.
                    restless = max(0, restless - dt) + (brain.act == last ? 0 : 0.5)
                    let flickers = restless > 4
                    hungry = brain.bugs.isEmpty || brain.bugs.count < flies || brain.act == .sleep || brain.act == .held || brain.act == .aim ? 0 : hungry + dt
                    flies = brain.bugs.count
                    last = brain.act
                    let p = brain.body, loose = brain.airborne || brain.onWeb || [.peek, .leave].contains(brain.act), room = loose ? 60 + 70 * size.scale : 1
                    let lost = !p.x.isFinite || !p.y.isFinite || !bounds.insetBy(dx: loose ? -60 : -1, dy: -room).contains(p)
                    let stuck = inAct > 60 && ![.sit, .perch, .sleep, .type, .hang, .held, .aim].contains(brain.act) && !(brain.act == .leave && away > 0) || hungry > 90
                    if lost || stuck || flickers {
                        problems += 1
                        if problems < 12 {
                            print("\(lost ? "lost" : stuck ? "stuck" : "flickers"): \(brain.act) at \(p), \(energy) \(size) calm \(calm) \(screen), after \(trail.joined(separator: " ")), \(brain.flight.map { "\($0)" } ?? "")")
                        }
                        if stuck {
                            inAct = 0
                            hungry = 0
                        }
                    }
                }
                finished += brain.home?.finished == true ? 1 : 0
            }
        }
    }
    print("\(finished) homes finished, \(neverIn) times she didn't make it in")
    print(seen.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    print("\(problems) problems in 18 simulated hours")
    exit(problems == 0 ? 0 : 1)
}

// Shoots the pet across a screen with two windows on it, nine pictures a shot: --pet-shot-test file.png [scale]
if CommandLine.arguments.contains("--pet-shot-test") {
    _ = NSApplication.shared
    let size = CGSize(width: 1400, height: 860), scale = CGFloat(argument(after: "--pet-shot-test", 2).flatMap(Double.init) ?? 0.4)
    let windows = [CGRect(x: 820, y: 330, width: 420, height: 300), CGRect(x: 160, y: 120, width: 360, height: 240)]
    let pulls: [(String, CGVector)] = [("flat out", CGVector(dx: -330, dy: -190)), ("straight up", CGVector(dx: 20, dy: -400)), ("gentle", CGVector(dx: -60, dy: -70)), ("down left", CGVector(dx: 260, dy: 120))]
    // Seconds before and after letting go.
    let times = [-0.75, -0.02, 0.05, 0.15, 0.4, 0.8, 1.5, 2.6, 4.2]
    let ctx = CGContext.rgba(width: Int(size.width * scale) * 3, height: Int(size.height * scale) * 3 * pulls.count)!
    for (row, (name, pull)) in pulls.enumerated() {
        var mouse = CGPoint(x: 560, y: 480)
        var brain = PetBrain(in: CGRect(origin: .zero, size: size), mouse: mouse)
        brain.hasIdeas = false
        brain.ledges = { windows.enumerated().map { PetBrain.Ledge(id: $0.offset, frame: $0.element) } }
        let drawing = PetDrawing()
        var told: [String] = []
        brain.onEvent = { event in
            drawing.show(event)
            if case .thud(let p, let force) = event {
                told.append(String(format: "%d,%d (%.2f)", Int(p.x), Int(p.y), force))
            }
        }
        drawing.reset(to: brain)
        for i in 0..<300 {
            brain.update(1.0 / 60, mouse: CGPoint(x: mouse.x + (i % 2 == 0 ? 2 : 0), y: mouse.y))
            drawing.draw(brain, 1.0 / 60)
        }
        mouse = brain.body
        brain.update(1.0 / 60, mouse: mouse)
        print("\(name): loaded \(brain.load())", terminator: "")
        let start = mouse
        var shots = 0, acts: [String] = [], slowest = 0.0
        for i in 0..<(60 * 6) {
            let t = Double(i) / 60 - 1
            let s = CGFloat(min(1, max(0, (t + 0.85) / 0.6)))
            mouse = CGPoint(x: start.x + pull.dx * s, y: start.y + pull.dy * s)
            if i == 60 {
                brain.release()
            }
            brain.update(1.0 / 60, mouse: mouse)
            let began = CACurrentMediaTime()
            drawing.draw(brain, 1.0 / 60)
            CATransaction.flush()
            slowest = max(slowest, CACurrentMediaTime() - began)
            if acts.last != "\(brain.act)" {
                acts.append("\(brain.act)")
            }
            guard shots < times.count, t >= times[shots] else {
                continue
            }
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(shots % 3) * (size.width * scale).rounded(.down), y: CGFloat(pulls.count * 3 - 1 - row * 3 - shots / 3) * (size.height * scale).rounded(.down))
            ctx.clip(to: CGRect(x: 0, y: 0, width: size.width * scale - 3, height: size.height * scale - 3))
            ctx.setFillColor(CGColor(gray: 0.86, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.scaleBy(x: scale, y: scale)
            for w in windows.reversed() {
                ctx.setFillColor(CGColor(gray: 1, alpha: 1))
                ctx.setStrokeColor(CGColor(gray: 0.55, alpha: 1))
                ctx.setLineWidth(2)
                ctx.addRect(w)
                ctx.drawPath(using: .fillStroke)
            }
            drawing.layer.render(in: ctx)
            ctx.restoreGState()
            shots += 1
        }
        print(", \(acts.joined(separator: " ")), hit \(told.joined(separator: " ")), slowest frame \(String(format: "%.1f", slowest * 1000)) ms")
    }
    writePNG(ctx.makeImage().map { NSBitmapImageRep(cgImage: $0) }, to: argument(after: "--pet-shot-test") ?? "/tmp/shots.png")
    exit(0)
}

// Plays a scene with the desk pet and writes its frames, fifteen a second: --pet-film folder
if let folder = argument(after: "--pet-film") {
    _ = NSApplication.shared
    let size = CGSize(width: 900, height: 500)
    let arrow = CGMutablePath()
    arrow.addLines(between: [(0, 0), (0, -19), (4.5, -15), (7.5, -22), (10.5, -20.5), (7.6, -14), (13.5, -13.5)].map { CGPoint(x: $0.0, y: $0.1) })
    arrow.closeSubpath()
    // Where the pointer heads, from when.
    let stops: [(Double, CGPoint)] = [(0, CGPoint(x: 90, y: 200)), (42.5, CGPoint(x: 660, y: 180))]
    var mouse = stops[0].1
    var brain = PetBrain(in: CGRect(origin: .zero, size: size), mouse: mouse, size: 1.15)
    brain.hasIdeas = false
    let drawing = PetDrawing(size: 1.15)
    brain.onEvent = { drawing.show($0) }
    drawing.reset(to: brain)
    var cues: [(Double, (inout PetBrain) -> Void)] = [
        (7.6, { $0.hunt(by: .web, flies: 5) }), (17, { $0.walkTheLine() }), (21, { $0.hunt(by: .zips, flies: 4) }), (25, { $0.hangOut() }),
    ]
    var acts: [PetBrain.Act] = [], file = 0
    for i in 0..<(46 * 30) {
        let t = Double(i) / 30
        let goal = stops.last { $0.0 <= t }!.1
        mouse.x += (goal.x - mouse.x) * 0.16 + (i % 2 == 0 ? 1.5 : -1.5)
        mouse.y += (goal.y - mouse.y) * 0.16
        // Picked up, swung about and left hanging, then clicked to come down.
        if t > 39.5, t < 42.5 {
            let s = t - 39.5
            mouse = CGPoint(x: 480 - 230 * sin(s * 1.7) * min(1, s), y: 300 + 80 * min(1, s))
            if brain.act != .held {
                brain.grab()
            }
        } else if brain.act == .held {
            brain.release()
        }
        if i == Int(44.2 * 30) {
            brain.tap()
        }
        if let cue = cues.first, t >= cue.0, brain.act == .sit {
            cues.removeFirst()
            cue.1(&brain)
        }
        brain.update(1.0 / 30, mouse: mouse, keys: t > 2.5 && t < 8 && i % 2 == 0 ? 1 : 0)
        drawing.draw(brain, 1.0 / 30)
        if acts.last != brain.act {
            acts.append(brain.act)
            print(String(format: "%5.1f s  %@", t, "\(brain.act)"))
        }
        guard i % 2 == 0 else {
            continue
        }
        let ctx = CGContext.rgba(width: Int(size.width), height: Int(size.height))!
        ctx.setFillColor(Ink.hex(0xF4F1EA))
        ctx.fill(CGRect(origin: .zero, size: size))
        drawing.layer.render(in: ctx)
        ctx.translateBy(x: mouse.x, y: mouse.y)
        ctx.addPath(arrow)
        ctx.setFillColor(ComicBurst.ink)
        ctx.setStrokeColor(ComicBurst.white)
        ctx.setLineWidth(1.6)
        ctx.drawPath(using: .fillStroke)
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(String(format: "%04d.png", file)))
        file += 1
    }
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
    // Hidden, it's only see-through, and its buttons still notice the pointer.
    bar.show()
    let shown = bar.tipAppears(revealed: true), hidden = bar.tipAppears(revealed: false)
    print("tooltip with the toolbar shown: \(shown), hidden: \(hidden)")
    bar.hide()
    if !shown || hidden {
        exit(1)
    }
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
