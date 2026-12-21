import AppKit

/// Screen ↔ window-server coordinate helpers shared by `BarRenderer` and display sync.
extension BarRenderer {
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return number.uint32Value
    }

    static func displayUUID(for screen: NSScreen) -> String? {
        guard let displayID = displayID(for: screen) else { return nil }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        guard let string = CFUUIDCreateString(nil, uuid) as String? else { return nil }
        return string.uppercased()
    }

    static func panelFrame(for screen: NSScreen, barHeight: Double) -> CGRect {
        let frame = screen.frame
        return CGRect(
            x: frame.minX,
            y: frame.maxY - barHeight,
            width: frame.width,
            height: barHeight
        )
    }

    /// Bar-local geometry for one display, optionally with a simulated centered notch
    /// (`rebar snapshot --notch`).
    static func barGeometry(for screen: NSScreen, simulateNotch: Bool) -> BarScreenGeometry {
        let frame = screen.frame
        let width = Double(frame.width)
        if simulateNotch { return .simulatedNotch(width: width) }
        return BarScreenGeometry(
            width: width,
            auxTopLeftMaxX: screen.auxiliaryTopLeftArea.map { Double($0.maxX - frame.minX) },
            auxTopRightMinX: screen.auxiliaryTopRightArea.map { Double($0.minX - frame.minX) }
        )
    }
}

/// Placement math for popups (§14.5) and the settings window (§14.9), kept pure so the
/// two-display behaviour can be tested without opening windows.
enum ScreenGeometry {
    /// Clamp margin inside the screen edges for popup panels.
    static let popupEdgeInset: Double = 8
    /// Vertical gap between the bar and a popup.
    static let popupBarGap: Double = 6
    static let settingsDefaultSize = CGSize(width: 720, height: 520)

    /// Anchors a popup under a module: centered on the module, 6 pt below the bar,
    /// clamped 8 pt inside the screen. `moduleFrame` is in bar-local coordinates.
    static func popupFrame(
        moduleFrame: CGRect,
        popupSize: CGSize,
        barHeight: Double,
        screenFrame: CGRect
    ) -> CGRect {
        let minX = screenFrame.minX + popupEdgeInset
        let maxX = screenFrame.maxX - popupEdgeInset
        let width = min(popupSize.width, max(0, maxX - minX))
        let idealX = screenFrame.minX + moduleFrame.midX - width / 2
        let x = max(minX, min(idealX, maxX - width))
        let top = screenFrame.maxY - barHeight - popupBarGap
        return CGRect(x: x, y: top - popupSize.height, width: width, height: popupSize.height)
    }

    /// Centers `size` in `container`, shrinking only when it would not fit.
    static func centeredFrame(size: CGSize, in container: CGRect) -> CGRect {
        let width = min(size.width, container.width)
        let height = min(size.height, container.height)
        return CGRect(
            x: container.midX - width / 2,
            y: container.midY - height / 2,
            width: width,
            height: height
        )
    }

    /// Index of the screen whose frame contains `point` (window-server agnostic, pure).
    static func screenIndex(containing point: CGPoint, frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.contains(point) }
    }

    /// The settings window opens centered on `screen`'s visible frame.
    @MainActor
    static func settingsFrame(on screen: NSScreen, size: CGSize = settingsDefaultSize) -> CGRect {
        centeredFrame(size: size, in: screen.visibleFrame)
    }

    /// The screen that owns the active space/settings window: `NSScreen.main` (the screen
    /// with the key window, or the menu-bar screen when rebar is never key), then the
    /// screen containing the key window frame, then the screen under the pointer.
    @MainActor
    static func activeScreen(
        among screens: [NSScreen] = NSScreen.screens,
        keyWindowFrame: CGRect? = nil,
        pointer: CGPoint = NSEvent.mouseLocation
    ) -> NSScreen? {
        guard !screens.isEmpty else { return nil }
        if let main = NSScreen.main, screens.contains(main) { return main }
        let frames = screens.map(\.frame)
        if let keyWindowFrame,
           let index = screenIndex(containing: CGPoint(x: keyWindowFrame.midX, y: keyWindowFrame.midY), frames: frames) {
            return screens[index]
        }
        if let index = screenIndex(containing: pointer, frames: frames) {
            return screens[index]
        }
        return screens.first
    }
}

/// Popup/settings placement hooks for the popup host (§14.5) and settings window (§14.9).
extension BarRenderer {
    /// Popup frame on the display that owns `display`, clamped inside that screen.
    func popupFrame(for display: DisplayInfo, moduleFrame: CGRect, popupSize: CGSize) -> CGRect? {
        guard let screenFrame = screenFrame(for: display) else { return nil }
        return ScreenGeometry.popupFrame(
            moduleFrame: moduleFrame, popupSize: popupSize,
            barHeight: barHeight, screenFrame: screenFrame
        )
    }

    /// Settings window frame centered on the active screen.
    @MainActor
    func settingsPlacement() -> (screen: NSScreen, frame: CGRect)? {
        guard let screen = ScreenGeometry.activeScreen() else { return nil }
        return (screen, ScreenGeometry.settingsFrame(on: screen))
    }
}
