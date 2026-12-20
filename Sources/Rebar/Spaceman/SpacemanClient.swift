import Darwin
import Foundation
import os

/// Blocking client for spaceman's control socket.
///
/// Wire protocol from anomalyco/spaceman `src/control.rs` (`handle_client`, `read_command`):
/// one request line ending in `\n` (max 4 KiB), then the server replies `ok\n<payload>\n` or
/// `error\n<message>\n` and closes the connection.
enum SpacemanClient {
    private static let maxRequestBytes = 4 * 1024
    private static let maxResponseBytes = 4 * 1024 * 1024

    /// Sends `command`, returning the payload after `ok\n`, or nil on any error or timeout.
    static func send(
        _ command: String,
        supportDirectory: URL = RebarPaths.spacemanSupportDirectory,
        timeout: TimeInterval = 1.0
    ) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let request = trimmed + "\n"
        guard request.utf8.count <= maxRequestBytes else { return nil }

        let path = supportDirectory.appending(path: "control.sock").path(percentEncoded: false)
        let pathBytes = Array(path.utf8)
        var address = sockaddr_un()
        let pathCapacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !pathBytes.isEmpty, pathBytes.count + 1 <= pathCapacity else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return nil }

        let seconds = timeout.isFinite ? min(max(timeout, 0), 60) : 0
        let deadline = monotonicNow() &+ UInt64(seconds * 1_000_000_000)

        guard connect(fd: fd, address: &address, deadline: deadline) else { return nil }
        guard writeAll(fd: fd, bytes: Array(request.utf8), deadline: deadline) else { return nil }
        _ = Darwin.shutdown(fd, SHUT_WR)
        guard let response = readAll(fd: fd, deadline: deadline) else { return nil }
        return parse(response: response, command: trimmed)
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
                if response.count > maxResponseBytes {
                    Log.spaceman.error("spaceman reply exceeded \(maxResponseBytes, privacy: .public) bytes")
                    return nil
                }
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

    // MARK: - Reply parsing

    private static func parse(response: Data, command: String) -> String? {
        guard let text = String(data: response, encoding: .utf8) else { return nil }
        if text.hasPrefix("ok\n") {
            return trimTrailingNewlines(String(text.dropFirst(3)))
        }
        if text.hasPrefix("error\n") {
            let message = trimTrailingNewlines(String(text.dropFirst(6)))
            Log.spaceman.error(
                "spaceman rejected \(command, privacy: .public): \(message, privacy: .public)"
            )
            return nil
        }
        Log.spaceman.debug("spaceman returned an unexpected reply of \(response.count, privacy: .public) bytes")
        return nil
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
