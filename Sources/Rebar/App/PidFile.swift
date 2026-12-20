import Foundation

/// Pid file of the running bar, read by `rebar bench` and `rebar doctor`.
enum PidFile {
    static func write() {
        let url = RebarPaths.pidFileURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try String(getpid()).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            Log.app.error("cannot write pid file \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    static func removeIfOwned() {
        let url = RebarPaths.pidFileURL
        guard let contents = try? String(contentsOf: url, encoding: .utf8),
              contents.trimmingCharacters(in: .whitespacesAndNewlines) == String(getpid()) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
