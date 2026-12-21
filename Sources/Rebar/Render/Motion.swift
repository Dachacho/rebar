import AppKit
import QuartzCore

/// rebar's motion vocabulary (SPEC §14): appear fade, capsule glide and menu-reveal
/// fade. Everything is instant when *Reduce Motion* is on.
extension BarRenderer {
    static let appearFade: CABasicAnimation = {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.15
        return fade
    }()
}

enum Motion {
    static let capsuleDuration: CFTimeInterval = 0.18
    static let menuFadeDuration: CFTimeInterval = 0.15
    /// Anomaly ease-out curve for the active capsule glide.
    @MainActor static let capsuleTiming = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)

    /// Reads the system accessibility setting (in-process, no polling).
    @MainActor static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
