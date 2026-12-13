import Darwin
import Foundation
import os

/// A Unix socket for local updates. Hooks send one input per connection. A running command keeps its connection
/// open and sends one line per event, so even an abrupt disconnect ends the activity.
///
/// The socket sits in a folder only the owner can open, so no other account on the Mac can reach it, and only files
/// macOS keeps for the owner name it. A Unix socket's path is limited to 103 bytes.
final class InputSocket: @unchecked Sendable {
    /// The most an input may hold. Claude Code's status line input is a few kilobytes, and a hook's mostly too, though
    /// one after a tool ran carries what the tool returned.
    static let maxInput = 256 * 1024

    let path: String
    /// What it listens for, for the log.
    private let name: String
    /// Whether an input larger than `maxInput` still arrives, cut to its first `maxInput` bytes, rather than not at all.
    private let keepsStartOfLargeInput: Bool
    private let lineLimit: Int?
    /// A single byte back to a command wrapper. Hooks and progress reporters don't need replies.
    enum Reply: UInt8 { case accepted = 1, full, rejected }
    private let receive: @MainActor @Sendable (UUID, Data?) -> Reply?
    /// Everything below is touched only on `queue`.
    private let queue: DispatchQueue
    private var listener: DispatchSourceRead?
    private struct Client {
        let source: DispatchSourceRead
        let id = UUID()
        var data = Data()
        var lines = 0
    }
    private var clients: [Int32: Client] = [:]
    /// Keep a slot occupied until EOF reaches the main queue, not just until the sender hangs up.
    private var lineClients = 0

    convenience init(path: String, name: String = "Claude Code's status line", keepsStartOfLargeInput: Bool = false,
                     onInput: @escaping @MainActor @Sendable (Data) -> Void) {
        self.init(path: path, name: name, lineLimit: nil, keepsStartOfLargeInput: keepsStartOfLargeInput) { _, data in
            if let data, !data.isEmpty { onInput(data) }
            return nil
        }
    }

    /// In line mode a nil payload ends the connection, including on an oversized record or a read error.
    init(path: String, name: String, lineLimit: Int?, keepsStartOfLargeInput: Bool = false,
         receive: @escaping @MainActor @Sendable (UUID, Data?) -> Reply?) {
        self.path = path
        self.name = name
        self.lineLimit = lineLimit
        self.keepsStartOfLargeInput = keepsStartOfLargeInput
        self.receive = receive
        queue = DispatchQueue(label: "com.debikurnia.Jambul.socket.\((path as NSString).lastPathComponent)")
    }

    deinit {
        listener?.cancel()
    }

    /// Opens the socket, replacing one a previous run left behind.
    func start() throws {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        // Checked before anything on disk changes.
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }

        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        var existing = stat()
        if lstat(path, &existing) == 0 {
            guard existing.st_mode & S_IFMT == S_IFSOCK else { throw POSIXError(.EEXIST) }
            unlink(path)
        }

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(descriptor, 8) == 0 else {
            let error = errno
            close(descriptor)
            throw POSIXError(.init(rawValue: error) ?? .EIO)
        }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptClients(on: descriptor) }
        source.setCancelHandler { close(descriptor) }
        queue.sync { listener = source }
        source.resume()
        Logger.activities.notice("listening for \(self.name, privacy: .public)")
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            for descriptor in Array(clients.keys) { finish(descriptor, delivering: nil) }
        }
        unlink(path)
    }

    private func acceptClients(on listener: Int32) {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            if lineLimit != nil {
                guard lineClients < 64 else { close(client); continue }
                lineClients += 1
            }
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) | O_NONBLOCK)
            var noSigPipe: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            let source = DispatchSource.makeReadSource(fileDescriptor: client, queue: queue)
            source.setEventHandler { [weak self] in self?.read(client) }
            source.setCancelHandler { close(client) }
            clients[client] = Client(source: source)
            source.resume()
        }
    }

    private func read(_ client: Int32) {
        guard var entry = clients[client] else { return }
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = Darwin.read(client, &buffer, buffer.count)
            if count > 0 {
                entry.data.append(contentsOf: buffer[..<count])
                if let lineLimit {
                    while let end = entry.data.firstIndex(of: 10) {
                        let line = entry.data[..<end]
                        // At most a start and finish, or a single percentage from a reporter.
                        guard entry.lines < 2, !line.isEmpty, line.count <= lineLimit else {
                            return finish(client, delivering: nil)
                        }
                        entry.lines += 1
                        deliver(entry.id, Data(line), client: client)
                        entry.data.removeSubrange(...end)
                    }
                    guard entry.data.count <= lineLimit else { return finish(client, delivering: nil) }
                } else if entry.data.count > Self.maxInput {
                    finish(client, delivering: keepsStartOfLargeInput ? entry.data.prefix(Self.maxInput) : nil)
                    return
                }
            } else if count == 0 {
                finish(client, delivering: lineLimit == nil ? entry.data : nil)
                return
            } else if errno == EAGAIN || errno == EWOULDBLOCK {
                clients[client] = entry
                return
            } else {
                finish(client, delivering: nil)
                return
            }
        }
    }

    private func finish(_ client: Int32, delivering data: Data?) {
        guard let entry = clients.removeValue(forKey: client) else { return }
        entry.source.cancel()
        deliver(entry.id, data)
        if lineLimit != nil {
            DispatchQueue.main.async { [weak self] in
                self?.queue.async { [weak self] in self?.lineClients -= 1 }
            }
        }
    }

    private func deliver(_ id: UUID, _ data: Data?, client: Int32? = nil) {
        // A short command can start and finish in one read. Keep both events and EOF in wire order.
        DispatchQueue.main.async { [weak self, receive] in
            guard let reply = receive(id, data), let client else { return }
            self?.queue.async { [weak self] in
                // The wrapper may have exited and its descriptor been reused before the main queue replied.
                guard let self, self.clients[client]?.id == id else { return }
                var byte = reply.rawValue
                _ = Darwin.write(client, &byte, 1)
                if reply != .accepted { self.finish(client, delivering: nil) }
            }
        }
    }
}
