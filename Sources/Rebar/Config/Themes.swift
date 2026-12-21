import Foundation

// MARK: - Theme decoding ([themes.<name>])

extension ConfigDecoder {
    func decodeThemes(_ table: TOMLTable, fallback: TOMLPosition) throws(ConfigError) -> [String: ThemeOverrides] {
        var themes: [String: ThemeOverrides] = [:]
        for name in table.entries.keys.sorted() {
            guard let value = table.entries[name] else { continue }
            guard !name.isEmpty else { throw fail("theme name must not be empty", keyPosition(table, name, fallback: fallback)) }
            let sub = try tableValue(value, "themes.\(name)")
            try rejectUnknown(sub, allowed: ConfigSchema.themeKeys, context: "themes.\(name)", fallback: value.position)
            var overrides = ThemeOverrides()
            for key in ConfigSchema.themeTokenKeys where !key.legacy {
                guard let entry = sub.entries[key.name] else { continue }
                overrides.setColor(try colorPair(entry, key.name), forToken: key.name)
            }
            if let legacy = sub.entries["pill_bg_hover"] {
                let pair = try colorPair(legacy, "pill_bg_hover")
                if overrides.pillBgSelected == nil { overrides.pillBgSelected = pair }
            }
            themes[name] = overrides
        }
        return themes
    }

    func themeColor(_ table: TOMLTable, _ key: String) throws(ConfigError) -> ColorPair? {
        guard let value = table.entries[key] else { return nil }
        return try colorPair(value, key)
    }
}

extension ThemeOverrides {
    func color(forToken name: String) -> ColorPair? {
        switch name {
        case "bar_bg": return barBg
        case "bar_border": return barBorder
        case "pill_bg": return pillBg
        case "pill_bg_selected", "pill_bg_hover": return pillBgSelected
        case "pill_rim": return pillRim
        case "pill_border": return pillBorder
        case "text": return text
        case "text_muted": return textMuted
        case "text_faint": return textFaint
        case "accent": return accent
        case "accent_text": return accentText
        case "on_accent": return onAccent
        case "success": return success
        case "warning": return warning
        case "danger": return danger
        default: return nil
        }
    }

    mutating func setColor(_ pair: ColorPair, forToken name: String) {
        switch name {
        case "bar_bg": barBg = pair
        case "bar_border": barBorder = pair
        case "pill_bg": pillBg = pair
        case "pill_bg_selected": pillBgSelected = pair
        case "pill_rim": pillRim = pair
        case "pill_border": pillBorder = pair
        case "text": text = pair
        case "text_muted": textMuted = pair
        case "text_faint": textFaint = pair
        case "accent": accent = pair
        case "accent_text": accentText = pair
        case "on_accent": onAccent = pair
        case "success": success = pair
        case "warning": warning = pair
        case "danger": danger = pair
        default: break
        }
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

    /// macOS menu bar look: system blur (`bar.blur`) with no tint, near-full label ink like
    /// Apple's own status items, monochrome lit selection.
    static let system = ThemeTokens(
        barBg: pair("#00000000"),
        barBorder: pair("#00000000"),
        pillBg: pair("#ffffff1a", "#0000000f"),
        pillBgSelected: pair("#ffffff2e", "#0000001c"),
        pillRim: pair("#ffffff1f", "#00000014"),
        pillBorder: pair("#ffffff24", "#0000001f"),
        text: pair("#ffffff", "#000000e6"),
        textMuted: pair("#ffffffd9", "#000000bf"),
        textFaint: pair("#ffffff99", "#00000099"),
        // Apple blue, deepened so white 13 pt text on it clears 4.5:1 (today in the calendar).
        accent: pair("#0a6ee8"),
        accentText: pair("#ffffff", "#000000e6"),
        onAccent: pair("#ffffff"),
        success: pair("#30d158", "#1f7a34"),
        warning: pair("#ffb340", "#a34700"),
        // Apple red lifted/deepened so small text clears 4.5:1 on the blur and error capsule.
        danger: pair("#ff8a82", "#c4000f")
    )

    /// The native look keeps menu bar geometry: 24 pt bar, 20 pt capsule.
    static let systemStyle = ThemeStyleOverrides(
        barHeight: 24,
        barPadding: 12,
        iconSize: 15,
        pillHeight: 20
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
            if bar.height == defaultBar.height, let value = style.barHeight { bar.height = value }
            if bar.padding == defaultBar.padding, let value = style.barPadding { bar.padding = value }
            if bar.iconSize == defaultBar.iconSize, let value = style.iconSize { bar.iconSize = value }
            if pill.height == defaultPill.height, let value = style.pillHeight { pill.height = value }
        }
        // Boxes need air around their text; an unset padding would glue the fill to the glyphs.
        if bar.style == .pills {
            if pill.paddingX == PillConfig().paddingX { pill.paddingX = 8 }
            if bar.gap == BarConfig().gap { bar.gap = 8 }
        }
        return ResolvedConfig(config: config, bar: bar, pill: pill, theme: theme)
    }
}
