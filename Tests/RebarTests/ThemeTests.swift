import Foundation
import Testing
@testable import Rebar

// MARK: - Helpers

private func themePair(_ dark: String, _ light: String? = nil) -> ColorPair {
    ColorPair(dark: RGBA(hex: dark) ?? .clear, light: RGBA(hex: light ?? dark) ?? .clear)
}

private func themeRGBA(_ hex: String) -> RGBA {
    RGBA(hex: hex) ?? RGBA(r: -1, g: -1, b: -1, a: -1)
}

private func themeDecodeFailure(_ source: String, path: String? = nil) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source, path: path)
        return nil
    } catch {
        return error
    }
}

/// Immutable rich config built with memberwise initializers.
private func themeRichConfig() -> Config {
    let workspaces = WorkspacesConfig(
        show: .all, pinned: ["1", "2", "5"], appIcons: .none, maxIcons: 5,
        label: .none, click: .switch, scroll: true,
        common: CommonModuleConfig(
            hidden: false, icon: "square.grid.2x2", iconGlyph: "W", iconFont: "Nerd Font",
            iconColor: themePair("#0a0b0c", "#0d0e0f"), color: themePair("#111111"),
            background: themePair("#22222280"), font: "Menlo", fontSize: 12, paddingX: 3
        )
    )
    let frontApp = FrontAppConfig(
        icon: false, maxChars: 12, common: CommonModuleConfig(color: themePair("#333333"))
    )
    let nowPlaying = NowPlayingConfig(
        sources: ["music"], format: "{artist} – {title}", maxChars: 20, hideWhenPaused: false,
        common: CommonModuleConfig(icon: "music.note", iconGlyph: "♪")
    )
    let clock = ClockConfig(
        format: "a\"b\\c\n\t\u{1} %H:%M",
        common: CommonModuleConfig(icon: "calendar", color: themePair("#abcdef", "#123456"))
    )
    let cpu = CpuConfig(
        format: "CPU {value}%", interval: 2.5,
        common: CommonModuleConfig(icon: "cpu", iconColor: themePair("#ff0000"))
    )
    let ram = RamConfig(
        format: "RAM {value}%", interval: 10,
        common: CommonModuleConfig(background: themePair("#00ff0040"), paddingX: 2)
    )
    let battery = BatteryConfig(format: "{percent}%", lowThreshold: 15.5)
    let wifi = WifiConfig(show: .iconLabel, common: CommonModuleConfig(icon: "wifi"))
    let separator = SeparatorConfig(glyph: "│", common: CommonModuleConfig(fontSize: 14))
    let spacer = SpacerConfig(
        common: CommonModuleConfig(hidden: true, background: themePair("#101010"), paddingX: 6)
    )
    let modules = ModuleConfigs(
        workspaces: workspaces, frontApp: frontApp, nowPlaying: nowPlaying, clock: clock,
        cpu: cpu, ram: ram, battery: battery, wifi: wifi, separator: separator, spacer: spacer
    )
    let themes: [String: ThemeOverrides] = [
        "mine": ThemeOverrides(
            barBg: themePair("#00000000"), pillBg: themePair("#242424", "#fafafa"),
            accent: themePair("#3b5cf6"), accentText: themePair("#a2bcff", "#3b5cf6"),
            danger: themePair("#ee5396")
        ),
        "empty": ThemeOverrides(),
    ]
    return Config(
        theme: "mine",
        appearance: .dark,
        bar: BarConfig(
            height: 30.5, displays: .main, style: .none, padding: 0, gap: 2.5,
            notch: .ignore, font: "Menlo", fontSize: 12, fontWeight: .regular, iconSize: 11
        ),
        pill: PillConfig(height: 20, radius: 0, paddingX: 4, border: true),
        layout: LayoutConfig(
            left: [.module("clock"), .group(["cpu", "ram"])],
            center: [],
            right: [.module("spacer"), .module("separator")]
        ),
        modules: modules,
        themes: themes
    )
}

// MARK: - Theme resolution

@Test func themeResolverOpencodeTokensMatchSpec() throws {
    let config = Config(theme: "opencode")
    let resolved = ThemeResolver.resolve(config)
    #expect(resolved.config == config)
    #expect(resolved.theme.styleOverrides == nil)
    #expect(resolved.bar == BarConfig())
    #expect(resolved.pill == PillConfig())
    let tokens = resolved.theme.tokens
    #expect(tokens.barBg == themePair("#161616eb", "#ffffffeb"))
    #expect(tokens.barBorder == themePair("#ffffff1a", "#0000001a"))
    #expect(tokens.pillBg == themePair("#242424", "#fafafa"))
    #expect(tokens.pillBgSelected == themePair("#3a3a3a", "#eeeeee"))
    #expect(tokens.pillRim == themePair("#ffffff29", "#0000001f"))
    #expect(tokens.pillBorder == themePair("#ffffff1a", "#0000001a"))
    #expect(tokens.text == themePair("#fafafa", "#161616"))
    #expect(tokens.textMuted == themePair("#aeaeae", "#5c5c5c"))
    #expect(tokens.textFaint == themePair("#9a9a9a", "#666666"))
    #expect(tokens.accent == themePair("#4671b3", "#366dbe"))
    #expect(tokens.accentText == themePair("#8cb8ff", "#2558b8"))
    #expect(tokens.onAccent == themePair("#ffffff"))
    #expect(tokens.success == themePair("#8de8b8", "#1d6746"))
    #expect(tokens.warning == themePair("#fcbe54", "#7c4b02"))
    #expect(tokens.danger == themePair("#fc9382", "#7f1f29"))
    // Exact 8-bit alpha byte for the translucent border token.
    #expect(tokens.pillBorder.dark == themeRGBA("#ffffff1a"))
    #expect(tokens.pillBorder.light == themeRGBA("#0000001a"))
    #expect(config.resolve() == resolved)
}

@Test func themeResolverCarbonfoxMatchesPresetAndFoldsStyle() throws {
    let config = Config(theme: "carbonfox")
    let resolved = ThemeResolver.resolve(config)
    let tokens = resolved.theme.tokens
    #expect(tokens.barBg == themePair("#161616ee"))
    #expect(tokens.pillBg == themePair("#282828"))
    #expect(tokens.pillBgSelected == themePair("#3a3a3a"))
    #expect(tokens.pillBorder == themePair("#ffffff1a"))
    #expect(tokens.text == themePair("#f2f4f8"))
    #expect(tokens.textMuted == themePair("#a6a6a6"))
    #expect(tokens.textFaint == themePair("#949494"))
    #expect(tokens.accent == themePair("#78a9ff"))
    #expect(tokens.accentText == themePair("#78a9ff"))
    #expect(tokens.onAccent == themePair("#161616"))
    #expect(tokens.success == themePair("#25be6a"))
    #expect(tokens.warning == themePair("#f2cf76"))
    #expect(tokens.danger == themePair("#f2639f"))
    let expectedStyle = ThemeStyleOverrides(
        font: "JetBrainsMono Nerd Font", fontWeight: .bold, pillRadius: 5, barStyle: .solid,
        barHeight: 36, barPadding: 8, barGap: 4, fontSize: 13, iconSize: 13, pillHeight: 24, pillPaddingX: 8,
        emphasisWeight: .bold, forceDark: true
    )
    #expect(resolved.theme.styleOverrides == expectedStyle)
    #expect(resolved.theme.styleOverrides?.font == "JetBrainsMono Nerd Font")
    #expect(resolved.theme.styleOverrides?.fontWeight == .bold)
    #expect(resolved.theme.styleOverrides?.pillRadius == 5)
    #expect(resolved.theme.styleOverrides?.barStyle == .solid)
    #expect(resolved.config.theme == "carbonfox")
    #expect(resolved.config.bar.style == .solid)
    #expect(resolved.bar.style == .solid)
    #expect(resolved.bar.font == "JetBrainsMono Nerd Font")
    #expect(resolved.bar.fontWeight == .bold)
    #expect(resolved.bar.height == 36)
    #expect(resolved.bar.fontSize == 13)
    #expect(resolved.pill.radius == 5)
    #expect(resolved.pill.height == 24)
    #expect(resolved.pill.paddingX == 8)
    #expect(resolved.pill.border == false)
}

@Test func themeResolverCarbonfoxKeepsExplicitUserStyle() throws {
    let config = Config(
        theme: "carbonfox",
        bar: BarConfig(style: .none, font: "Menlo", fontWeight: .semibold),
        pill: PillConfig(radius: 9)
    )
    let resolved = ThemeResolver.resolve(config)
    #expect(resolved.bar.style == .none)
    #expect(resolved.bar.font == "Menlo")
    #expect(resolved.bar.fontWeight == .semibold)
    #expect(resolved.pill.radius == 9)
    #expect(resolved.theme.styleOverrides?.barStyle == .solid)
    #expect(resolved.theme.styleOverrides?.font == "JetBrainsMono Nerd Font")
    #expect(resolved.theme.styleOverrides?.fontWeight == .bold)
    #expect(resolved.theme.styleOverrides?.pillRadius == 5)

    let partial = Config(theme: "carbonfox", pill: PillConfig(radius: 9))
    let folded = ThemeResolver.resolve(partial)
    #expect(folded.bar.style == .solid)
    #expect(folded.bar.font == "JetBrainsMono Nerd Font")
    #expect(folded.bar.fontWeight == .bold)
    #expect(folded.pill.radius == 9)
}

@Test func themeResolverCustomThemeFallsBackToOpencode() throws {
    let config = Config(
        theme: "mine",
        themes: ["mine": ThemeOverrides(text: themePair("#111111"), accent: themePair("#ff0000", "#00ff00"))]
    )
    let resolved = ThemeResolver.resolve(config)
    let opencode = ThemeResolver.resolve(Config()).theme.tokens
    #expect(resolved.theme.styleOverrides == nil)
    #expect(resolved.bar == BarConfig())
    #expect(resolved.pill == PillConfig())
    #expect(resolved.theme.tokens.accent == themePair("#ff0000", "#00ff00"))
    #expect(resolved.theme.tokens.text == themePair("#111111"))
    #expect(resolved.theme.tokens.pillBg == opencode.pillBg)
    #expect(resolved.theme.tokens.textMuted == opencode.textMuted)
    #expect(resolved.theme.tokens.danger == opencode.danger)
}

@Test func themeResolverAppliesEveryOverrideKey() throws {
    let config = Config(
        theme: "full",
        themes: ["full": ThemeOverrides(
            barBg: themePair("#010101"), pillBg: themePair("#020202"), pillBgSelected: themePair("#030303"),
            pillBorder: themePair("#040404"), text: themePair("#050505"), textMuted: themePair("#060606"),
            textFaint: themePair("#070707"), accent: themePair("#080808"), accentText: themePair("#090909"),
            onAccent: themePair("#0a0a0a"), success: themePair("#0b0b0b"), warning: themePair("#0c0c0c"),
            danger: themePair("#0d0d0d")
        )]
    )
    let tokens = ThemeResolver.resolve(config).theme.tokens
    #expect(tokens.barBg == themePair("#010101"))
    #expect(tokens.pillBg == themePair("#020202"))
    #expect(tokens.pillBgSelected == themePair("#030303"))
    #expect(tokens.pillBorder == themePair("#040404"))
    #expect(tokens.text == themePair("#050505"))
    #expect(tokens.textMuted == themePair("#060606"))
    #expect(tokens.textFaint == themePair("#070707"))
    #expect(tokens.accent == themePair("#080808"))
    #expect(tokens.accentText == themePair("#090909"))
    #expect(tokens.onAccent == themePair("#0a0a0a"))
    #expect(tokens.success == themePair("#0b0b0b"))
    #expect(tokens.warning == themePair("#0c0c0c"))
    #expect(tokens.danger == themePair("#0d0d0d"))
}

@Test func themeResolverAppliesOverridesToSelectedBuiltinTheme() throws {
    let carbon = Config(
        theme: "carbonfox",
        themes: [
            "carbonfox": ThemeOverrides(accent: themePair("#123456")),
            "opencode": ThemeOverrides(accent: themePair("#654321")),
        ]
    )
    let resolved = ThemeResolver.resolve(carbon)
    #expect(resolved.theme.tokens.accent == themePair("#123456"))
    #expect(resolved.theme.tokens.pillBg == themePair("#282828"))
    #expect(resolved.bar.style == .solid)
    #expect(resolved.pill.radius == 5)

    let open = Config(theme: "opencode", themes: [
        "opencode": ThemeOverrides(danger: themePair("#abcdef")),
        "unused": ThemeOverrides(accent: themePair("#000000")),
    ])
    let openResolved = ThemeResolver.resolve(open)
    #expect(openResolved.theme.tokens.danger == themePair("#abcdef"))
    #expect(openResolved.theme.tokens.accent == themePair("#4671b3", "#366dbe"))
}

@Test func themeResolverUnknownThemeAndAppearanceResolution() throws {
    let config = Config(
        theme: "deleted",
        themes: ["mine": ThemeOverrides(accent: themePair("#112233", "#aabbcc"))]
    )
    let tokens = ThemeResolver.resolve(config).theme.tokens
    #expect(tokens == ThemeResolver.resolve(Config()).theme.tokens)
    let pair = try #require(config.themes["mine"]?.accent)
    #expect(pair.resolve(.dark) == themeRGBA("#112233"))
    #expect(pair.resolve(.light) == themeRGBA("#aabbcc"))
}

// MARK: - Theme loading + config loading/serialization

@Test func themeLoaderDecodesThemeTablesAndValidates() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    theme = "mine"
    [themes.mine]
    bar_bg = "#00000000"
    pill_bg = { dark = "#242424", light = "#fafafa" }
    accent = "#3b5cf6"
    """)
    #expect(config.theme == "mine")
    let overrides = try #require(config.themes["mine"])
    #expect(overrides.barBg == themePair("#00000000"))
    #expect(overrides.pillBg == themePair("#242424", "#fafafa"))
    #expect(overrides.accent == themePair("#3b5cf6"))
    #expect(overrides.text == nil)
    let emptyTheme = try ConfigLoader.decode("version = 1\ntheme = \"blank\"\n[themes.blank]\n")
    #expect(emptyTheme.themes["blank"] == ThemeOverrides())
    #expect(try ConfigLoader.decode("version = 1\ntheme = \"opencode\"\n").theme == "opencode")
    #expect(try ConfigLoader.decode("version = 1\ntheme = \"carbonfox\"\n").theme == "carbonfox")

    let unknown = try #require(themeDecodeFailure("version = 1\ntheme = \"missing\"\n"))
    #expect(unknown.kind == .validation)
    #expect(unknown.line == 2)
    #expect(unknown.column == 1)
    #expect(unknown.message.contains("missing"))
    let badColor = try #require(themeDecodeFailure("version = 1\n[themes.mine]\naccent = \"blue\"\n"))
    #expect(badColor.kind == .validation)
    #expect(badColor.line == 3)
    let notTable = try #require(themeDecodeFailure("version = 1\n[themes]\nmine = \"red\"\n"))
    #expect(notTable.kind == .validation)
    #expect(notTable.line == 3)
    let undeclared = try #require(themeDecodeFailure("version = 1\ntheme = \"other\"\n[themes.mine]\naccent = \"#ffffff\"\n"))
    #expect(undeclared.kind == .validation)
    #expect(undeclared.message.contains("other"))
}

@Test func configSerializerRoundTripsDefaultsAndRichConfig() throws {
    let defaultText = ConfigSerializer.toTOML(Config())
    #expect(try ConfigLoader.decode(defaultText) == Config())

    let config = themeRichConfig()
    let text = ConfigSerializer.toTOML(config)
    let decoded = try ConfigLoader.decode(text)
    #expect(decoded == config)
    #expect(ConfigSerializer.toTOML(decoded) == text)
    #expect(decoded.modules.frontApp.icon == false)
    #expect(decoded.modules.frontApp.common.icon == nil)
    #expect(decoded.modules.spacer.common.paddingX == 6)
    #expect(decoded.themes["empty"] == ThemeOverrides())
    // The serializer's output must also resolve like the original config.
    #expect(decoded.resolve() == config.resolve())
}

@Test func configSerializerRoundTripsFrontAppSymbolAndQuotedThemeNames() throws {
    let front = Config(
        modules: ModuleConfigs(frontApp: FrontAppConfig(
            icon: true, maxChars: 24, common: CommonModuleConfig(icon: "app.fill")
        ))
    )
    let frontDecoded = try ConfigLoader.decode(ConfigSerializer.toTOML(front))
    #expect(frontDecoded == front)
    #expect(frontDecoded.modules.frontApp.icon == true)
    #expect(frontDecoded.modules.frontApp.common.icon == "app.fill")

    let themed = Config(
        theme: "my.theme one",
        themes: ["my.theme one": ThemeOverrides(accent: themePair("#ff0000"))]
    )
    let themedDecoded = try ConfigLoader.decode(ConfigSerializer.toTOML(themed))
    #expect(themedDecoded == themed)
}

@Test func configLoaderLoadsFilesAndMapsErrors() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "rebar-config-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let missingPath = directory.appending(path: "missing.toml")
    #expect(try ConfigLoader.load(path: missingPath) == Config())

    let file = directory.appending(path: "config.toml")
    try "version = 1\n[bar]\nheight = 40\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(try ConfigLoader.load(path: file).bar.height == 40)

    try "version = 1\n[bar]\nheight = 0\n".write(to: file, atomically: true, encoding: .utf8)
    do {
        _ = try ConfigLoader.load(path: file)
        Issue.record("expected validation error")
    } catch {
        #expect(error.kind == .validation)
        #expect(error.path == file.path)
        #expect(error.line == 3)
        #expect(error.description.hasPrefix("\(file.path):3:"))
    }

    try Data([0xFF, 0xFE, 0x00]).write(to: file)
    do {
        _ = try ConfigLoader.load(path: file)
        Issue.record("expected syntax error")
    } catch {
        #expect(error.kind == .syntax)
        #expect(error.path == file.path)
        #expect(error.line == nil)
    }

    let subdirectory = directory.appending(path: "subdir")
    try FileManager.default.createDirectory(at: subdirectory, withIntermediateDirectories: false)
    do {
        _ = try ConfigLoader.load(path: subdirectory)
        Issue.record("expected io error")
    } catch {
        #expect(error.kind == .io)
        #expect(error.path == subdirectory.path)
    }
}

@Test func configSyntaxErrorsCarryLocationAndPath() throws {
    let error = try #require(themeDecodeFailure("version = 1\nbar = [1, 2\n", path: "config.toml"))
    #expect(error.kind == .syntax)
    #expect(error.line != nil)
    #expect(error.column != nil)
    #expect(error.path == "config.toml")
    #expect(error.description.hasPrefix("config.toml:"))
}

@Test func configErrorDescriptionFormatsLocation() {
    let located = ConfigError(kind: .validation, line: 3, column: 5, message: "bad value", path: "/tmp/config.toml")
    #expect(located.description == "/tmp/config.toml:3:5: bad value")
    let noPath = ConfigError(kind: .validation, line: 3, column: 5, message: "bad value")
    #expect(noPath.description == "3:5: bad value")
    let pathOnly = ConfigError(kind: .io, message: "cannot read", path: "/tmp/config.toml")
    #expect(pathOnly.description == "/tmp/config.toml: cannot read")
    let bare = ConfigError(kind: .io, message: "cannot read")
    #expect(bare.description == "cannot read")
}
