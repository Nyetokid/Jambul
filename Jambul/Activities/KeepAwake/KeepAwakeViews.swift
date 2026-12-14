import SwiftUI

extension KeepAwakeActivity {
    /// Room beside the notch for how long it has been on: "9h59", the longest (`compactOnFor`), is 34 pt wide there
    /// (measured).
    static let timeSlotWidth: CGFloat = 36

    /// Its eyes, which open as it turns on and close as it turns off.
    var compactLeading: some View {
        KeepAwakeEyes(size: .compact, isOpen: !isClosing, opensAsItAppears: justTurnedOn, closing: closing,
                      tint: tint, lidColor: tint.opacity(0.7))
            .accessibilityHidden(true)
    }

    /// How long it has been on, in its color, so the two sides read as one thing: awake, for so long.
    @ViewBuilder var compactTrailing: some View {
        if let since {
            KeepAwakeMinutes(since: since) { date in
                Text(Self.compactOnFor(date.timeIntervalSince(since)))
            }
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
        }
    }

    var tab: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .leading) {
                if isOn, let since {
                    KeepAwakeMinutes(since: since) { date in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Self.headline(since: since, at: date))
                                .font(IslandLayout.tabHeadlineFont)
                                .monospacedDigit()
                            Text(self.untilCommandsFinish ? String(localized: "Until commands finish")
                                 : Self.detailLine(since: since, at: date, untilAgentsFinish: self.untilAgentsFinish))
                                .font(IslandLayout.tabDetailFont)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .transition(Motion.glyphSwap)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep Awake")
                            .font(.system(size: 23, weight: .semibold))
                        Text("Display sleeps as usual")
                            .font(IslandLayout.tabDetailFont)
                            .foregroundStyle(.secondary)
                    }
                    .transition(Motion.glyphSwap)
                }
            }
            .lineLimit(1)
            .animation(Motion.tabStateChange, value: isOn)
            KeepAwakeControls(activity: self)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .tabLandscape { KeepAwakeLake(activity: self) }
    }

    /// Turned on a moment ago, so the eyes open as they appear, rather than appearing as they are.
    private var justTurnedOn: Bool {
        since.map { Date.now.timeIntervalSince($0) < 1 } ?? false
    }
}

/// The sun rises from behind the shore. Only the face takes clicks, in the same place even as it moves.
private struct KeepAwakeLake: View {
    let activity: KeepAwakeActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            TabImage(.nightSky).accessibilityHidden(true)
                .opacity(activity.isOn ? 0 : 1)
            TabImage(.daybreak).accessibilityHidden(true)
                .opacity(activity.isOn ? 1 : 0)
            KeepAwakeFace(activity: activity)
                .offset(x: 163, y: 10)
            TabImage(.lakeshore).accessibilityHidden(true)
                .offset(y: 48)
                .allowsHitTesting(false)
            TabImage(.ripple).accessibilityHidden(true)
                .scaleEffect(x: activity.isOn ? 1.35 : 1, y: 1)
                .offset(x: 193, y: 86)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : Motion.tabStateChange, value: activity.isOn)
    }
}

private struct KeepAwakeFace: View {
    let activity: KeepAwakeActivity
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let peeks = isHovered && !activity.isLive
        let ink = Color(red: 0.15, green: 0.13, blue: 0.26)
        Button {
            activity.toggleFromFace()
        } label: {
            ZStack {
                TabImage(.sleepingMoon).opacity(activity.isOn ? 0 : 1)
                TabImage(.wakingSun).opacity(activity.isOn ? 1 : 0)
                KeepAwakeEyes(size: .face, isOpen: activity.isOn, closing: activity.closing, tint: ink,
                              lidColor: ink, peeks: peeks)
                    .islandGlyph(activity.compactGlyph)
                if !activity.isLive && !peeks {
                    Text(verbatim: "z").font(.system(size: 12, weight: .bold, design: .rounded))
                        .overlay { Text(verbatim: "z").font(.system(size: 9, weight: .bold)).offset(x: 8, y: -7) }
                        .foregroundStyle(.white.opacity(0.85))
                        .offset(x: 37, y: -25)
                        .transition(.opacity)
                }
            }
            .offset(y: activity.isOn ? -10 : peeks ? 1 : 4)
            .animation(reduceMotion ? nil : Motion.landscapeLift, value: activity.isOn)
            .animation(reduceMotion ? nil : Motion.tabHover, value: peeks)
            .frame(width: 100, height: 100)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(activity.isOn ? Text("Turn Off Keep Awake") : Text("Turn On Keep Awake"))
    }
}

/// Until Done joins Turn On while a coding session works or waits on the owner.
private struct KeepAwakeControls: View {
    let activity: KeepAwakeActivity

    var body: some View {
        // The eyes and the line beside them change at once, so a click on Turn Off shows even while the button stays
        // (`KeepAwakeActivity.offersTurnOff`).
        if activity.offersTurnOff {
            Button { activity.stop() } label: {
                Label("Turn Off", systemImage: "power")
            }
            .buttonStyle(.island())
        } else {
            HStack(spacing: 7) {
                Button { activity.start() } label: {
                    Label("Turn On", systemImage: "power")
                }
                .buttonStyle(.islandProminent(tint: activity.tint))
                // While sessions are active, Keep Awake can turn itself off as they finish.
                if activity.agentsAreWorking() {
                    // Asked again on the click: the last turn may have ended since this was drawn, and then there's
                    // nothing to stay on for.
                    Button {
                        if activity.agentsAreWorking() { activity.start(untilAgentsFinish: true) }
                    } label: {
                        Label("Until Done", systemImage: "flag.fill")
                    }
                    .buttonStyle(.island())
                    .accessibilityLabel(Text("Keep Awake Until Sessions Finish"))
                }
            }
        }
    }
}

/// Draws `content` for the time now, and again as each minute Keep Awake has been on passes, only while someone can see
/// the island.
struct KeepAwakeMinutes<Content: View>: View {
    let since: Date
    @ViewBuilder let content: (Date) -> Content
    @Environment(\.islandIsVisible) private var isVisible

    var body: some View {
        if isVisible {
            TimelineView(.periodic(from: since, by: 60)) { context in
                content(context.date)
            }
        } else {
            content(.now)
        }
    }
}
