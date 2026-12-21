import Darwin
import Foundation

/// Atomic config writes that follow symlinks and keep the target's permissions
/// (SPEC §14.9). Writes a temp file in the target's directory, fsyncs it, then
/// renames it over the target; the symlink itself is left in place.
enum ConfigFileWriter {
    static func resolveTarget(_ url: URL) -> URL {
        var current = url
        for _ in 0..<16 {
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: current.path) else {
                return current
            }
            if destination.hasPrefix("/") {
                current = URL(fileURLWithPath: destination)
            } else {
                current = current.deletingLastPathComponent().appending(path: destination)
            }
        }
        return current
    }

    static func write(_ text: String, to url: URL) throws {
        let target = resolveTarget(url)
        let directory = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var info = stat()
        let hasTarget = stat(target.path, &info) == 0
        let permissions: mode_t = hasTarget ? (info.st_mode & 0o7777) : 0o644

        let temp = directory.appending(path: ".rebar-config-\(UUID().uuidString).tmp")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, permissions)
        guard fd >= 0 else { throw ConfigWriteError(errno: errno, path: target.path) }
        var keepTemp = true
        defer {
            if keepTemp { unlink(temp.path) }
        }
        guard fchmod(fd, permissions) == 0 else {
            let code = errno
            close(fd)
            throw ConfigWriteError(errno: code, path: target.path)
        }
        let bytes = Array(text.utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
            }
            if written > 0 {
                offset += written
            } else if written < 0, errno == EINTR {
                continue
            } else {
                let code = errno
                close(fd)
                throw ConfigWriteError(errno: code, path: target.path)
            }
        }
        guard fsync(fd) == 0 else {
            let code = errno
            close(fd)
            throw ConfigWriteError(errno: code, path: target.path)
        }
        guard close(fd) == 0 else { throw ConfigWriteError(errno: errno, path: target.path) }
        guard rename(temp.path, target.path) == 0 else {
            throw ConfigWriteError(errno: errno, path: target.path)
        }
        keepTemp = false
    }
}

struct ConfigWriteError: Error, Sendable, Equatable, CustomStringConvertible {
    var errno: Int32
    var path: String

    var description: String {
        "cannot write \(path): \(String(cString: strerror(errno)))"
    }
}
