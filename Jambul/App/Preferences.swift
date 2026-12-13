import Foundation
import Observation

/// How quickly hovering the notch opens the island.
enum HoverSpeed: String, CaseIterable, Identifiable {
    case fast, normal, slow

    var id: Self { self }

    /// How long the pointer has to rest on the notch before the island opens. Past about 100 ms the wait reads as
    /// lag, so even the slow setting stays short; it only guards against passing over the notch on the way to the
    /// menu bar.
    var intent: Duration {
        switch self {
        case .fast: .zero
        case .normal: .milliseconds(60)
        case .slow: .milliseconds(150)
        }
    }
}

/// Keep the two parts of an EQuran selection together. A missing or unfamiliar region never starts reminders.
struct PrayerPreferences: Codable, Equatable {
    var enabled = false
    private var province = ""
    private var city = ""
    var countdown = PrayerActivity.Settings.Countdown.ten
    var fasting = false
    var sound = false

    var region: PrayerRegion? {
        get { PrayerRegion(province: province, city: city) }
        set {
            province = newValue?.province ?? ""
            city = newValue?.city ?? ""
        }
    }

    var settings: PrayerActivity.Settings? {
        guard enabled, let region else { return nil }
        return .init(region: region, countdown: countdown, fasting: fasting, sound: sound)
    }
}

/// The owner's settings. Each change is saved to `UserDefaults` right away.
@MainActor
@Observable
final class Preferences {
    var hoverSpeed: HoverSpeed {
        didSet { save(hoverSpeed.rawValue, for: .hoverSpeed) }
    }

    /// Taps played on the trackpad as the pointer reaches the notch and when a timer ends; 0 turns them off.
    var hapticTaps: Int {
        didSet { save(hapticTaps, for: .hapticTaps) }
    }

    var hidesInFullScreen: Bool {
        didSet { save(hidesInFullScreen, for: .hidesInFullScreen) }
    }

    /// The sound a finished timer plays, one of `Feedback.systemSoundNames`, or nil for none.
    var timerSound: String? {
        didSet { save(timerSound ?? "", for: .timerSound) }
    }

    static let defaultTimerSound = "Glass"

    /// The subscriptions whose usage limits the island shows.
    var usageProviders: Set<UsageProvider> {
        didSet {
            let allowed = usageProviders.filter(\.supportsUsageLimits)
            if allowed != usageProviders {
                usageProviders = allowed
                return
            }
            save(allowed.map(\.rawValue).sorted(), for: .usageProviders)
        }
    }

    /// Whether the owner agreed to connect Claude Code's status line, which changes Claude Code's settings. Claude's
    /// limits only reach Jambul through it.
    var claudeStatusLineAgreed: Bool {
        didSet { save(claudeStatusLineAgreed, for: .claudeStatusLineAgreed) }
    }

    /// The clients the owner agreed to connect to the Sessions tab.
    var agentProviders: Set<UsageProvider> {
        didSet { save(agentProviders.map(\.rawValue).sorted(), for: .agentProviders) }
    }

    /// Whether the island warns when the Mac runs hot, works hard for a long while, or runs out of memory.
    var warnsAboutSystem: Bool {
        didSet { save(warnsAboutSystem, for: .warnsAboutSystem) }
    }

    /// Whether Si Jambul peeks over the island with the peeks (`Peek.mascot`).
    var showsMascot: Bool {
        didSet { save(showsMascot, for: .showsMascot) }
    }

    var prayer: PrayerPreferences {
        didSet {
            guard prayer != oldValue, let data = try? JSONEncoder().encode(prayer) else { return }
            defaults.set(data, forKey: Key.prayer.rawValue)
            onPrayerChange?(prayer.settings)
        }
    }

    @ObservationIgnored var onPrayerChange: ((PrayerActivity.Settings?) -> Void)?

    /// Called after a general or AI Tools setting changes.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        prayer = defaults.data(forKey: Key.prayer.rawValue)
            .flatMap { try? JSONDecoder().decode(PrayerPreferences.self, from: $0) } ?? PrayerPreferences()
        hoverSpeed = defaults.string(forKey: Key.hoverSpeed.rawValue).flatMap(HoverSpeed.init(rawValue:)) ?? .normal
        hapticTaps = min(max(defaults.object(forKey: Key.hapticTaps.rawValue) as? Int ?? 2, 0), 3)
        hidesInFullScreen = defaults.bool(forKey: Key.hidesInFullScreen.rawValue)
        // Saved as an empty string when off. A sound that's no longer on the system falls back to the default.
        timerSound = switch defaults.string(forKey: Key.timerSound.rawValue) {
        case "": nil
        case let name? where Feedback.systemSounds[name] != nil: name
        default: Self.defaultTimerSound
        }
        usageProviders = (defaults.stringArray(forKey: Key.usageProviders.rawValue))
            .map { Set($0.compactMap(UsageProvider.init(rawValue:)).filter(\.supportsUsageLimits)) }
            ?? Set(UsageProvider.allCases.filter(\.isOnByDefault))
        claudeStatusLineAgreed = defaults.bool(forKey: Key.claudeStatusLineAgreed.rawValue)
        agentProviders = defaults.stringArray(forKey: Key.agentProviders.rawValue)
            .map { Set($0.compactMap(UsageProvider.init(rawValue:))) }
            ?? (defaults.bool(forKey: Key.showsAgentSessions.rawValue) ? [.claude] : [])
        warnsAboutSystem = defaults.object(forKey: Key.warnsAboutSystem.rawValue) as? Bool ?? true
        showsMascot = defaults.object(forKey: Key.showsMascot.rawValue) as? Bool ?? true
    }

    private enum Key: String {
        case hoverSpeed, hapticTaps, hidesInFullScreen, timerSound, usageProviders, claudeStatusLineAgreed
        case agentProviders, showsAgentSessions, warnsAboutSystem, showsMascot, prayer
    }

    private func save(_ value: Any, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
        onChange?()
    }
}
