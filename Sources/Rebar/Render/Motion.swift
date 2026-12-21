import AppKit
import QuartzCore

/// rebar's only motion (SPEC decision 31): newly appearing pills fade in once over 0.15 s.
/// State changes are instant; nothing loops, so idle CPU stays at zero. Motion is instant
/// when the system *Reduce motion* setting is on (SPEC §14).
extension BarRenderer {
    static var motionEnabled: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// A fresh animation per layer: Core Animation does not promise shared instances are safe
    /// to add to several layers at once.
    static func makeAppearFade() -> CABasicAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.15
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return fade
    }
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
