import AppKit

/// Right-click bar menu items (SPEC §14.1).
enum ContextMenuItem: Equatable, Sendable {
    case settings
    case privacy(enabled: Bool)
    case separator
    case reloadConfig
    case openConfigFile
    case quit

    var title: String {
        switch self {
        case .settings: "Settings…"
        case .privacy: "Privacy mode"
        case .separator: ""
        case .reloadConfig: "Reload config"
        case .openConfigFile: "Open config file"
        case .quit: "Quit rebar"
        }
    }
}

enum ContextMenuModel {
    static func items(privacyEnabled: Bool) -> [ContextMenuItem] {
        [
            .settings,
            .privacy(enabled: privacyEnabled),
            .separator,
            .reloadConfig,
            .openConfigFile,
            .quit,
        ]
    }
}

/// Target for the native right-click `NSMenu`.
@MainActor
final class BarMenuTarget: NSObject {
    var onSettings: (@MainActor () -> Void)?
    var onPrivacy: (@MainActor () -> Void)?
    var onReloadConfig: (@MainActor () -> Void)?
    var onOpenConfigFile: (@MainActor () -> Void)?
    var onQuit: (@MainActor () -> Void)?

    @objc func selectSettings(_ sender: Any?) { onSettings?() }
    @objc func selectPrivacy(_ sender: Any?) { onPrivacy?() }
    @objc func selectReloadConfig(_ sender: Any?) { onReloadConfig?() }
    @objc func selectOpenConfigFile(_ sender: Any?) { onOpenConfigFile?() }
    @objc func selectQuit(_ sender: Any?) { onQuit?() }
}

@MainActor
enum ContextMenu {
    static func make(privacyEnabled: Bool, target: BarMenuTarget) -> NSMenu {
        let menu = NSMenu(title: "rebar")
        for item in ContextMenuModel.items(privacyEnabled: privacyEnabled) {
            switch item {
            case .separator:
                menu.addItem(.separator())
            case .settings:
                menu.addItem(entry(item, #selector(BarMenuTarget.selectSettings(_:)), target))
            case .privacy(let enabled):
                let menuItem = entry(item, #selector(BarMenuTarget.selectPrivacy(_:)), target)
                menuItem.state = enabled ? .on : .off
                menu.addItem(menuItem)
            case .reloadConfig:
                menu.addItem(entry(item, #selector(BarMenuTarget.selectReloadConfig(_:)), target))
            case .openConfigFile:
                menu.addItem(entry(item, #selector(BarMenuTarget.selectOpenConfigFile(_:)), target))
            case .quit:
                menu.addItem(entry(item, #selector(BarMenuTarget.selectQuit(_:)), target))
            }
        }
        return menu
    }

    private static func entry(_ item: ContextMenuItem, _ action: Selector, _ target: BarMenuTarget) -> NSMenuItem {
        let menuItem = NSMenuItem(title: item.title, action: action, keyEquivalent: "")
        menuItem.target = target
        return menuItem
    }
}
