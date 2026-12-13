import Darwin
import Foundation

/// Only these fields cross into the app. In particular, the app never receives a command to execute.
enum LiveEvent: Codable, Equatable {
    case start(id: UUID, title: String)
    case progress(id: UUID, percent: Int)
    case finish(status: Int32)

    static let lineLimit = 1024

    var line: Data? {
        guard var data = try? JSONEncoder().encode(self), data.count <= Self.lineLimit else { return nil }
        data.append(10)
        return data
    }

    static func title(_ text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf8.count <= 160,
              !clean.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.isBidiControl
                  || CharacterSet.newlines.contains($0) }) else { return nil }
        return clean
    }
}

enum LiveCLI {
    static let socketPath = URL.applicationSupportDirectory.appending(path: "Jambul/live.sock").path
    private static let runID = "JAMBUL_RUN_ID"
    private static let help = """
        Usage: jambul run [--title NAME] -- COMMAND [ARG ...]
               jambul progress PERCENT   (inside a running command, 0–100)
               jambul --help | --version
        """

    /// Launch Services, AppKit and the test host may pass single-dash arguments to the menu bar app.
    static func isLaunchArgument(_ argument: String) -> Bool {
        ["-psn_", "-NS", "-Apple", "-XCTest", "-IDE"].contains { argument.hasPrefix($0) }
    }

    struct Command: Equatable {
        let title: String
        let index: Int

        init?(_ args: [String]) {
            let hasTitle = args.first == "--title"
            let separator = hasTitle ? 2 : 0
            guard args.count > separator + 1, args[separator] == "--", !args[separator + 1].isEmpty else { return nil }
            index = separator + 1
            let name = hasTitle ? args[1] : (args[index] as NSString).lastPathComponent
            guard let title = LiveEvent.title(name) else { return nil }
            self.title = title
        }
    }

    /// Called instead of starting AppKit. The wrapper stays in the terminal's foreground process group, as does
    /// the child. No shell, output capture or redirection: the command gets the original argument vector and tty.
    static func main(socketPath: String = LiveCLI.socketPath) -> Int32 {
        let args = Array(CommandLine.arguments.dropFirst(2))
        let verb = CommandLine.arguments[1]
        if verb == "--version", args.isEmpty {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            print("Jambul \(version ?? "development")")
            return 0
        }
        if ["--help", "-h"].contains(verb) || (["run", "progress"].contains(verb) && args == ["--help"]) {
            print(help)
            return 0
        }
        if verb == "progress" {
            guard args.count == 1, let percent = Int(args[0]), (0...100).contains(percent),
                  let raw = ProcessInfo.processInfo.environment[runID], let id = UUID(uuidString: raw),
                  let line = LiveEvent.progress(id: id, percent: percent).line else {
                return error(help, code: 64)
            }
            // A progress report is optional. A script using `set -e` must keep running if Jambul quits.
            InputConnection(path: socketPath)?.send(line)
            return 0
        }
        guard verb == "run", let command = Command(args) else { return error(help, code: 64) }
        let id = UUID()
        let connection = InputConnection(path: socketPath)
        let sent = LiveEvent.start(id: id, title: command.title).line.flatMap { connection?.send($0) } == true
        setenv(runID, id.uuidString, 1)
        if let path = Bundle.main.executableURL?.path { setenv("JAMBUL_CLI", path, 1) }
        let status = run(CommandLine.unsafeArgv.advanced(by: command.index + 2)) {
            guard sent, let connection else {
                warn("running without the island or Keep Awake; open Jambul to show commands.")
                return
            }
            switch connection.admission() {
            case .accepted: break
            case .full: warn("\(CommandActivity.limit) commands already running; this command is not monitored or covered by Keep Awake.")
            case .rejected: warn("command not monitored or covered by Keep Awake.")
            case nil: warn("monitoring unconfirmed; don't rely on Keep Awake for this command.")
            }
        }
        if let line = LiveEvent.finish(status: status).line { connection?.send(line) }
        return status
    }

    private static func run(_ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>, started: () -> Void) -> Int32 {
        var pid: pid_t = 0
        let result = posix_spawnp(&pid, argv[0], nil, nil, argv, environ)
        guard result == 0 else {
            return error(String(cString: strerror(result)), code: result == ENOENT ? 127 : 126)
        }
        // The terminal already sends interrupts to the child. If it handles one and carries on, keep waiting.
        // Install these dispositions only after spawning so the command doesn't inherit them.
        signal(SIGINT, SIG_IGN)
        signal(SIGQUIT, SIG_IGN)
        let queue = DispatchQueue(label: "com.debikurnia.Jambul.command")
        let child = pid
        let relays = [SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let relay = DispatchSource.makeSignalSource(signal: number, queue: queue)
            relay.setEventHandler { kill(child, number) }
            relay.resume()
            return relay
        }
        started()
        // Stop forwarding while the child's PID is still reserved, before waitpid reaps it.
        var info = siginfo_t()
        while waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
        for relay in relays { relay.cancel() }
        queue.sync {}
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 {
            if errno != EINTR { return error("Could not wait for the command", code: 1) }
        }
        // Darwin's WTERMSIG and WEXITSTATUS are function-like macros, unavailable to Swift.
        let signal = status & 0x7f
        return signal == 0 ? (status >> 8) & 0xff : 128 + signal
    }

    private static func warn(_ message: String) {
        FileHandle.standardError.write(Data("jambul: \(message)\n".utf8))
    }

    private static func error(_ message: String, code: Int32) -> Int32 {
        warn(message)
        return code
    }
}
