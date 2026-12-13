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

    @Test(arguments: [true, false])
    func simultaneousExitsShareOnePeekAndKeepTheFailure(mascot: Bool) throws {
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: center)
        model.showsMascot = mascot
        center.onPeekShown = { [weak self] in self?.peeks.append($0) }
        let ids = (0..<5).map { _ in UUID() }
        for (index, id) in ids.enumerated() {
            try send(.start(id: id, title: "Job \(index)"), from: id)
        }
        for (index, id) in ids.enumerated() {
            try send(.finish(status: index == 0 ? 9 : 0), from: id, after: index == 0 ? 1 : 1.2)
        }
        #expect(peeks.count == 1)
        #expect(model.peek?.title == "4 done · 1 failed")
        #expect(commands.lastResult?.subtitle == "Job 0 · Exit 9")
        #expect(commands.lastResult?.mascot == .sessionStopped)
    }

    @Test func aHiddenBatchStillNamesTheFailedCommand() throws {
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: center)
        model.isHidden = true
        try send(.start(id: first, title: "Tests"), from: first)
        try send(.start(id: second, title: "Build"), from: second)
        try send(.finish(status: 7), from: first)
        try send(.finish(status: 0), from: second)
        #expect(model.peek == nil)
        #expect(commands.lastResult?.subtitle == "Tests · Exit 7")
    }

    @Test func aFailureRemainsAvailableAcrossUnlockAndLaterSuccess() throws {
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: center)
        model.canBeSeen = { false }
        model.islandWentOutOfSight()
        try send(.start(id: first, title: "Compile"), from: first)
        try send(.finish(status: 3), from: first)
        try send(.start(id: second, title: "Tests"), from: second)
        try send(.finish(status: 0), from: second)
        model.canBeSeen = { true }
        model.visibilityMayHaveChanged()
        #expect(model.peek == nil)
        #expect(commands.lastResult?.subtitle == "Tests")
        #expect(commands.problems.first?.name == "Compile")
        #expect(commands.problems.first?.status == 3)
        #expect(commands.tabTint == .orange)
        commands.dismissProblem()
        #expect(commands.problems.isEmpty)
        #expect(commands.tabTint == nil)
    }

    @Test func aDisconnectNeverHidesAnExitCodeAndProblemsCanBeDismissedInOrder() throws {
        try send(.start(id: first, title: "Export"), from: first)
        try send(.start(id: second, title: "Tests"), from: second)
        commands.receive(first, nil)
        try send(.finish(status: 2), from: second)
        #expect(peeks.map(\.title) == ["1 failed · 1 disconnected"])
        #expect(peeks.first?.subtitle == "Tests · Exit 2")
        #expect(commands.problems.map(\.name) == ["Export", "Tests"])
        commands.dismissProblem()
        #expect(commands.problems.first?.reason == "Exit 2")
        commands.dismissProblem()
        #expect(commands.problems.isEmpty)
    }

    @Test func theLatestResultAndTheOldestProblemKeepTheirOwnNames() throws {
        try send(.start(id: first, title: "Build"), from: first)
        try send(.finish(status: 2), from: first)
        #expect(commands.resultSubtitle == nil)
        try send(.start(id: second, title: "Tests"), from: second)
        try send(.finish(status: 7), from: second)
        #expect(commands.problems.first?.name == "Build")
        #expect(commands.resultSubtitle == "Tests")
        commands.dismissProblem()
        #expect(commands.problems.first?.name == "Tests")
        #expect(commands.resultSubtitle == nil)
        commands.dismissProblem()
        #expect(commands.resultSubtitle == "Tests")
    }

    @Test func simultaneousSuccessesStayTogetherWhileHomeIsOpen() throws {
        center.register(HomeActivity(activities: center))
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33),
                                activities: center, presentation: .expanded)
        try send(.start(id: first, title: "Compile"), from: first)
        try send(.start(id: second, title: "Tests"), from: second)
        try send(.finish(status: 0), from: first)
        try send(.finish(status: 0), from: second)
        #expect(model.selectedTab == "home")
        model.clicked()
        #expect(model.peek?.title == "2 done")
        #expect(commands.problems.isEmpty)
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

    @Test func keepAwakeFollowsAllCommandsButDoesNotSurviveRelaunch() async throws {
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
        // Don't hold a disconnect until the other command finishes.
        try await waitUntil { !self.peeks.isEmpty }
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

    @Test func commandAdmissionRespectsTheLimitAndReusesAReleasedSlot() throws {
        let ids = (0..<33).map { _ in UUID() }
        for (index, id) in ids.enumerated() {
            let line = try #require(LiveEvent.start(id: id, title: "Job").line)
            let reply = commands.receive(id, line)
            #expect(reply == (index < 32 ? .accepted : .full))
        }
        #expect(commands.runs.count == 32)
        commands.receive(ids[0], nil)
        #expect(commands.runs.count == 31)
        let retry = try #require(LiveEvent.start(id: ids[32], title: "Retry").line)
        #expect(commands.receive(ids[32], retry) == .accepted)
        #expect(commands.runs.count == 32)
    }

    #if DEBUG
    @Test(arguments: ["--help", "--version", "progess", "--unknown"])
    func cliArgumentsReturnWithoutLaunchingTheIsland(_ argument: String) async throws {
        let task = Process()
        task.executableURL = Bundle.main.executableURL
        task.environment = ["XCTestConfigurationFilePath": "no-ui"]
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        task.arguments = [argument]
        try task.run()
        defer { if task.isRunning { task.terminate() } }
        try await waitUntil { !task.isRunning }
        let text = String(decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
        #expect(task.terminationStatus == (["--version", "--help"].contains(argument) ? 0 : 64))
        #expect(text.contains(argument == "--version" ? "Jambul " : "Usage: jambul"))
    }

    @Test(arguments: [true, false])
    func theCommandStillRunsWithoutConfirmedMonitoring(reply: Bool) async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "job-\(UUID().uuidString.prefix(8))")
        let socket = InputSocket(path: folder.appending(path: "l.sock").path, name: "test", lineLimit: LiveEvent.lineLimit) {
            [commands] in reply ? commands.receive($0, $1) : nil
        }
        try socket.start()
        defer {
            socket.stop()
            try? FileManager.default.removeItem(at: folder)
        }
        for _ in 0..<32 { try send(.start(id: UUID(), title: "Job"), from: UUID()) }
        if reply {
            // Test the wire reply without requiring the CI runner to meet the CLI's short deadline.
            let response = await Task.detached {
                guard let client = InputConnection(path: socket.path),
                      let line = LiveEvent.start(id: UUID(), title: "Overflow").line,
                      client.send(line) else { return nil as InputSocket.Reply? }
                return client.admission(timeoutMilliseconds: 2_000)
            }.value
            #expect(response == .full)
        }
        let task = Process()
        task.executableURL = Bundle.main.executableURL
        task.environment = ["JAMBUL_TEST_COMMAND_SOCKET": socket.path]
        let errors = Pipe()
        task.standardError = errors
        task.arguments = ["run", "--", "/bin/sh", "-c", "exit 17"]
        try task.run()
        try await waitUntil { !task.isRunning }
        let message = String(decoding: try errors.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
        #expect(message.contains("unconfirmed") || (reply && message.contains("32")))
        #expect(message.contains("Keep Awake"))
        #expect(task.terminationStatus == 17)
        #expect(commands.runs.count == 32)
        #expect(peeks.isEmpty)
    }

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
        // An echo proves cat has replaced the shell. Unlike a shell trap during `read`, TERM takes effect
        // without needing another line on stdin.
        let script = terminate ? """
            "$JAMBUL_CLI" progress 72
            exec /bin/cat
            """ : """
            trap ':' INT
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
            let ready = Data("ready\n".utf8)
            try input.fileHandleForWriting.write(contentsOf: ready)
            let reader = output.fileHandleForReading
            try await waitUntil {
                var event = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
                return poll(&event, 1, 0) > 0
            }
            try #require(reader.readData(ofLength: ready.count) == ready)
            task.terminate()
        } else {
            task.interrupt()
            try input.fileHandleForWriting.write(contentsOf: Data("stdin\n".utf8))
        }
        try await waitUntil { !task.isRunning }
        #expect(task.terminationReason == .exit)
        #expect(task.terminationStatus == (terminate ? 128 + SIGTERM : 7))
        try await waitUntil { !self.commands.isLive }
        #expect(peeks.count == 1)
        #expect(peeks.first?.subtitle == "Build")
        if !terminate {
            let data = try output.fileHandleForReading.readToEnd()
            #expect(data == Data("two words:stdin".utf8))
        }
    }
    #endif

    @Test func launchServicesArgumentsStillOpenTheApp() {
        for argument in ["-psn_0_12345", "-NSDocumentRevisionsDebugMode", "-ApplePersistenceIgnoreState"] {
            #expect(LiveCLI.isLaunchArgument(argument))
        }
        for argument in ["--version", "progess", "--unknown", "-v"] {
            #expect(!LiveCLI.isLaunchArgument(argument))
        }
    }

    @Test func theCommandFitsBesideTheNotchAndOnItsTab() throws {
        try send(.start(id: first, title: String(repeating: "W", count: 160)), from: first)
        try send(.start(id: second, title: "Test"), from: second)
        try send(.progress(id: first, percent: 100), from: reporter)
        try send(.start(id: reporter, title: "Failed"), from: reporter)
        try send(.finish(status: 99), from: reporter)
        let compact = NSHostingView(rootView: commands.compactTrailing).fittingSize
        #expect(compact.width <= commands.compactSlotWidth)
        let width = IslandLayout.expandedSize.width - 2 * IslandLayout.expandedContentInset
        let size = NSHostingView(rootView: commands.tab.frame(width: width)).fittingSize
        #expect(size.height <= 100)
    }
}
