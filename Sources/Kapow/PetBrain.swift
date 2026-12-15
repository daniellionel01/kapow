import CoreGraphics
import Foundation

/// What the desk pet is up to and where it is. Knows nothing about drawing, so it can be run without a screen.
struct PetBrain {
    enum Mood: Equatable {
        /// Coming down from the top of the screen on its thread.
        case dropping
        /// Up and about: follows the pointer, or sits near it.
        case awake
        case happy
        case startled
        /// On its way up for a nap, then asleep.
        case climbing
        case napping
    }

    enum Event {
        case heart, alarm, snore, boop
    }

    private static let followFrom: CGFloat = 320
    private static let followTo: CGFloat = 150
    static let napAfter = 25.0

    private(set) var mood = Mood.dropping
    private(set) var position: CGPoint
    private(set) var velocity = CGVector.zero
    /// Turned upside down while it hangs, in radians.
    private(set) var angle: CGFloat = .pi
    /// Where its thread is stuck, while it's on one.
    private(set) var anchor: CGPoint?
    private(set) var walking = false
    var onEvent: ((Event) -> Void)?

    private var bounds: CGRect
    private var landing: CGFloat
    private var moodTime = 0.0
    private var stillFor = 0.0
    private var stroked = 0.0
    private var wakeful = 0.0
    private var lastMouse: CGPoint
    private var threat = CGPoint.zero

    var asleep: Bool { mood == .napping }
    var hanging: Bool { anchor != nil }

    init(in bounds: CGRect, mouse: CGPoint) {
        self.bounds = bounds
        lastMouse = mouse
        let x = min(max(mouse.x + 160, bounds.minX + 80), bounds.maxX - 80)
        position = CGPoint(x: x, y: bounds.maxY + 40)
        landing = PetBrain.landing(near: mouse, in: bounds)
        anchor = CGPoint(x: x, y: bounds.maxY)
    }

    private static func landing(near mouse: CGPoint, in bounds: CGRect) -> CGFloat {
        min(max(mouse.y - 40, bounds.minY + 90), bounds.maxY - 260)
    }

    private mutating func become(_ new: Mood) {
        mood = new
        moodTime = 0
        walking = false
    }

    mutating func update(_ dt: Double, mouse: CGPoint) {
        moodTime += dt
        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)
        lastMouse = mouse
        stillFor = moved > 1 ? 0 : stillFor + dt
        let gap = CGVector(dx: mouse.x - position.x, dy: mouse.y - position.y)
        let distance = hypot(gap.dx, gap.dy)
        var goal = CGVector.zero

        switch mood {
        case .dropping:
            let left = position.y - landing
            goal.dy = -min(620, max(90, left * 5))
            turn(to: left < 120 ? 0 : .pi, dt)
            if left <= 2 {
                anchor = nil
                become(.awake)
            }
        case .awake:
            turn(to: 0, dt)
            if distance > PetBrain.followFrom {
                walking = true
            } else if distance < PetBrain.followTo {
                walking = false
            }
            if walking {
                let pace = min(560, max(130, (distance - 100) * 1.7))
                goal = CGVector(dx: gap.dx / distance * pace, dy: gap.dy / distance * pace)
            }
            // Moving the pointer back and forth over it is petting.
            stroked = distance < 42 && moved > 0.5 ? stroked + dt : max(0, stroked - dt * 0.5)
            if stroked > 0.45 {
                stroked = 0
                become(.happy)
            } else if stillFor > PetBrain.napAfter {
                anchor = CGPoint(x: position.x, y: bounds.maxY)
                become(.climbing)
            }
        case .happy:
            turn(to: 0, dt)
            if Int(moodTime / 0.35) != Int((moodTime - dt) / 0.35) || moodTime == dt {
                onEvent?(.heart)
            }
            if moodTime > 1.5 {
                become(.awake)
            }
        case .startled:
            turn(to: 0, dt)
            let away = CGVector(dx: position.x - threat.x, dy: position.y - threat.y)
            let far = max(1, hypot(away.dx, away.dy))
            let pace = 900 * max(0, 1 - moodTime / 0.7)
            goal = CGVector(dx: away.dx / far * pace, dy: away.dy / far * pace)
            if moodTime > 1.3 {
                become(.awake)
            }
        case .climbing:
            turn(to: .pi, dt)
            let left = bounds.maxY - 150 - position.y
            goal.dy = min(260, max(40, left * 3))
            if left <= 2 {
                become(.napping)
            }
            wake(moved, dt)
        case .napping:
            angle = .pi + 0.09 * CGFloat(sin(moodTime * 1.3))
            if Int(moodTime / 1.6) != Int((moodTime - dt) / 1.6) {
                onEvent?(.snore)
            }
            wake(moved, dt)
        }

        // It speeds up and slows down rather than starting and stopping dead.
        let ease = CGFloat(1 - exp(-dt * (mood == .startled ? 30 : 11)))
        velocity.dx += (goal.dx - velocity.dx) * ease
        velocity.dy += (goal.dy - velocity.dy) * ease
        position.x = position.x + velocity.dx * dt
        position.y = position.y + velocity.dy * dt
        if anchor == nil {
            position.x = min(max(position.x, bounds.minX + 45), bounds.maxX - 45)
            position.y = min(max(position.y, bounds.minY + 45), bounds.maxY - 45)
        }
    }

    private mutating func turn(to target: CGFloat, _ dt: Double) {
        angle += (target - angle) * CGFloat(1 - exp(-dt * 7))
    }

    /// A nudge of the mouse isn't enough to wake it, but using it is.
    private mutating func wake(_ moved: CGFloat, _ dt: Double) {
        wakeful = moved > 2 ? wakeful + dt : max(0, wakeful - dt * 0.4)
        if wakeful > 0.35 {
            drop()
        }
    }

    private mutating func drop() {
        wakeful = 0
        landing = PetBrain.landing(near: lastMouse, in: bounds)
        become(.dropping)
    }

    /// A click somewhere on the screen. Gentle ones on the pet are welcome; big ones nearby are not.
    mutating func click(at p: CGPoint, level: Int) {
        let distance = hypot(p.x - position.x, p.y - position.y)
        let scary = level == 5 ? 700 : level == 4 ? 380 : level == 3 ? 160 : 0
        if distance < CGFloat(scary) {
            onEvent?(.alarm)
            threat = p
            if hanging {
                drop()
            } else {
                become(.startled)
            }
        } else if distance < 46 {
            onEvent?(.boop)
            hanging ? drop() : become(.happy)
        }
    }

    mutating func celebrate() {
        if hanging {
            drop()
        } else {
            become(.happy)
        }
    }
}
