import AppKit
import Foundation

/// Owns the bar's runtime: config, sources, spaceman provider, ticker and renderer.
@MainActor
final class BarController {
    let store: ConfigStore
    private let provider: SpacemanProvider
    private let renderer: BarRenderer
    private let fullscreenMonitor: FullscreenMonitor
    private let appSource = AppSource()
    private let mediaSource: MediaSource
    private let powerSource = PowerSource()
    private let systemSource = SystemSource()
    private let netSource = NetSource()
    private let ticker = Ticker()
    let focusSource = FocusSource()
    let keyboardSource = KeyboardSource()
    var controlServer: ControlSocketServer?

    var state = BarState()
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
        let renderer = BarRenderer()
        let ticker = self.ticker
        self.store = store
        self.provider = SpacemanProvider()
        self.renderer = renderer
        self.fullscreenMonitor = FullscreenMonitor(renderer: renderer) { [weak ticker] in ticker?.wake() }
        self.mediaSource = MediaSource(sources: store.config.modules.nowPlaying.sources)
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let snapshot = Snapshot.request
        renderer.setHidden(true)
        if snapshot == nil {
            PidFile.write()
            startControlServer()
        }
        registerObservers()
        store.onChange = { [weak self] in
            self?.updateFocusSource()
            self?.renderAll()
            self?.ticker.wake()
        }
        displays = renderer.syncDisplays()
        renderAll()
        if snapshot == nil {
            fullscreenMonitor.start()
            renderer.setHidden(false)
        }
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
        fullscreenMonitor.stop()
        appSource.stop()
        mediaSource.stop()
        powerSource.stop()
        netSource.stop()
        stopFocusAndKeyboardSources()
        stopControlServer()
        removeObservers()
        PidFile.removeIfOwned()
        Log.app.info("rebar stopped")
    }

    // MARK: - Sources

    private func startSources() {
        appSource.start(onChange: { [weak self] info in
            guard let self, info != self.state.frontApp else { return }
            self.state.frontApp = info
            self.renderAll()
        }, onHint: { [weak self] in
            self?.triggerWorkspaceRefresh()
        })

        mediaSource.start(onChange: { [weak self] info in
            guard let self, info != self.state.nowPlaying else { return }
            self.state.nowPlaying = info
            self.renderAll()
        })

        powerSource.start(onChange: { [weak self] info in
            guard let self, info != self.state.battery else { return }
            self.state.battery = info
            self.renderAll()
        })

        netSource.start(onChange: { [weak self] info in
            guard let self, info != self.state.network else { return }
            if info.isConnected && !self.state.network.isConnected {
                self.lastRSSIRefresh = .distantPast
            }
            self.state.network = info
            self.renderAll()
            self.ticker.wake()
        })

        startFocusAndKeyboardSources()
    }

    private func startProviderStream() {
        changeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for await _ in self.provider.changes {
                if Task.isCancelled { break }
                if let fast = self.provider.fastSnapshot(previous: self.state.workspace, displays: self.displays) {
                    if fast != self.state.workspace {
                        self.state.workspace = fast
                        self.renderAll()
                    }
                } else {
                    self.triggerWorkspaceRefresh()
                }
            }
        }
    }

    private func triggerWorkspaceRefresh() {
        guard isStarted else { return }
        guard !workspaceRefreshInFlight else {
            workspaceRefreshPending = true
            return
        }
        workspaceRefreshInFlight = true
        workspaceRefreshPending = false
        workspaceRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let snapshot = await self.provider.snapshot()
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

    func renderAll() {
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
        fullscreenMonitor.refresh()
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
        next = min(next, fullscreenMonitor.due(now: now))
        return next
    }

    private func pollWorkspaceSafety(now: Date) -> TimeInterval {
        if now.timeIntervalSince(lastWorkspaceSafetyPoll) >= Self.workspaceSafetyPollInterval {
            lastWorkspaceSafetyPoll = now
            triggerWorkspaceRefresh()
        }
        return max(0.05, lastWorkspaceSafetyPoll.addingTimeInterval(Self.workspaceSafetyPollInterval).timeIntervalSince(now))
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
            MainActor.assumeIsolated { handler() }
        }
    }

    private func registerObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let distributedCenter = DistributedNotificationCenter.default()
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.screensDidSleep()
        })
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.screensDidWake()
        })
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.didWakeNotification) { [weak self] in
            self?.screensDidWake()
        })
        workspaceObserverTokens.append(observe(center: workspaceCenter, name: NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in
            self?.triggerWorkspaceRefresh()
        })
        notificationTokens.append(observe(center: NotificationCenter.default, name: NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.resyncDisplays()
        })
        distributedTokens.append(observe(center: distributedCenter, name: Self.themeNotificationName) { [weak self] in
            // Hop one main-queue turn so NSApp's effectiveAppearance reflects the change.
            Task { @MainActor in self?.renderAll() }
        })
        distributedTokens.append(observe(center: distributedCenter, name: Notification.Name(RebarPaths.reloadNotificationName)) { [weak self] in
            self?.store.reload()
        })
    }

    private func removeObservers() {
        workspaceObserverTokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObserverTokens.removeAll()
        notificationTokens.forEach(NotificationCenter.default.removeObserver)
        notificationTokens.removeAll()
        distributedTokens.forEach(DistributedNotificationCenter.default().removeObserver)
        distributedTokens.removeAll()
    }

    private func screensDidSleep() {
        ticker.stop()
        fullscreenMonitor.stop()
        renderer.setHidden(true)
    }

    private func screensDidWake() {
        guard isStarted else { return }
        resyncDisplays()
        if Snapshot.request == nil {
            fullscreenMonitor.start()
            renderer.setHidden(false)
        }
        ticker.start()
    }

}
