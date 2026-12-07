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
