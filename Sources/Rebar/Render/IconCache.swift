import AppKit
import CoreGraphics

/// Rasterized LRU cache for app icons and SF Symbols.
/// Keeps only the bitmap `CGImage` for each requested pixel size; full-size `NSImage`s are dropped.
@MainActor
final class IconCache {
    private struct AppIconKey: Hashable {
        var pid: Int32
        var pixelSize: Int
    }

    private struct SymbolKey: Hashable {
        var name: String
        var size: Double
        var weight: FontWeight
        var color: RGBA
        var scale: Double
    }

    private static let symbolCapacity = 128

    private var appIcons: RenderLRUCache<AppIconKey, CGImage>
    private var symbols = RenderLRUCache<SymbolKey, CGImage>(capacity: IconCache.symbolCapacity)

    init(capacity: Int = 32) {
        appIcons = RenderLRUCache<AppIconKey, CGImage>(capacity: capacity)
    }

    /// Rasterizes the running application's icon at `pixelSize` × `pixelSize` pixels.
    func appIcon(pid: Int32, pixelSize: Int) -> CGImage? {
        guard pixelSize > 0 else { return nil }
        let key = AppIconKey(pid: pid, pixelSize: pixelSize)
        if let cached = appIcons.value(for: key) {
            return cached
        }
        guard let icon = NSRunningApplication(processIdentifier: pid)?.icon,
              let image = Self.rasterizeAppIcon(icon, pixelSize: pixelSize)
        else {
            return nil
        }
        appIcons.insert(image, for: key)
        return image
    }

    /// Rasterizes an SF Symbol with the requested point size, weight, palette color, and scale.
    func symbol(
        _ name: String,
        size: Double,
        weight: FontWeight,
        color: RGBA,
        scale: Double
    ) -> CGImage? {
        guard !name.isEmpty, size.isFinite, scale.isFinite, size > 0, scale > 0 else {
            return nil
        }
        let key = SymbolKey(name: name, size: size, weight: weight, color: color, scale: scale)
        if let cached = symbols.value(for: key) {
            return cached
        }
        guard let image = Self.rasterizeSymbol(
            name,
            size: size,
            weight: weight,
            color: color,
            scale: scale
        ) else {
            return nil
        }
        symbols.insert(image, for: key)
        return image
    }

    /// Empties both the app icon and symbol caches.
    func clear() {
        appIcons.removeAll()
        symbols.removeAll()
    }

    /// Visible for tests.
    var cachedAppIconCount: Int { appIcons.count }

    /// Visible for tests.
    var cachedSymbolCount: Int { symbols.count }

    // MARK: - Rasterization

    private static func rasterizeAppIcon(_ icon: NSImage, pixelSize: Int) -> CGImage? {
        var proposed = CGRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize))
        guard let cgImage = icon.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
            return nil
        }
        guard let context = makeContext(pixelSize: pixelSize) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize))
        context.draw(cgImage, in: rect)
        return context.makeImage()
    }

    private static func rasterizeSymbol(
        _ name: String,
        size: Double,
        weight: FontWeight,
        color: RGBA,
        scale: Double
    ) -> CGImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        let nsColor = NSColor(
            srgbRed: CGFloat(color.r),
            green: CGFloat(color.g),
            blue: CGFloat(color.b),
            alpha: CGFloat(color.a)
        )
        let palette = NSImage.SymbolConfiguration(paletteColors: [nsColor])
        let configuration = NSImage.SymbolConfiguration(
            pointSize: CGFloat(size),
            weight: nsWeight(weight)
        ).applying(palette)
        guard let configured = base.withSymbolConfiguration(configuration) else {
            return nil
        }

        let scaled = (size * scale).rounded(.up)
        guard scaled.isFinite, scaled <= Double(Int.max) else { return nil }
        let pixelSize = max(1, Int(scaled))
        guard let context = makeContext(pixelSize: pixelSize) else { return nil }
        let imageSize = configured.size
        guard imageSize.width > 0, imageSize.height > 0 else { return nil }

        // Aspect-fit the symbol inside the square pixel canvas.
        let side = CGFloat(pixelSize)
        let fit = min(side / imageSize.width, side / imageSize.height)
        let drawnSize = CGSize(width: imageSize.width * fit, height: imageSize.height * fit)
        let rect = CGRect(
            x: (side - drawnSize.width) / 2,
            y: (side - drawnSize.height) / 2,
            width: drawnSize.width,
            height: drawnSize.height
        )
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        configured.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private static func makeContext(pixelSize: Int) -> CGContext? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: pixelSize * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize)))
        return context
    }

    private static func nsWeight(_ weight: FontWeight) -> NSFont.Weight {
        switch weight {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}
