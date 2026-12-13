import Darwin
import Foundation

/// The sending end of InputSocket. Sending never waits for the app to read.
final class InputConnection {
    private let descriptor: Int32

    init?(path: String) {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var noSignal: Int32 = 1
        // A background grandchild must not keep a finished command's connection alive.
        guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            close(fd)
            return nil
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { close(fd); return nil }
        descriptor = fd
    }

    deinit { close(descriptor) }

    /// Only the wrapper reads this, after the child has started. Never hold up a short command indefinitely.
    func admission(timeoutMilliseconds: Int32 = 75) -> InputSocket.Reply? {
        var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        var byte: UInt8 = 0
        guard poll(&item, 1, timeoutMilliseconds) > 0, Darwin.read(descriptor, &byte, 1) == 1 else { return nil }
        return InputSocket.Reply(rawValue: byte)
    }

    @discardableResult func send(_ data: Data) -> Bool {
        data.withUnsafeBytes { buffer in
            guard let start = buffer.baseAddress else { return false }
            var offset = 0
            while offset < buffer.count {
                let sent = write(descriptor, start.advanced(by: offset), buffer.count - offset)
                if sent < 0 && errno == EINTR { continue }
                guard sent > 0 else { return false }
                offset += sent
            }
            return true
        }
    }
}
