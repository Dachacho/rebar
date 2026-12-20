import Darwin
import Foundation
import os

/// Loads and live-reloads `config.toml` (SPEC §6, contract §10).
///
/// - Missing file → defaults, no error.
/// - Valid file → new config/resolved, error cleared.
/// - Invalid file → the last valid config stays live and the error is published.
@MainActor
final class ConfigStore {
    private(set) var config: Config
    private(set) var resolved: ResolvedConfig
    private(set) var error: ConfigError?
    let path: URL
    var onChange: (@MainActor () -> Void)?

    private static let debounceInterval: TimeInterval = 0.15

    private var isWatching = false
    private var directorySource: DispatchSourceFileSystemObject?
    private var directoryFD: Int32 = -1
    private var watchedDirectory: URL?
    private var fileSource: DispatchSourceFileSystemObject?
    private var fileFD: Int32 = -1
    private var debounceWorkItem: DispatchWorkItem?

    init(path: URL = RebarPaths.configURL) {
        self.path = path
        let defaults = Config()
        self.config = defaults
        self.resolved = defaults.resolve()
        self.error = nil
        loadInitial()
    }

    deinit {
        directorySource?.cancel()
        fileSource?.cancel()
    }

    // MARK: - Loading

    /// Initial synchronous load: invalid input falls back to defaults (plus the error).
    private func loadInitial() {
        let defaults = Config()
        guard FileManager.default.fileExists(atPath: path.path) else {
            config = defaults
            resolved = defaults.resolve()
            error = nil
            return
        }
        do {
            let source = try String(contentsOf: path, encoding: .utf8)
            let decoded = try ConfigLoader.decode(source, path: path.path)
            config = decoded
            resolved = decoded.resolve()
            error = nil
        } catch let configError as ConfigError {
            config = defaults
            resolved = defaults.resolve()
            error = configError
            Log.config.error("invalid config at \(self.path.path, privacy: .public): \(configError.description, privacy: .public)")
        } catch {
            config = defaults
            resolved = defaults.resolve()
            self.error = ConfigError(kind: .io, line: nil, column: nil, message: error.localizedDescription, path: path.path)
            Log.config.error("cannot read config at \(self.path.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Re-reads the file. Keeps the last valid config when the new content is invalid.
    /// - Returns: `true` when the effective config changed.
    @discardableResult
    func reload() -> Bool {
        let previousConfig = config
        let previousResolved = resolved
        let previousError = error

        var nextConfig = previousConfig
        var nextResolved = previousResolved
        var nextError: ConfigError?
        var configChanged = false

        if FileManager.default.fileExists(atPath: path.path) {
            do {
                let source = try String(contentsOf: path, encoding: .utf8)
                let decoded = try ConfigLoader.decode(source, path: path.path)
                if decoded != previousConfig {
                    configChanged = true
                    nextConfig = decoded
                    nextResolved = decoded.resolve()
                }
            } catch let configError as ConfigError {
                nextError = configError
            } catch {
                nextError = ConfigError(
                    kind: .io,
                    line: nil,
                    column: nil,
                    message: error.localizedDescription,
                    path: path.path
                )
            }
        } else {
            let defaults = Config()
            if defaults != previousConfig {
                configChanged = true
                nextConfig = defaults
                nextResolved = defaults.resolve()
            }
        }

        config = nextConfig
        resolved = nextResolved
        error = nextError

        if let nextError {
            if nextError != previousError {
                Log.config.error("invalid config at \(self.path.path, privacy: .public): \(nextError.description, privacy: .public)")
            }
        } else if previousError != nil {
            Log.config.info("config recovered at \(self.path.path, privacy: .public)")
        }

        if configChanged || nextError != previousError {
            onChange?()
        }
        return configChanged
    }

    // MARK: - Watching

    /// Watches the config directory (plus the file itself for in-place writes).
    func startWatching() {
        guard !isWatching else { return }
        isWatching = true
        installDirectoryWatcher()
        installFileWatcherIfNeeded()
    }

    /// Stops watching and discards any pending debounced reload.
    func stopWatching() {
        guard isWatching else { return }
        isWatching = false
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        cancelDirectoryWatcher()
        cancelFileWatcher()
    }

    private var configDirectory: URL {
        path.deletingLastPathComponent()
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }

    /// The config directory, or its nearest existing ancestor while it does not exist yet.
    private var idealWatchDirectory: URL {
        var candidate = configDirectory
        while !isDirectory(candidate) {
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }
            candidate = parent
        }
        if isDirectory(candidate) { return candidate }
        let home = RebarPaths.homeDirectory
        return isDirectory(home) ? home : candidate
    }

    private func installDirectoryWatcher() {
        cancelDirectoryWatcher()
        let target = idealWatchDirectory
        let fd = open(target.path, O_EVTONLY)
        guard fd >= 0 else {
            Log.config.error("cannot watch config directory \(target.path, privacy: .public) (errno \(errno, privacy: .public))")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.watcherDidFire()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        directoryFD = fd
        watchedDirectory = target
        directorySource = source
        source.resume()
    }

    private func cancelDirectoryWatcher() {
        directorySource?.cancel()
        directorySource = nil
        directoryFD = -1
        watchedDirectory = nil
    }

    private func directoryIdentityMatches() -> Bool {
        guard let watched = watchedDirectory, directoryFD >= 0 else { return false }
        var fdInfo = Darwin.stat()
        var pathInfo = Darwin.stat()
        guard Darwin.fstat(directoryFD, &fdInfo) == 0,
              stat(watched.path, &pathInfo) == 0 else { return false }
        return fdInfo.st_ino == pathInfo.st_ino && fdInfo.st_dev == pathInfo.st_dev
    }

    /// The directory vnode only sees entry changes (atomic saves, creates, deletes).
    /// A second vnode on the file catches in-place writes and symlinked targets.
    private func installFileWatcherIfNeeded() {
        guard isWatching else { return }
        guard FileManager.default.fileExists(atPath: path.path) else {
            cancelFileWatcher()
            return
        }
        if fileSource != nil && fileIdentityMatches() { return }
        cancelFileWatcher()
        let fd = open(path.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.watcherDidFire()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        fileFD = fd
        fileSource = source
        source.resume()
    }

    private func cancelFileWatcher() {
        fileSource?.cancel()
        fileSource = nil
        fileFD = -1
    }

    private func fileIdentityMatches() -> Bool {
        guard fileFD >= 0 else { return false }
        var fdInfo = Darwin.stat()
        var pathInfo = Darwin.stat()
        guard Darwin.fstat(fileFD, &fdInfo) == 0,
              stat(path.path, &pathInfo) == 0 else { return false }
        return fdInfo.st_ino == pathInfo.st_ino && fdInfo.st_dev == pathInfo.st_dev
    }

    private func watcherDidFire() {
        guard isWatching else { return }
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.debouncedWatcherWork()
            }
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval, execute: item)
    }

    private func debouncedWatcherWork() {
        guard isWatching else { return }
        debounceWorkItem = nil
        reload()
        rearmWatchersIfNeeded()
    }

    private func rearmWatchersIfNeeded() {
        guard isWatching else { return }
        let ideal = idealWatchDirectory
        if watchedDirectory != ideal || !directoryIdentityMatches() {
            installDirectoryWatcher()
        }
        installFileWatcherIfNeeded()
    }
}
