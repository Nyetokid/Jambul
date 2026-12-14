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

/// The Mac at a glance, on four cards: how hot it is, how much memory and CPU are in use, and how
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
        HStack(spacing: 8) {
            let heat = activity.heat
            let memory = activity.memory
            card("Temperature", tint: heat == .nominal ? .blue : heat.color,
                 value: snapshot.temperature.map(SystemActivity.temperature), label: heat.name,
                 alarm: heat >= .serious ? heat.color : nil) {
                if heat >= .serious {
                    Image(.volcano).transition(.opacity)
                } else {
                    Image(.mountain).transition(.opacity)
                }
            }
            .animation(Motion.tabStateChange, value: heat)
            card("Memory", tint: memory == .normal ? Color(red: 0.46, green: 0.9, blue: 0.74) : memory.color,
                 value: snapshot.memory.map { Self.bytes($0.used, style: .memory) },
                 label: memory == .critical ? String(localized: "Full", comment: "Memory: the Mac is out of it")
                    : snapshot.memory.map { String(localized: "of \(Self.bytes($0.total, style: .memory))") } ?? "",
                 alarm: memory == .critical ? memory.color : nil) {
                SystemMeter(style: .memory, fraction: snapshot.memory?.fraction)
            }
            card("CPU", tint: Color(red: 0.73, green: 0.63, blue: 1),
                 value: snapshot.load.map { $0.formatted(.percent.precision(.fractionLength(0))) },
                 label: snapshot.busiestApp.map { SystemActivity.shortName($0, limit: 16) } ?? String(localized: "CPU")) {
                SystemMeter(style: .cpu, fraction: snapshot.load)
            }
            card("Disk", tint: Color(red: 0.41, green: 0.71, blue: 0.94),
                 value: snapshot.disk.map { Self.bytes($0.free, style: .file) },
                 label: String(localized: "free", comment: "Disk space left")) {
                SystemMeter(style: .disk, fraction: snapshot.disk?.usedFraction)
            }
        }
        .frame(height: 88)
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

    private func card(_ name: LocalizedStringKey, tint: Color, value: String?, label: String, alarm: Color? = nil,
                      @ViewBuilder illustration: () -> some View) -> some View {
        VStack(spacing: 2) {
            illustration()
                .foregroundStyle(tint)
                .frame(height: 44)
            Text(value ?? "–")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(alarm ?? .white)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.76))
                .padding(.horizontal, 5)
                .frame(height: 14)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .illustratedCard(tint)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .help(Text(name))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text("\(value ?? "–") \(label)"))
    }
}

/// A single drawing per sample. Memory and CPU fill from the left, disk space in use from the bottom.
struct SystemMeter: View {
    enum Style { case memory, cpu, disk }
    let style: Style
    let fraction: Double?

    var body: some View {
        Canvas { context, size in
            let used = min(max(fraction ?? 0, 0), 1)
            let disk = style == .disk
            var marks = Path()
            for index in 0..<(disk ? 4 : 11) {
                let rect: CGRect
                if disk {
                    rect = CGRect(x: 21, y: 7 + CGFloat(index) * 8, width: 54, height: 6)
                } else {
                    let height: CGFloat = style == .memory ? 20 : 6 + CGFloat(index) * 2
                    rect = CGRect(x: 10.5 + CGFloat(index) * 7, y: 34 - height, width: 5, height: height)
                }
                marks.addRoundedRect(in: rect, cornerSize: CGSize(width: 2.5, height: 2.5))
            }
            context.fill(marks, with: .color(.white.opacity(0.15)))
            let fill = disk ? CGRect(x: 0, y: 37 - used * 30, width: size.width, height: used * 30)
                            : CGRect(x: 10.5, y: 0, width: used * 75, height: size.height)
            var active = context
            active.clip(to: Path(fill))
            active.fill(marks, with: .foreground)
            if disk {
                for index in 0..<4 {
                    let light = CGRect(x: 68, y: 8.5 + CGFloat(index) * 8, width: 3, height: 3)
                    context.fill(Path(ellipseIn: light), with: .color(.white.opacity(0.85)))
                }
            }
        }
        .frame(width: 96, height: 44)
    }
}
