import AppKit
import CoreGraphics
import CoreText
import Testing
@testable import Rebar

@MainActor
@Suite struct RenderCacheTests {
    // MARK: - Helpers

    private func font(
        _ name: String = "SF Mono",
        size: Double = 13,
        weight: FontWeight = .medium
    ) -> ResolvedFont {
        ResolvedFont(name: name, size: size, weight: weight)
    }

    private func nsWeight(_ weight: FontWeight) -> NSFont.Weight {
        switch weight {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }

    /// Reference width measured directly with the system monospaced font.
    private func monospacedWidth(_ text: String, size: Double, weight: FontWeight) -> Double {
        let nsFont = NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: nsWeight(weight))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): nsFont as CTFont,
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    private func makeBitmapContext(width: Int, height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context
    }

    private func nonzeroAlphaPixels(in context: CGContext) -> Int {
        guard let data = context.data else { return 0 }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let width = context.width
        let height = context.height
        let rowBytes = context.bytesPerRow
        var count = 0
        for y in 0..<height {
            let row = bytes + y * rowBytes
            for x in 0..<width where row[x * 4 + 3] > 0 {
                count += 1
            }
        }
        return count
    }

    // MARK: - TextRenderer

    @Test func textWidthGrowsWithTextLength() {
        let renderer = TextRenderer()
        let sampleFont = font()
        let short = renderer.width("A", font: sampleFont)
        let long = renderer.width("AAAAAAAAAA", font: sampleFont)
        #expect(short > 0)
        #expect(long > short)
    }

    @Test func emptyTextHasZeroWidth() {
        let renderer = TextRenderer()
        #expect(renderer.width("", font: font()) == 0)
    }

    @Test func textDrawsIntoBitmapContext() throws {
        let renderer = TextRenderer()
        let context = try #require(makeBitmapContext(width: 160, height: 36))
        renderer.draw(
            "Hello, rebar",
            font: font(),
            color: RGBA(r: 1, g: 1, b: 1, a: 1),
            x: 4,
            centerY: 18,
            in: context
        )
        let image = try #require(context.makeImage())
        #expect(image.width == 160)
        #expect(image.height == 36)
        #expect(nonzeroAlphaPixels(in: context) > 0)
    }

    @Test func drawingEmptyTextIsANoop() throws {
        let renderer = TextRenderer()
        let context = try #require(makeBitmapContext(width: 40, height: 24))
        renderer.draw("", font: font(), color: .white, x: 4, centerY: 12, in: context)
        #expect(nonzeroAlphaPixels(in: context) == 0)
    }

    @Test func sfMonoUsesMonospacedSystemFont() {
        let renderer = TextRenderer()
        let sample = "iiiiiiWWWWWW"
        let size = 13.0
        let weight = FontWeight.medium
        let expected = monospacedWidth(sample, size: size, weight: weight)
        let sfMonoWidth = renderer.width(sample, font: font("SF Mono", size: size, weight: weight))

        #expect(abs(sfMonoWidth - expected) < 0.001)
        // "" now means the proportional system font, like "system".
        #expect(abs(renderer.width(sample, font: font("", size: size, weight: weight)) - expected) > 0.1)
        #expect(abs(renderer.width(sample, font: font("sf mono", size: size, weight: weight)) - expected) < 0.001)
        #expect(abs(renderer.width(sample, font: font("NoSuchFont-rebar", size: size, weight: weight)) - expected) < 0.001)

        // Monospaced advances are equal for narrow and wide glyphs; a Helvetica fallback is not.
        let monoNarrow = renderer.width("iiiiii", font: font("SF Mono", size: size, weight: weight))
        let monoWide = renderer.width("WWWWWW", font: font("SF Mono", size: size, weight: weight))
        #expect(abs(monoNarrow - monoWide) < 0.001)

        let helvetica = font("Helvetica", size: size, weight: .regular)
        let helveticaNarrow = renderer.width("iiiiii", font: helvetica)
        let helveticaWide = renderer.width("WWWWWW", font: helvetica)
        #expect(abs(helveticaNarrow - helveticaWide) > 0.5)
    }

    // MARK: - IconCache

    @Test func appIconRasterizesOwnProcessIcon() throws {
        let cache = IconCache()
        let app = NSRunningApplication.current
        let pid = app.processIdentifier
        let image = cache.appIcon(pid: pid, pixelSize: 32)

        if app.icon != nil {
            let icon = try #require(image)
            #expect(icon.width == 32)
            #expect(icon.height == 32)
            #expect(cache.cachedAppIconCount == 1)

            // A second request hits the cache.
            let again = try #require(cache.appIcon(pid: pid, pixelSize: 32))
            #expect(again.width == 32)
            #expect(cache.cachedAppIconCount == 1)
        } else {
            #expect(image == nil)
        }

        #expect(cache.appIcon(pid: pid, pixelSize: 0) == nil)
        #expect(cache.appIcon(pid: -1, pixelSize: 16) == nil)
    }

    @Test func appIconCacheEvictsOldestBeyondCapacity() throws {
        let app = NSRunningApplication.current
        guard app.icon != nil else { return }
        let cache = IconCache(capacity: 2)
        let pid = app.processIdentifier

        _ = cache.appIcon(pid: pid, pixelSize: 16)
        _ = cache.appIcon(pid: pid, pixelSize: 17)
        #expect(cache.cachedAppIconCount == 2)
        _ = cache.appIcon(pid: pid, pixelSize: 18)
        #expect(cache.cachedAppIconCount == 2)

        let reloaded = try #require(cache.appIcon(pid: pid, pixelSize: 16))
        #expect(reloaded.width == 16)
        #expect(cache.cachedAppIconCount == 2)
    }

    @Test func symbolRasterizesAndRejectsUnknownName() throws {
        let cache = IconCache()
        let image = try #require(
            cache.symbol("wifi", size: 13, weight: .medium, color: .white, scale: 2)
        )
        #expect(image.width == 26)
        #expect(image.height == 26)
        #expect(cache.cachedSymbolCount == 1)

        _ = cache.symbol("wifi", size: 13, weight: .medium, color: .white, scale: 2)
        #expect(cache.cachedSymbolCount == 1)

        #expect(
            cache.symbol("rebar.symbol.does.not.exist", size: 13, weight: .medium, color: .white, scale: 2) == nil
        )
        #expect(cache.symbol("wifi", size: 0, weight: .medium, color: .white, scale: 2) == nil)
    }

    @Test func clearEmptiesBothCaches() throws {
        let cache = IconCache()
        #expect(cache.symbol("wifi", size: 13, weight: .regular, color: .white, scale: 1) != nil)
        #expect(cache.cachedSymbolCount == 1)

        let app = NSRunningApplication.current
        if app.icon != nil {
            _ = cache.appIcon(pid: app.processIdentifier, pixelSize: 16)
            #expect(cache.cachedAppIconCount == 1)
        }

        cache.clear()
        #expect(cache.cachedAppIconCount == 0)
        #expect(cache.cachedSymbolCount == 0)

        // Rendering still works after clearing.
        #expect(cache.symbol("wifi", size: 13, weight: .regular, color: .white, scale: 1) != nil)
        #expect(cache.cachedSymbolCount == 1)
    }
}
