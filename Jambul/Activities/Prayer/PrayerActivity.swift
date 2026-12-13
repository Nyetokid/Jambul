import AppKit
import Observation

/// The city's day, not the Mac's. The island supplies visibility and returns true only for an immediately shown peek.
@MainActor
@Observable
final class PrayerActivity: NSObject {
    struct Settings: Equatable {
        enum Countdown: Int, Codable { case off = 0, five = 5, ten = 10, fifteen = 15 }
        let region: PrayerRegion
        var countdown: Countdown = .ten
        var fasting = false
        var sound = false
    }

    struct Reminder {
        let event: PrayerEvent
        let region: PrayerRegion
        let isIftar: Bool
        var expires: Date { event.time.addingTimeInterval(600) }
    }

    private struct Visit: Hashable {
        let region: PrayerRegion
        let day: Date
        let kind: PrayerEvent.Kind
    }

    private(set) var settings: Settings?
    private(set) var today: [PrayerEvent] = []
    private(set) var next: PrayerEvent?
    private(set) var countdown: PrayerEvent?
    private(set) var needsRegion = false
    @ObservationIgnored private(set) var deadline: Date?
    private(set) var isLoading = false
    private(set) var recent: PrayerEvent?
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored let store: PrayerStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let canShow: () -> Bool
    @ObservationIgnored private let announce: (Reminder) -> Bool
    @ObservationIgnored private let withdraw: () -> Void
    @ObservationIgnored private let playSound: () -> Void
    @ObservationIgnored private var months: [PrayerMonth.Key: PrayerMonth] = [:]
    @ObservationIgnored private var requested: PrayerMonth.Key?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var wakeUp: Task<Void, Never>?
    @ObservationIgnored private var asleep = false
    @ObservationIgnored private var checkedThrough = Date.distantPast
    @ObservationIgnored private var visits: Set<Visit> = []
    @ObservationIgnored private var expires: Date?

    init(store: PrayerStore, now: @escaping () -> Date = Date.init, canShow: @escaping () -> Bool,
         announce: @escaping (Reminder) -> Bool, withdraw: @escaping () -> Void, playSound: @escaping () -> Void) {
        self.store = store
        self.now = now
        self.canShow = canShow
        self.announce = announce
        self.withdraw = withdraw
        self.playSound = playSound
        super.init()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(clockChanged),
                                               name: .NSSystemClockDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(zoneChanged),
                                               name: .NSSystemTimeZoneDidChange, object: nil)
    }

    func configure(_ value: Settings?, reselected: Bool = false) {
        guard value != settings || needsRegion else { return }
        if needsRegion, value?.region == settings?.region, !reselected {
            settings = value
            return
        }
        if let value, value.region == settings?.region, value.fasting == settings?.fasting, !needsRegion {
            settings = value
            checkTime(silent: true)
            return
        }
        if value?.region != settings?.region || needsRegion {
            cancelLoad()
            months.removeAll()
        }
        settings = value
        needsRegion = false
        resetClock()
    }

    private func resetClock() {
        checkedThrough = now()
        clearReminder()
        today = []
        next = nil
        countdown = nil
        checkTime(silent: true)
    }

    private func clearReminder() {
        if expires != nil { withdraw() }
        expires = nil
        recent = nil
    }

    private func cancelLoad() {
        loading?.cancel()
        loading = nil
        isLoading = false
        requested = nil
    }

    /// Refresh on a new city month or an explicit retry, never on a repeating timer.
    func refresh() {
        guard settings != nil, !needsRegion, !asleep, !isLoading else { return }
        requested = nil
        checkTime(silent: true)
    }

    private func load(_ key: PrayerMonth.Key) {
        cancelLoad()
        let keys = [key, key.next]
        months = months.filter { keys.contains($0.key) }
        requested = key
        isLoading = true
        loading = Task { [weak self, store] in
            // Make both saved months available before waiting on either network request.
            for month in keys {
                let saved = await store.saved(month)
                guard !Task.isCancelled, let self else { return }
                if let saved, self.months[month] == nil { self.months[month] = saved }
            }
            self?.checkTime(silent: true)
            for month in keys {
                guard !Task.isCancelled else { return }
                do {
                    let result = try await store.month(month)
                    guard !Task.isCancelled, let self else { return }
                    self.months[month] = result
                    self.checkTime(silent: true)
                } catch {
                    guard !Task.isCancelled, let self else { return }
                    if case PrayerStore.Failure.invalidRegion = error, month == key {
                        self.needsRegion = true
                        self.months.removeAll()
                        self.resetClock()
                        break
                    }
                    if case PrayerStore.Failure.rateLimited = error { break }
                    // Keep a validated local copy through an outage. Never substitute a different month.
                }
            }
            if !Task.isCancelled { self?.isLoading = false }
        }
    }

    @objc func willSleep() {
        asleep = true
        cancelLoad()
        schedule(nil)
    }

    @objc func didWake() {
        asleep = false
        checkTime(silent: true)
    }

    @objc nonisolated private func clockChanged() {
        Task { @MainActor in self.clockDidChange() }
    }

    func clockDidChange() {
        guard settings != nil else { return }
        resetClock()
    }

    @objc nonisolated private func zoneChanged() {
        Task { @MainActor in self.checkTime(silent: true) }
    }

    func peeksCanShowAgain() {
        checkTime(silent: true)
    }

    func checkTime(silent: Bool = false) {
        schedule(nil)
        guard let settings, !asleep, !needsRegion else { return }
        let date = now()
        if let expires, date >= expires { clearReminder() }
        let region = settings.region
        let key = PrayerMonth.Key(region: region, containing: date)
        if requested != key { load(key) }
        let calendar = region.calendar
        let day = calendar.startOfDay(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day)!
        func events(_ day: Date) -> [PrayerEvent] {
            let month = months[PrayerMonth.Key(region: region, containing: day)]
            return month?.events(on: day)?.filter { settings.fasting || $0.kind != .imsak } ?? []
        }
        today = events(day)
        next = today.isEmpty ? nil : (today.first { $0.time > date } ?? events(tomorrow).first)
        countdown = nil
        var boundary = tomorrow
        if let next, next.time < tomorrow {
            let start = next.time.addingTimeInterval(-Double(settings.countdown.rawValue * 60))
            if date >= start { countdown = next }
            boundary = date < start ? start : next.time
        }

        // While hidden, leave the lower bound alone. On return only the latest crossing can still matter.
        if !today.isEmpty, canShow() {
            if let event = today.last(where: { $0.time <= date }), event.time > checkedThrough,
               date.timeIntervalSince(event.time) < 600,
               visits.insert(Visit(region: region, day: day, kind: event.kind)).inserted {
                clearReminder()
                let reminder = Reminder(event: event, region: region, isIftar: settings.fasting && event.kind == .maghrib)
                recent = event
                expires = reminder.expires
                let shown = announce(reminder)
                if shown && settings.sound && !silent && date.timeIntervalSince(event.time) < 1 { playSound() }
            }
            checkedThrough = date
        }
        schedule(min(boundary, expires ?? .distantFuture))
    }

    private func schedule(_ date: Date?) {
        wakeUp?.cancel()
        wakeUp = nil
        deadline = date
        guard let date else { return }
        let start = now()
        let clock = ContinuousClock.now
        let wait = max(0, date.timeIntervalSince(start))
        wakeUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait), tolerance: Motion.timerTolerance)
            guard !Task.isCancelled else { return }
            let elapsed = clock.duration(to: .now) / .seconds(1)
            self?.timerFired(expected: start.addingTimeInterval(elapsed))
        }
    }

    /// The wait can finish before AppKit reports a wall-clock jump. Compare elapsed time, not the
    /// deadline: a busy main thread can be late without the clock having changed.
    func timerFired(expected: Date) {
        if abs(now().timeIntervalSince(expected)) >= 1 {
            clockDidChange()
        } else {
            checkTime()
        }
    }
}
