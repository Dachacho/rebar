import Foundation

/// Schema metadata consumed by the settings window and format-preserving editor.
/// Built from the canonical `ConfigSchema.keys` table so there is one source of truth.
enum SchemaValue: Sendable, Equatable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case stringArray([String])
}

struct SchemaRange: Sendable, Equatable {
    var min: Double?
    var max: Double?
    var step: Double

    init(min: Double? = nil, max: Double? = nil, step: Double = 1) {
        self.min = min
        self.max = max
        self.step = step
    }
}

struct ConfigKeySchema: Sendable, Equatable {
    let path: [String]
    let kind: ConfigValueType
    let defaultValue: SchemaValue?
    let range: SchemaRange?
    let doc: String

    var tablePath: [String] { Array(path.dropLast()) }
    var key: String { path.last ?? "" }
    var dottedPath: String { path.joined(separator: ".") }
    var enumValues: [String]? {
        if case .enumeration(let options) = kind { return options }
        return nil
    }
}

enum SettingsSchema {
    static let keys: [ConfigKeySchema] = buildKeys()

    private static let lookup: [String: ConfigKeySchema] = Dictionary(
        uniqueKeysWithValues: keys.map { ($0.dottedPath, $0) }
    )

    static let moduleNames: [String] = ModuleNames.all
    static let themeTokenNames: [String] = ConfigSchema.themeTokenKeys.filter { !$0.legacy }.map(\.name)

    static let tableDocs: [String: String] = [
        "bar": "Bar geometry and look.",
        "pill": "Module boxes (style = \"pills\") and the active-workspace capsule.",
        "layout": "Order is left-to-right as drawn. A nested array shares one pill.",
        "modules": "Per-module settings; common keys inherit from the theme.",
        "themes": "Theme overrides: [themes.<name>], selected with theme = \"<name>\".",
        "privacy": "Privacy mode options.",
        "rules": "Context rules evaluated in order; all keys in when must match.",
    ]

    static func key(at path: [String]) -> ConfigKeySchema? {
        lookup[path.joined(separator: ".")]
    }

    static func keys(inTable tablePath: [String]) -> [ConfigKeySchema] {
        keys.filter { $0.tablePath == tablePath }
    }

    static func tableDoc(_ path: [String]) -> String? {
        tableDocs[path.joined(separator: ".")]
    }

    static func themeKeys(for name: String) -> [ConfigKeySchema] {
        themeTokenNames.map { token in
            ConfigKeySchema(
                path: ["themes", name, token], kind: .color, defaultValue: nil,
                range: nil, doc: "Override the \(token) token for theme \(name)."
            )
        }
    }

    private static func buildKeys() -> [ConfigKeySchema] {
        var rows: [ConfigKeySchema] = []
        for key in ConfigSchema.keys where key.section != .themeToken {
            let components = key.pathComponents
            let kind: ConfigValueType
            switch key.type {
            case .boolOrString:
                kind = .string
            case .boolOrEnumeration(let options):
                kind = .enumeration(options)
            default:
                kind = key.type
            }
            let defaultValue: SchemaValue?
            switch key.defaultValue {
            case .bool(let flag)?: defaultValue = .bool(flag)
            case .int(let number)?: defaultValue = .int(number)
            case .double(let number)?: defaultValue = .double(number)
            case .string(let text)?: defaultValue = .string(text)
            case .stringArray(let items)?: defaultValue = .stringArray(items)
            default: defaultValue = nil
            }
            rows.append(ConfigKeySchema(
                path: components,
                kind: kind,
                defaultValue: defaultValue,
                range: schemaRange(for: key.range),
                doc: key.doc
            ))
        }
        rows.append(ConfigKeySchema(
            path: ["privacy", "auto"], kind: .bool, defaultValue: .bool(true), range: nil,
            doc: "Hide private modules while the screen is shared or recorded."
        ))
        return rows
    }

    private static func schemaRange(for range: ConfigRange) -> SchemaRange? {
        switch range {
        case .any, .exactly: return nil
        case .positive: return SchemaRange(min: 1, max: 1000, step: 1)
        case .nonNegative: return SchemaRange(min: 0, max: 1000, step: 1)
        case .percentage: return SchemaRange(min: 0, max: 100, step: 1)
        case .atLeast(let lower): return SchemaRange(min: Double(lower), max: 1000, step: 1)
        }
    }
}

extension ConfigKey {
    var pathComponents: [String] {
        if section == .themeToken {
            return ["themes", "<name>", name]
        }
        return path.split(separator: ".").map(String.init)
    }

    var dottedPath: String { path }
    /// Compatibility kind for schema-inspection callers/tests.
    var kind: ConfigValueType { type }
    var tablePath: [String] {
        let parts = pathComponents
        return parts.count > 1 ? Array(parts.dropLast()) : []
    }
    var enumValues: [String]? {
        if case .enumeration(let options) = type { return options }
        if case .boolOrEnumeration(let options) = type { return options }
        return nil
    }
}

extension ConfigSchema {
    static let moduleNames: [String] = ModuleNames.all
    static let themeTokenNames: [String] = themeTokenKeys.filter { !$0.legacy }.map(\.name)

    static let tableDocs: [String: String] = SettingsSchema.tableDocs

    static func tableDoc(_ path: [String]) -> String? {
        tableDocs[path.joined(separator: ".")]
    }

    static func keys(inTable tablePath: [String]) -> [ConfigKey] {
        keys.filter { $0.tablePath == tablePath }
    }

    /// Path-based lookup used by the settings editor and schema tests. Includes the
    /// compatibility `privacy.auto` key even though the bar itself has no auto trigger.
    static func key(at path: [String]) -> ConfigKey? {
        let joined = path.joined(separator: ".")
        if joined == "privacy.auto" {
            return ConfigKey(
                path: "privacy.auto", section: .root, name: "auto", type: .bool,
                defaultValue: .bool(true), range: .any,
                doc: SettingsSchema.tableDocs["privacy"].map { _ in "Hide private modules while the screen is shared or recorded." } ?? "",
                get: nil, set: nil
            )
        }
        return lookup[joined]
    }
}
