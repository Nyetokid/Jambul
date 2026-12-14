import SwiftUI

extension UsageActivity {
    var compactLeading: some View { EmptyView() }
    var compactTrailing: some View { EmptyView() }
    var tab: some View { UsageTab(activity: self) }

    /// The bars and headline agree, including at the two warning levels.
    static func color(for used: Double, provider: UsageProvider) -> Color {
        used >= 0.95 ? .red : used >= 0.8 ? .yellow : provider.waterColor
    }
}

private extension UsageProvider {
    var waterColor: Color {
        switch self {
        case .claude: Color(red: 1, green: 0.66, blue: 0.48)
        case .codex: Color(red: 0.51, green: 0.87, blue: 1)
        case .antigravity: brandColor
        }
    }
}

/// An AI tool's symbol, drawn by Jambul rather than taken from the tool's logo: its initial in its own color, or `>_`
/// for Codex, the prompt its CLI opens with. Codex has no color of its own, so it takes the text's: white on the island,
/// black or white in Settings.
struct ProviderSymbol: View {
    let provider: UsageProvider
    var size: CGFloat
    var onIsland = true
    /// What VoiceOver reads, like the session's client; the tool's name otherwise.
    var name: String?

    var body: some View {
        ProviderSymbolShape(provider: provider)
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(Text(name ?? provider.displayName))
    }

    private var color: AnyShapeStyle {
        switch provider {
        case .claude, .antigravity: AnyShapeStyle(provider.brandColor)
        case .codex: onIsland ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)
        }
    }
}

/// The symbol's outline in its square: a capital in SF Pro Rounded Heavy, four fifths as tall as the square, or the
/// prompt as a thick stroke.
struct ProviderSymbolShape: Shape {
    let provider: UsageProvider

    func path(in rect: CGRect) -> Path {
        switch provider {
        case .claude: Self.initial(Self.c, in: rect)
        case .antigravity: Self.initial(Self.a, in: rect)
        case .codex: Self.prompt(in: rect)
        }
    }

    private static let c = outline(of: "C")
    private static let a = outline(of: "A")

    /// How far above the bottom of its square the symbol ends, as a share of the square, for standing it on a line of
    /// text: a capital fills four fifths of it, centered, and the prompt's underscore lies at three quarters, half its
    /// stroke below that.
    static func baselineInset(_ provider: UsageProvider) -> CGFloat {
        provider == .codex ? 1 - (0.75 + 0.13 / 2) : 0.1
    }

    /// A capital's outline at 100 pt from the system's rounded face, flipped so y grows downward.
    private static func outline(of character: String) -> Path {
        let base = NSFont.systemFont(ofSize: 100, weight: .heavy)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 100) } ?? base
        var characters = Array(character.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count),
              let glyph = CTFontCreatePathForGlyph(font, glyphs[0], nil) else { return Path() }
        return Path(glyph).applying(CGAffineTransform(scaleX: 1, y: -1))
    }

    /// The capital centered in `rect` by its own outline, not its line box, so C and A sit alike.
    private static func initial(_ outline: Path, in rect: CGRect) -> Path {
        let bounds = outline.boundingRect
        guard bounds.height > 0 else { return Path() }
        let scale = rect.height * 0.8 / bounds.height
        return outline
            .applying(CGAffineTransform(translationX: -bounds.midX, y: -bounds.midY))
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .applying(CGAffineTransform(translationX: rect.midX, y: rect.midY))
    }

    /// `>_` on a grid of 100: a chevron and an underscore, the stroke 13 wide.
    private static func prompt(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 100, y: rect.minY + rect.height * y / 100)
        }
        var path = Path()
        path.move(to: point(14, 25))
        path.addLine(to: point(45, 50))
        path.addLine(to: point(14, 75))
        path.move(to: point(55, 75))
        path.addLine(to: point(88, 75))
        return path.strokedPath(StrokeStyle(lineWidth: rect.height * 0.13, lineCap: .round, lineJoin: .round))
    }
}

/// One card per subscription, with a bar for each limit. In three columns only the bars carry percentages.
struct UsageTab: View {
    let activity: UsageActivity

    var body: some View {
        let providers = activity.enabled
        // From the top, so a subscription with fewer limits keeps its logo and name in line with the others'.
        HStack(alignment: .top, spacing: 8) {
            if providers.isEmpty {
                Text("Turn on a subscription in Settings")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            ForEach(Array(providers.enumerated()), id: \.element) { index, provider in
                UsageColumn(activity: activity, provider: provider, index: index, count: providers.count)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { activity.tabDidAppear() }
    }
}

private struct UsageColumn: View {
    let activity: UsageActivity
    let provider: UsageProvider
    let index: Int
    let count: Int
    private var showsTotal: Bool { count < 3 }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandIsVisible) private var isVisible
    @State private var appeared = false
    @State private var workingTurns = 0

    private var now: Date { activity.currentDate }
    private var reading: UsageReading? { activity.readings[provider] }
    private var fullest: UsageWindow? { reading?.fullest(at: now) }
    /// Claude's logo turns a step on each beat while Claude Code works, only while the open island shows it; between
    /// steps nothing moves, as with Keep Awake's eyes.
    private var turnsWhileWorking: Bool { provider == .claude && isVisible && !reduceMotion }

    var body: some View {
        let used = fullest?.used(at: now)
        let largeBoat = count == 1 && used != nil
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        logo
                        Text(provider.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .minimumScaleFactor(0.8)
                        if showsTotal, let used {
                            RollingNumber(UsageActivity.percentText(used), value: used, keeping: .trailing)
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(UsageActivity.color(for: used, provider: provider))
                                .monospacedDigit()
                                .fixedSize()
                                .animation(Motion.valueChange, value: UsageActivity.percentText(used))
                                .offset(y: appeared || reduceMotion ? 0 : Motion.Usage.riseFrom)
                                .opacity(appeared ? 1 : 0)
                        }
                    }
                    detail
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if count == 2, let used {
                    UsageTide(fraction: used, tint: provider.waterColor, shown: appeared)
                }
            }
            .frame(height: 46)
            // The longest label sets the start of both bars, including windows like "30d" and "90m".
            Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 6) {
                ForEach(Array(bars.enumerated()), id: \.offset) { offset, window in
                    UsageBar(window: window, provider: provider, now: now, shown: appeared, delay: barDelay(offset))
                }
            }
        }
        .padding(.trailing, largeBoat ? 92 : 0)
        .padding(.horizontal, showsTotal ? 11 : 8)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 94, alignment: .top)
        .overlay(alignment: .trailing) {
            if largeBoat, let used {
                UsageTide(fraction: used, tint: provider.waterColor, shown: appeared)
                    .scaleEffect(1.7)
                    .padding(.trailing, 31)
            }
        }
        .illustratedCard(provider.waterColor)
        .onAppear {
            withAnimation(reduceMotion ? Motion.Usage.reducedFade : Motion.Usage.pop.delay(stagger)) { appeared = true }
        }
        .task(id: turnsWhileWorking) {
            guard turnsWhileWorking else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: Motion.Usage.untilNextBeat())
                if activity.isClaudeWorking {
                    withAnimation(Motion.Usage.workingStep) { workingTurns += 1 }
                }
            }
        }
    }

    private var stagger: Double { Double(index) * Motion.Usage.popStagger }

    private func barDelay(_ offset: Int) -> Double { stagger + Double(offset) * Motion.Usage.fillStagger }

    /// Each limit once; Antigravity's buckets come down to the fullest five-hour and weekly ones.
    private var bars: [UsageWindow] {
        guard let reading else { return [] }
        guard provider == .antigravity else { return reading.windows }
        return Dictionary(grouping: reading.windows, by: \.label)
            .compactMap { _, windows in windows.max { $0.used(at: now) < $1.used(at: now) } }
            .sorted { $0.label < $1.label }
    }

    /// The symbol popping in, with a ring turning around Claude's while Claude Code works.
    private var logo: some View {
        ProviderSymbol(provider: provider, size: 15)
            .overlay {
                if provider == .claude, activity.isClaudeWorking {
                    Circle()
                        .trim(from: 0, to: 0.3)
                        .stroke(provider.brandColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 19, height: 19)
                        .rotationEffect(.degrees(-90 + Double(workingTurns) * Motion.Usage.workingStepAngle))
                }
            }
            .scaleEffect(appeared || reduceMotion ? 1 : Motion.Usage.popScale)
            .opacity(appeared ? 1 : 0)
    }

    @ViewBuilder private var detail: some View {
        if activity.needsConnecting.contains(provider) {
            Button("Connect") { activity.onConnect?(provider) }
                .buttonStyle(.islandProminent(tint: provider.brandColor))
                .controlSize(.small)
                // Keep the subscription name above the glass backdrop.
                .zIndex(-1)
        } else {
            Text(detailText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.76))
                .minimumScaleFactor(0.85)
                .help(detailText)
        }
    }

    private var detailText: String {
        if let problem = activity.problems[provider], reading == nil || provider == .codex { return problem }
        guard let reading, let fullest else { return String(localized: "No numbers yet") }
        if fullest.hasReset(at: now) { return String(localized: "limit reset") }
        if now.timeIntervalSince(reading.measuredAt) > 30 * 60, provider != .claude {
            return reading.measuredAt.formatted(.relative(presentation: .named))
        }
        return fullest.resetsAt.map { UsageActivity.resetText($0, now: now) } ?? ""
    }
}

/// The water and hull move together. Leave the sail above the water at 100%, and the hull visible at zero.
struct UsageTide: View {
    let fraction: Double
    let tint: Color
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let level = shown || reduceMotion ? min(max(fraction, 0), 1) : 0
        Circle().fill(.white.opacity(0.06))
            .frame(width: 42, height: 42)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    wave.fill(tint.opacity(0.42))
                    wave.fill(tint.opacity(0.58)).scaleEffect(x: -1, y: 1).offset(y: 4)
                    Image(.sailboat).offset(y: -13)
                }
                .offset(y: 32 - 16 * level)
                .animation(reduceMotion ? nil : Motion.Usage.fill, value: shown)
                .animation(reduceMotion ? nil : Motion.valueChange, value: fraction)
            }
            .clipShape(.circle)
            .accessibilityHidden(true)
    }

    private var wave: Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addCurve(to: CGPoint(x: 42, y: 1), control1: CGPoint(x: 12, y: -5), control2: CGPoint(x: 30, y: 7))
            path.addLine(to: CGPoint(x: 42, y: 42))
            path.addLine(to: CGPoint(x: 0, y: 42))
            path.closeSubpath()
        }
    }
}

/// One limit: its length, a thin bar filling to how much is used, and the percentage.
private struct UsageBar: View {
    let window: UsageWindow
    let provider: UsageProvider
    let now: Date
    let shown: Bool
    let delay: Double

    var body: some View {
        let used = window.used(at: now)
        let color = UsageActivity.color(for: used, provider: provider)
        GridRow {
            Text(window.label)
                .lineLimit(1)
                .frame(minWidth: 16, alignment: .leading)
                .foregroundStyle(.white.opacity(0.72))
            IslandProgressTrack(fraction: shown ? used : 0, tint: color, trackOpacity: 0.14)
                .frame(height: 4)
                .animation(Motion.Usage.fill.delay(delay), value: shown)
                .animation(Motion.valueChange, value: used)
            // As wide as "100%", the most a limit shows, so a limit that has run out keeps its percent sign on the line.
            Text(verbatim: UsageActivity.percentText(1))
                .hidden()
                .accessibilityHidden(true)
                .overlay(alignment: .trailing) {
                    RollingNumber(UsageActivity.percentText(used), value: used, keeping: .trailing)
                }
                .lineLimit(1)
                .foregroundStyle(used >= 0.8 ? color : .white.opacity(0.88))
                .monospacedDigit()
                .animation(Motion.valueChange, value: UsageActivity.percentText(used))
        }
        .font(.system(size: 10, weight: .semibold))
        .accessibilityElement(children: .combine)
    }
}
