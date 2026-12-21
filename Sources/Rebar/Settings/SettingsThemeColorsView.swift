import AppKit
import Foundation

/// Colors: every colour of the current theme as a dark and a light swatch. A change writes an
/// override to `[themes.<theme>]`; Reset removes it and the theme's own colour returns.
@MainActor
final class SettingsColorsPage: SettingsPage {
    private weak var model: SettingsConfigModel?
    private var darkWells: [String: NSColorWell] = [:]
    private var lightWells: [String: NSColorWell] = [:]
    private var resets: [String: NSButton] = [:]

    private static let groups: [(String, [String])] = [
        ("Bar", ["bar_bg", "bar_border"]),
        ("Text", ["text", "text_muted", "text_faint"]),
        ("Pills", ["pill_bg", "pill_bg_selected", "pill_rim", "pill_border"]),
        ("Accent", ["accent", "accent_text", "on_accent"]),
        ("Status", ["success", "warning", "danger"]),
    ]

    init(model: SettingsConfigModel) {
        self.model = model
        super.init(model: model, title: "Colors")
        for (title, tokens) in Self.groups {
            let known = tokens.filter(SettingsSchema.themeTokenNames.contains)
            addSection(title, rows: known.map(row))
        }
        addCaption("Left swatch: dark mode. Right swatch: light mode. Changes apply to the current theme only.")
        binder.onRefresh { [weak self] in self?.reload() }
    }

    required init?(coder: NSCoder) { nil }

    private func row(_ token: String) -> NSView {
        let dark = well { [weak self] color in self?.changed(token, dark: color) }
        let light = well { [weak self] color in self?.changed(token, light: color) }
        let reset = binder.button("Reset") { [weak self] in self?.model?.resetThemeToken(token) }
        reset.controlSize = .small
        darkWells[token] = dark
        lightWells[token] = light
        resets[token] = reset
        return SettingsRow(Self.title(token), control: SettingsControlGroup([reset, dark, light]))
    }

    private func well(_ handler: @escaping (NSColor) -> Void) -> NSColorWell {
        let well = NSColorWell(style: .minimal)
        SettingsControlSize.fix(well, width: 44, height: 24)
        let target = ColorClosureTarget(handler)
        binder.retain(target)
        well.target = target
        well.action = #selector(ColorClosureTarget.fire(_:))
        return well
    }

    private func changed(_ token: String, dark: NSColor? = nil, light: NSColor? = nil) {
        guard let model, let current = model.themePair(for: token) else { return }
        let next = ColorPair(
            dark: dark.map(SettingsColor.rgba) ?? current.dark,
            light: light.map(SettingsColor.rgba) ?? current.light
        )
        model.setThemeToken(token, pair: next)
    }

    private func reload() {
        guard let model else { return }
        for token in SettingsSchema.themeTokenNames {
            guard let pair = model.themePair(for: token) else { continue }
            if let well = darkWells[token], !well.isActive { well.color = SettingsColor.nsColor(from: pair.dark) }
            if let well = lightWells[token], !well.isActive { well.color = SettingsColor.nsColor(from: pair.light) }
            let overridden = model.rawValueText(for: ["themes", model.config.theme, token]) != nil
            resets[token]?.isHidden = !overridden
        }
        relayout()
    }

    static func title(_ token: String) -> String {
        switch token {
        case "bar_bg": "Background"
        case "bar_border": "Bottom line"
        case "pill_bg": "Pill"
        case "pill_bg_selected": "Active workspace"
        case "pill_rim": "Active workspace rim"
        case "pill_border": "Pill border"
        case "text": "Text"
        case "text_muted": "Secondary text"
        case "text_faint": "Faint text"
        case "accent": "Accent"
        case "accent_text": "Accent text"
        case "on_accent": "Text on accent"
        case "success": "Good"
        case "warning": "Warning"
        case "danger": "Critical"
        default: token.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
