import SwiftUI

/// The first tab, with a greeting and at most one shortcut.
@MainActor
@Observable
final class HomeActivity: IslandActivity {
    let id = "home"
    var title: String { String(localized: "Home") }
    var isLive: Bool { false }
    var tabSymbol: String { "house.fill" }

    @ObservationIgnored private weak var activities: ActivityCenter?

    init(activities: ActivityCenter) {
        self.activities = activities
    }

    var compactLeading: some View { EmptyView() }
    var compactTrailing: some View { EmptyView() }
    var tab: some View { HomeTab(center: activities) }
}

/// The sky follows the Mac's local clock. Midnight changes the date even though it stays dark.
enum HomeLight: Int, CaseIterable {
    case morning = 5, afternoon = 12, evening = 17, night = 20

    static func at(_ date: Date, calendar: Calendar) -> Self {
        let hour = calendar.component(.hour, from: date)
        return allCases.last { $0.rawValue <= hour } ?? .night
    }

    var greeting: LocalizedStringKey {
        switch self {
        case .morning: "Good morning"
        case .afternoon: "Good afternoon"
        case .evening, .night: "Good evening"
        }
    }

    var accent: Color {
        switch self {
        case .morning: Color(red: 1, green: 0.84, blue: 0.65)
        case .afternoon: Color(red: 0.59, green: 0.90, blue: 1)
        case .evening: Color(red: 1, green: 0.71, blue: 0.59)
        case .night: Color(red: 0.75, green: 0.74, blue: 1)
        }
    }

    var landscape: TabImage {
        switch self {
        case .morning: TabImage(.homeMorning)
        case .afternoon: TabImage(.homeDay)
        case .evening: TabImage(.homeSunset)
        case .night: TabImage(.homeNight)
        }
    }
}

struct HomeSchedule: TimelineSchedule {
    let calendar: Calendar

    func entries(from startDate: Date, mode: Mode) -> some Sequence<Date> {
        sequence(first: startDate) { date in
            let hour = calendar.component(.hour, from: date)
            let nextHour = HomeLight.allCases.first { $0.rawValue > hour }?.rawValue ?? 0
            let components = DateComponents(hour: nextHour, minute: 0, second: 0)
            guard let next = calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime) else {
                return nil
            }
            // A rollback can repeat midnight. Calendar's day interval spans both midnights, so compare the dates shown.
            if let change = calendar.timeZone.nextDaylightSavingTimeTransition(after: date), date < change, change < next,
               calendar.component(.day, from: date) != calendar.component(.day, from: change)
                || HomeLight.at(date, calendar: calendar) != HomeLight.at(change, calendar: calendar) {
                return change
            }
            return next
        }
    }
}

struct HomeTab: View {
    let center: ActivityCenter?
    @Environment(\.calendar) private var calendar
    @Environment(\.islandIsVisible) private var isVisible

    var body: some View {
        let usage = center?.activities.first { $0 is UsageActivity } as? UsageActivity
        Group {
            if isVisible {
                TimelineView(HomeSchedule(calendar: calendar)) { context in
                    HomeCover(center: center, date: context.date)
                }
            } else {
                HomeCover(center: center, date: .now)
            }
        }
        .onChange(of: usage?.enabled.isEmpty == false, initial: true) { _, enabled in
            if enabled { usage?.tabDidAppear() }
        }
    }
}

struct HomeCover: View {
    let center: ActivityCenter?
    let date: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.showsHomeMascot) private var showsMascot

    var body: some View {
        let light = HomeLight.at(date, calendar: calendar)
        VStack(alignment: .leading, spacing: 4) {
            Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(IslandLayout.tabDetailFont)
                .foregroundStyle(light.accent)
                .minimumScaleFactor(0.78)
            Text(light.greeting)
                .font(.system(size: 26, weight: .semibold))
                .minimumScaleFactor(0.8)
            HomeStatus(center: center)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .frame(width: 238, alignment: .leading)
        .padding(.leading, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .tabLandscape {
            light.landscape
                .contentTransition(.opacity)
                .animation(Motion.tabStateChange, value: light)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomTrailing) {
            if showsMascot {
                HomeBird()
                    .padding(.trailing, 75 - IslandLayout.expandedContentInset)
                    .padding(.bottom, 32 - IslandLayout.expandedContentBottomInset)
            }
        }
    }
}

/// A request takes precedence over progress. Neither changes the selected tab until clicked.
struct HomeStatus: View {
    let center: ActivityCenter?
    @Environment(\.selectIslandTab) private var selectTab

    var body: some View {
        let battery = center?.activities.first { $0 is BatteryActivity } as? BatteryActivity
        let agent = center?.activities.first { $0 is AgentActivity } as? AgentActivity
        let request = agent?.isConnected == true ? agent?.liveSession : nil
        HStack(spacing: 7) {
            if let power = battery?.reading {
                HomeBattery(power: power).fixedSize()
                Text(verbatim: "·").foregroundStyle(.secondary)
            }
            if let agent, let session = request, session.needsYou {
                Button {
                    agent.sessionPage = 0
                    selectTab(agent.id)
                } label: {
                    HStack(spacing: 4) {
                        ProviderSymbol(provider: session.provider, size: 12)
                            .islandGlyph(AgentActivity.glyph(of: session))
                        Text(verbatim: session.project).truncationMode(.middle)
                        Text("needs you").fixedSize()
                        Image(systemName: "chevron.right").font(.caption2)
                    }
                    .foregroundStyle(.yellow)
                    .frame(height: 22)
                    .contentShape(.rect)
                }
                .help(session.project)
            } else if let commands = center?.commands, let run = commands.current {
                Button { selectTab(commands.id) } label: {
                    CommandSummary(activity: commands, run: run)
                }
            } else if let power = battery?.reading {
                Text(power.isOnExternalPower ? "Plugged in" : "On battery")
                    .foregroundStyle(.white.opacity(0.76))
            }
        }
        .font(IslandLayout.tabDetailFont)
        .buttonStyle(.plain)
    }
}

private struct HomeBattery: View {
    let power: PowerState

    var body: some View {
        let low = power.percent <= (BatteryActivity.lowLevels.max() ?? 0)
        HStack(spacing: 5) {
            Image(systemName: power.isOnExternalPower ? "battery.100.bolt" : BatteryActivity.symbol(for: power.percent))
            RollingNumber((Double(power.percent) / 100).formatted(.percent), value: Double(power.percent), keeping: .leading)
                .animation(Motion.valueChange, value: power.percent)
        }
        .foregroundStyle(power.isOnExternalPower ? Color.green : low ? .red : .white)
        .frame(height: 22)
        .accessibilityElement(children: .combine)
    }
}

/// Three stills, not a video player. The hit area stays on the fence throughout the hop.
private struct HomeBird: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandIsVisible) private var isVisible
    @State private var hop: ContinuousClock.Instant?

    var body: some View {
        Group {
            if reduceMotion || !isVisible {
                TabImage(.perched).resizable()
            } else {
                KeyframeAnimator(initialValue: 1.0, trigger: hop) { progress in
                    let pose = Motion.HomeHop(at: progress)
                    image(for: pose).resizable()
                        .scaleEffect(x: 1, y: pose.stretch, anchor: .bottom)
                        .rotationEffect(.degrees(pose.tilt), anchor: .bottom)
                        .offset(y: -pose.lift)
                } keyframes: { _ in
                    MoveKeyframe(0)
                    LinearKeyframe(1, duration: Motion.HomeHop.duration)
                }
            }
        }
        .frame(width: 80, height: 80)
        .contentShape(.rect)
        .onHover { inside in
            if inside && !reduceMotion && isVisible { hop = Motion.HomeHop.trigger(after: hop, at: .now) }
        }
        .accessibilityHidden(true)
    }

    private func image(for hop: Motion.HomeHop) -> TabImage {
        switch hop.pose {
        case .rest: TabImage(.perched)
        case .crouch: TabImage(.crouching)
        case .airborne: TabImage(.hopping)
        }
    }
}
