import CoreGraphics
import Foundation

/// `rebar snapshot --popups`: every popup with live data as a PNG, without opening a window.
@MainActor
enum PopupSnapshot {
    private static let margin = 24.0
    private static let scale = 2.0

    static func write(_ host: PopupHost, to directory: URL) async -> Int32 {
        guard let resolved = host.resolved else { return 1 }
        // CPU numbers are deltas: prime the sampler once, then read it warm.
        _ = host.snapshotLayout(.cpu, now: Date())
        try? await Task.sleep(for: .milliseconds(500))
        let appearance = host.appearance
        var status: Int32 = 0
        for kind in [PopupKind.clock, .cpu, .ram, .battery] {
            guard let layout = host.snapshotLayout(kind, now: Date()) else { continue }
            let url = directory.appendingPathComponent("popup-\(kind.rawValue)-\(appearance.rawValue).png")
            guard let image = image(layout, tokens: resolved.theme.tokens, appearance: appearance),
                  Snapshot.save(image, to: url)
            else {
                CLIOutput.err("rebar: failed to write \(url.path)")
                status = 1
                continue
            }
            CLIOutput.out(url.path)
        }
        return status
    }

    private static func image(_ layout: PopupLayout, tokens: ThemeTokens, appearance: ColorAppearance) -> CGImage? {
        let size = CGSize(width: layout.size.width + margin * 2, height: layout.size.height + margin * 2)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(gray: appearance == .dark ? 0.09 : 0.86, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.translateBy(x: margin, y: margin)

        let fill = tokens.pillBg.resolve(appearance)
        // Stand-in for the popover material, which only the window server can draw.
        let ground = fill.a >= 1 ? cgColor(fill) : CGColor(gray: appearance == .dark ? 0.17 : 0.96, alpha: 1)
        let shape = CGPath(
            roundedRect: CGRect(origin: .zero, size: layout.size),
            cornerWidth: PopupMetrics.cornerRadius, cornerHeight: PopupMetrics.cornerRadius, transform: nil
        )
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -8), blur: 32, color: CGColor(gray: 0, alpha: 0.35))
        context.setFillColor(ground)
        context.addPath(shape)
        context.fillPath()
        context.restoreGState()
        context.setStrokeColor(cgColor(tokens.pillBorder.resolve(appearance)))
        context.setLineWidth(1 / scale)
        context.addPath(shape)
        context.strokePath()
        PopupPainter(textRenderer: TextRenderer(), scale: scale, drawOps: layout.drawOps).draw(in: context)
        return context.makeImage()
    }

    private static func cgColor(_ c: RGBA) -> CGColor {
        CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
    }
}
