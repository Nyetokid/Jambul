import AppKit
import SwiftUI
import Testing
@testable import Jambul

/// A number rolling to its new value: which digits move, which way, and what it costs.
@MainActor
struct RollingNumberTests {
    @Test func onlyTheDigitsThatChangedRoll() {
        #expect(RollingNumber.Change(from: "84%", to: "85%", rising: true, keeping: .trailing).positions == [1])
        // Gaining a digit, the side that stays put decides what moved: aligned right, the "9" and the new "1".
        #expect(RollingNumber.Change(from: "9%", to: "10%", rising: true, keeping: .trailing).positions == [1, 2])
        #expect(RollingNumber.Change(from: "9%", to: "10%", rising: true, keeping: .leading).positions == [0, 1, 2])
        #expect(RollingNumber.Change(from: "100%", to: "99%", rising: false, keeping: .trailing).positions
                == [1, 2, 3])
    }

    @Test func digitsRollUpAsTheNumberGrowsAndDownAsItFalls() {
        let history = RollingNumber.History()
        // The first number shown doesn't roll.
        #expect(history.change(to: "84%", value: 0.84, keeping: .trailing) == RollingNumber.Change())
        let up = history.change(to: "85%", value: 0.85, keeping: .trailing)
        #expect(up.previous == "84%")
        #expect(up.rising)
        // Drawn again with the same number, it keeps the roll it has.
        #expect(history.change(to: "85%", value: 0.851, keeping: .trailing) == up)
        let down = history.change(to: "84%", value: 0.84, keeping: .trailing)
        #expect(down.previous == "85%")
        #expect(!down.rising)
    }

    /// At rest a number is drawn as plain text: the same size and the same pixels, in each style that rolls.
    @Test func aNumberAtRestDrawsLikePlainText() throws {
        func image(_ view: some View) throws -> (width: Int, height: Int, pixels: Data) {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark).foregroundStyle(.white))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let data = try #require(image.dataProvider?.data) as Data
            return (image.width, image.height, data)
        }
        let fonts: [Font] = [.system(size: 14, weight: .semibold, design: .rounded),
                             .system(size: 17, weight: .semibold, design: .rounded),
                             .system(size: 20, weight: .semibold, design: .rounded),
                             .system(size: 10, weight: .semibold)]
        for font in fonts {
            for text in ["7%", "42%", "100%"] {
                let plain = try image(Text(verbatim: text).font(font).monospacedDigit())
                let rolling = try image(RollingNumber(text, value: 0.42, keeping: .trailing).font(font).monospacedDigit())
                #expect(plain.width == rolling.width && plain.height == rolling.height, "\(text) changed size")
                #expect(plain.pixels == rolling.pixels, "\(text) is drawn differently")
            }
        }
    }

    /// SwiftUI's `numericText` transition drew the digits at a new scale on every frame, and CoreGraphics cached the
    /// glyphs of each: five rolls of the Usage tab's numbers added about 900 entries to its font cache.
    @Test(.enabled(if: FontCacheProbe.entries != nil))
    func rollingTheUsageTabsNumbersLeavesTheFontCacheAlone() async throws {
        let usage = UsageActivity(activities: ActivityCenter())
        usage.enabled = [.claude]
        func record(_ used: Double) {
            usage.record(UsageReading(provider: .claude, windows: [
                UsageWindow(id: "five_hour", label: "5h", used: used, resetsAt: .now.addingTimeInterval(3 * 3_600))],
                measuredAt: .now))
        }
        record(0.42)
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: width, height: 160),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: UsageTab(activity: usage)
            .frame(width: width).environment(\.colorScheme, .dark).foregroundStyle(.white))
        // On screen, where frames are drawn as they would be for the owner, but all but invisible.
        panel.alphaValue = 0.02
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.orderFrontRegardless()
        defer { panel.close() }

        try await Task.sleep(for: .milliseconds(500))
        let before = try #require(FontCacheProbe.entries)
        for step in 1...5 {
            record(0.42 + Double(step) / 100)
            try await Task.sleep(for: .milliseconds(700))
        }
        let added = try #require(FontCacheProbe.entries) - before
        #expect(added < 30, "five rolls added \(added) font cache entries")
    }
}
