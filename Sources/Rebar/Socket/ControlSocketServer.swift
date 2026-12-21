import Darwin
import Foundation

/// Off-main Unix socket server for `rebar set` / `rebar get` (SPEC §14.7).
/// Owns the listening socket at `~/Library/Caches/rebar/rebar.sock` (0600),
/// reads one newline-terminated request per connection and hands it to the
/// main-actor handler. All socket I/O runs on background queues.
final class ControlSocketServer: @unchecked Sendable {
    typealias Handler = @Sendable (ControlRequest) async -> ControlReply

    private enum SocketError: Error {
        case message(String)

        var text: String {
            switch self {
            case .message(let text): text
            }
        }
    }

    private let socketPath: URL
    private let acceptQueue = DispatchQueue(label: "com.rebar.control.accept", qos: .utility)
    private let connectionQueue = DispatchQueue(label: "com.rebar.control.connections", qos: .utility, attributes: .concurrent)
    private var source: DispatchSourceRead?
    private var listenFD: Int32 = -1
    private var handler: Handler?
    private var ownsSocket = false

    init(socketPath: URL = RebarPaths.controlSocketURL) {
        self.socketPath = socketPath
    }

    @discardableResult
    func start(handler: @escaping Handler) -> Bool {
        acceptQueue.sync {
            stopLocked()
            self.handler = handler
            return startLocked()
        }
    }

    func stop() {
        acceptQueue.sync {
            stopLocked()
        }
    }

    // MARK: - Listen socket (acceptQueue)

    private func startLocked() -> Bool {
        let directory = socketPath.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            Log.control.error("cannot create control socket directory: \(error.localizedDescription, privacy: .public)")
            return false
        }
        unlink(socketPath.path)

        let pathBytes = Array(socketPath.path.utf8)
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !pathBytes.isEmpty, pathBytes.count + 1 <= capacity else {
            Log.control.error("control socket path is too long")
            return false
        }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            Log.control.error("cannot create control socket: \(String(cString: strerror(errno)), privacy: .public)")
            return false
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                Darwin.bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            Log.control.error("cannot bind control socket: \(String(cString: strerror(errno)), privacy: .public)")
            Darwin.close(fd)
            return false
        }
        ownsSocket = true
        guard Darwin.chmod(socketPath.path, 0o600) == 0 else {
            Log.control.error("cannot chmod control socket: \(String(cString: strerror(errno)), privacy: .public)")
            Darwin.close(fd)
            unlink(socketPath.path)
            ownsSocket = false
            return false
        }
        guard Darwin.listen(fd, 16) == 0 else {
            Log.control.error("cannot listen on control socket: \(String(cString: strerror(errno)), privacy: .public)")
            Darwin.close(fd)
            unlink(socketPath.path)
            ownsSocket = false
            return false
        }
        let flags = fcntl(fd, F_GETFL, 0)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
            Log.control.error("cannot configure control socket")
            Darwin.close(fd)
            unlink(socketPath.path)
            ownsSocket = false
            return false
        }

        let listener = DispatchSource.makeReadSource(fileDescriptor: fd, queue: acceptQueue)
        listener.setEventHandler { [weak self] in
            self?.acceptConnections()
        }
        listener.setCancelHandler {
            Darwin.close(fd)
        }
        listenFD = fd
        source = listener
        listener.resume()
        Log.control.info("control socket listening at \(self.socketPath.path, privacy: .public)")
        return true
    }

    private func stopLocked() {
        if let source {
            source.cancel()
        }
        source = nil
        listenFD = -1
        handler = nil
        if ownsSocket {
            unlink(socketPath.path)
            ownsSocket = false
        }
    }

    private func acceptConnections() {
        while listenFD >= 0 {
            let client = Darwin.accept(listenFD, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { break }
                break
            }
            var one: Int32 = 1
            _ = setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(client, F_GETFL, 0)
            if flags >= 0 {
                _ = fcntl(client, F_SETFL, flags | O_NONBLOCK)
            }
            let currentHandler = handler
            connectionQueue.async {
                Self.handleConnection(fd: client, handler: currentHandler)
            }
        }
    }

    // MARK: - One connection (connectionQueue / Swift concurrency)

    private static func handleConnection(fd: Int32, handler: Handler?) {
        let request: ControlRequest
        do {
            let line = try readLine(fd: fd)
            request = try ControlProtocol.parseRequest(line)
        } catch {
            let message: String
            if let socketError = error as? SocketError {
                message = socketError.text
            } else if let protocolError = error as? ControlProtocolError {
                message = protocolError.description
            } else {
                message = "invalid request"
            }
            send(ControlReply.error(message), fd: fd)
            return
        }
        guard let handler else {
            send(ControlReply.error("bar is stopping"), fd: fd)
            return
        }
        Task {
            let reply = await handler(request)
            send(reply, fd: fd)
        }
    }

    private static func send(_ reply: ControlReply, fd: Int32) {
        let bytes = Array(reply.wire.utf8)
        let deadline = monotonicNow() &+ 1_500_000_000
        _ = writeAll(fd: fd, bytes: bytes, deadline: deadline)
        Darwin.close(fd)
    }

    private static func readLine(fd: Int32) throws -> String {
        let deadline = monotonicNow() &+ 1_500_000_000
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            guard wait(fd: fd, events: Int16(POLLIN), deadline: deadline) else {
                throw SocketError.message("request timed out")
            }
            let count = chunk.withUnsafeMutableBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.read(fd, base, buffer.count)
            }
            if count > 0 {
                data.append(contentsOf: chunk[0..<count])
                if let newline = data.firstIndex(of: 0x0A) {
                    let lineData = data[data.startIndex..<newline]
                    guard let line = String(data: lineData, encoding: .utf8) else {
                        throw SocketError.message("request is not valid UTF-8")
                    }
                    return line
                }
                if data.count > ControlProtocol.maxRequestBytes {
                    throw SocketError.message("request too large")
                }
            } else if count == 0 {
                throw SocketError.message("request must end with a newline")
            } else if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK {
                continue
            } else {
                throw SocketError.message("cannot read request")
            }
        }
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
}
