import Foundation

/// A config table or dynamic section. Every leaf key belongs to exactly one section.
enum ConfigSection: Hashable, Sendable {
    case root
    case bar
    case pill
    case layout
    case module(String)
    case themeToken
}

/// The TOML shape and accepted values of a config key.
enum ConfigValueType: Sendable, Equatable {
    case string
    case bool
    case int
    case double
    case stringArray
    case color
    case layout
    case enumeration([String])
    case boolOrString
    case boolOrEnumeration([String])
}

/// Numeric bounds enforced by the loader.
enum ConfigRange: Sendable, Equatable {
    case any
    case positive
    case nonNegative
    case percentage
    case atLeast(Int)
    case exactly(Int)
}

/// A decoded or default config value, independent of the typed Swift models.
enum ConfigValue: Sendable, Equatable {
    case string(String)
    case bool(Bool)
    case int(Int)
    case double(Double)
    case stringArray([String])
    case color(ColorPair)
    case layoutSection([LayoutSlot])
}

/// One schema row: everything known about a config key in one place.
struct ConfigKey: @unchecked Sendable {
    let path: String
    let section: ConfigSection
    let name: String
    let type: ConfigValueType
    /// `nil` means "not set" (optional keys that inherit from the theme).
    let defaultValue: ConfigValue?
    let range: ConfigRange
    let doc: String
    /// Accepted for backwards compatibility; never serialized or shown in `init`.
    let legacy: Bool
    /// Dynamic theme token rows have no static config binding.
    let get: ((Config) -> ConfigValue?)?
    let set: ((inout Config, ConfigValue) -> Void)?

    init(
        path: String,
        section: ConfigSection,
        name: String,
        type: ConfigValueType,
        defaultValue: ConfigValue?,
        range: ConfigRange,
        doc: String,
        legacy: Bool = false,
        get: ((Config) -> ConfigValue?)? = nil,
        set: ((inout Config, ConfigValue) -> Void)? = nil
    ) {
        self.path = path
        self.section = section
        self.name = name
        self.type = type
        self.defaultValue = defaultValue
        self.range = range
        self.doc = doc
        self.legacy = legacy
        self.get = get
        self.set = set
    }

    func value(in config: Config) -> ConfigValue? {
        get?(config)
    }

    func setValue(_ value: ConfigValue, in config: inout Config) {
        set?(&config, value)
    }
}
