import CoreGraphics
import Foundation

/// How often the pet comes up with something by itself.
enum PetEnergy: String, CaseIterable {
    case calm, playful, wild

    var title: String {
        switch self {
        case .calm: return "Calm"
        case .playful: return "Playful"
        case .wild: return "Wild"
        }
    }

    /// Seconds of sitting around before the next idea.
    var rest: ClosedRange<Double> {
        switch self {
        case .calm: return 40...80
        case .playful: return 9...20
        case .wild: return 2.5...6
        }
    }

    /// How far the pointer can get before it comes along.
    var leash: CGFloat {
        switch self {
        case .calm: return 520
        case .playful: return 360
        case .wild: return 300
        }
    }
}

enum PetSize: String, CaseIterable {
    case small, medium, large

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small: return 0.8
        case .medium: return 1.15
        case .large: return 1.7
        }
    }
}

/// The web it spins in a corner to sleep in, strand by strand.
struct PetWeb {
    struct Strand {
        let from: CGPoint, to: CGPoint, bend: CGPoint
        let length: CGFloat
    }

    let corner: CGPoint
    let hub: CGPoint
    let strands: [Strand]
    let length: CGFloat
    /// How much of it is spun, in points of thread.
    var spun: CGFloat = 0
    /// Seconds since the pet left it.
    var empty = 0.0
    static let keepFor = 40.0

    /// `side` is -1 for the left corner, 1 for the right one.
    init(corner: CGPoint, side: CGFloat, reach: CGFloat) {
        self.corner = corner
        let spokes = 5
        let lengths: [CGFloat] = [1.08, 0.94, 0.88, 0.96, 1.12]
        func point(_ spoke: Int, _ share: CGFloat) -> CGPoint {
            let a = CGFloat(spoke) / CGFloat(spokes - 1) * .pi / 2
            let r = reach * lengths[spoke] * share
            return CGPoint(x: corner.x - side * cos(a) * r, y: corner.y - sin(a) * r)
        }
        hub = point(2, 0.62)
        var all: [Strand] = []
        func add(_ a: CGPoint, _ b: CGPoint, sag: CGFloat) {
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let bend = CGPoint(x: mid.x + (corner.x - mid.x) * sag, y: mid.y + (corner.y - mid.y) * sag)
            all.append(Strand(from: a, to: b, bend: bend, length: hypot(b.x - a.x, b.y - a.y)))
        }
        // Spokes out and back, then rings from the outside in, each starting where the last one ended.
        for i in 0..<spokes {
            i % 2 == 0 ? add(corner, point(i, 1), sag: 0) : add(point(i, 1), corner, sag: 0)
        }
        for (ring, share) in ([0.97, 0.8, 0.63, 0.46, 0.29] as [CGFloat]).enumerated() {
            for i in 0..<spokes - 1 {
                let a = ring % 2 == 0 ? spokes - 1 - i : i, b = ring % 2 == 0 ? a - 1 : a + 1
                add(point(a, share), point(b, share), sag: 0.2)
            }
        }
        strands = all
        length = all.reduce(0) { $0 + $1.length }
    }

    var done: Bool { spun >= length }

    /// What's spun so far, and where the thread is being laid.
    func path() -> (path: CGPath, tip: CGPoint) {
        let path = CGMutablePath()
        var left = spun, tip = corner
        for s in strands {
            guard left > 0 else {
                break
            }
            let t = min(1, left / s.length)
            // The first part of a curve is a curve itself.
            let bend = CGPoint(x: s.from.x + (s.bend.x - s.from.x) * t, y: s.from.y + (s.bend.y - s.from.y) * t)
            let far = CGPoint(x: s.bend.x + (s.to.x - s.bend.x) * t, y: s.bend.y + (s.to.y - s.bend.y) * t)
            tip = CGPoint(x: bend.x + (far.x - bend.x) * t, y: bend.y + (far.y - bend.y) * t)
            path.move(to: s.from)
            path.addQuadCurve(to: tip, control: bend)
            left -= s.length
        }
        return (path, tip)
    }
}

/// Decides what the desk pet does and where it is. Knows nothing about drawing, so it can be run without a screen.
struct PetBrain {
    enum Act: Equatable {
        /// Coming down from the top of the screen on its thread.
        case arrive
        case sit, walk
        /// In the air, by leap or on a thread; see `flight`.
        case fly
        /// Low and wiggling, about to leap at something.
        case crouch
        case look, wave, stretch, dance
        /// Typing along on its own laptop.
        case type
        /// Watching a fly, then chewing it.
        case stalk, munch
        /// Catching one with a thread.
        case cast
        case enjoy
        /// Picked up, on a thread from your pointer.
        case held
        /// Where you put her, on a thread from the top of the screen. She stays until you click her.
        case hang
        case panic, dizzy
        case perch
        case spin, sleep
    }

    enum Event {
        case word(String), heart, snore, dust, confetti, tap, smoke, flame, nom, fwip, boop
    }

    struct Flight {
        let from: CGPoint, to: CGPoint
        let height: CGFloat
        let duration: Double
        /// Whole turns on the way.
        var turns: CGFloat = 0
        /// Set for a swing: what the thread is stuck to.
        var anchor: CGPoint?
        var then: Act
        var catches = false
        static let letGo: CGFloat = 0.78
    }

    struct Bug {
        let id: Int
        var position: CGPoint
        /// What it flutters around.
        var home: CGPoint
        /// One she thought up herself, which comes to her.
        var lured = false
        var age = 0.0
        let seed = Double.random(in: 0...10)
    }

    struct Ledge: Equatable {
        let id: Int
        let frame: CGRect
    }

    private(set) var act = Act.arrive
    private(set) var time = 0.0
    /// Where its feet are, and how high it is above there.
    private(set) var ground: CGPoint
    private(set) var height: CGFloat = 0
    private(set) var velocity = CGVector.zero
    private(set) var flight: Flight?
    private(set) var bugs: [Bug] = []
    /// The one she's after.
    private var prey: Int?
    private var bug: Bug? { bugs.first { $0.id == prey } }
    private var bugCount = 0
    static let mostBugs = 8
    /// A thread on its way to a fly, or back with it.
    private(set) var catching: (id: Int, from: CGPoint, time: Double)?
    private var untilCast = 1.0
    /// How many flies are in her belly. It goes down with time.
    private(set) var full = 0.0
    private var burped = false
    private var untilBurp: Double?
    /// Seconds left of chewing, while she hangs somewhere.
    private(set) var chewing = 0.0

    /// Keys a second, smoothed, and how many since you last stopped.
    private(set) var tempo = 0.0
    private(set) var streak = 0
    private var typingOnThread = false
    var typing: Bool { act == .type || (act == .hang && typingOnThread) }
    /// You stopped in the middle of something.
    var thinking: Bool { typing && sinceKey > 1.1 }
    private var untilSmoke = 0.0
    static let fast = 5.5, blazing = 8.0
    private(set) var web: PetWeb?
    private(set) var gaze: CGPoint
    private(set) var ledge: Ledge?
    /// Goes up with each key you press, so its paws can keep time.
    private(set) var taps = 0
    /// What her own thread is stuck to, where you left her.
    private(set) var pin: CGPoint?
    /// Seconds left of celebrating on her thread.
    private(set) var cheer = 0.0
    private(set) var threadFrom: CGPoint?

    let size: CGFloat
    var energy = PetEnergy.playful
    /// For Reduce Motion: it walks, and leaves out the acrobatics.
    var calm = false
    var hasIdeas = true
    var onEvent: ((Event) -> Void)?
    /// Windows it could sit on, front first.
    var ledges: () -> [Ledge] = { [] }

    /// Somewhere she'd rather sit than next to the pointer, such as on top of a game you're playing.
    var seat: () -> Ledge? = { nil }

    static let napAfter = 25.0

    private let bounds: CGRect
    private var landing: CGFloat
    private var lastMouse: CGPoint
    private var mouseSpeed: CGFloat = 0
    private var stillFor = 0.0
    private var sinceKey = 60.0
    private var keyHeat = 0.0
    private var lastKeys = 0
    private var rope = (at: CGPoint.zero, speed: CGVector.zero, length: CGFloat(0), end: CGPoint.zero)
    private var loved = false
    private var wakeful = 0.0
    /// Seconds left of being half awake after a poke. Another one in that time gets her up.
    private(set) var stirred = 0.0
    private var farFor = 0.0
    private var coveredFor = 0.0
    private var untilIdea = 4.0
    private var lastIdea = -1
    private var circled: CGFloat = 0
    private var ledgeCheck = 0.0
    /// Where a walk goes. Without one, it follows the pointer.
    private var goal: (point: CGPoint, then: Act)?
    private var pouncing = false

    /// From its feet to the middle of its body.
    var lift: CGFloat { 23 * size }
    var body: CGPoint { CGPoint(x: ground.x, y: ground.y + lift + height) }
    var airborne: Bool { act == .fly || act == .arrive || dangling }
    var dangling: Bool { act == .held || pin != nil }
    /// Asleep or put somewhere, she doesn't come along to another display.
    var staysPut: Bool { act == .sleep || dangling }
    var onWeb: Bool {
        guard let web = web else {
            return false
        }
        guard !dangling else {
            return false
        }
        return act == .spin || act == .sleep || hypot(body.x - web.corner.x, body.y - web.corner.y) < 190 * size
    }

    /// How far it's through its flight, 0 to 1.
    var flown: CGFloat {
        flight.map { CGFloat(min(1, time / $0.duration)) } ?? 0
    }

    init(in bounds: CGRect, mouse: CGPoint, size: CGFloat = 1.2) {
        self.bounds = bounds
        self.size = size
        lastMouse = mouse
        gaze = mouse
        let x = min(max(mouse.x + 170, bounds.minX + 90), bounds.maxX - 90)
        ground = CGPoint(x: x, y: bounds.maxY + 50)
        threadFrom = CGPoint(x: x, y: bounds.maxY)
        landing = min(max(mouse.y - 60, bounds.minY + 60), bounds.maxY - 260)
    }

    private mutating func enter(_ new: Act) {
        act = new
        time = 0
        threadFrom = nil
        if new != .hang, new != .sleep {
            pin = nil
            cheer = 0
        }
        typingOnThread = false
        chewing = 0
        if new != .cast {
            catching = nil
        }
        if new != .enjoy, new != .fly {
            loved = false
        }
        if new != .fly {
            flight = nil
            height = 0
        }
        if ![.perch, .wave, .look, .type, .dance, .enjoy, .stretch].contains(new) {
            ledge = nil
        }
        if new == .sit {
            untilIdea = .random(in: energy.rest)
        }
    }

    // MARK: Getting about

    private func inside(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, bounds.minX + 50), bounds.maxX - 50), y: min(max(p.y, bounds.minY + 12), bounds.maxY - 90))
    }

    /// Next to the pointer, on the side it comes from, so it isn't on top of what you're looking at.
    private func beside(_ p: CGPoint) -> CGPoint {
        var side: CGFloat = ground.x < p.x ? -1 : 1
        if !(bounds.minX + 60...bounds.maxX - 60).contains(p.x + side * 135) {
            side = -side
        }
        return inside(CGPoint(x: p.x + side * 135, y: p.y - 70))
    }

    private mutating func leap(to p: CGPoint, height: CGFloat? = nil, turns: CGFloat = 0, then: Act, catches: Bool = false) {
        let d = hypot(p.x - ground.x, p.y - ground.y)
        // Not so high that it leaves the screen.
        let room = bounds.maxY - lift - 30 * size - max(ground.y, p.y)
        enter(.fly)
        flight = Flight(from: ground, to: p, height: min(height ?? 46 + d * 0.24, max(16, room)), duration: 0.42 + Double(d) / 1500,
                        turns: turns, then: then, catches: catches)
        onEvent?(.dust)
    }

    /// Gets there in style: a swing for a long way, a leap for a short one. Or on foot.
    private mutating func travel(to p: CGPoint, then: Act) {
        let d = hypot(p.x - ground.x, p.y - ground.y)
        guard !calm else {
            enter(.walk)
            goal = (p, then)
            return
        }
        let room = bounds.maxY - max(ground.y, p.y)
        guard d > 360, abs(p.x - ground.x) > d * 0.55, room > 190 else {
            leap(to: p, turns: d > 260 && Bool.random() ? (p.x > ground.x ? -1 : 1) : 0, then: then)
            return
        }
        enter(.fly)
        let anchor = CGPoint(x: ground.x + (p.x - ground.x) * 0.5, y: bounds.maxY)
        flight = Flight(from: ground, to: p, height: 70, duration: min(1.7, 0.75 + Double(d) / 1500),
                        turns: p.x > ground.x ? -1 : 1, anchor: anchor, then: then)
        onEvent?(.fwip)
    }

    private mutating func flyOn() {
        guard let f = flight else {
            return
        }
        let t = flown
        let rest = CGPoint(x: f.to.x - f.from.x, y: f.to.y - f.from.y)
        guard let anchor = f.anchor else {
            ground = CGPoint(x: f.from.x + rest.x * t, y: f.from.y + rest.y * t)
            height = 4 * f.height * t * (1 - t)
            return
        }
        // A pendulum from where it was, bent towards where it's going.
        let hang = CGPoint(x: anchor.x, y: anchor.y - lift)
        let dx = f.from.x - hang.x, dy = f.from.y - hang.y
        let length = hypot(dx, dy), start = atan2(dx, -dy), end = -start
        let eased = (1 - cos(.pi * t)) / 2
        let a = start + (end - start) * eased
        let finish = CGPoint(x: hang.x + length * sin(end), y: hang.y - length * cos(end))
        let pull = t * t * (3 - 2 * t)
        ground = CGPoint(x: hang.x + length * sin(a) + (f.to.x - finish.x) * pull,
                         y: max(bounds.minY - lift * 0.4, hang.y - length * cos(a) + (f.to.y - finish.y) * pull))
        let free = max(0, (t - Flight.letGo) / (1 - Flight.letGo))
        height = 4 * f.height * free * (1 - free)
        threadFrom = t < Flight.letGo ? anchor : nil
    }

    private mutating func land() {
        guard let f = flight else {
            return
        }
        ground = f.to
        onEvent?(.dust)
        if pouncing {
            pouncing = false
            onEvent?(.word(["GOTCHA!", "BOO!", "HA!"].randomElement()!))
            enter(.enjoy)
            return
        }
        let perch = ledge
        enter(f.then)
        if f.then == .perch {
            ledge = perch
        }
    }

    // MARK: Living

    /// `keys` is how many keys were pressed since the last time, whichever they were.
    mutating func update(_ dt: Double, mouse: CGPoint, keys: Int = 0) {
        let before = body
        time += dt
        senses(dt, mouse: mouse, keys: keys)
        fliesAbout(dt)
        digest(dt)
        let away = hypot(mouse.x - body.x, mouse.y - body.y)

        switch act {
        case .arrive:
            threadFrom = CGPoint(x: ground.x, y: bounds.maxY)
            let left = ground.y - landing
            ground.y -= CGFloat(dt) * min(680, max(110, left * 5))
            if left <= 4 {
                ground.y = landing
                onEvent?(.dust)
                enter(calm ? .sit : .wave)
            }
        case .sit:
            sit(dt, mouse: mouse, away: away)
        case .walk:
            walk(dt, mouse: mouse, away: away)
        case .fly:
            flyOn()
            if let f = flight, f.catches, flown > 0.5, let b = bug {
                eat(b.id)
            }
            if flown >= 1 {
                land()
            }
        case .crouch:
            if let bug = bug {
                gaze = bug.position
            }
            if time > 0.75 {
                pounce(mouse)
            }
        case .look:
            gaze = CGPoint(x: body.x + 300 * CGFloat(sin(time * 2.6)), y: body.y + 60 * CGFloat(cos(time * 1.7)))
            finish(after: 2.6)
        case .wave:
            if time - dt <= 0.3, time > 0.3 {
                onEvent?(.word(["HI!", "YO!", "HEY!"].randomElement()!))
            }
            finish(after: 1.9)
        case .stretch:
            finish(after: 1.7)
        case .dance:
            if Int(time / 0.4) != Int((time - dt) / 0.4) {
                onEvent?(.confetti)
            }
            finish(after: 4.2)
        case .type:
            workHard(dt, keys: keys)
            if sinceKey > 4.5 || away > energy.leash * 2 || !bugs.isEmpty {
                let seat = ledge
                if streak >= 120, bugs.isEmpty {
                    onEvent?(.word(["PHEW!", "DONE?", "NICE!"].randomElement()!))
                    enter(.stretch)
                } else {
                    enter(seat == nil ? .sit : .perch)
                }
                ledge = seat
                streak = 0
            }
        case .stalk:
            stalk(dt)
        case .munch:
            finish(after: bugs.isEmpty ? 1.5 : 0.9)
        case .cast:
            if reel(dt) {
                enter(.munch)
            }
        case .enjoy:
            if loved, Int(time / 0.3) != Int((time - dt) / 0.3) {
                onEvent?(.heart)
            }
            finish(after: 1.5)
        case .held:
            let hand = CGPoint(x: min(max(mouse.x, bounds.minX + 20), bounds.maxX - 20), y: min(max(mouse.y, bounds.minY + 60), bounds.maxY))
            dangle(dt, from: hand, drag: 2.4)
        case .hang:
            hang(dt)
        case .panic:
            finish(after: 0.9)
        case .dizzy:
            finish(after: 2.6)
        case .perch:
            perch(dt, away: away)
        case .spin:
            web?.spun += CGFloat(dt) * 360 * size
            if let web = web {
                if web.done {
                    settle(at: web.hub, dt)
                } else {
                    let tip = web.path().tip
                    ground = CGPoint(x: tip.x, y: tip.y - lift)
                    gaze = CGPoint(x: web.corner.x + (tip.x - web.corner.x) * 2, y: tip.y - 60)
                }
            }
            if stillFor < 0.1 {
                wake(dt, after: 1.2)
            }
        case .sleep:
            if let pin = pin {
                dangle(dt, from: pin, drag: 0.8)
            } else if let web = web {
                settle(at: web.hub, dt)
            }
            if stirred == 0, Int(time / 1.5) != Int((time - dt) / 1.5) {
                onEvent?(.snore)
            }
            // Only you can wake her, and it has to be her you click: she sleeps through the rest.
            stirred = max(0, stirred - dt)
        }
        if web != nil, !onWeb {
            web?.empty += dt
            if web!.empty > PetWeb.keepFor {
                web = nil
            }
        }
        let after = body, step = CGFloat(max(dt, 0.001))
        velocity = CGVector(dx: (after.x - before.x) / step, dy: (after.y - before.y) / step)
    }

    private mutating func senses(_ dt: Double, mouse: CGPoint, keys: Int) {
        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)
        mouseSpeed += (moved / CGFloat(max(dt, 0.001)) - mouseSpeed) * 0.3
        sinceKey = keys > 0 ? 0 : sinceKey + dt
        taps += keys
        lastKeys = keys
        // A key held down repeats faster than anyone types. That's no streak.
        tempo = tempo * exp(-dt / 1.2) + Double(keys) / 1.2
        if typing, tempo < 18 {
            let before = streak
            streak += keys
            cheerOn(from: before)
        }
        keyHeat = min(6, max(0, keyHeat - dt * 1.5) + Double(keys))
        stillFor = moved > 1 || keys > 0 ? 0 : stillFor + dt
        if act != .look, act != .stalk, act != .crouch, act != .cast {
            gaze = mouse
        }

        // Going round and round it with the pointer makes it dizzy.
        let a = CGPoint(x: lastMouse.x - body.x, y: lastMouse.y - body.y), b = CGPoint(x: mouse.x - body.x, y: mouse.y - body.y)
        let near = hypot(b.x, b.y)
        if near > 45, near < 330, moved > 1 {
            var turn = atan2(b.y, b.x) - atan2(a.y, a.x)
            turn -= (turn / (2 * .pi)).rounded() * 2 * .pi
            circled += turn
        }
        circled *= CGFloat(exp(-dt * 0.35))
        lastMouse = mouse

        guard [.sit, .walk, .perch, .look, .type].contains(act) else {
            return
        }
        if abs(circled) > 4.2 * .pi {
            circled = 0
            enter(.dizzy)
        }
    }

    private mutating func finish(after seconds: Double) {
        guard time > seconds else {
            return
        }
        let perch = ledge
        enter(perch == nil ? .sit : .perch)
        ledge = perch
    }

    private mutating func settle(at hub: CGPoint, _ dt: Double) {
        let ease = CGFloat(1 - exp(-dt * 5))
        let target = CGPoint(x: hub.x, y: hub.y - lift)
        ground.x += (target.x - ground.x) * ease
        ground.y += (target.y - ground.y) * ease
        if act == .spin, hypot(target.x - ground.x, target.y - ground.y) < 4 {
            enter(.sleep)
        }
    }

    private mutating func sit(_ dt: Double, mouse: CGPoint, away: CGFloat) {
        if let b = nearestBug() {
            go(after: b)
            return
        }
        if let seat = seat() {
            climb(onto: seat)
            return
        }
        // It waits for the pointer to settle a little before it comes along.
        farFor = away > energy.leash ? farFor + dt : 0
        if farFor > 0.25, mouseSpeed < 700 {
            farFor = 0
            if away > 480 || !onWeb && Int.random(in: 0..<3) == 0 {
                travel(to: beside(mouse), then: .sit)
            } else if onWeb {
                leap(to: beside(mouse), then: .sit)
            } else {
                goal = nil
                enter(.walk)
            }
            return
        }
        // Nobody likes a spider on what they're pointing at.
        coveredFor = away < 60 * size ? coveredFor + dt : 0
        if coveredFor > 1.2 {
            coveredFor = 0
            calm ? enter(.walk) : leap(to: beside(mouse), then: .sit)
            return
        }
        if stillFor > PetBrain.napAfter {
            nap()
            return
        }
        if keyHeat > 4, away < energy.leash * 2 {
            enter(.type)
            return
        }
        untilIdea -= dt
        if hasIdeas, !calm, untilIdea < 0, stillFor < 15 {
            haveIdea(away: away)
        }
    }

    private mutating func walk(_ dt: Double, mouse: CGPoint, away: CGFloat) {
        let target = goal?.point ?? beside(mouse)
        let dx = target.x - ground.x, dy = target.y - ground.y, left = hypot(dx, dy)
        let pace = min(goal == nil ? 520 : 700, max(120, left * 2.4)) * size
        if left > 1 {
            let step = min(left, pace * CGFloat(dt) * CGFloat(min(1, time / 0.2)))
            ground.x += dx / left * step
            ground.y += dy / left * step
        }
        if let g = goal, left < 6 {
            goal = nil
            enter(g.then)
        } else if goal == nil, left < 14 || !bugs.isEmpty {
            enter(.sit)
        } else if goal == nil, !calm, left > 620, mouseSpeed < 500 {
            travel(to: target, then: .sit)
        }
    }

    // MARK: Ideas

    private mutating func haveIdea(away: CGFloat) {
        let seat = ledges().first { l in
            l.frame.width > 260 && l.frame.maxY < bounds.maxY - 110 && l.frame.maxY > bounds.minY + 60
                && l.frame.maxX > bounds.minX + 120 && l.frame.minX < bounds.maxX - 120
        }
        let playmate = away > 130 && away < 460 && stillFor < 3
        let odds: [Double] = [2, 1.5, 1.4, 1.2, 2, 3, playmate ? 4 : 0, seat == nil ? 0 : 2.5]
        let allowed = odds.enumerated().map { $0.offset == lastIdea ? 0 : $0.element }
        var pick = Double.random(in: 0..<allowed.reduce(0, +)), idea = 0
        while pick >= allowed[idea], idea < allowed.count - 1 {
            pick -= allowed[idea]
            idea += 1
        }
        lastIdea = idea
        switch idea {
        case 0: enter(.look)
        case 1: enter(.wave)
        case 2: enter(.dance)
        case 3: enter(.stretch)
        case 4: flip()
        case 5: hunt()
        case 6: playPounce()
        default: seat.map { climb(onto: $0) }
        }
    }

    mutating func flip() {
        leap(to: ground, height: 105 * size, turns: Bool.random() ? 1 : -1, then: .sit)
    }

    mutating func hunt() {
        let side: CGFloat = body.x > bounds.midX ? -1 : 1
        release(Bug(id: 0, position: CGPoint(x: body.x + side * 260, y: min(body.y + 210, bounds.maxY - 30)), home: body, lured: true))
        prey = bugs.last?.id
        enter(.stalk)
    }

    mutating func playPounce() {
        pouncing = true
        enter(.crouch)
    }

    mutating func wave() {
        enter(.wave)
    }

    mutating func climb(onto seat: Ledge) {
        let x = min(max(self.seat() == seat ? seat.frame.maxX - 90 : lastMouse.x + 120, max(seat.frame.minX, bounds.minX) + 60), min(seat.frame.maxX, bounds.maxX) - 60)
        travel(to: CGPoint(x: x, y: seat.frame.maxY), then: .perch)
        ledge = seat
    }

    mutating func nap() {
        if let w = web, w.done {
            web?.empty = 0
            travel(to: CGPoint(x: w.hub.x, y: w.hub.y - lift), then: .sleep)
            return
        }
        let side: CGFloat = ground.x < bounds.midX ? -1 : 1
        let corner = CGPoint(x: side < 0 ? bounds.minX : bounds.maxX, y: bounds.maxY)
        web = PetWeb(corner: corner, side: side, reach: 185 * size)
        travel(to: CGPoint(x: corner.x - side * 10, y: corner.y - lift), then: .spin)
    }

    private mutating func wake(_ dt: Double, after enough: Double) {
        wakeful += dt
        guard wakeful > enough else {
            return
        }
        wakeful = 0
        // Half a web is no use to anyone.
        web?.empty = PetWeb.keepFor - 2
        leap(to: beside(lastMouse), then: .sit)
    }

    private mutating func wakeUp() {
        stirred = 0
        onEvent?(.word(["I'M UP!", "HUH?!", "WHAT?!"].randomElement()!))
        enter(pin == nil ? .stretch : .hang)
    }

    /// A touch while she's asleep. The first one only gets a grumble.
    mutating func poke() {
        guard act == .sleep else {
            return
        }
        if stirred > 0 {
            wakeUp()
        } else {
            stirred = 4
            onEvent?(.word(["MMH...", "5 MORE MIN", "NOT NOW"].randomElement()!))
        }
    }

    // MARK: Flies

    /// Lets one go where you say. She does the rest.
    mutating func feed(at p: CGPoint) {
        guard bugs.count < PetBrain.mostBugs else {
            return
        }
        let at = CGPoint(x: min(max(p.x, bounds.minX + 30), bounds.maxX - 30), y: min(max(p.y, bounds.minY + 30), bounds.maxY - 30))
        // A little up from the pointer, so you can see it.
        let home = CGPoint(x: at.x, y: min(at.y + 50, bounds.maxY - 50))
        release(Bug(id: 0, position: at, home: home))
    }

    private mutating func release(_ bug: Bug) {
        bugCount += 1
        bugs.append(Bug(id: bugCount, position: bug.position, home: bug.home, lured: bug.lured))
    }

    private func nearestBug() -> Bug? {
        bugs.min { hypot($0.position.x - body.x, $0.position.y - body.y) < hypot($1.position.x - body.x, $1.position.y - body.y) }
    }

    private mutating func fliesAbout(_ dt: Double) {
        for i in bugs.indices {
            bugs[i].age += dt
            let b = bugs[i]
            let caught = catching?.id == b.id || (b.id == prey && act == .fly && flight?.catches == true)
            guard !caught else {
                continue
            }
            let t = b.age + b.seed
            var want = CGPoint(x: b.home.x + CGFloat(cos(t * 1.7) + 0.5 * sin(t * 3.1)) * 46 * size, y: b.home.y + CGFloat(sin(t * 2.6)) * 30 * size)
            if act == .sleep {
                // Nothing to fear, so they come and bother her.
                let a = t * 2.2
                want = CGPoint(x: body.x + CGFloat(cos(a)) * 58 * size, y: body.y + 34 * size + CGFloat(sin(a * 1.6)) * 18 * size)
            } else if b.lured {
                // Closes in on her, circling.
                let around = max(80, 210 - b.age * 45) * size
                want = CGPoint(x: body.x + CGFloat(cos(t * 2.1)) * around, y: body.y + 70 * size + CGFloat(sin(t * 3.3)) * 34 * size)
            }
            let ease = CGFloat(1 - exp(-dt * (act == .crouch && b.id == prey ? 1 : 4)))
            var p = b.position
            p.x += (want.x - p.x) * ease + CGFloat(sin(t * 31)) * 1.6
            p.y += (want.y - p.y) * ease + CGFloat(cos(t * 27)) * 1.6
            bugs[i].position = CGPoint(x: min(max(p.x, bounds.minX + 15), bounds.maxX - 15), y: min(max(p.y, bounds.minY + 15), bounds.maxY - 15))
        }
    }

    private mutating func go(after b: Bug) {
        prey = b.id
        let far = hypot(b.home.x - body.x, b.home.y - body.y)
        guard far > 230 * size, !b.lured else {
            enter(.stalk)
            return
        }
        let side: CGFloat = ground.x < b.home.x ? -1 : 1
        travel(to: inside(CGPoint(x: b.home.x + side * 105 * size, y: b.home.y - 110 * size)), then: .stalk)
    }

    private mutating func stalk(_ dt: Double) {
        guard let b = bug else {
            enter(.sit)
            return
        }
        gaze = b.position
        guard time > (b.lured ? 2.6 : 0.7) else {
            return
        }
        // Mostly she pounces. Sometimes, or when it's out of reach, she throws a thread.
        let reach = hypot(b.position.x - body.x, b.position.y - body.y)
        if calm || reach > 260 * size || Int.random(in: 0..<3) == 0 {
            enter(.cast)
            startCast(b)
        } else {
            enter(.crouch)
        }
    }

    private mutating func startCast(_ b: Bug) {
        catching = (b.id, b.position, 0)
        onEvent?(.fwip)
    }

    /// Where the thread she threw ends for now.
    var castTip: CGPoint? {
        guard let c = catching, let b = bugs.first(where: { $0.id == c.id }) else {
            return nil
        }
        let t = CGFloat(min(1, c.time / 0.14))
        return CGPoint(x: body.x + (b.position.x - body.x) * t, y: body.y + (b.position.y - body.y) * t)
    }

    /// Pulls in what's on the thread. True once it's eaten, or got away.
    private mutating func reel(_ dt: Double) -> Bool {
        guard var c = catching, let i = bugs.firstIndex(where: { $0.id == c.id }) else {
            catching = nil
            return true
        }
        c.time += dt
        catching = c
        gaze = bugs[i].position
        let t = CGFloat(min(1, max(0, (c.time - 0.2) / 0.4))), eased = t * t
        bugs[i].position = CGPoint(x: c.from.x + (body.x - c.from.x) * eased, y: c.from.y + (body.y - 6 * size - c.from.y) * eased)
        guard t >= 1 else {
            return false
        }
        catching = nil
        eat(bugs[i].id)
        return true
    }

    private mutating func eat(_ id: Int) {
        bugs.removeAll { $0.id == id }
        prey = nil
        full = min(7, full + 1)
        onEvent?(.nom)
        if full > 4.5, !burped {
            burped = true
            untilBurp = 1.3
        }
    }

    private mutating func digest(_ dt: Double) {
        full = max(0, full - dt / 30)
        if full < 2.5 {
            burped = false
        }
        if let left = untilBurp {
            untilBurp = left > dt ? left - dt : nil
            if untilBurp == nil {
                onEvent?(.word("BUUURP!"))
            }
        }
    }

    // MARK: Typing along

    private mutating func workHard(_ dt: Double, keys: Int) {
        if keys > 0 {
            onEvent?(.tap)
        }
        untilSmoke -= dt
        if tempo > PetBrain.fast, tempo < 18, untilSmoke < 0 {
            untilSmoke = tempo > PetBrain.blazing ? 0.1 : 0.22
            onEvent?(tempo > PetBrain.blazing ? .flame : .smoke)
        }
    }

    /// Calls out the round numbers of a streak.
    private mutating func cheerOn(from before: Int) {
        guard energy != .calm else {
            return
        }
        let marks = [50, 100, 200, 300, 500, 750]
        let passed = marks.last { before < $0 && streak >= $0 } ?? (streak / 500 > before / 500 && streak >= 1000 ? streak / 500 * 500 : nil)
        if let n = passed {
            onEvent?(.word("\(n) KEYS!"))
            if n >= 200 {
                onEvent?(.confetti)
            }
        }
    }

    private mutating func pounce(_ mouse: CGPoint) {
        if let b = bug {
            // Passes through the fly at the top of the leap.
            let to = inside(CGPoint(x: 2 * b.position.x - ground.x, y: ground.y))
            leap(to: to, height: max(30, b.position.y - ground.y - lift), then: .munch, catches: true)
        } else {
            let to = inside(CGPoint(x: mouse.x, y: mouse.y - lift - 34 * size))
            leap(to: to, then: .sit)
        }
    }

    private mutating func perch(_ dt: Double, away: CGFloat) {
        ledgeCheck += dt
        if ledgeCheck > 0.09, let seat = ledge {
            ledgeCheck = 0
            if let now = ledges().first(where: { $0.id == seat.id }), now.frame.maxY < bounds.maxY - 40,
               now.frame.maxY > bounds.minY + 10, now.frame.maxX > bounds.minX + 60, now.frame.minX < bounds.maxX - 60 {
                // It holds on while the window moves.
                ground.x += now.frame.minX - seat.frame.minX
                ground.y += now.frame.maxY - seat.frame.maxY
                // Towards the part of it that's on the screen, if need be.
                ground.x = min(max(ground.x, max(now.frame.minX, bounds.minX) + 30), min(now.frame.maxX, bounds.maxX) - 30)
                ledge = now
            } else {
                onEvent?(.word("WHOA!"))
                leap(to: inside(CGPoint(x: ground.x, y: ground.y - 200)), height: 40, turns: 1, then: .panic)
                return
            }
        }
        if let b = nearestBug() {
            go(after: b)
        } else if stillFor > PetBrain.napAfter {
            nap()
        } else if keyHeat > 4, away < energy.leash * 2 {
            let seat = ledge
            enter(.type)
            ledge = seat
        } else if time > 30, away > energy.leash, mouseSpeed < 500, seat() == nil {
            travel(to: beside(lastMouse), then: .sit)
        }
    }

    // MARK: On a thread

    /// Swings her as a weight on a thread that can go slack but not longer.
    private mutating func dangle(_ dt: Double, from end: CGPoint, drag: Double) {
        let steps = 6, h = CGFloat(dt) / CGFloat(steps), start = rope.end
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let top = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            rope.speed.dy -= 2600 * h
            let slow = CGFloat(exp(-Double(h) * drag))
            rope.speed.dx *= slow
            rope.speed.dy *= slow
            rope.at.x += rope.speed.dx * h
            rope.at.y += rope.speed.dy * h
            let dx = rope.at.x - top.x, dy = rope.at.y - top.y, d = hypot(dx, dy)
            if d > rope.length {
                let fit = CGPoint(x: top.x + dx / d * rope.length, y: top.y + dy / d * rope.length)
                // The thread pulls her back, and with that changes where she's going.
                rope.speed.dx += (fit.x - rope.at.x) / h
                rope.speed.dy += (fit.y - rope.at.y) / h
                rope.at = fit
            }
            // Off the edges of the screen.
            for (edge, way) in [(bounds.minX + 36 * size, 1), (bounds.maxX - 36 * size, -1)] as [(CGFloat, CGFloat)] where (rope.at.x - edge) * way < 0 {
                rope.at.x = edge
                rope.speed.dx = abs(rope.speed.dx) * 0.5 * way
            }
            if rope.at.y > bounds.maxY {
                rope.at.y = bounds.maxY
                rope.speed.dy = min(0, rope.speed.dy)
            }
            if rope.at.y < bounds.minY + lift {
                rope.at.y = bounds.minY + lift
                rope.speed.dy = 0
            }
        }
        let speed = hypot(rope.speed.dx, rope.speed.dy)
        if speed > 2400 {
            rope.speed.dx *= 2400 / speed
            rope.speed.dy *= 2400 / speed
        }
        rope.end = end
        ground = CGPoint(x: rope.at.x, y: rope.at.y - lift)
        threadFrom = end
    }

    private mutating func hang(_ dt: Double) {
        guard let pin = pin else {
            enter(.sit)
            return
        }
        dangle(dt, from: pin, drag: 0.8)
        if cheer > 0 {
            cheer -= dt
            if Int(cheer / 0.4) != Int((cheer + dt) / 0.4) {
                onEvent?(.confetti)
            }
        }
        chewing = max(0, chewing - dt)
        if catching != nil {
            if reel(dt) {
                chewing = 1.2
                untilCast = 1.4
            }
            return
        }
        if let b = nearestBug() {
            typingOnThread = false
            gaze = b.position
            untilCast -= dt
            if untilCast < 0 {
                startCast(b)
            }
            return
        }
        untilCast = 1
        if typingOnThread {
            workHard(dt, keys: lastKeys)
            if sinceKey > 4.5 {
                typingOnThread = false
                if streak >= 120 {
                    onEvent?(.word(["PHEW!", "DONE?", "NICE!"].randomElement()!))
                }
                streak = 0
            }
        } else if keyHeat > 4 {
            typingOnThread = true
        }
        if stillFor > PetBrain.napAfter, cheer <= 0 {
            enter(.sleep)
        }
    }

    /// You took hold of her.
    mutating func grab() {
        prey = nil
        catching = nil
        pouncing = false
        stirred = 0
        let from = body, v = velocity
        enter(.held)
        rope = (from, v, 66 * size, lastMouse)
        onEvent?(.word(["WHEE!", "WHOA!", "HEY!"].randomElement()!))
    }

    /// And let go: she stays here.
    mutating func release() {
        guard act == .held else {
            return
        }
        let at = body
        enter(.hang)
        let top = CGPoint(x: at.x, y: bounds.maxY)
        pin = top
        threadFrom = top
        rope.end = top
        rope.length = max(40, top.y - at.y)
        // A throw is fun, a lap around the screen is not.
        let speed = hypot(rope.speed.dx, rope.speed.dy), most: CGFloat = 900
        if speed > most {
            rope.speed.dx *= most / speed
            rope.speed.dy *= most / speed
        }
        onEvent?(.fwip)
    }

    /// A click on her.
    mutating func tap() {
        switch act {
        case .sleep:
            poke()
        case .hang:
            // Back to following you around.
            calm ? enter(.sit) : leap(to: beside(lastMouse), then: .sit)
        case .arrive, .fly, .held:
            break
        default:
            prey = nil
            catching = nil
            pouncing = false
            onEvent?(.boop)
            if calm {
                enter(.enjoy)
            } else {
                leap(to: ground, height: 58 * size, then: .enjoy)
            }
            loved = true
        }
    }

    // MARK: What you do to it

    /// A click somewhere else on the screen. She minds the big ones nearby.
    mutating func click(at p: CGPoint, level: Int) {
        guard act != .arrive, act != .fly, act != .held else {
            return
        }
        let distance = hypot(p.x - body.x, p.y - body.y)
        let scary: CGFloat = level == 5 ? 700 : level == 4 ? 380 : level == 3 ? 160 : 0
        if distance < scary {
            prey = nil
            catching = nil
            pouncing = false
            onEvent?(.word("!"))
            let away = max(1, hypot(body.x - p.x, body.y - p.y))
            if dangling {
                // The blast sets her swinging.
                enter(.hang)
                rope.speed.dx += (body.x - p.x) / away * 900
                rope.speed.dy += (body.y - p.y) / away * 400
                return
            }
            let far: CGFloat = 270
            var to = inside(CGPoint(x: ground.x + (body.x - p.x) / away * far, y: ground.y + (body.y - p.y) / away * far))
            if hypot(to.x - ground.x, to.y - ground.y) < 90 {
                // Cornered: over the top of it.
                to = inside(CGPoint(x: p.x + (p.x - ground.x) / away * far, y: p.y))
            }
            calm ? enter(.panic) : leap(to: to, height: 110, then: .panic)
        }
    }

    mutating func celebrate() {
        guard act != .arrive, act != .fly, act != .held else {
            return
        }
        prey = nil
        catching = nil
        if dangling {
            enter(.hang)
            cheer = 4.2
            rope.speed.dx += 500
        } else {
            enter(.dance)
        }
    }
}
