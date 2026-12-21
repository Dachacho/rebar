import Darwin
import Foundation

/// Event-driven Focus monitor (SPEC §14.6). Reads the DND database on a utility
/// queue and watches it with vnode sources plus the DND distributed notifications.
/// Without Full Disk Access both `open` and the read fail; the module stays off.
@MainActor
final class FocusSource {
    private let queue = DispatchQueue(label: "com.rebar.focus.read", qos: .utility)
    private var onChange: (@MainActor (FocusInfo?) -> Void)?
    private(set) var isStarted = false
    private var notificationTokens: [NSObjectProtocol] = []
    private var directorySource: DispatchSourceFileSystemObject?
    private var assertionSource: DispatchSourceFileSystemObject?
    private var modeSource: DispatchSourceFileSystemObject?
    private var rearmTask: Task<Void, Never>?
    private var hasPublished = false
    private var lastPublished: FocusInfo?
    private var loggedWatchFailure = false

    private static let notificationNames = [
        "_NSDoNotDisturbEnabledNotification",
        "_NSDoNotDisturbDisabledNotification",
        "com.apple.donotdisturb.state.changed",
    ]

    init() {}

    func start(onChange: @escaping @MainActor (FocusInfo?) -> Void) {
        stop()
        self.onChange = onChange
        isStarted = true
        hasPublished = false
        lastPublished = nil
        loggedWatchFailure = false
        registerNotifications()
        installWatchers()
        refresh()
    }

    func stop() {
        isStarted = false
        rearmTask?.cancel()
        rearmTask = nil
        let center = DistributedNotificationCenter.default()
        for token in notificationTokens {
            center.removeObserver(token)
        }
        notificationTokens.removeAll()
        cancelWatchers()
        onChange = nil
    }

    private func registerNotifications() {
        let center = DistributedNotificationCenter.default()
        for name in Self.notificationNames {
            let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.notificationFired()
                }
            }
            notificationTokens.append(token)
        }
    }

    private func notificationFired() {
        guard isStarted else { return }
        if directorySource == nil && assertionSource == nil && modeSource == nil {
            installWatchers()
        }
        refresh()
    }

    private func refresh() {
        guard isStarted else { return }
        let assertions = RebarPaths.focusAssertionsURL
        let modes = RebarPaths.focusModeConfigurationsURL
        queue.async { [weak self] in
            let info = FocusReader.read(assertionsURL: assertions, modeConfigurationsURL: modes)
            Task { @MainActor [weak self] in
                self?.publish(info)
            }
        }
    }

    private func publish(_ info: FocusInfo?) {
        guard isStarted else { return }
        if hasPublished && lastPublished == info { return }
        hasPublished = true
        lastPublished = info
        onChange?(info)
    }

    // MARK: - File watchers

    private func installWatchers() {
        cancelWatchers()
        directorySource = makeWatcher(url: RebarPaths.focusDBDirectoryURL, directory: true)
        assertionSource = makeWatcher(url: RebarPaths.focusAssertionsURL, directory: false)
        modeSource = makeWatcher(url: RebarPaths.focusModeConfigurationsURL, directory: false)
        if directorySource == nil && assertionSource == nil && !loggedWatchFailure {
            loggedWatchFailure = true
            Log.sources.info("focus: cannot watch ~/Library/DoNotDisturb (Full Disk Access needed)")
        }
    }

    private func cancelWatchers() {
        directorySource?.cancel()
        directorySource = nil
        assertionSource?.cancel()
        assertionSource = nil
        modeSource?.cancel()
        modeSource = nil
    }

    private func makeWatcher(url: URL, directory: Bool) -> DispatchSourceFileSystemObject? {
        let flags = directory ? (O_EVTONLY | O_DIRECTORY) : O_EVTONLY
        let fd = open(url.path, flags)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.watcherFired()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        return source
    }

    private func watcherFired() {
        guard isStarted else { return }
        cancelWatchers()
        refresh()
        rearmTask?.cancel()
        rearmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled, let self, self.isStarted else { return }
            self.installWatchers()
        }
    }
}
