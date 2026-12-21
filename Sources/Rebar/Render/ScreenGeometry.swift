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
}
