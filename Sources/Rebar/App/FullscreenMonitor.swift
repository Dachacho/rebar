import AppKit
import Foundation

/// Keeps each display's panel ordered out while another process's fullscreen window
/// covers that display (SPEC §3 decision 35). Event-driven where macOS notifies (app
/// activation, active-space change, app termination), with a short post-animation settle
/// re-check and a 5 s shared-ticker duty for transitions with no notification.
@MainActor
final class FullscreenMonitor {
    private static let pollInterval: TimeInterval = 5
    /// Native macOS fullscreen animations run ~0.5–0.8 s; re-check through the transition
    /// so the bar hides/restores as soon as the animation finishes.
    private static let settleDelays: [TimeInterval] = [0.15, 0.35, 0.55, 0.8]

    private let renderer: BarRenderer
    private let onSchedule: (@MainActor () -> Void)?
    private var hiddenDisplays: Set<String> = []
    private var menuBarDisplays: Set<String> = []
    private var lastCheck = Date.distantPast
    private var settleDeadlines: [Date] = []
    private var isStarted = false
    private var tokens: [any NSObjectProtocol] = []

    init(renderer: BarRenderer, onSchedule: (@MainActor () -> Void)? = nil) {
        self.renderer = renderer
        self.onSchedule = onSchedule
    }

    func start() {
        stop()
        isStarted = true
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleWorkspaceEvent()
                }
            }
            tokens.append(token)
        }
        refresh()
    }

    func stop() {
        isStarted = false
        settleDeadlines.removeAll()
        if !menuBarDisplays.isEmpty {
            menuBarDisplays = []
            renderer.setMenuRevealedDisplays([])
        }
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
    }

    /// Ticker duty: handle any pending post-animation settle check, and re-check at least
    /// every `pollInterval` seconds.
    func due(now: Date) -> TimeInterval {
        guard isStarted else { return 3600 }
        let settleDue = settleDeadlines.contains { now >= $0 }
        if settleDue { settleDeadlines.removeAll { now >= $0 } }
        if settleDue || now < lastCheck || now.timeIntervalSince(lastCheck) >= Self.pollInterval {
            refresh(now: now)
        }
        var next = min(Self.pollInterval, max(0.05, lastCheck.addingTimeInterval(Self.pollInterval).timeIntervalSince(now)))
        if let nextSettle = settleDeadlines.first {
            next = min(next, max(0.05, nextSettle.timeIntervalSince(now)))
        }
        return next
    }

    func refresh(now: Date = Date()) {
        guard isStarted else { return }
        lastCheck = now
        let ownPID = getpid()
        let displays = renderer.displayFootprints
        let windows = FullscreenDetector.allOnScreenWindows(ownPID: ownPID)
        let covered = FullscreenDetector.coveredDisplays(displays: displays, windows: windows, ownPID: ownPID)
        let menuShown = MenuBarDetector.shownDisplays(displays: displays, windows: windows, ownPID: ownPID)
        if menuShown != menuBarDisplays {
            menuBarDisplays = menuShown
            renderer.setMenuRevealedDisplays(menuShown)
        }
        if covered != hiddenDisplays {
            hiddenDisplays = covered
            renderer.setHiddenDisplays(covered)
        } else {
            renderer.applyVisibility()
        }
    }

    private func handleWorkspaceEvent() {
        let now = Date()
        refresh(now: now)
        settleDeadlines = Self.settleDelays.map { now.addingTimeInterval($0) }
        onSchedule?()
    }
}
