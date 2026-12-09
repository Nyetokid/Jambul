import Foundation
import Testing
@testable import Jambul

@MainActor
private final class Clock {
    var now: Date

    init(_ now: Date) {
        self.now = now
    }
}

/// Stands in for jambul.web.id: it remembers each request and answers as told.
@MainActor
private final class FakeSite {
    var requests: [URL] = []
    var status = 200
    var body = #"{"latest":"0.9.0"}"#
    var failure: URLError?

    nonisolated func fetch(_ url: URL) async throws -> (Data, Int) {
        try await MainActor.run {
            requests.append(url)
            if let failure { throw failure }
            return (Data(body.utf8), status)
        }
    }

    /// The query of the last request, by name.
    var lastQuery: [String: String] {
        guard let url = requests.last,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return [:] }
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }
}

@MainActor
private final class PeekLog {
    var peeks: [Peek] = []
}

/// Whether the island would show a peek now, as a test sets it.
@MainActor
private final class Sight {
    var canShowPeeks = true
}

/// One defaults domain of their own, emptied for each test, as in PreferencesTests.
@MainActor
@Suite(.serialized)
struct UpdateCheckTests {
    private let suiteName = "JambulTests.UpdateCheck"
    private let activities = ActivityCenter()
    private let site = FakeSite()
    private let log = PeekLog()
    private let clock = Clock(Self.moment("2026-12-08T10:00:00Z"))

    private static func moment(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    private func withDefaults(_ body: (UserDefaults) async throws -> Void) async rethrows {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await body(defaults)
    }

    private func makeCheck(_ defaults: UserDefaults, endpoint: URL? = UpdateCheck.endpoint,
                           version: String = "0.8.0") -> UpdateCheck {
        activities.onPeek = { [log] in log.peeks.append($0) }
        return UpdateCheck(activities: activities, defaults: defaults, endpoint: endpoint, version: version,
                           macOS: "27.2.1", fetch: { [site] in try await site.fetch($0) }, now: { [clock] in clock.now })
    }

    /// Checks if due, and waits until the check is over.
    private func check(_ check: UpdateCheck) async throws {
        check.checkIfDue()
        try await waitUntil { !check.isChecking }
    }

    private var versionPeeks: [Peek] {
        log.peeks.filter { $0.source == UpdateCheck.peekSource && $0.topic == "version" }
    }

    @Test func asksOnceAUTCDayWithFlagsFromTheDayOfItsLastCheck() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            try await check(update)
            #expect(site.lastQuery == ["v": "0.8.0", "os": "27.2.1", "d": "2026-12-08", "new": "1", "w": "1", "m": "1"])
            #expect(site.requests.first?.absoluteString.hasPrefix("https://jambul.web.id/v1/check?") == true)

            try await check(update)
            clock.now = Self.moment("2026-12-08T23:59:59Z")
            try await check(update)
            #expect(site.requests.count == 1, "the same UTC day")

            clock.now = Self.moment("2026-12-09T00:00:01Z")
            try await check(update)
            #expect(site.requests.count == 2)
            #expect(site.lastQuery == ["v": "0.8.0", "os": "27.2.1", "d": "2026-12-09"], "the same week and month")

            clock.now = Self.moment("2026-12-14T08:00:00Z")
            try await check(update)
            #expect(site.lastQuery == ["v": "0.8.0", "os": "27.2.1", "d": "2026-12-14", "w": "1"], "Monday starts a week")

            clock.now = Self.moment("2026-12-28T08:00:00Z")
            try await check(update)
            clock.now = Self.moment("2027-01-01T08:00:00Z")
            try await check(update)
            #expect(site.lastQuery == ["v": "0.8.0", "os": "27.2.1", "d": "2027-01-01", "m": "1"],
                    "a new month, in the same ISO week across New Year")
        }
    }

    @Test func aDayIsAUTCDayWhereverTheMacIs() {
        #expect(UpdateCheck.day(of: Self.moment("2026-12-09T06:59:59+07:00")) == "2026-12-08")
        #expect(UpdateCheck.day(of: Self.moment("2026-12-09T07:00:00+07:00")) == "2026-12-09")
    }

    @Test func aFailedOrRefusedCheckIsAskedAgainWithTheSameFlags() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            site.failure = URLError(.notConnectedToInternet)
            try await check(update)
            site.failure = nil
            site.status = 502
            try await check(update)
            site.status = 200
            try await check(update)
            try await check(update)
            #expect(site.requests.count == 3)
            #expect(site.lastQuery["new"] == "1", "still this install's first counted check")
        }
    }

    @Test func oneCheckAtATime() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            update.checkIfDue()
            update.checkIfDue()
            try await waitUntil { !update.isChecking }
            #expect(site.requests.count == 1)
        }
    }

    @Test func turnedOffOrWithoutAnAddressItNeverAsks() async throws {
        try await withDefaults { defaults in
            defaults.set(false, forKey: UpdateCheck.enabledKey)
            let off = makeCheck(defaults)
            off.start()
            try await check(off)
            #expect(site.requests.isEmpty)
            #expect(log.peeks.isEmpty, "no notice either")
            #expect(off.newerVersion == nil)

            defaults.removeObject(forKey: UpdateCheck.enabledKey)
            let debugBuild = makeCheck(defaults, endpoint: nil)
            debugBuild.start()
            try await check(debugBuild)
            #expect(site.requests.isEmpty)
            #expect(log.peeks.isEmpty)
        }
    }

    @Test func aNewerVersionIsToldOnceItHasBeenSeen() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            var changes = 0
            update.onNewestChange = { changes += 1 }
            try await check(update)
            #expect(update.newerVersion == "0.9.0")
            #expect(changes == 1)
            #expect(versionPeeks.map(\.title) == ["Jambul 0.9.0 is out"])
            #expect(versionPeeks.first?.mascot == .newVersion)

            // Nobody saw it: the next day it comes again.
            clock.now = Self.moment("2026-12-09T08:00:00Z")
            try await check(update)
            #expect(versionPeeks.count == 2)
            #expect(changes == 1, "the newest version is the same")

            update.peekWasShown(try #require(versionPeeks.last))
            clock.now = Self.moment("2026-12-10T08:00:00Z")
            try await check(update)
            #expect(versionPeeks.count == 2, "seen")
            #expect(update.newerVersion == "0.9.0", "the menu still offers it")

            site.body = #"{"latest":"0.9.1"}"#
            clock.now = Self.moment("2026-12-11T08:00:00Z")
            try await check(update)
            #expect(versionPeeks.last?.title == "Jambul 0.9.1 is out")
            #expect(changes == 2)
        }
    }

    @Test func theVersionRunningOrAnOlderOneIsNotNews() async throws {
        try await withDefaults { defaults in
            site.body = #"{"latest":"0.8.0"}"#
            let update = makeCheck(defaults)
            try await check(update)
            #expect(update.newerVersion == nil)
            #expect(versionPeeks.isEmpty)

            let newer = makeCheck(defaults, version: "0.10.0")
            site.body = #"{"latest":"0.9.0"}"#
            clock.now = Self.moment("2026-12-09T08:00:00Z")
            try await check(newer)
            #expect(newer.newerVersion == nil, "0.10 is newer than 0.9")
            #expect(versionPeeks.isEmpty)
        }
    }

    @Test func anOddAnswerStillCountsButNamesNoVersion() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            for body in ["nonsense", #"{"latest":null}"#, #"{"latest":"0.9"}"#, #"{"latest":"<b>1.0.0</b>"}"#] {
                site.body = body
                try await check(update)
                clock.now = clock.now.addingTimeInterval(86_400)
            }
            #expect(site.requests.count == 4)
            #expect(site.lastQuery["new"] == nil, "each answer counted")
            #expect(update.newerVersion == nil)
            #expect(versionPeeks.isEmpty)
        }
    }

    @Test func theNoticeShowsOnceToNewAndUpdatedInstallsAlike() async throws {
        try await withDefaults { defaults in
            let first = makeCheck(defaults)
            first.start()
            try await waitUntil { !first.isChecking }
            let notices = log.peeks.filter { $0.topic == "notice" }
            #expect(notices.map(\.title) == ["Checking for updates daily"])
            #expect(notices.first?.mascot == .updateNotice)
            #expect(notices.first?.duration == UpdateCheck.noticePeekDuration)
            #expect(log.peeks.first?.topic == "notice", "before the news it explains")

            // Not seen yet: the next launch says it again.
            let second = makeCheck(defaults)
            second.start()
            #expect(log.peeks.filter { $0.topic == "notice" }.count == 2)

            second.peekWasShown(try #require(log.peeks.last { $0.topic == "notice" }))
            let third = makeCheck(defaults)
            third.start()
            #expect(log.peeks.filter { $0.topic == "notice" }.count == 2)
        }
    }

    @Test func anyWayOfWritingNoTurnsItOff() async {
        await withDefaults { defaults in
            for no: Any in ["0", "NO", "no", "false", false, 0] {
                defaults.set(no, forKey: UpdateCheck.enabledKey)
                #expect(!makeCheck(defaults).isEnabled, "\(no)")
            }
            for yes: Any in ["1", "YES", "true", true, 1] {
                defaults.set(yes, forKey: UpdateCheck.enabledKey)
                #expect(makeCheck(defaults).isEnabled, "\(yes)")
            }
            defaults.removeObject(forKey: UpdateCheck.enabledKey)
            #expect(makeCheck(defaults).isEnabled, "on unless set")
        }
    }

    @Test func newsOfAVersionWaitsForSomeoneToSeeTheIsland() async throws {
        try await withDefaults { defaults in
            let sight = Sight()
            sight.canShowPeeks = false
            activities.onCanShowPeeks = { sight.canShowPeeks }
            let update = makeCheck(defaults)
            // The Mac woke to its lock screen.
            try await check(update)
            #expect(update.newerVersion == "0.9.0")
            #expect(versionPeeks.isEmpty, "the island would drop it")

            sight.canShowPeeks = true
            update.peeksCanShowAgain()
            #expect(versionPeeks.map(\.title) == ["Jambul 0.9.0 is out"])
            update.peeksCanShowAgain()
            #expect(versionPeeks.count == 1, "told once")

            let fresh = makeCheck(defaults)
            fresh.peeksCanShowAgain()
            #expect(versionPeeks.count == 1, "nothing waited")
        }
    }

    @Test func theNoticeMustBeSeenSoTheNewsAfterItFollows() async throws {
        try await withDefaults { defaults in
            defaults.set("0.9.0", forKey: "updateCheck.latest")
            let update = makeCheck(defaults)
            update.start()
            try await waitUntil { !update.isChecking }
            let notice = try #require(log.peeks.first)
            #expect(notice.topic == "notice")
            #expect(notice.mustBeSeen, "it waits for someone to see it, and nothing cuts it short")
            #expect(versionPeeks.first?.mustBeSeen == false, "news of a version is not")
        }
    }

    @Test func aWakeWhileACheckWaitedAsksAgainIfThatCheckFails() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            site.failure = URLError(.timedOut)
            update.checkIfDue()
            update.checkIfDue()
            try await waitUntil { site.requests.count == 2 && !update.isChecking }
            #expect(site.requests.count == 2, "the wake asked again once the first failed")

            site.failure = nil
            clock.now = Self.moment("2026-12-09T08:00:00Z")
            update.checkIfDue()
            update.checkIfDue()
            try await waitUntil { !update.isChecking }
            #expect(site.requests.count == 3, "counted: the wake meanwhile needs nothing more")
        }
    }

    @Test func aCheckTheSiteRefusesWaitsForTheNextDay() async throws {
        try await withDefaults { defaults in
            let update = makeCheck(defaults)
            site.status = 404
            try await check(update)
            try await check(update)
            #expect(site.requests.count == 1, "not at every wake")

            site.status = 429
            clock.now = Self.moment("2026-12-09T08:00:00Z")
            try await check(update)
            try await check(update)
            #expect(site.requests.count == 3, "too many requests is worth asking again")

            site.status = 200
            try await check(update)
            #expect(site.requests.count == 4)
            #expect(site.lastQuery["new"] == "1", "nothing was counted before")
        }
    }

    @Test func versionsCompareByNumber() {
        #expect(UpdateCheck.isVersion("0.10.0", newerThan: "0.9.0"))
        #expect(UpdateCheck.isVersion("1.0.0", newerThan: "0.99.99"))
        #expect(!UpdateCheck.isVersion("0.9.0", newerThan: "0.9.0"))
        #expect(!UpdateCheck.isVersion("0.9.0", newerThan: "0.10.0"))
        #expect(UpdateCheck.cleanVersion("01.002.3") == "1.2.3")
        for odd in ["v1.0.0", "1.0", "1.0.0.0", " 1.0.0", "1.0.0\n", "1..0", "1000.0.0", ""] {
            #expect(UpdateCheck.cleanVersion(odd) == nil, "\(odd)")
        }
    }
}
