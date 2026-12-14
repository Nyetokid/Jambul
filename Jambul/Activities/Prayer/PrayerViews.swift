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
            PrayerMinutes(event: countdown)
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
    @Environment(\.islandIsVisible) private var visible

    static func remaining(_ minutes: Int) -> String {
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
                    Text(verbatim: "\(minutes)m")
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
                VStack(alignment: .leading, spacing: 10) {
                    Text(activity.needsRegion ? "Choose a city in Settings" :
                            activity.isLoading ? "Loading prayer times…" : "Schedule unavailable")
                        .font(IslandLayout.tabTitleFont)
                    if !activity.isLoading {
                        if activity.needsRegion {
                            Button("Settings…", action: activity.openSettings).buttonStyle(.island())
                        } else {
                            Button("Retry", action: activity.refresh).buttonStyle(.island())
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .tabLandscape { PrayerSky.night.scene.padding(.bottom, 26) }
            } else {
                PrayerSchedule(region: settings.region, today: activity.today, next: activity.next,
                               recent: activity.recent, fasting: settings.fasting)
            }
        }
    }
}

/// The light follows the selected city's timetable, not the Mac's time zone.
enum PrayerSky {
    case night, dawn, day, dusk

    static func at(_ date: Date, today: [PrayerEvent]) -> Self {
        guard let dawn = today.first(where: { $0.kind == .subuh })?.time,
              let dusk = today.first(where: { $0.kind == .maghrib })?.time else { return .night }
        // These are color transitions, not estimates of sunrise or sunset.
        switch date {
        case dawn.addingTimeInterval(-60 * 60)..<dawn.addingTimeInterval(30 * 60): return .dawn
        case dusk.addingTimeInterval(-60 * 60)..<dusk.addingTimeInterval(15 * 60): return .dusk
        case dawn..<dusk: return .day
        default: return .night
        }
    }

    private var image: TabImage {
        switch self {
        case .night: TabImage(.prayerNight)
        case .dawn: TabImage(.prayerDawn)
        case .day: TabImage(.prayerDay)
        case .dusk: TabImage(.prayerDusk)
        }
    }

    @MainActor var scene: some View {
        ZStack {
            image.id(self).transition(.opacity)
            TabImage(.mosque)
        }
        .animation(Motion.tabStateChange, value: self)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct PrayerSchedule: View {
    let region: PrayerRegion
    let today: [PrayerEvent]
    let next: PrayerEvent?
    let recent: PrayerEvent?
    let fasting: Bool
    @Environment(\.islandIsVisible) private var visible

    func slotLabel(_ event: PrayerEvent) -> String {
        fasting && event.kind == .maghrib && event == recent ? "Iftar" : event.name
    }

    var body: some View {
        if visible, next != nil {
            TimelineView(.everyMinute) { context in schedule(at: context.date) }
        } else {
            schedule(at: .now)
        }
    }

    private func schedule(at date: Date) -> some View {
        let tomorrow = next.map { !today.contains($0) } ?? false
        return VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                if let next {
                    let name = fasting && next.kind == .maghrib ? "Iftar · Maghrib" : next.name
                    HStack(spacing: 8) {
                        Text(tomorrow ? "Tomorrow · \(name)" : name)
                        Text(next.clock).monospacedDigit().foregroundStyle(.mint)
                    }
                    .font(.system(size: 18, weight: .semibold))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(tomorrow ? "Tomorrow" : "Today"), \(name), \(next.clock) \(region.zone.label)")
                } else {
                    Text("Tomorrow’s schedule unavailable").font(IslandLayout.tabTitleFont)
                }
                HStack(spacing: 4) {
                    Text(region.city).truncationMode(.middle).help(region.city)
                    Text("· \(region.zone.label)").fixedSize()
                    if let minutes = next?.minutesLeft(at: date), minutes > 0 {
                        Text(PrayerMinutes.remaining(minutes))
                            .monospacedDigit().foregroundStyle(.mint).fixedSize()
                            .padding(.leading, 6)
                    }
                }
                .font(IslandLayout.tabDetailFont)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 158)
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
                    .frame(height: 40)
                    .background(upcoming ? Color.mint.opacity(0.16) : .white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Today, \(iftar ? "Iftar, Maghrib" : event.name), \(event.clock) \(region.zone.label)")
                    .accessibilityValue(arrived ? "Just arrived" : upcoming ? "Next" : "")
                }
            }
        }
        .lineLimit(1)
        .frame(maxHeight: .infinity)
        .tabLandscape { PrayerSky.at(date, today: today).scene.padding(.bottom, 58) }
    }
}
