import Foundation

// MARK: - Color

/// 8-bit sRGB color with alpha, parsed from `#RRGGBB` or `#RRGGBBAA`.
struct RGBA: Equatable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init?(hex raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") {
            text.removeFirst()
        }
        guard text.count == 6 || text.count == 8, let value = UInt32(text, radix: 16) else {
            return nil
        }
        if text.count == 6 {
            self.init(
                r: Double((value >> 16) & 0xFF) / 255.0,
                g: Double((value >> 8) & 0xFF) / 255.0,
                b: Double(value & 0xFF) / 255.0,
                a: 1
            )
        } else {
            self.init(
                r: Double((value >> 24) & 0xFF) / 255.0,
                g: Double((value >> 16) & 0xFF) / 255.0,
                b: Double((value >> 8) & 0xFF) / 255.0,
                a: Double(value & 0xFF) / 255.0
            )
        }
    }

    static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
    static let white = RGBA(r: 1, g: 1, b: 1, a: 1)
    static let black = RGBA(r: 0, g: 0, b: 0, a: 1)
}

enum ColorAppearance: String, Sendable, Equatable {
    case dark
    case light
}

/// A color that may differ between dark and light appearance.
struct ColorPair: Sendable, Equatable, Hashable {
    var dark: RGBA
    var light: RGBA

    init(dark: RGBA, light: RGBA) {
        self.dark = dark
        self.light = light
    }

    init(both: RGBA) {
        self.dark = both
        self.light = both
    }

    func resolve(_ appearance: ColorAppearance) -> RGBA {
        appearance == .dark ? dark : light
    }
}

// MARK: - Fonts

enum FontWeight: String, Sendable, Equatable, Hashable, CaseIterable {
    case regular
    case medium
    case semibold
    case bold
}

/// A font request. `name` "system" (or "") is the menu bar font, "SF Mono" the system monospaced font.
struct ResolvedFont: Sendable, Equatable, Hashable {
    var name: String
    var size: Double
    var weight: FontWeight
}

// MARK: - Theme tokens

/// The 13 theme roles from SPEC §7.
struct ThemeTokens: Sendable, Equatable {
    var barBg: ColorPair
    /// Hairline along the bar's bottom edge (`style = "solid"`); clear hides it.
    var barBorder: ColorPair
    var pillBg: ColorPair
    /// Active workspace capsule fill (alias `pill_bg_hover` in config).
    var pillBgSelected: ColorPair
    /// Hairline ring on the active capsule (Anomaly's top-lit rim); clear hides it.
    var pillRim: ColorPair
    var pillBorder: ColorPair
    var text: ColorPair
    var textMuted: ColorPair
    var textFaint: ColorPair
    var accent: ColorPair
    var accentText: ColorPair
    var onAccent: ColorPair
    var success: ColorPair
    var warning: ColorPair
    var danger: ColorPair
}

/// Every key is optional; missing keys fall back to `system`.
struct ThemeOverrides: Sendable, Equatable {
    var barBg: ColorPair?
    var barBorder: ColorPair?
    var pillBg: ColorPair?
    var pillBgSelected: ColorPair?
    var pillRim: ColorPair?
    var pillBorder: ColorPair?
    var text: ColorPair?
    var textMuted: ColorPair?
    var textFaint: ColorPair?
    var accent: ColorPair?
    var accentText: ColorPair?
    var onAccent: ColorPair?
    var success: ColorPair?
    var warning: ColorPair?
    var danger: ColorPair?
}

/// Built-in presets may also override `[bar]` / `[pill]` defaults (e.g. carbonfox).
struct ThemeStyleOverrides: Sendable, Equatable {
    var font: String?
    var fontWeight: FontWeight?
    var pillRadius: Double?
    var barStyle: BarStyle?
    var barHeight: Double?
    var barPadding: Double?
    var barGap: Double?
    var fontSize: Double?
    var iconSize: Double?
    var pillHeight: Double?
    var pillPaddingX: Double?
    /// Weight of the front app name; `nil` uses the bar weight.
    var emphasisWeight: FontWeight?
    /// Always render dark (an always-dark flavour, like Anomaly's HUDs).
    var forceDark: Bool = false
}

struct ResolvedTheme: Sendable, Equatable {
    var tokens: ThemeTokens
    var styleOverrides: ThemeStyleOverrides?
}

/// Config after theme presets have been folded into `[bar]` / `[pill]`.
struct ResolvedConfig: Sendable, Equatable {
    var config: Config
    var bar: BarConfig
    var pill: PillConfig
    var theme: ResolvedTheme
}

extension Config {
    /// Resolves theme tokens and preset style overrides. Implemented in `Config/Themes.swift`.
    func resolve() -> ResolvedConfig {
        ThemeResolver.resolve(self)
    }
}
