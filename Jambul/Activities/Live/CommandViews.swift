import SwiftUI

extension CommandActivity {
    var compactLeading: some View {
        Image(systemName: tabSymbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(tint)
            .accessibilityLabel(Text(title))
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
        }
    }

    var tab: some View { CommandTab(activity: self) }
}

/// A single line on Home, below the cards, for the command beside the notch.
struct CommandSummary: View {
    let activity: CommandActivity
    let run: CommandActivity.Run

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: activity.tabSymbol)
                .foregroundStyle(activity.tint)
                .islandGlyph(activity.compactGlyph)
            Text(verbatim: run.title).truncationMode(.middle)
            if activity.runs.count > 1 { Text("+\(activity.runs.count - 1)").foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            if let percent = run.percent {
                Text(verbatim: "\(percent)%").foregroundStyle(activity.tint)
            } else {
                CommandElapsed(start: run.started).foregroundStyle(activity.tint)
            }
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .font(IslandLayout.tabDetailFont)
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, HomeCardStyle.padding.leading)
        .frame(height: 18)
        .contentShape(.rect)
    }
}

private struct CommandTab: View {
    let activity: CommandActivity

    var body: some View {
        VStack(spacing: 8) {
            command
            if let problem = activity.problems.first {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    Text(verbatim: problem.name).truncationMode(.middle).help(problem.name)
                    Text(problem.reason).foregroundStyle(.orange).fixedSize()
                    Spacer(minLength: 0)
                    if activity.problems.count > 1 {
                        Text("+\(activity.problems.count - 1)").foregroundStyle(.secondary).fixedSize()
                    }
                    Button("Dismiss") { activity.dismissProblem() }
                        .buttonStyle(.island())
                }
                .font(IslandLayout.tabDetailFont)
            }
        }
        .lineLimit(1)
    }

    private var command: some View {
        HStack(spacing: 14) {
            if let run = activity.current {
                Image(systemName: activity.tabSymbol)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(activity.tint)
                    .islandGlyph(activity.compactGlyph)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: run.title)
                        .font(IslandLayout.tabTitleFont)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        CommandElapsed(start: run.started)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if let percent = run.percent {
                            Text(verbatim: "\(percent)%").foregroundStyle(activity.tint)
                        }
                    }
                    .font(IslandLayout.tabDetailFont)
                    if let percent = run.percent {
                        IslandProgressTrack(fraction: Double(percent) / 100, tint: activity.tint, trackOpacity: 0.16)
                            .frame(height: 4)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                controls
            } else if let result = activity.lastResult {
                Image(systemName: result.symbol).foregroundStyle(result.tint).font(.title)
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.title).font(IslandLayout.tabTitleFont)
                    if let subtitle = activity.resultSubtitle {
                        Text(subtitle).font(IslandLayout.tabDetailFont).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let detail = result.detail { Text(detail).monospacedDigit().foregroundStyle(.secondary) }
            }
        }
    }

    private var controls: some View {
        let awake = activity.keepAwake
        return VStack(alignment: .trailing, spacing: 6) {
            if activity.runs.count > 1 {
                Button("Next · \(activity.runs.count) running") { activity.next() }
                    .buttonStyle(.island())
            }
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
        }
        .fixedSize()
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
