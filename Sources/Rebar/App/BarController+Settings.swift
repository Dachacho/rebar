import Foundation

/// The settings window lives in its own `rebar settings` process (SPEC decision 56), so
/// opening it never grows the bar's memory.
extension BarController {
    func showSettings() {
        SettingsProcess.open()
    }

    func closeSettings() {
        SettingsProcess.close()
    }
}
