import AppKit

/// Draws the pet, its props and whatever flies off it, in the look of a printed comic: white sticker rim,
/// ink lines, halftone and colour that's slightly off register.
///
/// The spider itself is painted afresh each frame. The web, the thread and the bits that drift away are layers.
final class PetDrawing {
    private enum Face {
        case awake, happy, asleep, stirring, focused, scared, dizzy, proud, chewing, yawn
    }

    private struct Foot {
        var at = CGPoint.zero
        var from = CGPoint.zero
        /// 0 to 1 through a step, nil while it's planted.
        var step: CGFloat?
    }

    private struct Scrap {
        var position: CGPoint
        var drift: CGVector
        let gravity: CGFloat
        let spin: CGFloat
        let life: Double
        var age = 0.0
        let layer = CAShapeLayer()
    }

    let layer = CALayer()
    private let home: HomeLayer
    private var lyingIn = false
    private let web: SilkLayer, net: SilkLayer, threads: SilkLayer
    /// The threads she leaves behind when she's shot about, drawn once each.
    private let trail: SilkLayer
    private var trailDrawn: [CGFloat]?
    private var strung = false
    /// How much of each web was spun when it was last drawn. They only change while she's making them.
    private var webDrawn: [CGFloat]?, netDrawn: [CGFloat]?
    /// The thread she's on, and ones she let go of that are still snapping back.
    private var held: (at: CGPoint, end: CGPoint)?
    private var loose: [(at: CGPoint, end: CGPoint, age: Double)] = []
    private let puppet = CALayer()
    private let scrapLayer = CALayer(), bugLayer = CALayer()
    private var bugLayers: [Int: CALayer] = [:]
    private lazy var flies = [0.45, -0.1].map { paintFly($0) }
    private let ctx: CGContext
    private let canvas: CGFloat
    private let k: CGFloat

    private var feet = [Foot](repeating: Foot(), count: 8)
    private var scraps: [Scrap] = []
    private var clock = 0.0
    private var nextBlink = 2.0
    private var origin = CGPoint.zero
    private var room = CGRect.zero

    // Eased towards what the pet is doing, so one pose flows into the next.
    private var facing: CGFloat = 0
    private var low: CGFloat = 0
    private var rump: CGFloat = 0
    private var fan: CGFloat = 0
    private var landed: CGFloat = 0
    private var wasAirborne = false
    private var pawBeat = [0.0, 0.0]
    private var lastThreads = 0
    private let weaving: PetWeaving

    private static let fur = Ink.hex(0x7B35FF), furDark = Ink.hex(0x3A12A8), furLight = Ink.hex(0xB48CFF)
    private static let coat = Ink.hex(0x2B1463), coatDots = Ink.hex(0xFF1F8F)
    private static let sock = Ink.hex(0xFFE11A), blush = Ink.hex(0xFF6FB5)

    init(size: CGFloat = 1.2) {
        k = size
        weaving = PetWeaving(size: size)
        home = HomeLayer(unit: size)
        web = SilkLayer(unit: size)
        net = SilkLayer(unit: size)
        threads = SilkLayer(unit: size)
        trail = SilkLayer(unit: size)
        canvas = (250 * size).rounded()
        ctx = CGContext.rgba(width: Int(canvas * 2), height: Int(canvas * 2))!
        ctx.scaleBy(x: 2, y: 2)
        ctx.translateBy(x: canvas / 2, y: canvas / 2)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        puppet.bounds = CGRect(x: 0, y: 0, width: canvas, height: canvas)
        puppet.contentsScale = 2
        layer.addSublayer(home.layer)
        layer.addSublayer(home.front)
        [web, net, trail, threads].forEach { layer.addSublayer($0.layer) }
        threads.place()
        trail.place()
        web.place()
        layer.addSublayer(weaving.layer)
        layer.addSublayer(puppet)
        layer.addSublayer(bugLayer)
        layer.addSublayer(scrapLayer)
        _ = flies
    }

    func reset(to brain: PetBrain) {
        origin = brain.body
        room = brain.bounds
        for i in feet.indices {
            feet[i] = Foot(at: place(rest(i), brain))
        }
        scraps.forEach { $0.layer.removeFromSuperlayer() }
        scraps = []
        wasAirborne = true
        lastThreads = brain.threads
        held = nil
        loose = []
        strung = false
    }

    // MARK: Pose

    /// Where a foot goes when standing, from the point on the ground below the body. The first four are near
    /// you, the last four on the far side.
    private func rest(_ i: Int) -> CGPoint {
        let near = [CGPoint(x: -45, y: -2), CGPoint(x: -25, y: -9), CGPoint(x: 25, y: -9), CGPoint(x: 45, y: -2)]
        let far = [CGPoint(x: -41, y: 11), CGPoint(x: -27, y: 15), CGPoint(x: 27, y: 15), CGPoint(x: 41, y: 11)]
        let p = i < 4 ? near[i] : far[i - 4]
        return CGPoint(x: p.x * k, y: p.y * k)
    }

    private func place(_ p: CGPoint, _ brain: PetBrain) -> CGPoint {
        CGPoint(x: brain.ground.x + p.x, y: brain.ground.y + brain.height + p.y)
    }

    private static func turned(_ p: CGPoint, _ a: CGFloat) -> CGPoint {
        CGPoint(x: p.x * cos(a) - p.y * sin(a), y: p.x * sin(a) + p.y * cos(a))
    }

    private static func ease(_ value: inout CGFloat, to target: CGFloat, _ dt: Double, _ rate: Double) {
        value += (target - value) * CGFloat(1 - exp(-dt * rate))
    }

    /// Which foot a pose holds somewhere special, from the middle of the body. The rest of them walk.
    private func gesture(_ i: Int, _ brain: PetBrain) -> CGPoint? {
        let side: CGFloat = i % 4 < 2 ? -1 : 1, outer = i % 4 == 0 || i % 4 == 3, near = i < 4
        let t = brain.time
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * k, y: y * k)
        }
        if brain.typing, i % 4 == (brain.weavingSide < 0 ? 0 : 3) {
            // Two paws at the thread, pulling by turns.
            let pull = CGFloat(max(0, pawBeat[near ? 0 : 1]) / 0.12)
            return at(side * ((near ? 37 : 45) - 7 * pull), (near ? 0 : 13) + (near ? -5 : 4) * pull)
        }
        if brain.chewing > 0, near, !outer {
            return at(side * 6 + facing * 8, -10 + 2.5 * CGFloat(sin(t * 24 + Double(side))))
        }
        switch brain.act {
        case .wave where near && outer && side == (facing < 0 ? -1 : 1):
            return at(side * (33 + 9 * CGFloat(sin(t * 15))), 37)
        case .hang where near && outer && side == (facing < 0 ? -1 : 1) && t.truncatingRemainder(dividingBy: 14) > 12:
            return at(side * (33 + 9 * CGFloat(sin(t * 15))), 30)
        case .dance where outer:
            // The peacock spider's dance: legs up, left and right by turns.
            let beat = CGFloat(sin(t * 7.8 + (side > 0 ? .pi : 0)))
            return at(side * (near ? 37 : 29), (near ? 28 : 40) + 14 * beat)
        case .stretch where near || outer:
            let up = CGFloat(sin(min(1, t / 1.5) * .pi))
            return at(side * (34 + 12 * up), -20 + 56 * up * (near ? 1 : 0.7))
        case .munch where near && !outer:
            return at(side * 6 + facing * 8, -10 + 2.5 * CGFloat(sin(t * 24 + Double(side))))
        case .preen where near && !outer:
            // Round and round over her face.
            return at(side * (7 + 5 * CGFloat(sin(t * 9))) + facing * 8, 3 + 9 * CGFloat(cos(t * 9 + (side > 0 ? 1.2 : 0))))
        case .peek where near && !outer && t > 1:
            // Holding on to the edge.
            return at(side * 17, (brain.top - brain.body.y) / k - 2)
        case .peek where t > 1:
            return at(side * (outer ? 24 : 12), 34)
        case .stuck:
            // Spread out flat on what she hit.
            let r = rest(i), n = brain.shot?.hit?.normal ?? CGVector(dx: 0, dy: 1)
            let flat = CGPoint(x: r.x * 1.12, y: r.y * 0.9 - 17 * k)
            let p = PetDrawing.turned(flat, atan2(n.dy, n.dx) - .pi / 2)
            return p
        case .aim where outer:
            // Holding on to both threads.
            let lean = brain.shot?.lean ?? 0
            return PetDrawing.turned(at(side * (near ? 33 : 26), near ? 22 : 31), lean)
        case .sling where outer:
            return at(side * (near ? 31 : 25), near ? 25 : 33)
        case .tightrope where !near && outer:
            // Arms out.
            return at(side * 43, 15 + 16 * brain.wobble * side)
        case .perch where near:
            // Legs over the edge.
            return at(side * (outer ? 29 : 11), -42 + 4 * CGFloat(sin(clock * 2.6 + Double(i) * 1.3)))
        case .dizzy where near && outer:
            return at(side * (36 + 3 * CGFloat(sin(t * 9))), 6 + 6 * CGFloat(cos(t * 9 + Double(side))))
        default:
            return nil
        }
    }

    private func walkFeet(_ brain: PetBrain, tilt: CGFloat, _ dt: Double) {
        let v = brain.velocity, speed = hypot(v.dx, v.dy)
        let body = brain.body
        let onThread = brain.threadFrom != nil
        for i in feet.indices {
            let side: CGFloat = i % 4 < 2 ? -1 : 1
            if let p = gesture(i, brain) {
                let want = CGPoint(x: body.x + p.x, y: body.y + p.y)
                PetDrawing.ease(&feet[i].at.x, to: want.x, dt, 22)
                PetDrawing.ease(&feet[i].at.y, to: want.y, dt, 22)
                feet[i].step = nil
                continue
            }
            if brain.airborne || onThread {
                var p: CGPoint
                if onThread, i == 5 || i == 6 {
                    // Holding the thread.
                    p = CGPoint(x: side * 2.5 * k, y: (i == 5 ? 44 : 35) * k)
                } else {
                    // Reaching back for the take-off, out for the landing.
                    let spread: CGFloat = brain.act == .fly && !onThread ? 0.72 + 0.5 * abs(2 * brain.flown - 1) : 0.74
                    let r = rest(i)
                    p = CGPoint(x: r.x * spread, y: r.y - brain.lift * (0.5 + 0.5 * (spread - 0.5)))
                    let trail = min(1, speed / 900) * 15 * k / max(1, speed)
                    p.x -= v.dx * trail
                    p.y -= v.dy * trail
                    p.x += CGFloat(sin(clock * 9 + Double(i) * 1.9)) * 2
                    p = PetDrawing.turned(p, tilt)
                }
                // The body moves fast up here, so the feet go with it and only then ease.
                feet[i].at.x += v.dx * CGFloat(dt)
                feet[i].at.y += v.dy * CGFloat(dt)
                PetDrawing.ease(&feet[i].at.x, to: body.x + p.x, dt, 26)
                PetDrawing.ease(&feet[i].at.y, to: body.y + p.y, dt, 26)
                feet[i].step = nil
                continue
            }
            // Each foot stays where it's planted until the body has moved too far from it, then steps ahead.
            // Neighbours take turns.
            var r = rest(i)
            if brain.act == .sleep {
                r.x *= 0.82
            } else if brain.act == .panic {
                r.x += .random(in: -2...2)
            }
            let want = place(r, brain)
            let pair = (i + i / 4) % 2, reach = 24 * k
            if let done = feet[i].step {
                let now = min(1, done + CGFloat(dt / (speed > 300 ? 0.08 : 0.12)))
                let to = CGPoint(x: want.x + v.dx * 0.05, y: want.y + v.dy * 0.05), from = feet[i].from
                feet[i].at = CGPoint(x: from.x + (to.x - from.x) * now, y: from.y + (to.y - from.y) * now + 10 * k * sin(.pi * now))
                feet[i].step = now < 1 ? now : nil
            } else {
                let off = hypot(feet[i].at.x - want.x, feet[i].at.y - want.y)
                let othersBusy = feet.indices.contains { ($0 + $0 / 4) % 2 != pair && feet[$0].step != nil }
                if off > reach || (off > 9 * k && !othersBusy) || (off > 2 && speed < 5 && !othersBusy) {
                    feet[i].from = feet[i].at
                    feet[i].step = 0
                }
            }
            let dx = feet[i].at.x - want.x, dy = feet[i].at.y - want.y, far = hypot(dx, dy)
            if far > reach {
                feet[i].at = CGPoint(x: want.x + dx / far * reach, y: want.y + dy / far * reach)
            }
        }
    }

    private func face(_ brain: PetBrain) -> Face {
        switch brain.act {
        case .sleep: return brain.stirred > 0 ? .stirring : .asleep
        case .enjoy: return .happy
        case .held: return hypot(brain.velocity.dx, brain.velocity.dy) > 260 ? .happy : .awake
        case .hang: return brain.cheer > 0 ? .proud : brain.chewing > 0 ? .chewing : !brain.catching.isEmpty ? .focused : brain.typing && weaving.proud ? .happy : brain.typing && weaving.sinceEaten < 0.8 ? .chewing : hypot(brain.velocity.dx, brain.velocity.dy) > 420 ? .happy : .awake
        case .dance: return .proud
        case .dizzy, .stuck: return .dizzy
        case .aim: return (brain.shot?.strain ?? 0) > 0.72 ? .scared : .focused
        case .shot: return (brain.shot?.sinceHit ?? 9) < 0.16 ? .dizzy : .happy
        case .panic: return .scared
        case .munch: return .chewing
        case .crouch, .stalk, .cast, .sling: return .focused
        case .nest where brain.chewing > 0: return .chewing
        case .nest: return brain.time < 1.2 ? .happy : .awake
        case .furnish: return .focused
        case .bungee, .lurk: return brain.chewing > 0 ? .chewing : brain.act == .bungee && (0.5...1).contains(brain.time) ? .happy : .awake
        case .tightrope: return (1.8...2.6).contains(brain.time) ? .scared : .focused
        case .preen: return .happy
        case .type: return weaving.proud ? .happy : weaving.sinceEaten < 0.8 ? .chewing : .awake
        case .stretch: return brain.time < 1.3 ? .yawn : .happy
        case .wave: return .happy
        case .arrive: return .awake
        case .fly: return brain.flight?.then == .panic ? .scared : brain.flight?.then == .enjoy ? .happy : .awake
        default: return .awake
        }
    }

    func draw(_ brain: PetBrain, _ dt: Double) {
        clock += dt
        origin = brain.body
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let v = brain.velocity, speed = hypot(v.dx, v.dy)
        let look = CGPoint(x: brain.gaze.x - brain.body.x, y: brain.gaze.y - brain.body.y)
        var turn = min(1, max(-1, look.x / 170)) * 0.85
        if [.walk, .fly, .build, .lurk, .tightrope, .furnish].contains(brain.act), abs(v.dx) > 40 {
            turn = v.dx > 0 ? 1 : -1
        } else if brain.act == .dance || brain.act == .stretch {
            turn = 0
        } else if brain.typing {
            turn = brain.weavingSide
        } else if brain.act == .bungee || brain.act == .peek && brain.time > 1 {
            // Upside down, her right is your left.
            turn = -turn
        } else if brain.act == .sleep {
            turn = 0.35
        }
        PetDrawing.ease(&facing, to: turn, dt, 10)
        let crouching = brain.act == .crouch
        PetDrawing.ease(&low, to: crouching ? 1 : brain.act == .nest ? 0.6 : brain.act == .sleep || brain.act == .perch ? 0.8 : brain.act == .stalk ? 0.45 : 0, dt, 12)
        PetDrawing.ease(&rump, to: crouching ? 1 : brain.act == .dance ? 0.75 : 0, dt, 12)
        let showing = brain.act == .dance || brain.cheer > 0
        PetDrawing.ease(&fan, to: showing ? 1 : 0, dt, showing ? 7 : 14)
        if wasAirborne, !brain.airborne {
            landed = 1
        }
        wasAirborne = brain.airborne
        landed *= CGFloat(exp(-dt * 9))
        pawBeat = pawBeat.map { $0 - dt }
        let woven = brain.threads - lastThreads
        lastThreads = brain.threads
        if woven > 0 {
            pawBeat[brain.threads % 2] = 0.12
        }
        if weaving.reeling {
            // Hand over hand.
            pawBeat[Int(clock * 12) % 2] = 0.12
        }
        let side = brain.weavingSide
        weaving.update(dt, keys: woven, weaving: brain.typing, centre: CGPoint(x: brain.body.x + side * 97 * k, y: brain.body.y + 26 * k),
                       paw: CGPoint(x: brain.body.x + side * 38 * k, y: brain.body.y + 8 * k))

        // Turned over in a flip, leaning into a walk, swinging from a thread.
        var tilt: CGFloat = 0
        if let f = brain.flight {
            let t = brain.flown
            let from = f.anchor == nil ? 0.06 : PetBrain.Flight.letGo - 0.12
            let s = min(1, max(0, (t - from) / (0.96 - from)))
            tilt = 2 * .pi * (f.lean + (f.turns - f.lean) * s * s * (3 - 2 * s))
            if f.zips {
                // Along the thread, but not flat on her side.
                tilt = (atan2(f.to.y - f.from.y, f.to.x - f.from.x) - .pi / 2).remainder(dividingBy: 2 * .pi) * 0.6
            } else if let a = f.anchor, t < PetBrain.Flight.letGo {
                tilt += atan2(a.y - brain.body.y, a.x - brain.body.x) - .pi / 2
            }
        } else if let s = brain.shot {
            if brain.act == .stuck, let n = s.hit?.normal {
                tilt = atan2(n.dy, n.dx) - .pi / 2
            } else {
                tilt = s.fired ? s.spin : s.lean
            }
        } else if brain.dangling, let from = brain.threadFrom {
            // In line with the thread, and slowly turning on it.
            tilt = (atan2(from.y - brain.body.y, from.x - brain.body.x) - .pi / 2) * 0.9 + 0.05 * CGFloat(sin(clock * 1.3))
        } else if brain.act == .bungee {
            // Headfirst.
            tilt = .pi * CGFloat(min(1, brain.time / 0.22)) + 0.12 * CGFloat(sin(brain.time * 1.9))
        } else if brain.act == .peek {
            // Turns over where you can't see it.
            tilt = brain.time > 1 ? .pi + 0.1 * CGFloat(sin(brain.time * 2.1)) : 0
        } else if brain.act == .tightrope {
            tilt = brain.wobble * 0.3
        } else if brain.act == .walk {
            tilt = -max(-1, min(1, v.dx / 500)) * 0.13
        } else if brain.act == .dance {
            tilt = 0.13 * CGFloat(sin(brain.time * 7.8))
        } else if brain.act == .arrive || brain.act == .sleep {
            tilt = 0.07 * CGFloat(sin(clock * 1.7))
        } else if brain.act == .dizzy {
            tilt = 0.16 * CGFloat(sin(brain.time * 6))
        }
        walkFeet(brain, tilt: tilt, dt)

        home.draw(brain.home, atHome: brain.atHome || brain.act == .peek, carried: (0..<brain.carrying).map { i in
            // On her back.
            CGPoint(x: brain.body.x - (facing * 15 - CGFloat(i % 3 - 1) * 10) * k, y: brain.body.y + (25 + CGFloat(i / 3) * 10) * k)
        }, pointer: brain.pointer, dt)
        let inside = brain.carrying > 0 || brain.atHome && ![.fly, .furnish].contains(brain.act)
        if inside != lyingIn {
            lyingIn = inside
            inside ? layer.insertSublayer(home.front, above: puppet) : layer.insertSublayer(home.front, above: home.layer)
        }
        drawSilk(brain, dt)
        puppet.position = brain.body
        paint(brain, tilt: tilt, speed: speed)
        puppet.contents = ctx.makeImage()
        drawBugs(brain)
        driftScraps(dt)
    }

    private func drawSilk(_ brain: PetBrain, _ dt: Double) {
        // The webs stay as they are once they're made, so they're only drawn again while they grow.
        if let w = brain.web {
            let now = [w.spun.isFinite ? min(w.spun, w.length) : w.length, w.corner.x]
            if webDrawn != now {
                web.show(w.silk(k))
                webDrawn = now
            }
        } else if webDrawn != nil {
            web.show(nil)
            webDrawn = nil
        }
        if let w = brain.net {
            let now = [min(w.spun, w.length), w.shot, w.hub.x, w.hub.y]
            if netDrawn != now {
                net.show(w.silk(k))
                netDrawn = now
            }
            // Shaking, it gets bigger and smaller around its middle.
            net.place(w.hub, at: w.hub, CGAffineTransform(scaleX: w.shake, y: w.shake), apart: 1 + 8 * abs(w.shake - 1))
        } else if netDrawn != nil {
            net.show(nil)
            netDrawn = nil
        }

        let silk = Silk(unit: k)
        var drawn = false
        /// Holds on to the edge of the screen with roots, or to anything else with a splash of web.
        func stuck(_ at: CGPoint, _ end: CGPoint, width: CGFloat, grown: CGFloat = 1) -> CGPoint {
            guard hypot(end.x - at.x, end.y - at.y) > 30 * k else {
                return at
            }
            if abs(at.y - brain.top) < 3 {
                return silk.roots(at: at, from: end, width: width, grown: grown, seed: Int(at.x) % 50)
            }
            silk.splat(at, radius: 20, width: width, grown: grown, seed: Int(at.x) % 50)
            return at
        }
        func throwing(_ from: CGPoint, _ to: CGPoint, _ out: CGFloat, width: CGFloat) {
            drawn = true
            if out < 1 {
                let tip = CGPoint(x: from.x + (to.x - from.x) * out, y: from.y + (to.y - from.y) * out)
                silk.cord(tip, from, width: width)
                silk.grasp(tip, from: from, width: width)
            } else {
                silk.cord(stuck(to, from, width: width), from, width: width)
            }
        }

        // A thread shoots out before it holds, and when she lets go of it, it snaps back.
        let out: CGFloat = brain.act == .fly ? min(1, brain.flown / 0.1) : 1
        if let h = held, brain.threadFrom.map({ hypot($0.x - h.at.x, $0.y - h.at.y) > 40 * k }) ?? true {
            if brain.act != .held, hypot(h.end.x - h.at.x, h.end.y - h.at.y) > 40 * k {
                loose.append((h.at, h.end, 0))
            }
            held = nil
        }
        if let from = brain.threadFrom {
            if brain.act == .held {
                // From your pointer, which has nothing to stick to.
                silk.cord(from, brain.body, width: 1.55)
                drawn = true
            } else {
                throwing(brain.body, from, out, width: 1.55)
                held = out < 1 ? nil : (from, brain.body)
            }
        }
        for i in loose.indices {
            loose[i].age += dt
            let l = loose[i], t = CGFloat(min(1, l.age / 0.26)), left = 1 - t * t
            // First the thread, then what held it.
            let grown = CGFloat(min(1, max(0, (0.5 - l.age) / 0.2)))
            if left > 0.05 {
                let top = stuck(l.at, l.end, width: 1.55)
                silk.cord(top, CGPoint(x: top.x + (l.end.x - top.x) * left, y: top.y + (l.end.y - top.y) * left), width: 1.55, swing: 26 * k * t)
            } else if grown > 0 {
                _ = stuck(l.at, l.end, width: 1.55 * grown, grown: grown)
            }
            drawn = true
        }
        loose.removeAll { $0.age > 0.5 }

        // The two she's pulled back on. They stay behind when she goes.
        if let s = brain.shot, !s.free {
            for post in s.posts {
                throwing(brain.body, post, s.fired ? 1 : CGFloat(min(1, s.loaded / 0.12)), width: 1.4 - 0.35 * s.strain)
            }
            strung = true
        } else if strung {
            strung = false
            if let s = brain.shot {
                loose += s.posts.map { ($0, s.rest, 0) }
            }
        }
        drawTrail(brain)

        let paw = CGPoint(x: brain.body.x + facing * 8 * k, y: brain.body.y - 8 * k)
        for (n, tip) in brain.castTips.enumerated() {
            silk.cord(tip, paw, width: 1.1, seed: n)
            silk.splat(tip, radius: 13, width: 1.1, seed: n)
            drawn = true
        }
        let hold = brain.act == .tightrope ? CGPoint(x: brain.ground.x, y: brain.ground.y + 2) : brain.body
        for end in brain.ropes {
            throwing(hold, end, CGFloat(min(1, brain.time / 0.12)), width: 1.4)
        }
        if brain.act == .shot, let s = brain.strands.last {
            silk.cord(stuck(s.from, s.to, width: 1.2), s.to, width: 1.2)
            drawn = true
        }
        threads.show(drawn ? silk : nil)
    }

    /// The threads between the places she bounced off. They only change when there's a new one, and when they go.
    private func drawTrail(_ brain: PetBrain) {
        let behind = brain.act == .shot ? Array(brain.strands.dropLast()) : brain.strands
        guard !behind.isEmpty else {
            if trailDrawn != nil {
                trail.show(nil)
                trailDrawn = nil
            }
            return
        }
        let now = behind.flatMap { [$0.from.x, $0.from.y, $0.to.x, $0.left] }
        guard now != trailDrawn else {
            return
        }
        trailDrawn = now
        let silk = Silk(unit: k)
        for (i, s) in behind.enumerated() where s.left > 0.02 {
            let end = Silk.mix(s.from, s.to, s.left), seed = Int(abs(s.from.x + s.from.y)) % 50 + i
            silk.cord(s.from, end, width: 1.1, swing: 30 * k * (1 - s.left), seed: seed)
            silk.splat(s.from, radius: 17, width: 1.1, grown: min(1, s.left * 3), seed: seed)
            if s.left == 1, i == behind.count - 1, brain.act != .shot, brain.act != .stuck {
                silk.splat(s.to, radius: 15, width: 1, seed: seed + 1)
            }
        }
        trail.show(silk)
    }

    // MARK: Painting

    /// A round shape with tufts of fur at the given angles.
    private func fluff(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, tufts: [(angle: CGFloat, size: CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        let steps = 60
        for i in 0..<steps {
            let a = CGFloat(i) / CGFloat(steps) * 2 * .pi
            var out: CGFloat = 0
            for t in tufts {
                var d = abs(a - t.angle)
                d = min(d, 2 * .pi - d)
                // Three spikes to a tuft, the middle one longest.
                for (off, share) in [(0, 1), (0.2, 0.66), (-0.2, 0.66)] as [(CGFloat, CGFloat)] {
                    out = max(out, t.size * share * max(0, 1 - abs(d - abs(off)) / 0.11))
                }
            }
            let p = CGPoint(x: c.x + cos(a) * (rx + out), y: c.y + sin(a) * (ry + out))
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }

    private func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
    }

    private func fill(_ path: CGPath, _ color: CGColor, line: CGFloat = 0) {
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
        if line > 0 {
            stroke(path, ComicBurst.ink, line)
        }
    }

    private func stroke(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width * k)
        ctx.strokePath()
    }

    /// Dots inside `shape` that grow along `direction`.
    private func halftone(_ shape: CGPath, _ color: CGColor, towards direction: CGPoint, pitch: CGFloat = 3.6, from start: CGFloat = 0) {
        let box = shape.boundingBoxOfPath, step = pitch * k
        let reach = (abs(direction.x) * box.width + abs(direction.y) * box.height) / 2
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        ctx.setFillColor(color)
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var x = box.minX + (row % 2 == 0 ? 0 : step / 2)
            while x < box.maxX {
                let along = ((x - box.midX) * direction.x + (y - box.midY) * direction.y) / reach
                let r = min(0.62, max(0, (along - start) * 0.75)) * step
                if r > 0.3 {
                    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                }
                x += step
            }
            y += step * 0.866
            row += 1
        }
        ctx.restoreGState()
    }

    private struct Limb {
        let hip: CGPoint, knee: CGPoint, ankle: CGPoint, foot: CGPoint
        let near: Bool
        var upper: CGPath { line(hip, knee) }
        var lower: CGPath { line(knee, foot) }
        var whole: CGPath {
            let p = CGMutablePath()
            p.move(to: hip)
            p.addLine(to: knee)
            p.addLine(to: foot)
            return p
        }
        func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
            let p = CGMutablePath()
            p.move(to: a)
            p.addLine(to: b)
            return p
        }
    }

    private func limb(_ i: Int, _ brain: PetBrain, tilt: CGFloat, sink: CGPoint) -> Limb {
        let side: CGFloat = i % 4 < 2 ? -1 : 1, outer = i % 4 == 0 || i % 4 == 3
        var hip = PetDrawing.turned(CGPoint(x: side * (outer ? 13 : 8) * k, y: (i < 4 ? -5 : 0) * k), tilt)
        hip.x += sink.x
        hip.y += sink.y
        var foot = CGPoint(x: feet[i].at.x - brain.body.x, y: feet[i].at.y - brain.body.y)
        let upper = 27 * k, lower = 35 * k
        var dx = foot.x - hip.x, dy = foot.y - hip.y
        var d = max(1, hypot(dx, dy))
        if d > upper + lower - 1 {
            let fit = (upper + lower - 1) / d
            dx *= fit
            dy *= fit
            d *= fit
            foot = CGPoint(x: hip.x + dx, y: hip.y + dy)
        }
        // A foot closer than the leg can fold is treated as just that close.
        let fold = max(d, lower - upper + 1)
        let along = (upper * upper - lower * lower + fold * fold) / (2 * fold)
        let out = sqrt(max(0, upper * upper - along * along))
        // Of the two ways to bend, the one with the knee up and out.
        let up = PetDrawing.turned(CGPoint(x: side * 0.5, y: 1), tilt)
        func knee(_ way: CGFloat) -> CGPoint {
            CGPoint(x: hip.x + dx / d * along - dy / d * out * way, y: hip.y + dy / d * along + dx / d * out * way)
        }
        let a = knee(1), b = knee(-1)
        let bend = a.x * up.x + a.y * up.y > b.x * up.x + b.y * up.y ? a : b
        let ankle = CGPoint(x: foot.x + (bend.x - foot.x) * 0.3, y: foot.y + (bend.y - foot.y) * 0.3)
        return Limb(hip: hip, knee: bend, ankle: ankle, foot: foot, near: i < 4)
    }

    private func paint(_ brain: PetBrain, tilt: CGFloat, speed: CGFloat) {
        ctx.clear(CGRect(x: -canvas / 2, y: -canvas / 2, width: canvas, height: canvas))
        let face = self.face(brain)
        let act = brain.act, f = facing
        if !brain.airborne, !brain.aloft, act != .perch, !brain.onWeb || brain.height > 0 {
            shadow(brain)
        } else if act == .fly, brain.flight?.anchor == nil {
            shadow(brain)
        }
        if speed > 420, brain.airborne {
            speedLines(brain.velocity, speed)
        }

        // The body goes down into a crouch and bounces on landing, while the feet stay put.
        let breath = CGFloat(sin(clock * (act == .sleep ? 1.5 : 3)))
        var sink = CGPoint(x: 0, y: -low * 10 * k - landed * 11 * k + breath * 0.7 * k)
        if act == .walk {
            sink.y += abs(CGFloat(sin(clock * 17))) * 2.6 * k
        } else if act == .dance {
            sink.y += abs(CGFloat(sin(brain.time * 7.8))) * 5 * k
        } else if act == .enjoy {
            sink.x += CGFloat(sin(brain.time * 11)) * 2.2 * k
        } else if act == .panic {
            sink.x += .random(in: -1.6...1.6) * k
        } else if brain.typing, pawBeat.contains(where: { $0 > 0 }) {
            sink.y -= 1.2 * k
        }
        let limbs = feet.indices.map { limb($0, brain, tilt: tilt, sink: sink) }

        // Stretched along a leap, squashed on landing.
        let pull = brain.airborne ? min(0.26, speed / 4200) : 0
        let squash = (brain.dangling ? 0 : landed * 0.24) + (act == .enjoy ? 0.04 * CGFloat(sin(brain.time * 22)) : 0) + 0.015 * breath
        let way = atan2(brain.velocity.dy, brain.velocity.dx)
        var press: CGFloat = 0, along: CGFloat = 0
        if let s = brain.shot {
            if act == .aim {
                press = -0.3 * s.strain
                along = atan2(s.way.dy, s.way.dx)
            } else if let h = s.hit {
                along = atan2(h.normal.dy, h.normal.dx)
                press = act == .stuck ? 0.4 + 0.16 * CGFloat(exp(-brain.time * 7) * cos(brain.time * 30))
                    : min(0.5, 0.2 + h.speed / 5000) * CGFloat(exp(-s.sinceHit * 11) * cos(s.sinceHit * 26))
            }
        }
        func pose() {
            ctx.translateBy(x: sink.x, y: sink.y)
            if pull > 0.02 {
                ctx.rotate(by: way)
                ctx.scaleBy(x: 1 + pull, y: 1 - pull * 0.6)
                ctx.rotate(by: -way)
            }
            if abs(press) > 0.01 {
                // Flat against what she hit, or long between the threads.
                ctx.rotate(by: along)
                ctx.scaleBy(x: 1 - press, y: 1 + press * 0.7)
                ctx.rotate(by: -along)
            }
            ctx.scaleBy(x: 1 + squash, y: 1 - squash)
            ctx.rotate(by: tilt)
        }

        let wag = act == .crouch ? CGFloat(sin(brain.time * 26)) * 3.4 : act == .dance ? CGFloat(sin(brain.time * 15.6)) * 2 : 0
        let back = CGPoint(x: (-19 * f * (1 + CGFloat(brain.full) * 0.03) + wag) * k, y: (7 + 5 * (1 - abs(f)) + rump * 11) * k)
        let head = CGPoint(x: 7 * f * k, y: (-rump * (act == .crouch ? 4 : 0)) * k)
        let rear: CGFloat = f >= 0 ? .pi : 0
        let rearUp = f >= 0 ? rear - 0.55 : rear + 0.55
        let belly = 1 + CGFloat(brain.full) * 0.065
        let abdomen = fluff(back, 20 * k * belly, 17.5 * k * belly, tufts: [(rearUp, 5 * k), (f >= 0 ? rear + 0.25 : 2 * .pi - 0.25, 4 * k)])
        let brow = .pi / 2 - f * 0.25
        let skull = fluff(head, 22.5 * k, 19 * k, tufts: [(brow, 7 * k), (brow + 0.75, 3.5 * k), (brow - 0.75, 3.5 * k),
                                                            (.pi + 0.35, 3.5 * k), (2 * .pi - 0.35, 3.5 * k)])

        if fan > 0.02 {
            ctx.saveGState()
            pose()
            tail(CGPoint(x: back.x, y: back.y), brain.time)
            ctx.restoreGState()
        }
        // Colour off register, then the white rim, all the way round everything.
        for (dx, color) in [(-2.6, ComicBurst.cyan), (2.6, ComicBurst.magenta), (0, ComicBurst.white)] as [(CGFloat, CGColor)] {
            ctx.saveGState()
            ctx.translateBy(x: dx * k, y: 0)
            for l in limbs {
                stroke(l.whole, color, 12.5)
            }
            pose()
            for shape in [abdomen, skull] {
                fill(shape, color)
                stroke(shape, color, 7)
            }
            ctx.restoreGState()
        }

        limbs.filter { !$0.near }.forEach(leg)
        ctx.saveGState()
        pose()
        rearEnd(abdomen, back)
        ctx.restoreGState()
        limbs.filter(\.near).forEach(leg)
        ctx.saveGState()
        pose()
        // Weaving, she watches her paws, and when you pause she looks up.
        let gaze = CGPoint(x: brain.gaze.x - brain.body.x, y: brain.gaze.y - brain.body.y)
        let look = brain.typing ? (brain.thinking ? gaze : CGPoint(x: brain.weavingSide * 60, y: 4)) : gaze
        headAndFace(skull, head, face, look: PetDrawing.turned(look, -tilt), time: brain.time)
        ctx.restoreGState()
        if act == .dizzy {
            for i in 0..<3 {
                let a = CGFloat(brain.time) * 6 + CGFloat(i) * 2.1
                ctx.saveGState()
                ctx.translateBy(x: cos(a) * 25 * k, y: (29 + sin(a) * 6) * k)
                fill(ComicBurst.star(points: 5, outer: 6.5 * k, inner: 2.8 * k, wobble: 0), PetDrawing.sock, line: 1.6)
                ctx.restoreGState()
            }
        }
    }

    /// Where it would land: smaller the higher it is.
    private func shadow(_ brain: PetBrain) {
        let near = 1 / (1 + brain.height / 90)
        let c = CGPoint(x: 0, y: -brain.lift - brain.height - 1)
        guard c.y > -canvas / 2 else {
            return
        }
        ctx.setFillColor(ComicBurst.ink.copy(alpha: 0.2)!)
        ctx.fillEllipse(in: CGRect(x: c.x - 38 * k * near, y: c.y - 7 * k * near, width: 76 * k * near, height: 15 * k * near))
    }

    private func speedLines(_ v: CGVector, _ speed: CGFloat) {
        let back = CGPoint(x: -v.dx / speed, y: -v.dy / speed), side = CGPoint(x: -back.y, y: back.x)
        for i in -2...2 {
            let off = CGFloat(i) * 11 * k + .random(in: -3...3), start = (34 - abs(CGFloat(i)) * 4) * k
            let long = min(60, speed / 18) * k * .random(in: 0.6...1)
            let line = CGMutablePath()
            line.move(to: CGPoint(x: back.x * start + side.x * off, y: back.y * start + side.y * off))
            line.addLine(to: CGPoint(x: back.x * (start + long) + side.x * off, y: back.y * (start + long) + side.y * off))
            stroke(line, ComicBurst.white, 4.4)
            stroke(line, i % 2 == 0 ? ComicBurst.ink : i < 0 ? ComicBurst.cyan : ComicBurst.magenta, 2.2)
        }
    }

    private func leg(_ l: Limb) {
        stroke(l.whole, ComicBurst.ink, 9)
        let shade = l.near ? PetDrawing.fur : PetDrawing.furDark
        stroke(l.lower, shade, 4.6)
        stroke(l.upper, shade, 6)
        // A yellow sock, and a band below the knee.
        stroke(l.line(l.ankle, l.foot), PetDrawing.sock, 4.8)
        let a = CGPoint(x: l.knee.x + (l.foot.x - l.knee.x) * 0.22, y: l.knee.y + (l.foot.y - l.knee.y) * 0.22)
        let b = CGPoint(x: l.knee.x + (l.foot.x - l.knee.x) * 0.36, y: l.knee.y + (l.foot.y - l.knee.y) * 0.36)
        ctx.setLineCap(.butt)
        stroke(l.line(a, b), ComicBurst.magenta, 5)
        ctx.setLineCap(.round)
    }

    private func rearEnd(_ shape: CGPath, _ c: CGPoint) {
        fill(shape, PetDrawing.coat)
        halftone(shape, PetDrawing.coatDots, towards: CGPoint(x: -facing * 0.5, y: 0.85), from: 0.05)
        // Its mark: a jagged bolt.
        ctx.saveGState()
        ctx.translateBy(x: c.x - facing * 3 * k, y: c.y + 3 * k)
        ctx.rotate(by: facing * 0.35)
        let bolt = CGMutablePath()
        for (i, p) in [(2, 12), (-7, -1), (-1, -1), (-3, -11), (7, 2), (1, 2)].enumerated() {
            let q = CGPoint(x: CGFloat(p.0) * k, y: CGFloat(p.1) * k)
            i == 0 ? bolt.move(to: q) : bolt.addLine(to: q)
        }
        bolt.closeSubpath()
        fill(bolt, PetDrawing.sock, line: 1.8)
        ctx.restoreGState()
        stroke(shape, ComicBurst.ink, 2.6)
    }

    /// The fan it opens to show off.
    private func tail(_ c: CGPoint, _ time: Double) {
        let count = 7
        for pass in 0..<2 {
            for i in 0..<count {
                let spread = (CGFloat(i) / CGFloat(count - 1) - 0.5) * 2.5 * fan
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                ctx.rotate(by: spread + 0.05 * CGFloat(sin(time * 15.6 + Double(i))))
                let long = (54 + (i % 2 == 0 ? 6 : 0)) * k * fan, wide = 10.5 * k
                let petal = CGMutablePath()
                petal.move(to: .zero)
                petal.addCurve(to: CGPoint(x: 0, y: long), control1: CGPoint(x: -wide * 0.6, y: long * 0.4), control2: CGPoint(x: -wide * 2, y: long))
                petal.addCurve(to: .zero, control1: CGPoint(x: wide * 2, y: long), control2: CGPoint(x: wide * 0.6, y: long * 0.4))
                if pass == 0 {
                    stroke(petal, ComicBurst.white, 8)
                } else {
                    let palette = ComicBurst.palettes[i % ComicBurst.palettes.count]
                    fill(petal, palette.fill)
                    halftone(petal, palette.dots, towards: CGPoint(x: 0, y: -1), pitch: 4.2, from: -0.2)
                    stroke(petal, ComicBurst.ink, 2.4)
                    fill(oval(CGPoint(x: 0, y: long * 0.79), 5 * k, 5 * k), ComicBurst.white, line: 2)
                    fill(oval(CGPoint(x: 0, y: long * 0.79), 2.2 * k, 2.2 * k), ComicBurst.ink)
                }
                ctx.restoreGState()
            }
        }
    }

    private func headAndFace(_ shape: CGPath, _ c: CGPoint, _ face: Face, look: CGPoint, time: Double) {
        fill(shape, PetDrawing.fur)
        halftone(shape, PetDrawing.furDark, towards: CGPoint(x: 0.45, y: -0.8), from: 0.12)
        halftone(shape, PetDrawing.furLight, towards: CGPoint(x: -0.5, y: 0.85), from: 0.42)
        stroke(shape, ComicBurst.ink, 2.8)

        ctx.saveGState()
        ctx.translateBy(x: c.x + facing * 5.5 * k, y: c.y)
        ctx.scaleBy(x: 1.12, y: 1.12)
        let f = facing
        // The little paws by its mouth.
        for side in [-1, 1] as [CGFloat] {
            let chew = face == .chewing ? CGFloat(sin(clock * 24 + Double(side))) * 2 : CGFloat(sin(clock * 2.3 + Double(side))) * 0.6
            fill(oval(CGPoint(x: side * 7.5 * k, y: (-16 + chew) * k), 4.2 * k, 5.2 * k), PetDrawing.furLight, line: 2.2)
        }
        for side in [-1, 1] as [CGFloat] {
            fill(oval(CGPoint(x: side * 14 * k - f * k, y: -7 * k), 3.4 * k, 2.2 * k), PetDrawing.blush)
            // The small pair of eyes, up on the sides.
            let small = CGPoint(x: side * 13.4 * k - f * 2 * k, y: 10.4 * k)
            if face == .asleep {
                stroke(arc(small, 2.6 * k, 1.4 * k), ComicBurst.ink, 1.8)
            } else {
                fill(oval(small, 3.1 * k, 3.3 * k), ComicBurst.ink)
                fill(oval(CGPoint(x: small.x - 0.9 * k, y: small.y + 1.1 * k), 1.1 * k, 1.1 * k), ComicBurst.white)
            }
        }
        eyes(face, look: look, time: time)
        mouth(face)
        ctx.restoreGState()
    }

    /// An arc that bulges up for a positive `rise`.
    private func arc(_ c: CGPoint, _ half: CGFloat, _ rise: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x - half, y: c.y - rise * 0.5))
        p.addQuadCurve(to: CGPoint(x: c.x + half, y: c.y - rise * 0.5), control: CGPoint(x: c.x, y: c.y + rise * 1.5))
        return p
    }

    private func eyes(_ face: Face, look: CGPoint, time: Double) {
        if clock > nextBlink + 0.11 {
            nextBlink = clock + (Int.random(in: 0..<4) == 0 ? 0.2 : .random(in: 1.8...4.6))
        }
        let blink = clock > nextBlink && face == .awake
        let far = max(1, hypot(look.x, look.y)), reach = min(1, far / 60)
        for side in [-1, 1] as [CGFloat] {
            // The eye further round the head is narrower.
            let narrow = 1 - 0.2 * max(0, side * facing)
            let c = CGPoint(x: side * 8.1 * k, y: 1.2 * k)
            let rx = 7.9 * narrow * k, ry = 8.7 * k
            if blink || face == .asleep || face == .yawn || (face == .stirring && side < 0) {
                stroke(arc(c, rx * 0.8, -3.4 * k), ComicBurst.ink, 2.8)
                continue
            }
            if face == .happy || face == .chewing {
                stroke(arc(CGPoint(x: c.x, y: c.y - k), rx * 0.82, 5.2 * k), ComicBurst.ink, 3)
                continue
            }
            let eye = oval(c, rx, ry)
            fill(eye, ComicBurst.white)
            if face == .dizzy {
                let spiral = CGMutablePath()
                for i in 0...26 {
                    let a = CGFloat(i) * 0.55 - CGFloat(time) * 9 * side, r = CGFloat(i) / 26 * rx * 0.86
                    let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    i == 0 ? spiral.move(to: p) : spiral.addLine(to: p)
                }
                stroke(spiral, ComicBurst.ink, 1.7)
            } else if face == .proud {
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                let beat = 1 + 0.12 * CGFloat(sin(clock * 12))
                ctx.scaleBy(x: beat, y: beat)
                fill(ComicBurst.star(points: 5, outer: 6.6 * k, inner: 3 * k, wobble: 0), PetDrawing.sock, line: 1.5)
                ctx.restoreGState()
            } else {
                let scared = face == .scared
                let size: CGFloat = scared ? 2.6 : face == .focused ? 6.1 : 5.7
                let room = scared ? 2 : 2.4 * k
                let p = CGPoint(x: c.x + look.x / far * reach * room * narrow, y: c.y + look.y / far * reach * room)
                let pupil = oval(p, size * narrow * k, size * 1.08 * k)
                ctx.saveGState()
                ctx.addPath(eye)
                ctx.clip()
                fill(pupil, ComicBurst.ink)
                if !scared {
                    // A crescent of colour at the bottom, and the light in its eye.
                    halftone(pupil, ComicBurst.cyan, towards: CGPoint(x: 0.2, y: -1), pitch: 2.5, from: 0.25)
                    fill(oval(CGPoint(x: p.x - 2 * k, y: p.y + 2.3 * k), 2.1 * k, 2.3 * k), ComicBurst.white)
                    fill(oval(CGPoint(x: p.x + 2.1 * k, y: p.y - 1.4 * k), 0.95 * k, 0.95 * k), ComicBurst.white)
                }
                ctx.restoreGState()
            }
            stroke(eye, ComicBurst.ink, 2.3)
            if face == .stirring {
                // One eye, half open.
                let lid = CGMutablePath()
                lid.addRect(CGRect(x: c.x - rx * 1.2, y: c.y + ry * 0.05, width: rx * 2.4, height: ry * 1.25))
                fill(lid, PetDrawing.fur)
                let edge = CGMutablePath()
                edge.move(to: CGPoint(x: c.x - rx * 1.1, y: c.y + ry * 0.05))
                edge.addLine(to: CGPoint(x: c.x + rx * 1.1, y: c.y + ry * 0.05))
                stroke(edge, ComicBurst.ink, 2.8)
            }
            if face == .focused {
                // A frown: the lid comes down towards the nose.
                let lid = CGMutablePath()
                lid.move(to: CGPoint(x: c.x - side * rx * 1.15, y: c.y + ry * 0.35))
                lid.addLine(to: CGPoint(x: c.x + side * rx * 1.15, y: c.y + ry * 0.95))
                lid.addLine(to: CGPoint(x: c.x + side * rx * 1.15, y: c.y + ry * 1.3))
                lid.addLine(to: CGPoint(x: c.x - side * rx * 1.15, y: c.y + ry * 1.3))
                lid.closeSubpath()
                fill(lid, PetDrawing.fur)
                let edge = CGMutablePath()
                edge.move(to: CGPoint(x: c.x - side * rx * 1.15, y: c.y + ry * 0.35))
                edge.addLine(to: CGPoint(x: c.x + side * rx * 1.15, y: c.y + ry * 0.95))
                stroke(edge, ComicBurst.ink, 2.8)
            }
        }
    }

    private func mouth(_ face: Face) {
        let c = CGPoint(x: 0, y: -10.2 * k)
        switch face {
        case .scared:
            fill(oval(c, 2.6 * k, 3.2 * k), ComicBurst.ink)
        case .yawn:
            fill(oval(CGPoint(x: 0, y: c.y), 5 * k, 5.6 * k), ComicBurst.ink)
            fill(oval(CGPoint(x: 0, y: c.y - 3 * k), 3 * k, 2 * k), PetDrawing.blush)
        case .asleep:
            stroke(arc(c, 2 * k, -1.4 * k), ComicBurst.ink, 1.9)
        case .chewing:
            stroke(arc(c, (2.4 + 1.4 * CGFloat(sin(clock * 22))) * k, -2 * k), ComicBurst.ink, 2.2)
        case .dizzy, .stirring:
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: -5 * k, y: c.y))
            for i in 1...4 {
                wave.addLine(to: CGPoint(x: (-5 + CGFloat(i) * 2.5) * k, y: c.y + (i % 2 == 0 ? -1.3 : 1.6) * k))
            }
            stroke(wave, ComicBurst.ink, 2)
        default:
            let wide: CGFloat = face == .awake || face == .focused ? 3.6 : 5.6
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: -wide * k, y: c.y + 1.4 * k))
            smile.addQuadCurve(to: CGPoint(x: wide * k, y: c.y + 1.4 * k), control: CGPoint(x: 0, y: c.y - wide * 1.2 * k))
            if wide > 5 {
                smile.closeSubpath()
                fill(smile, ComicBurst.ink, line: 1.8)
                fill(oval(CGPoint(x: 0, y: c.y - 1.5 * k), 2.3 * k, 1.1 * k), PetDrawing.blush)
            } else {
                stroke(smile, ComicBurst.ink, 2.1)
            }
            // Two tiny fangs.
            for side in [-1, 1] as [CGFloat] {
                let fang = CGMutablePath()
                fang.addLines(between: [CGPoint(x: side * wide * 0.72 * k, y: c.y + 0.8 * k), CGPoint(x: side * wide * 0.3 * k, y: c.y + 0.2 * k),
                                        CGPoint(x: side * wide * 0.5 * k, y: c.y - 2.8 * k)])
                fang.closeSubpath()
                fill(fang, ComicBurst.white)
            }
        }
    }

    private func drawBugs(_ brain: PetBrain) {
        for (id, l) in bugLayers where !brain.bugs.contains(where: { $0.id == id }) {
            l.removeFromSuperlayer()
            bugLayers[id] = nil
        }
        for bug in brain.bugs {
            let l = bugLayers[bug.id] ?? {
                let new = CALayer()
                new.bounds = CGRect(x: 0, y: 0, width: 44 * k, height: 44 * k)
                new.contentsScale = 2
                bugLayer.addSublayer(new)
                bugLayers[bug.id] = new
                return new
            }()
            l.contents = flies[Int(bug.age * 30) % 2]
            l.position = bug.position
            // It leans the way it wobbles.
            l.transform = CATransform3DMakeRotation(0.25 * CGFloat(sin(bug.age * 7 + bug.seed)), 0, 0, 1)
        }
    }

    /// A fly with its wings up, and with them down.
    private func paintFly(_ flap: CGFloat) -> CGImage? {
        ctx.clear(CGRect(x: -canvas / 2, y: -canvas / 2, width: canvas, height: canvas))
        for side in [-1, 1] as [CGFloat] {
            ctx.saveGState()
            ctx.rotate(by: side * (-0.75 + flap))
            let wing = oval(CGPoint(x: 0, y: 9 * k), 4.4 * k, 8 * k)
            stroke(wing, ComicBurst.white, 5)
            fill(wing, Ink.hex(0xD5F7FF), line: 1.7)
            ctx.restoreGState()
        }
        let torso = oval(.zero, 6.2 * k, 5.4 * k)
        stroke(torso, ComicBurst.white, 5)
        fill(torso, ComicBurst.ink)
        for side in [-1, 1] as [CGFloat] {
            fill(oval(CGPoint(x: side * 3 * k, y: 1.5 * k), 2.6 * k, 2.8 * k), ComicBurst.palettes[0].dots, line: 1.2)
        }
        let side = 88 * k
        return ctx.makeImage()?.cropping(to: CGRect(x: canvas - side / 2, y: canvas - side / 2, width: side, height: side))
    }

    /// Just the face, for a button.
    enum Portrait: CaseIterable {
        case awake, scared, dizzy, proud
    }

    func portrait(_ mood: Portrait) -> CGImage? {
        ctx.clear(CGRect(x: -canvas / 2, y: -canvas / 2, width: canvas, height: canvas))
        facing = 0
        let brow = CGFloat.pi / 2
        let skull = fluff(.zero, 22.5 * k, 19 * k, tufts: [(brow, 7 * k), (brow + 0.75, 3.5 * k), (brow - 0.75, 3.5 * k),
                                                        (.pi + 0.35, 3.5 * k), (2 * .pi - 0.35, 3.5 * k)])
        for (dx, color) in [(-2, ComicBurst.cyan), (2, ComicBurst.magenta), (0, ComicBurst.white)] as [(CGFloat, CGColor)] {
            ctx.saveGState()
            ctx.translateBy(x: dx * k, y: 0)
            fill(skull, color)
            stroke(skull, color, 7)
            ctx.restoreGState()
        }
        nextBlink = .infinity
        let face: Face = mood == .scared ? .scared : mood == .dizzy ? .dizzy : mood == .proud ? .proud : .awake
        headAndFace(skull, .zero, face, look: CGPoint(x: 0, y: -30), time: 0)
        let side = 62 * k * 2, middle = canvas
        return ctx.makeImage()?.cropping(to: CGRect(x: middle - side / 2, y: middle - side / 2, width: side, height: side))
    }

    // MARK: What flies off it

    private func emit(_ path: CGPath?, _ color: CGColor, at p: CGPoint, drift: CGVector, gravity: CGFloat = 0, spin: CGFloat = 0,
                      life: Double, line: CGFloat = 2) {
        guard let path = path else {
            return
        }
        var p = p
        let box = path.boundingBox
        if box.width > 40 * k, room.width > box.width {
            // Words stay where you can read them.
            p.x = min(max(p.x, room.minX + 6 - box.minX), room.maxX - 6 - box.maxX)
            p.y = min(max(p.y, room.minY + 6 - box.minY), room.maxY - 6 - box.maxY)
        }
        let scrap = Scrap(position: p, drift: drift, gravity: gravity, spin: spin, life: life)
        scrap.layer.path = path
        scrap.layer.fillColor = color
        scrap.layer.strokeColor = ComicBurst.ink
        scrap.layer.lineWidth = line
        scrap.layer.lineJoin = .round
        scrap.layer.opacity = 0
        scrapLayer.addSublayer(scrap.layer)
        scraps.append(scrap)
        if scraps.count > 40 {
            scraps.removeFirst().layer.removeFromSuperlayer()
        }
    }

    func show(_ event: PetBrain.Event) {
        let o = origin
        switch event {
        case .heart:
            emit(PetDrawing.heart(.random(in: 7...12) * k), ComicBurst.magenta, at: CGPoint(x: o.x + .random(in: -28...28) * k, y: o.y + 24 * k),
                 drift: CGVector(dx: .random(in: -16...16), dy: 70), life: 1.1)
        case .snore:
            emit(ComicBurst.lettering("Z", size: .random(in: 15...26) * k, maxWidth: 100), ComicBurst.cyan,
                 at: CGPoint(x: o.x + 22 * k, y: o.y + 14 * k), drift: CGVector(dx: 12, dy: 22), life: 2.4)
        case .word(let text):
            let big: CGFloat = text.count == 1 ? 46 : 27
            let color = ComicBurst.palettes[Int.random(in: 0..<ComicBurst.palettes.count)].fill
            let path = ComicBurst.lettering(text, size: big * k, maxWidth: 170 * k)
            // The same letters in ink, down and to the right, make it stand out.
            emit(path, ComicBurst.ink, at: CGPoint(x: o.x + 3 * k, y: o.y + 49 * k), drift: CGVector(dx: 0, dy: 22), life: 1.1, line: 5)
            emit(path, text == "!" ? PetDrawing.sock : color, at: CGPoint(x: o.x, y: o.y + 52 * k), drift: CGVector(dx: 0, dy: 22), life: 1.1, line: 2.4)
        case .dust:
            for side in [-1, 1] as [CGFloat] {
                for i in 0..<2 {
                    let r = CGFloat.random(in: 4...8) * k
                    emit(oval(.zero, r, r * 0.8), ComicBurst.white, at: CGPoint(x: o.x + side * 22 * k, y: o.y - 21 * k),
                         drift: CGVector(dx: side * (55 + 45 * CGFloat(i)), dy: 14 + 18 * CGFloat(i)), life: 0.38)
                }
            }
        case .confetti:
            for _ in 0..<5 {
                let color = ComicBurst.palettes[Int.random(in: 0..<ComicBurst.palettes.count)].fill
                emit(ComicBurst.star(points: Bool.random() ? 4 : 5, outer: .random(in: 5...9) * k, inner: 3 * k, wobble: 0), color,
                     at: CGPoint(x: o.x, y: o.y + 34 * k), drift: CGVector(dx: .random(in: -170...170), dy: .random(in: 130...270)),
                     gravity: 420, spin: .random(in: -9...9), life: 1.1, line: 1.8)
            }
        case .nom:
            show(.word(["NOM!", "YUM!", "CHOMP!", "GULP!"].randomElement()!))
        case .boop:
            emit(ComicBurst.lettering("BOING!", size: 25 * k, maxWidth: 150 * k), ComicBurst.palettes[0].fill,
                 at: CGPoint(x: o.x, y: o.y - 34 * k), drift: CGVector(dx: 0, dy: -14), life: 0.9, line: 2.4)
        case .zip, .notch:
            break
        case .twang(let power):
            emit(ComicBurst.lettering("TWANG!", size: (24 + 22 * power) * k, maxWidth: 240 * k), ComicBurst.white,
                 at: CGPoint(x: o.x, y: o.y - 46 * k), drift: CGVector(dx: 0, dy: -16), life: 0.9, line: 2.6)
        case .thud(let p, let force):
            emit(ComicBurst.star(points: 9, outer: (20 + 44 * force) * k, inner: (10 + 22 * force) * k, wobble: 0.14), PetDrawing.sock, at: p, drift: .zero, life: 0.26, line: 2.6)
            if force > 0.3 {
                emit(ComicBurst.lettering(["BONK!", "BOINK!", "DONK!", "BAP!"].randomElement()!, size: (20 + 20 * force) * k, maxWidth: 200 * k),
                     ComicBurst.palettes[Int.random(in: 0..<ComicBurst.palettes.count)].fill, at: CGPoint(x: p.x, y: p.y + 10 * k),
                     drift: CGVector(dx: 0, dy: 26), life: 0.7, line: 2.6)
            }
        case .fwip:
            emit(ComicBurst.lettering("FWIP!", size: 25 * k, maxWidth: 150 * k), ComicBurst.white,
                 at: CGPoint(x: o.x, y: o.y + 50 * k), drift: CGVector(dx: 0, dy: 20), life: 0.7, line: 2.4)
        }
    }

    private func driftScraps(_ dt: Double) {
        for i in scraps.indices {
            scraps[i].age += dt
            scraps[i].drift.dy -= scraps[i].gravity * CGFloat(dt)
            scraps[i].position.x += scraps[i].drift.dx * CGFloat(dt)
            scraps[i].position.y += scraps[i].drift.dy * CGFloat(dt)
            let s = scraps[i], t = s.age / s.life
            s.layer.position = s.position
            s.layer.opacity = Float(min(1, max(0, (1 - t) * 3)))
            // Pops in past its size and settles.
            let grow: CGFloat = s.age < 0.07 ? 0.6 : s.age < 0.14 ? 1.2 : 1
            s.layer.transform = CATransform3DRotate(CATransform3DMakeScale(grow, grow, 1), s.spin * CGFloat(s.age), 0, 0, 1)
        }
        scraps.removeAll { scrap in
            guard scrap.age >= scrap.life else {
                return false
            }
            scrap.layer.removeFromSuperlayer()
            return true
        }
    }

    static func heart(_ r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -r))
        path.addCurve(to: CGPoint(x: 0, y: r * 0.55), control1: CGPoint(x: -r * 1.9, y: r * 0.15), control2: CGPoint(x: -r * 0.8, y: r * 1.5))
        path.addCurve(to: CGPoint(x: 0, y: -r), control1: CGPoint(x: r * 0.8, y: r * 1.5), control2: CGPoint(x: r * 1.9, y: r * 0.15))
        path.closeSubpath()
        return path
    }
}
