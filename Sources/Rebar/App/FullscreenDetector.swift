import CoreGraphics
import Foundation

/// One display's bounds in the window server's global top-left coordinate space.
struct DisplayFootprint: Sendable, Equatable {
    var id: String
    var bounds: CGRect
}

/// One on-screen window, reduced to the metadata the window server exposes without
/// Screen Recording: owner PID, layer and bounds. Window names are never read.
struct WindowFootprint: Sendable, Equatable {
    var ownerPID: Int32
    var layer: Int
    var bounds: CGRect
}

/// Pure fullscreen-window detection (SPEC §3 decision 35). A display is covered when an
/// on-screen layer-0 window owned by another process covers its whole bounds; the native
/// menu bar, Dock, wallpaper and other overlays sit on higher layers and are ignored.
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
            let isCovered = windows.contains { window in
                window.layer == 0
                    && window.ownerPID != ownPID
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

    /// Reads on-screen normal-layer windows from the window server. Bounds, layer and
    /// owner PID are available without Screen Recording (kCGWindowName is never read).
    static func onScreenWindows(ownPID: Int32) -> [WindowFootprint] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var windows: [WindowFootprint] = []
        windows.reserveCapacity(list.count)
        for info in list {
            guard let pid = info[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = info[kCGWindowLayer as String] as? NSNumber,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }
            let ownerPID = pid.int32Value
            let layerValue = layer.intValue
            guard ownerPID != ownPID, layerValue == 0 else { continue }
            windows.append(WindowFootprint(ownerPID: ownerPID, layer: layerValue, bounds: bounds))
        }
        return windows
    }
}
