import AppKit

// The CLI and the menu bar app share an executable. Only the latter registers as an accessory app.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 2 else { fail("Usage: swift scripts/stop-jambul.swift Jambul.app") }
let target = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.debikurnia.Jambul")
    .filter { $0.activationPolicy == .accessory && !$0.isTerminated }
guard apps.allSatisfy({ $0.bundleURL?.resolvingSymlinksInPath().path == target.path }) else {
    fail("Quit the other copy of Jambul before launching this build.")
}
for app in apps {
    let pid = app.processIdentifier
    guard pid > 0, !app.isTerminated else { continue }
    // SIGTERM, not Quit: Keep Awake can resume across a build.
    guard kill(pid, SIGTERM) == 0 || errno == ESRCH else { fail("Could not stop the running Jambul app.") }
    let deadline = ContinuousClock.now + .seconds(5)
    while !app.isTerminated {
        guard ContinuousClock.now < deadline else { fail("Jambul did not quit within five seconds.") }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
}
