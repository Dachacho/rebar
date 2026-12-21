import Foundation

/// Serializes a `Config` back to TOML that `ConfigLoader.decode` accepts and round-trips to an equal value.
/// Key order, names and emitters all come from `ConfigSchema`.
enum ConfigSerializer {
    static func toTOML(_ config: Config) -> String {
        var lines: [String] = []
        appendScalars(section: .root, config: config, to: &lines)
        lines.append("")
        appendTable("bar", section: .bar, config: config, to: &lines)
        lines.append("")
        appendTable("pill", section: .pill, config: config, to: &lines)
        lines.append("")
        lines.append("[layout]")
        appendScalars(section: .layout, config: config, to: &lines)
        for name in ModuleNames.all {
            appendModule(name, config: config, to: &lines)
        }
        for id in config.modules.custom.keys.sorted() {
            guard let custom = config.modules.custom[id] else { continue }
            appendCustomModule(id: id, custom: custom, to: &lines)
        }
        appendThemes(config.themes, to: &lines)
        appendRules(config.rules, to: &lines)
        return lines.joined(separator: "\n") + "\n"
    }

    private static func appendScalars(section: ConfigSection, config: Config, to lines: inout [String]) {
        for key in ConfigSchema.keys(in: section) {
            guard let value = key.value(in: config) else { continue }
            lines.append("\(key.name) = \(ConfigTOML.value(value))")
        }
    }

    private static func appendTable(_ header: String, section: ConfigSection, config: Config, to lines: inout [String]) {
        lines.append("[\(header)]")
        appendScalars(section: section, config: config, to: &lines)
    }

    private static func appendModule(_ name: String, config: Config, to lines: inout [String]) {
        var fields: [String] = []
        for key in ConfigSchema.keys(in: .module(name)) {
            guard let value = key.value(in: config) else { continue }
            fields.append("\(key.name) = \(ConfigTOML.value(value))")
        }
        appendModule(fields: fields, header: "[modules.\(ConfigTOML.key(name))]", to: &lines)
    }

    private static func appendCustomModule(id: String, custom: CustomModuleConfig, to lines: inout [String]) {
        var fields: [String] = [
            "format = \(ConfigTOML.string(custom.format))",
            "private = \(ConfigTOML.bool(custom.isPrivate))",
        ]
        let common = custom.common
        if let hidden = common.hidden { fields.append("hidden = \(ConfigTOML.bool(hidden))") }
        if let icon = common.icon { fields.append("icon = \(ConfigTOML.string(icon))") }
        if let glyph = common.iconGlyph { fields.append("icon_glyph = \(ConfigTOML.string(glyph))") }
        if let font = common.iconFont { fields.append("icon_font = \(ConfigTOML.string(font))") }
        if let color = common.iconColor { fields.append("icon_color = \(ConfigTOML.color(color))") }
        if let color = common.color { fields.append("color = \(ConfigTOML.color(color))") }
        if let color = common.background { fields.append("background = \(ConfigTOML.color(color))") }
        if let font = common.font { fields.append("font = \(ConfigTOML.string(font))") }
        if let size = common.fontSize { fields.append("font_size = \(ConfigTOML.number(size))") }
        if let weight = common.fontWeight { fields.append("font_weight = \(ConfigTOML.string(weight.rawValue))") }
        if let padding = common.paddingX { fields.append("padding_x = \(ConfigTOML.number(padding))") }
        appendModule(fields: fields, header: "[modules.custom.\(ConfigTOML.key(id))]", to: &lines)
    }

    private static func appendModule(fields: [String], header: String, to lines: inout [String]) {
        guard !fields.isEmpty else { return }
        lines.append("")
        lines.append(header)
        lines.append(contentsOf: fields)
    }


    // MARK: Rules

    private static func appendRules(_ rules: [Rule], to lines: inout [String]) {
        for rule in rules {
            lines.append("")
            lines.append("[[rules]]")
            let fields = conditionFields(rule.when)
            lines.append("when = {\(fields.isEmpty ? "" : " " + fields.joined(separator: ", ") + " ")}")
            if !rule.hide.isEmpty { lines.append("hide = \(ConfigTOML.stringArray(rule.hide))") }
            if !rule.show.isEmpty { lines.append("show = \(ConfigTOML.stringArray(rule.show))") }
        }
    }

    private static func conditionFields(_ condition: RuleCondition) -> [String] {
        var fields: [String] = []
        if let power = condition.power { fields.append("power = \(ConfigTOML.string(power.rawValue))") }
        if let display = condition.display { fields.append("display = \(ConfigTOML.string(display.rawValue))") }
        if let app = condition.app { fields.append("app = \(ConfigTOML.string(app))") }
        if let privacy = condition.privacy { fields.append("privacy = \(ConfigTOML.bool(privacy))") }
        return fields
    }

    // MARK: Themes

    private static func appendThemes(_ themes: [String: ThemeOverrides], to lines: inout [String]) {
        for name in themes.keys.sorted() {
            guard let overrides = themes[name] else { continue }
            var fields: [String] = []
            for key in ConfigSchema.themeTokenKeys where !key.legacy {
                guard let pair = overrides.color(forToken: key.name) else { continue }
                fields.append("\(key.name) = \(ConfigTOML.color(pair))")
            }
            lines.append("")
            lines.append("[themes.\(ConfigTOML.key(name))]")
            lines.append(contentsOf: fields)
        }
    }
}

/// Shared TOML value emitters used by the serializer and `rebar init`.
enum ConfigTOML {
    static func value(_ value: ConfigValue) -> String {
        switch value {
        case .string(let text): return string(text)
        case .bool(let flag): return bool(flag)
        case .int(let number): return int(number)
        case .double(let n): return number(n)
        case .stringArray(let values): return stringArray(values)
        case .color(let pair): return color(pair)
        case .layoutSection(let list): return slots(list)
        }
    }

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
