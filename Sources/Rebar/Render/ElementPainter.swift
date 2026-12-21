import CoreGraphics
import Foundation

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
                    drawImage(image, x: item.contentX, size: size, centerY: centerY, alpha: item.element.opacity, in: context)
                }
            case .dot(size: let size, color: let color):
                context.setFillColor(makeSlotCGColor(color.resolve(appearance)))
                let rect = CGRect(x: item.contentX, y: centerY - size / 2, width: size, height: size)
                context.fillEllipse(in: rect)
            case let .battery(level: level, charging: charging, size: size, color: color, fill: fill):
                BatteryGauge(size: size, scale: scale).draw(
                    level: level, charging: charging,
                    color: makeSlotCGColor(color.resolve(appearance)), fill: makeSlotCGColor(fill.resolve(appearance)),
                    x: item.contentX, centerY: centerY, in: context
                )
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

    private func drawImage(_ image: CGImage, x: Double, size: Double, centerY: Double, alpha: Double = 1, in context: CGContext) {
        guard size > 0 else { return }
        let s = max(scale, 1)
        let alignedX = (x * s).rounded() / s
        let alignedY = ((centerY - size / 2) * s).rounded() / s
        context.saveGState()
        context.interpolationQuality = .high
        context.setAlpha(alpha)
        context.draw(image, in: CGRect(x: alignedX, y: alignedY, width: size, height: size))
        context.restoreGState()
    }
}
