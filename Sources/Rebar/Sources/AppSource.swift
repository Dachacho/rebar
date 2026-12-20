import AppKit

/// Tracks the frontmost application via `NSWorkspace` notifications.
/// Activation publishes the app (and signals a workspace hint); launch and
/// terminate only produce a hint because they may change workspace occupancy.
@MainActor
final class AppSource {
    private var tokens: [NSObjectProtocol] = []
    private var onChange: (@MainActor (FrontAppInfo?) -> Void)?
    private var onHint: (@MainActor () -> Void)?

    init() {}

    func start(
        onChange: @escaping @MainActor (FrontAppInfo?) -> Void,
        onHint: @escaping @MainActor () -> Void
    ) {
        stop()
        self.onChange = onChange
        self.onHint = onHint

        let center = NSWorkspace.shared.notificationCenter
        let queue = OperationQueue.main

        tokens.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: queue
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.onChange?(AppSource.currentFrontApp())
                self.onHint?()
            }
        })

        tokens.append(center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: queue
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onHint?()
            }
        })

        tokens.append(center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: queue
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onHint?()
            }
        })

        // Publish the current app immediately so the bar never starts blank.
        onChange(AppSource.currentFrontApp())
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
        onChange = nil
        onHint = nil
    }

    // MARK: - Reading the front app

    static func currentFrontApp() -> FrontAppInfo? {
        info(for: NSWorkspace.shared.frontmostApplication)
    }

    private static func info(for app: NSRunningApplication?) -> FrontAppInfo? {
        guard let app else { return nil }
        let name = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bundleID = app.bundleIdentifier
        let displayName = name.isEmpty ? (bundleID ?? "") : name
        guard !displayName.isEmpty else { return nil }
        return FrontAppInfo(
            name: displayName,
            bundleID: bundleID,
            pid: app.processIdentifier
        )
    }
}
