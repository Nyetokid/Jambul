import SwiftUI

extension View {
    /// Fade the illustration's color toward the text, keeping the same dark base across tabs.
    func illustratedCard(_ tint: Color, radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(Color(white: 0.08))
                .overlay {
                    shape.fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.02)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .overlay { shape.strokeBorder(.white.opacity(0.09), lineWidth: 1).allowsHitTesting(false) }
    }
}
