import Foundation

/// Schema row constructors. Kept apart from the table itself so both files stay small.
extension ConfigSchema {
    // MARK: Row builders

    static func row(
        _ path: String,
        _ section: ConfigSection,
        _ type: ConfigValueType,
        default defaultValue: ConfigValue?,
        range: ConfigRange = .any,
        legacy: Bool = false,
        doc: String,
        get: ((Config) -> ConfigValue?)?,
        set: ((inout Config, ConfigValue) -> Void)?
    ) -> ConfigKey {
        let name = path.split(separator: ".").last.map(String.init) ?? path
        return ConfigKey(
            path: path, section: section, name: name, type: type,
            defaultValue: defaultValue, range: range, doc: doc, legacy: legacy,
            get: get, set: set
        )
    }

    static func string(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, String>,
        default def: String, doc: String
    ) -> ConfigKey {
        row(path, section, .string, default: .string(def), doc: doc,
            get: { .string($0[keyPath: keyPath]) },
            set: { config, value in
                if case .string(let text) = value { config[keyPath: keyPath] = text }
            })
    }

    static func bool(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, Bool>,
        default def: Bool, doc: String
    ) -> ConfigKey {
        row(path, section, .bool, default: .bool(def), doc: doc,
            get: { .bool($0[keyPath: keyPath]) },
            set: { config, value in
                if case .bool(let flag) = value { config[keyPath: keyPath] = flag }
            })
    }

    static func int(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, Int>,
        default def: Int, range: ConfigRange = .any, doc: String
    ) -> ConfigKey {
        row(path, section, .int, default: .int(def), range: range, doc: doc,
            get: { .int($0[keyPath: keyPath]) },
            set: { config, value in
                if case .int(let number) = value { config[keyPath: keyPath] = number }
            })
    }

    static func double(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, Double>,
        default def: Double, range: ConfigRange = .any, doc: String
    ) -> ConfigKey {
        row(path, section, .double, default: .double(def), range: range, doc: doc,
            get: { .double($0[keyPath: keyPath]) },
            set: { config, value in
                if case .double(let number) = value { config[keyPath: keyPath] = number }
            })
    }

    static func stringArray(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, [String]>,
        default def: [String], doc: String
    ) -> ConfigKey {
        row(path, section, .stringArray, default: .stringArray(def), doc: doc,
            get: { .stringArray($0[keyPath: keyPath]) },
            set: { config, value in
                if case .stringArray(let items) = value { config[keyPath: keyPath] = items }
            })
    }

    static func enumeration<T: RawRepresentable & CaseIterable>(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, T>,
        default def: T, doc: String
    ) -> ConfigKey where T.RawValue == String {
        let options = T.allCases.map(\.rawValue)
        return row(path, section, .enumeration(options), default: .string(def.rawValue), doc: doc,
            get: { .string($0[keyPath: keyPath].rawValue) },
            set: { config, value in
                if case .string(let raw) = value, let parsed = T(rawValue: raw) {
                    config[keyPath: keyPath] = parsed
                }
            })
    }

    static func boolOrEnumeration<T: RawRepresentable & CaseIterable>(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, T>,
        default def: T, doc: String
    ) -> ConfigKey where T.RawValue == String {
        let options = T.allCases.map(\.rawValue)
        return row(path, section, .boolOrEnumeration(options), default: .string(def.rawValue), doc: doc,
            get: { .string($0[keyPath: keyPath].rawValue) },
            set: { config, value in
                if case .string(let raw) = value, let parsed = T(rawValue: raw) {
                    config[keyPath: keyPath] = parsed
                }
            })
    }

    static func layoutSection(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, [LayoutSlot]>,
        default def: [LayoutSlot], doc: String
    ) -> ConfigKey {
        row(path, section, .layout, default: .layoutSection(def), doc: doc,
            get: { .layoutSection($0[keyPath: keyPath]) },
            set: { config, value in
                if case .layoutSection(let slots) = value { config[keyPath: keyPath] = slots }
            })
    }

    static func optionalString(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, String?>, doc: String
    ) -> ConfigKey {
        row(path, section, .string, default: nil, doc: doc,
            get: { config in config[keyPath: keyPath].map { .string($0) } },
            set: { config, value in
                if case .string(let text) = value { config[keyPath: keyPath] = text }
            })
    }

    static func optionalBool(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, Bool?>, doc: String
    ) -> ConfigKey {
        row(path, section, .bool, default: nil, doc: doc,
            get: { config in config[keyPath: keyPath].map { .bool($0) } },
            set: { config, value in
                if case .bool(let flag) = value { config[keyPath: keyPath] = flag }
            })
    }

    static func optionalDouble(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, Double?>,
        range: ConfigRange = .any, doc: String
    ) -> ConfigKey {
        row(path, section, .double, default: nil, range: range, doc: doc,
            get: { config in config[keyPath: keyPath].map { .double($0) } },
            set: { config, value in
                if case .double(let number) = value { config[keyPath: keyPath] = number }
            })
    }

    static func optionalEnumeration<T: RawRepresentable & CaseIterable>(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, T?>, doc: String
    ) -> ConfigKey where T.RawValue == String {
        let options = T.allCases.map(\.rawValue)
        return row(path, section, .enumeration(options), default: nil, doc: doc,
            get: { config in config[keyPath: keyPath].map { .string($0.rawValue) } },
            set: { config, value in
                if case .string(let raw) = value, let parsed = T(rawValue: raw) {
                    config[keyPath: keyPath] = parsed
                }
            })
    }

    static func optionalOnClick(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, OnClickAction?>, doc: String
    ) -> ConfigKey {
        row(path, section, .string, default: nil, doc: doc,
            get: { config in config[keyPath: keyPath].map { .string($0.rawValue) } },
            set: { config, value in
                if case .string(let raw) = value, let parsed = OnClickAction(rawValue: raw) {
                    config[keyPath: keyPath] = parsed
                }
            })
    }

    static func optionalColor(
        _ path: String, _ section: ConfigSection, _ keyPath: WritableKeyPath<Config, ColorPair?>, doc: String
    ) -> ConfigKey {
        row(path, section, .color, default: nil, doc: doc,
            get: { config in config[keyPath: keyPath].map { .color($0) } },
            set: { config, value in
                if case .color(let pair) = value { config[keyPath: keyPath] = pair }
            })
    }

    static func themeToken(_ name: String, doc: String, legacy: Bool = false) -> ConfigKey {
        ConfigKey(
            path: "themes.<name>.\(name)", section: .themeToken, name: name,
            type: .color, defaultValue: nil, range: .any, doc: doc, legacy: legacy
        )
    }
}
