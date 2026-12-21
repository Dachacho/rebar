import Foundation

extension ThemeTokens {
    func pair(forToken token: String) -> ColorPair? {
        switch token {
        case "bar_bg": barBg
        case "bar_border": barBorder
        case "pill_bg": pillBg
        case "pill_bg_selected": pillBgSelected
        case "pill_rim": pillRim
        case "pill_border": pillBorder
        case "text": text
        case "text_muted": textMuted
        case "text_faint": textFaint
        case "accent": accent
        case "accent_text": accentText
        case "on_accent": onAccent
        case "success": success
        case "warning": warning
        case "danger": danger
        default: nil
        }
    }
}
