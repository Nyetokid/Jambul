import SwiftUI

/// The island never becomes key, so keep the labels and hit areas independent of the system button style.
/// Only the primary action takes the activity's color.
struct IslandButtonStyle: ButtonStyle {
    /// A capsule's height, and a round button's size unless it says otherwise.
    nonisolated static let height: CGFloat = 26
    nonisolated static let roundSize: CGFloat = 32

    /// Round, for a symbol, rather than a capsule sized to its label.
    var isRound = false
    /// Filled with `tint`: the one action a tab most offers.
    var isProminent = false
    var tint: Color = .white
    /// How wide and tall a round button is.
    var size: CGFloat = Self.roundSize

    func makeBody(configuration: Configuration) -> some View {
        let height = isRound ? size : Self.height
        configuration.label
            .labelStyle(.titleOnly)
            .font(.system(size: isRound ? 13 : 12, weight: .semibold))
            .foregroundStyle(isProminent ? Color.black.opacity(0.85) : Color.white.opacity(0.9))
            .padding(.horizontal, isRound ? 0 : 12)
            .frame(width: isRound ? size : nil, height: height)
            .modifier(IslandGlassButton(isPressed: configuration.isPressed, tint: isProminent ? tint : nil))
    }
}

extension ButtonStyle where Self == IslandButtonStyle {
    /// A capsule sized to its label, like "Turn Off" or "Until Done".
    static func island() -> Self { IslandButtonStyle() }

    /// The main action, like "Turn On", with dark text on the activity's color.
    static func islandProminent(tint: Color) -> Self { IslandButtonStyle(isProminent: true, tint: tint) }

    /// A round button holding a symbol.
    static func islandIcon(tint: Color = .white, prominent: Bool = false,
                           size: CGFloat = IslandButtonStyle.roundSize) -> Self {
        IslandButtonStyle(isRound: true, isProminent: prominent, tint: tint, size: size)
    }
}
