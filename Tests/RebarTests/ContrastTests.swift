import Foundation
import Testing
@testable import Rebar

// WCAG 2.x contrast for every built-in theme (SPEC §7, decision 31): each text role must
// stay >= 4.5:1 on its real surface, composited over worst-case wallpaper, in both modes.

private func linear(_ c: Double) -> Double {
    c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055).pow24
}

private extension Double {
    var pow24: Double { exp(2.4 * log(self)) }
}

private func luminance(_ c: RGBA) -> Double {
    0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
}

private func over(_ top: RGBA, _ bottom: RGBA) -> RGBA {
    let a = top.a
    return RGBA(r: top.r * a + bottom.r * (1 - a), g: top.g * a + bottom.g * (1 - a), b: top.b * a + bottom.b * (1 - a))
}

private func ratio(_ ink: RGBA, on ground: RGBA) -> Double {
    let fg = luminance(over(ink, ground)), bg = luminance(ground)
    return (max(fg, bg) + 0.05) / (min(fg, bg) + 0.05)
}

private func gray(_ v: Double) -> RGBA { RGBA(r: v, g: v, b: v) }

/// Wallpaper extremes a translucent bar can sit on. The clear `system` bar sits on the
/// blur, modelled by the snapshot's stand-in tint.
private func grounds(theme: String, _ appearance: ColorAppearance) -> [RGBA] {
    if theme == "system" { return [appearance == .dark ? gray(0.15) : gray(0.94)] }
    return appearance == .dark ? [gray(1), gray(0.15)] : [gray(0), gray(0.94)]
}

@Test(arguments: ["opencode", "system"])
func builtinThemeTextMeetsContrast(theme: String) {
    let resolved = ThemeResolver.resolve(Config(theme: theme))
    let t = resolved.theme.tokens
    for mode in [ColorAppearance.dark, .light] {
        let today = ratio(t.onAccent.resolve(mode), on: t.accent.resolve(mode))
        #expect(today >= 4.5, "\(theme) \(mode) on_accent: \(today)")
        for wallpaper in grounds(theme: theme, mode) {
            let bar = over(t.barBg.resolve(mode), wallpaper)
            let selected = over(t.pillBgSelected.resolve(mode), bar)
            let capsule = over(t.pillBg.resolve(mode), bar)
            let checks: [(String, ColorPair, RGBA)] = [
                ("text", t.text, bar), ("text_muted", t.textMuted, bar), ("text_faint", t.textFaint, bar),
                ("warning", t.warning, bar), ("danger", t.danger, bar),
                ("accent_text on selected", t.accentText, selected),
                ("danger on error capsule", t.danger, capsule),
            ]
            for (role, ink, ground) in checks {
                let value = ratio(ink.resolve(mode), on: ground)
                #expect(value >= 4.5, "\(theme) \(mode) \(role): \(value)")
            }
        }
    }
}
