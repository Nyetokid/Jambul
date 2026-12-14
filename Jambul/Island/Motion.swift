import AppKit
import SwiftUI

/// Motion tokens for the island. Every animation goes through here so the feel stays consistent
/// and can be tuned in one place.
@MainActor
enum Motion {
    /// How long the island waits after the pointer leaves before it closes.
    static let exitGrace: Duration = .milliseconds(120)
    /// Gap between haptic taps: far enough apart to read as separate taps, close enough to read as one signal.
    static let hapticTapSpacing: Duration = .milliseconds(80)
    /// How late the system may fire the island's timers. Its default leeway added up to 40 ms to the hover intent.
    static let timerTolerance: Duration = .milliseconds(5)

    /// With more than two activities live, how long each of those past the first shows left of the notch before the
    /// next takes its place. One small change every few seconds, only while they take turns, like Keep Awake's blinks.
    static let compactTurn: Duration = .seconds(6)
    /// How late a turn may come, so the system can line it up with other work.
    static let compactTurnTolerance: Duration = .milliseconds(500)

    /// How long the island takes to come back to rest. Hidden for a full-screen app, its window only goes once that
    /// motion is over, so a peek that came out shrinks away rather than vanishing.
    static let returnToRest: Duration = .milliseconds(500)

    /// How long the island takes to settle after any change: every spring it moves on has come to rest by then (the
    /// slowest, the arrival lift, in 0.9 s; `MotionTests` checks). Its panel only shrinks to fit it after this, so the
    /// panel never cuts off a spring still moving.
    static let islandSettles: Duration = .seconds(1)

    /// A single glint along the bottom edge as the opening spring settles.
    static let edgeShine: Animation = .timingCurve(0.35, 0.12, 0.35, 1, duration: 0.64).delay(0.04)

    /// A control rising under the pointer and sinking on press.
    static let buttonLift: CGFloat = 1.035
    static let buttonPress: Animation = .spring(duration: 0.2, bounce: 0)

    /// Keep Awake's eyes blinking: shut and open again in this long.
    static let eyeBlink: TimeInterval = 0.3
    /// When in a blink the eyes are shut: they snap shut over the first 40% and ease open over the rest.
    static let eyeBlinkShutAt: Double = 0.4
    /// How far the eyes squeeze in a blink.
    static let eyeShut: CGFloat = 0.1
    /// The wait between beats, a little different each time so the eyes read as alive rather than ticking. Nothing
    /// moves in between, so the eyes cost next to nothing (measured with the single eye before them: no more
    /// WindowServer CPU than with Keep Awake off); an animation that never stops cost WindowServer about 16 CPU points.
    static let eyeBlinkGap: ClosedRange<TimeInterval> = 8...12
    /// How late a beat may come. They are a little random anyway, so the system may line them up with other work.
    static let eyeBlinkTolerance: Duration = .milliseconds(500)
    /// How many beats are a glance rather than a blink.
    static let eyeGlanceShare: Double = 0.3
    /// A glance: aside, a moment's look, and back.
    static let eyeGlance: TimeInterval = 1.0
    /// The eyes shutting, in a blink and as Keep Awake turns off.
    static var eyeShutting: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeIn) }
    /// The eyes opening, after a blink.
    static var eyeOpening: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeOut) }
    /// The eyes popping open as Keep Awake turns on: a spring that stretches them a little past open, then settles in
    /// about half a second.
    static let eyePopStiffness: CGFloat = 320
    static let eyePopDamping: CGFloat = 18
    /// One eye peeking from its sleep as the pointer rests on the face: half open, and a little faint.
    static let eyePeek: CGFloat = 0.55
    static let eyePeekOpacity: Double = 0.8
    /// How long the eyes take to close as Keep Awake turns off: plainly, or with a smile or heavy lids first. Keep Awake
    /// leaves the island once they have.
    static func eyesClosing(_ closing: EyesClosing) -> Duration {
        switch closing {
        case .plain: .milliseconds(500)
        case .smile, .tired: .milliseconds(1_200)
        }
    }
    /// A peek's eyes wait until the peek is out before they close.
    static let peekEyesWait: Duration = .milliseconds(350)

    /// The lift as the pointer arrives. Slow and unbouncy, so it is still moving near top speed when the hover intent
    /// ends and flows straight into opening. A quicker, bouncier lift settled first, and opening then read as a
    /// second step after a pause.
    static let arrivalLift = Spring(duration: 0.55, bounce: 0)

    static func animation(from previous: IslandPresentation, to next: IslandPresentation) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : .spring(spring(from: previous, to: next))
    }

    /// The spring the island moves on from one presentation to the next.
    static func spring(from previous: IslandPresentation, to next: IslandPresentation) -> Spring {
        switch next {
        case .idle: Spring(duration: 0.35, bounce: 0)
        case .compact: Spring(duration: 0.4, bounce: 0.2)
        case .lifted:
            // Folding back after a click is a close, so it moves like one.
            previous == .expanded ? Spring(duration: 0.35, bounce: 0) : arrivalLift
        // A peek is news arriving, so it bounces; opening under the pointer is the owner's own move, and stays calmer.
        case .peek: Spring(duration: 0.45, bounce: 0.25)
        case .expanded: Spring(duration: 0.45, bounce: 0.15)
        }
    }

    /// Content arrives just after the shape starts growing, and leaves before it shrinks.
    static var contentTransition: AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: 0.15)) }
        return .asymmetric(
            insertion: AnyTransition(.blurReplace).animation(.easeOut(duration: 0.22).delay(0.08)),
            removal: AnyTransition(.blurReplace).animation(.easeIn(duration: 0.1)))
    }

    /// The highlight and incoming content settle together, with little overshoot.
    static var tabChange: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.32, bounce: 0.06)
    }

    /// A tab's symbol brightening under the pointer.
    static let tabHover: Animation = .easeOut(duration: 0.15)

    /// How far a tab's content travels as it comes in.
    static let tabSlide: CGFloat = 14

    /// A tab's content coming in from the side its tab lies on, while the content it replaces fades where it is. Only
    /// the arrival has a direction: a view leaving keeps the transition it last had, which can face the old way.
    static func tabContentTransition(arrivingFrom edge: HorizontalEdge) -> AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: 0.15)) }
        return .asymmetric(
            insertion: .offset(x: edge == .trailing ? tabSlide : -tabSlide).combined(with: .opacity),
            removal: .opacity.animation(.easeOut(duration: 0.13)))
    }

    /// A value changing, like a usage percentage taking a new color, and a symbol trading places with another, like
    /// pause with play. Only as the value changes, so nothing moves at rest.
    static var valueChange: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(valueSpring)
    }

    private nonisolated static let valueSpring = Spring(duration: 0.4, bounce: 0)

    /// A number's changed digits rolling to their new value (`RollingNumber`), on the same spring as `valueChange`:
    /// each new digit comes up from below as the number grows, or down from above as it falls, while the old one
    /// leaves the other way, both faded and blurred on the way.
    enum Digits {
        static let roll = valueSpring
        /// The spring stops just short of its target, so the digits then rest exactly in place for a few frames.
        static let rest: TimeInterval = 0.05
        /// How far a digit travels, as a share of its height.
        static let travel: CGFloat = 0.6
        static let blur: CGFloat = 3
        /// Room around the number for a digit on its way: its travel and blur at the largest size that rolls (20 pt).
        static let room: CGFloat = 20
    }

    /// One glyph giving way to another in the same spot, like a session's ring to its check mark.
    static var glyphSwap: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }

    /// How long the glyph left of the notch takes to reach its place in the open island: the opening spring is all but
    /// there by then. Its place stays empty until it lands.
    static let glyphFlight: Duration = .milliseconds(260)
    /// The glyph that flew giving way to the one that belongs there, which can be drawn differently.
    static let glyphLanding: Animation = .easeOut(duration: 0.12)

    /// Sunrise and balloon takeoff. The countdown's own ticks never start a spring.
    static let landscapeLift: Animation = .spring(duration: 0.5, bounce: 0.12)
    /// Move between reported percentages without overshooting the end of the bridge.
    static let trainTravel: Animation = .timingCurve(0.27, 0.68, 0.39, 1, duration: 0.55)

    /// The bell on "Timer done" waits for the peek to come out of its blur before it rings.
    static let timerRingAfter: Duration = .milliseconds(300)

    /// An activity's tab trading what it shows, like the timer's quick starts for its countdown.
    static var tabStateChange: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0)
    }

    private static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The usage limits: each motion plays once, as something happens, so nothing moves at rest. The exceptions step on
    /// one shared beat while Claude Code works, and only while the open island shows them: Claude's logo here, and a
    /// working session's ring (`Agent`).
    enum Usage {
        /// A logo turning in as a peek or the tab comes out.
        static let turn: Animation = .spring(duration: 0.9, bounce: 0.45)
        static let turnFrom: Double = -90
        static let turnScale: Double = 0.6
        /// A logo popping in, one after another across the tab.
        static let pop: Animation = .spring(duration: 0.45, bounce: 0.5)
        static let popStagger: Double = 0.06
        static let popScale: Double = 0.4
        /// Antigravity's logo rising past its place and settling, as if weightless.
        static let float: Animation = .spring(duration: 1.0, bounce: 0.55)
        static let floatFrom: CGFloat = 7
        /// A bar filling to its level as the tab or a peek comes out.
        static let fill: Animation = .easeOut(duration: 0.75).delay(0.15)
        static let fillStagger: Double = 0.08
        /// The bar of a limit that started over, draining from full.
        static let drain: Animation = .easeOut(duration: 1.0).delay(0.4)
        /// One step of a beat: a pulse for urgency, a jump for good news.
        static let beat: Animation = .spring(duration: 0.22, bounce: 0.3)
        static let pulseScales: [Double] = [1, 1.3, 1, 1.2, 1]
        static let bounceOffsets: [Double] = [0, -6, 0, -2, 0]
        /// A logo whose limit ran out: smaller, tilted and dim, like it nodded off.
        static let fallAsleep: Animation = .easeInOut(duration: 1.2).delay(0.45)
        static let asleepScale: Double = 0.8
        static let asleepTilt: Double = -18
        static let asleepOpacity: Double = 0.45
        static let sparks: Animation = .easeOut(duration: 0.75).delay(0.4)
        static let sparkReach: CGFloat = 14
        /// The tab's large number rising into place.
        static let riseFrom: CGFloat = 7
        /// The tab coming in with Reduce Motion: only a fade.
        static let reducedFade: Animation = .easeOut(duration: 0.2)
        /// Claude's logo while Claude Code works, only while the open island shows it: a step of one ray each beat,
        /// with nothing moving in between. A turn that never stops cost about 25 CPU points in WindowServer (measured).
        static let workingBeat: TimeInterval = 2
        /// How long until the next beat. Beats fall on whole multiples of `workingBeat` on the clock, so everything
        /// stepping on it moves at the same moment and Jambul wakes once for all of it.
        static func untilNextBeat(after date: Date = .now) -> Duration {
            let into = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: workingBeat)
            return .seconds(workingBeat - into)
        }
        static let workingStep: Animation = .spring(duration: 0.6, bounce: 0.3)
        static let workingStepAngle: Double = 36
    }

    /// One-shot offsets from the bird's resting pose, in seconds and drawing units or degrees.
    enum Bird {
        static let glance = 0.09, lean = 0.19, follow = 0.32
        static let crestBounce = 0.32
        static let lidTimes: [NSNumber] = [0, 0.84, 1]
        typealias Track = [(Double, Double)]
        static let blink: Track = [(0, 0), (1.57, 0), (1.65, -0.94), (1.74, 0)]
        static let wake: Track = [(0, -0.86), (0.24, -0.86), (0.39, 0)]
        static let stretch: Track = [(0, -0.09), (0.17, -0.09), (0.51, 0.06), (0.87, 0)]
        static let spread: Track = [(0, 0), (0.17, 0), (0.52, 62), (0.87, 0)]
        static let wave: Track = [(0, 0), (0.17, 0), (0.52, 62), (0.81, 8), (1.09, 112),
                                  (1.33, 82), (1.54, 118), (1.75, 84), (1.94, 110), (2.24, 0)]
        static let curious: Track = [(0, 0), (0.35, 14), (0.73, 0)]
        static let sunset: Track = [(0, 0), (0.28, -4), (0.57, -4), (0.78, 0)]
        static let yawn: Track = [(0, 0), (0.15, 0), (0.64, 3.25), (1.16, 0)]
        static let doze: Track = [(0, 0), (0.66, -8), (1.18, 4), (1.45, 0)]

        static let rise: Track = [(0, 202), (0.48, -8), (0.59, 0)]
        static let startled: Track = [(0, 0), (0.45, 0), (0.53, -0.1), (0.65, 0.06), (0.87, -0.07), (0.98, 0)]
        static let hop: Track = [(0, 0), (0.52, 0), (0.7, -11), (0.88, 0)]
        static let flutter: Track = [(0, 0), (0.26, 48), (0.5, -20), (0.7, 35), (0.97, 0)]
        static let point: Track = [(0, 0), (0.95, 0), (1.19, 37), (1.86, 37), (2.14, 0)]
        static let read: Track = [(0, 0), (1.06, 0), (1.22, 6), (1.94, 6), (2.16, 0)]
        static let bounce: Track = [(0, 0), (0.46, 15), (0.71, -13), (0.99, 10), (1.24, 0)]

        static let tap: Track = [(0, 0), (0.56, 0), (0.7, -10), (0.79, 0), (0.92, -10), (1.01, 0)]
        static let question: Track = [(0, 0), (0.58, 0), (0.85, 13), (1.32, -8), (1.86, 0)]
        static let raise: Track = [(0, 0), (0.62, 0), (0.98, 102), (1.26, 94), (1.57, 66), (2.12, 0)]
        static let aside: Track = [(0, 0), (0.62, 0), (0.98, -8), (1.46, -8), (1.91, 0)]
        static let greet: Track = [(0, 0), (0.59, 0), (0.88, 113), (1.1, 82), (1.33, 116), (1.56, 66), (2.09, 0)]
        static let nod: Track = [(0, 0), (0.65, 0), (0.8, 10), (0.97, 0), (1.12, 7), (1.28, 0)]
        static let proud: Track = [(0, 0), (0.51, 0), (0.78, 0.065), (1.15, 0.055), (1.54, 0)]
        static let wink: Track = [(0, 0), (0.65, 0), (0.74, 1), (1.07, 1), (1.16, 0)]
        static let clap: Track = [(0, 0), (0.52, 0), (0.8, -94), (0.98, -44), (1.15, -94), (1.51, 0)]
        static let lower: Track = [(0, 0), (0.52, 0), (0.8, 20), (0.98, 11), (1.15, 20), (1.51, 0)]
        static let reach: Track = [(0, 0), (0.52, 0), (0.8, 12), (0.98, 0), (1.15, 12), (1.51, 0)]
        static let smile: Track = [(0, 0), (0.58, 0), (0.7, 1), (1.34, 1), (1.45, 0)]
        static let shine: Track = [(0, 0), (0.49, 0), (0.74, 1), (1.08, 0.45), (1.26, 1), (1.72, 0)]
        static let shake: Track = [(0, 0), (0.55, 0), (0.73, -7), (0.94, 7), (1.14, -5), (1.33, 0)]
        static let drop: Track = [(0, 0), (0.64, 0), (0.83, 1), (1.68, 1), (1.94, 0)]
        static let trickle: Track = [(0, 0), (0.69, 0), (1.94, 18)]
        static let ponder: Track = [(0, 0), (1.32, 0), (1.61, 10), (1.93, 10), (2.24, 0)]
        static let twice: Track = [(0, 0), (0.58, 0), (0.75, 6), (1.08, 6), (1.25, -2), (1.55, 6), (2, 6), (2.24, 0)]
        static let tired: Track = [(0, 0), (0.56, 0), (1.09, 3.25), (1.62, 0)]
        static let sag: Track = [(0, 0), (0.62, 0), (1.25, -0.08), (1.72, 0)]
        static let jolt: Track = [(0, 0), (0.55, 0), (0.69, 0.12), (0.82, -0.04), (1, 0)]
        static let fan: Track = [(0, 0), (0.48, 0), (0.68, 68), (0.88, -8), (1.08, 68), (1.28, -8),
                                 (1.48, 68), (1.68, -8), (1.88, 68), (2.16, 0)]
        static let pant: Track = [(0, 0), (0.65, 0.2), (0.9, -0.22), (1.13, 0.2), (1.38, -0.22), (1.61, 0.2), (1.91, 0)]
        static let wobble: Track = [(0, 0), (0.62, 0), (0.94, -12), (1.38, 12), (1.72, -7), (2.15, 0)]
        static let roll: Track = [(0, 0), (0.61, 0), (0.94, -5), (1.28, 0), (1.62, 5), (1.98, 0)]
        static let unplug: Track = [(0, 0), (0.49, 0), (0.67, 10), (1, 0)]
        static let bow: Track = [(0, 0), (0.64, 0), (1.08, 12), (1.54, 12), (2.02, 0)]
        static let reverence: Track = [(0, 0), (0.65, 0), (0.82, 1), (1.65, 1), (1.82, 0)]
    }

    enum Mascot {
        /// How long before the peek closes Si Jambul starts to duck.
        static let duck: Duration = .milliseconds(383)
    }

    /// Coding sessions: the tower signal and the badges in completion peeks.
    enum Agent {
        /// A single transmission when a session starts waiting for an answer.
        static let signal: Animation = .easeOut(duration: 0.48)
        @MainActor static var signalSpread: AnyTransition { .scale(scale: 0.55).combined(with: .opacity) }

        /// A finished turn's badge, as the peek comes out of its blur: the logo settles in, the ring around it closes
        /// from where the working ring's arc ends, the check pops onto the ring and draws itself, and one ripple spreads
        /// from the ring as it lands. About a second; nothing moves after.
        static func logoArrive(_ index: Int = 0) -> Animation {
            .spring(duration: 0.5, bounce: 0.35).delay(0.1 + 0.07 * Double(index))
        }
        static let logoFrom: CGFloat = 0.6
        /// How much of the ring is already drawn as the completion peek appears.
        static let ringFrom: CGFloat = 0.3
        static let ringClose: Animation = .easeInOut(duration: 0.5).delay(0.18)
        static let checkPop: Animation = .spring(duration: 0.4, bounce: 0.45).delay(0.6)
        static let checkDraw: Animation = .easeOut(duration: 0.25).delay(0.72)
        static let ripple: Animation = .easeOut(duration: 0.7).delay(0.62)
        /// How far past the ring the ripple spreads, as a part of its size.
        static let rippleGrowth: CGFloat = 0.6
        /// The shake waits for the peek to come out, rather than playing while it is still blurred.
        static let shakeAfter: Duration = .milliseconds(350)
        static let shake: Animation = .spring(duration: 0.12, bounce: 0.2)
        static let shakeOffsets: [Double] = [0, -5, 5, -3, 3, 0]
    }
}
