import Foundation

/// Disk and network work stays off the main actor. The two slots always fit adjacent months, even across New Year.
actor PrayerStore {
    typealias Fetch = @Sendable (URL) async throws -> (Data, HTTPURLResponse)

    private struct Entry: Codable {
        let data: Data
        let freshUntil: Date
    }

    enum Failure: Error { case unavailable, invalidRegion, rateLimited }

    private let directory: URL
    private let fetch: Fetch
    private var retryAfter: Date?

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Jambul/Prayer"),
         fetch: @escaping Fetch = PrayerStore.network) {
        self.directory = directory
        self.fetch = fetch
    }

    private func file(_ key: PrayerMonth.Key) -> URL {
        directory.appending(path: "month-\(key.month % 2).json")
    }

    private func entry(_ key: PrayerMonth.Key) -> (PrayerMonth, Date)? {
        guard let data = try? Data(contentsOf: file(key)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              let month = try? PrayerMonth(data: entry.data, for: key) else { return nil }
        return (month, entry.freshUntil)
    }

    /// A saved month is usable offline only for the exact region and dates it describes.
    func saved(_ key: PrayerMonth.Key) -> PrayerMonth? {
        entry(key)?.0
    }

    /// Settings asks for one province at a time. Never guess which city a similar name refers to.
    func places(in province: String?) async throws -> [String] {
        struct List: Decodable { let code: Int; let data: [String] }
        var url = URLComponents(string: "https://equran.id/api/v2/shalat/provinsi")!
        if let province {
            guard PrayerRegion.Zone(province: province) != nil else { throw Failure.invalidRegion }
            url.path = "/api/v2/shalat/kabkota"
            url.queryItems = [URLQueryItem(name: "provinsi", value: province)]
        }
        let (data, _) = try await request(url, now: Date.init)
        let list = try JSONDecoder().decode(List.self, from: data)
        let names = list.data.filter { name in
            if let province { return PrayerRegion(province: province, city: name) != nil }
            return PrayerRegion.Zone(province: name) != nil
        }
        guard list.code == 200, !names.isEmpty else { throw Failure.unavailable }
        return Set(names).sorted()
    }

    private func request(_ url: URLComponents, now: @Sendable () -> Date) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        if let retryAfter, now() < retryAfter { throw Failure.rateLimited }
        guard let request = url.url else { throw Failure.invalidRegion }
        let (data, response) = try await fetch(request)
        try Task.checkCancellation()
        switch response.statusCode {
        case 200: break
        case 400, 404, 422: throw Failure.invalidRegion
        case 429:
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) ?? 3600
            retryAfter = now().addingTimeInterval(max(60, seconds))
            throw Failure.rateLimited
        default: throw Failure.unavailable
        }
        return (data, response)
    }

    func month(_ key: PrayerMonth.Key, now: @Sendable () -> Date = Date.init) async throws -> PrayerMonth {
        try Task.checkCancellation()
        if let (month, until) = entry(key), now() < until { return month }
        var url = URLComponents(string: "https://equran.id/api/v2/shalat")!
        url.queryItems = [URLQueryItem(name: "provinsi", value: key.region.province),
                          URLQueryItem(name: "kabkota", value: key.region.city),
                          URLQueryItem(name: "bulan", value: String(key.month)),
                          URLQueryItem(name: "tahun", value: String(key.year))]
        let (data, response) = try await request(url, now: now)
        let month = try PrayerMonth(data: data, for: key)
        let directives = (response.value(forHTTPHeaderField: "Cache-Control") ?? "").lowercased()
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if directives.contains("no-store") {
            try? FileManager.default.removeItem(at: file(key))
        } else {
            let age = response.value(forHTTPHeaderField: "Age").flatMap(TimeInterval.init) ?? 0
            let lifetime = directives.first { $0.hasPrefix("max-age=") }.flatMap { TimeInterval($0.dropFirst(8)) } ?? 0
            let ttl = directives.contains("no-cache") ? 0 : max(0, min(lifetime, 30 * 86400) - age)
            let entry = Entry(data: data, freshUntil: now().addingTimeInterval(ttl))
            // A read-only disk shouldn't stop this month's reminders.
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            try? JSONEncoder().encode(entry).write(to: file(key), options: .atomic)
        }
        return month
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static func network(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 20
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse, http.url == url else { throw Failure.unavailable }
        return (data, http)
    }
}
