import CoreGraphics
import Foundation

/// The pet as the stone in a slingshot: pulled back between two threads, let go, and then off the edges of the screen
/// and your windows until she's had enough. Positions are of the middle of her body.
struct Slingshot {
    /// Something solid in the way. `order` is how far back it is, 0 for the front window.
    struct Block {
        let id: Int
        let frame: CGRect
        let order: Int
    }

    struct Hit {
        let at: CGPoint
        /// Away from what she hit.
        let normal: CGVector
        let speed: CGFloat
        let block: Int?
    }

    /// A thread she left between two places she bounced off.
    struct Strand {
        let from: CGPoint
        var to: CGPoint
        var age = 0.0
        static let holds = 2.4, gone = 3.0
        /// How much of it is left, from `from`.
        var left: CGFloat {
            let t = CGFloat(min(1, max(0, (age - Strand.holds) / (Strand.gone - Strand.holds))))
            return 1 - t * t
        }
    }

    static let gravity: CGFloat = 1500

    let size: CGFloat
    /// Where the two threads hold, and where she hangs between them.
    let posts: [CGPoint]
    let rest: CGPoint
    let room: CGRect
    var blocks: [Block] = []
    /// Where you took hold of her.
    private let grip: CGPoint

    private(set) var at: CGPoint
    private(set) var velocity = CGVector.zero
    /// 0 to 1, how far the threads are stretched.
    private(set) var strain: CGFloat = 0
    /// Where she'd go, as a unit vector.
    private(set) var way = CGVector(dx: 0, dy: 1)
    private(set) var loaded = 0.0
    private(set) var fired = false
    /// Out of the threads.
    private(set) var free = false
    private(set) var flying = 0.0
    private(set) var bounces = 0
    private(set) var power: CGFloat = 0
    private(set) var spin: CGFloat = 0
    private var turning: CGFloat = 0
    /// What she last hit, and how long ago.
    private(set) var hit: Hit?
    private(set) var sinceHit = 9.0

    var radius: CGFloat { 22 * size }

    init(at body: CGPoint, mouse: CGPoint, in bounds: CGRect, size: CGFloat) {
        self.size = size
        let r = 22 * size
        room = CGRect(x: bounds.minX + r, y: bounds.minY + r, width: bounds.width - 2 * r, height: bounds.height - 2 * r)
        grip = mouse
        at = body
        // Pulls herself up a little, so there's somewhere to pull her down to.
        let up = min(max(body.y + 26 * size, bounds.minY + 190 * size), bounds.maxY - 120 * size)
        let reach = 120 * size
        rest = CGPoint(x: min(max(body.x, bounds.minX + reach), bounds.maxX - reach), y: up)
        let middle = rest
        posts = [-1, 1].map { CGPoint(x: middle.x + $0 * reach, y: middle.y + 62 * size) }
    }

    // MARK: Pulling

    /// Follows the pointer, less and less the further it gets.
    mutating func pull(to mouse: CGPoint, _ dt: Double) {
        loaded += dt
        let d = CGVector(dx: mouse.x - grip.x, dy: mouse.y - grip.y), far = hypot(d.dx, d.dy)
        strain = 1 - exp(-far / (190 * size))
        if far > 6 {
            way = CGVector(dx: -d.dx / far, dy: -d.dy / far)
        }
        let long = 215 * size * strain
        var to = CGPoint(x: rest.x - way.dx * long, y: rest.y - way.dy * long)
        if strain > 0.8 {
            // She can hardly hold it.
            let shiver = (strain - 0.8) * 13 * size
            to.x += CGFloat(sin(loaded * 71)) * shiver
            to.y += CGFloat(cos(loaded * 83)) * shiver
        }
        let ease = CGFloat(1 - exp(-dt * 26))
        at = fit(CGPoint(x: at.x + (to.x - at.x) * ease, y: at.y + (to.y - at.y) * ease))
    }

    private func fit(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, room.minX), room.maxX), y: min(max(p.y, room.minY), room.maxY))
    }

    mutating func fire() {
        fired = true
        power = strain
        let speed = 450 + 3150 * pow(strain, 1.35)
        velocity = CGVector(dx: way.dx * speed, dy: way.dy * speed)
        turning = -(way.dx < 0 ? -1 : 1) * (5 + 12 * strain)
        // Starts the way she's aimed.
        spin = lean
    }

    /// How far she's turned over while she's pulled back: headfirst towards where she's going.
    var lean: CGFloat {
        (atan2(way.dy, way.dx) - .pi / 2).remainder(dividingBy: 2 * .pi) * min(1, strain * 2)
    }

    // MARK: Flying

    /// Moves her on and returns what she hit on the way.
    mutating func fly(_ dt: Double) -> [Hit] {
        flying += dt
        sinceHit += dt
        spin += turning * CGFloat(dt)
        var hits: [Hit] = []
        // In steps shorter than she is, so she can't go through anything.
        let steps = max(1, Int((hypot(velocity.dx, velocity.dy) * CGFloat(dt) / (6 * size)).rounded(.up)))
        for _ in 0..<steps {
            if let h = step(CGFloat(dt) / CGFloat(steps)) {
                hits.append(h)
            }
        }
        return hits
    }

    private mutating func step(_ h: CGFloat) -> Hit? {
        if !free {
            // Straight on until she's past the threads.
            at.x += velocity.dx * h
            at.y += velocity.dy * h
            if (at.x - rest.x) * way.dx + (at.y - rest.y) * way.dy >= 0 {
                free = true
            }
        } else {
            velocity.dy -= Slingshot.gravity * h
            let slow = exp(-0.22 * h)
            velocity.dx *= slow
            velocity.dy *= slow
        }
        let before = at
        if free {
            at.x += velocity.dx * h
            at.y += velocity.dy * h
        }
        var normal: CGVector?, block: Int?
        if at.x < room.minX, velocity.dx < 0 {
            normal = CGVector(dx: 1, dy: 0)
        } else if at.x > room.maxX, velocity.dx > 0 {
            normal = CGVector(dx: -1, dy: 0)
        } else if at.y < room.minY, velocity.dy < 0 {
            normal = CGVector(dx: 0, dy: 1)
        } else if at.y > room.maxY, velocity.dy > 0 {
            normal = CGVector(dx: 0, dy: -1)
        } else if free, let (n, id) = struck(from: before) {
            normal = n
            block = id
        }
        at = fit(at)
        guard let n = normal else {
            return nil
        }
        if block != nil {
            at = before
        }
        free = true
        let into = -(velocity.dx * n.dx + velocity.dy * n.dy)
        // Livelier off the sides than off the floor.
        let spring: CGFloat = n.dy > 0 ? 0.62 : 0.78
        velocity.dx += n.dx * into * (1 + spring)
        velocity.dy += n.dy * into * (1 + spring)
        if n.dy != 0 {
            velocity.dx *= 0.93
        }
        let found = Hit(at: CGPoint(x: at.x - n.dx * radius, y: at.y - n.dy * radius), normal: n, speed: into, block: block)
        // Rolling along isn't bouncing.
        if into > 150 {
            bounces += 1
            hit = found
            sinceHit = 0
            turning = -(velocity.dx < 0 ? -1 : 1) * min(17, 3 + hypot(velocity.dx, velocity.dy) / 170)
        }
        return found
    }

    /// The side of a window she just ran into. Windows she's in front of already aren't in her way until she's left them.
    private func struck(from before: CGPoint) -> (CGVector, Int)? {
        for b in blocks {
            let solid = b.frame.insetBy(dx: -radius, dy: -radius)
            guard solid.contains(at), !solid.contains(before) else {
                continue
            }
            let n: CGVector
            if before.x <= solid.minX {
                n = CGVector(dx: -1, dy: 0)
            } else if before.x >= solid.maxX {
                n = CGVector(dx: 1, dy: 0)
            } else if before.y <= solid.minY {
                n = CGVector(dx: 0, dy: -1)
            } else {
                n = CGVector(dx: 0, dy: 1)
            }
            // An edge that's behind another window isn't there for you, so it isn't for her.
            let touch = CGPoint(x: at.x - n.dx * (radius + 3), y: at.y - n.dy * (radius + 3))
            if !blocks.contains(where: { $0.order < b.order && $0.frame.contains(touch) }) {
                return (n, b.id)
            }
        }
        return nil
    }
}
