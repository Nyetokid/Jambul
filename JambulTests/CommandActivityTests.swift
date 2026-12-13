import AppKit
import SwiftUI
import Testing
@testable import Jambul

@MainActor
final class CommandActivityTests {
    private let center = ActivityCenter()
    private let defaults = UserDefaults(suiteName: "JambulTests.Commands.\(UUID())")!
    private lazy var awake = KeepAwakeActivity(activities: center, defaults: defaults, bootSession: "boot",
                                               holdsScreen: false, closingTime: { _ in .zero })
    private lazy var commands = CommandActivity(activities: center, keepAwake: awake)
    private let first = UUID(), second = UUID(), reporter = UUID()
    private let start = Date.now
    private var peeks: [Peek] = []

    init() {
        center.onPeek = { [weak self] in self?.peeks.append($0) }
    }

    private func send(_ event: LiveEvent, from connection: UUID, after seconds: Double = 0) throws {
        let line = try #require(event.line)
        commands.receive(connection, line, at: start + seconds)
    }

    @Test func theFirstCommandAddsOneTabWithoutTakingOver() async throws {
        center.register(HomeActivity(activities: center))
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: center, presentation: .expanded)
        #expect(model.tabs.map(\.id) == ["home"])
        try send(.start(id: first, title: "Build"), from: first)
        try await waitUntil { model.liveActivities.map(\.id) == ["commands"] }
        #expect(model.selectedTab == "home")
        #expect(model.tabs.map(\.id) == ["home", "commands"])
        model.selectTab("commands")
        try send(.finish(status: 0), from: first)
        try await waitUntil { model.liveActivities.isEmpty }
        #expect(model.selectedTab == "commands")
        #expect(commands.lastResult?.subtitle == "Build")
        try send(.start(id: second, title: "Tests"), from: second)
        #expect(model.tabs.count == 2)
        #expect(commands.lastResult == nil)
    }

    @Test func progressCanArriveBeforeStartButNeverMovesBackwards() throws {
        try send(.progress(id: first, percent: 80), from: reporter)
        commands.receive(reporter, nil)
        #expect(!commands.isLive)
        try send(.start(id: first, title: "Build"), from: first)
        #expect(commands.current?.percent == 80)
        try send(.progress(id: first, percent: 30), from: reporter)
        #expect(commands.current?.percent == 80)
    }

    @Test func theReporterCannotFinishACommand() throws {
        try send(.start(id: first, title: "Build"), from: first)
        #expect(commands.current?.percent == nil)
        try send(.progress(id: first, percent: 0), from: reporter)
        #expect(commands.current?.percent == 0)
        try send(.progress(id: first, percent: 100), from: reporter)
        try send(.progress(id: first, percent: 101), from: reporter)
        try send(.progress(id: first, percent: -1), from: reporter)
        try send(.progress(id: second, percent: 20), from: reporter)
        try send(.finish(status: 0), from: reporter)
        commands.receive(reporter, nil)
        #expect(commands.current?.percent == 100)
        #expect(peeks.isEmpty)
        try send(.finish(status: 7), from: first, after: 85)
        commands.receive(first, nil)
        #expect(!commands.isLive)
        #expect(peeks.count == 1)
        #expect(peeks.first?.title.contains("7") == true)
        #expect(peeks.first?.detail == "1m 25s")
        #expect(peeks.first?.mascot == .sessionStopped)
    }

    @Test func keepAwakeFollowsAllCommandsButDoesNotSurviveRelaunch() throws {
        center.register(awake)
        try send(.start(id: first, title: "Build"), from: first)
        #expect(!awake.isOn)
        awake.startUntilCommandsFinish()
        try send(.start(id: second, title: "Tests"), from: second)
        commands.next()
        #expect(commands.current?.title == "Tests")
        #expect(center.liveActivity?.id == commands.id)
        let relaunched = KeepAwakeActivity(activities: center, defaults: defaults, bootSession: "boot", holdsScreen: false)
        #expect(!relaunched.isOn)
        commands.receive(second, nil)
        #expect(commands.current?.title == "Build")
        #expect(awake.isOn)
        #expect(peeks.first?.title == "Command disconnected")
        try send(.finish(status: 0), from: first, after: 4)
        #expect(!awake.isOn)
        #expect(peeks.last?.mascot == .done)
        #expect(peeks.last?.detail == "4s")
    }

    @Test(arguments: [false, true])
    func finishingNeverEndsAnotherHold(forSessions: Bool) throws {
        awake.start(untilAgentsFinish: forSessions)
        defer { awake.stop() }
        try send(.start(id: first, title: "Tests"), from: first)
        awake.startUntilCommandsFinish()
        commands.receive(first, nil)
        #expect(awake.isOn)
        #expect(awake.untilAgentsFinish == forSessions)
    }

    @Test func aPreviousSessionHoldDoesNotOwnTheNewCommandHold() async throws {
        awake.start(untilAgentsFinish: true)
        awake.stop()
        try await waitUntil { !self.awake.isLive }
        try send(.start(id: first, title: "Tests"), from: first)
        awake.startUntilCommandsFinish()
        awake.agentsFinished(.codex)
        #expect(awake.isOn)
        awake.update(PowerState(percent: 24, isOnExternalPower: false))
        awake.update(PowerState(percent: 20, isOnExternalPower: false))
        #expect(!awake.isOn)
        #expect(!awake.untilCommandsFinish)
        #expect(commands.isLive)
    }

    @Test func badAndDuplicateStartsDoNotAddActivities() throws {
        commands.receive(first, Data("not JSON".utf8))
        for name in [" ", "Build\nTests", "bad\u{202e}title", String(repeating: "a", count: 161)] {
            try send(.start(id: first, title: name), from: first)
        }
        #expect(center.activities.isEmpty)
        try send(.start(id: first, title: " Build "), from: first)
        try send(.start(id: second, title: "Other"), from: first)
        try send(.start(id: first, title: "Other"), from: second)
        #expect(commands.runs.map(\.title) == ["Build"])
    }

    @Test func theCLIOnlyTakesTheTitleOrExecutableName() {
        let args = ["--title", "Unit Tests", "--", "make", "test", "--title", "later"]
        #expect(LiveCLI.Command(args)?.index == 3)
        #expect(LiveCLI.Command(args)?.title == "Unit Tests")
        #expect(LiveCLI.Command(["--", "/usr/bin/true"])?.title == "true")
        for bad in [[], ["--title"], ["--"], ["--", ""], ["echo"], ["--title", "", "--", "echo"]] {
            #expect(LiveCLI.Command(bad) == nil)
        }
    }

    #if DEBUG
    /// Launch the actual app executable in CLI mode, but send only to the test's private socket.
    @Test(arguments: [false, true])
    func theWrapperWaitsForTheChildAndRelaysTermination(terminate: Bool) async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "job-\(UUID().uuidString.prefix(8))")
        let socket = InputSocket(path: folder.appending(path: "l.sock").path, name: "test", lineLimit: LiveEvent.lineLimit) {
            [commands] in commands.receive($0, $1)
        }
        try socket.start()
        defer {
            socket.stop()
            try? FileManager.default.removeItem(at: folder)
        }
        let task = Process()
        task.executableURL = Bundle.main.executableURL
        task.environment = ["PATH": "/bin:/usr/bin", "JAMBUL_TEST_COMMAND_SOCKET": socket.path]
        let script = """
            trap ':' INT
            trap 'exit 12' TERM
            "$JAMBUL_CLI" progress 72
            read -r input
            printf '%s:%s' "$1" "$input"
            exit 7
            """
        task.arguments = ["run", "--title", "Build", "--", "/bin/sh", "-c", script, "sh", "two words"]
        let input = Pipe(), output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        try task.run()
        defer {
            try? input.fileHandleForWriting.close()
            if task.isRunning { task.terminate() }
        }
        try await waitUntil(timeout: .seconds(5)) { self.commands.current?.percent == 72 }
        #expect(commands.current?.title == "Build")
        if terminate {
            task.terminate()
        } else {
            task.interrupt()
            try input.fileHandleForWriting.write(contentsOf: Data("stdin\n".utf8))
        }
        try await waitUntil { !task.isRunning && !self.commands.isLive }
        #expect(task.terminationReason == .exit)
        #expect(task.terminationStatus == (terminate ? 12 : 7))
        #expect(peeks.count == 1)
        #expect(peeks.first?.subtitle == "Build")
        if !terminate {
            let data = try output.fileHandleForReading.readToEnd()
            #expect(data == Data("two words:stdin".utf8))
        }
    }
    #endif

    @Test func theCommandFitsBesideTheNotchAndOnItsTab() throws {
        try send(.start(id: first, title: String(repeating: "W", count: 160)), from: first)
        try send(.start(id: second, title: "Test"), from: second)
        try send(.progress(id: first, percent: 100), from: reporter)
        let compact = NSHostingView(rootView: commands.compactTrailing).fittingSize
        #expect(compact.width <= commands.compactSlotWidth)
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        let size = NSHostingView(rootView: commands.tab.frame(width: width)).fittingSize
        #expect(size.height <= 100)
    }
}
