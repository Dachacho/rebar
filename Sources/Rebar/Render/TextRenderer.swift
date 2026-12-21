import AppKit
import CoreGraphics
import CoreText

/// Small bounded LRU cache used by the text and icon render caches.
/// Keys are moved to the most-recently-used end on access; the oldest entry is evicted first.
struct RenderLRUCache<Key: Hashable, Value> {
    private let capacity: Int
    private var storage: [Key: Value] = [:]
    private var order: [Key] = [] // oldest first, most recently used last

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    var count: Int { storage.count }

    mutating func value(for key: Key) -> Value? {
        guard let value = storage[key] else { return nil }
        touch(key)
        return value
    }

    mutating func insert(_ value: Value, for key: Key) {
        if storage[key] != nil {
            storage[key] = value
            touch(key)
            return
        }
        while storage.count >= capacity, let oldest = order.first {
            order.removeFirst()
            storage.removeValue(forKey: oldest)
        }
        storage[key] = value
        order.append(key)
    }

    mutating func removeAll() {
        storage.removeAll(keepingCapacity: false)
        order.removeAll(keepingCapacity: false)
    }

    private mutating func touch(_ key: Key) {
        if order.last == key { return }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
        order.append(key)
    }
}

/// CoreText text measurement and drawing with cached fonts, lines, and typographic width.
/// Keeps only `CTFont` and `CTLine` references; no `NSImage` or other rasterized text.
@MainActor
final class TextRenderer {
    private struct LineKey: Hashable {
        var text: String
        var font: ResolvedFont
        var color: RGBA
    }

    private struct WidthKey: Hashable {
        var text: String
        var font: ResolvedFont
    }

    private static let lineCapacity = 512
    private static let measurementColor = RGBA.black

    private var fonts: [ResolvedFont: CTFont] = [:]
    private var lines = RenderLRUCache<LineKey, CTLine>(capacity: TextRenderer.lineCapacity)
    private var widths = RenderLRUCache<WidthKey, Double>(capacity: TextRenderer.lineCapacity)

    init() {}

    /// Typographic width of `text`, in points. Cached independently of colored `CTLine`s.
    func width(_ text: String, font: ResolvedFont) -> Double {
        guard !text.isEmpty else { return 0 }
        let key = WidthKey(text: text, font: font)
        if let cached = widths.value(for: key) {
            return cached
        }
        let line = makeLine(for: LineKey(text: text, font: font, color: Self.measurementColor))
        let measured = CTLineGetTypographicBounds(line, nil, nil, nil)
        widths.insert(measured, for: key)
        return measured
    }

    /// Draws `text` optically centered on `centerY` (cap height, so digits line up with
    /// icons), aligned to the display's physical pixel grid so 1× displays stay crisp.
    func draw(
        _ text: String,
        font: ResolvedFont,
        color: RGBA,
        x: Double,
        centerY: Double,
        scale: Double = 2,
        in context: CGContext
    ) {
        guard !text.isEmpty else { return }
        let ctFont = ctFont(for: font)
        let line = cachedLine(for: text, font: font, color: color)
        let s = CGFloat(max(scale, 1))
        // Optical centering: capitals and digits sit centered, not the full line box.
        let rawBaseline = CGFloat(centerY) - CTFontGetCapHeight(ctFont) / 2
        let alignedX = (CGFloat(x) * s).rounded() / s
        let alignedY = (rawBaseline * s).rounded() / s
        context.saveGState()
        context.setAllowsFontSubpixelPositioning(scale > 1)
        context.setShouldSubpixelPositionFonts(scale > 1)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: alignedX, y: alignedY)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    // MARK: - Text lines

    private func cachedLine(for text: String, font: ResolvedFont, color: RGBA) -> CTLine {
        let key = LineKey(text: text, font: font, color: color)
        if let existing = lines.value(for: key) {
            return existing
        }
        let line = makeLine(for: key)
        lines.insert(line, for: key)
        return line
    }

    private func makeLine(for key: LineKey) -> CTLine {
        let ctFont = ctFont(for: key.font)
        let cgColor = CGColor(
            srgbRed: CGFloat(key.color.r),
            green: CGFloat(key.color.g),
            blue: CGFloat(key.color.b),
            alpha: CGFloat(key.color.a)
        )
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor,
        ]
        let attributed = NSAttributedString(string: key.text, attributes: attributes)
        return CTLineCreateWithAttributedString(attributed as CFAttributedString)
    }

    // MARK: - Fonts

    private func ctFont(for font: ResolvedFont) -> CTFont {
        if let cached = fonts[font] {
            return cached
        }
        let resolved = Self.resolveFont(font)
        fonts[font] = resolved
        return resolved
    }

    /// `"system"`/`"SF Pro"`/`""` use the menu bar's system font with tabular digits;
    /// `"SF Mono"` and unresolvable names use the system monospaced font.
    /// Named fonts keep their face, with bold symbolic traits for semibold/bold when available.
    private static func resolveFont(_ font: ResolvedFont) -> CTFont {
        let size = CGFloat(font.size)
        let name = font.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let usesSystem = name.isEmpty || ["system", "sf pro"].contains(name.lowercased())
        let usesSystemMono = name.caseInsensitiveCompare("SF Mono") == .orderedSame
        if !usesSystem, !usesSystemMono, let named = NSFont(name: name, size: size) {
            let weighted = weightedNamedFont(named, size: size, weight: font.weight) ?? named
            return weighted as CTFont
        }
        let weight: NSFont.Weight
        switch font.weight {
        case .regular: weight = .regular
        case .medium: weight = .medium
        case .semibold: weight = .semibold
        case .bold: weight = .bold
        }
        if usesSystem { return NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) as CTFont }
        return NSFont.monospacedSystemFont(ofSize: size, weight: weight) as CTFont
    }

    /// Picks the family's face closest to `weight` (so `medium` works for installed fonts)
    /// and turns on tabular digits, so live numbers never jitter in any font.
    private static func weightedNamedFont(
        _ named: NSFont,
        size: CGFloat,
        weight: FontWeight
    ) -> NSFont? {
        let target: Int
        switch weight {
        case .regular: target = 5
        case .medium: target = 6
        case .semibold: target = 8
        case .bold: target = 9
        }
        let family = named.familyName ?? named.fontName
        let face = NSFontManager.shared.font(withFamily: family, traits: [], weight: target, size: size) ?? named
        let tabular = face.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: tabular, size: size) ?? face
    }
}
