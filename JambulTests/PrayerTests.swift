import AppKit
import SwiftUI
import Synchronization
import Testing
@testable import Jambul

private let region = PrayerRegion(province: "Jawa Barat", city: "Kota Bogor")!
private let east = PrayerRegion(province: "Papua", city: "Kota Jayapura")!
private let middle = PrayerRegion(province: "Sulawesi Selatan", city: "Kota Makassar")!

private func instant(_ text: String) -> Date {
    try! Date(text, strategy: .iso8601)
}

/// Synthetic times, identical on every day. Local midnight in WIB is 17:00 UTC the day before.
private func sample(_ key: PrayerMonth.Key) -> Data {
    let count = key.region.calendar.range(of: .day, in: .month, for: key.start)!.count
    let rows = (1...count).map { day in
        let date = String(format: "%04d-%02d-%02d", key.year, key.month, day)
        return """
        {"tanggal":\(day),"tanggal_lengkap":"\(date)","imsak":"04:50","subuh":"05:00","terbit":"06:10",
         "dhuha":"06:30","dzuhur":"12:00","ashar":"15:00","maghrib":"18:00","isya":"19:00"}
        """
    }
    return Data("""
    {"code":200,"data":{"provinsi":"\(key.region.province)","kabkota":"\(key.region.city)",
    "bulan":\(key.month),"tahun":\(key.year),"jadwal":[\(rows.joined(separator: ","))]}}
    """.utf8)
}

private actor Source {
    var requests: [URL] = []
    private var status = 200
    private var suspended: CheckedContinuation<Void, Never>?
    private var pauseNext = false
    private(set) var cancelled = false

    func pauseNextRequest() { pauseNext = true }
    func resumeRequest() { suspended?.resume(); suspended = nil }

    private var policy = "public, max-age=3600"

    func respond(_ code: Int, policy: String = "no-store") {
        status = code
        self.policy = policy
    }

    nonisolated var fetch: PrayerStore.Fetch { { try await self.response($0) } }

    private func response(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        requests.append(url)
        if pauseNext {
            pauseNext = false
            await withCheckedContinuation { suspended = $0 }
            cancelled = Task.isCancelled
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        let fields = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value!) })
        let place = PrayerRegion(province: fields["provinsi"]!, city: fields["kabkota"]!)!
        let date = place.calendar.date(from: DateComponents(year: Int(fields["tahun"]!), month: Int(fields["bulan"]!)))!
        let key = PrayerMonth.Key(region: place, containing: date)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                       headerFields: ["Cache-Control": policy, "Retry-After": "120"])!
        return (status == 200 ? sample(key) : Data(), response)
    }
}

struct PrayerMonthTests {
    @Test func directoryUsesOnlyRecognizedNamesAndEncodesTheProvince() async throws {
        let store = PrayerStore { url in
            let body: String
            if url.path.hasSuffix("/provinsi") {
                #expect(url.query == nil)
                body = #"{"code":200,"data":["Jawa Barat","Unknown","Bali","Bali"]}"#
            } else {
                #expect(url.absoluteString == "https://equran.id/api/v2/shalat/kabkota?provinsi=Jawa%20Barat")
                body = #"{"code":200,"data":["Kota Bogor","Kab. Bogor",""]}"#
            }
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        #expect(try await store.places(in: nil) == ["Bali", "Jawa Barat"])
        #expect(try await store.places(in: "Jawa Barat") == ["Kab. Bogor", "Kota Bogor"])
        await #expect(throws: PrayerStore.Failure.invalidRegion) { try await store.places(in: "Unknown") }
    }

    @Test func zonesAndCalendarBoundaries() throws {
        #expect(PrayerRegion(province: "Unknown", city: "Kota Bogor") == nil)
        #expect(PrayerRegion(province: "Jawa Barat", city: "\n") == nil)
        #expect(PrayerRegion.Zone(province: "Kalimantan Barat") == .wib)
        #expect(PrayerRegion.Zone(province: "Kalimantan Tengah") == .wib)
        #expect(PrayerRegion.Zone(province: "Kalimantan Utara") == .wita)
        #expect(PrayerRegion.Zone(province: "Bali") == .wita)
        #expect(PrayerRegion.Zone(province: "Maluku Utara") == .wit)
        let now = instant("2026-12-31T15:30:00Z")
        for (place, clock, label) in [(region, "2026-12-30T22:00:00Z", "WIB"),
                                      (middle, "2026-12-30T21:00:00Z", "WITA"),
                                      (east, "2026-12-31T20:00:00Z", "WIT")] {
            let key = PrayerMonth.Key(region: place, containing: now)
            let month = try PrayerMonth(data: sample(key), for: key)
            #expect(place.zone.label == label)
            #expect(month.events(on: now)?[1].time == instant(clock))
            #expect(month.events(on: key.next.start) == nil)
            #expect(key.next.year == 2027)
        }
    }

    @Test func theSkyFollowsTheSelectedCityEvenWhenTheMacIsElsewhere() throws {
        let now = instant("2026-12-14T10:30:00Z")
        func events(_ place: PrayerRegion) throws -> [PrayerEvent] {
            let key = PrayerMonth.Key(region: place, containing: now)
            let month = try PrayerMonth(data: sample(key), for: key)
            return try #require(month.events(on: now))
        }
        let west = try events(region)
        let withoutImsak = Array(west.dropFirst())
        #expect(PrayerSky.at(now, today: west) == .dusk)
        #expect(PrayerSky.at(now, today: withoutImsak) == .dusk)
        #expect(PrayerSky.at(now, today: try events(east)) == .night)
        #expect(PrayerSky.at(instant("2026-12-13T21:55:00Z"), today: withoutImsak) == .dawn)
        #expect(PrayerSky.at(instant("2026-12-14T05:00:00Z"), today: west) == .day)
    }

    @Test func completeLeapMonthOnly() throws {
        let leap = instant("2028-02-29T12:00:00Z")
        let key = PrayerMonth.Key(region: region, containing: leap)
        let data = sample(key)
        let month = try PrayerMonth(data: data, for: key)
        #expect(month.events(on: leap)?.map(\.kind) == PrayerEvent.Kind.allCases)
        #expect(month.events(on: leap)?.map(\.clock) == ["04:50", "05:00", "12:00", "15:00", "18:00", "19:00"])
        #expect(throws: PrayerMonth.Invalid.month) { try PrayerMonth(data: data, for: key.next) }
        #expect(throws: PrayerMonth.Invalid.month) {
            try PrayerMonth(data: data, for: .init(region: east, containing: leap))
        }
        let text = String(decoding: data, as: UTF8.self)
        for (old, new) in [("Kota Bogor", "Kab. Bogor"), ("Jawa Barat", "Bali"), ("200,", "400,"),
                           ("02-29", "02-28"), ("\"tanggal\":29", "\"tanggal\":28"), ("04:50", "04:51"),
                           ("06:10", "06:30"), ("18:00", "8:00"), ("18:00", "18:60"), ("19:00", "24:00"),
                           ("19:00", "19:00:00"), ("05:00", "05.00"), ("05:00", "05:0x")] {
            let changed = Data(text.replacingOccurrences(of: old, with: new).utf8)
            #expect(throws: (any Error).self) { try PrayerMonth(data: changed, for: key) }
        }
        let short = String(text.prefix(upTo: text.range(of: ",{", options: .backwards)!.lowerBound)) + "]}}"
        #expect(throws: PrayerMonth.Invalid.month) { try PrayerMonth(data: Data(short.utf8), for: key) }
    }

    @Test func cacheIsBoundToCityAndMonth() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = Source()
        let store = PrayerStore(directory: directory, fetch: source.fetch)
        let date = instant("2026-12-01T00:00:00Z")
        let key = PrayerMonth.Key(region: region, containing: date)
        _ = try await store.month(key, now: { date })
        _ = try await store.month(key.next, now: { date })
        let reopened = PrayerStore(directory: directory, fetch: source.fetch)
        _ = try await reopened.month(key, now: { date + 3599 })
        #expect(await source.requests.count == 2)
        let url = try #require(await source.requests.first)
        #expect(url.absoluteString == "https://equran.id/api/v2/shalat?provinsi=Jawa%20Barat&kabkota=Kota%20Bogor&bulan=12&tahun=2026")
        #expect(await reopened.saved(key.next)?.key == key.next)
        #expect(await reopened.saved(.init(region: east, containing: date)) == nil)
        #expect(await reopened.saved(key.next.next) == nil)
        await source.respond(503)
        await #expect(throws: PrayerStore.Failure.unavailable) { try await reopened.month(key, now: { date + 3600 }) }
        #expect(await reopened.saved(key)?.key == key)
        await source.respond(200)
        _ = try await reopened.month(key, now: { date + 3601 })
        #expect(await reopened.saved(key) == nil)
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            try Data("bad cache".utf8).write(to: file)
        }
        #expect(await reopened.saved(key.next) == nil)
    }

    @Test func rateLimitAlsoStopsTheNextMonth() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let source = Source()
        let now = Date.now
        let clock = Mutex(now)
        let store = PrayerStore(directory: directory, fetch: { url in
            clock.withLock { $0 += 15 }
            return try await source.fetch(url)
        })
        let key = PrayerMonth.Key(region: region, containing: now)
        await source.respond(429)
        let read: @Sendable () -> Date = { clock.withLock { $0 } }
        await #expect(throws: PrayerStore.Failure.rateLimited) { try await store.month(key, now: read) }
        await source.respond(200)
        clock.withLock { $0 += 119 }
        await #expect(throws: PrayerStore.Failure.rateLimited) { try await store.month(key.next, now: read) }
        clock.withLock { $0 = now + 135 }
        _ = try await store.month(key, now: read)
        #expect(await source.requests.count == 2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

@MainActor
struct PrayerActivityTests {
    @MainActor private final class Probe {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let source = Source()
        var date = instant("2026-12-01T04:45:00+07:00")
        var visible = true
        var immediate = true
        var reminders: [PrayerActivity.Reminder] = []
        var sounds = 0
        var withdrawals = 0

        func activity() -> PrayerActivity {
            PrayerActivity(store: PrayerStore(directory: directory, fetch: source.fetch), now: { self.date },
                           canShow: { self.visible }, announce: {
                self.reminders.append($0)
                return self.immediate
            }, withdraw: { self.withdrawals += 1 }, playSound: { self.sounds += 1 })
        }

        deinit { try? FileManager.default.removeItem(at: directory) }
    }

    @Test func fastingCountdownHandsOverToSubuh() async throws {
        let probe = Probe()
        let activity = probe.activity()
        #expect(activity.deadline == nil)
        #expect(await probe.source.requests.isEmpty)
        probe.date -= 601
        activity.configure(.init(region: region, countdown: .fifteen, fasting: true, sound: true))
        try await waitUntil { !activity.isLoading }
        #expect(activity.today.count == 6)
        #expect(activity.countdown == nil)
        #expect(activity.deadline == probe.date + 1)
        probe.date += 1
        activity.checkTime()
        #expect(activity.countdown?.kind == .imsak)
        #expect(activity.countdown?.minutesLeft(at: probe.date) == 15)
        probe.date += 899.9
        activity.checkTime()
        #expect(activity.countdown?.minutesLeft(at: probe.date) == 1)
        #expect(probe.reminders.isEmpty)
        probe.date += 0.1
        activity.checkTime()
        #expect(activity.countdown?.kind == .subuh)
        #expect(activity.countdown?.minutesLeft(at: probe.date) == 10)
        #expect(probe.reminders.map(\.event.kind) == [.imsak])
        #expect(probe.sounds == 1)
        probe.immediate = false
        probe.date += 600
        activity.checkTime()
        #expect(probe.reminders.map(\.event.kind) == [.imsak, .subuh])
        #expect(probe.withdrawals == 1)
        #expect(probe.sounds == 1)
        #expect(activity.countdown == nil)
        #expect(activity.deadline == probe.date + 600)
        probe.date += 600
        activity.checkTime()
        #expect(probe.withdrawals == 2)
        activity.configure(nil)
        #expect(activity.today.isEmpty && activity.next == nil && activity.deadline == nil)
    }

    @Test(arguments: [599, 600]) func wakeAndUnlock(_ seconds: Int) async throws {
        let probe = Probe()
        let activity = probe.activity()
        activity.configure(.init(region: region, sound: true))
        try await waitUntil { !activity.isLoading }
        activity.willSleep()
        #expect(activity.deadline == nil)
        probe.date = instant("2026-12-01T15:00:00+07:00") + Double(seconds)
        activity.checkTime()
        #expect(probe.reminders.isEmpty)
        probe.visible = false
        activity.didWake()
        try await waitUntil { !activity.isLoading }
        #expect(probe.reminders.isEmpty)
        probe.visible = true
        activity.peeksCanShowAgain()
        activity.peeksCanShowAgain()
        #expect(probe.reminders.map(\.event.kind) == (seconds == 599 ? [.ashar] : []))
        #expect(probe.sounds == 0)
        activity.configure(nil)
    }

    @Test func changesNeverReplayAndIftarIsMaghrib() async throws {
        let probe = Probe()
        let activity = probe.activity()
        probe.date = instant("2026-12-01T05:00:01+07:00")
        activity.configure(.init(region: region, countdown: .off, sound: true))
        try await waitUntil { !activity.isLoading }
        #expect(probe.reminders.isEmpty)
        #expect(activity.today.count == 5)
        probe.date = instant("2026-12-01T12:01:00+07:00")
        activity.clockDidChange()
        #expect(probe.reminders.isEmpty)
        probe.date = instant("2026-12-01T17:59:00+07:00")
        activity.configure(.init(region: region, countdown: .off, fasting: true))
        #expect(activity.countdown == nil)
        #expect(activity.deadline == probe.date + 60)
        probe.date += 60
        activity.checkTime()
        #expect(probe.reminders.first?.isIftar == true)
        #expect(probe.sounds == 0)
        probe.date -= 60
        activity.clockDidChange()
        activity.configure(.init(region: region))
        probe.date += 60
        activity.checkTime()
        #expect(probe.reminders.map(\.event.kind) == [.maghrib])
        activity.configure(.init(region: east))
        #expect(activity.today.isEmpty && activity.countdown == nil)
        try await waitUntil { !activity.isLoading }
        #expect(activity.next?.kind == .subuh)
        #expect(probe.reminders.count == 1)
        activity.configure(nil)
    }

    @Test func offlineNewYearUsesTomorrowInTheCity() async throws {
        let probe = Probe()
        probe.date = instant("2026-12-31T14:55:00Z")
        let activity = probe.activity()
        activity.configure(.init(region: east))
        try await waitUntil { !activity.isLoading }
        activity.configure(nil)
        await probe.source.respond(503)
        probe.date += 60
        let reopened = probe.activity()
        reopened.configure(.init(region: east))
        try await waitUntil { !reopened.isLoading }
        #expect(reopened.next?.time == instant("2026-12-31T20:00:00Z"))
        #expect(reopened.deadline == instant("2026-12-31T15:00:00Z"))
        probe.date += 240
        reopened.checkTime()
        try await waitUntil { !reopened.isLoading }
        #expect(reopened.today.first == reopened.next)
        #expect(reopened.deadline == instant("2026-12-31T19:50:00Z"))
        #expect(probe.reminders.isEmpty)
        reopened.configure(nil)
    }

    @Test func clockJumpBeforeTheClockNotificationDoesNotRing() async throws {
        let probe = Probe()
        let activity = probe.activity()
        activity.configure(.init(region: region, sound: true))
        try await waitUntil { !activity.isLoading }
        let countdownStart = try #require(activity.deadline)
        probe.date = countdownStart + 600.5
        activity.timerFired(expected: countdownStart)
        #expect(probe.reminders.isEmpty && probe.sounds == 0)
        #expect(activity.next?.kind == .dzuhur)
        activity.configure(nil)
    }

    @Test func changingCountdownWhileHiddenKeepsThePendingReminder() async throws {
        let probe = Probe()
        let activity = probe.activity()
        activity.configure(.init(region: region, sound: true))
        try await waitUntil { !activity.isLoading }
        probe.visible = false
        probe.date += 900
        activity.checkTime()
        probe.date += 240
        activity.configure(.init(region: region, countdown: .off, sound: true))
        probe.visible = true
        activity.peeksCanShowAgain()
        #expect(probe.reminders.map(\.event.kind) == [.subuh])
        #expect(probe.sounds == 0)
        activity.configure(nil)
    }

    @Test func noCurrentMonthDoesNotOfferTomorrowAsTheNextPrayer() async throws {
        let probe = Probe()
        probe.date = instant("2026-12-31T04:45:00+07:00")
        let store = PrayerStore(directory: probe.directory, fetch: probe.source.fetch)
        let key = PrayerMonth.Key(region: region, containing: probe.date)
        _ = try await store.month(key.next)
        await probe.source.respond(503)
        let activity = probe.activity()
        activity.configure(.init(region: region))
        try await waitUntil { !activity.isLoading }
        #expect(activity.today.isEmpty)
        #expect(activity.next == nil)
        #expect(activity.countdown == nil)
        #expect(activity.deadline == key.next.start)
        activity.configure(nil)
    }

    @Test func wakingInANewMonthWaitsForTheSchedule() async throws {
        let probe = Probe()
        let activity = probe.activity()
        activity.configure(.init(region: region, sound: true))
        try await waitUntil { !activity.isLoading }
        activity.willSleep()
        probe.date = instant("2027-02-01T05:02:00+07:00")
        activity.didWake()
        try await waitUntil { !activity.isLoading }
        #expect(probe.reminders.map(\.event.kind) == [.subuh])
        #expect(probe.sounds == 0)
        activity.configure(nil)
    }

    @Test(arguments: [true, false]) func aLateDownloadCannotRestoreThePreviousCity(disable: Bool) async throws {
        let probe = Probe()
        let activity = probe.activity()
        await probe.source.pauseNextRequest()
        activity.configure(.init(region: region))
        let limit = ContinuousClock.now + .seconds(2)
        while await probe.source.requests.isEmpty, ContinuousClock.now < limit { await Task.yield() }
        try #require(await probe.source.requests.count == 1)
        activity.configure(disable ? nil : .init(region: east))
        await probe.source.resumeRequest()
        try await waitUntil { !activity.isLoading }
        let end = ContinuousClock.now + .seconds(2)
        while await !probe.source.cancelled, ContinuousClock.now < end { await Task.yield() }
        #expect(await probe.source.cancelled)
        #expect(probe.reminders.isEmpty)
        #expect(activity.next?.kind == (disable ? nil : .dzuhur))
        #expect(await probe.source.requests.count == (disable ? 1 : 3))
        let reopened = PrayerStore(directory: probe.directory, fetch: probe.source.fetch)
        #expect(await reopened.saved(.init(region: region, containing: probe.date)) == nil)
        activity.configure(nil)
    }

    @Test func missingRegionStopsWorkUntilReselected() async throws {
        let probe = Probe()
        await probe.source.respond(404)
        let activity = probe.activity()
        activity.configure(.init(region: region))
        try await waitUntil { !activity.isLoading }
        #expect(activity.needsRegion)
        #expect(activity.deadline == nil && activity.next == nil && activity.today.isEmpty)
        #expect(await probe.source.requests.count == 1)
        await probe.source.respond(200)
        activity.configure(.init(region: region, sound: true))
        #expect(activity.needsRegion && !activity.isLoading)
        activity.configure(.init(region: middle))
        try await waitUntil { !activity.isLoading }
        #expect(!activity.needsRegion)
        #expect(activity.next?.kind == .dzuhur)
        activity.configure(nil)
    }
}

@MainActor
@Suite(.serialized)
final class PrayerIslandTests {
    private static let suite = "JambulTests.Prayer"
    private let defaults = UserDefaults(suiteName: PrayerIslandTests.suite)!
    private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let source = Source()
    private let center = ActivityCenter()
    private let preferences: Preferences
    // Use tomorrow so a reminder's absolute expiry stays in the future on the island's wall clock.
    private var date = region.calendar.startOfDay(for: Date.now + 86400) + 295 * 60
    private var sounds = 0
    private var shown = 0
    private var resumed = 0
    private var pendingUpdate = false
    private let model: IslandModel
    private var prayer: PrayerActivity!

    init() {
        defaults.removePersistentDomain(forName: Self.suite)
        preferences = Preferences(defaults: defaults)
        center.register(HomeActivity(activities: center))
        let notch = NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33)
        model = IslandModel(notch: notch, activities: center)
        model.showsMascot = false
        center.onPeekShown = { [weak self] _ in self?.shown += 1 }
        center.onPeeksCanShowAgain = { [weak self] in
            guard let self else { return }
            resumed += 1
            if pendingUpdate {
                center.peek(Peek(symbol: "gift", tint: .mint, title: "Update", duration: .seconds(8), source: "update"))
            }
        }
        prayer = model.installPrayer(preferences: preferences,
                                     store: PrayerStore(directory: directory, fetch: source.fetch),
                                     now: { [weak self] in self?.date ?? .now }, playSound: { [weak self] in self?.sounds += 1 })
    }

    isolated deinit {
        prayer?.configure(nil)
        defaults.removePersistentDomain(forName: Self.suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func enable() async throws {
        preferences.prayer.enabled = true
        preferences.prayer.sound = true
        preferences.prayer.region = region
        try await waitUntil { !self.prayer.isLoading && self.model.presentation == .compact }
    }

    @Test func selectionAndVisibilitySurviveOnlyWhileEnabled() async throws {
        #expect(preferences.prayer == PrayerPreferences())
        #expect(model.installPrayer(preferences: preferences) === prayer)
        #expect(model.tabs.map(\.id) == ["home"])
        preferences.prayer.enabled = true
        #expect(prayer.deadline == nil)
        #expect(await source.requests.isEmpty)
        try await enable()
        #expect(model.tabs.map(\.id) == ["home", "prayer"])
        #expect(model.activity?.id == prayer.id)
        #expect(Preferences(defaults: defaults).prayer == preferences.prayer)
        model.clicked()
        model.selectTab(prayer.id)
        #expect(model.selectedTab == prayer.id)
        date += 300
        prayer.checkTime()
        #expect(prayer.recent?.kind == .subuh)
        #expect(model.presentation == .expanded && sounds == 0)
        preferences.prayer.enabled = false
        #expect(model.presentation == .expanded && model.selectedTab == "home")
        #expect(model.tabs.count == 1 && prayer.deadline == nil)
        let restored = Preferences(defaults: defaults)
        #expect(restored.prayer.region == region && restored.prayer.settings == nil)
        model.clicked()
        #expect(shown == 0)
    }

    @Test func theTabMarksIftarAtMaghribWhileFasting() {
        let maghrib = PrayerEvent(kind: .maghrib, time: date, clock: "18:00")
        for fasting in [false, true] {
            let schedule = PrayerSchedule(region: region, today: [maghrib], next: nil, recent: maghrib, fasting: fasting)
            #expect(schedule.slotLabel(maghrib) == (fasting ? "Iftar" : "Maghrib"))
        }
    }

    @Test func aDepartureDoesNotDelayOrSilenceAPrayerReminder() async throws {
        try await enable()
        let awake = KeepAwakeActivity(activities: center, defaults: defaults, bootSession: nil, holdsScreen: false)
        let commands = CommandActivity(activities: center, keepAwake: awake)
        let id = UUID()
        commands.receive(id, LiveEvent.start(id: id, title: "Build").line)
        try await waitUntil { self.model.peek?.isCommandDeparture == true }
        date += 300
        prayer.checkTime()
        #expect(model.peek?.source == PrayerActivity.source)
        #expect(sounds == 1)
    }

    @Test func onlyAnImmediatePeekMakesSound() async throws {
        try await enable()
        date += 300
        prayer.checkTime()
        #expect(model.peek?.title == "Subuh" && model.peek?.detail == "05:00 WIB")
        #expect(model.peek?.subtitle == region.city && model.peek?.mustBeSeen == false)
        #expect(shown == 1 && sounds == 1)
        preferences.prayer.enabled = false
        #expect(model.presentation != .peek)
        center.peeksCanShowAgain()
        #expect(resumed == 1 && sounds == 1)
    }

    @Test func timerKeepsItsTurnAndAQueuedReminderCanBeWithdrawn() async throws {
        try await enable()
        center.peek(Peek(symbol: "timer", tint: .orange, title: "Timer done", mustBeSeen: true,
                         source: "timer", priority: .system))
        date += 300
        prayer.checkTime()
        #expect(model.peek?.source == "timer" && sounds == 0)
        preferences.prayer.enabled = false
        model.clicked()
        model.clicked()
        #expect(model.presentation != .peek && shown == 1)
    }

    @Test func hiddenUntilUnlockAndNoSound() async throws {
        try await enable()
        model.islandWentOutOfSight()
        date += 899
        prayer.checkTime()
        #expect(shown == 0)
        model.visibilityMayHaveChanged()
        try await waitUntil { self.shown == 1 }
        #expect(resumed == 1 && model.peek?.title == "Subuh" && sounds == 0)
    }

    @Test func aVisibleTabClearsNewsQueuedBehindABatteryWarning() async throws {
        try await enable()
        center.peek(Peek(symbol: "battery.0percent", tint: .red, title: "Battery", mustBeSeen: true,
                         source: "battery", priority: .system))
        date += 300
        prayer.checkTime()
        #expect(model.peek?.source == "battery")
        model.clicked()
        model.selectTab(prayer.id)
        #expect(prayer.recent?.kind == .subuh)
        model.clicked()
        #expect(model.presentation != .peek && shown == 1 && sounds == 0)
    }

    @Test func aReminderBehindARequestStaysSilentWhenShown() async throws {
        try await enable()
        center.peek(Peek(symbol: "questionmark", tint: .yellow, title: "Needs you", mustBeSeen: true,
                         source: "agent", topic: "request", priority: .request))
        date += 300
        prayer.checkTime()
        #expect(model.peek?.source == "agent" && sounds == 0)
        center.resolvePeek(from: "agent", topic: "request")
        #expect(model.peek?.source == prayer.id && shown == 2 && sounds == 0)
    }

    @Test func updateAndLateReminderTakeTurnsOnUnlock() async throws {
        try await enable()
        model.islandWentOutOfSight()
        date += 450
        prayer.checkTime()
        pendingUpdate = true
        model.visibilityMayHaveChanged()
        try await waitUntil { self.resumed == 1 }
        #expect(model.peek?.source == "update")
        model.clicked()
        model.clicked()
        #expect(model.peek?.source == prayer.id && model.presentation == .peek)
        #expect(shown == 2 && sounds == 0)
    }

    @Test func aWaitingReminderSurvivesLockBehindARequest() async throws {
        try await enable()
        center.peek(Peek(symbol: "questionmark", tint: .yellow, title: "Needs you", mustBeSeen: true,
                         source: "agent", topic: "request", priority: .request))
        date += 300
        prayer.checkTime()
        model.islandWentOutOfSight()
        model.visibilityMayHaveChanged()
        center.resolvePeek(from: "agent", topic: "request")
        #expect(model.presentation == .peek && model.peek?.source == prayer.id && sounds == 0)
    }

    @Test func aQueuedReminderWaitsUntilFullScreenEnds() async throws {
        try await enable()
        model.clicked()
        date += 300
        prayer.checkTime()
        model.isHidden = true
        model.reset()
        #expect(model.isResting && shown == 0)
        model.isHidden = false
        try await waitUntil { self.shown == 1 }
        #expect(model.peek?.source == prayer.id && sounds == 0)
    }

    @Test func aHeldRequestDoesNotSpendTheRemindersTime() async throws {
        model.isPointerOnIsland = { true }
        center.peek(Peek(symbol: "questionmark", tint: .yellow, title: "Needs you", duration: .milliseconds(10),
                         mustBeSeen: true, source: "agent", topic: "request", priority: .request))
        model.pointer(.island, isInside: true)
        center.peek(Peek(symbol: "clock", tint: .mint, title: "Reminder", duration: .milliseconds(10),
                         expiresAt: Date.now + 600, source: "prayer"))
        try await Task.sleep(for: .milliseconds(100))
        center.resolvePeek(from: "agent", topic: "request")
        #expect(model.peek?.source == "prayer" && shown == 2)
        model.pointer(.island, isInside: false)
    }

    @Test func turningOffDuringHoverRemovesThePeekButKeepsTheIsland() async throws {
        try await enable()
        date += 300
        prayer.checkTime()
        model.hoverIntent = .seconds(2)
        model.pointer(.island, isInside: true)
        preferences.prayer.enabled = false
        #expect(model.presentation == .lifted)
        model.pointer(.island, isInside: false)
    }

    @Test func corruptSavedSelectionDoesNotEnablePrayer() {
        defaults.set(Data("not a region".utf8), forKey: "prayer")
        #expect(Preferences(defaults: defaults).prayer == PrayerPreferences())
    }
}
