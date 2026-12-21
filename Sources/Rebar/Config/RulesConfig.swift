import Foundation

/// Rule and privacy settings (SPEC §14.8). Milestone 11 owns evaluation in the
/// bar; milestone 12 validates them so the settings window can edit them without
/// making the config invalid, and reads them back from the TOML tree.
struct RuleWhen: Sendable, Equatable {
    var power: String?
    var display: String?
    var app: String?
    var privacy: Bool?

    var isEmpty: Bool {
        power == nil && display == nil && app == nil && privacy == nil
    }
}

struct ConfigRule: Sendable, Equatable {
    var when: RuleWhen = RuleWhen()
    var hide: [String] = []
    var show: [String] = []
}

struct PrivacySettings: Sendable, Equatable {
    var auto: Bool = true
}

enum ConfigRules {
    static let powers = ["battery", "ac"]
    static let displays = ["builtin", "external"]

    /// Reads current privacy/rules values from a parsed config tree.
    static func parse(_ root: TOMLValue) -> (privacy: PrivacySettings, rules: [ConfigRule]) {
        var privacy = PrivacySettings()
        if case .table(let privacyTable) = root["privacy"]?.kind,
           case .boolean(let auto)? = privacyTable.entries["auto"]?.kind {
            privacy.auto = auto
        }
        var rules: [ConfigRule] = []
        if case .array(let items)? = root["rules"]?.kind {
            for item in items {
                guard case .table(let table) = item.kind else { continue }
                var rule = ConfigRule()
                if case .table(let whenTable)? = table.entries["when"]?.kind {
                    if case .string(let value)? = whenTable.entries["power"]?.kind { rule.when.power = value }
                    if case .string(let value)? = whenTable.entries["display"]?.kind { rule.when.display = value }
                    if case .string(let value)? = whenTable.entries["app"]?.kind { rule.when.app = value }
                    if case .boolean(let value)? = whenTable.entries["privacy"]?.kind { rule.when.privacy = value }
                }
                if case .array(let hide)? = table.entries["hide"]?.kind {
                    rule.hide = hide.compactMap { item in
                        if case .string(let name) = item.kind { return name }
                        return nil
                    }
                }
                if case .array(let show)? = table.entries["show"]?.kind {
                    rule.show = show.compactMap { item in
                        if case .string(let name) = item.kind { return name }
                        return nil
                    }
                }
                rules.append(rule)
            }
        }
        return (privacy, rules)
    }

    static func inlineWhen(_ when: RuleWhen) -> String {
        var pairs: [String] = []
        if let power = when.power { pairs.append("power = \(TOMLScalar.string(power))") }
        if let display = when.display { pairs.append("display = \(TOMLScalar.string(display))") }
        if let app = when.app, !app.isEmpty { pairs.append("app = \(TOMLScalar.string(app))") }
        if let privacy = when.privacy { pairs.append("privacy = \(TOMLScalar.bool(privacy))") }
        if pairs.isEmpty { return "{}" }
        return "{ " + pairs.joined(separator: ", ") + " }"
    }

    static func fields(for rule: ConfigRule) -> [(key: String, rawValue: String, comment: String?)] {
        var fields: [(key: String, rawValue: String, comment: String?)] = []
        fields.append(("when", inlineWhen(rule.when), "all keys must match"))
        if !rule.hide.isEmpty {
            fields.append(("hide", TOMLScalar.stringArray(rule.hide), "modules to hide"))
        }
        if !rule.show.isEmpty {
            fields.append(("show", TOMLScalar.stringArray(rule.show), "modules to show"))
        }
        return fields
    }
}

extension ConfigDecoder {
    func validatePrivacy(_ value: TOMLValue, fallback: TOMLPosition) throws(ConfigError) {
        let table = try tableValue(value, "privacy")
        try rejectUnknown(table, allowed: ["auto"], context: "privacy", fallback: value.position)
        if let auto = table.entries["auto"] {
            _ = try bool(auto, "privacy.auto")
        }
    }

    func validateRules(_ value: TOMLValue) throws(ConfigError) {
        guard case .array(let items) = value.kind else {
            throw fail("rules must be an array of tables ([[rules]])", value.position)
        }
        for (index, item) in items.enumerated() {
            let label = "rules[\(index)]"
            guard case .table(let table) = item.kind else {
                throw fail("\(label) must be a table", item.position)
            }
            try rejectUnknown(table, allowed: ["when", "hide", "show"], context: label, fallback: item.position)
            if let whenValue = table.entries["when"] {
                let when = try tableValue(whenValue, "\(label).when")
                try rejectUnknown(when, allowed: ["power", "display", "app", "privacy"], context: "\(label).when", fallback: whenValue.position)
                if let v = when.entries["power"] {
                    let raw = try string(v, "\(label).when.power")
                    guard ConfigRules.powers.contains(raw) else {
                        throw fail("\(label).when.power must be one of: battery, ac", v.position)
                    }
                }
                if let v = when.entries["display"] {
                    let raw = try string(v, "\(label).when.display")
                    guard ConfigRules.displays.contains(raw) else {
                        throw fail("\(label).when.display must be one of: builtin, external", v.position)
                    }
                }
                if let v = when.entries["app"] { _ = try string(v, "\(label).when.app") }
                if let v = when.entries["privacy"] { _ = try bool(v, "\(label).when.privacy") }
            }
            for key in ["hide", "show"] {
                guard let v = table.entries[key] else { continue }
                let names = try stringArray(v, "\(label).\(key)")
                for name in names {
                    guard ModuleNames.all.contains(name) else {
                        throw fail("unknown module '\(name)' in \(label).\(key)", v.position)
                    }
                }
            }
        }
    }
}
