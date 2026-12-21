import AppKit
import Foundation
import QuartzCore

/// Carries a non-Sendable NSEvent into the main-actor monitor closure; NSEvent
/// monitors are invoked synchronously on the main thread.
private struct PopupEventBox: @unchecked Sendable {
    let event: NSEvent
}

/// Owns the single open popup (SPEC §14.5). The panel is created on open and released
/// on close; there is no cached popup window between opens.
@MainActor
final class PopupHost {
    private(set) var openModule: String?
    private var kind: PopupKind?
    private var panel: PopupPanel?
    private var contentView: PopupContentView?
    private var anchor: PopupAnchor?
    private var scale: Double = 2
    private(set) var resolved: ResolvedConfig?
    private(set) var appearance: ColorAppearance = .dark
    private var privacy = false
    private var calendarMonth: Date?
    private var nextRefresh: Date?

    private var localMonitor: Any?
    private var globalMonitor: Any?

    private let textRenderer = TextRenderer()
    private let dataProvider = PopupDataProvider()

    var isOpen: Bool { panel != nil }

    // MARK: - Environment

    /// Stores the current resolved config/appearance; rebuilds an open popup when they change.
    func configure(resolved: ResolvedConfig, appearance: ColorAppearance, privacy: Bool) {
        let changed = self.resolved != resolved || self.appearance != appearance || self.privacy != privacy
        self.privacy = privacy
        self.resolved = resolved
        self.appearance = appearance
        if changed, isOpen { refresh() }
    }

    // MARK: - Open / close

    func toggle(module: String, kind: PopupKind, anchor: PopupAnchor, scale: Double) {
        if openModule == module {
            close()
            return
        }
        open(module: module, kind: kind, anchor: anchor, scale: scale)
    }

    func open(module: String, kind: PopupKind, anchor: PopupAnchor, scale: Double) {
        guard let resolved else { return }
        close()
        self.openModule = module
        self.kind = kind
        self.anchor = anchor
        self.scale = scale
        let now = Date()
        self.calendarMonth = kind == .clock
            ? CalendarPopup.monthStart(containing: now, calendar: clockCalendar(resolved))
            : nil

        guard let built = buildDocument(now: now) else {
            resetState()
            return
        }
        let layout = makeLayout(built.document, resolved: resolved)
        let view = PopupContentView(frame: CGRect(origin: .zero, size: layout.size), textRenderer: textRenderer)
        view.onAction = { [weak self] action in self?.perform(action) }
        view.apply(layout: layout, tokens: resolved.theme.tokens, appearance: appearance, scale: scale)

        let targetFrame = PopupGeometry.frame(size: layout.size, anchor: anchor)
        let panel = PopupPanel(frame: targetFrame)
        panel.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
        panel.onCancel = { [weak self] in self?.close() }
        panel.contentView = view
        view.frame = CGRect(origin: .zero, size: layout.size)
        self.panel = panel
        self.contentView = view
        self.nextRefresh = now.addingTimeInterval(built.warmingUp ? 0.2 : 2.0)

        installMonitors()
        panel.present(at: targetFrame, reduceMotion: Motion.reduceMotion)
        panel.makeKey() // non-activating panel: receives Escape without activating rebar
    }

    /// Closes instantly and releases the panel, content view and event monitors.
    func close() {
        removeMonitors()
        contentView?.onAction = nil
        contentView = nil
        if let panel {
            panel.onCancel = nil
            panel.contentView = nil
            panel.orderOut(nil)
            panel.close()
        }
        panel = nil
        resetState()
    }

    private func resetState() {
        openModule = nil
        kind = nil
        anchor = nil
        calendarMonth = nil
        nextRefresh = nil
    }

    // MARK: - Refresh through the shared ticker

    /// Shared-ticker duty: refreshes live data every 2 s only while open.
    func tick(now: Date) -> TimeInterval {
        guard isOpen else { return 3600 }
        let due = nextRefresh ?? now
        if now >= due {
            refresh()
            guard isOpen else { return 3600 }
        }
        return max(0.05, (nextRefresh ?? now.addingTimeInterval(2)).timeIntervalSince(now))
    }

    private func refresh() {
        guard isOpen, let anchor, let resolved else { return }
        let now = Date()
        guard let built = buildDocument(now: now) else {
            close()
            return
        }
        let layout = makeLayout(built.document, resolved: resolved)
        let frame = PopupGeometry.frame(size: layout.size, anchor: anchor)
        guard let panel, let contentView else { close(); return }
        if panel.frame.size != frame.size || panel.alphaValue == 1, panel.frame != frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
        if contentView.frame.size != layout.size {
            contentView.frame = CGRect(origin: .zero, size: layout.size)
        }
        contentView.apply(layout: layout, tokens: resolved.theme.tokens, appearance: appearance, scale: scale)
        nextRefresh = now.addingTimeInterval(built.warmingUp ? 0.2 : 2.0)
    }

    // MARK: - Document building

    private func buildDocument(now: Date) -> (document: PopupDocument, warmingUp: Bool)? {
        guard let kind, let resolved else { return nil }
        switch kind {
        case .clock:
            let calendar = clockCalendar(resolved)
            let month = calendarMonth ?? CalendarPopup.monthStart(containing: now, calendar: calendar)
            calendarMonth = month
            return (CalendarPopup.document(month: month, today: now, calendar: calendar), false)
        case .cpu:
            let detail = dataProvider.cpuDetail(now: now)
            return (PopupDocuments.cpu(detail, privacy: privacy), detail.warmingUp)
        case .ram:
            return (PopupDocuments.ram(dataProvider.ramDetail(), privacy: privacy), false)
        case .battery:
            let cfg = resolved.config.modules.battery
            guard let detail = BatteryDetailSource.read(
                lowThreshold: cfg.lowThreshold,
                criticalThreshold: cfg.criticalThreshold
            ) else { return nil }
            return (PopupDocuments.battery(detail), false)
        }
    }

    /// Lays out one popup with live data for `rebar snapshot --popups`; opens no window.
    func snapshotLayout(_ kind: PopupKind, now: Date) -> PopupLayout? {
        guard let resolved else { return nil }
        self.kind = kind
        defer { resetState() }
        return buildDocument(now: now).map { makeLayout($0.document, resolved: resolved) }
    }

    private func makeLayout(_ document: PopupDocument, resolved: ResolvedConfig) -> PopupLayout {
        PopupLayoutEngine.layout(
            document: document,
            tokens: resolved.theme.tokens,
            appearance: appearance,
            barFont: resolved.bar.font,
            text: textRenderer
        )
    }

    private func clockCalendar(_ resolved: ResolvedConfig) -> Calendar {
        CalendarPopup.calendar(firstWeekday: resolved.config.modules.clock.firstWeekday)
    }

    // MARK: - Popup actions

    private func perform(_ action: PopupAction) {
        switch action {
        case .calendarPrevious:
            shiftCalendar(by: -1)
        case .calendarNext:
            shiftCalendar(by: 1)
        case .calendarToday:
            guard let resolved else { return }
            calendarMonth = CalendarPopup.monthStart(containing: Date(), calendar: clockCalendar(resolved))
            refresh()
        case .openActivityMonitor:
            ClickOpener.openActivityMonitor()
        }
    }

    private func shiftCalendar(by delta: Int) {
        guard let resolved else { return }
        let calendar = clockCalendar(resolved)
        let current = calendarMonth ?? CalendarPopup.monthStart(containing: Date(), calendar: calendar)
        calendarMonth = CalendarPopup.addingMonths(delta, to: current, calendar: calendar)
        refresh()
    }

    // MARK: - Outside-click and Escape monitors

    private func installMonitors() {
        removeMonitors()
        let localMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: localMask) { [weak self] event in
            let box = PopupEventBox(event: event)
            let result = MainActor.assumeIsolated { () -> PopupEventBox in
                guard let self else { return box }
                return PopupEventBox(event: self.handleLocalEvent(box.event) ?? box.event)
            }
            return result.event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: localMask) { [weak self] event in
            let isEscape = event.type == .keyDown && event.keyCode == 53
            let isMouseDown = event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown
            guard isEscape || isMouseDown else { return }
            Task { @MainActor [weak self] in
                self?.close()
            }
        }
    }

    private func removeMonitors() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }

    private func handleLocalEvent(_ event: NSEvent) -> NSEvent? {
        if event.type == .keyDown {
            if event.keyCode == 53 {
                close()
                return nil
            }
            return event
        }
        guard let panel else { return event }
        if event.window === panel { return event }
        if event.type == .rightMouseDown || event.type == .otherMouseDown {
            close()
            return event
        }
        // Left clicks on another bar panel are routed by the bar's hit test
        // (toggle the same module, move to another, or close on an empty area).
        if event.window is BarPanel || event.window is BarInteractionPanel { return event }
        close()
        return event
    }
}
