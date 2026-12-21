import AppKit
import QuartzCore

extension BarRenderer {
    // MARK: - Snapshot

    struct SnapshotImage {
        let displayName: String
        let screen: NSScreen
        let appearance: ColorAppearance
        let scale: Double
        let image: CGImage
        let blur: Bool // window server draws the blur; snapshots approximate it with a tint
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
            return SnapshotImage(displayName: entry.info.name, screen: entry.screen, appearance: appearance, scale: scale, image: image, blur: blur)
        }
    }

    private static func displayTree(_ layer: CALayer) { layer.displayIfNeeded(); layer.sublayers?.forEach(displayTree) }
}
