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
    private(set) var problems: [Problem] = []
    private var lastProblemID: UUID?
    /// Only omit the name when the very same outcome is already in the review row below it.
    var resultSubtitle: String? {
        if let lastProblemID, lastProblemID == problems.first?.id { return nil }
        return lastResult?.subtitle
    }
    var tabTint: Color? { !problems.isEmpty ? .orange : isLive ? tint : nil }
    @ObservationIgnored private var batch = Batch()
    @ObservationIgnored private var pending: Task<Void, Never>?
    private var selected: UUID?
    var current: Run? { runs.first { $0.id == selected } ?? runs.first }
    let keepAwake: KeepAwakeActivity
    @ObservationIgnored private weak var activities: ActivityCenter?
    // A reporter's connection can be read before the wrapper's. Keep only a bounded set of early percentages.
    @ObservationIgnored private var earlyProgress: [UUID: Int] = [:]
    nonisolated static let limit = 32

    init(activities: ActivityCenter, keepAwake: KeepAwakeActivity) {
        self.activities = activities
        self.keepAwake = keepAwake
    }

    @discardableResult
    func receive(_ connection: UUID, _ data: Data?, at date: Date = .now) -> InputSocket.Reply? {
        guard let data else {
            finish(connection, status: nil, at: date)
            return nil
        }
        guard let event = try? JSONDecoder().decode(LiveEvent.self, from: data) else { return nil }
        switch event {
        case let .start(id, title):
            guard let title = LiveEvent.title(title),
                  !runs.contains(where: { $0.id == id || $0.connection == connection }) else { return .rejected }
            guard runs.count < Self.limit else { return .full }
            // Leave the usual six tabs alone until the first command. Its result stays on this tab until the next run.
            if runs.isEmpty, lastResult == nil { activities?.register(self) }
            lastResult = nil
            let run = Run(connection: connection, id: id, title: title, started: date)
            run.percent = earlyProgress.removeValue(forKey: id)
            runs.append(run)
            return .accepted
        case let .progress(id, percent):
            guard (0...100).contains(percent) else { return nil }
            if let run = runs.first(where: { $0.id == id }) {
                if percent > (run.percent ?? -1) { run.percent = percent }
            } else {
                if earlyProgress[id] == nil, earlyProgress.count == Self.limit { earlyProgress.removeAll() }
                earlyProgress[id] = max(earlyProgress[id] ?? 0, percent)
            }
        case let .finish(status):
            guard (0...255).contains(status) else { return nil }
            finish(connection, status: status, at: date)
        }
        return nil
    }

    func next() {
        guard let current, let index = runs.firstIndex(where: { $0 === current }) else { return }
        selected = runs[(index + 1) % runs.count].id
    }

    private func finish(_ connection: UUID, status: Int32?, at date: Date) {
        guard let index = runs.firstIndex(where: { $0.connection == connection }) else { return }
        let run = runs.remove(at: index)
        if selected == run.id { selected = nil }
        if status != 0 {
            let problem = Problem(id: run.id, name: run.title, status: status)
            if problems.count == Self.limit { problems.removeFirst() }
            problems.append(problem)
            if status == nil { batch.disconnected += 1 } else { batch.failed += 1 }
            if batch.problem?.status == nil { batch.problem = problem }
        } else {
            batch.done += 1
        }
        batch.name = run.title
        batch.duration = AgentActivity.duration(date.timeIntervalSince(run.started))
        // The last exit closes the batch immediately, so the island goes straight to its peek. If another
        // command keeps running, don't wait for it indefinitely or extend the window on every exit.
        if runs.isEmpty {
            keepAwake.commandsFinished()
            publish()
        } else if pending == nil {
            pending = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                self?.publish()
            }
        }
    }

    struct Problem {
        let id: UUID
        let name: String
        let status: Int32?
        var reason: String { status.map { String(localized: "Exit \($0)") } ?? String(localized: "Disconnected") }
    }

    func dismissProblem() {
        if !problems.isEmpty { problems.removeFirst() }
    }

    private struct Batch {
        var done = 0, failed = 0, disconnected = 0
        var name = "", duration = ""
        var problem: Problem?
        var single: Bool { done + failed + disconnected == 1 }
        var title: String {
            if single {
                guard let problem else { return String(localized: "Command done") }
                return problem.status == nil ? String(localized: "Command disconnected")
                    : String(localized: "Command failed · \(problem.reason)")
            }
            var parts = [String]()
            if done > 0 { parts.append(String(localized: "\(done) done")) }
            if failed > 0 { parts.append(String(localized: "\(failed) failed")) }
            if disconnected > 0 { parts.append(String(localized: "\(disconnected) disconnected")) }
            return parts.joined(separator: " · ")
        }
    }

    private func publish() {
        pending?.cancel()
        pending = nil
        let success = batch.problem == nil
        let subtitle = batch.single ? batch.name : batch.problem.map { "\($0.name) · \($0.reason)" }
        let peek = Peek(symbol: success ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                        tint: success ? tint : .orange, title: batch.title,
                        detail: batch.single ? batch.duration : nil, subtitle: subtitle,
                        duration: .seconds(4), source: id, topic: "completed",
                        motion: success ? .bounce : .shake, mascot: success ? .done : .sessionStopped)
        lastProblemID = batch.problem?.id
        batch = Batch()
        lastResult = peek
        activities?.peek(peek)
    }
}
