import Darwin
import Foundation

/// One bar per user session. A second `rebar` (e.g. a manual launch while the login item
/// runs) would stack a second bar and steal the control socket and pid file, so the bar
/// holds an exclusive `flock` on `bar.lock` for its whole life. The kernel drops the lock
/// when the process exits or crashes, so a stale lock can never block a restart.
/// `rebar snapshot` renders off-screen and never takes the lock. The settings process
/// uses the same mechanism with its own lock file (`SettingsProcess`).
enum SingleInstance {
    enum LockResult: Equatable {
        /// Lock taken; keep the descriptor open for as long as the lock should be held.
        case acquired(Int32)
        /// Another live process holds it.
        case held
        /// The lock file can't be opened (cache dir problem); callers run without it.
        case unavailable
    }

    /// Kept open for the bar's lifetime; closing it would release the lock.
    nonisolated(unsafe) private static var lockFD: Int32 = -1

    static var lockURL: URL {
        RebarPaths.pidFileURL.deletingLastPathComponent().appending(path: "bar.lock")
    }

    static func lock(_ url: URL) -> LockResult {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return .unavailable }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return .held
        }
        return .acquired(fd)
    }

    /// Takes the bar lock, or returns false if another live bar holds it.
    static func acquire(at url: URL = lockURL) -> Bool {
        switch lock(url) {
        case .acquired(let fd):
            lockFD = fd
            return true
        case .held:
            return false
        case .unavailable:
            // Don't refuse to run over a cache-dir problem.
            Log.app.error("cannot open \(url.path, privacy: .public); running without the single-instance lock")
            return true
        }
    }
}
