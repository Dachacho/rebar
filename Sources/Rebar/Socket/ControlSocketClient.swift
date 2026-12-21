import Darwin
import Foundation

enum ControlClientError: Error, Equatable, Sendable {
    case notRunning(String)
    case server(String)
    case io(String)
    case protocolError(String)

    var message: String {
        switch self {
        case .notRunning(let text), .server(let text), .io(let text), .protocolError(let text): text
        }
    }
}

/// Blocking client for rebar's own control socket (`~/Library/Caches/rebar/rebar.sock`).
/// One newline-terminated request per connection; `ok\n<payload>\n` or `error\n<message>\n`.
/// Callers in the CLI dispatch this off the main thread.
enum ControlSocketClient {
    private static let maxResponseBytes = 256 * 1024

    static func send(
        _ request: ControlRequest,
        socketPath: URL = RebarPaths.controlSocketURL,
        timeout: TimeInterval = 1.5
    ) -> Result<ControlReply, ControlClientError> {
        sendRaw(ControlProtocol.encodeRequest(request), socketPath: socketPath, timeout: timeout)
    }

    static func sendRaw(
        _ request: String,
        socketPath: URL = RebarPaths.controlSocketURL,
        timeout: TimeInterval = 1.5
    ) -> Result<ControlReply, ControlClientError> {
        let displayPath = (socketPath.path as NSString).abbreviatingWithTildeInPath
        let pathBytes = Array(socketPath.path.utf8)
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !pathBytes.isEmpty, pathBytes.count + 1 <= capacity else {
            return .failure(.io("invalid control socket path \(displayPath)"))
        }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            return .failure(.io("cannot create socket: \(String(cString: strerror(errno)))"))
        }
        defer { Darwin.close(fd) }
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
            return .failure(.io("cannot configure socket"))
        }

        let seconds = timeout.isFinite ? min(max(timeout, 0), 60) : 0
        let deadline = monotonicNow() &+ UInt64(seconds * 1_000_000_000)

        guard connect(fd: fd, address: &address, deadline: deadline) else {
            return .failure(connectFailure(fd: fd, deadline: deadline, displayPath: displayPath))
        }
        guard writeAll(fd: fd, bytes: Array(request.utf8), deadline: deadline) else {
            return .failure(.io("timed out sending request to bar at \(displayPath)"))
        }
        _ = Darwin.shutdown(fd, SHUT_WR)
        guard let response = readAll(fd: fd, deadline: deadline) else {
            return .failure(.io("timed out reading reply from bar at \(displayPath)"))
        }
        guard let text = String(data: response, encoding: .utf8) else {
            return .failure(.protocolError("bar returned a non-UTF-8 reply"))
        }
        if text.hasPrefix("ok\n") {
            return .success(.ok(trimTrailingNewlines(String(text.dropFirst(3)))))
        }
        if text.hasPrefix("error\n") {
            return .failure(.server(trimTrailingNewlines(String(text.dropFirst(6)))))
        }
        return .failure(.protocolError("unexpected reply from bar"))
    }

    private static func connectFailure(fd: Int32, deadline: UInt64, displayPath: String) -> ControlClientError {
        let code = errno
        if code == ENOENT || code == ECONNREFUSED || code == EACCES || code == ENOTSOCK {
            return .notRunning("bar is not running (no socket at \(displayPath))")
        }
        if monotonicNow() >= deadline {
            return .notRunning("bar is not running (timed out connecting to \(displayPath))")
        }
        return .io("cannot connect to bar at \(displayPath): \(String(cString: strerror(code)))")
    }

    // MARK: - Socket steps

    private static func connect(fd: Int32, address: inout sockaddr_un, deadline: UInt64) -> Bool {
        while true {
            let result = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    Darwin.connect(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            if result == 0 { return true }
            if errno == EINTR { continue }
            if errno == EINPROGRESS { break }
            return false
        }
        guard wait(fd: fd, events: Int16(POLLOUT), deadline: deadline) else { return false }
        var socketError: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        let readBack = getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &length)
        if readBack == 0 && socketError != 0 {
            errno = socketError
            return false
        }
        return readBack == 0 && socketError == 0
    }

    private static func writeAll(fd: Int32, bytes: [UInt8], deadline: UInt64) -> Bool {
        var offset = 0
        while offset < bytes.count {
            guard wait(fd: fd, events: Int16(POLLOUT), deadline: deadline) else { return false }
            let written = bytes.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
            }
            if written > 0 {
                offset += written
            } else if written == 0 {
                return false
            } else if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK {
                continue
            } else {
                return false
            }
        }
        return true
    }

    private static func readAll(fd: Int32, deadline: UInt64) -> Data? {
        var response = Data()
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            guard wait(fd: fd, events: Int16(POLLIN), deadline: deadline) else { return nil }
            let count = chunk.withUnsafeMutableBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.read(fd, base, buffer.count)
            }
            if count > 0 {
                response.append(contentsOf: chunk[0..<count])
                if response.count > maxResponseBytes { return nil }
            } else if count == 0 {
                return response
            } else if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK {
                continue
            } else {
                return nil
            }
        }
    }

    private static func wait(fd: Int32, events: Int16, deadline: UInt64) -> Bool {
        while true {
            let now = monotonicNow()
            guard now < deadline else { return false }
            let remainingNanos = deadline - now
            let remainingMillis = (remainingNanos + 999_999) / 1_000_000
            let timeoutMillis = Int32(min(remainingMillis, UInt64(Int32.max)))
            var descriptor = pollfd(fd: fd, events: events, revents: 0)
            let result = poll(&descriptor, 1, timeoutMillis)
            if result > 0 { return true }
            if result == 0 { return false }
            if errno == EINTR { continue }
            return false
        }
    }

    private static func monotonicNow() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    private static func trimTrailingNewlines(_ text: String) -> String {
        var end = text.endIndex
        while end > text.startIndex {
            let previous = text.index(before: end)
            let character = text[previous]
            guard character == "\n" || character == "\r" else { break }
            end = previous
        }
        return String(text[..<end])
    }
}
