import SwiftUI

extension SystemActivity {
    var tabSymbol: String { "cpu" }

    /// No color of its own: the symbol is white while all is well, and takes the color of what isn't otherwise.
    var tabTint: Color? {
        if memory == .critical { return memory.color }
        if heat >= .serious { return heat.color }
        if memory == .warning { return memory.color }
        return nil
    }

    var tab: some View { SystemTab(activity: self) }
}

extension SystemActivity.Heat {
    /// Green while all is well, then yellow, orange and red.
    var color: Color {
        switch self {
        case .nominal: .green
        case .fair: .yellow
        case .serious: .orange
        case .critical: .red
        }
    }

    var name: String {
        switch self {
        case .nominal: String(localized: "Normal", comment: "The Mac's heat")
        case .fair: String(localized: "Warm", comment: "The Mac's heat")
        case .serious: String(localized: "Hot", comment: "The Mac's heat")
        case .critical: String(localized: "Too hot", comment: "The Mac's heat")
        }
    }
}

extension SystemActivity.Memory {
    /// Green, yellow and red, as Activity Monitor draws memory pressure.
    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .yellow
        case .critical: .red
        }
    }
}

/// The Mac at a glance, on four cards laid out like Home's: how hot it is, how much memory and CPU are in use, and how
/// much of the disk is free. Heat and memory pressure come from macOS as they change; the numbers are read every two
/// seconds while the tab shows (`SystemSampler`). They change too often to roll like the usage limits: each roll costs
/// CPU, and this tab would pay it every two seconds.
struct SystemTab: View {
    let activity: SystemActivity
    @Environment(\.islandIsVisible) private var isVisible
    @State private var snapshot: SystemSnapshot

    /// - Parameter snapshot: What it shows until the first reading; previews and tests pass their own.
    init(activity: SystemActivity, snapshot: SystemSnapshot = SystemSnapshot()) {
        self.activity = activity
        _snapshot = State(initialValue: snapshot)
    }

    var body: some View {
        HStack(spacing: HomeCardStyle.spacing) {
            card(symbol: "thermometer.medium", color: activity.heat.color,
                 value: snapshot.temperature.map(SystemActivity.temperature),
                 isAlarming: activity.heat >= .serious, label: activity.heat.name)
            card(symbol: "memorychip", color: activity.memory.color, fraction: snapshot.memory?.fraction,
                 value: snapshot.memory.map { Self.bytes($0.used, style: .memory) },
                 isAlarming: activity.memory == .critical,
                 label: activity.memory == .critical
                    ? String(localized: "Full", comment: "Memory: the Mac is out of it")
                    : snapshot.memory.map { String(localized: "of \(Self.bytes($0.total, style: .memory))") } ?? "")
            card(symbol: "cpu", fraction: snapshot.load,
                 value: snapshot.load.map { $0.formatted(.percent.precision(.fractionLength(0))) },
                 label: snapshot.busiestApp.map { SystemActivity.shortName($0, limit: 16) }
                    ?? String(localized: "CPU"))
            card(symbol: "internaldrive", fraction: snapshot.disk?.usedFraction,
                 value: snapshot.disk.map { Self.bytes($0.free, style: .file) },
                 label: String(localized: "free", comment: "Disk space left"))
        }
        .frame(maxHeight: HomeCardStyle.height)
        .task(id: isVisible) {
            guard isVisible else { return }
            let sampler = SystemSampler()
            show(await sampler.read())
            // The load needs two readings: the second comes quickly, so it shows as the island finishes opening.
            try? await Task.sleep(for: .milliseconds(150))
            while !Task.isCancelled {
                show(await sampler.read())
                try? await Task.sleep(for: SystemSampler.interval)
            }
        }
    }

    /// A first reading has no load yet: the one shown before, if any, stays until the next.
    private func show(_ reading: SystemSnapshot) {
        var reading = reading
        if reading.load == nil {
            reading.load = snapshot.load
            reading.busiestApp = snapshot.busiestApp
        }
        snapshot = reading
    }

    /// Three digits at most, like "246 GB" or "4.58 GB", so a number never has to shrink to fit its card.
    static func bytes(_ count: some BinaryInteger, style: ByteCountFormatter.CountStyle) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = style
        formatter.isAdaptive = false
        return formatter.string(fromByteCount: Int64(clamping: count))
    }

    /// A card: its symbol and how full it is at the top, the number large below, and what it is under that. A number
    /// not read yet shows as a dash.
    private func card(symbol: String, color: Color? = nil, fraction: Double? = nil, value: String?,
                      isAlarming: Bool = false, label: String) -> some View {
        HomeCardContent(Text(label)) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                Spacer(minLength: 0)
                if let fraction {
                    SystemBar(fraction: fraction, color: color ?? .white.opacity(0.75))
                }
            }
        } value: {
            Text(value ?? "–")
                .foregroundStyle(isAlarming ? AnyShapeStyle(color ?? .red) : AnyShapeStyle(.primary))
        }
        .homeCardFrame(fill: HomeCardStyle.fill)
        .accessibilityElement(children: .combine)
    }
}

/// How full something is, as a short bar beside a card's symbol.
private struct SystemBar: View {
    static let size = CGSize(width: 30, height: 4)
    let fraction: Double
    let color: Color

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.16))
            Capsule().fill(color)
                .frame(width: Self.size.width * min(max(fraction, 0), 1))
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}
