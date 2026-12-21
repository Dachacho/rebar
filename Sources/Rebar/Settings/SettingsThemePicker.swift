import AppKit

/// Theme choice as pictures: one tile per theme, each a small desktop with that theme's real
/// tokens on its bar. Sits in a card as a single tall row.
@MainActor
final class SettingsThemePicker: NSView {
    private static let columns = 2
    private static let tileHeight: CGFloat = 116
    private static let gap: CGFloat = 12

    private var tiles: [SettingsThemeTile] = []
    private let onPick: (String) -> Void

    override var isFlipped: Bool { true }

    init(onPick: @escaping (String) -> Void) {
        self.onPick = onPick
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: Self.height(count: Self.columns)))
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Theme")
    }

    required init?(coder: NSCoder) { nil }

    /// Rebuilds the tiles for `names`; returns true when the row's height changed.
    func update(names: [String], config: Config, title: (String) -> String) -> Bool {
        if tiles.map(\.name) != names {
            tiles.forEach { $0.removeFromSuperview() }
            tiles = names.map { name in
                let tile = SettingsThemeTile(name: name, title: title(name))
                tile.target = self
                tile.action = #selector(pick(_:))
                addSubview(tile)
                return tile
            }
            needsLayout = true
        }
        for tile in tiles {
            var themed = config
            themed.theme = tile.name
            tile.update(resolved: themed.resolve(), selected: tile.name == config.theme)
        }
        let height = Self.height(count: names.count)
        guard frame.height != height else { return false }
        frame.size.height = height
        return true
    }

    @objc private func pick(_ sender: SettingsThemeTile) { onPick(sender.name) }

    override func layout() {
        super.layout()
        let px = SettingsMetrics.rowPx
        let columns = CGFloat(Self.columns)
        let width = ((bounds.width - 2 * px - Self.gap * (columns - 1)) / columns).rounded(.down)
        for (index, tile) in tiles.enumerated() {
            tile.frame = NSRect(
                x: px + CGFloat(index % Self.columns) * (width + Self.gap),
                y: px + CGFloat(index / Self.columns) * (Self.tileHeight + Self.gap),
                width: width, height: Self.tileHeight
            )
        }
    }

    private static func height(count: Int) -> CGFloat {
        let rows = CGFloat(max(1, (count + columns - 1) / columns))
        return 2 * SettingsMetrics.rowPx + rows * tileHeight + (rows - 1) * gap
    }
}

/// One theme: preview, name, and an accent ring when it is the current one.
@MainActor
final class SettingsThemeTile: NSControl {
    let name: String
    private let title: String
    private var resolved: ResolvedConfig?
    private var isSelected = false

    private static let labelHeight: CGFloat = 24

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isEnabled }
    override var focusRingMaskBounds: NSRect { previewRect }

    init(name: String, title: String) {
        self.name = name
        self.title = title
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { nil }

    func update(resolved: ResolvedConfig, selected: Bool) {
        guard self.resolved != resolved || isSelected != selected else { return }
        self.resolved = resolved
        isSelected = selected
        setAccessibilityValue(selected ? 1 : 0)
        needsDisplay = true
    }

    // MARK: - Input

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        sendAction(action, to: target)
    }

    override func mouseDown(with event: NSEvent) {}

    override func keyDown(with event: NSEvent) {
        guard event.charactersIgnoringModifiers == " " else { return super.keyDown(with: event) }
        sendAction(action, to: target)
    }

    override func accessibilityPerformPress() -> Bool { sendAction(action, to: target) }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: previewRect, xRadius: SettingsMetrics.Radius.md, yRadius: SettingsMetrics.Radius.md).fill()
    }

    // MARK: - Drawing

    private var previewRect: NSRect {
        NSRect(x: 2, y: 2, width: bounds.width - 4, height: bounds.height - Self.labelHeight - 4)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let resolved else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rect = previewRect
        let shape = NSBezierPath(roundedRect: rect, xRadius: SettingsMetrics.Radius.md, yRadius: SettingsMetrics.Radius.md)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        drawDesktop(in: rect, dark: dark)
        drawBar(resolved, in: rect, appearance: dark ? .dark : .light)
        NSGraphicsContext.restoreGraphicsState()

        let accent = SettingsColor.nsColor(from: resolved.theme.tokens.accent.resolve(dark ? .dark : .light))
        (isSelected ? accent : SettingsPalette.ring).setStroke()
        let ring = NSBezierPath(
            roundedRect: rect.insetBy(dx: isSelected ? -1 : 0.5, dy: isSelected ? -1 : 0.5),
            xRadius: SettingsMetrics.Radius.md, yRadius: SettingsMetrics.Radius.md
        )
        ring.lineWidth = isSelected ? 2 : 1
        ring.stroke()

        let label = NSAttributedString(string: title, attributes: [
            .font: SettingsType.row, .foregroundColor: isSelected ? SettingsPalette.text : SettingsPalette.muted,
        ])
        label.draw(at: NSPoint(x: 2, y: bounds.height - 18))
    }

    private func drawDesktop(in rect: NSRect, dark: Bool) {
        let colors = dark
            ? [NSColor(srgbRed: 0.20, green: 0.24, blue: 0.33, alpha: 1), NSColor(srgbRed: 0.09, green: 0.10, blue: 0.14, alpha: 1)]
            : [NSColor(srgbRed: 0.74, green: 0.81, blue: 0.91, alpha: 1), NSColor(srgbRed: 0.90, green: 0.90, blue: 0.93, alpha: 1)]
        NSGradient(colors: colors)?.draw(in: rect, angle: 90)
        // Two tiled windows, so the bar is judged where it lives.
        let top = rect.minY + 36
        let width = (rect.width - 24) / 2
        for index in 0..<2 {
            let window = NSRect(x: rect.minX + 8 + CGFloat(index) * (width + 8), y: top, width: width, height: rect.height)
            (dark ? NSColor(white: 0.09, alpha: 0.85) : NSColor(white: 1, alpha: 0.85)).setFill()
            NSBezierPath(roundedRect: window, xRadius: 5, yRadius: 5).fill()
        }
    }

    private func drawBar(_ resolved: ResolvedConfig, in rect: NSRect, appearance: ColorAppearance) {
        let tokens = resolved.theme.tokens
        func color(_ pair: ColorPair) -> NSColor { SettingsColor.nsColor(from: pair.resolve(appearance)) }
        let bar = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: resolved.bar.height)
        if resolved.bar.style == .solid {
            if resolved.bar.blur { // stand-in for the system material
                NSColor(white: appearance == .dark ? 0.18 : 0.95, alpha: 0.75).setFill()
                bar.fill()
            }
            color(tokens.barBg).setFill()
            NSBezierPath(rect: bar).fill()
            color(tokens.barBorder).setFill()
            NSBezierPath(rect: NSRect(x: bar.minX, y: bar.maxY - 0.5, width: bar.width, height: 0.5)).fill()
        }

        func text(_ string: String, _ pair: ColorPair) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: color(pair),
            ])
        }
        func draw(_ string: NSAttributedString, x: CGFloat) {
            string.draw(at: NSPoint(x: x, y: bar.midY - string.size().height / 2))
        }
        var x = bar.minX + 10
        for (label, active) in [("1", false), ("2", true), ("3", false)] {
            let string = text(label, active ? tokens.accentText : tokens.textFaint)
            let width = string.size().width
            if active {
                let height = resolved.pill.height - 3
                let capsule = NSRect(x: x, y: bar.midY - height / 2, width: width + 14, height: height)
                let path = NSBezierPath(roundedRect: capsule, xRadius: 5, yRadius: 5)
                color(tokens.pillBgSelected).setFill()
                path.fill()
                color(tokens.pillRim).setStroke()
                path.lineWidth = 0.5
                path.stroke()
                draw(string, x: x + 7)
                x += width + 14 + 10
            } else {
                draw(string, x: x)
                x += width + 10
            }
        }
        var right = bar.maxX - 10
        for (string, gap) in [(text("9:41", tokens.text), 4.0), (text("Tue", tokens.textMuted), 12), (text("8%", tokens.text), 4), (text("CPU", tokens.textFaint), 0)] {
            right -= string.size().width
            draw(string, x: right)
            right -= gap
        }
    }
}
