import CoreGraphics
import Foundation

// MARK: - Layout output

/// One element placed inside a pill layer (pill-local coordinates, origin bottom-left, y up).
struct LaidOutElement: Equatable {
    var element: RenderElement
    var x: Double        // full occupied slot (includes the element's own horizontalPadding)
    var width: Double
    var children: [LaidOutElement]   // chip children, in the same pill-local coordinate space

    var contentX: Double { x + (element.horizontalPadding ?? 0) }
    var contentWidth: Double { max(0, width - 2 * (element.horizontalPadding ?? 0)) }
}

/// One pill placed in the panel's root layer (bar coordinates, origin bottom-left).
struct LaidOutPill: Equatable {
    var model: PillModel
    var frame: CGRect
    var elements: [LaidOutElement]
    var cornerRadius: Double
    var border: Bool
}

/// Bar-relevant geometry of one screen, in bar-local coordinates.
struct BarScreenGeometry: Equatable, Sendable {
    var width: Double
    var auxTopLeftMaxX: Double?   // auxiliaryTopLeftArea.maxX - screen.frame.minX (notched screens)
    var auxTopRightMinX: Double?  // auxiliaryTopRightArea.minX - screen.frame.minX (notched screens)

    /// Width of the centered notch used by `rebar snapshot --notch`.
    static let simulatedNotchWidth: Double = 200

    /// Simulates a centered notch on a screen of `width` points.
    static func simulatedNotch(width: Double) -> BarScreenGeometry {
        let half = min(simulatedNotchWidth, width) / 2
        return BarScreenGeometry(
            width: width,
            auxTopLeftMaxX: width / 2 - half,
            auxTopRightMinX: width / 2 + half
        )
    }

    /// The notch span `(left, right)` when avoiding it and the display actually has one.
    func notchBounds(avoid: Bool) -> (left: Double, right: Double)? {
        guard avoid, let left = auxTopLeftMaxX, let right = auxTopRightMinX, right > left else {
            return nil
        }
        return (left, right)
    }
}

// MARK: - Layout math

/// Pure measurement and placement for bars, pills, chips, and elements.
enum BarLayout {
    /// Gap between elements inside a pill and between children of a chip.
    static let innerGap: Double = 4
    static let errorBadgeKey = "__config_error__"
    static let errorBadgeMaxChars = 24

    /// Builds the config error badge pill (danger text, truncated to ~24 chars).
    static func errorBadgeModel(text: String, resolved: ResolvedConfig) -> PillModel {
        let singleLine = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        let display = ModuleSupport.truncate(singleLine, maxChars: errorBadgeMaxChars)
        let font = ResolvedFont(name: resolved.bar.font, size: resolved.bar.fontSize, weight: resolved.bar.fontWeight)
        let tokens = resolved.theme.tokens
        // A neutral capsule with danger ink, never filled red (Darkline's error pill rule).
        let icon = RenderElement(.symbol("exclamationmark.triangle.fill", size: resolved.bar.iconSize - 2, color: tokens.danger))
        let label = RenderElement(.text(display, font: font, color: tokens.danger))
        let chip = RenderElement(
            .chip([icon, label], background: tokens.pillBg, cornerRadius: resolved.pill.radius, paddingX: 6),
            rim: tokens.pillBorder
        )
        return PillModel(key: errorBadgeKey, elements: [chip])
    }

    /// Width of an element's full slot, including its horizontal padding.
    @MainActor
    static func width(of element: RenderElement, text: TextRenderer) -> Double {
        (element.horizontalPadding ?? 0) * 2 + contentWidth(of: element, text: text)
    }

    /// Width of an element's content, excluding its own horizontal padding.
    @MainActor
    static func contentWidth(of element: RenderElement, text: TextRenderer) -> Double {
        switch element.content {
        case .text(let string, font: let font, color: _):
            return text.width(string, font: font)
        case .glyph(let string, font: let font, color: _):
            return text.width(string, font: font)
        case .symbol(_, size: let size, color: _):
            return size
        case .appIcon(pid: _, size: let size):
            return size
        case .dot(size: let size, color: _):
            return size
        case .battery(level: _, charging: _, size: let size, color: _, fill: _):
            return BatteryGauge.width(size: size)
        case .space(let value):
            return max(0, min(value, 100_000))
        case .chip(let children, background: _, cornerRadius: _, paddingX: let paddingX):
            return paddingX * 2 + stackWidth(children, text: text)
        }
    }

    /// Total width of elements laid out in a row with `innerGap` between them.
    @MainActor
    static func stackWidth(_ elements: [RenderElement], text: TextRenderer) -> Double {
        guard !elements.isEmpty else { return 0 }
        let widths = elements.reduce(0.0) { $0 + width(of: $1, text: text) }
        return widths + innerGap * Double(elements.count - 1)
    }

    /// Places `elements` in a row starting at `startX` (pill-local or chip-local absolute x).
    @MainActor
    static func layoutElements(
        _ elements: [RenderElement],
        startingAt startX: Double,
        text: TextRenderer
    ) -> (elements: [LaidOutElement], width: Double) {
        var placed: [LaidOutElement] = []
        var cursor = startX
        for (index, element) in elements.enumerated() {
            if index > 0 { cursor += innerGap }
            let elementWidth = width(of: element, text: text)
            var children: [LaidOutElement] = []
            if case .chip(let childElements, background: _, cornerRadius: _, paddingX: let paddingX) = element.content {
                let childStart = cursor + (element.horizontalPadding ?? 0) + paddingX
                children = layoutElements(childElements, startingAt: childStart, text: text).elements
            }
            placed.append(LaidOutElement(element: element, x: cursor, width: elementWidth, children: children))
            cursor += elementWidth
        }
        return (placed, cursor - startX)
    }

    /// Lays out the whole bar: left, center (notch-aware), right, and the error badge.
    /// Overflow shortens `now_playing`, then `front_app` text before clamping sections
    /// to their side of a notch.
    @MainActor
    static func layoutBar(
        sections: BarSections,
        errorBadge: String?,
        bar: BarConfig,
        pill: PillConfig,
        resolved: ResolvedConfig,
        geometry: BarScreenGeometry,
        text: TextRenderer
    ) -> [LaidOutPill] {
        let badgeModel = errorBadge.map { errorBadgeModel(text: $0, resolved: resolved) }
        let fitted = OverflowLayout.resolve(
            sections: sections, badgeModel: badgeModel, bar: bar, pill: pill, resolved: resolved,
            geometry: geometry, text: text
        )
        let leftModels = fitted.left.filter { !$0.elements.isEmpty }
        let centerModels = fitted.center.filter { !$0.elements.isEmpty }
        let rightModels = fitted.right.filter { !$0.elements.isEmpty }

        let barWidth = geometry.width
        let padding = bar.padding
        let gap = bar.gap
        let pillHeight = pill.height
        let pillY = (bar.height - pillHeight) / 2
        let notch = geometry.notchBounds(avoid: bar.notch == .avoid)
        let leftLimit = notch?.left ?? (barWidth - padding)
        let rightMin = notch?.right ?? padding

        let leftPlacements = placeLeft(
            leftModels, startingAt: padding, limit: leftLimit, gap: gap, pill: pill, text: text
        )
        let leftEnd = leftPlacements.last.map { $0.x + $0.width } ?? padding

        var rightLimit = barWidth - padding
        var badgePlacement: Placement?
        if let badgeModel {
            let badgeWidth = pillWidth(badgeModel, pill: pill, text: text)
            let badgeX = rightLimit - badgeWidth
            badgePlacement = Placement(model: badgeModel, x: badgeX, width: badgeWidth)
            rightLimit = badgeX - gap
        }

        let rightPlacements = placeRight(
            rightModels, endingAt: rightLimit, minimumX: rightMin, gap: gap, pill: pill, text: text
        )
        let rightBoundary = rightPlacements.first?.x ?? rightLimit

        let centerPlacements = placeCenter(
            centerModels,
            in: CenterBounds(
                barWidth: barWidth,
                padding: padding,
                gap: gap,
                leftEnd: leftEnd,
                leftIsEmpty: leftModels.isEmpty,
                rightBoundary: rightBoundary,
                rightIsEmpty: rightModels.isEmpty,
                notch: bar.notch,
                geometry: geometry
            ),
            pill: pill,
            text: text
        )

        var all = leftPlacements + centerPlacements + rightPlacements
        if let badgePlacement { all.append(badgePlacement) }

        return all.map { placement in
            let laidOut = layoutElements(placement.model.elements, startingAt: pill.paddingX, text: text)
            return LaidOutPill(
                model: placement.model,
                frame: CGRect(x: placement.x, y: pillY, width: placement.width, height: pillHeight),
                elements: laidOut.elements,
                cornerRadius: pill.radius,
                border: pill.border
            )
        }
    }

    // MARK: Placement helpers

    private struct Placement {
        var model: PillModel
        var x: Double
        var width: Double
    }

    private struct CenterBounds {
        var barWidth: Double
        var padding: Double
        var gap: Double
        var leftEnd: Double
        var leftIsEmpty: Bool
        var rightBoundary: Double
        var rightIsEmpty: Bool
        var notch: NotchMode
        var geometry: BarScreenGeometry
    }

    @MainActor
    private static func pillWidth(_ model: PillModel, pill: PillConfig, text: TextRenderer) -> Double {
        stackWidth(model.elements, text: text) + pill.paddingX * 2
    }

    @MainActor
    private static func placeLeft(_ models: [PillModel], startingAt start: Double, limit: Double,
                                  gap: Double, pill: PillConfig, text: TextRenderer) -> [Placement] {
        var cursor = start
        var placements: [Placement] = []
        for model in models {
            if !placements.isEmpty { cursor += gap }
            let width = pillWidth(model, pill: pill, text: text)
            if cursor + width > limit + 0.001 { break }
            placements.append(Placement(model: model, x: cursor, width: width))
            cursor += width
        }
        return placements
    }

    @MainActor
    private static func placeRight(_ models: [PillModel], endingAt end: Double, minimumX: Double,
                                   gap: Double, pill: PillConfig, text: TextRenderer) -> [Placement] {
        let widths = models.map { pillWidth($0, pill: pill, text: text) }
        let total = widths.reduce(0, +) + gap * Double(max(0, models.count - 1))
        var cursor = end - total
        var placements: [Placement] = []
        for (model, width) in zip(models, widths) {
            if cursor >= minimumX - 0.001 {
                placements.append(Placement(model: model, x: cursor, width: width))
            }
            cursor += width + gap
        }
        return placements
    }

    @MainActor
    private static func placeCenter(_ models: [PillModel], in bounds: CenterBounds,
                                    pill: PillConfig, text: TextRenderer) -> [Placement] {
        guard !models.isEmpty else { return [] }
        let widths = models.map { pillWidth($0, pill: pill, text: text) }
        let total = widths.reduce(0, +) + bounds.gap * Double(models.count - 1)
        let preferredX = bounds.barWidth / 2 - total / 2

        let minimumX = bounds.leftIsEmpty ? bounds.padding : bounds.leftEnd + bounds.gap
        let rightGap = bounds.rightIsEmpty ? 0 : bounds.gap
        let maximumX = bounds.rightBoundary - rightGap - total

        let x: Double
        if let notch = bounds.geometry.notchBounds(avoid: bounds.notch == .avoid) {
            // With `notch = "avoid"`, center lives to the right of the notch, between the
            // notch edge and the right section.
            let regionStart = notch.right
            let regionEnd = bounds.rightBoundary - rightGap
            let upper = regionEnd - total
            if upper < regionStart {
                x = regionStart
            } else {
                let centered = regionStart + (regionEnd - regionStart - total) / 2
                x = max(regionStart, min(centered, upper))
            }
        } else if maximumX < minimumX {
            x = minimumX
        } else {
            x = max(minimumX, min(preferredX, maximumX))
        }

        var cursor = x
        var placements: [Placement] = []
        for (model, width) in zip(models, widths) {
            placements.append(Placement(model: model, x: cursor, width: width))
            cursor += width + bounds.gap
        }
        return placements
    }
}
