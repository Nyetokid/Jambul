import Foundation
import Testing
@testable import Jambul

/// System warnings from sequences of readings, as macOS would report them, with a clock and a CPU load of the test's
/// own. What a warning names is answered at once, the same for every warning.
@MainActor
struct SystemActivityTests {
    private let activities = ActivityCenter()
    private let log = WarningLog()
    private let clock = TestClock()
    private let load = LoadScript()

    init() {
        activities.onPeek = { [log] in log.received($0) }
        activities.onWithdrawPeeks = { [log] _, topic in log.withdrawn.append(topic ?? "every topic") }
    }

    /// Each read of the load a minute later.
    private func minutesPass() {
        load.onRead = { [clock] in clock.now += 60 }
    }

    private func system(heat: SystemActivity.Heat = .nominal, memory: SystemActivity.Memory = .normal,
                        lookUp: @escaping @Sendable (SystemActivity.Topic) async -> SystemActivity.Details = {
                            testDetails($0)
                        }) -> SystemActivity {
        let system = SystemActivity(activities: activities, now: { [clock] in clock.now }, checkEvery: .milliseconds(1),
                                    readTicks: { [load] in load.next() }, lookUp: lookUp)
        log.isLive = { [weak system] in system?.isLive ?? false }
        system.update(heat: heat)
        system.update(memory: memory)
        log.withdrawn = []
        return system
    }

    /// Long enough for a warning that is coming to have come.
    private func letWarningsArrive() async throws {
        try await Task.sleep(for: .milliseconds(40))
    }

    // MARK: - Heat

    @Test func theFirstReadingIsOnlyAStartingPoint() async throws {
        let system = system(heat: .serious, memory: .warning)
        #expect(system.isLive)
        try await letWarningsArrive()
        #expect(log.peeks.isEmpty)
        system.update(heat: .critical)
        try await waitUntil { log.titles == ["Mac is too hot"] }
    }

    @Test func runningHotWarnsWithTheBusiestAppAndTheTemperature() async throws {
        let system = system()
        system.update(heat: .fair)
        system.update(heat: .serious)
        try await waitUntil { log.peeks.count == 1 }
        let peek = try #require(log.peeks.first)
        #expect(peek.title == "Mac is running hot")
        #expect(peek.subtitle == "Xcode uses the most CPU")
        #expect(peek.detail == SystemActivity.temperature(96))
        #expect(peek.emphasis == "hot")
        #expect(peek.mustBeSeen == false)
        #expect(peek.mascot == .runningHot)
        #expect(peek.duration == SystemActivity.peekDuration)
        #expect(system.isLive)
    }

    @Test func fairNeverWarns() async throws {
        let system = system()
        system.update(heat: .fair)
        system.update(heat: .nominal)
        system.update(heat: .fair)
        try await letWarningsArrive()
        #expect(log.peeks.isEmpty)
        #expect(!system.isLive)
    }

    /// The island goes straight to the warning rather than resting beside the notch a moment before it.
    @Test func theIslandRestsBesideTheNotchFromTheWarningOn() async throws {
        let system = system()
        system.update(heat: .serious)
        #expect(!system.isLive)
        try await waitUntil { log.peeks.count == 1 }
        #expect(log.liveAsPeeked == [true])
        #expect(system.isLive)
    }

    @Test func aWarningComesAgainOnlyAfterTenCalmMinutes() async throws {
        let system = system()
        system.update(heat: .serious)
        try await waitUntil { log.peeks.count == 1 }
        system.update(heat: .fair)
        clock.now += 9 * 60
        system.update(heat: .serious)
        try await letWarningsArrive()
        #expect(log.peeks.count == 1)
        // Hot again, so beside the notch again, though without a word.
        #expect(system.isLive)
        system.update(heat: .nominal)
        clock.now += 10 * 60
        system.update(heat: .serious)
        try await waitUntil { log.titles == ["Mac is running hot", "Mac is running hot"] }
    }

    @Test func tooHotMustBeSeenEvenRightAfterRunningHot() async throws {
        let system = system()
        system.update(heat: .serious)
        try await waitUntil { log.peeks.count == 1 }
        system.update(heat: .critical)
        try await waitUntil { log.peeks.count == 2 }
        let peek = try #require(log.peeks.last)
        #expect(peek.title == "Mac is too hot")
        #expect(peek.mustBeSeen)
        #expect(peek.priority == .system)
        #expect(peek.mascot == .tooHot)
        #expect(peek.duration == BatteryActivity.lowPeekDuration)
        // Back and forth between the two says nothing more.
        system.update(heat: .serious)
        system.update(heat: .critical)
        try await letWarningsArrive()
        #expect(log.peeks.count == 2)
    }

    @Test func coolingDownTakesBackAWarningNotYetShown() async throws {
        let system = system()
        system.update(heat: .serious)
        try await waitUntil { log.peeks.count == 1 }
        system.update(heat: .fair)
        #expect(log.withdrawn == ["heat"])
        #expect(!system.isLive)
    }

    @Test func aStepDownWhileItIsLookedUpSaysNothing() async throws {
        let system = system { topic in
            try? await Task.sleep(for: .milliseconds(30))
            return testDetails(topic)
        }
        system.update(heat: .serious)
        try await waitUntil { log.peeks.count == 1 }
        system.update(heat: .critical)
        system.update(heat: .serious)
        try await Task.sleep(for: .milliseconds(90))
        #expect(log.titles == ["Mac is running hot"])
    }

    @Test func aWarningThatEndsWhileItIsLookedUpNeverComes() async throws {
        let system = system { topic in
            try? await Task.sleep(for: .milliseconds(30))
            return testDetails(topic)
        }
        system.update(heat: .serious)
        system.update(heat: .fair)
        try await Task.sleep(for: .milliseconds(90))
        #expect(log.peeks.isEmpty)
        #expect(!system.isLive)
    }

    @Test func aLongAppNameLosesItsMiddle() {
        #expect(SystemActivity.shortName("Google Chrome") == "Google Chrome")
        #expect(SystemActivity.shortName("spotlightknowledged.updater") == "spotlightkn…ed.updater")
        #expect(SystemActivity.shortName("spotlightknowledged.updater", limit: 16) == "spotligh…updater")
    }

    @Test func theTabTakesTheColorOfWhatIsWrong() {
        let system = system()
        #expect(system.tabTint == nil)
        system.update(heat: .fair)
        #expect(system.tabTint == nil)
        system.update(memory: .warning)
        #expect(system.tabTint == .yellow)
        system.update(heat: .serious)
        #expect(system.tabTint == .orange)
        system.update(memory: .critical)
        #expect(system.tabTint == .red)
        system.update(memory: .normal)
        system.update(heat: .critical)
        #expect(system.tabTint == .red)
    }

    // MARK: - Memory

    /// macOS deals with memory running low on its own: only the tab shows it.
    @Test func memoryRunningLowDoesNotWarn() async throws {
        let system = system()
        system.update(memory: .warning)
        try await letWarningsArrive()
        #expect(log.peeks.isEmpty)
        #expect(!system.isLive)
        #expect(system.tabTint == .yellow)
    }

    @Test func runningOutOfMemoryMustBeSeenAndRestsBesideTheNotch() async throws {
        let system = system()
        system.update(memory: .warning)
        system.update(memory: .critical)
        try await waitUntil { log.peeks.count == 1 }
        let peek = try #require(log.peeks.first)
        #expect(peek.title == "Mac is out of memory")
        #expect(peek.subtitle == "Google Chrome uses \(SystemActivity.bytes(3_300_000_000))")
        #expect(peek.detail == SystemActivity.bytes(7_800_000_000))
        #expect(peek.mustBeSeen)
        #expect(peek.progress == 0.975)
        #expect(peek.mascot == .outOfMemory)
        #expect(peek.duration == BatteryActivity.lowPeekDuration)
        #expect(system.isLive)
        log.withdrawn = []
        system.update(memory: .normal)
        #expect(!system.isLive)
        #expect(log.withdrawn == ["memory"])
    }

    /// Low counts as calm, as fair does for heat: out of memory again after ten minutes of it is news again.
    @Test func runningOutOfMemoryWarnsAgainOnlyAfterTenCalmMinutes() async throws {
        let system = system()
        system.update(memory: .critical)
        try await waitUntil { log.peeks.count == 1 }
        system.update(memory: .warning)
        clock.now += 9 * 60
        system.update(memory: .critical)
        try await letWarningsArrive()
        #expect(log.peeks.count == 1)
        // Out of memory again, so beside the notch again, though without a word.
        #expect(system.isLive)
        system.update(memory: .warning)
        clock.now += 10 * 60
        system.update(memory: .critical)
        try await waitUntil { log.titles == ["Mac is out of memory", "Mac is out of memory"] }
    }

    /// Out of memory while nobody could see it, then only low: the must-see peek still waiting no longer holds.
    @Test func steppingDownFromOutOfMemoryTakesBackItsPeek() async throws {
        let system = system()
        system.update(memory: .critical)
        try await waitUntil { log.peeks.count == 1 }
        system.update(memory: .warning)
        #expect(log.withdrawn == ["memory"])
        #expect(!system.isLive)
    }

    @Test func runningOutOfMemoryGoesBeforeHeatBesideTheNotch() async throws {
        let system = system(heat: .serious)
        #expect(system.tint == .orange)
        system.update(memory: .critical)
        try await waitUntil { log.peeks.count == 1 }
        #expect(system.tint == .red)
    }

    // MARK: - Working hard

    @Test func theLoadIsReadOnlyOnceTheMacWarmsUp() async throws {
        let system = system()
        try await letWarningsArrive()
        #expect(load.reads == 0)
        system.update(heat: .fair)
        try await waitUntil { load.reads > 1 }
    }

    @Test func tenHeavyMinutesWarnThatTheMacIsWorkingHard() async throws {
        minutesPass()
        load.afterwards = 0.9
        let system = system()
        system.update(heat: .fair)
        try await waitUntil { log.peeks.count == 1 }
        let peek = try #require(log.peeks.first)
        #expect(peek.title == "Mac is working hard")
        #expect(peek.subtitle == "Xcode uses the most CPU")
        #expect(peek.mascot == .workingHard)
        #expect(peek.duration == SystemActivity.peekDuration)
        #expect(peek.detail == Duration.seconds(600).formatted(.units(allowed: [.minutes], width: .abbreviated)))
        #expect(!system.isLive)
        // It keeps watching for the load to ease off, and says it only once.
        let reads = load.reads
        try await waitUntil { load.reads > reads + 10 }
        #expect(log.peeks.count == 1)
    }

    @Test func theWatchStopsAsTheLoadEasesOff() async throws {
        load.minutes = [0.9, 0.9, 0.9, 0.3]
        load.afterwards = 0.9
        let system = system()
        // macOS slows the CPU and goes back to nominal while the load lasts; the watch carries on.
        system.update(heat: .fair)
        system.update(heat: .nominal)
        try await waitUntil { load.reads == 5 }
        try await letWarningsArrive()
        #expect(load.reads == 5)
        #expect(log.peeks.isEmpty)
    }

    /// The Mac stays warm throughout, so the light minutes don't end the watch.
    @Test func workingHardWarnsAgainOnlyAfterTenCalmMinutes() async throws {
        minutesPass()
        load.minutes = Array(repeating: 0.9, count: 10) + [0.3] + Array(repeating: 0.9, count: 10)
            + Array(repeating: 0.3, count: 10)
        load.afterwards = 0.9
        let system = system()
        system.update(heat: .fair)
        try await waitUntil { log.peeks.count == 1 }
        // A minute's rest, then ten more heavy minutes: nothing more.
        try await waitUntil { load.reads > 23 }
        #expect(log.peeks.count == 1)
        // Ten light minutes, then ten heavy: it warns again.
        try await waitUntil { log.peeks.count == 2 }
    }

    @Test func aLightMinuteWhileTheMacStaysWarmStartsTheCountOver() async throws {
        load.minutes = Array(repeating: 0.9, count: 9) + [0.3] + Array(repeating: 0.9, count: 10)
        let system = system()
        log.reads = { [load] in load.reads }
        system.update(heat: .fair)
        try await waitUntil { log.peeks.count == 1 }
        // Nine heavy minutes, a light one, then ten heavy: the warning comes with the twenty-first reading at the
        // earliest, the first being where the load starts from.
        #expect(log.readsAsPeeked.allSatisfy { $0 >= 21 })
    }

    @Test func sleepEndsTheWatchAndWakingStartsItAgainWhileWarm() async throws {
        load.afterwards = 0.9
        let system = system()
        system.update(heat: .fair)
        try await waitUntil { load.reads > 2 }
        system.macWillSleep()
        let asleep = load.reads
        try await letWarningsArrive()
        #expect(load.reads == asleep)
        system.macDidWake()
        try await waitUntil { load.reads > asleep + 2 }
        // No longer warm as it wakes: nothing to watch.
        system.macWillSleep()
        system.update(heat: .nominal)
        let reads = load.reads
        system.macDidWake()
        try await letWarningsArrive()
        #expect(load.reads == reads)
    }

    // MARK: - Turned off

    @Test func nothingWarnsWhileTurnedOff() async throws {
        let system = system()
        system.warns = false
        system.update(heat: .serious)
        system.update(memory: .critical)
        try await letWarningsArrive()
        #expect(log.peeks.isEmpty)
        #expect(!system.isLive)
        #expect(load.reads == 0)
        // What goes on as warnings are turned on is only a starting point.
        system.warns = true
        #expect(system.isLive)
        try await letWarningsArrive()
        #expect(log.peeks.isEmpty)
    }

    @Test func turningWarningsOffTakesBackTheirPeeks() async throws {
        let system = system(heat: .serious)
        system.warns = false
        #expect(log.withdrawn == ["every topic"])
        #expect(!system.isLive)
    }
}

/// What every test warning names: Xcode at 96 °C, or Google Chrome holding 3.3 GB of 8 GB with 7.8 GB in use.
private func testDetails(_ topic: SystemActivity.Topic) -> SystemActivity.Details {
    switch topic {
    case .heat, .busy:
        SystemActivity.Details(app: SystemReadings.App(name: "Xcode", amount: 1), temperature: 96)
    case .memory:
        SystemActivity.Details(app: SystemReadings.App(name: "Google Chrome", amount: 3_300_000_000),
                               memory: SystemReadings.Memory(used: 7_800_000_000, total: 8_000_000_000))
    }
}

@MainActor
private final class WarningLog {
    var peeks: [Peek] = []
    var withdrawn: [String] = []
    var isLive: (() -> Bool)?
    var reads: (() -> Int)?
    /// Whether the island rested beside the notch as each peek came.
    var liveAsPeeked: [Bool] = []
    /// How many times the load had been read as each peek came.
    var readsAsPeeked: [Int] = []

    var titles: [String] { peeks.map(\.title) }

    func received(_ peek: Peek) {
        peeks.append(peek)
        liveAsPeeked.append(isLive?() ?? false)
        readsAsPeeked.append(reads?() ?? 0)
    }
}

@MainActor
private final class TestClock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
}

/// The CPU's tick counts, a minute of load further on each read after the first.
@MainActor
private final class LoadScript {
    /// The share of the CPU busy in each minute, in order; past the end, `afterwards`.
    var minutes: [Double] = []
    var afterwards = 0.0
    var onRead: (() -> Void)?
    private(set) var reads = 0
    private var ticks = SystemReadings.Ticks(busy: 0, total: 0)

    func next() -> SystemReadings.Ticks {
        if reads > 0 {
            let load = reads - 1 < minutes.count ? minutes[reads - 1] : afterwards
            ticks.busy &+= UInt32(load * 1_000)
            ticks.total &+= 1_000
            onRead?()
        }
        reads += 1
        return ticks
    }
}
