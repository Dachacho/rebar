import Foundation

// MARK: - Theme decoding ([themes.<name>])

extension ConfigDecoder {
    static let themeKeys: Set<String> = [
        "bar_bg", "bar_border", "pill_bg", "pill_bg_hover", "pill_border", "text", "text_muted", "text_faint",
        "accent", "accent_text", "on_accent", "success", "warning", "danger",
    ]

    func decodeThemes(_ table: TOMLTable, fallback: TOMLPosition) throws(ConfigError) -> [String: ThemeOverrides] {
        var themes: [String: ThemeOverrides] = [:]
        for name in table.entries.keys.sorted() {
            guard let value = table.entries[name] else { continue }
            guard !name.isEmpty else { throw fail("theme name must not be empty", keyPosition(table, name, fallback: fallback)) }
            let sub = try tableValue(value, "themes.\(name)")
            try rejectUnknown(sub, allowed: Self.themeKeys, context: "themes.\(name)", fallback: value.position)
            var overrides = ThemeOverrides()
            overrides.barBg = try themeColor(sub, "bar_bg")
            overrides.barBorder = try themeColor(sub, "bar_border")
            overrides.pillBg = try themeColor(sub, "pill_bg")
            overrides.pillBgHover = try themeColor(sub, "pill_bg_hover")
            overrides.pillBorder = try themeColor(sub, "pill_border")
            overrides.text = try themeColor(sub, "text")
            overrides.textMuted = try themeColor(sub, "text_muted")
            overrides.textFaint = try themeColor(sub, "text_faint")
            overrides.accent = try themeColor(sub, "accent")
            overrides.accentText = try themeColor(sub, "accent_text")
            overrides.onAccent = try themeColor(sub, "on_accent")
            overrides.success = try themeColor(sub, "success")
            overrides.warning = try themeColor(sub, "warning")
            overrides.danger = try themeColor(sub, "danger")
            themes[name] = overrides
        }
        return themes
    }

    func themeColor(_ table: TOMLTable, _ key: String) throws(ConfigError) -> ColorPair? {
        guard let value = table.entries[key] else { return nil }
        return try colorPair(value, key)
    }
}

// MARK: - Built-in theme tokens (SPEC §7)

private enum ThemePalette {
    static func rgba(_ hex: String) -> RGBA {
        RGBA(hex: hex) ?? .clear
    }

    static func pair(_ dark: String, _ light: String? = nil) -> ColorPair {
        ColorPair(dark: rgba(dark), light: rgba(light ?? dark))
    }

    /// Default: macOS menu bar look. Label colors follow AppKit's label/secondary/tertiary
    /// opacities; the bar itself is the system blur (`bar.blur`), so `bar_bg` is clear.
    static let system = ThemeTokens(
        barBg: pair("#00000000"),
        barBorder: pair("#00000000"),
        pillBg: pair("#ffffff1a", "#0000000f"),
        pillBgHover: pair("#ffffff26", "#0000001a"),
        pillBorder: pair("#ffffff1f", "#0000001f"),
        text: pair("#ffffff", "#000000e0"),
        textMuted: pair("#ffffffb3", "#000000a6"),
        textFaint: pair("#ffffff80", "#00000073"),
        accent: pair("#0a84ff", "#007aff"),
        accentText: pair("#ffffff", "#000000e0"),
        onAccent: pair("#ffffff"),
        success: pair("#30d158", "#248a3d"),
        warning: pair("#ff9f0a", "#c93400"),
        danger: pair("#ff453a", "#d70015")
    )

    /// Tokens copied verbatim from `anomalyco/rune` -> `themes/opencode/assets/theme.json` (SPEC §7).
    static let opencode = ThemeTokens(
        barBg: pair("#161616eb", "#ffffffeb"),
        barBorder: pair("#ffffff1a", "#0000001a"),
        pillBg: pair("#242424", "#fafafa"),
        pillBgHover: pair("#2e2e2e", "#f2f2f2"),
        pillBorder: pair("#ffffff1a", "#0000001a"),
        text: pair("#fafafa", "#161616"),
        textMuted: pair("#aeaeae", "#5c5c5c"),
        // Rune uses #808080 in both modes; nudged so small text stays >= 4.5:1 (SPEC §7).
        textFaint: pair("#8a8a8a", "#707070"),
        accent: pair("#3b5cf6"),
        accentText: pair("#a2bcff", "#3b5cf6"),
        onAccent: pair("#fafafa", "#ffffff"),
        success: pair("#6bd586", "#198b43"),
        warning: pair("#f2cf76", "#cb9f34"),
        danger: pair("#f17471", "#b82d35")
    )

    /// Preset kept from the old SketchyBar look (SPEC §7 carbonfox).
    static let carbonfox = ThemeTokens(
        barBg: pair("#161616ee"),
        barBorder: pair("#ffffff1a"),
        pillBg: pair("#282828"),
        pillBgHover: pair("#282828"),
        pillBorder: pair("#ffffff1a"),
        text: pair("#f2f4f8"),
        textMuted: pair("#484848"),
        textFaint: pair("#808080"),
        accent: pair("#78a9ff"),
        accentText: pair("#78a9ff"),
        onAccent: pair("#161616"),
        success: pair("#25be6a"),
        warning: pair("#f2cf76"),
        danger: pair("#ee5396")
    )

    /// Keeps the old SketchyBar sizes (36 pt bar, 13 pt text) instead of the thin default.
    static let carbonfoxStyle = ThemeStyleOverrides(
        font: "JetBrainsMono Nerd Font",
        fontWeight: .bold,
        pillRadius: 5,
        barStyle: .solid,
        barHeight: 36,
        barPadding: 8,
        barGap: 4,
        fontSize: 13,
        iconSize: 13,
        pillHeight: 24,
        pillPaddingX: 8
    )

    static func apply(_ overrides: ThemeOverrides?, to base: ThemeTokens) -> ThemeTokens {
        guard let overrides else { return base }
        var tokens = base
        if let v = overrides.barBg { tokens.barBg = v }
        if let v = overrides.barBorder { tokens.barBorder = v }
        if let v = overrides.pillBg { tokens.pillBg = v }
        if let v = overrides.pillBgHover { tokens.pillBgHover = v }
        if let v = overrides.pillBorder { tokens.pillBorder = v }
        if let v = overrides.text { tokens.text = v }
        if let v = overrides.textMuted { tokens.textMuted = v }
        if let v = overrides.textFaint { tokens.textFaint = v }
        if let v = overrides.accent { tokens.accent = v }
        if let v = overrides.accentText { tokens.accentText = v }
        if let v = overrides.onAccent { tokens.onAccent = v }
        if let v = overrides.success { tokens.success = v }
        if let v = overrides.warning { tokens.warning = v }
        if let v = overrides.danger { tokens.danger = v }
        return tokens
    }
}

// MARK: - Resolver

enum ThemeResolver {
    /// Picks the base preset, applies `[themes.<name>]` overrides, then folds preset style
    /// overrides into `bar`/`pill` only where the user's value still equals the built-in default.
    static func resolve(_ config: Config) -> ResolvedConfig {
        let isCarbonfox = config.theme == "carbonfox"
        let base: ThemeTokens
        switch config.theme {
        case "carbonfox": base = ThemePalette.carbonfox
        case "opencode": base = ThemePalette.opencode
        default: base = ThemePalette.system
        }
        let styleOverrides: ThemeStyleOverrides? = isCarbonfox ? ThemePalette.carbonfoxStyle : nil
        let tokens = ThemePalette.apply(config.themes[config.theme], to: base)
        let theme = ResolvedTheme(tokens: tokens, styleOverrides: styleOverrides)

        var bar = config.bar
        var pill = config.pill
        if let style = styleOverrides {
            let defaultBar = BarConfig()
            let defaultPill = PillConfig()
            if bar.style == defaultBar.style, let value = style.barStyle { bar.style = value }
            if bar.font == defaultBar.font, let value = style.font { bar.font = value }
            if bar.fontWeight == defaultBar.fontWeight, let value = style.fontWeight { bar.fontWeight = value }
            if pill.radius == defaultPill.radius, let value = style.pillRadius { pill.radius = value }
            if bar.height == defaultBar.height, let value = style.barHeight { bar.height = value }
            if bar.padding == defaultBar.padding, let value = style.barPadding { bar.padding = value }
            if bar.gap == defaultBar.gap, let value = style.barGap { bar.gap = value }
            if bar.fontSize == defaultBar.fontSize, let value = style.fontSize { bar.fontSize = value }
            if bar.iconSize == defaultBar.iconSize, let value = style.iconSize { bar.iconSize = value }
            if pill.height == defaultPill.height, let value = style.pillHeight { pill.height = value }
            if pill.paddingX == defaultPill.paddingX, let value = style.pillPaddingX { pill.paddingX = value }
        }
        return ResolvedConfig(config: config, bar: bar, pill: pill, theme: theme)
    }
}
