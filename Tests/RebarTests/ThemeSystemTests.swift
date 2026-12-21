import Testing
@testable import Rebar

private func themePair(_ dark: String, _ light: String? = nil) -> ColorPair {
    ColorPair(dark: RGBA(hex: dark) ?? .clear, light: RGBA(hex: light ?? dark) ?? .clear)
}

@Test func themeResolverSystemKeepsMenuBarGeometry() throws {
    #expect(ThemeResolver.resolve(Config()).config.theme == "opencode")
    let resolved = ThemeResolver.resolve(Config(theme: "system"))
    #expect(resolved.bar.blur)
    #expect(resolved.bar.height == 22)
    #expect(resolved.pill.height == 18)
    #expect(resolved.bar.fontWeight == .regular)
    #expect(resolved.theme.styleOverrides?.emphasisWeight == nil)
    let tokens = resolved.theme.tokens
    #expect(tokens.barBg == themePair("#00000000"))
    #expect(tokens.barBorder == themePair("#00000000"))
    #expect(tokens.text == themePair("#ffffff", "#000000e0"))
    #expect(tokens.textMuted == themePair("#ffffffb3", "#000000a6"))
    #expect(tokens.textFaint == themePair("#ffffff8c", "#0000008c"))
    #expect(tokens.pillBgSelected == themePair("#ffffff26", "#0000001a"))
}
