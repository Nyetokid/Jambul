import os
import SwiftUI

/// Warns when the Mac runs hot, runs short of memory, or works hard for a long while, naming the app doing the most.
///
/// Heat and memory are macOS's own judgement, its thermal state and memory pressure, which `SystemMonitor` hears about
/// as they change, so nothing is read while all is well. Working hard has no such signal: once the Mac warms up, the
/// load is read once a minute until it is light again and the Mac no longer warm, and `busyMinutes` of heavy load
/// (`busyLoad`) in a row warn. The Mac going to sleep ends it.
///
/// Each warning comes once, as it starts, and again only after things have stayed calm for `rearmAfter`. While the Mac
/// is hot or out of memory, it rests beside the notch. Its tab shows the Mac at a glance (`SystemTab`).
@MainActor
@Observable
final class SystemActivity: IslandActivity {
    /// How hot macOS says the Mac is: its thermal state. Under full CPU load a MacBook Air M2 turned fair after about
    /// 100 s; macOS then slowed the CPU, and it was back to nominal a minute later under the same load (measured).
    enum Heat: Int, Comparable, Sendable {
        case nominal, fair, serious, critical

        init(_ state: ProcessInfo.ThermalState) {
            self = switch state {
            case .nominal: .nominal
            case .fair: .fair
            case .serious: .serious
            case .critical: .critical
            @unknown default: .nominal
            }
        }

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// How short of memory macOS says the Mac is: its memory pressure.
    enum Memory: Int, Comparable, Sendable {
        case normal, warning, critical

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// What a warning is about. Also its peek's topic, so a newer warning replaces only one about the same thing.
    enum Topic: String, Sendable {
        case heat, memory, busy
    }

    /// What a warning names, looked up as it starts.
    struct Details: Equatable, Sendable {
        /// The app that used the most CPU, or for memory the one holding the most.
        var app: SystemReadings.App?
        /// The CPU's temperature in °C.
        var temperature: Double?
        var memory: SystemReadings.Memory?
    }

    /// How long things stay calm before the same warning can come again.
    static let rearmAfter: TimeInterval = 10 * 60
    /// Minutes in a row of heavy load that make the Mac work hard.
    static let busyMinutes = 10
    /// The share of the CPU in use over a minute that counts as heavy.
    nonisolated static let busyLoad = 0.75
    /// A warning has two lines to read, so it stays a little longer than other peeks; one that must be seen stays as
    /// long as a low battery's.
    static let peekDuration: Duration = .seconds(4)

    let id = "system"
    var title: String { String(localized: "System") }

    /// Whether it warns at all, as set in Settings. Readings keep coming while it doesn't, so it knows where things
    /// stand when it is turned back on, and what is already going on then doesn't warn.
    var warns = true {
        didSet { if warns != oldValue { warnsChanged() } }
    }

    /// The latest readings from macOS.
    private(set) var heat = Heat.nominal
    private(set) var memory = Memory.normal
    /// What the island shows. It follows the readings, except while a warning about them is being looked up: the island
    /// then goes straight to the warning's peek, rather than resting beside the notch a second before it.
    private(set) var shownHeat = Heat.nominal
    private(set) var shownMemory = Memory.normal

    var isLive: Bool { warns && (shownHeat >= .serious || shownMemory == .critical) }

    /// Weak, since the center holds its activities.
    @ObservationIgnored private weak var activities: ActivityCenter?
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let checkEvery: Duration
    @ObservationIgnored private let readTicks: @MainActor () -> SystemReadings.Ticks?
    @ObservationIgnored private let lookUp: @Sendable (Topic) async -> Details
    /// Whether the first reading of each has come; it is only a starting point.
    @ObservationIgnored private var hasHeat = false
    @ObservationIgnored private var hasMemory = false
    @ObservationIgnored private var said: [Topic: Said] = [:]
    @ObservationIgnored private var lookUps: [Topic: Task<Void, Never>] = [:]
    @ObservationIgnored private var busyWatch: Task<Void, Never>?
    /// How long the Mac had worked hard as it was decided to say so.
    @ObservationIgnored private var busyFor: TimeInterval = 0

    /// What has been said about one topic: the highest level warned about since things last stayed calm, and since
    /// when they have been calm.
    private struct Said {
        var level: Int?
        var calmSince: Date?
    }

    /// - Parameters:
    ///   - now: The current time; tests pass their own clock.
    ///   - checkEvery: How often the load is read while the Mac is warm; tests pass a short one.
    ///   - readTicks: The CPU's tick counts; tests pass their own.
    ///   - lookUp: What a warning names; tests answer at once.
    init(activities: ActivityCenter, now: @escaping @MainActor () -> Date = { .now },
         checkEvery: Duration = .seconds(60),
         readTicks: @escaping @MainActor () -> SystemReadings.Ticks? = { SystemReadings.ticks() },
         lookUp: @escaping @Sendable (Topic) async -> Details = { await SystemReadings.details(for: $0) }) {
        self.activities = activities
        self.now = now
        self.checkEvery = checkEvery
        self.readTicks = readTicks
        self.lookUp = lookUp
    }

    // MARK: - Readings

    func update(heat new: Heat) {
        guard new != heat || !hasHeat else { return }
        let old = heat
        heat = new
        let change = hasHeat ? "\(old) → \(new)" : "\(new)"
        Logger.activities.notice("system: heat \(change, privacy: .public)")
        if new >= .fair { watchTheLoad() }
        if new < .serious {
            settle(.heat)
        } else if !hasHeat || !warns {
            noteSaid(.heat, level: new.rawValue)
        } else if new > old {
            if old < .serious { flaredUp(.heat) }
            if isNews(.heat, level: new.rawValue) {
                announce(.heat)
                hasHeat = true
                return
            }
        } else {
            // Down from too hot to hot: what is still to be said about too hot no longer holds.
            takeBack(.heat)
        }
        shownHeat = new
        hasHeat = true
    }

    func update(memory new: Memory) {
        guard new != memory || !hasMemory else { return }
        let old = memory
        memory = new
        let change = hasMemory ? "\(old) → \(new)" : "\(new)"
        Logger.activities.notice("system: memory \(change, privacy: .public)")
        if new < .warning {
            settle(.memory)
        } else if !hasMemory || !warns {
            noteSaid(.memory, level: new.rawValue)
        } else if new > old {
            if old < .warning { flaredUp(.memory) }
            if isNews(.memory, level: new.rawValue) {
                announce(.memory)
                hasMemory = true
                return
            }
        } else {
            // Down from out of memory to low: what is still to be said about running out no longer holds.
            takeBack(.memory)
        }
        shownMemory = new
        hasMemory = true
    }

    /// Whatever goes on as warnings are turned on is only a starting point, as at launch.
    private func warnsChanged() {
        if warns {
            if heat >= .serious { noteSaid(.heat, level: heat.rawValue) }
            if memory >= .warning { noteSaid(.memory, level: memory.rawValue) }
            if heat >= .fair { watchTheLoad() }
        } else {
            for task in lookUps.values { task.cancel() }
            lookUps = [:]
            stopWatchingTheLoad()
            activities?.withdrawPeeks(from: id)
        }
        shownHeat = heat
        shownMemory = memory
    }

    // MARK: - Working hard

    /// Reads the load once a minute. Only the Mac warming up starts it, and it stops once the load is light and the Mac
    /// no longer warm, so it never runs while the Mac takes it easy. A light minute while the Mac stays warm starts the
    /// count over.
    private func watchTheLoad() {
        guard warns, busyWatch == nil else { return }
        Logger.activities.notice("system: watching the load")
        busyWatch = Task { [weak self, checkEvery] in
            var last = self?.readTicks() ?? nil
            var lastAt = self?.now() ?? .now
            var heavyMinutes = 0
            var heavySince = lastAt
            while true {
                try? await Task.sleep(for: checkEvery, tolerance: checkEvery / 60)
                guard let self, !Task.isCancelled else { return }
                let ticks = self.readTicks(), at = self.now()
                let load = ticks.flatMap { ticks in last.flatMap { ticks.load(since: $0) } }
                defer { (last, lastAt) = (ticks, at) }
                if let load, load >= Self.busyLoad {
                    if heavyMinutes == 0 {
                        self.flaredUp(.busy)
                        heavySince = lastAt
                    }
                    heavyMinutes += 1
                    if heavyMinutes == Self.busyMinutes, self.isNews(.busy, level: 1) {
                        self.busyFor = at.timeIntervalSince(heavySince)
                        self.announce(.busy)
                    }
                } else {
                    if heavyMinutes > 0 {
                        Logger.activities.notice(
                            "system: the load eased off after \(heavyMinutes, privacy: .public) min")
                        self.calmDown(.busy)
                        heavyMinutes = 0
                    }
                    if self.heat < .fair {
                        self.stopWatchingTheLoad()
                        return
                    }
                }
            }
        }
    }

    /// A warning already on its way still comes: the Mac did work hard that long.
    private func stopWatchingTheLoad() {
        guard let busyWatch else { return }
        busyWatch.cancel()
        self.busyWatch = nil
        calmDown(.busy)
    }

    /// The load isn't read across a sleep: a minute that spans one would count the work before it as heavy, and the
    /// warning could come in a dark wake, with nobody to see it.
    func macWillSleep() {
        stopWatchingTheLoad()
    }

    /// Back from sleep with the Mac still warm, the watch starts again.
    func macDidWake() {
        if heat >= .fair { watchTheLoad() }
    }

    // MARK: - Warnings

    /// Looks up what to name, then shows the island beside the notch and the warning's peek in the same turn.
    private func announce(_ topic: Topic) {
        lookUps[topic]?.cancel()
        lookUps[topic] = Task { [weak self, lookUp] in
            let details = await lookUp(topic)
            guard let self, !Task.isCancelled else { return }
            self.lookUps[topic] = nil
            self.warn(topic, details)
        }
    }

    private func warn(_ topic: Topic, _ details: Details) {
        let level = switch topic {
        case .heat: heat.rawValue
        case .memory: memory.rawValue
        case .busy: 1
        }
        noteSaid(topic, level: level)
        switch topic {
        case .heat: shownHeat = heat
        case .memory: shownMemory = memory
        case .busy: break
        }
        let peek = peek(topic, details)
        Logger.activities.notice("system: \(peek.title, privacy: .public)")
        activities?.peek(peek)
    }

    /// Things calmed down: a warning still on its way, or still waiting for its turn, is no longer true.
    private func settle(_ topic: Topic) {
        takeBack(topic)
        calmDown(topic)
    }

    private func takeBack(_ topic: Topic) {
        lookUps[topic]?.cancel()
        lookUps[topic] = nil
        activities?.withdrawPeeks(from: id, topic: topic.rawValue)
    }

    private func calmDown(_ topic: Topic) {
        if said[topic, default: Said()].calmSince == nil { said[topic, default: Said()].calmSince = now() }
    }

    /// Things flared up again: once they had stayed calm long enough, what was said before no longer counts.
    private func flaredUp(_ topic: Topic) {
        guard let calm = said[topic]?.calmSince else { return }
        if now().timeIntervalSince(calm) >= Self.rearmAfter { said[topic]?.level = nil }
        said[topic]?.calmSince = nil
    }

    private func isNews(_ topic: Topic, level: Int) -> Bool {
        said[topic]?.level.map { level > $0 } ?? true
    }

    private func noteSaid(_ topic: Topic, level: Int) {
        said[topic, default: Said()].level = max(level, said[topic]?.level ?? level)
    }

    private func peek(_ topic: Topic, _ details: Details) -> Peek {
        switch topic {
        case .heat:
            let isCritical = heat == .critical
            return Peek(symbol: "thermometer.high", tint: isCritical ? .red : .orange,
                        title: isCritical ? String(localized: "Mac is too hot")
                            : String(localized: "Mac is running hot"),
                        detail: details.temperature.map(Self.temperature),
                        subtitle: details.app.map { String(localized: "\(Self.shortName($0.name)) uses the most CPU") },
                        duration: isCritical ? BatteryActivity.lowPeekDuration : Self.peekDuration,
                        mustBeSeen: isCritical, source: id, topic: topic.rawValue,
                        emphasis: isCritical ? String(localized: "too hot") : String(localized: "hot"), motion: .pulse,
                        priority: isCritical ? .system : .normal)
        case .memory:
            let isCritical = memory == .critical
            return Peek(symbol: "memorychip", tint: isCritical ? .red : .yellow,
                        title: isCritical ? String(localized: "Mac is out of memory")
                            : String(localized: "Memory is running low"),
                        detail: details.memory.map { Self.bytes($0.used) },
                        subtitle: details.app.map {
                            String(localized: "\(Self.shortName($0.name)) uses \(Self.bytes($0.amount))")
                        },
                        duration: isCritical ? BatteryActivity.lowPeekDuration : Self.peekDuration,
                        mustBeSeen: isCritical, source: id, topic: topic.rawValue,
                        progress: isCritical ? details.memory?.fraction : nil,
                        emphasis: isCritical ? String(localized: "out of memory") : String(localized: "low"),
                        motion: isCritical ? .pulse : .none, priority: isCritical ? .system : .normal)
        case .busy:
            return Peek(symbol: "cpu", tint: .yellow, title: String(localized: "Mac is working hard"),
                        detail: Duration.seconds(Int(max(busyFor, 0)))
                            .formatted(.units(allowed: [.minutes], width: .abbreviated)),
                        subtitle: details.app.map { String(localized: "\(Self.shortName($0.name)) uses the most CPU") },
                        duration: Self.peekDuration, source: id, topic: topic.rawValue,
                        emphasis: String(localized: "working hard"))
        }
    }

    /// Like "85°C", or in °F where the owner's region uses it.
    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather,
                                    numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// An app's name short enough for a peek's second line, or with a smaller `limit` for a card: a long one loses its
    /// middle, so both ends still say which it is, and the line still says what it does.
    static func shortName(_ name: String, limit: Int = 22) -> String {
        guard name.count > limit else { return name }
        let head = limit / 2
        return "\(name.prefix(head))…\(name.suffix(limit - head - 1))"
    }

    static func bytes(_ count: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: count), countStyle: .memory)
    }

    // MARK: - Beside the notch

    /// Running out of memory goes before heat: the owner can do something about it right away.
    private var showsMemory: Bool { shownMemory == .critical }

    private var color: Color {
        showsMemory ? shownMemory.color : shownHeat.color
    }

    var tint: Color { isLive ? color : .white }

    /// "Hot" and "Full" are both 23 pt wide there (measured).
    var compactSlotWidth: CGFloat { 24 }
    /// The thermometer is 11 pt wide there, the memory chip 17 (measured).
    var compactLeadingWidth: CGFloat { 18 }

    var compactLeading: some View {
        Image(systemName: showsMemory ? "memorychip" : "thermometer.high")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color)
            .frame(height: IslandLayout.compactGlyphHeight)
            .accessibilityHidden(true)
    }

    var compactTrailing: some View {
        Text(showsMemory ? String(localized: "Full", comment: "Beside the notch: the Mac is out of memory")
             : String(localized: "Hot", comment: "Beside the notch: the Mac is running hot"))
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel(showsMemory ? Text("Mac is out of memory") : Text("Mac is running hot"))
    }

    #if DEBUG
    /// Names for `showSample(_:)`, in order.
    static let sampleNames = ["Running Hot", "Too Hot", "Memory Running Low", "Out of Memory", "Working Hard",
                              "Back to Normal"]

    /// Shows one warning as if macOS had just reported it, for trying it on the notch. Each sample warns however
    /// recently the last one did; Back to Normal settles everything at once. The app ends a sample after a moment
    /// by reporting the real readings again.
    func showSample(_ index: Int) {
        said = [:]
        switch index % Self.sampleNames.count {
        case 0, 1:
            update(heat: .fair)
            update(heat: index == 0 ? .serious : .critical)
        case 2, 3:
            update(memory: .normal)
            update(memory: index == 2 ? .warning : .critical)
        case 4:
            busyFor = Double(Self.busyMinutes * 60)
            announce(.busy)
        default:
            update(heat: .nominal)
            update(memory: .normal)
        }
    }
    #endif
}
