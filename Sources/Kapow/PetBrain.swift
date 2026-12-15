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
        case .playful: return 5...12
        case .wild: return 1.5...4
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
        /// Weaving along while you type.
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
        /// Cleaning her face.
        case preen
        /// Upside down on a thread, bouncing.
        case bungee
        /// Pulled back on two threads, about to let go.
        case sling
        /// Walking along a thread she shot across.
        case tightrope
        /// Making a round web in mid-air, then running about on it.
        case build, lurk
        /// Working on her home, hanging up flies there, and just being in it.
        case furnish, stash, nest
        /// Up in the notch, then looking out of it upside down.
        case peek
        /// Going in for good, as you sent her home.
        case leave
        case spin, sleep
        /// Between two threads while you pull her back, on her way after you let go, and flat against what she hit last.
        case aim, shot, stuck
    }

    enum Event {
        case word(String), heart, snore, dust, confetti, nom, fwip, boop
        /// The threads stretch a notch further, let her go, and she hits something. How hard is from 0 to 1.
        case notch, twang(CGFloat), thud(CGPoint, CGFloat)
        /// A thread again, in the middle of a string of them.
        case zip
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
        /// The fly she takes along on the way, and how far into it.
        var catches: Int?
        var catchAt: CGFloat = 0.5
        /// What a swing passes through.
        var via: CGPoint?
        /// Straight along the thread, as it pulls her in.
        var zips = false
        /// One of several in a row, so she doesn't slow down at the end.
        var chained = false
        /// How far she's turned over at the start, in whole turns.
        var lean: CGFloat = 0
        static let letGo: CGFloat = 0.78
    }

    /// One part of a longer routine. Where exactly it goes is only worked out when it starts, as flies move.
    private enum Step {
        case leap(CGPoint, turns: CGFloat)
        case swing(CGPoint)
        case zip(CGPoint)
        case zipAt(Int)
        case swingBy(Int)
        /// Down to somewhere near, head over heels.
        case land
        /// Headfirst from up here, for a fly or just for fun.
        case drop(Int?)
    }

    /// The ways she has of getting a fly.
    enum Hunt: CaseIterable {
        case pounce, cast, volley, zips, trapeze, bungee, sling, web
    }

    struct Cast {
        let id: Int
        var from: CGPoint
        /// Below zero, it's still to be thrown.
        var time: Double
    }

    struct Bug {
        let id: Int
        var position: CGPoint
        /// What it flutters around.
        var home: CGPoint
        /// One she thought up herself, which comes to her.
        var lured = false
        /// Caught in her web.
        var stuck = false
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
    /// Threads on their way to flies, or back with them.
    private(set) var catching: [Cast] = []
    private var untilCast = 1.0
    private var plan: [Step] = []
    private var planEnd = Act.sit
    /// What she's about to do from a crouch, if it isn't pouncing.
    private var plotting: Hunt?
    private var lastHunts: [Hunt] = []
    /// The round web she catches flies with.
    private(set) var net: PetWeb?
    /// Jumps left to do on it, and how long she's been sitting in the middle.
    private var bounces = 0
    private var rested = 0.0
    /// Ends of the threads she's pulling on or walking along.
    private(set) var ropes: [CGPoint] = []
    private var base = CGPoint.zero
    /// You're shooting her across the screen.
    private(set) var shot: Slingshot?
    /// The threads that leaves behind, the last one still on her while she flies.
    private(set) var strands: [Slingshot.Strand] = []
    private var notches = 0
    var home: PetHome?
    /// Wrapped flies she has with her, on the way home.
    private(set) var carrying = 0
    /// How far she wants to get with the home this time.
    private var homeGoal: CGFloat = 0
    private var stay = 0.0
    private var untilHome = 5.0
    /// She's in, and everything's put away.
    private(set) var gone = false
    /// On her way in for good. Nothing stops her then.
    private var leaving = false
    var pointer: CGPoint { lastMouse }
    private var drop = (top: CGPoint.zero, from: CGFloat(0), low: CGFloat(0), catches: Int?.none)
    /// How many flies are in her belly. It goes down with time.
    private(set) var full = 0.0
    private var burped = false
    private var untilBurp: Double?
    /// Seconds left of chewing, while she hangs somewhere.
    private(set) var chewing = 0.0

    /// Keys a second, smoothed.
    private var tempo = 0.0
    /// Keys pressed while she was weaving.
    private(set) var threads = 0
    /// The side she weaves on: the one with more room.
    private(set) var weavingSide: CGFloat = 1
    private var typingOnThread = false
    var typing: Bool { act == .type || (act == .hang && typingOnThread) }
    /// You stopped for a moment.
    var thinking: Bool { typing && sinceKey > 1.1 }
    private(set) var web: PetWeb?
    private(set) var gaze: CGPoint
    private(set) var ledge: Ledge?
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

    let bounds: CGRect
    private var landing: CGFloat
    private var lastMouse: CGPoint
    private var mouseSpeed: CGFloat = 0
    private var stillFor = 0.0
    private var sinceKey = 60.0
    private var keyHeat = 0.0
    private var rope = (at: CGPoint.zero, speed: CGVector.zero, length: CGFloat(0), end: CGPoint.zero)
    private var loved = false
    private var wakeful = 0.0
    /// Seconds left of being half awake after a poke. Another one in that time gets her up.
    private(set) var stirred = 0.0
    private var farFor = 0.0
    private var coveredFor = 0.0
    private var untilIdea = 4.0
    private var lastIdeas: [Int] = []
    private var circled: CGFloat = 0
    private var ledgeCheck = 0.0
    /// Where a walk goes. Without one, it follows the pointer.
    private var goal: (point: CGPoint, then: Act)?
    private var pouncing = false

    /// The top edge of the screen, where threads hold on.
    var top: CGFloat { bounds.maxY }
    /// From its feet to the middle of its body.
    var lift: CGFloat { 23 * size }
    var body: CGPoint { CGPoint(x: ground.x, y: ground.y + lift + height) }
    var airborne: Bool { act == .fly || act == .arrive || act == .bungee || act == .aim || act == .shot || dangling }
    /// On a thread or a web, with nothing under her to cast a shadow on.
    var aloft: Bool { [.build, .lurk, .sling, .tightrope, .furnish, .stash, .nest, .peek, .leave, .stuck].contains(act) || atHome }
    /// In her hammock.
    var atHome: Bool {
        guard let home = home, home.canRest, !dangling, height < 1 else {
            return false
        }
        return ![.aim, .shot, .stuck].contains(act) && hypot(ground.x - home.seat.x, ground.y - home.seat.y) < 16 * size
    }
    var dangling: Bool { act == .held || pin != nil }
    /// Asleep or put somewhere, she doesn't come along to another display.
    var staysPut: Bool { act == .sleep || act == .aim || act == .shot || dangling }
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

    init(in bounds: CGRect, mouse: CGPoint, size: CGFloat = 1.2, home: PetHome? = nil) {
        self.bounds = bounds
        self.size = size
        lastMouse = mouse
        gaze = mouse
        let x = home?.center ?? min(max(mouse.x + 170, bounds.minX + 90), bounds.maxX - 90)
        self.home = home
        ground = CGPoint(x: x, y: bounds.maxY + 50)
        threadFrom = CGPoint(x: x, y: bounds.maxY)
        landing = min(max(mouse.y - 60, bounds.minY + 60), bounds.maxY - 260)
        if home != nil, abs(x - mouse.x) < 90 {
            // Not on top of what you're pointing at.
            landing = bounds.maxY - 260
        }
    }

    private mutating func enter(_ new: Act) {
        act = new
        time = 0
        threadFrom = nil
        if new != .hang, new != .sleep {
            pin = nil
            cheer = 0
        }
        if ![.aim, .shot, .stuck].contains(new) {
            shot = nil
        }
        typingOnThread = false
        chewing = 0
        if new != .cast {
            catching = []
        }
        ropes = []
        plotting = nil
        rested = 0
        if new != .fly {
            plan = []
        }
        if new != .enjoy, new != .fly {
            loved = false
        }
        if new != .fly {
            flight = nil
            height = 0
        }
        if ![.perch, .wave, .look, .type, .dance, .enjoy, .stretch, .preen].contains(new) {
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

    private mutating func leap(to p: CGPoint, height: CGFloat? = nil, turns: CGFloat = 0, then: Act, catches: Int? = nil, lean: CGFloat = 0) {
        let d = hypot(p.x - ground.x, p.y - ground.y)
        // Not so high that it leaves the screen.
        let room = bounds.maxY - lift - 30 * size - max(ground.y, p.y)
        let up = min(height ?? 46 + d * 0.24, max(16, room))
        enter(.fly)
        flight = Flight(from: ground, to: p, height: up, duration: 0.42 + Double(d) / 1500 + Double(max(0, up - 130)) / 900,
                        turns: turns, then: then, catches: catches, lean: lean)
        onEvent?(.dust)
    }

    /// Gets there in style: on a thread for a long way, a leap for a short one. Or on foot.
    private mutating func travel(to p: CGPoint, then: Act) {
        let d = hypot(p.x - ground.x, p.y - ground.y)
        guard !calm else {
            enter(.walk)
            goal = (p, then)
            return
        }
        let room = bounds.maxY - max(ground.y, p.y)
        guard d > 360 else {
            leap(to: p, turns: d > 260 && Bool.random() ? (p.x > ground.x ? -1 : 1) : 0, then: then)
            return
        }
        let across = abs(p.x - ground.x) > d * 0.55 && room > 190
        switch Int.random(in: 0..<5) {
        case 0, 1:
            // Pulls herself up halfway, and somersaults the rest.
            let t = CGFloat.random(in: 0.5...0.65), up = min(150, bounds.maxY - 100 - max(ground.y, p.y))
            perform([.zip(inside(CGPoint(x: ground.x + (p.x - ground.x) * t, y: ground.y + (p.y - ground.y) * t + max(0, up)))),
                     .leap(p, turns: p.x > ground.x ? -1 : 1)], then: then)
        case 2 where across && d > 700:
            perform([.swing(CGPoint(x: (ground.x + p.x) / 2, y: max(ground.y, p.y) + min(60, room - 150))), .swing(p)], then: then)
        default:
            across ? perform([.swing(p)], then: then) : leap(to: p, turns: p.x > ground.x ? -1 : 1, then: then)
        }
    }

    // MARK: Routines

    private mutating func perform(_ steps: [Step], then end: Act) {
        plan = steps
        planEnd = end
        onEvent?(.fwip)
        carryOn()
    }

    /// Starts the next part, skipping what can't be done any more.
    private mutating func carryOn() {
        while !plan.isEmpty {
            let step = plan.removeFirst()
            if take(step) {
                return
            }
        }
        let perch = ledge
        enter(planEnd)
        if act == .perch {
            ledge = perch
        }
    }

    private mutating func take(_ step: Step) -> Bool {
        let last = plan.isEmpty, perch = ledge, from = ground
        func flight(to p: CGPoint, _ duration: Double) -> Flight {
            Flight(from: from, to: p, height: 0, duration: duration, then: planEnd, chained: !last)
        }
        var next: Flight
        switch step {
        case .leap(let p, let turns):
            let d = hypot(p.x - from.x, p.y - from.y)
            let room = bounds.maxY - lift - 30 * size - max(from.y, p.y)
            next = flight(to: p, 0.42 + Double(d) / 1300)
            next = Flight(from: from, to: p, height: min(50 + d * 0.2, max(16, room)), duration: next.duration, turns: turns, then: planEnd, chained: !last)
        case .land:
            let way: CGFloat = velocity.dx < 0 ? -1 : 1
            let p = inside(CGPoint(x: from.x + way * .random(in: 60...150), y: from.y - .random(in: 90...170)))
            let room = bounds.maxY - lift - 30 * size - max(from.y, p.y)
            next = Flight(from: from, to: p, height: min(70 * size, max(16, room)), duration: 0.62, turns: -way * (Int.random(in: 0..<4) == 0 ? 2 : 1), then: planEnd, chained: !last)
        case .zip(let p):
            guard hypot(p.x - from.x, p.y - from.y) > 60 else {
                return false
            }
            next = flight(to: p, 0.3 + Double(hypot(p.x - from.x, p.y - from.y)) / 1900)
            next.zips = true
            next.anchor = CGPoint(x: p.x, y: p.y + lift)
        case .zipAt(let id):
            guard let b = bugs.first(where: { $0.id == id }) else {
                return false
            }
            let p = CGPoint(x: b.position.x, y: b.position.y - lift)
            next = flight(to: p, 0.26 + Double(hypot(p.x - from.x, p.y - from.y)) / 1900)
            next.zips = true
            next.anchor = b.position
            next.catches = id
            next.catchAt = 0.96
        case .swing(let p):
            let d = hypot(p.x - from.x, p.y - from.y)
            guard abs(p.x - from.x) > 140, bounds.maxY - max(from.y, p.y) > 150 else {
                guard d > 30 else {
                    return false
                }
                plan.insert(.leap(p, turns: 0), at: 0)
                return take(plan.removeFirst())
            }
            next = Flight(from: from, to: p, height: 70, duration: min(1.7, (last ? 0.75 : 0.55) + Double(d) / 1500), turns: last ? (p.x > from.x ? -1 : 1) : 0,
                          anchor: CGPoint(x: from.x + (p.x - from.x) * 0.5, y: bounds.maxY), then: planEnd, chained: !last)
        case .swingBy(let id):
            guard let b = bugs.first(where: { $0.id == id }) else {
                return false
            }
            // Down through the fly and up on the other side.
            let way: CGFloat = b.position.x < from.x ? -1 : 1
            let reach = max(150, min(290, abs(b.position.x - from.x)))
            let p = inside(CGPoint(x: b.position.x + way * reach, y: max(from.y - 30, b.position.y + 60)))
            // Too close to the edge to swing out on the other side.
            guard abs(p.x - b.position.x) > 100 else {
                return take(.zipAt(id))
            }
            next = flight(to: p, 0.75 + Double(hypot(p.x - from.x, p.y - from.y)) / 1500)
            next.via = CGPoint(x: b.position.x, y: b.position.y - lift)
            next.anchor = CGPoint(x: b.position.x, y: bounds.maxY)
            next.catches = id
        case .drop(let id):
            let caught = bugs.first { $0.id == id }
            let top = CGPoint(x: caught?.position.x ?? body.x, y: bounds.maxY)
            let high = body.y
            enter(.bungee)
            let low = max(bounds.minY + 50, caught?.position.y ?? max(bounds.minY + 90, high - .random(in: 260...420)))
            drop = (top, high, min(low, high - 40), id)
            threadFrom = top
            onEvent?(.zip)
            return true
        }
        let rest = plan, end = planEnd
        enter(.fly)
        plan = rest
        planEnd = end
        ledge = perch
        self.flight = next
        if next.anchor != nil {
            onEvent?(.zip)
        }
        return true
    }

    private mutating func flyOn() {
        guard let f = flight else {
            return
        }
        let t = flown
        let rest = CGPoint(x: f.to.x - f.from.x, y: f.to.y - f.from.y)
        if f.zips, let anchor = f.anchor {
            // The thread has to get there before it can pull.
            let s = pow(max(0, (t - 0.16) / 0.84), 1.8)
            ground = CGPoint(x: f.from.x + rest.x * s, y: f.from.y + rest.y * s)
            threadFrom = anchor
            return
        }
        if let via = f.via {
            // A bow through that point, fastest at the bottom.
            let s = 0.45 * t + 0.55 * (1 - cos(.pi * t)) / 2
            let c = CGPoint(x: 2 * via.x - (f.from.x + f.to.x) / 2, y: 2 * via.y - (f.from.y + f.to.y) / 2)
            let a = (1 - s) * (1 - s), m = 2 * s * (1 - s), z = s * s
            ground = CGPoint(x: min(max(a * f.from.x + m * c.x + z * f.to.x, bounds.minX + 20), bounds.maxX - 20), y: a * f.from.y + m * c.y + z * f.to.y)
            threadFrom = t < 0.9 ? f.anchor : nil
            return
        }
        guard let anchor = f.anchor else {
            ground = CGPoint(x: f.from.x + rest.x * t, y: f.from.y + rest.y * t)
            height = 4 * f.height * t * (1 - t)
            return
        }
        // A pendulum from where it was, bent towards where it's going.
        let hang = CGPoint(x: anchor.x, y: anchor.y - lift)
        let dx = f.from.x - hang.x, dy = f.from.y - hang.y
        let length = hypot(dx, dy), start = atan2(dx, -dy), end = -start
        let eased = (1 - cos(.pi * t)) / 2 * (f.chained ? 0.6 : 1) + (f.chained ? 0.4 * t : 0)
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
        if !plan.isEmpty {
            carryOn()
            return
        }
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
        } else if f.then == .lurk {
            net?.jolt = (0, 1)
        } else if [.nest, .furnish, .stash].contains(f.then) {
            home?.shake(1)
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
            if let f = flight, let id = f.catches, flown >= f.catchAt, bugs.contains(where: { $0.id == id }) {
                eat(id)
            }
            if flown >= 1 {
                land()
            }
        case .crouch:
            if let bug = bug {
                gaze = bug.position
            }
            if let hunt = plotting {
                if time > 0.34 {
                    start(hunt)
                }
            } else if time > 0.75 {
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
            if sinceKey > 4.5 || away > energy.leash * 2 || !bugs.isEmpty {
                let seat = ledge
                enter(seat == nil ? .sit : .perch)
                ledge = seat
            }
        case .stalk:
            stalk(dt)
        case .munch:
            finish(after: bugs.isEmpty ? 1.5 : 0.5)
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
        case .preen:
            finish(after: 2.4)
        case .bungee:
            bounce(dt)
        case .sling:
            sling()
        case .tightrope:
            balance(dt)
        case .build:
            build(dt)
        case .lurk:
            lurk(dt)
        case .furnish:
            furnish(dt)
        case .stash:
            stash(dt)
        case .nest:
            nest(dt)
        case .peek:
            peek(dt)
        case .leave:
            leave(dt)
        case .aim:
            aim(dt, mouse: mouse)
        case .shot:
            soar(dt)
        case .stuck:
            unstick()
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
            } else if let home = home, home.canRest, hypot(ground.x - home.seat.x, ground.y - home.seat.y) < 60 * size {
                settle(at: CGPoint(x: home.seat.x, y: home.seat.y + lift), dt)
            } else if let web = web {
                settle(at: web.hub, dt)
            }
            if stirred == 0, Int(time / 1.5) != Int((time - dt) / 1.5) {
                onEvent?(.snore)
            }
            // Only you can wake her, and it has to be her you click: she sleeps through the rest.
            stirred = max(0, stirred - dt)
        }
        for i in strands.indices where act != .shot || i < strands.count - 1 {
            strands[i].age += dt
        }
        strands.removeAll { $0.age > Slingshot.Strand.gone }
        if var h = home {
            h.update(dt, occupied: atHome)
            if act != .leave {
                h.shown = min(1, h.shown + CGFloat(dt) / 0.9)
            }
            home = h
        }
        if let w = web, !onWeb {
            web?.leave(for: w.empty + dt)
            if w.empty + dt > w.keepFor {
                web = nil
            }
        }
        if net != nil {
            net?.jolt.age += dt
            let busy = act == .build || act == .lurk || flight?.then == .lurk || bugs.contains { $0.stuck }
            let empty = busy ? 0 : (net?.empty ?? 0) + dt
            net?.leave(for: empty)
            if let web = net, empty > web.keepFor {
                net = nil
            }
        }
        if ground.y > bounds.maxY - lift, [.sit, .enjoy, .dance, .panic, .dizzy, .look, .wave, .type, .stretch, .preen, .crouch, .stalk, .munch].contains(act) {
            // Something came up while she was in the notch, and there's nothing to stand on up there.
            perform([.drop(nil)], then: .sit)
        }
        let after = body, step = CGFloat(max(dt, 0.001))
        velocity = CGVector(dx: (after.x - before.x) / step, dy: (after.y - before.y) / step)
    }

    private mutating func senses(_ dt: Double, mouse: CGPoint, keys: Int) {
        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)
        mouseSpeed += (moved / CGFloat(max(dt, 0.001)) - mouseSpeed) * 0.3
        sinceKey = keys > 0 ? 0 : sinceKey + dt
        // A key held down repeats faster than anyone types, and doesn't count.
        tempo = tempo * exp(-dt / 1.2) + Double(keys) / 1.2
        if typing, tempo < 18 {
            threads += keys
        }
        if !typing {
            weavingSide = body.x > bounds.midX ? -1 : 1
        }
        keyHeat = min(6, max(0, keyHeat - dt * 1.5) + Double(keys))
        stillFor = moved > 1 || keys > 0 ? 0 : stillFor + dt
        if act != .look, act != .stalk, act != .crouch, act != .cast, act != .lurk, act != .tightrope, act != .peek, act != .furnish {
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
        if carrying > 0 {
            goHome(to: .stash)
            return
        }
        // A new home can't wait.
        untilHome -= dt
        if let h = home, !h.canRest, untilHome < 0, keyHeat < 1 {
            untilHome = 45
            goHome(to: .furnish)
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
        let odds: [Double] = [1.2, 0.8, 1, 0.6, 1.2, 2, playmate ? 3 : 0, seat == nil ? 0 : 2.5, 3, 2.5, net == nil ? 2 : 0, 2.2, 2.2, 1, home == nil ? 0 : home?.finished == true ? 3.5 : 6]
        // Nothing she did a moment ago.
        let allowed = odds.enumerated().map { lastIdeas.contains($0.offset) ? 0 : $0.element }
        var pick = Double.random(in: 0..<allowed.reduce(0, +)), idea = 0
        while pick >= allowed[idea], idea < allowed.count - 1 {
            pick -= allowed[idea]
            idea += 1
        }
        lastIdeas = Array((lastIdeas + [idea]).suffix(5))
        switch idea {
        case 0: enter(.look)
        case 1: enter(.wave)
        case 2: enter(.dance)
        case 3: enter(.stretch)
        case 4: flip()
        case 5: hunt()
        case 6: playPounce()
        case 7: seat.map { climb(onto: $0) }
        case 8: tour()
        case 9: hangOut()
        case 10: relax()
        case 11: enterSling()
        case 12: walkTheLine()
        case 13: enter(.preen)
        default: visitHome()
        }
    }

    /// Across the screen from thread to thread, and back.
    mutating func tour() {
        var steps: [Step] = [], x = ground.x, way: CGFloat = ground.x > bounds.midX ? -1 : 1
        for _ in 0..<Int.random(in: 2...4) {
            let stride = CGFloat.random(in: 260...430)
            if !(bounds.minX + 70...bounds.maxX - 70).contains(x + way * stride) {
                way = -way
            }
            x += way * stride
            let y = bounds.midY + .random(in: -0.1...0.22) * bounds.height
            steps.append(Int.random(in: 0..<4) == 0 ? .zip(inside(CGPoint(x: x, y: y + 90))) : .swing(inside(CGPoint(x: x, y: y))))
        }
        let home = beside(lastMouse)
        perform(steps + [.swing(home)], then: .sit)
    }

    /// Up to the top, and down again on a thread, headfirst.
    mutating func hangOut() {
        let x = min(max(lastMouse.x + (ground.x < lastMouse.x ? -1 : 1) * .random(in: 150...260), bounds.minX + 70), bounds.maxX - 70)
        perform([.zip(CGPoint(x: x, y: bounds.maxY - 75 * size)), .drop(nil)], then: .sit)
    }

    /// Makes herself a web to jump about on, away from the pointer.
    mutating func relax() {
        let radius = 105 * size, side: CGFloat = lastMouse.x > bounds.midX ? -1 : 1
        let x = bounds.midX + side * .random(in: 0.2...0.34) * bounds.width
        raise(at: CGPoint(x: x, y: bounds.maxY - radius * 1.2 - .random(in: 110...230)), radius: radius, bounces: 3)
    }

    private mutating func raise(at p: CGPoint, radius: CGFloat, bounces: Int) {
        let edge = radius * 1.12
        let hub = CGPoint(x: min(max(p.x, bounds.minX + edge), bounds.maxX - edge), y: min(max(p.y, bounds.minY + edge), bounds.maxY - edge))
        net = PetWeb(around: hub, radius: radius, top: bounds.maxY)
        self.bounces = bounces
        perform([.zip(CGPoint(x: hub.x, y: hub.y - lift))], then: .build)
    }

    private mutating func build(_ dt: Double) {
        guard let web = net else {
            enter(.sit)
            return
        }
        // The spokes all at once, then round and round.
        net?.shot = min(1, CGFloat(time / 0.3))
        if time > 0.4 {
            net?.spun += CGFloat(dt) * 760 * size
        }
        if time - dt <= 0.4, time > 0.4 {
            net?.jolt = (0, 0.5)
        }
        let tip = web.spun > 0 ? web.path().tip : web.hub
        go(to: CGPoint(x: tip.x, y: tip.y - lift), pace: 1100 * size, dt)
        if web.done {
            net?.jolt = (0, 0.8)
            enter(.lurk)
        }
    }

    /// On foot, straight there. True once she's arrived.
    @discardableResult
    private mutating func go(to p: CGPoint, pace: CGFloat, _ dt: Double) -> Bool {
        let dx = p.x - ground.x, dy = p.y - ground.y, left = hypot(dx, dy), step = pace * CGFloat(dt)
        guard left > step else {
            ground = p
            return true
        }
        ground.x += dx / left * step
        ground.y += dy / left * step
        return false
    }

    /// On her web: fetches what's stuck in it, jumps about, and goes when there's nothing left.
    private mutating func lurk(_ dt: Double) {
        guard let web = net else {
            enter(.sit)
            return
        }
        if chewing > 0 {
            chewing -= dt
            return
        }
        let caught = bugs.filter(\.stuck).min { hypot($0.position.x - body.x, $0.position.y - body.y) < hypot($1.position.x - body.x, $1.position.y - body.y) }
        if let b = caught {
            rested = 0
            gaze = b.position
            if go(to: CGPoint(x: b.position.x, y: b.position.y - lift), pace: 560 * size, dt) {
                eat(b.id)
                net?.jolt = (0, 0.5)
                chewing = 0.45
            }
            return
        }
        guard go(to: CGPoint(x: web.hub.x, y: web.hub.y - lift), pace: 420 * size, dt) else {
            return
        }
        rested += dt
        gaze = nearestBug()?.position ?? lastMouse
        if !bugs.isEmpty {
            // A few more may blunder into it.
            if rested > 3 {
                enter(.sit)
            }
        } else if bounces > 0, rested > 0.45 {
            bounces -= 1
            let turns: CGFloat = bounces == 0 ? 2 : bounces == 1 ? 1 : 0
            leap(to: ground, height: (70 + 45 * CGFloat(3 - bounces)) * size, turns: Bool.random() ? turns : -turns, then: .lurk)
        } else if rested > 2.5 {
            travel(to: beside(lastMouse), then: .sit)
        }
    }

    private mutating func bounce(_ dt: Double) {
        let fall = 0.5, t = time
        let home = drop.low + 0.4 * (drop.from - drop.low)
        let y: CGFloat
        if t < fall {
            y = drop.from + (drop.low - drop.from) * CGFloat(1 - cos(.pi * t / fall)) / 2
        } else {
            y = home + (drop.low - home) * CGFloat(cos((t - fall) * 6.5) * exp(-(t - fall) * 1.5))
        }
        let sway = CGFloat(sin(t * 1.9)) * 14 * size * CGFloat(min(1, t))
        ground = CGPoint(x: drop.top.x + sway, y: y - lift)
        threadFrom = drop.top
        if let id = drop.catches, t >= fall - 0.04 {
            drop.catches = nil
            if bugs.contains(where: { $0.id == id }) {
                eat(id)
                chewing = 1
            }
        }
        chewing = max(0, chewing - dt)
        if bugs.isEmpty, drop.catches == nil, t - dt <= 1.3, t > 1.3, Bool.random() {
            onEvent?(.word(["HI!", "BOO!", "PSST!"].randomElement()!))
        }
        if t > (bugs.isEmpty ? 4.5 : 1.5) {
            // Lets go and turns the right way up.
            let way: CGFloat = Bool.random() ? 1 : -1
            let p = bugs.isEmpty ? beside(lastMouse) : inside(CGPoint(x: ground.x + way * 80, y: ground.y - 70))
            leap(to: p, height: 40, turns: 1, then: .sit, lean: 0.5)
        }
    }

    mutating func enterSling() {
        guard !calm else {
            return
        }
        guard ground.y > bounds.minY + 120 * size else {
            flip()
            return
        }
        let target = prey
        enter(.sling)
        prey = target
        base = ground
        let up = min(bounds.maxY - 4, body.y + 190 * size)
        ropes = [-1, 1].map { CGPoint(x: min(max(body.x + $0 * 150 * size, bounds.minX), bounds.maxX), y: up) }
        onEvent?(.fwip)
    }

    /// Where the sling sends her, and over what.
    private var aim: CGPoint {
        if let b = bug {
            let x = min(max(2 * b.position.x - base.x, base.x - 700), base.x + 700)
            return inside(CGPoint(x: x, y: base.y))
        }
        return beside(lastMouse)
    }

    private mutating func sling() {
        let to = aim, d = max(1, hypot(to.x - base.x, 200)), pull = CGFloat(1 - pow(1 - min(1, time / 0.8), 3)) * 95 * size
        let shiver = time > 0.6 ? CGFloat(sin(time * 60)) * 1.6 : 0
        ground = CGPoint(x: min(max(base.x - (to.x - base.x) / d * pull + shiver, bounds.minX + 30), bounds.maxX - 30), y: base.y - 200 / d * pull)
        if let b = bug {
            gaze = b.position
        }
        guard time > 1.05 else {
            return
        }
        onEvent?(.boop)
        let way: CGFloat = to.x > ground.x ? -1 : 1
        if let b = bug, abs(b.position.x - (ground.x + to.x) / 2) < 60 * size, b.position.y > (ground.y + to.y) / 2 + lift + 20 {
            leap(to: to, height: b.position.y - lift - (ground.y + to.y) / 2, turns: 2 * way, then: .munch, catches: b.id)
        } else {
            leap(to: to, height: 420, turns: 3 * way, then: .sit)
        }
    }

    mutating func walkTheLine() {
        let way: CGFloat = ground.x > bounds.midX ? -1 : 1
        let y = min(ground.y + 40, bounds.maxY - 120)
        let a = min(max(ground.x - way * 50, bounds.minX + 10), bounds.maxX - 10)
        let b = min(max(ground.x + way * .random(in: 380...560), bounds.minX + 10), bounds.maxX - 10)
        enter(.tightrope)
        base = CGPoint(x: ground.x, y: y)
        ropes = [CGPoint(x: a, y: y + 6), CGPoint(x: b, y: y + 6)]
        onEvent?(.fwip)
    }

    /// How far she leans over on the tightrope, from -1 to 1.
    var wobble: CGFloat {
        guard act == .tightrope else {
            return 0
        }
        let slip = max(0, 1 - abs(time - 2.2) / 0.5)
        return CGFloat(0.35 * sin(time * 3.4) + slip * sin(time * 19))
    }

    private mutating func balance(_ dt: Double) {
        let end = ropes[1], way: CGFloat = end.x < base.x ? -1 : 1
        let length = max(1, abs(end.x - ropes[0].x)), along = min(1, max(0, abs(ground.x - ropes[0].x) / length))
        // Her weight pulls it down in the middle.
        let deep = base.y - 30 * size * sin(.pi * along) + 2.5 * CGFloat(sin(time * 9))
        ground.y += (deep - ground.y) * CGFloat(1 - exp(-dt * 10))
        gaze = CGPoint(x: end.x + way * 60, y: body.y)
        if time - dt <= 1.8, time > 1.8 {
            onEvent?(.word("WHOA!"))
        }
        if time > 0.35, !(1.8...2.6).contains(time) {
            ground.x += way * 125 * size * CGFloat(dt)
        }
        if abs(end.x - ground.x) < 45 || (end.x - ground.x) * way < 0 || !bugs.isEmpty && time > 0.8 {
            leap(to: inside(CGPoint(x: ground.x + way * 70, y: base.y - 60)), height: 90 * size, turns: -way, then: .enjoy)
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
        if let h = home {
            goHome(to: h.canRest ? .nest : .furnish)
            return
        }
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

    // MARK: At home

    private mutating func goHome(to end: Act) {
        guard let h = home else {
            return
        }
        // Sent off in the middle of a leap, she goes from where she is.
        ground.y += height
        height = 0
        homeGoal = h.canRest ? min(1, h.built + 0.2) : h.restful + 0.01
        guard !calm else {
            enter(.walk)
            goal = (h.seat, end)
            return
        }
        perform([.zip(h.seat)], then: end)
    }

    /// Does something about the house, or just enjoys it.
    mutating func visitHome() {
        guard let h = home, !leaving, ![.held, .arrive, .peek].contains(act) else {
            return
        }
        goHome(to: !h.finished ? .furnish : h.notched && !calm && Int.random(in: 0..<3) == 0 ? .peek : .nest)
    }

    /// Up into the notch, to look out of it.
    mutating func look() {
        guard home?.notched == true, !calm, !leaving else {
            return
        }
        goHome(to: .peek)
    }

    private mutating func furnish(_ dt: Double) {
        guard let h = home else {
            enter(.sit)
            return
        }
        guard let tip = home?.spin(CGFloat(dt) * (h.canRest ? 115 : 210) * size) else {
            return
        }
        // She stays below the menu bar, whatever she's fixing up there.
        go(to: CGPoint(x: tip.x, y: min(tip.y, bounds.maxY - 24 * size) - lift), pace: 900 * size, dt)
        gaze = CGPoint(x: tip.x + (tip.x < h.center ? -40 : 40), y: tip.y + 30)
        if h.built >= homeGoal || h.finished {
            if h.finished {
                onEvent?(.word("HOME!"))
                onEvent?(.confetti)
            }
            enter(.nest)
        }
    }

    private mutating func stash(_ dt: Double) {
        guard let h = home, h.canRest else {
            enter(home == nil ? .sit : .furnish)
            return
        }
        go(to: h.seat, pace: 500 * size, dt)
        guard time > 0.55 else {
            return
        }
        if carrying > 0 {
            carrying -= 1
            home?.larder = min(PetHome.larderRoom, h.larder + 1)
            home?.shake(0.6)
            onEvent?(.zip)
            time = 0.1
        } else {
            enter(.nest)
        }
    }

    private mutating func nest(_ dt: Double) {
        guard let h = home, h.canRest else {
            enter(.sit)
            return
        }
        if time <= dt * 1.5 {
            stay = .random(in: 7...16)
        }
        go(to: h.seat, pace: 420 * size, dt)
        if chewing > 0 {
            chewing = max(0, chewing - dt)
            return
        }
        if let b = nearestBug() {
            go(after: b)
        } else if seat() != nil, stillFor < 3 {
            enter(.sit)
        } else if h.larder > 0, full < 0.6, time > 2.5 {
            // That's what it's there for.
            home?.larder = h.larder - 1
            full += 1
            chewing = 1.6
            onEvent?(.nom)
        } else if stillFor > PetBrain.napAfter {
            enter(.sleep)
        } else if time > stay, stillFor < 3 {
            travel(to: beside(lastMouse), then: .sit)
        }
    }

    /// When she comes back out, in seconds after going up into the notch.
    static let peeksAt = 1.7

    private mutating func peek(_ dt: Double) {
        guard let h = home, h.notched else {
            enter(.nest)
            return
        }
        let up = bounds.maxY + 52 * size, out = bounds.maxY - 21 * size
        let x = h.center + (time < 0.9 ? 0 : 34 * size * CGFloat(sin(Double(Int(time / 1.45)) * 2.4)))
        let y = time < PetBrain.peeksAt ? up : time < 5.4 ? out + 4 * size * CGFloat(sin(time * 2.3)) : up
        let ease = CGFloat(1 - exp(-dt * (time < PetBrain.peeksAt ? 7 : 9)))
        // Sideways only while she's out of sight, or a little at a time.
        ground.x += (x - ground.x) * ease * (body.y > bounds.maxY + 30 * size ? 1 : 0.35)
        ground.y += (y - lift - ground.y) * ease
        gaze = time < 3.2 ? CGPoint(x: body.x + 220 * CGFloat(sin(time * 4)), y: body.y - 60) : lastMouse
        if time - dt <= 3.4, time > 3.4 {
            onEvent?(.word(["BOO!", "PSST!", "ALL CLEAR?"].randomElement()!))
        }
        if time > 6 {
            ground.x = h.center
            perform([.drop(nil)], then: .sit)
        }
    }

    /// Back up, quickly.
    private mutating func duck() {
        guard time > PetBrain.peeksAt, time < 5.2 else {
            return
        }
        onEvent?(.word(["EEP!", "!"].randomElement()!))
        time = 5.4
    }

    /// You sent her home. Everything goes in with her.
    mutating func sendHome() {
        guard home != nil, !calm else {
            gone = true
            return
        }
        bugs = []
        prey = nil
        catching = []
        pouncing = false
        goHome(to: .leave)
        leaving = true
    }

    mutating func comeBack() {
        leaving = false
        if act == .leave {
            perform([.drop(nil)], then: .sit)
        } else if planEnd == .leave {
            planEnd = .sit
            flight?.then = .sit
        }
        gone = false
    }

    private mutating func leave(_ dt: Double) {
        ground.y += (bounds.maxY + 60 * size - ground.y) * CGFloat(1 - exp(-dt * 7))
        if time > 0.35 {
            let shown = home?.shown ?? 0
            home?.shown = max(0, shown - CGFloat(dt) / 0.6)
        }
        gone = time > 1
    }

    private mutating func wake(_ dt: Double, after enough: Double) {
        wakeful += dt
        guard wakeful > enough else {
            return
        }
        wakeful = 0
        // Half a web is no use to anyone.
        web?.empty = 38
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
        guard !leaving else {
            return
        }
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
            if b.stuck, let web = net {
                // It buzzes, but it isn't going anywhere.
                let s = web.shake
                bugs[i].position = CGPoint(x: web.hub.x + (b.home.x - web.hub.x) * s + CGFloat(sin(b.age * 47)) * 1.5,
                                           y: web.hub.y + (b.home.y - web.hub.y) * s + CGFloat(cos(b.age * 41)) * 1.5)
                continue
            }
            if b.stuck {
                bugs[i].stuck = false
            }
            let caught = catching.contains { $0.id == b.id && $0.time > 0 } || flight?.catches == b.id || (act == .bungee && drop.catches == b.id)
            guard !caught else {
                continue
            }
            if let web = net, web.done, !calm {
                let dx = web.hub.x - b.position.x, dy = web.hub.y - b.position.y, d = hypot(dx, dy)
                if d < web.radius * 0.97 {
                    bugs[i].stuck = true
                    bugs[i].lured = false
                    bugs[i].home = b.position
                    net?.jolt = (0, 0.6)
                    continue
                }
                // They can't keep away from it.
                let h = max(1, hypot(web.hub.x - b.home.x, web.hub.y - b.home.y))
                if act == .lurk, h < 560, h > 20 {
                    bugs[i].home.x += (web.hub.x - b.home.x) / h * 130 * CGFloat(dt)
                    bugs[i].home.y += (web.hub.y - b.home.y) / h * 130 * CGFloat(dt)
                }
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
        if b.stuck, net != nil, !calm {
            bounces = 0
            perform([.zip(CGPoint(x: b.position.x, y: b.position.y - lift))], then: .lurk)
            return
        }
        guard !calm, !b.lured else {
            enter(.stalk)
            return
        }
        begin(choose(for: b))
    }

    private mutating func choose(for b: Bug) -> Hunt {
        let n = bugs.count, above = bounds.maxY - b.position.y, d = hypot(b.position.x - body.x, b.position.y - body.y)
        func odds(_ h: Hunt) -> Double {
            switch h {
            case .pounce: return 1.5
            case .cast: return n == 1 ? 1 : 0.3
            case .volley: return n > 1 ? 2.2 : 0
            case .zips: return n > 1 ? 3 : 1.5
            case .trapeze: return above > 260 && bounds.width > 700 ? 2.5 : 0
            case .bungee: return above > 250 ? 2 : 0
            case .sling: return ground.y > bounds.minY + 120 * size && abs(b.position.x - ground.x) < 340 && b.position.y > body.y + 30 ? 2 : 0
            case .web: return net == nil && n > 1 && d < 900 ? (n > 2 ? 4 : 1.5) : 0
            }
        }
        let fresh = Hunt.allCases.map { h in (h, lastHunts.contains(h) ? 0 : odds(h)) }
        var pick = Double.random(in: 0..<max(0.01, fresh.reduce(0) { $0 + $1.1 }))
        for (h, o) in fresh where o > 0 {
            if pick < o {
                return h
            }
            pick -= o
        }
        return .cast
    }

    private mutating func begin(_ hunt: Hunt) {
        lastHunts = Array((lastHunts + [hunt]).suffix(3))
        guard let b = bug else {
            return
        }
        if hunt == .pounce {
            let far = hypot(b.home.x - body.x, b.home.y - body.y)
            guard far > 230 * size else {
                enter(.stalk)
                return
            }
            let side: CGFloat = ground.x < b.home.x ? -1 : 1
            travel(to: inside(CGPoint(x: b.home.x + side * 105 * size, y: b.home.y - 110 * size)), then: .stalk)
            return
        }
        enter(.crouch)
        plotting = hunt
    }

    /// Lets flies go near her and has her get them one particular way.
    mutating func hunt(by way: Hunt, flies: Int) {
        for i in 0..<flies {
            let a = CGFloat(i) * 2.4
            feed(at: CGPoint(x: body.x + 210 + 90 * cos(a) * sqrt(CGFloat(i)), y: body.y + 80 + 70 * sin(a) * sqrt(CGFloat(i))))
        }
        prey = nearestBug()?.id
        begin(way)
    }

    private mutating func start(_ hunt: Hunt) {
        guard let b = bug else {
            enter(.sit)
            return
        }
        switch hunt {
        case .pounce:
            enter(.stalk)
        case .cast:
            enter(.cast)
            throwThreads(at: [b])
        case .volley:
            let all = bugs.sorted { hypot($0.position.x - body.x, $0.position.y - body.y) < hypot($1.position.x - body.x, $1.position.y - body.y) }
            enter(.cast)
            throwThreads(at: Array(all.prefix(5)))
        case .zips:
            // Always on to the nearest one.
            var left = bugs, at = body, steps: [Step] = []
            while steps.count < 5, let next = left.min(by: { hypot($0.position.x - at.x, $0.position.y - at.y) < hypot($1.position.x - at.x, $1.position.y - at.y) }) {
                steps.append(.zipAt(next.id))
                at = next.position
                left.removeAll { $0.id == next.id }
            }
            perform(steps + [.land], then: .munch)
        case .trapeze:
            let way: CGFloat = body.x < b.position.x ? 1 : -1
            var x = b.position.x - way * 260
            if !(bounds.minX + 60...bounds.maxX - 60).contains(x) {
                x = b.position.x + way * 260
            }
            let on = bugs.filter { $0.id != b.id && $0.position.y < bounds.maxY - 200 }.randomElement()
            perform([.zip(inside(CGPoint(x: x, y: b.position.y + 210))), .swingBy(b.id)] + (on.map { [.swingBy($0.id)] } ?? []) + [.land], then: .munch)
        case .bungee:
            perform([.zip(CGPoint(x: b.position.x, y: bounds.maxY - 75 * size)), .drop(b.id)], then: .sit)
        case .sling:
            enterSling()
        case .web:
            let radius = 115 * size
            // Where it gets the most of them.
            let spot = bugs.max { a, c in
                func near(_ b: Bug) -> Int {
                    bugs.filter { hypot($0.home.x - b.home.x, $0.home.y - b.home.y) < radius * 2 }.count
                }
                return near(a) < near(c)
            } ?? b
            let around = bugs.filter { hypot($0.home.x - spot.home.x, $0.home.y - spot.home.y) < radius * 2 }
            let n = CGFloat(around.count)
            raise(at: CGPoint(x: around.reduce(0) { $0 + $1.home.x } / n, y: around.reduce(0) { $0 + $1.home.y } / n), radius: radius, bounces: 2)
        }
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
        if calm || reach > 260 * size || Int.random(in: 0..<4) == 0 {
            enter(.cast)
            throwThreads(at: [b])
        } else {
            enter(.crouch)
        }
    }

    private mutating func throwThreads(at flies: [Bug]) {
        catching = flies.enumerated().map { Cast(id: $1.id, from: $1.position, time: -0.13 * Double($0)) }
        onEvent?(.fwip)
    }

    /// Where the threads she threw end for now.
    var castTips: [CGPoint] {
        catching.compactMap { c in
            guard c.time > 0, let b = bugs.first(where: { $0.id == c.id }) else {
                return nil
            }
            let t = CGFloat(min(1, c.time / 0.14))
            return CGPoint(x: body.x + (b.position.x - body.x) * t, y: body.y + (b.position.y - body.y) * t)
        }
    }

    /// Pulls in what's on the threads. True once it's all eaten, or got away.
    private mutating func reel(_ dt: Double) -> Bool {
        for (n, old) in catching.enumerated() {
            var c = old
            guard let i = bugs.firstIndex(where: { $0.id == c.id }) else {
                continue
            }
            if c.time <= 0 {
                c.from = bugs[i].position
                if c.time + dt > 0, n > 0 {
                    onEvent?(.zip)
                }
            }
            c.time += dt
            catching[n] = c
            guard c.time > 0 else {
                continue
            }
            gaze = bugs[i].position
            let t = CGFloat(min(1, max(0, (c.time - 0.2) / 0.4))), eased = t * t
            bugs[i].position = CGPoint(x: c.from.x + (body.x - c.from.x) * eased, y: c.from.y + (body.y - 6 * size - c.from.y) * eased)
            if t >= 1 {
                eat(c.id)
            }
        }
        let left = bugs.map(\.id)
        catching.removeAll { !left.contains($0.id) }
        return catching.isEmpty
    }

    private mutating func eat(_ id: Int) {
        bugs.removeAll { $0.id == id }
        prey = nil
        if let h = home, full > 2.5, h.larder + carrying < PetHome.larderRoom {
            // Enough for now. This one gets wrapped up.
            carrying += 1
            onEvent?(.zip)
            onEvent?(.word(["LATER!", "TO GO!", "SAVED!"].randomElement()!))
            return
        }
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

    private mutating func pounce(_ mouse: CGPoint) {
        if let b = bug {
            // Passes through the fly at the top of the leap.
            let to = inside(CGPoint(x: 2 * b.position.x - ground.x, y: ground.y))
            leap(to: to, height: max(30, b.position.y - ground.y - lift), turns: Int.random(in: 0..<3) == 0 ? (to.x > ground.x ? -1 : 1) : 0, then: .munch, catches: b.id)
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
        if !catching.isEmpty {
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
                let near = bugs.sorted { hypot($0.position.x - body.x, $0.position.y - body.y) < hypot($1.position.x - body.x, $1.position.y - body.y) }
                throwThreads(at: Array(near.prefix(Int.random(in: 1...3))))
            }
            return
        }
        untilCast = 1
        if typingOnThread {
            if sinceKey > 4.5 {
                typingOnThread = false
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
        guard !leaving else {
            return
        }
        prey = nil
        catching = []
        pouncing = false
        stirred = 0
        let from = body, v = velocity
        enter(.held)
        rope = (from, v, 66 * size, lastMouse)
        onEvent?(.word(["WHEE!", "WHOA!", "HEY!"].randomElement()!))
    }

    // MARK: The slingshot

    /// You pressed on her and held still: she shoots a thread to either side, for you to pull her back. False if this
    /// isn't the moment.
    mutating func load() -> Bool {
        guard !calm, !leaving, ![.sleep, .arrive, .fly, .peek, .held, .aim, .shot, .stuck, .stash, .furnish].contains(act) else {
            return false
        }
        prey = nil
        catching = []
        pouncing = false
        let from = body
        enter(.aim)
        shot = Slingshot(at: from, mouse: lastMouse, in: bounds, size: size)
        notches = 0
        onEvent?(.fwip)
        return true
    }

    /// What she can bounce off.
    private func blocks() -> [Slingshot.Block] {
        ledges().enumerated().map { Slingshot.Block(id: $0.element.id, frame: $0.element.frame, order: $0.offset) }
    }

    private mutating func aim(_ dt: Double, mouse: CGPoint) {
        guard var s = shot else {
            enter(.sit)
            return
        }
        s.pull(to: mouse, dt)
        shot = s
        ground = CGPoint(x: s.at.x, y: s.at.y - lift)
        gaze = CGPoint(x: s.at.x + s.way.dx * 300, y: s.at.y + s.way.dy * 300)
        let notch = Int(s.strain * 12)
        if notch != notches {
            notches = notch
            onEvent?(.notch)
        }
    }

    private mutating func shoot() {
        guard var s = shot, s.strain > 0.14 else {
            // Thought better of it.
            enter(.sit)
            return
        }
        s.blocks = blocks()
        s.fire()
        enter(.shot)
        shot = s
        strands.append(Slingshot.Strand(from: s.rest, to: s.at))
        onEvent?(.twang(s.power))
        onEvent?(.word(s.power > 0.8 ? ["WAAAAH!", "WOOHOOO!", "YEEEET!"].randomElement()! : ["WHEE!", "HUP!", "YIP!"].randomElement()!))
    }

    private mutating func soar(_ dt: Double) {
        guard var s = shot else {
            enter(.sit)
            return
        }
        let hits = s.fly(dt)
        shot = s
        ground = CGPoint(x: s.at.x, y: s.at.y - lift)
        gaze = CGPoint(x: s.at.x + s.velocity.dx, y: s.at.y + s.velocity.dy)
        for b in bugs where hypot(b.position.x - s.at.x, b.position.y - s.at.y) < 62 * size {
            eat(b.id)
        }
        for h in hits where h.speed > 150 {
            onEvent?(.thud(h.at, min(1, h.speed / 2600)))
            // Each time, the thread behind her sticks there, and the next one starts.
            if !strands.isEmpty {
                strands[strands.count - 1].to = h.at
                strands.append(Slingshot.Strand(from: h.at, to: s.at))
            }
        }
        if !strands.isEmpty {
            strands[strands.count - 1].to = s.at
        }
        guard let h = hits.last else {
            return
        }
        let most = 2 + Int(s.power * 5)
        if h.normal.dy > 0, h.speed < 330 {
            // Down, and not up again.
            onEvent?(.dust)
            if let id = h.block, let seat = ledges().first(where: { $0.id == id }), s.bounces < 5 {
                enter(.perch)
                ledge = seat
                ground = CGPoint(x: min(max(s.at.x, seat.frame.minX + 30), seat.frame.maxX - 30), y: seat.frame.maxY)
            } else {
                ground = inside(ground)
                enter(s.bounces > 3 ? .dizzy : .sit)
            }
        } else if h.normal.dy <= 0, s.bounces >= most || s.flying > 5 {
            enter(.stuck)
            onEvent?(.word(["SPLAT!", "OOF!", "SPLORP!"].randomElement()!))
        }
    }

    /// Holds on for a moment, then comes off and lands somewhere below.
    private mutating func unstick() {
        guard let s = shot, let h = s.hit else {
            enter(.sit)
            return
        }
        // Slides down a little, slower and slower.
        let slip = h.normal.dy == 0 ? 26 * size * CGFloat(1 - exp(-time * 1.6)) : 0
        let at = CGPoint(x: h.at.x + h.normal.dx * radiusFlat, y: h.at.y + h.normal.dy * radiusFlat - slip)
        ground = CGPoint(x: at.x, y: max(bounds.minY, at.y - lift))
        guard time > 1.15 else {
            return
        }
        onEvent?(.boop)
        let side: CGFloat = h.normal.dx == 0 ? (s.velocity.dx < 0 ? -1 : 1) : h.normal.dx
        let lean = (atan2(h.normal.dy, h.normal.dx) - .pi / 2).remainder(dividingBy: 2 * .pi) / (2 * .pi)
        leap(to: inside(CGPoint(x: ground.x + side * 130, y: ground.y - 190)), height: 40, turns: lean > 0 ? 1 : -1, then: .dizzy, lean: lean)
    }

    /// How far her middle is from a wall she's flat against.
    private var radiusFlat: CGFloat { 17 * size }

    /// And let go: she stays here.
    mutating func release() {
        if act == .aim {
            shoot()
            return
        }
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
        guard !leaving else {
            return
        }
        switch act {
        case .peek:
            duck()
        case .leave:
            break
        case .sleep:
            poke()
        case .hang:
            // Back to following you around.
            calm ? enter(.sit) : leap(to: beside(lastMouse), then: .sit)
        case .arrive, .fly, .held, .aim, .shot, .stuck:
            break
        default:
            prey = nil
            catching = []
            pouncing = false
            onEvent?(.boop)
            if calm {
                enter(.enjoy)
            } else {
                leap(to: CGPoint(x: min(max(ground.x, bounds.minX + 30), bounds.maxX - 30), y: ground.y), height: 58 * size, then: .enjoy)
            }
            loved = true
        }
    }

    // MARK: What you do to it

    /// A click somewhere else on the screen. She minds the big ones nearby.
    mutating func click(at p: CGPoint, level: Int) {
        guard !leaving, ![.arrive, .fly, .held, .aim, .shot, .stuck].contains(act) else {
            return
        }
        let distance = hypot(p.x - body.x, p.y - body.y)
        let scary: CGFloat = level == 5 ? 700 : level == 4 ? 380 : level == 3 ? 160 : 0
        if distance < scary, act == .peek {
            duck()
        } else if distance < scary {
            prey = nil
            catching = []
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
            if level == 5, let h = home, h.notched, h.canRest, !calm {
                // Nowhere's as safe as home.
                perform([.zip(h.seat)], then: .peek)
                return
            }
            calm ? enter(.panic) : leap(to: to, height: 110, then: .panic)
        }
    }

    mutating func celebrate() {
        guard !leaving, ![.arrive, .fly, .held, .aim, .shot, .stuck].contains(act) else {
            return
        }
        prey = nil
        catching = []
        if dangling {
            enter(.hang)
            cheer = 4.2
            rope.speed.dx += 500
        } else if act == .peek {
            perform([.drop(nil)], then: .dance)
        } else {
            enter(.dance)
        }
    }
}
