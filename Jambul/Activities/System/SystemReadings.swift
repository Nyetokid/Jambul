import Darwin
import Foundation

/// Readings of the Mac itself: how much memory is in use, how busy and how hot the CPU is, and which app uses the most
/// CPU or memory. Each is read when asked for, nothing here keeps watch, and none of them needs the main actor.
enum SystemReadings {
    // MARK: - Memory

    /// Memory in use and installed, in bytes.
    struct Memory: Equatable, Sendable {
        var used: UInt64
        var total: UInt64

        /// How full memory is, from 0 to 1.
        var fraction: Double { total > 0 ? min(Double(used) / Double(total), 1) : 0 }
    }

    /// Memory in use as Activity Monitor counts it (`inUse(_:pageSize:)`), out of what is installed.
    static func memory() -> Memory? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Memory(used: inUse(stats, pageSize: UInt64(getpagesize())),
                      total: ProcessInfo.processInfo.physicalMemory)
    }

    /// Activity Monitor's Memory Used: what apps hold (less what they marked purgeable), what the system wired down,
    /// and what the compressor keeps. Cached files don't count, since macOS hands them back as soon as an app needs
    /// the room.
    static func inUse(_ stats: vm_statistics64_data_t, pageSize: UInt64) -> UInt64 {
        let held = UInt64(stats.internal_page_count)
        let apps = held - min(UInt64(stats.purgeable_count), held)
        return (apps + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * pageSize
    }

    // MARK: - CPU load

    /// The kernel's count of CPU ticks so far, across every core: how many were busy, out of all of them.
    struct Ticks: Equatable, Sendable {
        var busy: UInt32
        var total: UInt32

        /// The share of the ticks from `earlier` to these that were busy, from 0 to 1, or nil with none in between.
        /// The counts wrap around, so the difference does too.
        func load(since earlier: Ticks) -> Double? {
            let total = total &- earlier.total
            guard total > 0 else { return nil }
            return min(Double(busy &- earlier.busy) / Double(total), 1)
        }
    }

    static func ticks() -> Ticks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = user &+ system &+ nice
        return Ticks(busy: busy, total: busy &+ idle)
    }

    // MARK: - Disk

    /// The startup disk's room in bytes: what Finder calls available, which counts what macOS can clear on its own.
    struct Disk: Equatable, Sendable {
        var free: Int64
        var total: Int64

        /// How full the disk is, from 0 to 1.
        var usedFraction: Double { total > 0 ? min(max(1 - Double(free) / Double(total), 0), 1) : 0 }
    }

    /// About 40 ms the first time (measured), so not too often.
    static func disk() -> Disk? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity else { return nil }
        return Disk(free: free, total: Int64(total))
    }

    // MARK: - Temperature

    /// The hottest of the CPU's die sensors, in °C, or nil without them (`TemperatureSensors`).
    static func cpuTemperature() -> Double? {
        TemperatureSensors()?.hottest()
    }

    /// The CPU's die sensors, found once and then read as often as needed. They are read through IOKit's HID event
    /// system, which is private, so its functions are looked up at run time; without them, or on a Mac without such
    /// sensors, there are none. Reading all 16 takes about 17 ms on a MacBook Air M2 (measured), so keep it off the
    /// main actor.
    final class TemperatureSensors {
        private let hid: HIDSensors
        /// The sensors only work while their client lives: released early, reading them crashed (measured).
        private let client: CFTypeRef
        private let dies: [CFTypeRef]

        init?() {
            guard let hid = HIDSensors.shared,
                  let client = hid.create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
            // Apple's vendor page, temperature sensors.
            hid.setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
            let services = hid.copyServices(client)?.takeRetainedValue() as? [CFTypeRef] ?? []
            let dies = services.filter {
                (hid.copyProperty($0, "Product" as CFString)?.takeRetainedValue() as? String)?.contains("tdie") == true
            }
            guard !dies.isEmpty else { return nil }
            self.hid = hid
            self.client = client
            self.dies = dies
        }

        func hottest() -> Double? {
            var hottest: Double?
            for die in dies {
                guard let event = hid.copyEvent(die, SystemReadings.temperatureEvent, 0, 0)?.takeRetainedValue()
                else { continue }
                let value = hid.floatValue(event, Int32(SystemReadings.temperatureEvent << 16))
                // A sensor that isn't ready reads 0 or below.
                if value > 0, value < 150 { hottest = max(hottest ?? value, value) }
            }
            return hottest
        }
    }

    /// `kIOHIDEventTypeTemperature`.
    fileprivate static let temperatureEvent: Int64 = 15

    /// IOKit's private functions for reading HID sensors, looked up once.
    fileprivate struct HIDSensors: Sendable {
        typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Void
        typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
        typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
        typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
        typealias FloatValue = @convention(c) (CFTypeRef, Int32) -> Double

        let create: Create
        let setMatching: SetMatching
        let copyServices: CopyServices
        let copyProperty: CopyProperty
        let copyEvent: CopyEvent
        let floatValue: FloatValue

        static let shared: HIDSensors? = {
            let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
            func lookUp<Function>(_ name: String, as _: Function.Type) -> Function? {
                guard let iokit, let symbol = dlsym(iokit, name) else { return nil }
                return unsafeBitCast(symbol, to: Function.self)
            }
            guard let create = lookUp("IOHIDEventSystemClientCreate", as: Create.self),
                  let setMatching = lookUp("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
                  let copyServices = lookUp("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
                  let copyProperty = lookUp("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
                  let copyEvent = lookUp("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
                  let floatValue = lookUp("IOHIDEventGetFloatValue", as: FloatValue.self) else { return nil }
            return HIDSensors(create: create, setMatching: setMatching, copyServices: copyServices,
                              copyProperty: copyProperty, copyEvent: copyEvent, floatValue: floatValue)
        }()
    }

    // MARK: - Apps

    /// An app and how much it uses: CPU time over a while, or memory in bytes.
    struct App: Equatable, Sendable {
        var name: String
        var amount: UInt64
    }

    /// The app that used the most CPU over `interval`, its processes added up, among the owner's own: macOS keeps
    /// other users' processes, like WindowServer, to itself. Only one that kept at least a quarter of a core busy
    /// counts, so that while the load is in those others no idle app is named for it.
    static func busiestApp(over interval: Duration) async -> App? {
        let before = cpuTimes()
        let start = ContinuousClock.now
        try? await Task.sleep(for: interval)
        return busiestApp(from: before, to: cpuTimes(), over: (ContinuousClock.now - start) / .seconds(1))
    }

    /// The app that used the most CPU between two readings of `cpuTimes()` taken `elapsed` seconds apart, its
    /// processes added up, if it kept at least a quarter of a core busy. Only processes that did use the CPU are named.
    /// One that started in between used all its CPU time in between: a build's short compiler jobs count for Xcode.
    static func busiestApp(from before: [pid_t: UInt64], to after: [pid_t: UInt64], over elapsed: Double,
                           naming name: (pid_t) -> String = SystemReadings.appName(of:)) -> App? {
        var apps: [String: UInt64] = [:]
        for (pid, now) in after {
            let then = before[pid] ?? 0
            guard now > then else { continue }
            let app = name(pid)
            // A process that ended in between has no name left.
            guard !app.isEmpty else { continue }
            apps[app, default: 0] += now - then
        }
        guard let busiest = heaviest(apps) else { return nil }
        return seconds(fromMachTime: busiest.amount) >= elapsed / 4 ? busiest : nil
    }

    /// CPU time so far, in Mach time units, of each of the owner's processes that Jambul may read.
    static func cpuTimes() -> [pid_t: UInt64] {
        processes(named: false).mapValues(\.cpu)
    }

    static func seconds(fromMachTime machTime: UInt64) -> Double {
        var timebase = mach_timebase_info_data_t()
        guard mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom > 0 else { return 0 }
        return Double(machTime) * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }

    /// The app holding the most memory, its processes added up, among the owner's own.
    static func largestApp() -> App? {
        var apps: [String: UInt64] = [:]
        for process in processes(named: true).values {
            apps[process.app, default: 0] += process.footprint
        }
        return heaviest(apps)
    }

    private static func heaviest(_ apps: [String: UInt64]) -> App? {
        apps.filter { $0.value > 0 }.max { $0.value < $1.value }.map { App(name: $0.key, amount: $0.value) }
    }

    private struct Process {
        var app: String
        /// CPU time so far, in Mach time units.
        var cpu: UInt64
        /// Memory as Activity Monitor's Memory column counts it.
        var footprint: UInt64
    }

    /// Every process of the owner's that macOS lets Jambul read, except Jambul itself; `named` looks up which app each
    /// belongs to.
    private static func processes(named: Bool) -> [pid_t: Process] {
        let capacity = Int(proc_listallpids(nil, 0)) + 32
        guard capacity > 32 else { return [:] }
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size)))
        var result: [pid_t: Process] = [:]
        let me = getpid()
        for pid in pids.prefix(max(count, 0)) where pid > 0 && pid != me {
            var info = rusage_info_v4()
            let read = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard read == 0 else { continue }
            let app = named ? appName(of: pid) : ""
            // A process that ended in between has no name left.
            if named, app.isEmpty { continue }
            result[pid] = Process(app: app, cpu: info.ri_user_time + info.ri_system_time,
                                  footprint: info.ri_phys_footprint)
        }
        return result
    }

    static func appName(of pid: pid_t) -> String {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        if proc_pidpath(pid, &path, UInt32(path.count)) > 0,
           let name = appName(path: String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
                                          as: UTF8.self)) {
            return name
        }
        var name = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        proc_name(pid, &name, UInt32(name.count))
        return String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// What to call the program at `path`: the outermost app it sits in, so an app's helpers and the tools inside it
    /// count as that app (Chrome's helpers as Google Chrome, the compiler as Xcode). Otherwise the program's own name,
    /// or, for one named only by its version like Claude Code's `2.1.337`, the folder it comes from.
    static func appName(path: String) -> String? {
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") && $0.count > 4 }) {
            return String(app.dropLast(4))
        }
        guard let program = parts.last else { return nil }
        if program.contains(where: \.isLetter) { return String(program) }
        let plainFolders: Set<Substring> = ["versions", "bin", "libexec"]
        return parts.dropLast().reversed()
            .first { $0.contains(where: \.isLetter) && !plainFolders.contains($0) }
            .map(String.init)
    }

    /// Each call of `mach_host_self()` takes another reference to the host port, so it is taken once.
    private static let host = mach_host_self()
}

extension SystemReadings {
    /// What a warning about `topic` names, read off the main actor: for heat and hard work the app that used the most
    /// CPU over a second and the CPU's temperature, for memory the app holding the most and how much is in use.
    static func details(for topic: SystemActivity.Topic) async -> SystemActivity.Details {
        await Task.detached(priority: .utility) {
            switch topic {
            case .heat, .busy:
                let app = await busiestApp(over: .seconds(1))
                return SystemActivity.Details(app: app, temperature: cpuTemperature())
            case .memory:
                return SystemActivity.Details(app: largestApp(), memory: memory())
            }
        }.value
    }
}
