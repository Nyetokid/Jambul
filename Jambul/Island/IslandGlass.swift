import SwiftUI

/// Keep the glass local to each background. A shared container draws its backdrop over the island's labels.
struct IslandGlass: View {
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let solid = reduceTransparency || contrast == .increased
        ZStack {
            if solid {
                Capsule().fill(tint ?? Color(white: 0.21))
                if contrast == .increased {
                    Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 1)
                }
            } else {
                Color.clear.glassEffect(.regular.tint(tint).interactive(interactive && !reduceMotion), in: .capsule)
                // The fill above the glass keeps dark button labels legible even against a black backdrop.
                let base = tint ?? .white
                let opacities = tint == nil ? [0.22, 0.11, 0.16] : [0.94, 0.84, 0.9]
                let wash = LinearGradient(colors: opacities.map { base.opacity($0) }, startPoint: .top, endPoint: .bottom)
                let rim = LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.04), .white.opacity(0.21)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
                Capsule().fill(wash).strokeBorder(rim, lineWidth: 0.75)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A square frame makes the capsule a circle. Keep the hit area fixed as the button lifts and sinks.
struct IslandGlassButton: ViewModifier {
    let isPressed: Bool
    var tint: Color? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                IslandGlass(tint: tint, interactive: true)
                    .brightness(isPressed ? -0.08 : isHovered ? 0.055 : 0)
            }
            .scaleEffect(reduceMotion ? 1 : isPressed ? 0.96 : isHovered ? Motion.buttonLift : 1)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
            .animation(Motion.buttonPress, value: isPressed)
            .animation(Motion.tabHover, value: isHovered)
    }
}

/// One reflection across the lower edge as the island opens, never a repeating animation.
struct IslandGlint: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var crossed = false

    var body: some View {
        if !reduceMotion && !reduceTransparency && contrast == .standard {
            GeometryReader { proxy in
                let width = proxy.size.width * 0.42
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .white.opacity(0.08), location: 0.4),
                    .init(color: .white.opacity(0.34), location: 0.68),
                    .init(color: .white.opacity(0.08), location: 0.85),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
                .frame(width: width)
                .offset(x: crossed ? proxy.size.width : -width)
            }
            .frame(height: 1)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { withAnimation(Motion.edgeShine) { crossed = true } }
        }
    }
}
