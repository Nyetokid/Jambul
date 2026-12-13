import AppKit
import SwiftUI
import Testing
@testable import Jambul

@MainActor
private final class Calls {
    var count = 0
}

/// Home, the open island's first tab: where the island first opens, which activities have a card on it, and what their
/// cards say.
@MainActor
final class HomeTests {
    /// A label that shrinks to fit keeps its line's height and baseline, so it and the value above it stay level with
    /// the other cards'.
    @Test func aShrunkLabelKeepsTheCardLevel() throws {
        // Capitals only, so the label's lowest row is its baseline.
        let short = try Self.rows(label: "CPU"), shrunk = try Self.rows(label: "CPU USED BY THE BUSIEST APP")
        #expect(shrunk.valueTop == short.valueTop)
        #expect(shrunk.labelBaseline == short.labelBaseline)
    }

    /// Rows of a card at 2×, counted from the top: the first of its white value, and the last drawn at all, its grey
    /// label's. The glyph is left out.
    private static func rows(label: String) throws -> (valueTop: Int, labelBaseline: Int) {
        let card = HomeCardContent(Text(label)) { EmptyView() } value: { Text("92%") }
            .homeCardFrame(fill: 0)
            .frame(width: 96, height: HomeCardStyle.height)
            .background(.black)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func isDrawn(_ row: Int, brighterThan level: UInt8) -> Bool {
            (0..<width).contains { x in
                let i = (row * width + x) * 4
                return pixels[i] > level && pixels[i + 1] > level && pixels[i + 2] > level
            }
        }
        let valueTop = try #require((0..<height).first { isDrawn($0, brighterThan: 200) })
        let labelBaseline = try #require((0..<height).last { isDrawn($0, brighterThan: 60) })
        return (valueTop, labelBaseline)
    }

    private let activities = ActivityCenter()
    private let defaults: UserDefaults

    init() {
        let suiteName = "JambulTests.Home"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func homeIsWhereTheIslandFirstOpensAndItNeverComesBesideTheNotch() {
        let home = HomeActivity(activities: activities)
        activities.register(home)
        activities.register(TabbedTestActivity(id: "timer", isLive: true))
        #expect(home.hasTab)
        #expect(!home.isLive)
        #expect(!home.hasHomeCard)

        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: activities)
        #expect(model.compactActivities.map(\.id) == ["timer"])
        model.clicked()
        #expect(model.selectedTab == home.id)
    }

    @Test func cardsShowInTheOrderJambulRegistersThemOnceTheyHaveSomethingToSay() {
        let home = HomeActivity(activities: activities)
        let timer = TimerActivity(activities: activities, keepsMacAwake: false)
        let keepAwake = KeepAwakeActivity(activities: activities, defaults: defaults, bootSession: nil, holdsScreen: false)
        let battery = BatteryActivity(activities: activities)
        let usage = UsageActivity(activities: activities)
        activities.registerJambulsActivities(home: home, usage: usage, agent: AgentActivity(activities: activities),
                                             keepAwake: keepAwake, timer: timer,
                                             system: SystemActivity(activities: activities), battery: battery)
        var cards: [String] { activities.activities.filter(\.showsHomeCard).map(\.id) }

        // Before the battery's first reading, as on a Mac without one, and with every subscription turned off.
        #expect(cards == [keepAwake.id, timer.id])
        battery.update(PowerState(percent: 76, isOnExternalPower: false))
        usage.enabled = [.claude]
        // In the tabs' order, and the battery's, which has no tab, last.
        #expect(cards == [usage.id, keepAwake.id, timer.id, battery.id])
        usage.enabled = []
        #expect(cards == [keepAwake.id, timer.id, battery.id])
    }

    /// Check both lines of a quiet card against its actual background, including any dimming by the button style.
    @Test func anIdleTimersLabelAndValueStayReadable() throws {
        activities.register(TimerActivity(activities: activities, keepsMacAwake: false))
        let card = HomeTab(center: activities)
            .frame(width: 96, height: HomeCardStyle.height)
            .foregroundStyle(.white)
            .background(.black)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        // The card is monochrome. Linearize one sRGB channel for its relative luminance.
        func luminance(_ x: Int, _ y: Int) throws -> CGFloat {
            let c = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)).redComponent
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let background = try luminance(bitmap.pixelsWide - 24, bitmap.pixelsHigh / 2)
        // At 2×, sample the ink inside the value and label separately, leaving out the glyph above them.
        for rows in [76..<106, 114..<136] {
            var ink: CGFloat = 0
            for y in rows {
                for x in 22..<140 { ink = max(ink, try luminance(x, y)) }
            }
            let contrast = (ink + 0.05) / (background + 0.05)
            #expect(contrast >= 4.5, "Rows \(rows) are too dim")
        }
    }

    /// Each subscription the owner turned on fits on the usage card, as wide as one of four beside the MacBook Air's
    /// notch, and with three the card's name gives way to them.
    @Test(arguments: [1, 2, 3])
    func theUsageCardFitsEverySubscription(count: Int) {
        let usage = UsageActivity(activities: activities)
        usage.enabled = Array(UsageProvider.allCases.prefix(count))
        let padding = HomeCardStyle.padding
        let content = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        let room = (content - 3 * HomeCardStyle.spacing) / 4 - padding.leading - padding.trailing
        let height = NSHostingView(rootView: usage.homeCard.frame(width: room)).fittingSize.height
        let inner = HomeCardStyle.height - padding.top - padding.bottom
        #expect(height <= inner, "\(count) subscriptions take \(height) pt, with room for \(inner)")
    }

    /// One of five cards, as with a coding session on Home, has no room for "100%" at full size. The number shrinks to
    /// fit rather than reading "10…", which leaves it as tall as in one of four.
    @Test func theUsageCardShrinksALimitThatRanOutToFitOneOfFive() throws {
        let usage = UsageActivity(activities: activities)
        usage.enabled = [.codex]
        usage.record(UsageReading(provider: .codex, windows: [
            UsageWindow(id: "five_hour", label: "5h", used: 1, resetsAt: .now.addingTimeInterval(3 * 3_600))],
            measuredAt: .now))
        let padding = HomeCardStyle.padding
        let content = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset

        /// The rows, at 2×, that the number's digits take: all that is drawn right of the symbol, above the card's name.
        func digitRows(cards: Int) throws -> Int {
            let room = (content - CGFloat(cards - 1) * HomeCardStyle.spacing) / CGFloat(cards)
                - padding.leading - padding.trailing
            let renderer = ImageRenderer(content: usage.homeCard
                .frame(width: room, height: HomeCardStyle.height - padding.top - padding.bottom)
                .environment(\.colorScheme, .dark).foregroundStyle(.white))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let width = image.width, height = image.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = try #require(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                                 bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            // The symbol is 14 pt wide and 6 pt from the number, which has a line of 17 pt; the name is far below that.
            let rows = (0..<60).filter { y in (40..<width).contains { pixels[(y * width + $0) * 4 + 3] > 40 } }
            return try #require(rows.last) - #require(rows.first) + 1
        }
        #expect(try digitRows(cards: 5) < digitRows(cards: 4))
    }

    /// Like the usage tab, the card asks for numbers as it appears on Home, and the sources fetch only ones that are old.
    @Test func homeAsksForTheUsageNumbersAsItShowsThem() async throws {
        let usage = UsageActivity(activities: activities)
        activities.register(HomeActivity(activities: activities))
        activities.register(usage)
        let asked = Calls()
        usage.onTabAppear = { asked.count += 1 }
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 408, height: 100),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: HomeTab(center: activities))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(50))
        // With every subscription off, there's no card to ask.
        #expect(asked.count == 0)

        usage.enabled = [.antigravity]
        try await Task.sleep(for: .milliseconds(50))
        #expect(asked.count == 1)
    }

    /// Moving the ellipsis from one end to the other only changes the image if the value was cut short.
    @Test func fiveCardsLeaveRoomForLongValues() throws {
        let content = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        let width = (content - 4 * HomeCardStyle.spacing) / 5
        func card(_ value: String, truncating end: Text.TruncationMode) throws -> Data {
            let view = HomeCardContent(Text("")) { EmptyView() } value: { Text(value).truncationMode(end) }
                .homeCardFrame(fill: 0)
                .frame(width: width, height: HomeCardStyle.height)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            return try #require(image.dataProvider?.data) as Data
        }
        let since = Date(timeIntervalSinceReferenceDate: 0)
        let durations = [13, 100].map { hours in
            KeepAwakeActivity.onFor(since: since, at: since.addingTimeInterval(Double(hours * 3600 + 60)))
        }
        for value in durations + ["10 active", "Unknown", "1:59:59"] {
            #expect(try card(value, truncating: .head) == card(value, truncating: .tail), "\(value) was truncated")
        }
    }

    @Test func keepAwakesCardSaysOnUntilAMinuteHasPassed() {
        let since = Date(timeIntervalSinceReferenceDate: 0)
        #expect(KeepAwakeActivity.onFor(since: since, at: since.addingTimeInterval(59)) == "On")
        #expect(KeepAwakeActivity.onFor(since: since, at: since.addingTimeInterval(60)) == "1m")
        #expect(KeepAwakeActivity.onFor(since: since, at: since.addingTimeInterval(65 * 60)) == "1h 05m")
        #expect(KeepAwakeActivity.onFor(since: since, at: since.addingTimeInterval(605 * 60)) == "10h05")
    }
}
