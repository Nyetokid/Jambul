import SwiftUI

extension Peek {
    var isCommandDeparture: Bool { source == CommandActivity.source && topic == "departure" }
    var isCommandArrival: Bool { source == CommandActivity.source && topic == "completed" && motion == .bounce }
}

extension CommandActivity {
    var compactLeading: some View {
        TabImage(.train)
            .resizable().scaledToFit()
            .frame(width: compactLeadingWidth, height: IslandLayout.compactGlyphHeight)
            .accessibilityElement()
            .accessibilityLabel(Text(title))
            .modifier(CommandIndicator())
    }

    @ViewBuilder var compactTrailing: some View {
        if let run = current {
            Group {
                if let percent = run.percent {
                    Text(verbatim: "\(percent)%")
                } else {
                    CommandElapsed(start: run.started, compact: true)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
            .modifier(CommandIndicator())
        }
    }

    var page: some View { CommandPage(activity: self) }
}

private struct CommandIndicator: ViewModifier {
    @Environment(\.commandPageHost) private var host

    func body(content: Content) -> some View {
        content.accessibilityAddTraits(.isButton).accessibilityAction { host?.openCommandPage() }
    }
}

/// One short trip when a command starts or finishes. Only the full page maps distance to progress.
struct CommandTrain: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    var body: some View {
        TabImage(.train).resizable().scaledToFit()
            .frame(width: 28, height: 14)
            .offset(x: arrived || reduceMotion ? 0 : -24)
            .opacity(arrived || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(Motion.trainTravel) { arrived = true } }
            .accessibilityHidden(true)
    }
}

struct CommandDeparture: View {
    let peek: Peek
    let run: CommandActivity.Run?

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: run?.title ?? peek.title)
                    .font(IslandLayout.tabTitleFont).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text("Running")
                    if let percent = run?.percent { Text(verbatim: "\(percent)%").monospacedDigit() }
                }
                .font(IslandLayout.tabDetailFont).foregroundStyle(peek.tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TabImage(.railBridge).resizable()
                .frame(width: 120, height: 60)
                .overlay { CommandTrain().offset(x: 4, y: 1) }
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.leading, IslandLayout.peekInset)
        .accessibilityElement(children: .combine)
        .modifier(CommandIndicator())
    }
}

/// A shortcut on Home for the current command, including when another activity owns the notch.
struct CommandSummary: View {
    let activity: CommandActivity
    let run: CommandActivity.Run

    var body: some View {
        HStack(spacing: 4) {
            TabImage(.train).resizable().scaledToFit().frame(width: 19, height: 12)
                .islandGlyph(activity.compactGlyph)
                .accessibilityHidden(true)
            Text(verbatim: run.title).truncationMode(.middle)
            if activity.runs.count > 1 { Text("+\(activity.runs.count - 1)").fixedSize().foregroundStyle(.secondary) }
            if let percent = run.percent {
                Text(verbatim: "\(percent)%").fixedSize().foregroundStyle(activity.tint)
            } else {
                CommandElapsed(start: run.started).fixedSize().foregroundStyle(activity.tint)
            }
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .font(IslandLayout.tabDetailFont)
        .monospacedDigit()
        .lineLimit(1)
        .frame(height: 22)
        .help(run.title)
        .contentShape(.rect)
    }
}

private struct CommandPage: View {
    let activity: CommandActivity

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let run = activity.current {
                running(run)
            } else if let result = activity.lastResult {
                outcome(result)
            }
            if let problem = activity.problems.first {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    Text(verbatim: problem.name).truncationMode(.middle).help(problem.name)
                    Text(problem.reason).foregroundStyle(.orange).fixedSize()
                    Spacer(minLength: 0)
                    if activity.problems.count > 1 {
                        Text("+\(activity.problems.count - 1)").foregroundStyle(.secondary).fixedSize()
                    }
                    Button("Dismiss") { activity.dismissProblem(id: problem.id) }
                        .buttonStyle(.island())
                }
                .font(IslandLayout.tabDetailFont)
                .padding(.leading, 6)
                .background(.black.opacity(0.85), in: .capsule)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .tabLandscape { CommandRailway(run: activity.current) }
    }

    private func running(_ run: CommandActivity.Run) -> some View {
        let compact = !activity.problems.isEmpty
        return VStack(alignment: .leading, spacing: compact ? 2 : 5) {
            Text(verbatim: run.title)
                .font(.system(size: compact ? 15 : 20, weight: .semibold))
                .truncationMode(.middle)
                .help(run.title)
            HStack(spacing: 7) {
                Image(systemName: activity.tabSymbol)
                    .islandGlyph(activity.compactGlyph)
                    .accessibilityHidden(true)
                if let percent = run.percent {
                    Text(verbatim: "\(percent)%")
                }
                CommandElapsed(start: run.started)
                    .font(IslandLayout.tabDetailFont)
                    .foregroundStyle(.white.opacity(0.72))
            }
            .font(.system(size: compact ? 13 : 16, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(activity.tint)
            controls
        }
        .padding(.trailing, 156)
    }

    private func outcome(_ result: Peek) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: result.symbol).foregroundStyle(result.tint)
                Text(result.title).minimumScaleFactor(0.8)
            }
            .font(IslandLayout.tabTitleFont)
            HStack(spacing: 8) {
                if let subtitle = activity.resultSubtitle {
                    Text(subtitle).truncationMode(.middle).help(subtitle)
                }
                if let detail = result.detail { Text(detail).monospacedDigit().fixedSize() }
            }
            .font(IslandLayout.tabDetailFont)
            .foregroundStyle(.secondary)
        }
        .padding(.trailing, 144)
    }

    private var controls: some View {
        let awake = activity.keepAwake
        return HStack(spacing: 6) {
            if awake.isOn {
                Text(awake.untilCommandsFinish ? String(localized: "Awake until done") : String(localized: "Keep Awake on"))
                    .font(IslandLayout.tabDetailFont)
                    .foregroundStyle(awake.tint)
            } else if !awake.isLive {
                Button("Keep Awake") {
                    if activity.isLive { awake.startUntilCommandsFinish() }
                }
                .buttonStyle(.islandProminent(tint: awake.tint))
                .help("Keep the display on until all monitored commands finish")
            }
            if activity.runs.count > 1 {
                Button("Next · \(activity.runs.count) running") { activity.next() }
                    .buttonStyle(.island())
            }
        }
        .fixedSize()
        .frame(height: IslandButtonStyle.height)
    }
}

/// A station stands in for commands without a progress report. Switching commands starts a new trip.
private struct CommandRailway: View {
    let run: CommandActivity.Run?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TabImage(.railBridge)
            .overlay(alignment: .topLeading) {
                if let run, let percent = run.percent {
                    TabImage(.train)
                        .offset(x: 64 + 104 * CGFloat(percent) / 100, y: 56)
                        .animation(reduceMotion ? nil : Motion.trainTravel, value: percent)
                        .id(run.id)
                } else {
                    TabImage(.station).offset(x: 105, y: 24)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// No ticking for an invisible island or a compact percentage.
private struct CommandElapsed: View {
    let start: Date
    var compact = false
    @Environment(\.islandIsVisible) private var visible

    var body: some View {
        if visible {
            TimelineView(.periodic(from: start, by: 1)) { context in
                label(at: context.date)
            }
        } else {
            label(at: .now)
        }
    }

    private func label(at date: Date) -> Text {
        let seconds = max(0, date.timeIntervalSince(start).rounded(.down))
        if compact, seconds >= 3600 { return Text(KeepAwakeActivity.compactOnFor(seconds)) }
        return Text(verbatim: TimerActivity.format(seconds))
    }
}
