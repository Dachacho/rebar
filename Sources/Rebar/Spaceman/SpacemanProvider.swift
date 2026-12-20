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
    private let ioQueue: DispatchQueue
    private let watcher: SpacemanDirectoryWatcher

    init(supportDirectory: URL = RebarPaths.spacemanSupportDirectory) {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.changes = stream
        self.supportDirectory = supportDirectory
        self.ioQueue = DispatchQueue(label: "com.rebar.spaceman.io", qos: .userInitiated)
        let watchQueue = DispatchQueue(label: "com.rebar.spaceman.watch", qos: .utility)
        let watcher = SpacemanDirectoryWatcher(directory: supportDirectory, queue: watchQueue) {
            continuation.yield(())
        }
        self.watcher = watcher
        watcher.start()
    }

    func snapshot() async -> WorkspaceSnapshot {
        let directory = supportDirectory
        let queue = ioQueue
        let stateURL = directory.appending(path: "workspace-state.json")
        let payloads = await withCheckedContinuation { (continuation: CheckedContinuation<SpacemanPayloads, Never>) in
            queue.async {
                let debugJSON = SpacemanClient.send("debug", supportDirectory: directory).map { Data($0.utf8) }
                let statusJSON = SpacemanClient.send("status", supportDirectory: directory).map { Data($0.utf8) }
                let stateJSON = try? Data(contentsOf: stateURL)
                continuation.resume(returning: SpacemanPayloads(
                    stateJSON: stateJSON,
                    debugJSON: debugJSON,
                    statusJSON: statusJSON
                ))
            }
        }
        return SpacemanParser.snapshot(
            stateJSON: payloads.stateJSON,
            debugJSON: payloads.debugJSON,
            statusJSON: payloads.statusJSON
        )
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

/// Boxes the three JSON documents returned from the blocking I/O queue.
private struct SpacemanPayloads: Sendable {
    let stateJSON: Data?
    let debugJSON: Data?
    let statusJSON: Data?
}

/// Watches the spaceman support directory (not the file inode) with a vnode source so atomic
/// renames of `workspace-state.json` are seen. Re-opens after delete/rename. All fd and source
/// state is confined to `queue`.
private final class SpacemanDirectoryWatcher: @unchecked Sendable {
    private let directoryPath: String
    private let queue: DispatchQueue
    private let onChange: @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var sourceToken: UInt64 = 0
    private var isStarted = false

    init(directory: URL, queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
        self.directoryPath = directory.path(percentEncoded: false)
        self.queue = queue
        self.onChange = onChange
    }

    deinit {
        source?.setEventHandler(handler: nil)
        source?.cancel()
    }

    func start() {
        queue.async { [self] in
            guard !isStarted else { return }
            isStarted = true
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
            self.onChange()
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
