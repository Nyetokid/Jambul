import SwiftUI

extension AgentActivity {
    /// A single group beside the notch: the symbol of its most pressing session's tool, and how many others there are.
    var compactLeading: some View {
        AgentCompactGlyph(session: liveSession, count: activeCount)
    }

    /// How long the turn has run, or a raised hand while it waits on the owner.
    var compactTrailing: some View {
        AgentCompactValue(activity: self)
    }

    var tab: some View { AgentTab(activity: self) }
}

struct AgentCompactGlyph: View {
    let session: AgentSession?
    let count: Int

    var body: some View {
        if let session {
            HStack(spacing: 3) {
                ProviderSymbol(provider: session.provider, size: IslandLayout.compactGlyphHeight)
                if count > 1 {
                    Text("+\(min(count - 1, 99))").font(.system(size: 10, weight: .semibold))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(count) active coding sessions"))
        }
    }
}

private struct AgentCompactValue: View {
    let activity: AgentActivity
    @Environment(\.islandIsVisible) private var isVisible
    var body: some View {
        if let session = activity.liveSession {
            if case .needsYou(let question) = session.state {
                Image(systemName: question ? "questionmark.bubble.fill" : "hand.raised.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .accessibilityLabel(Text("\(session.provider.sessionName) needs you"))
            } else if let started = session.turnStartedAt {
                // Once a minute, and only while someone can see it. A second past each whole minute, so the minute
                // rounded up has turned over.
                TimelineView(.periodic(from: started + 1, by: isVisible ? 60 : 3_600)) { context in
                    Text(AgentActivity.runningFor(context.date.timeIntervalSince(started)))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(activity.tint)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }
}

/// Replaces the tower once the turn ends.
private struct SessionOutcome: View {
    let state: AgentSession.State

    var body: some View {
        ZStack {
            if state == .done || state == .failed {
                Circle().fill(state == .done ? Color.white : .red)
                Image(systemName: state == .done ? "checkmark" : "exclamationmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
            } else {
                Circle().stroke(.white.opacity(0.3), lineWidth: 2)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// What a session's state reads as: "working · 4m", "needs you", "done · 2m ago".
struct AgentStatusLine: View {
    let session: AgentSession
    @Environment(\.islandIsVisible) private var isVisible

    var body: some View {
        TimelineView(.periodic(from: .now, by: isVisible ? 60 : 3_600)) { context in
            Text(line(at: context.date))
        }
    }

    private func line(at date: Date) -> String {
        switch session.state {
        case .working:
            let since = session.turnStartedAt ?? session.lastEventAt
            return String(localized: "working · \(AgentActivity.runningFor(date.timeIntervalSince(since)))")
        case .needsYou(let isQuestion):
            return isQuestion ? String(localized: "asks you") : String(localized: "needs you")
        case .unavailable:
            return String(localized: "status unavailable")
        case .done, .failed, .stopped, .ready:
            let word = switch session.state {
            case .done: String(localized: "done")
            case .failed: String(localized: "failed")
            default: String(localized: "stopped")
            }
            let ended = session.turnEndedAt ?? session.lastEventAt
            guard date.timeIntervalSince(ended) >= 60 else { return String(localized: "\(word) · just now") }
            return String(localized: "\(word) · \(AgentActivity.runningFor(date.timeIntervalSince(ended))) ago")
        }
    }
}

/// One row per session, the most pressing on top, as many as fit below the notch: its state, its project and what it
/// is doing or said last, when that changed, and a button bringing its terminal forward.
struct AgentTab: View {
    let activity: AgentActivity
    /// Below the MacBook Air's notch, two rows fit with room for a line saying how many more there are.
    static let rowsShown = AgentActivity.rowsPerPage

    var body: some View {
        let sessions = activity.shownSessions
        let lastPage = max(0, (sessions.count - 1) / Self.rowsShown)
        let shownPage = min(activity.sessionPage, lastPage)
        let rowHeight: CGFloat = lastPage > 0 ? 36 : 44
        Group {
            if !activity.isConnected || sessions.isEmpty {
                HStack(spacing: 10) {
                    SessionTower(waiting: false).opacity(0.6)
                    Text(activity.isConnected ? "No coding sessions yet" : "See your coding sessions here")
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                    if !activity.isConnected {
                        Button("Connect") { activity.onConnect?() }
                            .buttonStyle(.islandProminent(tint: activity.tint))
                            // Keep the tower and label above the glass backdrop.
                            .zIndex(-1)
                    }
                }
                .padding(.trailing, 10)
                .illustratedCard(.indigo, radius: 13)
                .clipShape(.rect(cornerRadius: 13, style: .continuous))
            } else {
                let visible = activity.visibleSessions(in: sessions)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(visible) { session in
                        AgentRow(session: session, height: rowHeight) { activity.openTerminal(for: session) }
                    }
                    if lastPage > 0 {
                        // Keep the page controls under the pointer when the last page has only one row.
                        if visible.count < Self.rowsShown {
                            Color.clear.frame(height: rowHeight)
                        }
                        HStack(spacing: 6) {
                            if shownPage > 0 {
                                Button("Previous", systemImage: "chevron.left") { activity.sessionPage = shownPage - 1 }
                                    .labelStyle(.iconOnly)
                                Text("\(shownPage + 1) / \(lastPage + 1)")
                                    .monospacedDigit()
                            }
                            if shownPage < lastPage {
                                Button(shownPage == 0 ? String(localized: "+\(sessions.count - Self.rowsShown) more")
                                       : String(localized: "Next")) { activity.sessionPage = shownPage + 1 }
                            }
                        }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.leading, 66)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.tabStateChange, value: sessions.map(\.id))
        .animation(Motion.tabStateChange, value: shownPage)
    }
}

/// A second pair of waves spreads out once when the session needs an answer.
struct SessionTower: View {
    let waiting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = waiting ? Color.yellow : Color(red: 0.76, green: 0.68, blue: 1)
        Image(.signalTower)
            .overlay(alignment: .top) {
                ZStack {
                    Circle().fill(color.opacity(0.18)).frame(width: 17, height: 17)
                    Circle().fill(color).frame(width: 8, height: 8)
                    Image(.radioWaves)
                    if waiting {
                        Image(.radioWaves)
                            .scaleEffect(1.52)
                            .transition(reduceMotion ? .opacity : Motion.Agent.signalSpread)
                    }
                }
                .foregroundStyle(color)
                .padding(.top, 2)
                .animation(reduceMotion ? nil : Motion.Agent.signal, value: waiting)
            }
            .accessibilityHidden(true)
    }
}

private struct AgentRow: View {
    let session: AgentSession
    let height: CGFloat
    let openTerminal: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if session.isActive {
                    SessionTower(waiting: session.needsYou)
                        .scaleEffect(min(height / 40, 1))
                } else {
                    SessionOutcome(state: session.state)
                }
            }
            .frame(width: 28, height: 28)
            .islandGlyph(AgentActivity.glyph(of: session))
            .frame(width: 60, height: height)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ProviderSymbol(provider: session.provider, size: 12)
                    Text(session.project)
                        .font(.system(size: 13, weight: .semibold))
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    AgentStatusLine(session: session)
                        .font(.system(size: 11, weight: .medium))
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(session.needsYou ? Color.yellow : .white.opacity(0.75))
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(detail)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let summary = session.workSummary {
                        Text(summary)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .monospacedDigit()
                    }
                }
            }
            .lineLimit(1)
            if session.terminal != nil || session.provider == .claude {
                Button(action: openTerminal) {
                    Image(systemName: "arrow.up.forward.app")
                }
                .buttonStyle(.islandIcon())
                .accessibilityLabel(Text("Open session app"))
            }
        }
        .padding(.trailing, 7)
        .frame(height: height)
        .illustratedCard(session.needsYou ? .orange : .indigo, radius: 13)
        .clipShape(.rect(cornerRadius: 13, style: .continuous))
    }

    /// What it is doing, or what it said or what went wrong once the turn ended.
    private var detail: String {
        switch session.state {
        case .working, .needsYou: session.step ?? session.provider.sessionName
        default: session.reply ?? session.step ?? session.provider.sessionName
        }
    }
}
