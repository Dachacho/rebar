import AppKit
import Foundation

/// Privacy mode (SPEC §14.8).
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
}
