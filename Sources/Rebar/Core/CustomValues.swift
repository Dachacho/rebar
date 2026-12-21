import Foundation

// MARK: - Custom module values (`rebar set`, SPEC §14.7)

enum CustomColorToken: String, Sendable, Equatable, CaseIterable {
    case text
    case muted
    case faint
    case accent
    case warning
    case danger

    func colorPair(_ tokens: ThemeTokens) -> ColorPair {
        switch self {
        case .text: tokens.text
        case .muted: tokens.textMuted
        case .faint: tokens.textFaint
        case .accent: tokens.accent
        case .warning: tokens.warning
        case .danger: tokens.danger
        }
    }
}

/// Named theme role or `#RRGGBB` / `#RRGGBBAA` from `rebar set color=`.
enum CustomColor: Sendable, Equatable {
    case token(CustomColorToken)
    case hex(String)

    static let expected = "text, muted, faint, accent, warning, danger, or #RRGGBB[AA]"

    init?(raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let token = CustomColorToken(rawValue: trimmed) {
            self = .token(token)
            return
        }
        let digits = trimmed.dropFirst()
        let validHex = trimmed.hasPrefix("#")
            && (trimmed.count == 7 || trimmed.count == 9)
            && digits.allSatisfy { $0.isHexDigit }
            && RGBA(hex: trimmed) != nil
        guard validHex else { return nil }
        self = .hex(trimmed)
    }

    var rawValue: String {
        switch self {
        case .token(let token): token.rawValue
        case .hex(let raw): raw
        }
    }

    func resolve(_ tokens: ThemeTokens) -> ColorPair {
        switch self {
        case .token(let token): token.colorPair(tokens)
        case .hex(let raw): ColorPair(both: RGBA(hex: raw) ?? .clear)
        }
    }
}

struct CustomModuleValue: Sendable, Equatable {
    var text: String?
    var icon: String?
    var color: CustomColor?
    var hidden: Bool = false
}

/// Distinguishes "not mentioned" from "cleared" (`color=`) in a `set` request.
enum ColorPatch: Sendable, Equatable {
    case set(CustomColor)
    case clear
}

/// Field updates from one `set` request; `nil` means the field was omitted and keeps its value.
struct CustomValuePatch: Sendable, Equatable {
    var text: String?
    var icon: String?
    var color: ColorPatch?
    var hidden: Bool?

    func apply(to value: CustomModuleValue) -> CustomModuleValue {
        var next = value
        if let text { next.text = text }
        if let icon { next.icon = icon }
        if let color {
            switch color {
            case .set(let parsed): next.color = parsed
            case .clear: next.color = nil
            }
        }
        if let hidden { next.hidden = hidden }
        return next
    }
}
