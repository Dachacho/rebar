import Darwin
import Foundation

/// Watches a config file (and the symlinked target it resolves to) with vnode
/// sources and calls `onChange` on the main actor after a debounce. Used by the
/// settings window to pick up hand edits while it is open.
@MainActor
final class ConfigFileWatcher {
    let path: URL
    private let interval: TimeInterval
    private let onChange: @MainActor () -> Void
    private var isWatching = false
    private var directorySource: DispatchSourceFileSystemObject?
    private var directoryFD: Int32 = -1
    private var watchedDirectory: URL?
    private var fileSource: DispatchSourceFileSystemObject?
    private var fileFD: Int32 = -1
    private var fileURL: URL?
    private var debounceWorkItem: DispatchWorkItem?

    init(path: URL, interval: TimeInterval = 0.15, onChange: @escaping @MainActor () -> Void) {
        self.path = path
        self.interval = interval
        self.onChange = onChange
    }

    deinit {
        directorySource?.cancel()
        fileSource?.cancel()
    }

    func start() {
        guard !isWatching else { return }
        isWatching = true
        installDirectoryWatcher()
        installFileWatcherIfNeeded()
    }

    func stop() {
        guard isWatching else { return }
        isWatching = false
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        directorySource?.cancel()
        directorySource = nil
        directoryFD = -1
        watchedDirectory = nil
        fileSource?.cancel()
        fileSource = nil
        fileFD = -1
        fileURL = nil
    }

    private var watchedTargetURL: URL {
        ConfigFileWriter.resolveTarget(path)
    }

    private var watchDirectory: URL {
        watchedTargetURL.deletingLastPathComponent()
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private var idealWatchDirectory: URL {
        var candidate = watchDirectory
        while !isDirectory(candidate) {
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }
            candidate = parent
        }
        if isDirectory(candidate) { return candidate }
        return RebarPaths.homeDirectory
    }

    private func installDirectoryWatcher() {
        directorySource?.cancel()
        directorySource = nil
        let target = idealWatchDirectory
        let fd = open(target.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.didFire() }
        }
        source.setCancelHandler { close(fd) }
        directoryFD = fd
        watchedDirectory = target
        directorySource = source
        source.resume()
    }

    private func directoryIdentityMatches() -> Bool {
        guard let watched = watchedDirectory, directoryFD >= 0 else { return false }
        var fdInfo = Darwin.stat()
        var pathInfo = Darwin.stat()
        guard Darwin.fstat(directoryFD, &fdInfo) == 0,
              stat(watched.path, &pathInfo) == 0 else { return false }
        return fdInfo.st_ino == pathInfo.st_ino && fdInfo.st_dev == pathInfo.st_dev
    }

    private func installFileWatcherIfNeeded() {
        guard isWatching else { return }
        let target = watchedTargetURL
        if fileSource != nil, fileIdentityMatches(), fileURL == target { return }
        fileSource?.cancel()
        fileSource = nil
        fileFD = -1
        fileURL = nil
        let fd = open(target.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.didFire() }
        }
        source.setCancelHandler { close(fd) }
        fileFD = fd
        fileURL = target
        fileSource = source
        source.resume()
    }

    private func fileIdentityMatches() -> Bool {
        guard let target = fileURL, fileFD >= 0 else { return false }
        var fdInfo = Darwin.stat()
        var pathInfo = Darwin.stat()
        guard Darwin.fstat(fileFD, &fdInfo) == 0,
              stat(target.path, &pathInfo) == 0 else { return false }
        return fdInfo.st_ino == pathInfo.st_ino && fdInfo.st_dev == pathInfo.st_dev
    }

    private func didFire() {
        guard isWatching else { return }
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.fireAndRearm() }
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: item)
    }

    private func fireAndRearm() {
        guard isWatching else { return }
        debounceWorkItem = nil
        if watchedDirectory != idealWatchDirectory || !directoryIdentityMatches() {
            installDirectoryWatcher()
        }
        installFileWatcherIfNeeded()
        onChange()
    }
}
