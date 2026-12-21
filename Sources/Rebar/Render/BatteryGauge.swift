import CoreGraphics

/// The battery icon, drawn instead of using SF Symbols' five fixed steps: a hairline shell
/// with a fill that tracks the exact charge, and a cut-out bolt while charging.
struct BatteryGauge {
    let size: Double
    let scale: Double

    private static let capGap = 1.0
    private static let capWidth = 1.5

    static func bodySize(_ size: Double) -> CGSize {
        CGSize(width: (size * 1.375).rounded(), height: (size * 0.6875).rounded())
    }

    static func width(size: Double) -> Double {
        Double(bodySize(size).width) + capGap + capWidth
    }

    /// Width of the charge inside a `track` wide slot; never thinner than a visible sliver.
    static func fillWidth(level: Double, track: Double) -> Double {
        guard level.isFinite, level > 0 else { return 0 }
        return max(1.5, min(level, 1) * track)
    }

    func draw(
        level: Double, charging: Bool, color: CGColor, fill: CGColor,
        x: Double, centerY: Double, in context: CGContext
    ) {
        let s = max(scale, 1)
        let bodySize = Self.bodySize(size)
        let body = CGRect(
            x: (x * s).rounded() / s,
            y: ((centerY - Double(bodySize.height) / 2) * s).rounded() / s,
            width: bodySize.width, height: bodySize.height
        )
        let shell = color.copy(alpha: color.alpha * 0.5) ?? color
        context.saveGState()
        defer { context.restoreGState() }

        context.setStrokeColor(shell)
        context.setLineWidth(1)
        context.addPath(rounded(body.insetBy(dx: 0.5, dy: 0.5), radius: 3))
        context.strokePath()

        let capHeight = (Double(body.height) * 0.36).rounded()
        let cap = CGRect(x: body.maxX + Self.capGap, y: body.midY - capHeight / 2, width: Self.capWidth, height: capHeight)
        context.setFillColor(shell)
        context.addPath(rounded(cap, radius: Self.capWidth / 2))
        context.fillPath()

        let track = body.insetBy(dx: 2, dy: 2)
        let filled = CGRect(
            x: track.minX, y: track.minY,
            width: Self.fillWidth(level: level, track: track.width), height: track.height
        )
        if filled.width > 0, level > 0 {
            context.setFillColor(fill)
            context.addPath(rounded(filled, radius: 1.5))
            context.fillPath()
        }
        if charging { drawBolt(in: body, color: color, context: context) }
    }

    /// Bolt with a clear halo, so it reads on both the filled and the empty part.
    private func drawBolt(in body: CGRect, color: CGColor, context: CGContext) {
        let height = body.height + 1
        let width = height * 0.62
        let origin = CGPoint(x: body.midX - width / 2, y: body.midY - height / 2)
        let points: [(Double, Double)] = [(0.62, 1), (0, 0.42), (0.44, 0.42), (0.36, 0), (1, 0.6), (0.55, 0.6)]
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: origin.x + $0.0 * width, y: origin.y + $0.1 * height) })
        path.closeSubpath()
        context.setLineJoin(.round)
        context.setBlendMode(.clear)
        context.setLineWidth(2.5)
        context.addPath(path)
        context.strokePath()
        context.setBlendMode(.normal)
        context.setFillColor(color)
        context.addPath(path)
        context.fillPath()
    }

    private func rounded(_ rect: CGRect, radius: Double) -> CGPath {
        let clamped = max(0, min(radius, min(rect.width, rect.height) / 2))
        return CGPath(roundedRect: rect, cornerWidth: clamped, cornerHeight: clamped, transform: nil)
    }
}
