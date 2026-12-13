import Foundation

/// EQuran names regions, not time zones. Only accept provinces whose local time we know.
struct PrayerRegion: Hashable, Sendable {
    enum Zone: Int, Sendable {
        case wib = 7, wita, wit

        var label: String { String(describing: self).uppercased() }

        // The province spellings are those of EQuran's shalat/provinsi endpoint.
        init?(province: String) {
            switch province {
            case "Aceh", "Banten", "Bengkulu", "D.I. Yogyakarta", "DKI Jakarta", "Jambi", "Jawa Barat",
                 "Jawa Tengah", "Jawa Timur", "Kalimantan Barat", "Kalimantan Tengah", "Kepulauan Bangka Belitung",
                 "Kepulauan Riau", "Lampung", "Riau", "Sumatera Barat", "Sumatera Selatan", "Sumatera Utara":
                self = .wib
            case "Bali", "Gorontalo", "Kalimantan Selatan", "Kalimantan Timur", "Kalimantan Utara",
                 "Nusa Tenggara Barat", "Nusa Tenggara Timur", "Sulawesi Barat", "Sulawesi Selatan",
                 "Sulawesi Tengah", "Sulawesi Tenggara", "Sulawesi Utara":
                self = .wita
            case "Maluku", "Maluku Utara", "Papua", "Papua Barat":
                self = .wit
            default: return nil
            }
        }
    }

    let province: String
    let city: String
    let zone: Zone

    init?(province: String, city: String) {
        guard let zone = Zone(province: province), !city.isEmpty, city.utf8.count <= 160,
              city == city.trimmingCharacters(in: .whitespacesAndNewlines),
              city.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        self.province = province
        self.city = city
        self.zone = zone
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: zone.rawValue * 3600)!
        return calendar
    }
}

struct PrayerEvent: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case imsak, subuh, dzuhur, ashar, maghrib, isya
    }

    let kind: Kind
    let time: Date
    let clock: String

    func minutesLeft(at now: Date) -> Int {
        max(0, Int(ceil(time.timeIntervalSince(now) / 60)))
    }
}

struct PrayerMonth: Sendable {
    struct Key: Hashable, Sendable {
        let region: PrayerRegion
        let year: Int
        let month: Int

        init(region: PrayerRegion, containing date: Date) {
            self.region = region
            let parts = region.calendar.dateComponents([.year, .month], from: date)
            year = parts.year!
            month = parts.month!
        }

        var start: Date {
            region.calendar.date(from: DateComponents(year: year, month: month, day: 1))!
        }

        var next: Key {
            Key(region: region, containing: region.calendar.date(byAdding: .month, value: 1, to: start)!)
        }
    }

    enum Invalid: Error { case month, day, time }

    private struct Response: Decodable {
        struct Schedule: Decodable {
            let provinsi, kabkota: String
            let bulan, tahun: Int
            let jadwal: [Day]
        }
        struct Day: Decodable {
            let tanggal: Int
            let tanggal_lengkap: String
            let imsak, subuh, terbit, dhuha, dzuhur, ashar, maghrib, isya: String
        }
        let code: Int
        let data: Schedule
    }

    let key: Key
    private let days: [Date: [PrayerEvent]]

    func events(on date: Date) -> [PrayerEvent]? {
        days[key.region.calendar.startOfDay(for: date)]
    }

    init(data: Data, for key: Key) throws {
        let result = try JSONDecoder().decode(Response.self, from: data)
        let schedule = result.data
        let calendar = key.region.calendar
        let start = key.start
        guard result.code == 200, schedule.provinsi == key.region.province, schedule.kabkota == key.region.city,
              schedule.bulan == key.month, schedule.tahun == key.year,
              schedule.jadwal.count == calendar.range(of: .day, in: .month, for: start)?.count else {
            throw Invalid.month
        }
        var days: [Date: [PrayerEvent]] = [:]
        for (index, row) in schedule.jadwal.enumerated() {
            guard row.tanggal == index + 1,
                  row.tanggal_lengkap == String(format: "%04d-%02d-%02d", key.year, key.month, index + 1),
                  let day = calendar.date(byAdding: .day, value: index, to: start) else { throw Invalid.day }
            let clocks = [row.imsak, row.subuh, row.terbit, row.dhuha, row.dzuhur, row.ashar, row.maghrib, row.isya]
            let minutes = try clocks.map(Self.minutes)
            guard minutes[1] - minutes[0] == 10, zip(minutes, minutes.dropFirst()).allSatisfy(<) else {
                throw Invalid.time
            }
            // Sunrise and Dhuha help validate the order, but aren't reminders.
            days[day] = zip(PrayerEvent.Kind.allCases, [0, 1, 4, 5, 6, 7]).map { kind, slot in
                PrayerEvent(kind: kind, time: day.addingTimeInterval(Double(minutes[slot] * 60)), clock: clocks[slot])
            }
        }
        self.key = key
        self.days = days
    }

    private static func minutes(_ clock: String) throws -> Int {
        let bytes = Array(clock.utf8)
        guard bytes.count == 5, bytes[2] == 58,
              [0, 1, 3, 4].allSatisfy({ (48...57).contains(bytes[$0]) }) else { throw Invalid.time }
        let hour = Int(bytes[0] - 48) * 10 + Int(bytes[1] - 48)
        let minute = Int(bytes[3] - 48) * 10 + Int(bytes[4] - 48)
        guard hour < 24, minute < 60 else { throw Invalid.time }
        return hour * 60 + minute
    }
}
