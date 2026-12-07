import SwiftUI

/// A number that rolls to its new value, like a usage percentage or the battery's charge: the digits that changed slide
/// in as the old ones slide away, and the others stay still. Only as the value changes, so nothing moves at rest.
///
/// It stays one `Text`, laid out as before, and moves glyphs only as it draws them. SwiftUI's `numericText` transition
/// drew each frame's digits at a new scale, and CoreGraphics caches glyphs for every scale it draws: about 90 font cache
/// entries a roll, which took Jambul past 75 MB in a day of use (measured).
struct RollingNumber: View {
    private let text: String
    private let value: Double
    private let edge: HorizontalEdge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var history = History()

    /// - Parameters:
    ///   - value: Which way the digits roll: up as it grows, down as it falls.
    ///   - edge: The side that stays put as the number gains or loses a digit, as its container aligns it.
    init(_ text: String, value: Double, keeping edge: HorizontalEdge) {
        self.text = text
        self.value = value
        self.edge = edge
    }

    var body: some View {
        if reduceMotion {
            Text(verbatim: text)
        } else {
            let change = history.change(to: text, value: value, keeping: edge)
            Text(verbatim: text)
                .keyframeAnimator(initialValue: 1.0, trigger: text) { content, progress in
                    content
                        .textRenderer(DigitRoll(change: change, progress: progress, arriving: true))
                        .overlay(alignment: edge == .leading ? .leading : .trailing) {
                            Text(verbatim: change.previous)
                                .textRenderer(DigitRoll(change: change, progress: progress, arriving: false))
                                .accessibilityHidden(true)
                        }
                } keyframes: { _ in
                    MoveKeyframe(0)
                    SpringKeyframe(1, duration: Motion.Digits.roll.settlingDuration, spring: Motion.Digits.roll)
                    MoveKeyframe(1)
                    LinearKeyframe(1, duration: Motion.Digits.rest)
                }
        }
    }
}

extension RollingNumber {
    /// Which characters changed between the number shown before and the one shown now, and which way they roll.
    struct Change: Equatable, Sendable {
        var previous = ""
        /// The changed characters, counted from the side that stays put.
        var positions: Set<Int> = []
        var rising = true
        var edge = HorizontalEdge.trailing

        init() {}

        init(from previous: String, to current: String, rising: Bool, keeping edge: HorizontalEdge) {
            self.previous = previous
            self.rising = rising
            self.edge = edge
            let old = Self.characters(of: previous, from: edge), new = Self.characters(of: current, from: edge)
            positions = Set((0..<max(old.count, new.count)).filter {
                $0 >= old.count || $0 >= new.count || old[$0] != new[$0]
            })
        }

        private static func characters(of text: String, from edge: HorizontalEdge) -> [Character] {
            edge == .trailing ? Array(text.reversed()) : Array(text)
        }
    }

    /// The number shown last. Noted as the view draws a new number, so the first frame to show it already knows the one
    /// before; a class, so noting it doesn't draw the view again.
    final class History {
        private var text: String?
        private var value = 0.0
        private var change = Change()

        func change(to newText: String, value newValue: Double, keeping edge: HorizontalEdge) -> Change {
            defer {
                text = newText
                value = newValue
            }
            if let text, text != newText {
                change = Change(from: text, to: newText, rising: newValue >= value, keeping: edge)
            }
            return change
        }
    }
}

/// Draws the digits that changed on their way: in for the number now (`arriving`), out for the one before. Every other
/// glyph is drawn still, by the number now.
private struct DigitRoll: TextRenderer {
    let change: RollingNumber.Change
    /// 0 as the number changes, 1 once its digits are in place. The keyframes set it frame by frame, so the renderer
    /// isn't animatable: an animation around the number, like its color's, would otherwise blend into the roll.
    let progress: Double
    let arriving: Bool

    var displayPadding: EdgeInsets {
        EdgeInsets(top: Motion.Digits.room, leading: Motion.Digits.blur,
                   bottom: Motion.Digits.room, trailing: Motion.Digits.blur)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let glyphs = layout.flatMap { line in line.flatMap { run in run } }
        for (index, glyph) in glyphs.enumerated() {
            let position = change.edge == .trailing ? glyphs.count - 1 - index : index
            guard progress < 1, change.positions.contains(position) else {
                if arriving { context.draw(glyph) }
                continue
            }
            let shown = arriving ? progress : 1 - progress
            guard shown > 0 else { continue }
            var digit = context
            digit.opacity = shown
            // Growing, the new digit comes up from below and the old one leaves upward; falling, the other way.
            let direction: CGFloat = arriving == change.rising ? 1 : -1
            let height = glyph.typographicBounds.rect.height
            digit.translateBy(x: 0, y: direction * (1 - shown) * Motion.Digits.travel * height)
            digit.addFilter(.blur(radius: (1 - shown) * Motion.Digits.blur))
            // Quantized to the pixel grid at each offset on the way, blurred digits took new cache entries (measured).
            digit.draw(glyph, options: .disablesSubpixelQuantization)
        }
    }
}
