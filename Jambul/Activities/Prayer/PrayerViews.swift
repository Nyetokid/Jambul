import SwiftUI

extension PrayerActivity: IslandActivity {
    nonisolated static let symbol = "moon.stars.fill"
    static let peekDuration: Duration = .seconds(4)
    static let source = "prayer"

    var id: String { Self.source }
    var title: String { String(localized: "Prayer") }
    var tint: Color { .mint }
    var tabSymbol: String { Self.symbol }
    var hasTab: Bool { settings != nil }
    var isLive: Bool { countdown != nil }
    var compactLeadingWidth: CGFloat { IslandLayout.compactGlyphHeight }
    var compactSlotWidth: CGFloat { 30 }

    var compactLeading: some View {
        Image(systemName: tabSymbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: compactLeadingWidth)
    }

    @ViewBuilder var compactTrailing: some View {
        if let countdown {
            PrayerMinutes(event: countdown, compact: true)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
        }
    }

    var tab: some View { PrayerTab(activity: self) }
}

extension PrayerActivity.Reminder {
    @MainActor var peek: Peek {
        Peek(symbol: PrayerActivity.symbol, tint: .mint, title: isIftar ? "Iftar · Maghrib" : event.name,
             detail: "\(event.clock) \(region.zone.label)", subtitle: region.city,
             duration: PrayerActivity.peekDuration, expiresAt: expires, source: PrayerActivity.source, mascot: .prayer)
    }
}

private extension PrayerEvent {
    var name: String { kind.rawValue.capitalized }
}

private struct PrayerMinutes: View {
    let event: PrayerEvent
    var compact = false
    @Environment(\.islandIsVisible) private var visible

    private func remaining(_ minutes: Int) -> String {
        if compact { return "\(minutes)m" }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return String(localized: "in \(minutes) min") }
        if rest == 0 { return String(localized: "in \(hours)h") }
        return String(localized: "in \(hours)h \(rest)m")
    }

    var body: some View {
        if visible {
            TimelineView(.everyMinute) { context in
                let minutes = event.minutesLeft(at: context.date)
                if minutes > 0 {
                    Text(remaining(minutes))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
    }
}

struct PrayerTab: View {
    let activity: PrayerActivity

    var body: some View {
        if let settings = activity.settings {
            if activity.today.isEmpty {
                HStack {
                    Text(activity.needsRegion ? "Choose a city in Settings" :
                            activity.isLoading ? "Loading prayer times…" : "Schedule unavailable")
                        .font(IslandLayout.tabTitleFont)
                    Spacer()
                    if !activity.isLoading {
                        if activity.needsRegion {
                            Button("Settings…", action: activity.openSettings).buttonStyle(.island())
                        } else {
                            Button("Retry", action: activity.refresh).buttonStyle(.island())
                        }
                    }
                }
            } else {
                PrayerSchedule(region: settings.region, today: activity.today, next: activity.next,
                               recent: activity.recent, fasting: settings.fasting)
            }
        }
    }
}

struct PrayerSchedule: View {
    let region: PrayerRegion
    let today: [PrayerEvent]
    let next: PrayerEvent?
    let recent: PrayerEvent?
    let fasting: Bool

    func slotLabel(_ event: PrayerEvent) -> String {
        fasting && event.kind == .maghrib && event == recent ? "Iftar" : event.name
    }

    var body: some View {
        let tomorrow = next.map { !today.contains($0) } ?? false
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: PrayerActivity.symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(.mint)
                    .frame(width: 34, height: 34)
                    .background(.mint.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if let next {
                        let name = fasting && next.kind == .maghrib ? "Iftar · Maghrib" : next.name
                        HStack(spacing: 7) {
                            Text(tomorrow ? "Tomorrow · \(name)" : name)
                            Text(next.clock).monospacedDigit().foregroundStyle(.mint)
                        }
                        .font(IslandLayout.tabTitleFont)
                        .fixedSize()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(tomorrow ? "Tomorrow" : "Today"), \(name), \(next.clock) \(region.zone.label)")
                    } else {
                        Text("Tomorrow’s schedule unavailable").font(IslandLayout.tabTitleFont)
                    }
                    HStack(spacing: 4) {
                        Text(region.city).truncationMode(.middle)
                        Text("· \(region.zone.label)").fixedSize()
                    }
                    .font(IslandLayout.tabDetailFont)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let next {
                    PrayerMinutes(event: next)
                        .font(IslandLayout.tabDetailFont)
                        .foregroundStyle(.mint)
                        .fixedSize()
                }
            }
            HStack(spacing: 3) {
                if tomorrow || next == nil {
                    Text("Today").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                ForEach(today, id: \.kind) { event in
                    let upcoming = event == next
                    let arrived = event == recent
                    let iftar = fasting && event.kind == .maghrib
                    VStack(spacing: 2) {
                        HStack(spacing: 2) {
                            if arrived { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
                            Text(slotLabel(event))
                        }
                        .font(.system(size: 10, weight: upcoming ? .bold : .medium))
                        .foregroundStyle(upcoming || arrived ? Color.mint : .white.opacity(0.7))
                        Text(event.clock)
                            .font(.system(size: 12, weight: upcoming ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(upcoming ? Color.mint : .white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(upcoming ? Color.mint.opacity(0.16) : .white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Today, \(iftar ? "Iftar, Maghrib" : event.name), \(event.clock) \(region.zone.label)")
                    .accessibilityValue(arrived ? "Just arrived" : upcoming ? "Next" : "")
                }
            }
        }
        .lineLimit(1)
    }
}
