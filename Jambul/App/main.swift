import AppKit

if CommandLine.arguments.dropFirst().first == SessionRelay.flag {
    SessionRelay.send(Array(CommandLine.arguments.dropFirst(2)))
} else if let verb = CommandLine.arguments.dropFirst().first, ["run", "progress", "--help"].contains(verb) {
    #if DEBUG
    // Let CLI tests send to their own listener, never the open island.
    if let path = ProcessInfo.processInfo.environment["JAMBUL_TEST_COMMAND_SOCKET"] {
        exit(LiveCLI.main(socketPath: path))
    }
    #endif
    exit(LiveCLI.main())
} else {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
}
