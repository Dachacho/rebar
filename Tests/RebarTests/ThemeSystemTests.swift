import Testing
@testable import Rebar

private func themePair(_ dark: String, _ light: String? = nil) -> ColorPair {
    ColorPair(dark: RGBA(hex: dark) ?? .clear, light: RGBA(hex: light ?? dark) ?? .clear)
}

@Test func themeResolverSystemKeepsMenuBarGeometry() throws {
    #expect(ThemeResolver.resolve(Config()).config.theme == "opencode")
    let resolved = ThemeResolver.resolve(Config(theme: "system"))
    #expect(resolved.bar.blur)
    #expect(resolved.bar.height == 24)
    #expect(resolved.pill.height == 20)
    #expect(resolved.bar.fontWeight == .regular)
    let tokens = resolved.theme.tokens
    #expect(tokens.barBg == themePair("#00000000"))
    #expect(tokens.barBorder == themePair("#00000000"))
    #expect(tokens.text == themePair("#ffffff", "#000000e6"))
    #expect(tokens.textMuted == themePair("#ffffffd9", "#000000bf"))
    #expect(tokens.textFaint == themePair("#ffffff99", "#00000099"))
    #expect(tokens.pillBgSelected == themePair("#ffffff2e", "#0000001c"))
}
