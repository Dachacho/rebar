import AppKit
import Foundation

/// Keeps each display's panel ordered out while another process's fullscreen window
/// covers that display (SPEC §3 decision 35). Event-driven where macOS notifies (app
/// activation, active-space change, app termination); a 5 s shared-ticker duty catches
/// transitions with no notification, such as fullscreen browser video.
@MainActor
final class FullscreenMonitor {
    private static let pollInterval: TimeInterval = 5

    private let renderer: BarRenderer
    private var hiddenDisplays: Set<String> = []
    private var lastCheck = Date.distantPast
    private var tokens: [any NSObjectProtocol] = []

    init(renderer: BarRenderer) {
        self.renderer = renderer
    }

    func start() {
        stop()
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
            tokens.append(token)
        }
        refresh()
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
    }

    /// Ticker duty: re-check at least every `pollInterval` seconds.
    func due(now: Date) -> TimeInterval {
        if now.timeIntervalSince(lastCheck) >= Self.pollInterval {
            refresh()
        }
        return max(0.05, lastCheck.addingTimeInterval(Self.pollInterval).timeIntervalSince(now))
    }

    func refresh() {
        lastCheck = Date()
        let ownPID = getpid()
        let displays = renderer.displayFootprints
        let windows = FullscreenDetector.onScreenWindows(ownPID: ownPID)
        let covered = FullscreenDetector.coveredDisplays(displays: displays, windows: windows, ownPID: ownPID)
        guard covered != hiddenDisplays else { return }
        hiddenDisplays = covered
        renderer.setHiddenDisplays(covered)
    }
}
