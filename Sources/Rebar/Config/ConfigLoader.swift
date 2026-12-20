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

/// Internal so `Themes.swift` can extend it with `[themes.<name>]` decoding.
struct ConfigDecoder {
    let path: String?

    static let rootKeys: Set<String> = ["version", "theme", "appearance", "bar", "pill", "layout", "modules", "themes"]
    static let commonKeys: Set<String> = [
        "hidden", "font_weight", "icon", "icon_glyph", "icon_font", "icon_color", "color", "background", "font", "font_size", "padding_x",
    ]
    static let barKeys: Set<String> = [
        "height", "displays", "style", "padding", "gap", "notch", "font", "font_size", "font_weight", "icon_size", "blur",
    ]
    static let pillKeys: Set<String> = ["height", "radius", "padding_x", "border"]
    static let layoutKeys: Set<String> = ["left", "center", "right"]
    static let moduleKeys: [String: Set<String>] = [
        "workspaces": ConfigDecoder.commonKeys.union(["show", "pinned", "app_icons", "max_icons", "label", "click", "scroll"]),
        "front_app": ConfigDecoder.commonKeys.union(["max_chars"]),
        "now_playing": ConfigDecoder.commonKeys.union(["sources", "format", "max_chars", "hide_when_paused"]),
        "clock": ConfigDecoder.commonKeys.union(["format", "date"]),
        "cpu": ConfigDecoder.commonKeys.union(["format", "interval"]),
        "ram": ConfigDecoder.commonKeys.union(["format", "interval"]),
        "battery": ConfigDecoder.commonKeys.union(["format", "low_threshold"]),
        "wifi": ConfigDecoder.commonKeys.union(["show"]),
        "separator": ConfigDecoder.commonKeys.union(["glyph"]),
        "spacer": ConfigDecoder.commonKeys,
    ]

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

    // MARK: Values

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

    func positive(_ v: TOMLValue, _ key: String) throws(ConfigError) -> Double {
        let n = try double(v, key); guard n.isFinite, n > 0 else { throw fail("\(key) must be greater than 0", v.position) }; return n
    }

    func nonNegative(_ v: TOMLValue, _ key: String) throws(ConfigError) -> Double {
        let n = try double(v, key); guard n.isFinite, n >= 0 else { throw fail("\(key) must be at least 0", v.position) }; return n
    }

    func percentage(_ v: TOMLValue, _ key: String) throws(ConfigError) -> Double {
        let n = try double(v, key); guard n.isFinite, (0...100).contains(n) else { throw fail("\(key) must be between 0 and 100", v.position) }; return n
    }

    func atLeast(_ v: TOMLValue, _ key: String, _ lower: Int) throws(ConfigError) -> Int {
        let n = try integer(v, key); guard n >= lower else { throw fail("\(key) must be at least \(lower)", v.position) }; return n
    }

    func enumValue<T: RawRepresentable & CaseIterable>(_ v: TOMLValue, _ key: String, in table: TOMLTable, label: String) throws(ConfigError) -> T where T.RawValue == String {
        let position = keyPosition(table, key, fallback: v.position)
        let options = T.allCases.map { $0.rawValue }.joined(separator: ", ")
        guard case .string(let raw) = v.kind else { throw fail("\(label) must be one of: \(options)", position) }
        guard let parsed = T(rawValue: raw) else { throw fail("invalid value '\(raw)' for \(label) (expected one of: \(options))", position) }
        return parsed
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

    // MARK: Root

    func decodeRoot(_ root: TOMLValue) throws(ConfigError) -> Config {
        let table = try tableValue(root, "config")
        let rootFallback = root.position
        guard let versionValue = table.entries["version"] else { throw fail("missing required key 'version' (expected version = 1)", TOMLPosition(line: 1, column: 1)) }
        let versionPosition = keyPosition(table, "version", fallback: rootFallback)
        guard case .integer(let version) = versionValue.kind, version == 1 else { throw fail("version must be the integer 1", versionPosition) }
        try rejectUnknown(table, allowed: Self.rootKeys, context: "config", fallback: rootFallback)
        var config = Config()
        if let v = table.entries["theme"] { config.theme = try string(v, "theme") }
        if let v = table.entries["appearance"] { config.appearance = try enumValue(v, "appearance", in: table, label: "appearance") }
        if let v = table.entries["bar"] { config.bar = try decodeBar(tableValue(v, "bar"), fallback: v.position) }
        if let v = table.entries["pill"] { config.pill = try decodePill(tableValue(v, "pill"), fallback: v.position) }
        if let v = table.entries["layout"] { config.layout = try decodeLayout(tableValue(v, "layout"), base: config.layout, fallback: v.position) }
        if let v = table.entries["modules"] { config.modules = try decodeModules(tableValue(v, "modules"), fallback: v.position) }
        if let v = table.entries["themes"] { config.themes = try decodeThemes(tableValue(v, "themes"), fallback: v.position) }
        if !["system", "opencode", "carbonfox"].contains(config.theme), config.themes[config.theme] == nil {
            let position = table.entries["theme"].map { keyPosition(table, "theme", fallback: $0.position) } ?? rootFallback
            throw fail("unknown theme '\(config.theme)' (expected system, opencode, carbonfox, or a declared [themes.<name>] table)", position)
        }
        return config
    }

    // MARK: Bar / pill

    func decodeBar(_ table: TOMLTable, fallback: TOMLPosition) throws(ConfigError) -> BarConfig {
        try rejectUnknown(table, allowed: Self.barKeys, context: "bar", fallback: fallback)
        var bar = BarConfig()
        if let v = table.entries["height"] { bar.height = try positive(v, "bar.height") }
        if let v = table.entries["displays"] { bar.displays = try enumValue(v, "displays", in: table, label: "bar.displays") }
        if let v = table.entries["style"] { bar.style = try enumValue(v, "style", in: table, label: "bar.style") }
        if let v = table.entries["padding"] { bar.padding = try nonNegative(v, "bar.padding") }
        if let v = table.entries["gap"] { bar.gap = try nonNegative(v, "bar.gap") }
        if let v = table.entries["notch"] { bar.notch = try enumValue(v, "notch", in: table, label: "bar.notch") }
        if let v = table.entries["font"] { bar.font = try string(v, "bar.font") }
        if let v = table.entries["font_size"] { bar.fontSize = try positive(v, "bar.font_size") }
        if let v = table.entries["font_weight"] { bar.fontWeight = try enumValue(v, "font_weight", in: table, label: "bar.font_weight") }
        if let v = table.entries["icon_size"] { bar.iconSize = try positive(v, "bar.icon_size") }
        if let v = table.entries["blur"] { bar.blur = try bool(v, "bar.blur") }; return bar
    }

    func decodePill(_ table: TOMLTable, fallback: TOMLPosition) throws(ConfigError) -> PillConfig {
        try rejectUnknown(table, allowed: Self.pillKeys, context: "pill", fallback: fallback)
        var pill = PillConfig()
        if let v = table.entries["height"] { pill.height = try positive(v, "pill.height") }
        if let v = table.entries["radius"] { pill.radius = try nonNegative(v, "pill.radius") }
        if let v = table.entries["padding_x"] { pill.paddingX = try nonNegative(v, "pill.padding_x") }
        if let v = table.entries["border"] { pill.border = try bool(v, "pill.border") }
        return pill
    }

    // MARK: Layout

    func layoutEntries(_ value: TOMLValue, _ key: String) throws(ConfigError) -> [LayoutEntry] {
        guard case .array(let items) = value.kind else { throw fail("\(key) must be an array", value.position) }
        var entries: [LayoutEntry] = []
        for item in items {
            switch item.kind {
            case .string(let name):
                guard ModuleNames.all.contains(name) else { throw fail("unknown module '\(name)' in \(key)", item.position) }
                entries.append(LayoutEntry(slot: .module(name), positions: [(name: name, position: item.position)]))
            case .array(let inner):
                guard !inner.isEmpty else { throw fail("\(key) group must not be empty", item.position) }
                var names: [String] = []
                var positions: [(name: String, position: TOMLPosition)] = []
                for node in inner {
                    guard case .string(let name) = node.kind else { throw fail("\(key) group entries must be module names", node.position) }
                    guard ModuleNames.all.contains(name) else { throw fail("unknown module '\(name)' in \(key)", node.position) }
                    names.append(name); positions.append((name: name, position: node.position))
                }
                entries.append(LayoutEntry(slot: .group(names), positions: positions))
            default: throw fail("\(key) entries must be a module name or an array of module names", item.position)
            }
        }
        return entries
    }

    func layoutSection(_ table: TOMLTable, _ key: String, base: [LayoutSlot], fallback: TOMLPosition) throws(ConfigError) -> (slots: [LayoutSlot], entries: [LayoutEntry]) {
        guard let value = table.entries[key] else { return (base, base.map { LayoutEntry(slot: $0, positions: $0.names.map { (name: $0, position: fallback) }) }) }
        let decoded = try layoutEntries(value, "layout.\(key)")
        return (decoded.map { $0.slot }, decoded)
    }

    func decodeLayout(_ table: TOMLTable, base: LayoutConfig, fallback: TOMLPosition) throws(ConfigError) -> LayoutConfig {
        try rejectUnknown(table, allowed: Self.layoutKeys, context: "layout", fallback: fallback)
        let left = try layoutSection(table, "left", base: base.left, fallback: fallback)
        let center = try layoutSection(table, "center", base: base.center, fallback: fallback)
        let right = try layoutSection(table, "right", base: base.right, fallback: fallback)
        var hits = (left.entries + center.entries + right.entries).flatMap { $0.positions }
        hits.sort { ($0.position.line, $0.position.column) < ($1.position.line, $1.position.column) }
        var seen = Set<String>()
        for hit in hits { guard seen.insert(hit.name).inserted else { throw fail("duplicate module '\(hit.name)' in layout", hit.position) } }
        var layout = base
        layout.left = left.slots; layout.center = center.slots; layout.right = right.slots
        return layout
    }

    // MARK: Modules

    func decodeModules(_ table: TOMLTable, fallback: TOMLPosition) throws(ConfigError) -> ModuleConfigs {
        try rejectUnknown(table, allowed: Set(ModuleNames.all), context: "modules", fallback: fallback)
        var modules = ModuleConfigs()
        for name in ModuleNames.all {
            guard let value = table.entries[name] else { continue }
            let sub = try tableValue(value, "modules.\(name)")
            try rejectUnknown(sub, allowed: Self.moduleKeys[name] ?? [], context: "modules.\(name)", fallback: value.position)
            switch name {
            case "workspaces": modules.workspaces = try decodeWorkspaces(sub)
            case "front_app": modules.frontApp = try decodeFrontApp(sub)
            case "now_playing": modules.nowPlaying = try decodeNowPlaying(sub)
            case "clock": modules.clock = try decodeClock(sub)
            case "cpu": modules.cpu = try decodeCpu(sub)
            case "ram": modules.ram = try decodeRam(sub)
            case "battery": modules.battery = try decodeBattery(sub)
            case "wifi": modules.wifi = try decodeWifi(sub)
            case "separator": modules.separator = try decodeSeparator(sub)
            default: modules.spacer = try decodeSpacer(sub)
            }
        }
        return modules
    }

    func decodeCommon(_ table: TOMLTable, skipIcon: Bool = false) throws(ConfigError) -> CommonModuleConfig {
        var common = CommonModuleConfig()
        if let v = table.entries["hidden"] { common.hidden = try bool(v, "hidden") }
        if let v = table.entries["icon"], !skipIcon { common.icon = try string(v, "icon") }
        if let v = table.entries["icon_glyph"] { common.iconGlyph = try string(v, "icon_glyph") }
        if let v = table.entries["icon_font"] { common.iconFont = try string(v, "icon_font") }
        if let v = table.entries["icon_color"] { common.iconColor = try colorPair(v, "icon_color") }
        if let v = table.entries["color"] { common.color = try colorPair(v, "color") }
        if let v = table.entries["background"] { common.background = try colorPair(v, "background") }
        if let v = table.entries["font"] { common.font = try string(v, "font") }
        if let v = table.entries["font_size"] { common.fontSize = try positive(v, "font_size") }
        if let v = table.entries["font_weight"] { common.fontWeight = try enumValue(v, "font_weight", in: table, label: "font_weight") }
        if let v = table.entries["padding_x"] { common.paddingX = try nonNegative(v, "padding_x") }
        return common
    }

    func decodeWorkspaces(_ t: TOMLTable) throws(ConfigError) -> WorkspacesConfig {
        var c = WorkspacesConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["show"] { c.show = try enumValue(v, "show", in: t, label: "modules.workspaces.show") }
        if let v = t.entries["pinned"] { c.pinned = try stringArray(v, "pinned") }
        if let v = t.entries["app_icons"] {
            if case .boolean(let on) = v.kind { c.appIcons = on ? .all : .none } else {
                c.appIcons = try enumValue(v, "app_icons", in: t, label: "modules.workspaces.app_icons") }
        }
        if let v = t.entries["max_icons"] { c.maxIcons = try atLeast(v, "max_icons", 0) }
        if let v = t.entries["label"] { c.label = try enumValue(v, "label", in: t, label: "modules.workspaces.label") }
        if let v = t.entries["click"] { c.click = try enumValue(v, "click", in: t, label: "modules.workspaces.click") }
        if let v = t.entries["scroll"] { c.scroll = try bool(v, "scroll") }
        return c
    }

    func decodeFrontApp(_ t: TOMLTable) throws(ConfigError) -> FrontAppConfig {
        var c = FrontAppConfig(); c.common = try decodeCommon(t, skipIcon: true)
        if let v = t.entries["icon"] {
            switch v.kind {
            case .boolean(let enabled): c.icon = enabled
            case .string(let symbol): c.icon = true; c.common.icon = symbol
            default: throw fail("modules.front_app.icon must be a boolean or an SF Symbol name", v.position)
            }
        }
        if let v = t.entries["max_chars"] { c.maxChars = try atLeast(v, "max_chars", 1) }
        return c
    }

    func decodeNowPlaying(_ t: TOMLTable) throws(ConfigError) -> NowPlayingConfig {
        var c = NowPlayingConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["sources"] { c.sources = try stringArray(v, "sources") }
        if let v = t.entries["format"] { c.format = try string(v, "format") }
        if let v = t.entries["max_chars"] { c.maxChars = try atLeast(v, "max_chars", 1) }
        if let v = t.entries["hide_when_paused"] { c.hideWhenPaused = try bool(v, "hide_when_paused") }
        return c
    }

    func decodeClock(_ t: TOMLTable) throws(ConfigError) -> ClockConfig {
        var c = ClockConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["format"] { c.format = try string(v, "format") }
        if let v = t.entries["date"] { c.date = try string(v, "date") }; return c
    }

    func decodeCpu(_ t: TOMLTable) throws(ConfigError) -> CpuConfig {
        var c = CpuConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["format"] { c.format = try string(v, "format") }
        if let v = t.entries["interval"] { c.interval = try positive(v, "interval") }; return c
    }

    func decodeRam(_ t: TOMLTable) throws(ConfigError) -> RamConfig {
        var c = RamConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["format"] { c.format = try string(v, "format") }
        if let v = t.entries["interval"] { c.interval = try positive(v, "interval") }; return c
    }

    func decodeBattery(_ t: TOMLTable) throws(ConfigError) -> BatteryConfig {
        var c = BatteryConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["format"] { c.format = try string(v, "format") }
        if let v = t.entries["low_threshold"] { c.lowThreshold = try percentage(v, "low_threshold") }; return c
    }

    func decodeWifi(_ t: TOMLTable) throws(ConfigError) -> WifiConfig {
        var c = WifiConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["show"] { c.show = try enumValue(v, "show", in: t, label: "modules.wifi.show") }; return c
    }

    func decodeSeparator(_ t: TOMLTable) throws(ConfigError) -> SeparatorConfig {
        var c = SeparatorConfig(); c.common = try decodeCommon(t)
        if let v = t.entries["glyph"] { c.glyph = try string(v, "glyph") }; return c
    }

    func decodeSpacer(_ t: TOMLTable) throws(ConfigError) -> SpacerConfig {
        var c = SpacerConfig(); c.common = try decodeCommon(t); return c
    }
}

/// A layout entry plus the source position of every module name it mentions.
struct LayoutEntry {
    var slot: LayoutSlot
    var positions: [(name: String, position: TOMLPosition)]
}
