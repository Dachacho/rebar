import AppKit
import Darwin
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
        // The settings window's AppKit/CA allocations are freed; ask malloc to return the
        // pages so phys_footprint drops back within the §10 budget without waiting.
        malloc_zone_pressure_relief(nil, 0)
        Task { @MainActor in
            for _ in 0..<32 {
                try? await Task.sleep(for: .milliseconds(250))
                malloc_zone_pressure_relief(nil, 0)
            }
        }
    }
}
