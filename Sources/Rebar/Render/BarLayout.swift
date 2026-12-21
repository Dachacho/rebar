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
        let leftModels = sections.left.filter { !$0.elements.isEmpty }
        let centerModels = sections.center.filter { !$0.elements.isEmpty }
        let rightModels = sections.right.filter { !$0.elements.isEmpty }
        let badgeModel = errorBadge.map { errorBadgeModel(text: $0, resolved: resolved) }

        let barWidth = geometry.width
        let padding = bar.padding
        let gap = bar.gap
        let pillHeight = pill.height
        let pillY = (bar.height - pillHeight) / 2

        let leftPlacements = placeLeft(leftModels, startingAt: padding, gap: gap, pill: pill, text: text)
        let leftEnd = leftPlacements.last.map { $0.x + $0.width } ?? padding

        var rightLimit = barWidth - padding
        var badgePlacement: Placement?
        if let badgeModel {
            let badgeWidth = pillWidth(badgeModel, pill: pill, text: text)
            let badgeX = rightLimit - badgeWidth
            badgePlacement = Placement(model: badgeModel, x: badgeX, width: badgeWidth)
            rightLimit = badgeX - gap
        }

        let rightPlacements = placeRight(rightModels, endingAt: rightLimit, gap: gap, pill: pill, text: text)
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
    private static func placeLeft(_ models: [PillModel], startingAt start: Double, gap: Double,
                                  pill: PillConfig, text: TextRenderer) -> [Placement] {
        var cursor = start
        var placements: [Placement] = []
        for (index, model) in models.enumerated() {
            if index > 0 { cursor += gap }
            let width = pillWidth(model, pill: pill, text: text)
            placements.append(Placement(model: model, x: cursor, width: width))
            cursor += width
        }
        return placements
    }

    @MainActor
    private static func placeRight(_ models: [PillModel], endingAt end: Double, gap: Double,
                                   pill: PillConfig, text: TextRenderer) -> [Placement] {
        let widths = models.map { pillWidth($0, pill: pill, text: text) }
        let total = widths.reduce(0, +) + gap * Double(max(0, models.count - 1))
        var cursor = end - total
        var placements: [Placement] = []
        for (model, width) in zip(models, widths) {
            placements.append(Placement(model: model, x: cursor, width: width))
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
        if bounds.notch == .avoid,
           let notchLeft = bounds.geometry.auxTopLeftMaxX,
           let notchRight = bounds.geometry.auxTopRightMinX,
           notchRight > notchLeft,
           preferredX < notchRight,
           preferredX + total > notchLeft {
            // Center in the region to the right of the notch, clamped to the right section.
            let regionStart = notchRight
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

// MARK: - Element painting

private func makeSlotCGColor(_ color: RGBA) -> CGColor {
    CGColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: CGFloat(color.a))
}

/// Draws laid-out pill elements in pill-layer coordinates (origin bottom-left, y up).
@MainActor
struct ElementPainter {
    let text: TextRenderer
    let icons: IconCache
    let appearance: ColorAppearance
    let fontWeight: FontWeight
    let scale: Double
    let pillHeight: Double
    let pillRadius: Double

    func draw(elements: [LaidOutElement], in context: CGContext) {
        drawBackgrounds(elements, in: context)
        drawContent(elements, in: context)
    }

    private func drawBackgrounds(_ elements: [LaidOutElement], in context: CGContext) {
        for item in elements {
            if let background = item.element.background {
                let rect = CGRect(x: item.x, y: 0, width: item.width, height: pillHeight)
                fillRounded(rect, radius: item.element.cornerRadius ?? pillRadius, color: background, in: context)
            }
            if case .chip(_, background: let background, cornerRadius: let cornerRadius, paddingX: _) = item.element.content {
                let rect = CGRect(x: item.contentX, y: 0, width: item.contentWidth, height: pillHeight)
                if let background { fillRounded(rect, radius: cornerRadius, color: background, in: context) }
                if let rim = item.element.rim { strokeRounded(rect, radius: cornerRadius, color: rim, in: context) }
                drawBackgrounds(item.children, in: context)
            }
        }
    }

    private func drawContent(_ elements: [LaidOutElement], in context: CGContext) {
        let centerY = pillHeight / 2
        for item in elements {
            switch item.element.content {
            case .text(let string, font: let font, color: let color):
                text.draw(string, font: font, color: color.resolve(appearance), x: item.contentX, centerY: centerY, scale: scale, in: context)
            case .glyph(let string, font: let font, color: let color):
                text.draw(string, font: font, color: color.resolve(appearance), x: item.contentX, centerY: centerY, scale: scale, in: context)
            case .symbol(let name, size: let size, color: let color):
                if let image = icons.symbol(
                    name,
                    size: size,
                    weight: item.element.weight ?? fontWeight,
                    color: color.resolve(appearance),
                    scale: scale
                ) {
                    drawImage(image, x: item.contentX, size: size, centerY: centerY, in: context)
                }
            case .appIcon(pid: let pid, size: let size):
                let pixels = size * scale
                guard pixels.isFinite, pixels > 0 else { break }
                let pixelSize = max(1, Int(pixels.rounded(.up)))
                if let image = icons.appIcon(pid: pid, pixelSize: pixelSize) {
                    drawImage(image, x: item.contentX, size: size, centerY: centerY, in: context)
                }
            case .dot(size: let size, color: let color):
                context.setFillColor(makeSlotCGColor(color.resolve(appearance)))
                let rect = CGRect(x: item.contentX, y: centerY - size / 2, width: size, height: size)
                context.fillEllipse(in: rect)
            case .space:
                break
            case .chip:
                drawContent(item.children, in: context)
            }
        }
    }

    private func fillRounded(_ rect: CGRect, radius: Double, color: ColorPair, in context: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }
        context.setFillColor(makeSlotCGColor(color.resolve(appearance)))
        let clamped = max(0, min(radius, min(rect.width, rect.height) / 2))
        if clamped <= 0 {
            context.fill(rect)
            return
        }
        let path = CGPath(roundedRect: rect, cornerWidth: clamped, cornerHeight: clamped, transform: nil)
        context.addPath(path)
        context.fillPath()
    }

    /// One-physical-pixel ring inside `rect` (Anomaly's 0.5 pt rim on Retina).
    private func strokeRounded(_ rect: CGRect, radius: Double, color: ColorPair, in context: CGContext) {
        let resolved = color.resolve(appearance)
        guard rect.width > 0, rect.height > 0, resolved.a > 0 else { return }
        let width = 1 / max(scale, 1)
        let inset = rect.insetBy(dx: width / 2, dy: width / 2)
        let clamped = max(0, min(radius - width / 2, min(inset.width, inset.height) / 2))
        context.setStrokeColor(makeSlotCGColor(resolved))
        context.setLineWidth(width)
        context.addPath(CGPath(roundedRect: inset, cornerWidth: clamped, cornerHeight: clamped, transform: nil))
        context.strokePath()
    }

    private func drawImage(_ image: CGImage, x: Double, size: Double, centerY: Double, in context: CGContext) {
        guard size > 0 else { return }
        let s = max(scale, 1)
        let alignedX = (x * s).rounded() / s
        let alignedY = ((centerY - size / 2) * s).rounded() / s
        context.saveGState()
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: alignedX, y: alignedY, width: size, height: size))
        context.restoreGState()
    }
}
