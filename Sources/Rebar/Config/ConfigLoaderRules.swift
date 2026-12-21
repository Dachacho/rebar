import Foundation

/// `[[rules]]` decoding and validation (SPEC §14.8).
extension ConfigDecoder {
    static let ruleKeys: Set<String> = ["when", "hide", "show"]
    static let ruleWhenKeys: Set<String> = ["power", "display", "app", "privacy"]

    func decodeRules(_ value: TOMLValue) throws(ConfigError) -> [Rule] {
        guard case .array(let items) = value.kind else {
            throw fail("rules must be an array of tables ([[rules]])", value.position)
        }
        var rules: [Rule] = []
        for item in items {
            let table = try tableValue(item, "rules")
            try rejectUnknown(table, allowed: Self.ruleKeys, context: "rules", fallback: item.position)
            guard let whenValue = table.entries["when"] else {
                throw fail("rules entry requires 'when'", item.position)
            }
            let whenTable = try tableValue(whenValue, "rules.when")
            try rejectUnknown(whenTable, allowed: Self.ruleWhenKeys, context: "rules.when", fallback: whenValue.position)
            var condition = RuleCondition()
            if let v = whenTable.entries["power"] {
                let raw = try ruleEnum(v, key: "rules.when.power", options: PowerCondition.allCases.map(\.rawValue), table: whenTable)
                condition.power = PowerCondition(rawValue: raw)
            }
            if let v = whenTable.entries["display"] {
                let raw = try ruleEnum(v, key: "rules.when.display", options: DisplayCondition.allCases.map(\.rawValue), table: whenTable)
                condition.display = DisplayCondition(rawValue: raw)
            }
            if let v = whenTable.entries["app"] {
                let app = try string(v, "rules.when.app")
                guard !app.isEmpty else { throw fail("rules.when.app must not be empty", v.position) }
                condition.app = app
            }
            if let v = whenTable.entries["privacy"] {
                condition.privacy = try bool(v, "rules.when.privacy")
            }
            var hide: [String] = []
            if let v = table.entries["hide"] { hide = try ruleModuleNames(v, key: "rules.hide") }
            var show: [String] = []
            if let v = table.entries["show"] { show = try ruleModuleNames(v, key: "rules.show") }
            rules.append(Rule(when: condition, hide: hide, show: show))
        }
        return rules
    }

    private func ruleEnum(_ v: TOMLValue, key: String, options: [String], table: TOMLTable) throws(ConfigError) -> String {
        let position = v.position
        guard case .string(let raw) = v.kind else {
            throw fail("\(key) must be one of: \(options.joined(separator: ", "))", position)
        }
        guard options.contains(raw) else {
            throw fail("invalid value '\(raw)' for \(key) (expected one of: \(options.joined(separator: ", ")))", position)
        }
        return raw
    }

    func ruleModuleNames(_ value: TOMLValue, key: String) throws(ConfigError) -> [String] {
        guard case .array(let items) = value.kind else {
            throw fail("\(key) must be an array of module names", value.position)
        }
        var names: [String] = []
        for item in items {
            guard case .string(let name) = item.kind else {
                throw fail("\(key) entries must be module names", item.position)
            }
            guard ModuleNames.isKnown(name) else {
                throw fail("unknown module '\(name)' in \(key)", item.position)
            }
            names.append(name)
        }
        return names
    }
}
