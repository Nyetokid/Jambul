import AppKit
import SwiftUI
import Testing
@testable import Jambul

/// The open island as drawn: what sits beside the notch, and where clicks on it land.
@MainActor
@Suite(.serialized)
final class OpenIslandTests {
    /// A 13-inch MacBook Air's notch, as measured on one.
    private let notch = NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33)
    private let activities = ActivityCenter()
    private let defaults: UserDefaults

    init() {
        let suiteName = "JambulTests.OpenIsland"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// The usual tabs with no live activity yet.
    @discardableResult
    private func registerJambulsActivities()
        -> (home: HomeActivity, timer: TimerActivity, keepAwake: KeepAwakeActivity) {
        let home = HomeActivity(activities: activities)
        let timer = TimerActivity(activities: activities, keepsMacAwake: false)
        let keepAwake = KeepAwakeActivity(activities: activities, defaults: defaults, bootSession: nil, holdsScreen: false)
        let battery = BatteryActivity(activities: activities)
        let usage = UsageActivity(activities: activities)
        activities.registerJambulsActivities(home: home, usage: usage, agent: AgentActivity(activities: activities),
                                             keepAwake: keepAwake, timer: timer,
                                             system: SystemActivity(activities: activities), battery: battery)
        battery.update(PowerState(percent: 76, isOnExternalPower: false))
        usage.enabled = [.claude]
        return (home, timer, keepAwake)
    }

    /// Where the open island's left edge sits in its panel, which it hangs centered in.
    private var islandLeft: CGFloat {
        (IslandLayout.canvasSize(notch).width - IslandLayout.expandedSize.width) / 2
    }

    /// Every tab Jambul has fits beside the notch, the MacBook Air's measured one and wider ones too: three on each
    /// side, at full width beside the MacBook Air's.
    @Test(arguments: [179, 190, 200, 210, 220] as [CGFloat])
    func everyTabFitsBesideTheNotch(notchWidth: CGFloat) {
        let (home, _, _) = registerJambulsActivities()
        let notch = NotchMetrics(size: CGSize(width: notchWidth, height: 32), compactHeight: 33)
        let tabs = activities.activities.filter(\.hasTab)
        let sides = IslandLayout.tabSides(count: tabs.count)
        #expect(sides.leading == 3 && sides.trailing == 3)
        let room = IslandLayout.besideNotchRoom(notch)
        for side in [Array(tabs.prefix(sides.leading)), Array(tabs.suffix(sides.trailing))] {
            let width = IslandLayout.tabButtonWidth(count: side.count, notch: notch)
            if notchWidth == 179 { #expect(width == IslandLayout.tabButtonSize.width) }
            let group = NSHostingView(rootView: IslandTabGroup(tabs: side, selected: home.id, buttonWidth: width) { _ in })
                .fittingSize
            #expect(group.width <= room, "\(side.count) tabs are \(group.width) pt wide, with room for \(room)")
            #expect(group.height <= notch.size.height)
        }
    }

    /// The tabs beside the notch go Home, the usage limits, Claude Code's sessions, Keep Awake, the timer and the Mac.
    @Test func theTabsGoHomeUsageClaudeCodeKeepAwakeTheTimerAndTheMac() {
        registerJambulsActivities()
        let model = IslandModel(notch: notch, activities: activities)
        #expect(model.tabs.map(\.id) == ["home", "usage", "agent", "keepAwake", "timer", "system"])
    }

    /// On one side of the MacBook Air's notch, three tabs keep their full width and four would narrow to fit, so the
    /// island keeps its size.
    @Test func tabsNarrowOnlyWhenTheyWouldntFit() {
        #expect(IslandLayout.tabButtonWidth(count: 3, notch: notch) == IslandLayout.tabButtonSize.width)
        #expect(IslandLayout.tabButtonWidth(count: 4, notch: notch) == 25)
    }

    /// Every day of the year at its widest times, in locales with a 24-hour clock and with a 12-hour one, since the
    /// clock writes the time as each person's locale does. Below the camera, in a room as wide as one side of the
    /// notch, it always fits, and it only drops the date or the day when they wouldn't fit.
    @Test(arguments: ["en_US", "en_GB", "en_ID", "id_ID", "de_DE", "fr_FR", "es_ES", "pt_BR", "ja_JP", "zh_Hans_CN",
                      "ko_KR", "hi_IN"])
    func theClockFitsBesideTheNotchOnEveryDayOfTheYear(localeID: String) throws {
        let room = IslandLayout.besideNotchRoom(notch)
        let locale = Locale(identifier: localeID)
        let timeZone = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        for day in 0..<365 {
            for hour in [10, 23] {
                let moment = DateComponents(year: 2026, month: 1, day: 1 + day, hour: hour, minute: 58)
                let date = try #require(calendar.date(from: moment))
                let lines = try IslandClockFace.days.map { day in
                    try width(of: IslandClockLine(date: date, day: day).environment(\.locale, locale)
                        .environment(\.timeZone, timeZone), proposedWidth: nil)
                }
                let face = IslandClockFace(date: date).environment(\.locale, locale).environment(\.timeZone, timeZone)
                let shown = try width(of: face, proposedWidth: room)
                guard let fitting = lines.first(where: { $0 <= room }), shown == fitting else {
                    Issue.record("\(localeID), \(date): \(shown) pt shown in \(room) pt, out of \(lines)")
                    return
                }
            }
        }
    }

    /// The open island draws nothing outside its own shape: a shadow there was cut off in a line by the window's edge.
    @Test func theOpenIslandDrawsNothingAroundItself() throws {
        registerJambulsActivities()
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        let canvas = IslandLayout.canvasSize(notch)
        let renderer = ImageRenderer(content: IslandView(model: model).frame(width: canvas.width, height: canvas.height))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // From the top-left corner, as the island hangs from the top.
        func alpha(x: CGFloat, y: CGFloat) -> UInt8 { pixels[(Int(y) * width + Int(x)) * 4 + 3] }

        let bottom = IslandLayout.expandedSize.height
        let left = (canvas.width - IslandLayout.expandedSize.width) / 2
        #expect(alpha(x: canvas.width / 2, y: bottom - 4) == 255)
        for below in stride(from: CGFloat(2), to: IslandLayout.canvasMargin, by: 4) {
            #expect(alpha(x: canvas.width / 2, y: bottom + below) == 0, "\(below) pt below the island")
        }
        for beside in stride(from: CGFloat(2), to: IslandLayout.canvasMargin, by: 4) {
            #expect(alpha(x: left - beside, y: bottom / 2) == 0, "\(beside) pt left of the island")
        }
    }

    /// A cached panel omits live backdrop filters. Stand in for them with black to catch glass above the button.
    @Test func theGlassStaysBehindTheTurnOnButton() async throws {
        let (_, _, keepAwake) = registerJambulsActivities()
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.selectTab(keepAwake.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }
        let root = try #require(panel.contentView?.layer)
        let context = try #require(CGContext(data: nil, width: Int(root.bounds.width), height: Int(root.bounds.height),
                                             bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: root.bounds.height)
        context.scaleBy(x: 1, y: -1)
        // Inside the left cap of Turn On, clear of its label.
        let x = islandLeft + IslandLayout.expandedContentInset + 6
        let y = root.bounds.height - quickStartRow
        func hasFilter(_ layer: CALayer) -> Bool {
            if layer.filters?.isEmpty == false { return true }
            for child in layer.sublayers ?? [] where hasFilter(child) { return true }
            return false
        }
        let patch = CALayer()
        patch.frame = CGRect(x: x - 2, y: y - 2, width: 4, height: 4)
        patch.backgroundColor = NSColor.black.cgColor
        if let glass = root.sublayers?.last(where: { $0.frame.contains(CGPoint(x: x, y: y)) && hasFilter($0) }) {
            root.insertSublayer(patch, above: glass)
        }
        defer { patch.removeFromSuperlayer() }
        root.render(in: context)
        let bitmap = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        let fill = try #require(bitmap.colorAt(x: Int(x), y: Int(y))?.usingColorSpace(.sRGB))
        #expect(fill.blueComponent > 0.6)
        #expect(fill.greenComponent > fill.redComponent)
    }

    /// The width a view takes when offered `proposedWidth`, or all it wants when offered nothing.
    private func width(of view: some View, proposedWidth: CGFloat?) throws -> CGFloat {
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: proposedWidth, height: nil)
        return try #require(renderer.nsImage).size.width
    }

    @Test func aClickOnATabChangesTheTabAndLeavesTheIslandOpen() async throws {
        let (home, _, keepAwake) = registerJambulsActivities()
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        #expect(model.selectedTab == home.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }

        // Near the left end of Keep Awake's tab, the first right of the camera, where its symbol doesn't reach: the
        // whole pill is the tab's. Each side lines up with the island's content inset, centered in the notch's height.
        let canvas = IslandLayout.canvasSize(notch)
        let sides = IslandLayout.tabSides(count: model.tabs.count)
        let width = IslandLayout.tabButtonWidth(count: sides.leading, notch: notch)
        let step = width + IslandLayout.tabButtonSpacing
        let firstTab = islandLeft + IslandLayout.expandedContentInset
        let lastTab = islandLeft + IslandLayout.expandedSize.width - IslandLayout.expandedContentInset
        let tab = CGPoint(x: lastTab - CGFloat(sides.trailing) * step + IslandLayout.tabButtonSpacing + 3,
                          y: canvas.height - notch.size.height / 2)
        click(panel, at: tab, count: 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.selectedTab == keepAwake.id)
        #expect(model.presentation == .expanded)

        // Between the tabs and the notch, the click reaches the island itself, which closes.
        let besideTabs = CGPoint(x: firstTab + CGFloat(sides.leading) * step + 2, y: tab.y)
        click(panel, at: besideTabs, count: 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.presentation != .expanded)
    }

    @Test func connectWorksOnBothIllustratedTabs() async throws {
        let usage = UsageActivity(activities: activities)
        let sessions = AgentActivity(activities: activities)
        usage.enabled = [.claude, .codex]
        usage.needsConnecting = [.claude]
        var provider: UsageProvider?
        var openedSessions = false
        usage.onConnect = { provider = $0 }
        sessions.onConnect = { openedSessions = true }
        activities.register(usage)
        activities.register(sessions)
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }
        let left = islandLeft + IslandLayout.expandedContentInset
        click(panel, at: CGPoint(x: left + 40, y: contentMiddle + 8), count: 1)
        try await waitUntil { provider == .claude }
        model.selectTab(sessions.id)
        try await Task.sleep(for: .milliseconds(350))
        click(panel, at: CGPoint(x: left + 356, y: contentMiddle), count: 1)
        try await waitUntil { openedSessions }
        #expect(model.presentation == .expanded)
    }

    @Test(arguments: [true, false])
    func homeOffersARequestBeforeACommandAndOnlyActsOnTheFirstClick(waiting: Bool) async throws {
        let (home, _, awake) = registerJambulsActivities()
        let agent = try #require(activities.activities.first { $0 is AgentActivity } as? AgentActivity)
        agent.connectedProviders = [.claude]
        let commands = CommandActivity(activities: activities, keepAwake: awake)
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        let job = UUID()
        commands.receive(job, LiveEvent.start(id: job, title: String(repeating: "Export", count: 20)).line)
        commands.receive(UUID(), LiveEvent.progress(id: job, percent: 100).line)
        for id in ["first", "second", "third"] {
            agent.receive(AgentEvent(kind: .prompt, session: id, cwd: "/work/Project"))
        }
        agent.sessionPage = 1
        if waiting { agent.receive(AgentEvent(kind: .permission, session: "third", toolName: "Bash")) }
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }
        #expect(model.selectedTab == home.id && model.commandPage == nil)
        let link = CGPoint(x: islandLeft + 145, y: contentMiddle - 27)
        click(panel, at: link, count: 1)
        try await waitUntil { model.selectedTab != home.id }
        click(panel, at: link, count: 2)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.presentation == .expanded)
        if waiting {
            #expect(model.selectedTab == agent.id && agent.sessionPage == 0)
            #expect(agent.visibleSessions(in: agent.shownSessions).first?.needsYou == true)
        } else {
            #expect(model.commandPage === commands && agent.sessionPage == 1)
        }
        #expect(!awake.isOn)
    }

    @Test(arguments: [60, 365])
    func clickingTheBatteryOrThePerchStillFoldsTheIsland(x: Int) async throws {
        registerJambulsActivities()
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }
        click(panel, at: CGPoint(x: islandLeft + CGFloat(x), y: contentMiddle - 27), count: 1)
        try await waitUntil { model.presentation != .expanded }
    }

    @Test(arguments: [false, true])
    func theMoonAndSunShareOneHitArea(fullScreen: Bool) async throws {
        let (_, _, awake) = registerJambulsActivities()
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.isFullScreen = fullScreen
        model.selectTab(awake.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }
        let face = CGPoint(x: islandLeft + 353, y: contentMiddle - (fullScreen ? IslandLayout.clockRowHeight : 0))
        click(panel, at: face, count: 1)
        try await waitUntil { awake.isOn }
        click(panel, at: face, count: 1)
        try await waitUntil { !awake.isOn }
        #expect(model.presentation == .expanded)
    }

    @Test func untilDoneBesideTurnOnStartsASessionHold() async throws {
        let (_, _, awake) = registerJambulsActivities()
        awake.agentsAreWorking = { true }
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.selectTab(awake.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil); awake.stop() }
        let button = CGPoint(x: islandLeft + IslandLayout.expandedContentInset + 116, y: quickStartRow)
        click(panel, at: button, count: 1)
        try await waitUntil { awake.untilAgentsFinish }
        #expect(model.presentation == .expanded)
    }

    @Test func commandControlsRemainClickableAboveAnEarlierFailure() async throws {
        let (_, _, awake) = registerJambulsActivities()
        let commands = CommandActivity(activities: activities, keepAwake: awake)
        let first = UUID(), second = UUID(), failed = UUID()
        for id in [first, second, failed] {
            commands.receive(id, LiveEvent.start(id: id, title: "Build").line)
        }
        commands.receive(failed, LiveEvent.finish(status: 1).line)
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.selectFromHome(commands.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil); awake.stop() }
        let left = islandLeft + IslandLayout.expandedContentInset
        click(panel, at: CGPoint(x: left + 158, y: contentMiddle), count: 1)
        try await waitUntil { commands.current?.id == second }
        click(panel, at: CGPoint(x: left + 40, y: contentMiddle), count: 1)
        try await waitUntil { awake.untilCommandsFinish }
        click(panel, at: CGPoint(x: left + 374, y: contentMiddle - 32), count: 1)
        try await waitUntil { commands.problems.isEmpty }
        #expect(model.presentation == .expanded)
    }

    @Test func aDoubleClickDismissesOnlyOneCommandIssue() async throws {
        let (_, _, awake) = registerJambulsActivities()
        let commands = CommandActivity(activities: activities, keepAwake: awake)
        let active = UUID()
        commands.receive(active, LiveEvent.start(id: active, title: "Build").line)
        for title in ["First", "Second"] {
            let id = UUID()
            commands.receive(id, LiveEvent.start(id: id, title: title).line)
            commands.receive(id, LiveEvent.finish(status: 1).line)
        }
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.selectFromHome(commands.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }
        let dismiss = CGPoint(x: islandLeft + IslandLayout.expandedContentInset + 374, y: contentMiddle - 32)
        click(panel, at: dismiss, count: 1)
        try await waitUntil { commands.problems.count == 1 }
        try await Task.sleep(for: .milliseconds(80))
        click(panel, at: dismiss, count: 2)
        try await Task.sleep(for: .milliseconds(80))
        #expect(commands.problems.map(\.name) == ["Second"])
    }

    // MARK: Double clicks on a tab's controls

    @Test func theRestOfADoubleClickOnKeepAwakesStopLeavesItOff() async throws {
        let (_, _, keepAwake) = registerJambulsActivities()
        keepAwake.start()
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.selectTab(keepAwake.id)
        #expect(model.selectedTab == keepAwake.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }

        let stopButton = CGPoint(x: islandLeft + IslandLayout.expandedContentInset + 30, y: quickStartRow)
        click(panel, at: stopButton, count: 1)
        try await Task.sleep(for: .milliseconds(120))
        #expect(!keepAwake.isOn)
        // Within a 0.5 s double-click interval, where Turn On would replace the stop button.
        click(panel, at: stopButton, count: 2)
        try await Task.sleep(for: .milliseconds(450))
        #expect(model.presentation == .expanded)
        #expect(!keepAwake.isOn, "the rest of the double click turned Keep Awake back on")
    }

    @Test func theRestOfADoubleClickOnTheTimersStopLeavesItStopped() async throws {
        let (_, timer, _) = registerJambulsActivities()
        timer.start(.seconds(300))
        let model = IslandModel(notch: notch, activities: activities, presentation: .expanded)
        model.selectTab(timer.id)
        #expect(model.selectedTab == timer.id)
        let panel = try await openPanel(on: model)
        defer { panel.orderOut(nil) }

        let stopButton = CGPoint(x: islandLeft + IslandLayout.expandedContentInset + 96, y: quickStartRow)
        click(panel, at: stopButton, count: 1)
        try await Task.sleep(for: .milliseconds(120))
        #expect(timer.state == .idle)
        click(panel, at: stopButton, count: 2)
        try await Task.sleep(for: .milliseconds(450))
        #expect(model.presentation == .expanded)
        #expect(timer.state == .idle, "the rest of the double click started a timer")
        timer.stop()
    }

    @Test(arguments: [179, 220] as [CGFloat])
    func prayerTabTakesTheFirstClickWithSevenOrEightTabs(width: CGFloat) async throws {
        registerJambulsActivities()
        let metrics = NotchMetrics(size: CGSize(width: width, height: 32), compactHeight: 33)
        let model = IslandModel(notch: metrics, activities: activities, presentation: .expanded)
        let preferences = Preferences(defaults: defaults)
        let store = PrayerStore(directory: URL.temporaryDirectory.appending(path: UUID().uuidString)) { _ in
            throw URLError(.notConnectedToInternet)
        }
        let prayer = model.installPrayer(preferences: preferences, store: store)
        preferences.prayer.region = PrayerRegion(province: "Jawa Barat", city: "Kota Bogor")
        preferences.prayer.enabled = true
        defer { preferences.prayer.enabled = false }
        for count in [7, 8] {
            if count == 8 { activities.register(TabbedTestActivity(id: "extra")) }
            model.isFullScreen = count == 8
            model.selectTab("home")
            #expect(model.tabs.count == count)
            let panel = try await openPanel(on: model)
            defer { panel.orderOut(nil) }
            let button = IslandLayout.tabButtonWidth(count: 4, notch: metrics)
            let right = islandLeft + IslandLayout.expandedSize.width - IslandLayout.expandedContentInset
            let x = right - button / 2 - CGFloat(count - 7) * (button + IslandLayout.tabButtonSpacing)
            let y = IslandLayout.canvasSize(metrics).height - metrics.size.height / 2
            click(panel, at: CGPoint(x: x, y: y), count: 1)
            try await waitUntil { model.selectedTab == prayer.id }
            #expect(model.presentation == .expanded)
        }
    }

    /// The panel the island lives in, ordered in far off every screen, turning down presses as Jambul's does.
    private func openPanel(on model: IslandModel) async throws -> IslandPanel {
        let panel = IslandPanel(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000),
                                                    size: IslandLayout.canvasSize(notch)))
        panel.acceptsPress = { [weak model] in model?.acceptsPress(clickCount: $0) ?? true }
        panel.contentView = NSHostingView(rootView: IslandView(model: model))
        panel.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(150))
        return panel
    }

    /// A point through the lower row of buttons on both landscape tabs.
    private var quickStartRow: CGFloat {
        IslandLayout.canvasSize(notch).height - (notch.size.height + IslandLayout.expandedContentTopGap + 72)
    }

    /// The height, in the panel, halfway down the room below the notch, where a tab's row is centered.
    private var contentMiddle: CGFloat {
        let top = notch.size.height + IslandLayout.expandedContentTopGap
        let bottom = IslandLayout.expandedSize.height - IslandLayout.expandedContentBottomInset
        return IslandLayout.canvasSize(notch).height - (top + bottom) / 2
    }

    private func click(_ panel: IslandPanel, at point: CGPoint, count: Int) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(mouseEvent(type, at: point, in: panel, clickCount: count))
        }
    }

    private func mouseEvent(_ type: NSEvent.EventType, at location: CGPoint, in panel: NSWindow,
                            clickCount: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount,
                           pressure: 1)!
    }
}
