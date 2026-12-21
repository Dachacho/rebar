import CoreGraphics
import Foundation

/// One display's bounds in the window server's global top-left coordinate space.
struct DisplayFootprint: Sendable, Equatable {
    var id: String
    var bounds: CGRect
}

/// One on-screen window, reduced to the metadata the window server exposes without
/// Screen Recording: owner PID, layer, alpha and bounds. Window names are never read.
struct WindowFootprint: Sendable, Equatable {
    var ownerPID: Int32
    var layer: Int
    var bounds: CGRect
    var alpha: Double = 1
}

/// Pure fullscreen-window detection (SPEC §3 decision 35). A display is covered when an
/// opaque/visible on-screen layer-0 window owned by another process covers its whole bounds;
/// the native menu bar, Dock, wallpaper and other overlays sit on other layers and are ignored.
enum FullscreenDetector {
    /// Window bounds can round sub-pixel by one point; anything smaller is a normal window.
    static let coverageTolerance: CGFloat = 1

    static func coveredDisplays(
        displays: [DisplayFootprint],
        windows: [WindowFootprint],
        ownPID: Int32
    ) -> Set<String> {
        var covered: Set<String> = []
        for display in displays {
            let target = display.bounds
            guard target.width > 0, target.height > 0 else { continue }
            let isCovered = windows.contains { window in
                window.layer == 0
                    && window.ownerPID != ownPID
                    && window.alpha > 0
                    && window.bounds.width > 0
                    && window.bounds.height > 0
                    && window.bounds.minX <= target.minX + coverageTolerance
                    && window.bounds.minY <= target.minY + coverageTolerance
                    && window.bounds.maxX >= target.maxX - coverageTolerance
                    && window.bounds.maxY >= target.maxY - coverageTolerance
            }
            if isCovered { covered.insert(display.id) }
        }
        return covered
    }

    /// Reads visible on-screen normal-layer windows from the window server. Bounds, layer,
    /// alpha and owner PID are available without Screen Recording (kCGWindowName is never read).
    static func onScreenWindows(ownPID: Int32) -> [WindowFootprint] {
        allOnScreenWindows(ownPID: ownPID).filter { $0.layer == 0 }
    }

    /// Every on-screen window from the window server, all layers, reduced to bounds, layer,
    /// alpha and owner PID (used for fullscreen detection and menu-bar reveal detection).
    static func allOnScreenWindows(ownPID: Int32) -> [WindowFootprint] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [NSDictionary] else {
            return []
        }
        var windows: [WindowFootprint] = []
        for info in list {
            guard let layer = info[kCGWindowLayer] as? NSNumber,
                  let pid = info[kCGWindowOwnerPID] as? NSNumber
            else { continue }
            let ownerPID = pid.int32Value
            guard ownerPID != ownPID else { continue }
            let alpha = (info[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1
            guard alpha > 0 else { continue }
            guard let boundsDict = info[kCGWindowBounds] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width > 0,
                  bounds.height > 0
            else { continue }
            windows.append(WindowFootprint(
                ownerPID: ownerPID, layer: layer.intValue, bounds: bounds, alpha: alpha
            ))
        }
        return windows
    }
}
