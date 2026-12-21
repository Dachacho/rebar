import AppKit
import Foundation

extension BarController {
    func showSettings() {
        if let existing = settingsController {
            existing.show()
            return
        }
        let controller = SettingsWindowController()
        controller.onClose = { [weak self] in
            self?.settingsController = nil
        }
        settingsController = controller
        controller.show()
    }

    func closeSettings() {
        guard let controller = settingsController else { return }
        settingsController = nil
        controller.onClose = nil
        controller.close()
    }
}
