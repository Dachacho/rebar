import Foundation

// MARK: - Theme decoding ([themes.<name>])

extension ConfigDecoder {
    static let themeKeys: Set<String> = [
        "bar_bg", "bar_border", "pill_bg", "pill_bg_selected", "pill_bg_hover", "pill_rim", "pill_border", "text", "text_muted", "text_faint",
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
            let legacySelected = try themeColor(sub, "pill_bg_hover")
            overrides.pillBgSelected = try themeColor(sub, "pill_bg_selected") ?? legacySelected
            overrides.pillRim = try themeColor(sub, "pill_rim")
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

    /// Default (SPEC §7, decision 31): OpenCode v2 neutrals with Anomaly's calmer layer
    /// (`anomaly-rune-ui`): steel-blue accent, status inks, layer-03 selection with a lit rim.
    static let opencode = ThemeTokens(
        barBg: pair("#161616eb", "#ffffffeb"),
        barBorder: pair("#ffffff1a", "#0000001a"),
        pillBg: pair("#242424", "#fafafa"),
        pillBgSelected: pair("#3a3a3a", "#eeeeee"),
        pillRim: pair("#ffffff29", "#0000001f"),
        pillBorder: pair("#ffffff1a", "#0000001a"),
        text: pair("#fafafa", "#161616"),
        textMuted: pair("#aeaeae", "#5c5c5c"),
        // Rune's faint is #808080; raised so 13 pt text clears 4.5:1 on every bar surface.
        textFaint: pair("#9a9a9a", "#666666"),
        accent: pair("#4671b3", "#366dbe"),
        accentText: pair("#8cb8ff", "#2558b8"),
        onAccent: pair("#ffffff"),
        success: pair("#8de8b8", "#1d6746"),
        warning: pair("#fcbe54", "#7c4b02"),
        danger: pair("#fc9382", "#7f1f29")
    )

    /// macOS menu bar look: system blur (`bar.blur`) with no tint, AppKit label opacities.
    static let system = ThemeTokens(
        barBg: pair("#00000000"),
        barBorder: pair("#00000000"),
        pillBg: pair("#ffffff1a", "#0000000f"),
        pillBgSelected: pair("#ffffff26", "#0000001a"),
        pillRim: pair("#00000000"),
        pillBorder: pair("#ffffff1f", "#0000001f"),
        text: pair("#ffffff", "#000000e0"),
        textMuted: pair("#ffffffb3", "#000000a6"),
        textFaint: pair("#ffffff8c", "#0000008c"),
        accent: pair("#0a84ff", "#007aff"),
        accentText: pair("#ffffff", "#000000e0"),
        onAccent: pair("#ffffff"),
        success: pair("#30d158", "#248a3d"),
        warning: pair("#ff9f0a", "#c93400"),
        // Apple red lifted/deepened so small text clears 4.5:1 on the blur and error capsule.
        danger: pair("#ff8a82", "#c4000f")
    )

    /// Old SketchyBar look; an always-dark flavour (`forceDark`), like Anomaly's HUDs.
    static let carbonfox = ThemeTokens(
        barBg: pair("#161616ee"),
        barBorder: pair("#ffffff1a"),
        pillBg: pair("#282828"),
        pillBgSelected: pair("#3a3a3a"),
        pillRim: pair("#ffffff1f"),
        pillBorder: pair("#ffffff1a"),
        text: pair("#f2f4f8"),
        textMuted: pair("#a6a6a6"),
        textFaint: pair("#949494"),
        accent: pair("#78a9ff"),
        accentText: pair("#78a9ff"),
        onAccent: pair("#161616"),
        success: pair("#25be6a"),
        warning: pair("#f2cf76"),
        danger: pair("#f2639f")
    )

    /// The native look keeps menu bar geometry: 22 pt bar, 18 pt capsule, regular weight.
    static let systemStyle = ThemeStyleOverrides(
        fontWeight: .regular,
        barHeight: 22,
        barPadding: 12,
        iconSize: 14,
        pillHeight: 18
    )

    /// Keeps the old SketchyBar sizes (36 pt bar, 13 pt bold Nerd Font).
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
        pillPaddingX: 8,
        emphasisWeight: .bold,
        forceDark: true
    )

    static func apply(_ overrides: ThemeOverrides?, to base: ThemeTokens) -> ThemeTokens {
        guard let overrides else { return base }
        var tokens = base
        if let v = overrides.barBg { tokens.barBg = v }
        if let v = overrides.barBorder { tokens.barBorder = v }
        if let v = overrides.pillBg { tokens.pillBg = v }
        if let v = overrides.pillBgSelected { tokens.pillBgSelected = v }
        if let v = overrides.pillRim { tokens.pillRim = v }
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
        let base: ThemeTokens
        let styleOverrides: ThemeStyleOverrides?
        switch config.theme {
        case "carbonfox": (base, styleOverrides) = (ThemePalette.carbonfox, ThemePalette.carbonfoxStyle)
        case "system": (base, styleOverrides) = (ThemePalette.system, ThemePalette.systemStyle)
        default: (base, styleOverrides) = (ThemePalette.opencode, nil)
        }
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
