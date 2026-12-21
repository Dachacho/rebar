import Foundation

/// Serializes a `Config` back to TOML that `ConfigLoader.decode` accepts and round-trips to an equal value.
enum ConfigSerializer {
    static func toTOML(_ config: Config) -> String {
        var lines: [String] = []
        lines.append("version = 1")
        lines.append("theme = \(Emitter.string(config.theme))")
        lines.append("appearance = \(Emitter.string(config.appearance.rawValue))")
        lines.append("")
        lines.append("[bar]")
        lines.append(contentsOf: barFields(config.bar))
        lines.append("")
        lines.append("[pill]")
        lines.append(contentsOf: pillFields(config.pill))
        lines.append("")
        lines.append("[layout]")
        lines.append("left = \(Emitter.slots(config.layout.left))")
        lines.append("center = \(Emitter.slots(config.layout.center))")
        lines.append("right = \(Emitter.slots(config.layout.right))")
        appendModules(config.modules, to: &lines)
        appendThemes(config.themes, to: &lines)
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Sections

    private static func barFields(_ bar: BarConfig) -> [String] {
        [
            "height = \(Emitter.number(bar.height))",
            "displays = \(Emitter.string(bar.displays.rawValue))",
            "style = \(Emitter.string(bar.style.rawValue))",
            "padding = \(Emitter.number(bar.padding))",
            "gap = \(Emitter.number(bar.gap))",
            "notch = \(Emitter.string(bar.notch.rawValue))",
            "font = \(Emitter.string(bar.font))",
            "font_size = \(Emitter.number(bar.fontSize))",
            "font_weight = \(Emitter.string(bar.fontWeight.rawValue))",
            "icon_size = \(Emitter.number(bar.iconSize))",
            "blur = \(Emitter.bool(bar.blur))",
        ]
    }

    private static func pillFields(_ pill: PillConfig) -> [String] {
        [
            "height = \(Emitter.number(pill.height))",
            "radius = \(Emitter.number(pill.radius))",
            "padding_x = \(Emitter.number(pill.paddingX))",
            "border = \(Emitter.bool(pill.border))",
        ]
    }

    // MARK: Modules

    private static func appendModules(_ m: ModuleConfigs, to lines: inout [String]) {
        appendModule(
            "workspaces",
            fields: [
                "show = \(Emitter.string(m.workspaces.show.rawValue))",
                "pinned = \(Emitter.stringArray(m.workspaces.pinned))",
                "app_icons = \(Emitter.string(m.workspaces.appIcons.rawValue))",
                "max_icons = \(Emitter.int(m.workspaces.maxIcons))",
                "label = \(Emitter.string(m.workspaces.label.rawValue))",
                "click = \(Emitter.string(m.workspaces.click.rawValue))",
                "scroll = \(Emitter.bool(m.workspaces.scroll))",
            ] + commonFields(m.workspaces.common),
            to: &lines
        )

        // `front_app` uses `icon` as a boolean toggle; a string `icon` is the common SF Symbol key.
        var frontFields: [String] = []
        if m.frontApp.common.icon == nil {
            frontFields.append("icon = \(Emitter.bool(m.frontApp.icon))")
            frontFields.append(contentsOf: commonFields(m.frontApp.common, skipIcon: true))
        } else {
            frontFields.append(contentsOf: commonFields(m.frontApp.common))
        }
        frontFields.append("max_chars = \(Emitter.int(m.frontApp.maxChars))")
        appendModule("front_app", fields: frontFields, to: &lines)

        appendModule(
            "now_playing",
            fields: [
                "sources = \(Emitter.stringArray(m.nowPlaying.sources))",
                "format = \(Emitter.string(m.nowPlaying.format))",
                "max_chars = \(Emitter.int(m.nowPlaying.maxChars))",
                "hide_when_paused = \(Emitter.bool(m.nowPlaying.hideWhenPaused))",
            ] + commonFields(m.nowPlaying.common),
            to: &lines
        )
        appendModule(
            "clock",
            fields: ["format = \(Emitter.string(m.clock.format))", "date = \(Emitter.string(m.clock.date))"] + commonFields(m.clock.common),
            to: &lines
        )
        appendModule(
            "cpu",
            fields: [
                "format = \(Emitter.string(m.cpu.format))",
                "interval = \(Emitter.number(m.cpu.interval))",
            ] + commonFields(m.cpu.common),
            to: &lines
        )
        appendModule(
            "ram",
            fields: [
                "format = \(Emitter.string(m.ram.format))",
                "interval = \(Emitter.number(m.ram.interval))",
            ] + commonFields(m.ram.common),
            to: &lines
        )
        appendModule(
            "battery",
            fields: [
                "format = \(Emitter.string(m.battery.format))",
                "low_threshold = \(Emitter.number(m.battery.lowThreshold))",
            ] + commonFields(m.battery.common),
            to: &lines
        )
        appendModule(
            "wifi",
            fields: ["show = \(Emitter.string(m.wifi.show.rawValue))"] + commonFields(m.wifi.common),
            to: &lines
        )
        appendModule(
            "separator",
            fields: ["glyph = \(Emitter.string(m.separator.glyph))"] + commonFields(m.separator.common),
            to: &lines
        )
        appendModule("spacer", fields: commonFields(m.spacer.common), to: &lines)
    }

    private static func appendModule(_ name: String, fields: [String], to lines: inout [String]) {
        guard !fields.isEmpty else { return }
        lines.append("")
        lines.append("[modules.\(Emitter.key(name))]")
        lines.append(contentsOf: fields)
    }

    private static func commonFields(_ common: CommonModuleConfig, skipIcon: Bool = false) -> [String] {
        var fields: [String] = []
        if let value = common.hidden { fields.append("hidden = \(Emitter.bool(value))") }
        if let value = common.icon, !skipIcon { fields.append("icon = \(Emitter.string(value))") }
        if let value = common.iconGlyph { fields.append("icon_glyph = \(Emitter.string(value))") }
        if let value = common.iconFont { fields.append("icon_font = \(Emitter.string(value))") }
        if let value = common.iconColor { fields.append("icon_color = \(Emitter.color(value))") }
        if let value = common.color { fields.append("color = \(Emitter.color(value))") }
        if let value = common.background { fields.append("background = \(Emitter.color(value))") }
        if let value = common.font { fields.append("font = \(Emitter.string(value))") }
        if let value = common.fontSize { fields.append("font_size = \(Emitter.number(value))") }
        if let value = common.fontWeight { fields.append("font_weight = \(Emitter.string(value.rawValue))") }
        if let value = common.paddingX { fields.append("padding_x = \(Emitter.number(value))") }
        return fields
    }

    // MARK: Themes

    private static func appendThemes(_ themes: [String: ThemeOverrides], to lines: inout [String]) {
        for name in themes.keys.sorted() {
            guard let overrides = themes[name] else { continue }
            lines.append("")
            lines.append("[themes.\(Emitter.key(name))]")
            lines.append(contentsOf: themeFields(overrides))
        }
    }

    private static func themeFields(_ overrides: ThemeOverrides) -> [String] {
        var fields: [String] = []
        let pairs: [(String, ColorPair?)] = [
            ("bar_bg", overrides.barBg), ("bar_border", overrides.barBorder), ("pill_bg", overrides.pillBg), ("pill_bg_selected", overrides.pillBgSelected), ("pill_rim", overrides.pillRim),
            ("pill_border", overrides.pillBorder), ("text", overrides.text), ("text_muted", overrides.textMuted),
            ("text_faint", overrides.textFaint), ("accent", overrides.accent), ("accent_text", overrides.accentText),
            ("on_accent", overrides.onAccent), ("success", overrides.success), ("warning", overrides.warning),
            ("danger", overrides.danger),
        ]
        for (key, pair) in pairs {
            if let pair { fields.append("\(key) = \(Emitter.color(pair))") }
        }
        return fields
    }
}

// MARK: - TOML emitters

private enum Emitter {
    static func string(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x5C: out += "\\\\"
            case 0x22: out += "\\\""
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    let hex = String(scalar.value, radix: 16, uppercase: true)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }

    static func key(_ name: String) -> String {
        let bare = !name.isEmpty && name.allSatisfy { scalar in
            (scalar.isASCII && (scalar.isLetter || scalar.isNumber)) || scalar == "_" || scalar == "-"
        }
        return bare ? name : string(name)
    }

    static func bool(_ flag: Bool) -> String { flag ? "true" : "false" }

    static func int(_ value: Int) -> String { String(value) }

    static func number(_ value: Double) -> String {
        let text = String(value)
        if text.contains(".") || text.contains("e") || text.contains("E") { return text }
        return text + ".0"
    }

    static func hex(_ color: RGBA) -> String {
        func byte(_ value: Double) -> Int {
            Int((min(max(value, 0), 1) * 255).rounded())
        }
        func hex2(_ value: Int) -> String {
            let digits = String(value, radix: 16)
            return digits.count < 2 ? "0" + digits : digits
        }
        let base = "#" + hex2(byte(color.r)) + hex2(byte(color.g)) + hex2(byte(color.b))
        let alpha = byte(color.a)
        return alpha < 255 ? base + hex2(alpha) : base
    }

    static func color(_ pair: ColorPair) -> String {
        if pair.dark == pair.light { return string(hex(pair.dark)) }
        return "{ dark = \(string(hex(pair.dark))), light = \(string(hex(pair.light))) }"
    }

    static func slot(_ slot: LayoutSlot) -> String {
        switch slot {
        case .module(let name): return string(name)
        case .group(let names): return "[" + names.map { string($0) }.joined(separator: ", ") + "]"
        }
    }

    static func slots(_ slots: [LayoutSlot]) -> String {
        "[" + slots.map { slot($0) }.joined(separator: ", ") + "]"
    }

    static func stringArray(_ values: [String]) -> String {
        "[" + values.map { string($0) }.joined(separator: ", ") + "]"
    }
}
