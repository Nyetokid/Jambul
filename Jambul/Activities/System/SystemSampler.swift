import Foundation

/// The System tab's numbers at one moment.
struct SystemSnapshot: Equatable, Sendable {
    /// The CPU's temperature in °C.
    var temperature: Double?
    var memory: SystemReadings.Memory?
    /// The share of the CPU in use since the reading before; nil for the first.
    var load: Double?
    /// The app using the most CPU, while the load is heavy.
    var busiestApp: String?
    var disk: SystemReadings.Disk?
}

/// Reads the System tab's numbers while it shows, off the main actor. It keeps what the next reading needs: the last
/// tick and CPU time counts, the temperature sensors, and the disk's last reading, which changes slowly and costs more.
/// It goes with the tab, and the sensors with it.
actor SystemSampler {
    /// How often the tab reads the Mac.
    static let interval: Duration = .seconds(2)
    private static let diskInterval: Duration = .seconds(30)

    private var sensors: SystemReadings.TemperatureSensors?
    private var lookedForSensors = false
    private var lastTicks: SystemReadings.Ticks?
    private var lastCPUTimes: [pid_t: UInt64] = [:]
    private var lastRead: ContinuousClock.Instant?
    private var disk: SystemReadings.Disk?
    private var diskRead: ContinuousClock.Instant?

    func read() -> SystemSnapshot {
        if !lookedForSensors {
            sensors = SystemReadings.TemperatureSensors()
            lookedForSensors = true
        }
        let now = ContinuousClock.now
        let ticks = SystemReadings.ticks()
        let load = ticks.flatMap { ticks in lastTicks.flatMap { ticks.load(since: $0) } }
        let cpuTimes = SystemReadings.cpuTimes()
        var busiest: String?
        if let load, load >= SystemActivity.busyLoad, let lastRead {
            busiest = SystemReadings.busiestApp(from: lastCPUTimes, to: cpuTimes, over: (now - lastRead) / .seconds(1))?
                .name
        }
        if diskRead.map({ now - $0 >= Self.diskInterval }) ?? true {
            disk = SystemReadings.disk()
            diskRead = now
        }
        lastTicks = ticks
        lastCPUTimes = cpuTimes
        lastRead = now
        return SystemSnapshot(temperature: sensors?.hottest(), memory: SystemReadings.memory(), load: load,
                              busiestApp: busiest, disk: disk)
    }
}
