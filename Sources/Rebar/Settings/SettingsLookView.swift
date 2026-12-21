import AppKit
import Foundation

/// Draws two small bar preview chips (dark and light) for the current theme.
@MainActor
final class ThemePreviewChipView: NSView {
    var tokens: ThemeTokens?

    override var intrinsicContentSize: NSSize {
        NSSize(width: 440, height: 64)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let tokens else { return }
        let chipWidth = (bounds.width - 12) / 2
        let chipHeight: CGFloat = 38
        let y = (bounds.height - chipHeight) / 2
        drawChip(tokens: tokens, appearance: .dark, frame: NSRect(x: 0, y: y, width: chipWidth, height: chipHeight), label: "Dark")
        drawChip(tokens: tokens, appearance: .light, frame: NSRect(x: chipWidth + 12, y: y, width: chipWidth, height: chipHeight), label: "Light")
    }

    private func drawChip(tokens: ThemeTokens, appearance: ColorAppearance, frame: NSRect, label: String) {
        let barBg = SettingsColor.nsColor(from: tokens.barBg.resolve(appearance))
        let border = SettingsColor.nsColor(from: tokens.barBorder.resolve(appearance))
        let text = SettingsColor.nsColor(from: tokens.text.resolve(appearance))
        let accent = SettingsColor.nsColor(from: tokens.accentText.resolve(appearance))
        let selected = SettingsColor.nsColor(from: tokens.pillBgSelected.resolve(appearance))

        let path = NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6)
        barBg.setFill()
        path.fill()
        if border.alphaComponent > 0.01 {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        // Active capsule sample and text sample.
        let capsule = NSRect(x: frame.minX + 8, y: frame.midY - 8, width: 26, height: 16)
        selected.setFill()
        NSBezierPath(roundedRect: capsule, xRadius: 5, yRadius: 5).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: accent,
        ]
        ("1" as NSString).draw(at: NSPoint(x: capsule.minX + 8, y: capsule.minY + 2), withAttributes: attrs)
        let textAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: text,
        ]
        ("Aa" as NSString).draw(at: NSPoint(x: capsule.maxX + 8, y: frame.midY - 7), withAttributes: textAttrs)
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        (label as NSString).draw(at: NSPoint(x: frame.minX + 2, y: frame.maxY + 2), withAttributes: labelAttrs)
    }
}

@MainActor
final class SettingsLookView: SettingsSectionView {
    private weak var model: SettingsConfigModel?
    private let form: SettingsFormBuilder
    private let themePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let preview = ThemePreviewChipView()
    private var targets: [AnyObject] = []
    private var displayedThemes: [String] = []

    init(model: SettingsConfigModel) {
        self.model = model
        self.form = SettingsFormBuilder(model: model)
        super.init(frame: .zero)

        addTitle("Look")
        buildThemeRow()
        addFullWidth(preview)

        let keys = SettingsSchema.keys.filter { key in
            if key.path == ["appearance"] { return true }
            if key.path == ["theme"] { return false }
            return key.tablePath == ["bar"] || key.tablePath == ["pill"]
        }
        for key in keys {
            guard let row = form.makeRow(for: key) else { continue }
            addFullWidth(row)
        }
        refreshFromModel()
        finishLayout()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func buildThemeRow() {
        themePopup.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let label = NSTextField(labelWithString: "Theme")
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let row = NSStackView(views: [label, themePopup])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        let target = ClosureTarget { [weak self] in
            guard let self, let title = self.themePopup.selectedItem?.title else { return }
            self.model?.setString(["theme"], value: title)
        }
        targets.append(target)
        themePopup.target = target
        themePopup.action = #selector(ClosureTarget.fire)
        addFullWidth(row)
    }

    override func refreshFromModel() {
        guard let model else { return }
        var names = ["system", "opencode", "carbonfox"]
        for name in model.config.themes.keys.sorted() where !names.contains(name) {
            names.append(name)
        }
        if names != displayedThemes {
            displayedThemes = names
            themePopup.removeAllItems()
            themePopup.addItems(withTitles: names)
        }
        if let index = names.firstIndex(of: model.config.theme), themePopup.indexOfSelectedItem != index {
            themePopup.selectItem(at: index)
        }
        preview.tokens = model.resolved.theme.tokens
        preview.needsDisplay = true
        form.refresh()
    }
}
