import AppKit

/// Target for the bar's right-click menu items (SPEC §14.1).
@MainActor
final class BarMenuTarget: NSObject {
    var onPrivacy: (@MainActor () -> Void)?
    var onReload: (@MainActor () -> Void)?
    var onOpenConfig: (@MainActor () -> Void)?
    var onQuit: (@MainActor () -> Void)?

    @objc func togglePrivacy(_ sender: Any?) { onPrivacy?() }
    @objc func reloadConfig(_ sender: Any?) { onReload?() }
    @objc func openConfig(_ sender: Any?) { onOpenConfig?() }
    @objc func quitRebar(_ sender: Any?) { onQuit?() }
}
