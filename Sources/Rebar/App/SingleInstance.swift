import Darwin
import Foundation

/// One bar per user session. A second `rebar` (e.g. a manual launch while the login item
/// runs) would stack a second bar and steal the control socket and pid file, so the bar
/// holds an exclusive `flock` on `bar.lock` for its whole life. The kernel drops the lock
/// when the process exits or crashes, so a stale lock can never block a restart.
/// `rebar snapshot` renders off-screen and never takes the lock.
enum SingleInstance {
    /// Kept open for the process lifetime; closing it would release the lock.
    nonisolated(unsafe) private static var lockFD: Int32 = -1

    static var lockURL: URL {
        RebarPaths.pidFileURL.deletingLastPathComponent().appending(path: "bar.lock")
    }

    /// Takes the lock, or returns false if another live bar holds it.
    static func acquire(at url: URL = lockURL) -> Bool {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            // Can't create the lock file: don't refuse to run over a cache-dir problem.
            Log.app.error("cannot open \(url.path, privacy: .public); running without the single-instance lock")
            return true
        }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return false
        }
        lockFD = fd
        return true
    }
}
