import Darwin
import Foundation

/// Change detector for spaceman's `workspace-state.json`.
///
/// spaceman rewrites the file every second or two even when nothing changed (observed
/// 2026-12-21: mtime bumps with identical bytes), so an mtime change alone would cost a
/// socket `debug` round trip and a parse each time. The file is ~1.5 KB, so a content
/// digest is checked first; only different bytes count as a change.
struct StateFileWatch: Sendable {
    private let path: String
    private var mtime: UInt64?
    private var digest: Int?

    init(path: String = RebarPaths.spacemanSupportDirectory.appending(path: "workspace-state.json").path(percentEncoded: false)) {
        self.path = path
    }

    /// True when the file's bytes differ from the last `accept()` or `changed()` hit.
    /// Cheap when the mtime is unchanged (one `stat`).
    mutating func changed() -> Bool {
        let now = statMtime()
        guard now != mtime else { return false }
        mtime = now
        let nextDigest = contentDigest()
        guard nextDigest != digest else { return false }
        digest = nextDigest
        return true
    }

    /// Records the file as seen; call right before reading workspace state.
    mutating func accept() {
        mtime = statMtime()
        digest = contentDigest()
    }

    private func statMtime() -> UInt64? {
        path.withCString { pointer -> UInt64? in
            var info = stat()
            guard stat(pointer, &info) == 0 else { return nil }
            return UInt64(bitPattern: Int64(info.st_mtimespec.tv_sec)) &* 1_000_000_000
                &+ UInt64(info.st_mtimespec.tv_nsec)
        }
    }

    private func contentDigest() -> Int? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        var hasher = Hasher()
        hasher.combine(data)
        return hasher.finalize()
    }
}
