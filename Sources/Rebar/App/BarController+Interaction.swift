import AppKit
import Foundation

/// Mouse actions, hover settings feedback and the right-click menu (SPEC §14.1).
@MainActor
extension BarController {
    func handleClick(display: DisplayInfo, region: BarHitRegion) {
        if region.action != .popup { popupHost.close() }
        switch region.action {
        case .none:
            popupHost.close()
        case .switchWorkspace:
            guard let id = region.workspaceID else { return }
            let provider = self.provider
            Task { await provider.switchTo(id) }
        case .popup:
            handlePopupClick(display: display, region: region)
        case .openSettingsWindow:
            openSettings()
        case .open(let target):
            SystemOpener.open(target)
        }
    }

    func handleScroll(display: DisplayInfo, deltaY: Double, inverted: Bool, timestamp: TimeInterval) {
        guard store.config.modules.workspaces.scroll else { return }
        guard let direction = scrollStepper.add(
            deltaY: deltaY, isInverted: inverted, timestamp: timestamp
        ) else { return }
        let provider = self.provider
        Task { await provider.step(direction) }
    }

    func handleHoverChange(display: DisplayInfo, modules: Set<String>) {
        let previous = hoveredModulesByDisplay[display.uuid]
        if modules.isEmpty {
            hoveredModulesByDisplay.removeValue(forKey: display.uuid)
        } else {
            hoveredModulesByDisplay[display.uuid] = modules
        }
        let next: Set<String>? = modules.isEmpty ? nil : modules
        if previous != next { renderAll() }
    }

    func showContextMenu(event: NSEvent) {
        let menu = ContextMenu.make(privacyEnabled: state.privacyMode, target: menuTarget)
        guard let view = event.window?.contentView else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    func openSettings() {
        RebarActions.postOpenSettings()
    }

    func togglePrivacyMode() {
        _ = applyPrivacy(.toggle)
    }

    func openConfigFile() {
        SystemOpener.openConfigFile()
    }


}
