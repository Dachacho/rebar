import AppKit
import Foundation

/// Settings window tokens (SPEC §14.9, decision 57): spaceman's settings grammar
/// (`spaceman:docs/design-system.md`) with OpenCode v2 neutrals. Every size in a settings
/// view comes from here; a new number is a new token with a name.
enum SettingsMetrics {
    /// Text rail: page title, section labels and row text start this far into the card's column.
    static let rowPx: CGFloat = 16
    static let sectionGap: CGFloat = 24
    static let labelGap: CGFloat = 8
    static let headerH: CGFloat = 52
    static let rowH: CGFloat = 48
    static let rowHDescribed: CGFloat = 60
    static let rowHCompact: CGFloat = 28
    static let sidebarW: CGFloat = 220
    static let contentMax: CGFloat = 720
    static let panelInset: CGFloat = 8
    static let icon: CGFloat = 16
    static let iconLead: CGFloat = 28
    static let dot: CGFloat = 8
    static let controlGap: CGFloat = 8
    static let numberFieldW: CGFloat = 52
    static let textFieldW: CGFloat = 220
    static let popupW: CGFloat = 180

    static let windowSize = NSSize(width: 860, height: 580)
    static let windowMin = NSSize(width: 860, height: 580)

    enum Radius {
        static let sm: CGFloat = 4   // sidebar item
        static let md: CGFloat = 6   // buttons
        static let lg: CGFloat = 8   // cards, content panel
    }
}

/// OpenCode v2 neutrals as dynamic colours, so every view follows the window's appearance.
@MainActor
enum SettingsPalette {
    static let ground = dynamic(dark: 0x0b0b0b, light: 0xf2f2f2)      // bg-deep, behind the panel
    static let panel = dynamic(dark: 0x161616, light: 0xffffff)       // bg-base
    static let card = dynamic(dark: 0x1d1d1d, light: 0xfafafa)        // between bg-base and layer-01
    static let text = dynamic(dark: 0xfafafa, light: 0x161616)
    static let muted = dynamic(dark: 0xaeaeae, light: 0x5c5c5c)
    static let faint = dynamic(dark: 0x808080, light: 0x808080)
    static let ring = dynamic(dark: 0xffffff, light: 0x000000, darkAlpha: 0.10, lightAlpha: 0.10)
    static let separator = dynamic(dark: 0xffffff, light: 0x000000, darkAlpha: 0.07, lightAlpha: 0.07)
    static let selected = dynamic(dark: 0xffffff, light: 0x000000, darkAlpha: 0.08, lightAlpha: 0.06)
    static let highlight = dynamic(dark: 0xffffff, light: 0xffffff, darkAlpha: 0.06, lightAlpha: 0)
    static let success = dynamic(dark: 0x46c97f, light: 0x04a341)
    static let warning = dynamic(dark: 0xf0b429, light: 0xc27c08)
    static let danger = dynamic(dark: 0xeb5a46, light: 0xd0121c)
    static let dangerWash = dynamic(dark: 0xeb5a46, light: 0xd0121c, darkAlpha: 0.12, lightAlpha: 0.08)

    private static func dynamic(
        dark: Int, light: Int, darkAlpha: CGFloat = 1, lightAlpha: CGFloat = 1
    ) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return rgb(isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        }
    }

    private static func rgb(_ hex: Int, alpha: CGFloat) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: alpha
        )
    }
}

/// Type by role: three sizes (14, 13, 12) plus 11 for meta, one regular weight (decision 33).
/// Hierarchy comes from size and colour, never two styles of the same size side by side.
@MainActor
enum SettingsType {
    static let title = NSFont.systemFont(ofSize: 14)
    static let sectionLabel = NSFont.systemFont(ofSize: 13)
    static let row = NSFont.systemFont(ofSize: 13)
    static let description = NSFont.systemFont(ofSize: 12)
    static let meta = NSFont.systemFont(ofSize: 11)
    static let tabular = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)

    static func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        return label
    }
}
