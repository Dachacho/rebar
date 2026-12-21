import Foundation

struct ConfigError: Error, Sendable, Equatable, CustomStringConvertible {
    enum Kind: String, Sendable { case io, syntax, validation }
    var kind: Kind
    var line: Int?
    var column: Int?
    var message: String
    var path: String?

    init(kind: Kind, line: Int? = nil, column: Int? = nil, message: String, path: String? = nil) {
        self.kind = kind; self.line = line; self.column = column; self.message = message; self.path = path
    }

    /// "path:line:col: message" when the location is known, else just the message.
    var description: String {
        if let line, let column {
            let location = path.map { "\($0):\(line):\(column)" } ?? "\(line):\(column)"
            return "\(location): \(message)"
        }
        if let path { return "\(path): \(message)" }
        return message
    }
}

enum ConfigLoader {
    /// Validates and decodes a config source. `path` is only used in error messages.
    static func decode(_ source: String, path: String? = nil) throws(ConfigError) -> Config {
        let root: TOMLValue
        do {
            root = try TOMLParser.parse(source)
        } catch {
            throw ConfigError(kind: .syntax, line: error.line, column: error.column, message: error.message, path: path)
        }
        return try ConfigDecoder(path: path).decodeRoot(root)
    }

    /// Reads and decodes `path`. A missing file yields `Config()` defaults; other read failures throw `.io`.
    static func load(path: URL) throws(ConfigError) -> Config {
        let display = path.path
        guard FileManager.default.fileExists(atPath: display) else { return Config() }
        let data: Data
        do {
            data = try Data(contentsOf: path)
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileReadNoSuchFileError { return Config() }
            throw ConfigError(kind: .io, message: "cannot read config: \(error.localizedDescription)", path: display)
        }
        guard let source = String(data: data, encoding: .utf8) else {
            throw ConfigError(kind: .syntax, message: "config is not valid UTF-8", path: display)
        }
        return try decode(source, path: display)
    }
}

/// Schema-driven decoder. Internal so `Themes.swift` extends it with `[themes.<name>]` decoding.
struct ConfigDecoder {
    let path: String?

    func fail(_ message: String, _ position: TOMLPosition) -> ConfigError {
        ConfigError(kind: .validation, line: position.line, column: position.column, message: message, path: path)
    }

    func keyPosition(_ table: TOMLTable, _ key: String, fallback: TOMLPosition? = nil) -> TOMLPosition {
        table.keyPositions[key] ?? table.entries[key]?.position ?? fallback ?? TOMLPosition(line: 1, column: 1)
    }

    func rejectUnknown(_ table: TOMLTable, allowed: Set<String>, context: String, fallback: TOMLPosition? = nil) throws(ConfigError) {
        let unknown = table.entries.keys.filter { !allowed.contains($0) }.sorted { lhs, rhs in
            let a = keyPosition(table, lhs, fallback: fallback), b = keyPosition(table, rhs, fallback: fallback)
            return (a.line, a.column) < (b.line, b.column)
        }
        guard let key = unknown.first else { return }
        throw fail("unknown key '\(key)' in \(context)", keyPosition(table, key, fallback: fallback))
    }

    // MARK: Primitive readers

    func tableValue(_ v: TOMLValue, _ label: String) throws(ConfigError) -> TOMLTable {
        guard case .table(let table) = v.kind else { throw fail("\(label) must be a table", v.position) }; return table
    }

    func string(_ v: TOMLValue, _ key: String) throws(ConfigError) -> String {
        guard case .string(let text) = v.kind else { throw fail("\(key) must be a string", v.position) }; return text
    }

    func bool(_ v: TOMLValue, _ key: String) throws(ConfigError) -> Bool {
        guard case .boolean(let flag) = v.kind else { throw fail("\(key) must be a boolean", v.position) }; return flag
    }

    func integer(_ v: TOMLValue, _ key: String) throws(ConfigError) -> Int {
        guard case .integer(let number) = v.kind else { throw fail("\(key) must be an integer", v.position) }; return number
    }

    func double(_ v: TOMLValue, _ key: String) throws(ConfigError) -> Double {
        switch v.kind { case .integer(let n): return Double(n); case .float(let n): return n; default: throw fail("\(key) must be a number", v.position) }
    }

    func stringArray(_ v: TOMLValue, _ key: String) throws(ConfigError) -> [String] {
        guard case .array(let items) = v.kind else { throw fail("\(key) must be an array of strings", v.position) }
        var result: [String] = []
        for item in items {
            guard case .string(let text) = item.kind else { throw fail("\(key) entries must be strings", item.position) }
            result.append(text)
        }
        return result
    }

    // MARK: Schema validation

    func decodeValue(_ v: TOMLValue, for key: ConfigKey, in table: TOMLTable, customIDs: Set<String> = []) throws(ConfigError) -> ConfigValue {
        switch key.type {
        case .string:
            let text = try string(v, key.path)
            if key.name == "on_click", OnClickAction(rawValue: text) == nil {
                let position = keyPosition(table, key.name, fallback: v.position)
                throw fail("invalid value '\(text)' for \(key.path) (expected default, none, or open <target>)", position)
            }
            return .string(text)
        case .bool:
            return .bool(try bool(v, key.path))
        case .int:
            let n = try integer(v, key.path)
            try checkRange(Double(n), isInteger: true, key: key, at: v.position)
            return .int(n)
        case .double:
            let n = try double(v, key.path)
            try checkRange(n, isInteger: false, key: key, at: v.position)
            return .double(n)
        case .stringArray:
            return .stringArray(try stringArray(v, key.path))
        case .color:
            return .color(try colorPair(v, key.path))
        case .layout:
            let entries = try layoutEntries(v, key.path, customIDs: customIDs)
            return .layoutSection(entries.map(\.slot))
        case .enumeration(let options):
            return .string(try enumString(v, key: key, options: options, in: table))
        case .boolOrEnumeration(let options):
            if case .boolean(let on) = v.kind { return .string(on ? "all" : "none") }
            return .string(try enumString(v, key: key, options: options, in: table))
        case .boolOrString:
            switch v.kind {
            case .boolean(let flag): return .bool(flag)
            case .string(let symbol): return .string(symbol)
            default: throw fail("\(key.path) must be a boolean or an SF Symbol name", v.position)
            }
        }
    }

    func enumString(_ v: TOMLValue, key: ConfigKey, options: [String], in table: TOMLTable) throws(ConfigError) -> String {
        let position = keyPosition(table, key.name, fallback: v.position)
        let list = options.joined(separator: ", ")
        guard case .string(let raw) = v.kind else { throw fail("\(key.path) must be one of: \(list)", position) }
        guard options.contains(raw) else { throw fail("invalid value '\(raw)' for \(key.path) (expected one of: \(list))", position) }
        return raw
    }

    func checkRange(_ n: Double, isInteger: Bool, key: ConfigKey, at position: TOMLPosition) throws(ConfigError) {
        switch key.range {
        case .any:
            return
        case .positive:
            guard n.isFinite, n > 0 else { throw fail("\(key.path) must be greater than 0", position) }
        case .nonNegative:
            guard n.isFinite, n >= 0 else { throw fail("\(key.path) must be at least 0", position) }
        case .percentage:
            guard n.isFinite, (0...100).contains(n) else { throw fail("\(key.path) must be between 0 and 100", position) }
        case .atLeast(let lower):
            guard n.isFinite, n >= Double(lower) else { throw fail("\(key.path) must be at least \(lower)", position) }
        case .exactly(let expected):
            guard n.isFinite, n == Double(expected) else { throw fail("\(key.path) must be the integer \(expected)", position) }
        }
        _ = isInteger
    }

    // MARK: Colors

    func rgba(_ raw: String, _ key: String, at position: TOMLPosition) throws(ConfigError) -> RGBA {
        let digits = raw.dropFirst()
        let valid = raw.hasPrefix("#") && (raw.count == 7 || raw.count == 9) && digits.allSatisfy { $0.isHexDigit }
        guard valid, let color = RGBA(hex: raw) else { throw fail("invalid color '\(raw)' for \(key) (expected #RRGGBB or #RRGGBBAA)", position) }
        return color
    }

    func colorPair(_ v: TOMLValue, _ key: String) throws(ConfigError) -> ColorPair {
        switch v.kind {
        case .string(let raw):
            return ColorPair(both: try rgba(raw, key, at: v.position))
        case .table(let inline):
            try rejectUnknown(inline, allowed: ["dark", "light"], context: key, fallback: v.position)
            guard let darkValue = inline.entries["dark"], let lightValue = inline.entries["light"] else { throw fail("\(key) requires both 'dark' and 'light'", v.position) }
            let dark = try rgba(try string(darkValue, "\(key).dark"), "\(key).dark", at: darkValue.position)
            let light = try rgba(try string(lightValue, "\(key).light"), "\(key).light", at: lightValue.position)
            return ColorPair(dark: dark, light: light)
        default:
            throw fail("\(key) must be a hex color string or { dark, light }", v.position)
        }
    }

    // MARK: Sections

    func decodeSection(_ section: ConfigSection, table: TOMLTable, into config: inout Config, context: String, fallback: TOMLPosition) throws(ConfigError) {
        try rejectUnknown(table, allowed: ConfigSchema.allowedKeys(in: section), context: context, fallback: fallback)
        for key in ConfigSchema.keys(in: section) {
            guard let v = table.entries[key.name] else { continue }
            let value = try decodeValue(v, for: key, in: table)
            key.setValue(value, in: &config)
        }
    }

    func decodeRoot(_ root: TOMLValue) throws(ConfigError) -> Config {
        let table = try tableValue(root, "config")
        let rootFallback = root.position
        guard let versionValue = table.entries["version"] else {
            throw fail("missing required key 'version' (expected version = 1)", TOMLPosition(line: 1, column: 1))
        }
        let versionPosition = keyPosition(table, "version", fallback: rootFallback)
        guard case .integer(let version) = versionValue.kind, version == 1 else {
            throw fail("version must be the integer 1", versionPosition)
        }
        var allowed = ConfigSchema.allowedKeys(in: .root)
        allowed.formUnion(ConfigSchema.rootTableNames)
        try rejectUnknown(table, allowed: allowed, context: "config", fallback: rootFallback)

        var config = Config()
        for key in ConfigSchema.keys(in: .root) where key.name != "version" {
            guard let v = table.entries[key.name] else { continue }
            let value = try decodeValue(v, for: key, in: table)
            key.setValue(value, in: &config)
        }
        if let v = table.entries["bar"] {
            try decodeSection(.bar, table: try tableValue(v, "bar"), into: &config, context: "bar", fallback: v.position)
        }
        if let v = table.entries["pill"] {
            try decodeSection(.pill, table: try tableValue(v, "pill"), into: &config, context: "pill", fallback: v.position)
        }
        if let v = table.entries["modules"] {
            try decodeModules(try tableValue(v, "modules"), into: &config, fallback: v.position)
        }
        if let v = table.entries["layout"] {
            let customIDs = Set(config.modules.custom.keys)
            config.layout = try decodeLayout(try tableValue(v, "layout"), base: config.layout, customIDs: customIDs, fallback: v.position)
        }
        if let v = table.entries["privacy"] {
            try validatePrivacy(v, fallback: v.position)
        }
        if let v = table.entries["rules"] {
            config.rules = try decodeRules(v)
        }
        if let v = table.entries["themes"] {
            config.themes = try decodeThemes(try tableValue(v, "themes"), fallback: v.position)
        }
        if !ConfigSchema.builtInThemes.contains(config.theme), config.themes[config.theme] == nil {
            let position = table.entries["theme"].map { keyPosition(table, "theme", fallback: $0.position) } ?? rootFallback
            throw fail("unknown theme '\(config.theme)' (expected system, opencode, carbonfox, or a declared [themes.<name>] table)", position)
        }
        return config
    }

    // MARK: Layout

    func layoutEntries(_ value: TOMLValue, _ key: String, customIDs: Set<String>) throws(ConfigError) -> [LayoutEntry] {
        guard case .array(let items) = value.kind else { throw fail("\(key) must be an array", value.position) }
        var entries: [LayoutEntry] = []
        for item in items {
            switch item.kind {
            case .string(let name):
                guard isKnownLayoutModule(name, customIDs: customIDs) else { throw fail("unknown module '\(name)' in \(key)", item.position) }
                entries.append(LayoutEntry(slot: .module(name), positions: [(name: name, position: item.position)]))
            case .array(let inner):
                guard !inner.isEmpty else { throw fail("\(key) group must not be empty", item.position) }
                var names: [String] = []
                var positions: [(name: String, position: TOMLPosition)] = []
                for node in inner {
                    guard case .string(let name) = node.kind else { throw fail("\(key) group entries must be module names", node.position) }
                    guard isKnownLayoutModule(name, customIDs: customIDs) else { throw fail("unknown module '\(name)' in \(key)", node.position) }
                    names.append(name); positions.append((name: name, position: node.position))
                }
                entries.append(LayoutEntry(slot: .group(names), positions: positions))
            default: throw fail("\(key) entries must be a module name or an array of module names", item.position)
            }
        }
        return entries
    }

    func decodeLayout(_ table: TOMLTable, base: LayoutConfig, customIDs: Set<String>, fallback: TOMLPosition) throws(ConfigError) -> LayoutConfig {
        try rejectUnknown(table, allowed: ConfigSchema.allowedKeys(in: .layout), context: "layout", fallback: fallback)
        var config = Config()
        config.layout = base
        var hits: [(name: String, position: TOMLPosition)] = []
        for key in ConfigSchema.keys(in: .layout) {
            let baseSlots: [LayoutSlot]
            switch key.name {
            case "left": baseSlots = base.left
            case "center": baseSlots = base.center
            default: baseSlots = base.right
            }
            if let value = table.entries[key.name] {
                let decoded = try layoutEntries(value, "layout.\(key.name)", customIDs: customIDs)
                key.setValue(.layoutSection(decoded.map(\.slot)), in: &config)
                hits += decoded.flatMap(\.positions)
            } else {
                hits += baseSlots.flatMap { slot in slot.names.map { (name: $0, position: fallback) } }
            }
        }
        hits.sort { ($0.position.line, $0.position.column) < ($1.position.line, $1.position.column) }
        var seen = Set<String>()
        for hit in hits {
            guard seen.insert(hit.name).inserted else { throw fail("duplicate module '\(hit.name)' in layout", hit.position) }
        }
        return config.layout
    }

    // MARK: Modules

    func decodeModules(_ table: TOMLTable, into config: inout Config, fallback: TOMLPosition) throws(ConfigError) {
        try rejectUnknown(table, allowed: Set(ModuleNames.all).union(["custom"]), context: "modules", fallback: fallback)
        for name in ModuleNames.all {
            guard let value = table.entries[name] else { continue }
            let sub = try tableValue(value, "modules.\(name)")
            try decodeSection(.module(name), table: sub, into: &config, context: "modules.\(name)", fallback: value.position)
        }
        if let customValue = table.entries["custom"] {
            config.modules.custom = try decodeCustom(customValue, fallback: fallback)
        }
    }
}

/// A layout entry plus the source position of every module name it mentions.
struct LayoutEntry {
    var slot: LayoutSlot
    var positions: [(name: String, position: TOMLPosition)]
}
