import AppKit

/// Decides when a fast flick of the mouse becomes a swing, and how the hand trails behind the pointer.
/// The hand hangs on a spring: it lags, overshoots and settles back on the exact spot.
struct SwingMotion {
    enum Phase: Equatable {
        case idle
        /// On the web, since the given time.
        case swinging(CFTimeInterval)
        /// Back on the spot, with the web pulling away.
        case lettingGo(CFTimeInterval)
    }

    static let shootTime = 0.08
    static let letGoTime = 0.2
    private static let cooldown = 1.0
    /// How far a flick has to go, in screen widths.
    private static let distance: CGFloat = 0.1
    private static let longest = 1.4
    private static let stiffness: CGFloat = 15   // radians a second
    private static let damping: CGFloat = 0.5

    private(set) var phase = Phase.idle
    /// Where the hand is drawn, relative to the pointer.
    private(set) var offset = CGPoint.zero
    private(set) var anchor = CGPoint.zero

    private var hand = CGPoint.zero
    private var handSpeed = CGVector.zero
    private var last: (point: CGPoint, time: CFTimeInterval)?
    private var speed = CGVector.zero
    /// The current quick move: how far it has gone and the fastest it has been.
    private var run: CGFloat = 0
    private var top: CGFloat = 0
    /// Takes a description of each quick move that ended without a swing, for the log.
    var onMiss: ((String) -> Void)?
    private var ended = -Double.infinity

    var isActive: Bool { phase != .idle }

    /// Moves everything on to `now`. Returns true when a swing starts.
    mutating func update(to p: CGPoint, at now: CFTimeInterval, in bounds: CGRect, allowed: Bool, effort: SwingEffort = .normal) -> Bool {
        defer { last = (p, now) }
        guard let last = last, now > last.time, now - last.time < 0.1 else {
            // The first reading, or the first after a pause: nothing to measure a speed from.
            if last == nil || now - (last?.time ?? now) >= 0.1 {
                speed = .zero
                run = 0
                top = 0
                if isActive {
                    stop(at: now)
                }
            }
            return false
        }
        let dt = CGFloat(now - last.time)
        let step = CGVector(dx: p.x - last.point.x, dy: p.y - last.point.y)
        let blend = 1 - exp(-dt / 0.03)
        speed.dx += (step.dx / dt - speed.dx) * blend
        speed.dy += (step.dy / dt - speed.dy) * blend
        let pace = hypot(speed.dx, speed.dy)
        // Measured in screen widths, but a very wide display doesn't ask for a faster hand.
        let width = min(bounds.width, 1700)
        let needed = width * effort.speed
        if pace > needed * 0.45 {
            run += hypot(step.dx, step.dy)
            top = max(top, pace)
        } else {
            if run > width * 0.08, phase == .idle {
                onMiss?("\(Int(top)) pt/s over \(Int(run)) pt, needs \(Int(needed)) over \(Int(width * SwingMotion.distance))")
            }
            run = 0
            top = 0
        }

        switch phase {
        case .idle:
            // The fastest moment counts even if the move is already slowing down when it has gone far enough.
            guard allowed, top > needed, run > width * SwingMotion.distance, now - ended > SwingMotion.cooldown else {
                return false
            }
            // The web catches the top of the screen, ahead of where the hand is going.
            let ahead = p.x + speed.dx / pace * bounds.width * 0.3
            anchor = CGPoint(x: min(max(ahead, bounds.width * 0.04), bounds.width * 0.96), y: bounds.maxY)
            hand = p
            handSpeed = CGVector(dx: speed.dx * 0.6, dy: speed.dy * 0.6)
            offset = .zero
            phase = .swinging(now)
            return true
        case .swinging(let start):
            guard allowed else {
                stop(at: now)
                return false
            }
            let pieces = max(1, Int((dt * 240).rounded(.up)))
            let h = dt / CGFloat(pieces), k = SwingMotion.stiffness
            for i in 1...pieces {
                let t = CGFloat(i) / CGFloat(pieces)
                let target = CGPoint(x: last.point.x + step.dx * t, y: last.point.y + step.dy * t)
                handSpeed.dx += (k * k * (target.x - hand.x) - 2 * SwingMotion.damping * k * handSpeed.dx) * h
                handSpeed.dy += (k * k * (target.y - hand.y) - 2 * SwingMotion.damping * k * handSpeed.dy) * h
                hand.x += handSpeed.dx * h
                hand.y += handSpeed.dy * h
            }
            offset = CGPoint(x: hand.x - p.x, y: hand.y - p.y)
            // Never so far that it's unclear where the pointer is.
            let far = hypot(offset.x, offset.y), limit = bounds.height * 0.16
            if far > limit {
                offset = CGPoint(x: offset.x * limit / far, y: offset.y * limit / far)
                hand = CGPoint(x: p.x + offset.x, y: p.y + offset.y)
            }
            let settled = far < 1.5 && hypot(handSpeed.dx, handSpeed.dy) < 60 && now - start > 0.25
            if settled || now - start > SwingMotion.longest {
                stop(at: now)
            }
            return false
        case .lettingGo(let start):
            if now - start > SwingMotion.letGoTime {
                phase = .idle
            }
            return false
        }
    }

    /// Puts the hand back on the pointer at once, such as for a click.
    mutating func stop(at now: CFTimeInterval) {
        guard case .swinging = phase else {
            return
        }
        offset = .zero
        ended = now
        phase = .lettingGo(now)
    }
}

/// How fast a flick has to be to start a swing.
enum SwingEffort: String, CaseIterable {
    case easy, normal, hard

    var title: String {
        switch self {
        case .easy: return "Easy"
        case .normal: return "Normal"
        case .hard: return "Hard"
        }
    }

    /// In screen widths a second.
    var speed: CGFloat {
        switch self {
        case .easy: return 0.9
        case .normal: return 1.4
        case .hard: return 2.4
        }
    }
}

/// Draws the strand from the fingertip to where it caught the top of the screen.
final class WebLine {
    let layer = CALayer()
    private var silk: SilkLayer?
    private var unit: CGFloat = 0

    init() {
        layer.isHidden = true
    }

    func draw(_ motion: SwingMotion, from tip: CGPoint, at now: CFTimeInterval, unit: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.isHidden = !motion.isActive
        let a = motion.anchor
        func along(_ t: CGFloat) -> CGPoint {
            CGPoint(x: tip.x + (a.x - tip.x) * t, y: tip.y + (a.y - tip.y) * t)
        }
        if silk == nil || self.unit != unit {
            silk?.layer.removeFromSuperlayer()
            let new = SilkLayer(unit: unit * 1.5)
            new.place()
            layer.addSublayer(new.layer)
            silk = new
            self.unit = unit
        }
        let web = Silk(unit: unit * 1.5)
        switch motion.phase {
        case .idle:
            return
        case .swinging(let start):
            let out = CGFloat(min(1, (now - start) / SwingMotion.shootTime))
            if out < 1 {
                web.cord(along(out), tip, width: 1.7)
                web.grasp(along(out), from: tip, width: 1.7)
            } else {
                web.cord(web.roots(at: a, from: tip, width: 1.9), tip, width: 1.7)
            }
        case .lettingGo(let start):
            // The loose end whips up to the anchor, and then the roots let go.
            let t = CGFloat(min(1, (now - start) / SwingMotion.letGoTime)), left = max(0, 1 - t * t * 1.25)
            let split = web.roots(at: a, from: tip, width: 1.9 * min(1, (1 - t) * 4), grown: min(1, (1 - t) * 4))
            if left > 0.05 {
                web.cord(split, CGPoint(x: split.x + (tip.x - split.x) * left, y: split.y + (tip.y - split.y) * left), width: 1.7, swing: 40 * unit * t)
            }
        }
        silk?.show(web)
    }
}
