import CoreGraphics
import Foundation

/// Detects displays where the native auto-hide menu bar is currently shown (SPEC §14.3).
/// Uses only on-screen bounds/layer/owner/alpha from `CGWindowListCopyWindowInfo`, like
/// the fullscreen detector (decision 35); window names are never read.
enum MenuBarDetector {
    /// Menu bar windows live around level 24–25, well above normal windows.
    static let minimumLayer = 20
    static let maximumHeight: CGFloat = 48
    /// The menu bar spans the display width; require at least half to ignore small overlays.
    static let minimumWidthFraction: CGFloat = 0.5
    static let topTolerance: CGFloat = 2

    static func shownDisplays(
        displays: [DisplayFootprint],
        windows: [WindowFootprint],
        ownPID: Int32
    ) -> Set<String> {
        var shown: Set<String> = []
        for display in displays {
            let target = display.bounds
            guard target.width > 0, target.height > 0 else { continue }
            let visible = windows.contains { window in
                window.ownerPID != ownPID
                    && window.alpha > 0
                    && window.layer >= minimumLayer
                    && window.bounds.height > 0
                    && window.bounds.height <= maximumHeight
                    && window.bounds.width >= target.width * minimumWidthFraction
                    && abs(window.bounds.minY - target.minY) <= topTolerance
                    && window.bounds.maxX > target.minX
                    && window.bounds.minX < target.maxX
            }
            if visible { shown.insert(display.id) }
        }
        return shown
    }
}
