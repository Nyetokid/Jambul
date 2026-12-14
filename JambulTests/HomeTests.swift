import AppKit
import SwiftUI
import Testing
@testable import Jambul

@MainActor
final class HomeTests {
    private let activities = ActivityCenter()

    @Test func homeIsWhereTheIslandFirstOpensAndItNeverComesBesideTheNotch() {
        let home = HomeActivity(activities: activities)
        activities.register(home)
        activities.register(TabbedTestActivity(id: "timer", isLive: true))
        #expect(home.hasTab)
        #expect(!home.isLive)
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: activities)
        #expect(model.compactActivities.map(\.id) == ["timer"])
        model.clicked()
        #expect(model.selectedTab == home.id)
    }

    @Test func theCoverOnlyWakesForChangesInLightAndAtMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Jakarta"))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 4, minute: 59)))
        let dates = Array(HomeSchedule(calendar: calendar).entries(from: start, mode: .normal).prefix(7))
        #expect(dates.map { calendar.component(.hour, from: $0) } == [4, 5, 12, 17, 20, 0, 5])
        #expect(dates.map { HomeLight.at($0, calendar: calendar) } == [
            .night, .morning, .afternoon, .evening, .night, .night, .morning
        ])
        #expect(calendar.component(.year, from: dates[5]) == 2027)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(HomeLight.at(start, calendar: calendar) == .morning)
    }

    @Test func aClockChangeCanBringBackYesterdayAndRepeatMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/St_Johns"))
        let firstMidnight = try Date("2010-11-07T02:30:00Z", strategy: .iso8601)
        let dates = HomeSchedule(calendar: calendar).entries(from: firstMidnight, mode: .normal)
        #expect(Array(dates.prefix(3)) == [firstMidnight, firstMidnight + 60, firstMidnight + 3600])
    }

    @Test(arguments: [3, 11])
    func theMorningStartsAtFiveAcrossClockChanges(month: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: month == 3 ? 8 : 1)))
        let dates = HomeSchedule(calendar: calendar).entries(from: start, mode: .normal)
        let morning = try #require(Array(dates.prefix(2)).last)
        #expect(calendar.component(.hour, from: morning) == 5)
        #expect(morning.timeIntervalSince(start) == (month == 3 ? 4 : 6) * 3600)
    }

    private func render(hour: Int, bird: Bool) throws -> NSBitmapImageRep {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 12, hour: hour)))
        let view = HomeCover(center: activities, date: date)
            .environment(\.showsHomeMascot, bird)
            .environment(\.colorScheme, .dark)
            .frame(width: 408, height: 100)
            .padding(.horizontal, 36).padding(.top, 38).padding(.bottom, 12).background(.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    }

    @Test func theBirdCanLeaveTheFenceWithoutTakingTheViewWithIt() throws {
        let on = try render(hour: 9, bird: true), off = try render(hour: 9, bird: false)
        let face = try #require(on.colorAt(x: 730, y: 165)?.usingColorSpace(.sRGB))
        let behind = try #require(off.colorAt(x: 730, y: 165)?.usingColorSpace(.sRGB))
        #expect(face.blueComponent > behind.blueComponent + 0.2)
        #expect(on.colorAt(x: 730, y: 248) == off.colorAt(x: 730, y: 248))
        #expect(on.colorAt(x: 584, y: 208) == off.colorAt(x: 584, y: 208))
    }

    @Test func theLandscapeChangesWithLocalTime() throws {
        let skies = try [8, 13, 18, 22].map { hour in
            let bitmap = try render(hour: hour, bird: false)
            return try #require(bitmap.colorAt(x: 523, y: 143)?.usingColorSpace(.sRGB))
        }
        #expect(Set(skies).count == 4)
    }

    @Test func reenteringInMidairDoesNotStartANewHop() {
        let first = Motion.HomeHop.trigger(after: nil, at: .now)
        let middle = first + .seconds(Motion.HomeHop.duration / 2)
        let landed = first + .seconds(Motion.HomeHop.duration)
        #expect(Motion.HomeHop.trigger(after: first, at: middle) == first)
        #expect(Motion.HomeHop.trigger(after: first, at: landed) == landed)
    }

    @Test func theHopLandsOnTheSamePost() {
        let middle = Motion.HomeHop(at: 0.5), rest = Motion.HomeHop(at: 1)
        #expect(Motion.HomeHop(at: 0.15).pose == .crouch)
        #expect(middle.lift > 0 && middle.pose == .airborne)
        #expect(rest.pose == .rest && rest.lift == 0 && rest.tilt == 0 && rest.stretch == 1)
    }

    @Test func theBatteryOnlyAppearsAfterAReading() {
        let battery = BatteryActivity(activities: activities)
        activities.register(battery)
        func width() -> CGFloat { NSHostingView(rootView: HomeStatus(center: activities)).fittingSize.width }
        #expect(width() == 0)
        battery.update(PowerState(percent: 100, isOnExternalPower: true))
        #expect(width() > 0 && width() <= 238)
        battery.update(PowerState(percent: 5, isOnExternalPower: false))
        #expect(width() > 0 && width() <= 238)
    }

    @Test func homeStillRefreshesUsageOnlyForEnabledSubscriptions() async throws {
        let usage = UsageActivity(activities: activities)
        activities.register(HomeActivity(activities: activities))
        activities.register(usage)
        var asked = 0
        usage.onTabAppear = { asked += 1 }
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 408, height: 100),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: HomeTab(center: activities))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(asked == 0)
        usage.enabled = [.codex]
        try await waitUntil { asked == 1 }
    }
}
