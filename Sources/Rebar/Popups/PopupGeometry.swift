import CoreGraphics
import Foundation

/// Shared popup geometry and motion constants (SPEC §14.5).
enum PopupMetrics {
    static let defaultWidth: Double = 280
    static let padding: Double = 14
    static let rowHeight: Double = 22
    static let sectionTitleHeight: Double = 18
    /// Between sections; a hairline sits in the middle.
    static let sectionSpacing: Double = 17
    static let headerHeight: Double = 44
    static let meterGap: Double = 8
    static let meterHeight: Double = 6
    static let rowMeterWidth: Double = 40
    static let rowMeterHeight: Double = 4
    static let valueColumnWidth: Double = 72
    static let swatchSize: Double = 7
    static let swatchGap: Double = 7
    static let headlineFontSize: Double = 24
    static let calendarHeaderHeight: Double = 28
    static let weekdayHeight: Double = 18
    static let calendarRowHeight: Double = 26
    static let footerHeight: Double = 24
    static let cornerRadius: Double = 12
    static let borderWidth: Double = 1
    static let screenMargin: Double = 8
    static let barGap: Double = 6
    static let bodyFontSize: Double = 13
    static let smallFontSize: Double = 11
    static let chevronFontSize: Double = 16
    static let capsuleWidth: Double = 24
    static let capsuleHeight: Double = 22
    static let capsuleRadius: Double = 6
    static let openDuration: Double = 0.15
    static let dropDistance: Double = 4
}

/// Where a popup is anchored. All rects are in AppKit screen coordinates (origin bottom-left).
struct PopupAnchor: Equatable, Sendable {
    /// The clicked module pill in screen coordinates; its horizontal center anchors the popup.
    var moduleRect: CGRect
    /// The bar panel's frame in screen coordinates; the popup sits below `minY`.
    var barRect: CGRect
    /// The target display's full frame.
    var screenFrame: CGRect
}

enum PopupGeometry {
    /// Frame under the module, centered on it, 6 pt below the bar, clamped 8 pt inside the screen.
    static func frame(size: CGSize, anchor: PopupAnchor) -> CGRect {
        let screen = anchor.screenFrame
        let margin = PopupMetrics.screenMargin
        let minX = screen.minX + margin
        let maxX = screen.maxX - margin - size.width
        let preferredX = anchor.moduleRect.midX - size.width / 2
        let x = maxX < minX ? minX : min(max(preferredX, minX), maxX)

        let top = anchor.barRect.minY - PopupMetrics.barGap
        let minY = screen.minY + margin
        let maxY = screen.maxY - margin - size.height
        let preferredY = top - size.height
        let y = maxY < minY ? minY : min(max(preferredY, minY), maxY)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
