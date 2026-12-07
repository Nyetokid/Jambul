import Darwin
import Foundation
import Testing
@testable import Jambul

/// How readings of the Mac are put together.
struct SystemReadingsTests {
    @Test(arguments: [
        ("/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/143.0/"
            + "Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
         "Google Chrome"),
        ("/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend",
         "Xcode"),
        ("/Users/you/.local/share/claude/versions/2.1.337", "claude"),
        ("/opt/homebrew/bin/node", "node"),
    ])
    func appsAreNamedByTheOutermostAppTheyBelongTo(path: String, name: String) {
        #expect(SystemReadings.appName(path: path) == name)
    }

    @Test func memoryInUseCountsAsActivityMonitorDoes() {
        var stats = vm_statistics64_data_t()
        stats.internal_page_count = 1_000
        stats.purgeable_count = 100
        stats.wire_count = 500
        stats.compressor_page_count = 200
        // Cached files and free pages don't count.
        stats.external_page_count = 3_000
        stats.free_count = 50
        #expect(SystemReadings.inUse(stats, pageSize: 16_384) == 1_600 * 16_384)
    }

    @Test func theLoadComesFromTicksEvenAsTheyWrapAround() {
        let earlier = SystemReadings.Ticks(busy: .max - 9, total: .max - 79)
        let later = SystemReadings.Ticks(busy: 10, total: 20)
        #expect(later.load(since: earlier) == 0.2)
        #expect(later.load(since: later) == nil)
    }

    /// Chrome's helpers each did less than Xcode, but more together; and the busiest has to keep a quarter of a core
    /// busy to be named at all.
    @Test func theBusiestAppAddsUpItsProcessesAndHasToBeBusy() {
        let names: [pid_t: String] = [1: "Google Chrome", 2: "Google Chrome", 3: "Xcode", 4: ""]
        let before: [pid_t: UInt64] = [1: 0, 2: 0, 3: 0, 4: 0]
        let after: [pid_t: UInt64] = [1: Self.mach(0.2), 2: Self.mach(0.2), 3: Self.mach(0.35), 4: Self.mach(0.9)]
        let busiest = SystemReadings.busiestApp(from: before, to: after, over: 1) { names[$0] ?? "" }
        #expect(busiest?.name == "Google Chrome")
        #expect(SystemReadings.busiestApp(from: before, to: after, over: 2) { names[$0] ?? "" } == nil)
    }

    /// A process that started between the readings used all its CPU time in between, like a build's compiler jobs.
    @Test func aProcessThatStartedInBetweenCounts() {
        let names: [pid_t: String] = [1: "Google Chrome", 2: "Xcode"]
        let busiest = SystemReadings.busiestApp(from: [1: 0], to: [1: Self.mach(0.3), 2: Self.mach(0.4)], over: 1) {
            names[$0] ?? ""
        }
        #expect(busiest?.name == "Xcode")
    }

    /// `seconds` of CPU time in Mach time units.
    private static func mach(_ seconds: Double) -> UInt64 {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return UInt64(seconds * 1e9 * Double(timebase.denom) / Double(timebase.numer))
    }

    @Test func theTabsSamplerHasALoadFromItsSecondReading() async throws {
        let sampler = SystemSampler()
        let first = await sampler.read()
        #expect(first.load == nil)
        #expect(first.memory != nil)
        #expect(first.disk.map { $0.free > 0 && $0.total >= $0.free } == true)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await sampler.read().load != nil)
    }

    @Test func everyReadingWorksOnThisMac() async throws {
        let memory = try #require(SystemReadings.memory())
        #expect(memory.total == ProcessInfo.processInfo.physicalMemory)
        #expect(memory.used > 0 && memory.used <= memory.total)
        #expect(SystemReadings.ticks() != nil)
        #expect(SystemReadings.largestApp() != nil)
        _ = await SystemReadings.busiestApp(over: .milliseconds(50))
        // A Mac without die sensors, like a virtual one, has no temperature to read.
        if let celsius = SystemReadings.cpuTemperature() {
            #expect((10...130).contains(celsius))
        }
    }
}
