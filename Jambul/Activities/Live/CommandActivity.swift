import SwiftUI

/// A run owns a connection from launch to exit. Short-lived progress reporters only know the run's ID.
@MainActor
@Observable
final class CommandActivity: IslandActivity {
    @Observable final class Run {
        let connection: UUID
        let id: UUID
        let title: String
        let started: Date
        var percent: Int?

        init(connection: UUID, id: UUID, title: String, started: Date) {
            self.connection = connection
            self.id = id
            self.title = title
            self.started = started
        }
    }

    let id = "commands"
    var title: String { String(localized: "Live Activities") }
    var tabSymbol: String { "terminal.fill" }
    var tint: Color { .mint }
    var isLive: Bool { !runs.isEmpty }
    var compactSlotWidth: CGFloat { 46 }
    var compactLeadingWidth: CGFloat { 20 }
    var compactGlyph: String? { "commands.terminal" }

    private(set) var runs: [Run] = []
    private(set) var lastResult: Peek?
    private var selected: UUID?
    var current: Run? { runs.first { $0.id == selected } ?? runs.first }
    let keepAwake: KeepAwakeActivity
    @ObservationIgnored private weak var activities: ActivityCenter?
    // A reporter's connection can be read before the wrapper's. Keep only a bounded set of early percentages.
    @ObservationIgnored private var earlyProgress: [UUID: Int] = [:]
    private static let limit = 32

    init(activities: ActivityCenter, keepAwake: KeepAwakeActivity) {
        self.activities = activities
        self.keepAwake = keepAwake
    }

    func receive(_ connection: UUID, _ data: Data?, at date: Date = .now) {
        guard let data else {
            finish(connection, status: nil, at: date)
            return
        }
        guard let event = try? JSONDecoder().decode(LiveEvent.self, from: data) else { return }
        switch event {
        case let .start(id, title):
            guard let title = LiveEvent.title(title), runs.count < Self.limit,
                  !runs.contains(where: { $0.id == id || $0.connection == connection }) else { return }
            // Leave the usual six tabs alone until the first command. Its result stays on this tab until the next run.
            if runs.isEmpty, lastResult == nil { activities?.register(self) }
            lastResult = nil
            let run = Run(connection: connection, id: id, title: title, started: date)
            run.percent = earlyProgress.removeValue(forKey: id)
            runs.append(run)
        case let .progress(id, percent):
            guard (0...100).contains(percent) else { return }
            if let run = runs.first(where: { $0.id == id }) {
                if percent > (run.percent ?? -1) { run.percent = percent }
            } else {
                if earlyProgress[id] == nil, earlyProgress.count == Self.limit { earlyProgress.removeAll() }
                earlyProgress[id] = max(earlyProgress[id] ?? 0, percent)
            }
        case let .finish(status):
            guard (0...255).contains(status) else { return }
            finish(connection, status: status, at: date)
        }
    }

    func next() {
        guard let current, let index = runs.firstIndex(where: { $0 === current }) else { return }
        selected = runs[(index + 1) % runs.count].id
    }

    private func finish(_ connection: UUID, status: Int32?, at date: Date) {
        guard let index = runs.firstIndex(where: { $0.connection == connection }) else { return }
        let run = runs.remove(at: index)
        if selected == run.id { selected = nil }
        if runs.isEmpty { keepAwake.commandsFinished() }
        let success = status == 0
        let title: String
        switch status {
        case 0: title = String(localized: "Command done")
        case let code?: title = String(localized: "Command failed · Exit \(code)")
        case nil: title = String(localized: "Command disconnected")
        }
        let peek = Peek(symbol: success ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                        tint: success ? tint : .orange, title: title,
                        detail: AgentActivity.duration(date.timeIntervalSince(run.started)), subtitle: run.title,
                        duration: .seconds(4), source: id, topic: run.id.uuidString,
                        motion: success ? .bounce : .shake, mascot: success ? .done : .sessionStopped)
        lastResult = peek
        activities?.peek(peek)
    }
}
