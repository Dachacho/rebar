import Foundation

// Decoding for the modules added in milestone 10 (SPEC §14.6, §14.7).
extension ConfigDecoder {
    func isKnownLayoutModule(_ name: String, customIDs: Set<String>) -> Bool {
        if ModuleNames.all.contains(name) { return true }
        let prefix = "custom."
        guard name.hasPrefix(prefix) else { return false }
        let id = String(name.dropFirst(prefix.count))
        return CustomModuleID.isValid(id) && customIDs.contains(id)
    }

    func decodeCustom(_ value: TOMLValue, fallback: TOMLPosition) throws(ConfigError) -> [String: CustomModuleConfig] {
        let table = try tableValue(value, "modules.custom")
        let ids = table.entries.keys.sorted { lhs, rhs in
            let a = keyPosition(table, lhs, fallback: fallback)
            let b = keyPosition(table, rhs, fallback: fallback)
            return (a.line, a.column) < (b.line, b.column)
        }
        var result: [String: CustomModuleConfig] = [:]
        for id in ids {
            let position = keyPosition(table, id, fallback: value.position)
            guard CustomModuleID.isValid(id) else {
                throw fail("invalid custom module id '\(id)' (expected letters, digits, '_' or '-', max \(CustomModuleID.maxLength))", position)
            }
            guard let entry = table.entries[id] else { continue }
            let sub = try tableValue(entry, "modules.custom.\(id)")
            try rejectUnknown(sub, allowed: ConfigSchema.customModuleAllowedKeys, context: "modules.custom.\(id)", fallback: entry.position)
            var config = CustomModuleConfig()
            var temp = Config()
            for key in ConfigSchema.keys(in: .module("spacer")) {
                guard let v = sub.entries[key.name] else { continue }
                let decoded = try decodeValue(v, for: key, in: sub)
                key.setValue(decoded, in: &temp)
            }
            config.common = temp.modules.spacer.common
            if let v = sub.entries["format"] { config.format = try string(v, "modules.custom.\(id).format") }
            if let v = sub.entries["private"] { config.isPrivate = try bool(v, "modules.custom.\(id).private") }
            result[id] = config
        }
        return result
    }
}
