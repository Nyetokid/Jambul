import AppKit
import SwiftUI
import Testing
@testable import Jambul

/// Tab colors and the layout of the illustrated cards.
@MainActor
final class TabAndCardStateTests {
    private let activities = ActivityCenter()

    private func usage(claude used: Double) -> UsageActivity {
        let usage = UsageActivity(activities: activities)
        usage.enabled = [.claude, .antigravity]
        let resets = Date.now.addingTimeInterval(3 * 3_600)
        usage.record(UsageReading(provider: .claude, windows: [
            UsageWindow(id: "five_hour", label: "5h", used: used, resetsAt: resets),
            UsageWindow(id: "weekly", label: "wk", used: 0.3, resetsAt: resets)], measuredAt: .now))
        usage.record(UsageReading(provider: .antigravity, windows: [
            UsageWindow(id: "weekly", label: "wk", used: 0.18, resetsAt: resets)], measuredAt: .now))
        return usage
    }

    @Test func aTabTakesItsActivitysColorOnlyWhileItIsLive() {
        let timer = TimerActivity(activities: activities, keepsMacAwake: false)
        #expect(timer.tabTint == nil)
        timer.start(.seconds(300))
        #expect(timer.tabTint == timer.tint)
        timer.stop()
    }

    @Test func theUsageTabTurnsYellowFrom80PercentAndRedFrom95() {
        #expect(usage(claude: 0.42).tabTint == nil)
        #expect(usage(claude: 0.79).tabTint == nil)
        // A subscription turned off no longer colors the tab.
        let off = usage(claude: 0.95)
        off.enabled = [.antigravity]
        #expect(off.tabTint == nil)
        #expect(usage(claude: 0.8).tabTint == .yellow)
        #expect(usage(claude: 0.95).tabTint == .red)
    }

    /// A limit that has run out reads "100%", wider than any number before it. Its percent sign stays on the line, so the
    /// tab is as tall as with the limit at 99%.
    @Test(arguments: [1, 2, 3])
    func aLimitAt100PercentKeepsItsPercentSignOnTheLine(subscriptions: Int) {
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        func height(whenUsed used: Double) -> CGFloat {
            let usage = UsageActivity(activities: activities)
            usage.enabled = Array(UsageProvider.allCases.prefix(subscriptions))
            let resets = Date.now.addingTimeInterval(3 * 3_600)
            for provider in usage.enabled {
                usage.record(UsageReading(provider: provider, windows: [
                    UsageWindow(id: "five_hour", label: "5h", used: used, resetsAt: resets),
                    UsageWindow(id: "weekly", label: "wk", used: 0.3, resetsAt: resets)], measuredAt: .now))
            }
            return NSHostingView(rootView: UsageTab(activity: usage).frame(width: width)).fittingSize.height
        }
        #expect(height(whenUsed: 1) == height(whenUsed: 0.99))
    }

    @Test func longerWindowLabelsStayOnOneLine() {
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        func height(_ label: String) -> CGFloat {
            let activity = UsageActivity(activities: activities)
            activity.enabled = [.claude, .codex]
            activity.record(UsageReading(provider: .codex, windows: [
                UsageWindow(id: "primary", label: "5h", used: 0.2),
                UsageWindow(id: "secondary", label: label, used: 1)], measuredAt: .now))
            return NSHostingView(rootView: activity.tab.frame(width: width)).fittingSize.height
        }
        let usual = height("wk")
        for label in ["30d", "90m", "150m"] { #expect(height(label) == usual) }
    }

    /// Text before the glass Connect button must remain visible, including when no provider is connected.
    @Test(arguments: [true, false])
    func theConnectButtonLeavesItsLabelVisible(usage: Bool) async throws {
        let limits = UsageActivity(activities: activities)
        limits.enabled = [.claude, .codex]
        limits.needsConnecting = [.claude]
        let sessions = AgentActivity(activities: activities)
        let tab = usage ? limits.anyTab : sessions.anyTab
        let panel = IslandPanel(contentRect: CGRect(x: -20_000, y: -20_000, width: 408, height: 100))
        let host = NSHostingView(rootView: tab.frame(width: 408, height: 100).foregroundStyle(.white)
            .background(.black).environment(\.colorScheme, .dark))
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(300))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = bitmap.pixelsWide / 408
        let columns = usage ? 32..<99 : 75..<242
        var white = 0
        for x in columns {
            for y in (usage ? 10..<28 : 41..<59) {
                guard let c = bitmap.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB) else { continue }
                if min(c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent) > 0.7 { white += 1 }
            }
        }
        #expect(white > 10)
    }

    /// The working ring should draw around the symbol without shifting the text beside it.
    @Test func theWorkingRingKeepsTheUsageHeaderInPlace() throws {
        let activity = usage(claude: 0.42)
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        func header() throws -> Data {
            let renderer = ImageRenderer(content: activity.tab.frame(width: width))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let name = try #require(image.cropping(to: CGRect(x: 70, y: 0, width: 120, height: 32)))
            return try #require(name.dataProvider?.data) as Data
        }
        let idle = try header()
        activity.noteClaudeRequestTime(1, session: "a")
        activity.noteClaudeRequestTime(2, session: "a")
        #expect(try header() == idle)
    }

    /// A subscription with one limit starts as high as one that has two: centered, it sat lower.
    @Test func usageColumnsStartAtTheSameHeight() throws {
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        let renderer = ImageRenderer(content: UsageTab(activity: usage(claude: 0.42))
            .frame(width: width).environment(\.colorScheme, .dark).foregroundStyle(.white))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let context = try #require(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // The first row with anything drawn in each half.
        func top(_ columns: Range<Int>) -> Int? {
            (0..<h).first { y in columns.contains { pixels[(y * w + $0) * 4 + 3] > 40 } }
        }
        let left = try #require(top(0..<(w / 2))), right = try #require(top((w / 2)..<w))
        #expect(abs(left - right) <= 3, "the columns start at \(left) and \(right)")
    }
}
