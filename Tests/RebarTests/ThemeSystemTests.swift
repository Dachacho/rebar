import Testing
@testable import Rebar

private func themePair(_ dark: String, _ light: String? = nil) -> ColorPair {
    ColorPair(dark: RGBA(hex: dark) ?? .clear, light: RGBA(hex: light ?? dark) ?? .clear)
}

@Test func themeResolverSystemIsDefault() throws {
    let resolved = ThemeResolver.resolve(Config())
    #expect(resolved.config.theme == "system")
    #expect(resolved.bar.blur)
    let tokens = resolved.theme.tokens
    #expect(tokens.barBg == themePair("#00000000"))
    #expect(tokens.barBorder == themePair("#00000000"))
    #expect(tokens.text == themePair("#ffffff", "#000000e0"))
    #expect(tokens.textMuted == themePair("#ffffffb3", "#000000a6"))
    #expect(tokens.textFaint == themePair("#ffffff80", "#00000073"))
    #expect(tokens.pillBgHover == themePair("#ffffff26", "#0000001a"))
}
