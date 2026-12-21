import Darwin
import Dispatch
import Foundation
import os

/// Spaceman-backed workspace provider.
///
/// Reads `workspace-state.json`, queries the control socket (`debug`, `status`), and watches
/// the support directory for change signals. Socket protocol: anomalyco/spaceman
/// `src/control.rs` (`handle_client`, `read_command`).
actor SpacemanProvider: WorkspaceProvider {
    nonisolated let changes: AsyncStream<Void>

    private let supportDirectory: URL
    private let configURL: URL
    private let ioQueue: DispatchQueue
    private let watcher: SpacemanDirectoryWatcher

    init(
        supportDirectory: URL = RebarPaths.spacemanSupportDirectory,
        configURL: URL? = nil
    ) {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.changes = stream
        self.supportDirectory = supportDirectory
        let defaultConfig = supportDirectory.standardizedFileURL == RebarPaths.spacemanSupportDirectory.standardizedFileURL
            ? RebarPaths.spacemanConfigURL
            : supportDirectory.appending(path: "config.toml")
        self.configURL = configURL ?? defaultConfig
        self.ioQueue = DispatchQueue(label: "com.rebar.spaceman.io", qos: .userInitiated, attributes: .concurrent)
        let watchQueue = DispatchQueue(label: "com.rebar.spaceman.watch", qos: .utility)
        let watcher = SpacemanDirectoryWatcher(directory: supportDirectory, queue: watchQueue) {
            continuation.yield(())
        }
        self.watcher = watcher
        watcher.start()
    }

    func snapshot() async -> WorkspaceSnapshot {
        let stateURL = supportDirectory.appending(path: "workspace-state.json")
        let queue = ioQueue
        async let debugJSON = fetch("debug")
        async let statusJSON = fetch("status")
        let stateJSON: Data? = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: try? Data(contentsOf: stateURL)) }
        }
        return await SpacemanParser.snapshot(
            stateJSON: stateJSON,
            debugJSON: debugJSON,
            statusJSON: statusJSON
        )
    }

    /// Reads spaceman's `[settings.gaps]` (read-only; never writes its config).
    func gaps() async -> SpacemanGaps? {
        let url = configURL
        let queue = ioQueue
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: SpacemanGapsReader.read(at: url))
            }
        }
    }

    nonisolated func fastSnapshot(previous: WorkspaceSnapshot, displays: [DisplayInfo]) -> WorkspaceSnapshot? {
        let stateURL = supportDirectory.appending(path: "workspace-state.json")
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return SpacemanParser.fastSnapshot(stateJSON: data, previous: previous, displays: displays)
    }

    func switchTo(_ ws: WorkspaceID) async {
        await send("switch \(ws)")
    }

    func step(_ dir: Direction) async {
        switch dir {
        case .next: await send("switch next")
        case .prev: await send("switch prev")
        }
    }

    private func fetch(_ command: String) async -> Data? {
        let directory = supportDirectory
        let queue = ioQueue
        return await withCheckedContinuation { continuation in
            queue.async {
                let payload = SpacemanClient.send(command, supportDirectory: directory).map { Data($0.utf8) }
                continuation.resume(returning: payload)
            }
        }
    }

    private func send(_ command: String) async {
        let directory = supportDirectory
        let queue = ioQueue
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                if SpacemanClient.send(command, supportDirectory: directory) == nil {
                    Log.spaceman.debug("spaceman command failed: \(command, privacy: .public)")
                }
                continuation.resume()
            }
        }
    }
}

/// Watches the spaceman support directory (not the file inode) with a vnode source so atomic
/// renames of `workspace-state.json` are seen. Re-opens after delete/rename. All fd and source
/// state is confined to `queue`.
private final class SpacemanDirectoryWatcher: @unchecked Sendable {
    private let directoryPath: String
    private let queue: DispatchQueue
    private let onChange: @Sendable () -> Void
    private var stateWatch: StateFileWatch
    private var source: DispatchSourceFileSystemObject?
    private var sourceToken: UInt64 = 0
    private var isStarted = false

    init(directory: URL, queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
        self.directoryPath = directory.path(percentEncoded: false)
        self.queue = queue
        self.onChange = onChange
        self.stateWatch = StateFileWatch(
            path: directory.appending(path: "workspace-state.json").path(percentEncoded: false)
        )
    }

    deinit {
        source?.setEventHandler(handler: nil)
        source?.cancel()
    }

    func start() {
        queue.async { [self] in
            guard !isStarted else { return }
            isStarted = true
            stateWatch.accept()
            openSource()
        }
    }

    func stop() {
        queue.async { [self] in
            isStarted = false
            closeSource()
        }
    }

    private func openSource() {
        let fd = open(directoryPath, O_EVTONLY)
        guard fd >= 0 else { return }
        sourceToken &+= 1
        let token = sourceToken
        let newSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: queue
        )
        newSource.setEventHandler { [weak self] in
            guard let self else { return }
            let events = newSource.data
            guard self.sourceToken == token else { return }
            // Filter log writes and identical state rewrites off the main thread.
            if self.stateWatch.changed() {
                self.onChange()
            }
            if events.contains(.delete) || events.contains(.rename) {
                self.closeSource()
                self.openSource()
            }
        }
        newSource.setCancelHandler {
            close(fd)
        }
        source = newSource
        newSource.resume()
    }

    private func closeSource() {
        guard let old = source else { return }
        source = nil
        sourceToken &+= 1
        old.setEventHandler(handler: nil)
        old.cancel()
    }
}
