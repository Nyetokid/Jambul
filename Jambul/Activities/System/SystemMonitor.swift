import AppKit
import Darwin

/// Tells `SystemActivity` how hot and how short of memory macOS says the Mac is, starting with how things stand and
/// then as they change: from the thermal state notification and a memory pressure source. macOS sends both on its own,
/// so nothing polls. The thermal state's notification came the moment the kernel's own did (measured).
@MainActor
final class SystemMonitor {
    var onHeat: (@MainActor (SystemActivity.Heat) -> Void)?
    var onMemory: (@MainActor (SystemActivity.Memory) -> Void)?
    /// As the Mac goes to sleep, and as it fully wakes.
    var onSleep: (@MainActor () -> Void)?
    var onWake: (@MainActor () -> Void)?
    private var thermalObserver: (any NSObjectProtocol)?
    private var memorySource: (any DispatchSourceMemoryPressure)?
    private var sleepObservers: [any NSObjectProtocol] = []

    /// The app keeps the monitor for its whole life, so it never needs to stop.
    func start() {
        guard thermalObserver == nil else { return }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reportHeat() }
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reportMemory() }
        }
        source.activate()
        memorySource = source
        let workspace = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                  queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onSleep?() }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                  queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onWake?() }
            },
        ]
        reportHeat()
        reportMemory()
    }

    #if DEBUG
    /// Reports how things stand now, as if they had just changed: it ends a debug sample.
    func reportNow() {
        reportHeat()
        reportMemory()
    }
    #endif

    private func reportHeat() {
        onHeat?(SystemActivity.Heat(ProcessInfo.processInfo.thermalState))
    }

    /// The level comes from the kernel rather than the event, so it is right whichever event came last.
    private func reportMemory() {
        guard let level = Self.memoryPressure() else { return }
        onMemory?(level)
    }

    /// The kernel's memory pressure: 1 normal, 2 warning, 4 critical.
    nonisolated static func memoryPressure() -> SystemActivity.Memory? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return switch level {
        case 4: .critical
        case 2: .warning
        default: .normal
        }
    }
}
