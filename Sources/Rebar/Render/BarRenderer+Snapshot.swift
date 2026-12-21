import AppKit
import QuartzCore

private func pillCGColor(_ c: RGBA) -> CGColor {
    CGColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
}

/// Pill layer styling and off-screen snapshots (`rebar snapshot`, SPEC §8).
extension BarRenderer {
    func applyPillStyle(
        layer: SlotLayer, barStyle: BarStyle, item: LaidOutPill,
        tokens: ThemeTokens, appearance: ColorAppearance, scale: Double
    ) {
        if layer.contentsScale != CGFloat(scale) { layer.contentsScale = CGFloat(scale) }
        layer.isOpaque = false
        layer.masksToBounds = false
        switch barStyle {
        case .pills:
            // The active workspace capsule is its own layer behind the chips; keep the
            // workspaces pill transparent in pills style so that capsule stays visible.
            if item.model.modules.contains("workspaces") {
                layer.backgroundColor = CGColor.clear
                layer.cornerRadius = 0
                layer.borderWidth = 0
                layer.borderColor = nil
            } else {
                layer.backgroundColor = pillCGColor(tokens.pillBg.resolve(appearance))
                layer.cornerRadius = item.cornerRadius
                layer.borderWidth = item.border ? 1 / scale : 0
                layer.borderColor = item.border ? pillCGColor(tokens.pillBorder.resolve(appearance)) : nil
            }
        case .solid, .none:
            layer.backgroundColor = CGColor.clear
            layer.cornerRadius = 0
            layer.borderWidth = 0
            layer.borderColor = nil
        }
    }

    struct SnapshotImage {
        let displayName: String
        let screen: NSScreen
        let appearance: ColorAppearance
        let scale: Double
        let image: CGImage
        let blur: Bool // window server draws the blur; snapshots approximate it with a tint
        let simulatedNotch: Bool
    }

    /// Renders each display's layer tree into an image without the window server.
    func snapshotImages() -> [SnapshotImage] {
        let ordered = entries.values.sorted { $0.info.isMain && !$1.info.isMain }
        return ordered.compactMap { entry in
            let root = entry.panel.rootLayer
            let scale = Double(entry.screen.backingScaleFactor)
            let width = Int((Double(root.bounds.width) * scale).rounded())
            let height = Int((Double(root.bounds.height) * scale).rounded())
            guard width > 0, height > 0,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return nil }
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            Self.displayTree(root)
            root.render(in: context)
            guard let image = context.makeImage() else { return nil }
            let blur = (resolved?.bar.blur ?? false) && resolved?.bar.style == .solid
            return SnapshotImage(
                displayName: entry.info.name, screen: entry.screen, appearance: appearance,
                scale: scale, image: image, blur: blur,
                simulatedNotch: Snapshot.request?.simulateNotch == true
            )
        }
    }

    private static func displayTree(_ layer: CALayer) { layer.displayIfNeeded(); layer.sublayers?.forEach(displayTree) }
}
