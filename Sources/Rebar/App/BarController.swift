import AppKit
import Foundation

/// Owns the bar's runtime: config, sources, spaceman provider, ticker and renderer.
@MainActor
final class BarController {
    private let store: ConfigStore
    private let provider: SpacemanProvider
    private let renderer: BarRenderer
    private let appSource = AppSource()
    private let mediaSource: MediaSource
    private let powerSource = PowerSource()
    private let systemSource = SystemSource()
    private let netSource = NetSource()
    private let ticker = Ticker()

    private var state = BarState()
    private var displays: [DisplayInfo] = []
    private var lastAppliedResolved: ResolvedConfig?
    private var lastAppliedAppearance: ColorAppearance?

    private var workspaceRefreshTask: Task<Void, Never>?
    private var workspaceRefreshInFlight = false
    private var workspaceRefreshPending = false
    private var changeTask: Task<Void, Never>?

    private var lastCpuRamSample = Date.distantPast
    private var lastClockMinute: Int?
    private var lastRSSIRefresh = Date.distantPast
    private var lastSeenStateMtime: UInt64?
    private var lastWorkspaceSafetyPoll = Date.distantPast
    private var isStarted = false
    private var workspaceObserverTokens: [any NSObjectProtocol] = []
    private var notificationTokens: [any NSObjectProtocol] = []
    private var distributedTokens: [any NSObjectProtocol] = []

    private static let rssiInterval: TimeInterval = 30
    /// Socket safety net; directory events, app hints and mtime changes refresh sooner.
    private static let workspaceSafetyPollInterval: TimeInterval = 30
    private static let themeNotificationName = Notification.Name("AppleInterfaceThemeChangedNotification")

    init() {
        let store = ConfigStore()
        self.store = store
        self.provider = SpacemanProvider()
        self.renderer = BarRenderer()
        self.mediaSource = MediaSource(sources: store.config.modules.nowPlaying.sources)
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let snapshot = Snapshot.request
        if snapshot == nil { PidFile.write() } else { renderer.setHidden(true) }
        registerObservers()
        store.onChange = { [weak self] in
            self?.renderAll()
            self?.ticker.wake()
        }
        displays = renderer.syncDisplays()
        renderAll()
        startSources()
        startProviderStream()
        triggerWorkspaceRefresh()
        lastClockMinute = Self.epochMinute(for: Date())
        ticker.addHandler { [weak self] in self?.tick() ?? 3600 }
        ticker.start()
        store.startWatching()
        if let snapshot { Snapshot.schedule(snapshot, renderer: renderer) { [weak self] in self?.renderAll() } }
        Log.app.info("rebar started pid \(getpid(), privacy: .public), \(self.displays.count, privacy: .public) display(s)")
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        ticker.stop()
        store.stopWatching()
        store.onChange = nil
        changeTask?.cancel()
        changeTask = nil
        workspaceRefreshTask?.cancel()
        workspaceRefreshTask = nil
        workspaceRefreshInFlight = false
        workspaceRefreshPending = false
        appSource.stop()
        mediaSource.stop()
        powerSource.stop()
        netSource.stop()
        removeObservers()
        PidFile.removeIfOwned()
        Log.app.info("rebar stopped")
    }

    // MARK: - Sources

    private func startSources() {
        appSource.start(onChange: { [weak self] info in
            guard let self else { return }
            self.state.frontApp = info
            self.renderAll()
        }, onHint: { [weak self] in
            self?.triggerWorkspaceRefresh()
        })

        mediaSource.start(onChange: { [weak self] info in
            guard let self else { return }
            self.state.nowPlaying = info
            self.renderAll()
        })

        powerSource.start(onChange: { [weak self] info in
            guard let self else { return }
            self.state.battery = info
            self.renderAll()
        })

        netSource.start(onChange: { [weak self] info in
            guard let self else { return }
            if info.isConnected && !self.state.network.isConnected {
                self.lastRSSIRefresh = .distantPast
            }
            self.state.network = info
            self.renderAll()
            self.ticker.wake()
        })
    }

    private func startProviderStream() {
        changeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for await _ in self.provider.changes {
                if Task.isCancelled { break }
                self.handleDirectorySignal()
            }
        }
    }

    /// The Spaceman support directory also holds agent.log and journal.jsonl, which spaceman
    /// writes on unrelated activity. Only a changed workspace-state.json mtime means a switch.
    private func handleDirectorySignal() {
        guard Self.stateFileMtime() != lastSeenStateMtime else { return }
        triggerWorkspaceRefresh()
    }

    private func triggerWorkspaceRefresh() {
        guard isStarted else { return }
        guard !workspaceRefreshInFlight else {
            workspaceRefreshPending = true
            return
        }
        workspaceRefreshInFlight = true
        workspaceRefreshPending = false
        let mtimeAtStart = Self.stateFileMtime()
        workspaceRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let snapshot = await self.provider.snapshot()
            self.lastSeenStateMtime = mtimeAtStart
            self.workspaceRefreshInFlight = false
            guard !Task.isCancelled else { return }
            if snapshot != self.state.workspace {
                self.state.workspace = snapshot
                self.renderAll()
            }
            if self.workspaceRefreshPending {
                self.workspaceRefreshPending = false
                self.triggerWorkspaceRefresh()
            }
        }
    }

    // MARK: - Rendering

    private func resolvedAppearance() -> ColorAppearance {
        if store.resolved.theme.styleOverrides?.forceDark == true { return .dark }
        if let forced = Snapshot.request?.appearance { return forced }
        switch store.config.appearance {
        case .dark: return .dark
        case .light: return .light
        case .auto: return NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }

    private func renderAll() {
        guard isStarted else { return }
        let appearance = resolvedAppearance()
        if lastAppliedResolved != store.resolved || lastAppliedAppearance != appearance {
            renderer.apply(resolved: store.resolved, appearance: appearance)
            lastAppliedResolved = store.resolved
            lastAppliedAppearance = appearance
        }
        let now = Date()
        let errorBadge = store.error.map(Self.badgeText(for:))
        for display in displays {
            let context = ModuleContext(
                config: store.config,
                resolved: store.resolved,
                state: state,
                now: now,
                appearance: appearance,
                display: display
            )
            let sections = Self.buildSections(layout: store.config.layout, context: context)
            renderer.update(display: display, sections: sections, errorBadge: errorBadge)
        }
    }

    private static func buildSections(layout: LayoutConfig, context: ModuleContext) -> BarSections {
        BarSections(
            left: pills(layout.left, context: context),
            center: pills(layout.center, context: context),
            right: pills(layout.right, context: context)
        )
    }

    private static func pills(_ slots: [LayoutSlot], context: ModuleContext) -> [PillModel] {
        slots.compactMap { slot in
            let names = slot.names
            let elements = names.flatMap { ModuleEngine.render(name: $0, context: context) }
            guard !elements.isEmpty else { return nil }
            return PillModel(key: names.joined(separator: "|"), elements: elements)
        }
    }

    private static func badgeText(for error: ConfigError) -> String {
        if let line = error.line, let column = error.column {
            return "config error \(line):\(column)"
        }
        if let line = error.line {
            return "config error \(line)"
        }
        return "config error"
    }

    /// Re-enumerates screens after a wake or display change. Invalidating the applied
    /// snapshot forces `renderer.apply` once so newly created panels get the config.
    private func resyncDisplays() {
        displays = renderer.syncDisplays()
        lastAppliedResolved = nil
        lastAppliedAppearance = nil
        renderAll()
        triggerWorkspaceRefresh()
    }

    // MARK: - Ticker duties

    /// Runs every due duty and returns the seconds until the next one is due.
    private func tick() -> TimeInterval {
        let now = Date()
        var next = pollWorkspaceSafety(now: now)
        next = min(next, sampleCpuRamIfDue(now: now))
        next = min(next, refreshClockIfDue(now: now))
        next = min(next, refreshRSSIIfDue(now: now))
        return next
    }

    private func pollWorkspaceSafety(now: Date) -> TimeInterval {
        if Self.stateFileMtime() != lastSeenStateMtime {
            triggerWorkspaceRefresh()
        } else if now.timeIntervalSince(lastWorkspaceSafetyPoll) >= Self.workspaceSafetyPollInterval {
            lastWorkspaceSafetyPoll = now
            triggerWorkspaceRefresh()
        }
        return max(0.05, lastWorkspaceSafetyPoll.addingTimeInterval(Self.workspaceSafetyPollInterval).timeIntervalSince(now))
    }

    /// Cheap mtime stamp via raw `stat` (no Foundation attribute dictionaries) so the 1 s check
    /// costs microseconds rather than waking young allocations every tick.
    private static func stateFileMtime() -> UInt64? {
        let path = RebarPaths.spacemanSupportDirectory.appending(path: "workspace-state.json").path
        return path.withCString { pointer -> UInt64? in
            var info = stat()
            guard stat(pointer, &info) == 0 else { return nil }
            return UInt64(bitPattern: Int64(info.st_mtimespec.tv_sec)) &* 1_000_000_000
                &+ UInt64(info.st_mtimespec.tv_nsec)
        }
    }

    private func sampleCpuRamIfDue(now: Date) -> TimeInterval {
        let cpuInterval = store.config.modules.cpu.interval
        let ramInterval = store.config.modules.ram.interval
        let interval = max(0.1, min(cpuInterval, ramInterval))
        if now.timeIntervalSince(lastCpuRamSample) >= interval {
            lastCpuRamSample = now
            let sample = systemSource.sample()
            state.cpuPercent = sample.cpuPercent
            state.ramPercent = sample.ramPercent
            if sample.cpuPercent == nil { lastCpuRamSample = now.addingTimeInterval(1 - interval) }
            renderAll()
        }
        return max(0.05, lastCpuRamSample.addingTimeInterval(interval).timeIntervalSince(now))
    }

    private func refreshClockIfDue(now: Date) -> TimeInterval {
        if store.config.modules.clock.format.contains("%S") {
            renderAll()
            return 1
        }
        let minute = Self.epochMinute(for: now)
        if lastClockMinute != minute {
            lastClockMinute = minute
            renderAll()
        }
        let elapsed = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        return max(0.05, 60 - elapsed)
    }

    private static func epochMinute(for date: Date) -> Int { Int(date.timeIntervalSince1970 / 60) }

    private func refreshRSSIIfDue(now: Date) -> TimeInterval {
        guard state.network.isConnected else { return 60 }
        if now.timeIntervalSince(lastRSSIRefresh) >= Self.rssiInterval {
            lastRSSIRefresh = now
            netSource.refreshRSSI()
        }
        return max(0.05, lastRSSIRefresh.addingTimeInterval(Self.rssiInterval).timeIntervalSince(now))
    }

    // MARK: - Notifications

    private func observe(
        center: NotificationCenter,
        name: Notification.Name,
        handler: @escaping @Sendable @MainActor () -> Void
    ) -> any NSObjectProtocol {
        center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                handler()
            }
        }
    }

    private func observeDistributed(
        name: Notification.Name,
        handler: @escaping @Sendable @MainActor () -> Void
    ) -> any NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                handler()
            }
        }
    }

    private func registerObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.screensDidSleep()
        })
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.screensDidWake()
        })
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.didWakeNotification) { [weak self] in
            self?.screensDidWake()
        })
        notificationTokens.append(observe(center: NotificationCenter.default, name: NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.resyncDisplays()
        })
        distributedTokens.append(observeDistributed(name: Self.themeNotificationName) { [weak self] in
            // Hop one main-queue turn so NSApp's effectiveAppearance reflects the change.
            Task { @MainActor in
                self?.renderAll()
            }
        })
        distributedTokens.append(observeDistributed(name: Notification.Name(RebarPaths.reloadNotificationName)) { [weak self] in
            self?.store.reload()
        })
    }

    private func removeObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceObserverTokens {
            workspaceCenter.removeObserver(token)
        }
        workspaceObserverTokens.removeAll()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
        let distributedCenter = DistributedNotificationCenter.default()
        for token in distributedTokens {
            distributedCenter.removeObserver(token)
        }
        distributedTokens.removeAll()
    }

    private func screensDidSleep() {
        ticker.stop()
        renderer.setHidden(true)
    }

    private func screensDidWake() {
        guard isStarted else { return }
        renderer.setHidden(false)
        resyncDisplays()
        ticker.start()
    }

}
