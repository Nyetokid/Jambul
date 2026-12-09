import AppKit
import Foundation
import os

/// Once a day Jambul asks jambul.web.id whether a newer version is out, and says so in a peek and in its menu.
///
/// The site counts these checks to know how many Macs use Jambul. Each names Jambul's and macOS's versions and whether
/// it is this install's first check ever, of the ISO week or of the month, worked out from the day of the last check.
/// Nothing identifies the Mac: no ID is made or kept, and the site keeps only daily counts by country.
///
/// It checks as Jambul opens, as the Mac wakes and as the date changes, at most once per UTC day, with no timer.
/// `defaults write com.debikurnia.Jambul checksForUpdates -bool false` turns it off, and Jambul then makes no network
/// connection of its own.
@MainActor
final class UpdateCheck {
    /// Fetches a URL and returns the body and the HTTP status. Tests replace it, so they never reach the network.
    typealias Fetch = @Sendable (URL) async throws -> (Data, Int)

    nonisolated static let endpoint = URL(string: "https://jambul.web.id/v1/check")!
    /// Where the menu item sends the owner: the site's guide to moving to a new version.
    nonisolated static let updateGuide = URL(string: "https://jambul.web.id/update/")!
    /// The setting `defaults write` turns off. On unless it is set.
    nonisolated static let enabledKey = "checksForUpdates"
    nonisolated static let peekSource = "update"
    /// How long "is out" shows as a peek.
    nonisolated static let versionPeekDuration: Duration = .seconds(4)
    /// How long the notice that Jambul checks daily shows as a peek.
    nonisolated static let noticePeekDuration: Duration = .seconds(4)

    /// Whether this is the install's first check ever, of the ISO week and of the month, in UTC.
    struct Flags: Equatable {
        var isNew: Bool
        var firstOfWeek: Bool
        var firstOfMonth: Bool
    }

    private struct Answer: Decodable {
        let latest: String?
    }

    private enum Key: String {
        case lastDay = "updateCheck.lastDay"
        case latest = "updateCheck.latest"
        case announced = "updateCheck.announced"
        case noticeShown = "updateCheck.noticeShown"
    }

    private enum Topic {
        static let version = "version"
        static let notice = "notice"
    }

    private let activities: ActivityCenter
    private let defaults: UserDefaults
    private let endpoint: URL?
    private let version: String
    private let macOS: String
    private let fetch: Fetch
    private let now: () -> Date
    /// A check is out, perhaps waiting for the network: no second one starts meanwhile.
    private(set) var isChecking = false
    /// Set when the Mac woke or the date changed while a check was out, to ask again if that check doesn't count.
    private var triggeredMeanwhile = false
    /// The UTC day the site refused a check (a 4xx other than 429): asked again the next day, not at every wake.
    private var refusedDay: String?
    /// The version each waiting "is out" peek tells of, so the one shown is the one remembered.
    private var announcing: [UUID: String] = [:]
    /// Set while an "is out" peek waits for someone to see the island.
    private var announcementWaits = false
    private var observers: [NSObjectProtocol] = []

    /// Called when the newest version Jambul knows of changes, for the menu item.
    var onNewestChange: (() -> Void)?

    /// `endpoint` is nil where nothing may be counted: debug builds without `JAMBUL_CHECK_URL`.
    init(activities: ActivityCenter, defaults: UserDefaults = .standard, endpoint: URL?,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
         macOS: String = UpdateCheck.macOSVersion, fetch: @escaping Fetch = UpdateCheck.network,
         now: @escaping () -> Date = Date.init) {
        self.activities = activities
        self.defaults = defaults
        self.endpoint = endpoint
        self.version = version
        self.macOS = macOS
        self.fetch = fetch
        self.now = now
    }

    var isEnabled: Bool {
        guard endpoint != nil else { return false }
        // Read as a Boolean whatever `defaults write` stored, so a string "0" or "NO" turns it off too.
        return defaults.object(forKey: Self.enabledKey) == nil || defaults.bool(forKey: Self.enabledKey)
    }

    /// The newest version the site named, while it is newer than this one.
    var newerVersion: String? {
        guard isEnabled, let latest = defaults.string(forKey: Key.latest.rawValue),
              Self.isVersion(latest, newerThan: version) else { return nil }
        return latest
    }

    func start() {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        })
        announceNotice()
        announceNewerVersion()
        checkIfDue()
    }

    /// Asks the site, unless Jambul already did today (UTC) or is asking now.
    func checkIfDue() {
        guard isEnabled, let endpoint else { return }
        guard !isChecking else {
            triggeredMeanwhile = true
            return
        }
        let today = Self.day(of: now())
        let lastDay = defaults.string(forKey: Key.lastDay.rawValue)
        guard lastDay != today, refusedDay != today,
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return }
        components.queryItems = Self.queryItems(version: version, macOS: macOS, day: today,
                                                flags: Self.flags(lastDay: lastDay, today: today))
        guard let url = components.url else { return }
        isChecking = true
        triggeredMeanwhile = false
        Task {
            let counted = await check(url, day: today)
            isChecking = false
            // A wake that came while the check waited for the network and then failed asks again now, not at the
            // next wake.
            if !counted, triggeredMeanwhile {
                triggeredMeanwhile = false
                checkIfDue()
            }
        }
    }

    /// Peeks can reach someone again: an "is out" that waited comes out now.
    func peeksCanShowAgain() {
        guard announcementWaits else { return }
        announceNewerVersion()
    }

    /// The island started showing a peek: if it was one of these, it has been said.
    func peekWasShown(_ peek: Peek) {
        guard peek.source == Self.peekSource else { return }
        if peek.topic == Topic.notice {
            defaults.set(true, forKey: Key.noticeShown.rawValue)
        } else if let shown = announcing.removeValue(forKey: peek.id) {
            defaults.set(shown, forKey: Key.announced.rawValue)
        }
    }

    /// Whether the site counted the check.
    private func check(_ url: URL, day: String) async -> Bool {
        do {
            let (data, status) = try await fetch(url)
            guard status == 200 else {
                Logger.app.info("update: the check was answered with \(status, privacy: .public)")
                // A request the site won't take is no better at the next wake; too many requests are.
                if (400..<500).contains(status), status != 429 { refusedDay = day }
                return false
            }
            // Counted, whatever the answer says: the next check is due tomorrow.
            defaults.set(day, forKey: Key.lastDay.rawValue)
            let latest = Self.cleanVersion((try? JSONDecoder().decode(Answer.self, from: data))?.latest)
            Logger.app.info("update: checked, newest \(latest ?? "unknown", privacy: .public)")
            guard let latest else { return true }
            if latest != defaults.string(forKey: Key.latest.rawValue) {
                defaults.set(latest, forKey: Key.latest.rawValue)
                onNewestChange?()
            }
            // Until its peek has been seen, each day's check tells of it again.
            announceNewerVersion()
            return true
        } catch {
            Logger.app.info("update: the check failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// "Jambul 0.9.0 is out", once for each version, until it has been seen.
    private func announceNewerVersion() {
        guard let newer = newerVersion, defaults.string(forKey: Key.announced.rawValue) != newer else {
            announcementWaits = false
            return
        }
        // Nobody would see it now, as when the Mac wakes to its lock screen, and the island would drop it: it waits
        // until someone can (peeksCanShowAgain).
        guard activities.canShowPeeks else {
            announcementWaits = true
            return
        }
        announcementWaits = false
        let peek = Self.newerVersionPeek(newer)
        announcing = [peek.id: newer]
        activities.peek(peek)
    }

    /// Tells everyone once, those who update included, that Jambul now asks the site each day, and how little it sends.
    /// Must be seen, so it waits for someone to see the island and nothing cuts it short, an "is out" posted with it
    /// included: that follows it.
    private func announceNotice() {
        guard isEnabled, !defaults.bool(forKey: Key.noticeShown.rawValue) else { return }
        activities.peek(Self.noticePeek(topic: Topic.notice))
    }

    private static func newerVersionPeek(_ version: String, topic: String = Topic.version) -> Peek {
        Peek(symbol: "arrow.down.circle.fill", tint: .purple, title: String(localized: "Jambul \(version) is out"),
             subtitle: String(localized: "Get it from the bird in the menu bar"), duration: versionPeekDuration,
             source: peekSource, topic: topic, mascot: .newVersion)
    }

    private static func noticePeek(topic: String) -> Peek {
        Peek(symbol: "checkmark.shield.fill", tint: .purple, title: String(localized: "Checking for updates daily"),
             subtitle: String(localized: "No IDs, only a daily count of Macs"), duration: noticePeekDuration,
             mustBeSeen: true, source: peekSource, topic: topic, mascot: .updateNotice)
    }

    // MARK: - The check itself

    /// `day` is the UTC day the flags were worked out for. The site counts the check on it, so one that waited for the
    /// network past midnight isn't counted on the next day as well.
    nonisolated static func queryItems(version: String, macOS: String, day: String, flags: Flags) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "v", value: version), URLQueryItem(name: "os", value: macOS),
                     URLQueryItem(name: "d", value: day)]
        if flags.isNew { items.append(URLQueryItem(name: "new", value: "1")) }
        if flags.firstOfWeek { items.append(URLQueryItem(name: "w", value: "1")) }
        if flags.firstOfMonth { items.append(URLQueryItem(name: "m", value: "1")) }
        return items
    }

    /// Worked out from the day of the last counted check alone, so no identifier is needed to count installs, or Macs in
    /// a week or a month.
    nonisolated static func flags(lastDay: String?, today: String) -> Flags {
        guard let lastDay, let last = date(of: lastDay), let now = date(of: today) else {
            return Flags(isNew: lastDay == nil, firstOfWeek: true, firstOfMonth: true)
        }
        let week: (Date) -> [Int] = {
            let parts = utc.dateComponents([.yearForWeekOfYear, .weekOfYear], from: $0)
            return [parts.yearForWeekOfYear ?? 0, parts.weekOfYear ?? 0]
        }
        return Flags(isNew: false, firstOfWeek: week(last) != week(now),
                     firstOfMonth: lastDay.prefix(7) != today.prefix(7))
    }

    /// The ISO calendar in UTC: weeks start on Monday, and days as the site counts them.
    private nonisolated static let utc: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// A moment's UTC day, as YYYY-MM-DD.
    nonisolated static func day(of date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private nonisolated static func date(of day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// A version as x.y.z, or nil for anything else.
    nonisolated static func cleanVersion(_ text: String?) -> String? {
        guard let text else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.count <= 3 && $0.allSatisfy(\.isASCIIDigit) })
        else { return nil }
        return parts.map { String(Int($0) ?? 0) }.joined(separator: ".")
    }

    nonisolated static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let numbers = { (text: String) in text.split(separator: ".").map { Int($0) ?? 0 } }
        let (a, b) = (numbers(candidate), numbers(current))
        for index in 0..<max(a.count, b.count) {
            let (x, y) = (index < a.count ? a[index] : 0, index < b.count ? b[index] : 0)
            if x != y { return x > y }
        }
        return false
    }

    nonisolated static var macOSVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// One short-lived session per check, a day apart: nothing is cached or kept between them, and the request's
    /// headers are the same for every Mac. It waits for a network that isn't there yet, as just after logging in,
    /// instead of failing.
    nonisolated static let network: Fetch = { url in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 3_600
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        // The same for every Mac: no languages, no system details.
        configuration.httpAdditionalHeaders = ["User-Agent": "Jambul", "Accept-Language": "en"]
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    #if DEBUG
    static let sampleNames = ["New Version", "Notice"]

    /// For trying each peek on the notch. A sample is never remembered as seen.
    func showSample(_ index: Int) {
        activities.peek(index == 0 ? Self.newerVersionPeek("9.9.9", topic: "sample") : Self.noticePeek(topic: "sample"))
    }
    #endif
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
