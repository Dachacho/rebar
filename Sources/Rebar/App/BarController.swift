import AppKit
import Foundation

/// Owns the bar's runtime: config, sources, spaceman provider, ticker and renderer.
@MainActor
final class BarController {
    let store: ConfigStore
    let provider: SpacemanProvider
    let renderer: BarRenderer
    private let fullscreenMonitor: FullscreenMonitor
    private let appSource = AppSource()
    private let mediaSource: MediaSource
    private let powerSource = PowerSource()
    private let systemSource = SystemSource()
    private let netSource = NetSource()
    let ticker = Ticker()
    let focusSource = FocusSource()
    let keyboardSource = KeyboardSource()
    var controlServer: ControlSocketServer?
    private let badges = SpacemanBadges()
    let popupHost = PopupHost()
    var settingsController: SettingsWindowController?

    var state = BarState()
    var privacy = PrivacyState()
    private var displays: [DisplayInfo] = []
    private var lastAppliedResolved: ResolvedConfig?
    private var lastAppliedAppearance: ColorAppearance?

    private var workspaceRefreshTask: Task<Void, Never>?
    private var workspaceRefreshInFlight = false
    private var workspaceRefreshPending = false
    private var changeTask: Task<Void, Never>?

    var scrollStepper = ScrollStepper()
    var hoveredModulesByDisplay: [String: Set<String>] = [:]
    lazy var menuTarget: BarMenuTarget = {
        let target = BarMenuTarget()
        target.onSettings = { [weak self] in self?.openSettings() }
        target.onPrivacy = { [weak self] in self?.togglePrivacyMode() }
        target.onReloadConfig = { [weak self] in self?.store.reload() }
        target.onOpenConfigFile = { [weak self] in self?.openConfigFile() }
        target.onQuit = { NSApp.terminate(nil) }
        return target
    }()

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
        renderer.onClick = { [weak self] display, region in
            self?.handleClick(display: display, region: region)
        }
        renderer.onScroll = { [weak self] display, deltaY, inverted, timestamp in
            self?.handleScroll(display: display, deltaY: deltaY, inverted: inverted, timestamp: timestamp)
        }
        renderer.onContextMenu = { [weak self] _, event in
            self?.showContextMenu(event: event)
        }
        renderer.onHoverChange = { [weak self] display, modules in
            self?.handleHoverChange(display: display, modules: modules)
        }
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
            self?.refreshGapWarning()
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
        popupHost.close()
        settingsController?.close()
        settingsController = nil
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
                    self.applyWorkspaceSnapshot(fast)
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
            async let snapshotTask = self.provider.snapshot()
            async let gapsTask = self.provider.gaps()
            let snapshot = await snapshotTask
            let gaps = await gapsTask
            self.workspaceRefreshInFlight = false
            guard !Task.isCancelled else { return }
            self.applySpacemanGaps(gaps)
            self.applyWorkspaceSnapshot(snapshot)
            if self.workspaceRefreshPending {
                self.workspaceRefreshPending = false
                self.triggerWorkspaceRefresh()
            }
        }
    }

    // MARK: - Rendering

    func resolvedAppearance() -> ColorAppearance {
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
        let errorBadge = store.error.map(Self.badgeText(for:)) ?? badges.gapWarningText
        var renderState = state
        renderState.workspace.lastError = badges.errorMessage
        var visibleModules = Set<String>()
        for display in displays {
            let context = ModuleContext(
                config: store.config,
                resolved: store.resolved,
                state: renderState,
                now: now,
                appearance: appearance,
                display: display,
                hoveredModules: hoveredModulesByDisplay[display.uuid] ?? []
            )
            let sections = SectionBuilder.build(layout: store.config.layout, context: context)
            for pill in sections.left + sections.center + sections.right {
                visibleModules.formUnion(pill.modules)
            }
            renderer.update(display: display, sections: sections, errorBadge: errorBadge)
        }
        popupHost.configure(resolved: store.resolved, appearance: appearance)
        if let openModule = popupHost.openModule, !visibleModules.contains(openModule) {
            popupHost.close()
        }
    }

    /// Applies a new workspace snapshot and keeps the transient error dot tracker in sync.
    private func applyWorkspaceSnapshot(_ snapshot: WorkspaceSnapshot) {
        let now = Date()
        let stateChanged = snapshot != state.workspace
        state.workspace = snapshot
        let errorChanged = badges.updateError(raw: snapshot.lastError, now: now)
        if errorChanged { ticker.wake() }
        refreshGapWarning(now: now)
        if stateChanged || errorChanged { renderAll() }
    }

    private func applySpacemanGaps(_ gaps: SpacemanGaps?) {
        let now = Date()
        let changed = badges.updateGaps(
            gaps,
            barHeight: store.resolved.bar.height,
            spacemanAvailable: state.workspace.available,
            now: now
        )
        if changed {
            renderAll()
            ticker.wake()
        }
    }

    private func refreshGapWarning(now: Date = Date()) {
        let changed = badges.updateGaps(
            badges.gaps,
            barHeight: store.resolved.bar.height,
            spacemanAvailable: state.workspace.available,
            now: now
        )
        if changed {
            renderAll()
            ticker.wake()
        }
    }

    /// Re-enumerates screens after a wake or display change. Invalidating the applied
    /// snapshot forces `renderer.apply` once so newly created panels get the config.
    private func resyncDisplays() {
        popupHost.close()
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
        next = min(next, expireBadgesIfDue(now: now))
        next = min(next, popupHost.tick(now: now))
        return next
    }

    private func expireBadgesIfDue(now: Date) -> TimeInterval {
        if badges.expireIfDue(now: now) { renderAll() }
        guard let deadline = badges.nextDeadline else { return 3600 }
        return max(0.05, deadline.timeIntervalSince(now))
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
        popupHost.close()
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
