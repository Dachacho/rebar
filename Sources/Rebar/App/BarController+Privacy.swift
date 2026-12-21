import AppKit
import Foundation

/// Privacy mode and the right-click menu (SPEC §14.1, §14.8).
extension BarController {
    /// Applies a privacy action and re-renders only when the effective state changes.
    /// Manual only: no reliable in-process screen-sharing/recording signal exists without
    /// Screen Recording permission (SPEC §3 decision 43), so there is no automatic trigger.
    @discardableResult
    func applyPrivacy(_ action: PrivacyAction) -> Bool {
        let before = privacy.isEnabled
        let now = privacy.apply(action)
        state.privacyMode = now
        if now != before {
            renderAll()
            Log.app.info("privacy mode \(now ? "on" : "off", privacy: .public)")
        }
        return now
    }

    func configureMenu() {
        menuTarget.onPrivacy = { [weak self] in
            _ = self?.applyPrivacy(.toggle)
        }
        menuTarget.onReload = { [weak self] in
            guard let self else { return }
            self.store.reload()
            self.renderAll()
            self.ticker.wake()
        }
        menuTarget.onOpenConfig = { [weak self] in
            guard let self else { return }
            let url = self.store.path
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.open(url)
            } else {
                NSWorkspace.shared.open(url.deletingLastPathComponent())
            }
        }
        menuTarget.onQuit = {
            NSApp.terminate(nil)
        }
    }

    func presentContextMenu(with event: NSEvent) {
        let menu = NSMenu()
        let privacyItem = NSMenuItem(
            title: "Privacy mode",
            action: #selector(BarMenuTarget.togglePrivacy(_:)),
            keyEquivalent: ""
        )
        privacyItem.target = menuTarget
        privacyItem.state = state.privacyMode ? .on : .off
        menu.addItem(privacyItem)
        menu.addItem(.separator())
        let reloadItem = NSMenuItem(
            title: "Reload config",
            action: #selector(BarMenuTarget.reloadConfig(_:)),
            keyEquivalent: ""
        )
        reloadItem.target = menuTarget
        menu.addItem(reloadItem)
        let openItem = NSMenuItem(
            title: "Open config file",
            action: #selector(BarMenuTarget.openConfig(_:)),
            keyEquivalent: ""
        )
        openItem.target = menuTarget
        menu.addItem(openItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "Quit rebar",
            action: #selector(BarMenuTarget.quitRebar(_:)),
            keyEquivalent: ""
        )
        quitItem.target = menuTarget
        menu.addItem(quitItem)
        if let view = event.window?.contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }
}
