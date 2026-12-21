import Foundation

/// The single config schema table (SPEC §14.10). Loader validation, serialization,
/// `rebar init` comments and future settings forms all read these rows.
enum ConfigSchema {
    // MARK: Lookup

    static let keys: [ConfigKey] = buildKeys()

    static let lookup: [String: ConfigKey] = Dictionary(
        uniqueKeysWithValues: keys.map { ($0.path, $0) }
    )

    /// Table keys at the config root (their contents are leaf keys in other sections).
    static let rootTableNames: Set<String> = ["bar", "pill", "layout", "modules", "rules", "privacy", "themes"]

    /// Built-in theme names; any other name must be declared under `[themes.<name>]`.
    static let builtInThemes: [String] = ["system", "opencode", "carbonfox"]

    static func keys(in section: ConfigSection) -> [ConfigKey] {
        keys.filter { $0.section == section }
    }

    static func key(path: String) -> ConfigKey? {
        lookup[path]
    }

    static func allowedKeys(in section: ConfigSection) -> Set<String> {
        Set(keys(in: section).map(\.name))
    }

    /// Allowed `[modules.custom.<id>]` keys: the common module keys plus `format` and `private`.
    static var customModuleAllowedKeys: Set<String> {
        allowedKeys(in: .module("spacer")).union(["format", "private"])
    }

    static var themeTokenKeys: [ConfigKey] {
        keys(in: .themeToken)
    }

    static var themeKeys: Set<String> {
        allowedKeys(in: .themeToken)
    }

    // MARK: Typed defaults (ConfigTypes reads these so defaults live only here)

    private static func rawDefault(_ path: String) -> ConfigValue {
        guard let value = lookup[path]?.defaultValue else {
            preconditionFailure("missing config schema default for \(path)")
        }
        return value
    }

    static func defaultString(_ path: String) -> String {
        guard case .string(let value) = rawDefault(path) else {
            preconditionFailure("config schema default for \(path) is not a string")
        }
        return value
    }

    static func defaultBool(_ path: String) -> Bool {
        guard case .bool(let value) = rawDefault(path) else {
            preconditionFailure("config schema default for \(path) is not a boolean")
        }
        return value
    }

    static func defaultInt(_ path: String) -> Int {
        guard case .int(let value) = rawDefault(path) else {
            preconditionFailure("config schema default for \(path) is not an integer")
        }
        return value
    }

    static func defaultDouble(_ path: String) -> Double {
        guard case .double(let value) = rawDefault(path) else {
            preconditionFailure("config schema default for \(path) is not a number")
        }
        return value
    }

    static func defaultStringArray(_ path: String) -> [String] {
        guard case .stringArray(let values) = rawDefault(path) else {
            preconditionFailure("config schema default for \(path) is not a string array")
        }
        return values
    }

    static func defaultSlots(_ path: String) -> [LayoutSlot] {
        guard case .layoutSection(let slots) = rawDefault(path) else {
            preconditionFailure("config schema default for \(path) is not a layout")
        }
        return slots
    }

    static func defaultEnum<T: RawRepresentable>(_ path: String) -> T where T.RawValue == String {
        guard case .string(let raw) = rawDefault(path), let value = T(rawValue: raw) else {
            preconditionFailure("config schema default for \(path) is not a valid enum value")
        }
        return value
    }

    // MARK: The table

    private static func buildKeys() -> [ConfigKey] {
        var rows: [ConfigKey] = []

        // Root
        rows += [
            int("version", .root, \Config.version, default: 1, range: .exactly(1),
                doc: "required config schema version (must be 1)"),
            string("theme", .root, \Config.theme, default: "opencode",
                doc: "opencode (Anomaly) | system (macOS menu bar) | carbonfox | <name of a [themes.<name>] table>"),
            enumeration("appearance", .root, \Config.appearance, default: .auto,
                doc: "auto | dark | light"),
        ]

        // Bar
        rows += [
            double("bar.height", .bar, \Config.bar.height, default: 28, range: .positive,
                doc: "Anomaly compact row; spaceman gaps.top: at least this, suggested height + 4"),
            enumeration("bar.displays", .bar, \Config.bar.displays, default: .all,
                doc: "all | main"),
            enumeration("bar.style", .bar, \Config.bar.style, default: .solid,
                doc: "solid (one bar + hairline) | pills (a box per module) | none"),
            double("bar.padding", .bar, \Config.bar.padding, default: 16, range: .nonNegative,
                doc: "left/right inset of the whole bar (Anomaly row_px)"),
            double("bar.gap", .bar, \Config.bar.gap, default: 16, range: .nonNegative,
                doc: "space between modules (4 pt grid)"),
            enumeration("bar.notch", .bar, \Config.bar.notch, default: .avoid,
                doc: "avoid | ignore"),
            string("bar.font", .bar, \Config.bar.font, default: "system",
                doc: "system (SF Pro, like the menu bar) | SF Mono | any installed font name"),
            double("bar.font_size", .bar, \Config.bar.fontSize, default: 13, range: .positive,
                doc: "macOS menu bar size"),
            enumeration("bar.font_weight", .bar, \Config.bar.fontWeight, default: .regular,
                doc: "regular | medium | semibold | bold; one weight for everything"),
            double("bar.icon_size", .bar, \Config.bar.iconSize, default: 16, range: .positive,
                doc: "Anomaly METRICS.icon"),
            bool("bar.blur", .bar, \Config.bar.blur, default: true,
                doc: "system blur behind a solid bar, like the menu bar"),
        ]

        // Pill
        rows += [
            double("pill.height", .pill, \Config.pill.height, default: 22, range: .positive,
                doc: "height of module boxes and the active-workspace capsule"),
            double("pill.radius", .pill, \Config.pill.radius, default: 6, range: .nonNegative,
                doc: "OpenCode radius.md"),
            double("pill.padding_x", .pill, \Config.pill.paddingX, default: 0, range: .nonNegative,
                doc: "left/right inset inside a pill"),
            bool("pill.border", .pill, \Config.pill.border, default: false,
                doc: "draw a 1 px border around pills"),
        ]

        // Layout
        rows += [
            layoutSection("layout.left", .layout, \Config.layout.left,
                default: [.module("workspaces"), .module("now_playing")],
                doc: "modules drawn on the left, in order; a nested array shares one pill, e.g. [\"cpu\", \"ram\"]"),
            layoutSection("layout.center", .layout, \Config.layout.center,
                default: [], doc: "modules drawn in the center (moved aside for a notch)"),
            layoutSection("layout.right", .layout, \Config.layout.right,
                default: [.module("front_app"), .module("cpu"), .module("ram"), .module("keyboard"), .module("focus"), .module("wifi"), .module("battery"), .module("clock"), .module("settings")],
                doc: "modules drawn on the right, in order"),
        ]

        // Modules: per-module keys, then common keys (§6.2). front_app uses `icon` as a bool-or-symbol key.
        for name in ModuleNames.all {
            rows += moduleKeys(name)
            rows += commonKeys(name)
        }

        // Theme token overrides ([themes.<name>])
        rows += [
            themeToken("bar_bg", doc: "bar background color (#RRGGBB or #RRGGBBAA, or { dark, light })"),
            themeToken("bar_border", doc: "bar hairline color"),
            themeToken("pill_bg", doc: "pill and error-badge background color"),
            themeToken("pill_bg_selected", doc: "active-workspace capsule background color"),
            themeToken("pill_bg_hover", doc: "deprecated alias for pill_bg_selected", legacy: true),
            themeToken("pill_rim", doc: "active-workspace capsule rim color"),
            themeToken("pill_border", doc: "pill border color"),
            themeToken("text", doc: "primary text and icon color"),
            themeToken("text_muted", doc: "secondary text and icon color"),
            themeToken("text_faint", doc: "tertiary text and icon color"),
            themeToken("accent", doc: "accent color"),
            themeToken("accent_text", doc: "accent ink for the active workspace label"),
            themeToken("on_accent", doc: "text color on top of accent fills"),
            themeToken("success", doc: "success status color"),
            themeToken("warning", doc: "warning status color"),
            themeToken("danger", doc: "danger status color"),
        ]

        return rows
    }

    private static func moduleKeys(_ name: String) -> [ConfigKey] {
        switch name {
        case "workspaces":
            return [
                enumeration("modules.workspaces.show", .module(name), \Config.modules.workspaces.show, default: .occupied,
                    doc: "occupied (+ active) | all"),
                stringArray("modules.workspaces.pinned", .module(name), \Config.modules.workspaces.pinned, default: [],
                    doc: "always shown even if empty, e.g. [\"1\",\"2\",\"3\",\"4\",\"5\"]"),
                boolOrEnumeration("modules.workspaces.app_icons", .module(name), \Config.modules.workspaces.appIcons, default: .active,
                    doc: "active | all | none   (true/false = all/none)"),
                int("modules.workspaces.max_icons", .module(name), \Config.modules.workspaces.maxIcons, default: 3,
                    range: .atLeast(0), doc: "maximum app icons drawn on the active workspace"),
                enumeration("modules.workspaces.label", .module(name), \Config.modules.workspaces.label, default: .id,
                    doc: "id | none"),
                enumeration("modules.workspaces.click", .module(name), \Config.modules.workspaces.click, default: .switch,
                    doc: "none | switch (mouse click on a workspace chip)"),
                bool("modules.workspaces.scroll", .module(name), \Config.modules.workspaces.scroll, default: true,
                    doc: "scroll wheel -> next/prev workspace"),
            ]
        case "front_app":
            return [
                row("modules.front_app.icon", .module(name), .boolOrString, default: .bool(false),
                    doc: "true = app icon before the name; or a string SF Symbol name",
                    get: { config in
                        if let symbol = config.modules.frontApp.common.icon { return .string(symbol) }
                        return .bool(config.modules.frontApp.icon)
                    },
                    set: { config, value in
                        switch value {
                        case .bool(let enabled):
                            config.modules.frontApp.icon = enabled
                            config.modules.frontApp.common.icon = nil
                        case .string(let symbol):
                            config.modules.frontApp.icon = true
                            config.modules.frontApp.common.icon = symbol
                        default:
                            break
                        }
                    }),
                int("modules.front_app.max_chars", .module(name), \Config.modules.frontApp.maxChars, default: 40,
                    range: .atLeast(1), doc: "truncate the app name after this many characters"),
            ]
        case "now_playing":
            return [
                stringArray("modules.now_playing.sources", .module(name), \Config.modules.nowPlaying.sources,
                    default: ["spotify", "music"], doc: "media sources to read: spotify, music"),
                string("modules.now_playing.format", .module(name), \Config.modules.nowPlaying.format,
                    default: "{artist} – {title}", doc: "track format: {artist}, {title}"),
                int("modules.now_playing.max_chars", .module(name), \Config.modules.nowPlaying.maxChars, default: 35,
                    range: .atLeast(1), doc: "truncate the track line after this many characters"),
                bool("modules.now_playing.hide_when_paused", .module(name), \Config.modules.nowPlaying.hideWhenPaused,
                    default: true, doc: "hide the module while playback is paused"),
            ]
        case "clock":
            return [
                string("modules.clock.format", .module(name), \Config.modules.clock.format, default: "%H:%M",
                    doc: "Clock and date in strftime format."),
                string("modules.clock.date", .module(name), \Config.modules.clock.date, default: "%a %d",
                    doc: "strftime date drawn first in `text_muted`; \"\" hides it; icon = \"calendar\" adds an icon"),
                enumeration("modules.clock.first_weekday", .module(name), \Config.modules.clock.firstWeekday, default: .locale,
                    doc: "first weekday of the popup month grid: locale | sunday | monday | ... | saturday"),
            ]
        case "cpu":
            return [
                string("modules.cpu.format", .module(name), \Config.modules.cpu.format, default: "CPU {value}%",
                    doc: "CPU line format: {value}"),
                double("modules.cpu.interval", .module(name), \Config.modules.cpu.interval, default: 10,
                    range: .positive, doc: "seconds between CPU samples"),
            ]
        case "ram":
            return [
                string("modules.ram.format", .module(name), \Config.modules.ram.format, default: "RAM {value}%",
                    doc: "RAM line format: {value}"),
                double("modules.ram.interval", .module(name), \Config.modules.ram.interval, default: 10,
                    range: .positive, doc: "seconds between RAM samples"),
            ]
        case "battery":
            return [
                string("modules.battery.format", .module(name), \Config.modules.battery.format, default: "{percent}%",
                    doc: "battery line format: {percent}"),
                double("modules.battery.low_threshold", .module(name), \Config.modules.battery.lowThreshold, default: 20,
                    range: .percentage, doc: "below this percent -> warning color"),
                double("modules.battery.critical_threshold", .module(name), \Config.modules.battery.criticalThreshold, default: 10,
                    range: .percentage, doc: "below this percent -> danger color"),
            ]
        case "wifi":
            return [
                enumeration("modules.wifi.show", .module(name), \Config.modules.wifi.show, default: .icon,
                    doc: "icon | icon+label   (label = \"online\"/\"offline\")"),
            ]
        case "separator":
            return [
                string("modules.separator.glyph", .module(name), \Config.modules.separator.glyph, default: "│",
                    doc: "literal glyph drawn as the separator"),
            ]
        case "focus":
            return [
                bool("modules.focus.enabled", .module(name), \Config.modules.focus.enabled, default: false,
                    doc: "enable the Focus indicator (reads ~/Library/DoNotDisturb/DB; needs Full Disk Access)"),
            ]
        case "keyboard":
            return [
                string("modules.keyboard.format", .module(name), \Config.modules.keyboard.format, default: "{short}",
                    doc: "input source format: {short} (US, ABC, RU) or {name}"),
                bool("modules.keyboard.hide_when_single", .module(name), \Config.modules.keyboard.hideWhenSingle, default: true,
                    doc: "hide when only one input source is enabled"),
            ]
        default:
            return []
        }
    }

    private static func commonKeys(_ name: String) -> [ConfigKey] {
        let section = ConfigSection.module(name)
        let base: WritableKeyPath<Config, CommonModuleConfig>
        switch name {
        case "workspaces": base = \Config.modules.workspaces.common
        case "front_app": base = \Config.modules.frontApp.common
        case "now_playing": base = \Config.modules.nowPlaying.common
        case "clock": base = \Config.modules.clock.common
        case "cpu": base = \Config.modules.cpu.common
        case "ram": base = \Config.modules.ram.common
        case "battery": base = \Config.modules.battery.common
        case "wifi": base = \Config.modules.wifi.common
        case "separator": base = \Config.modules.separator.common
        case "spacer": base = \Config.modules.spacer.common
        case "focus": base = \Config.modules.focus.common
        case "keyboard": base = \Config.modules.keyboard.common
        case "settings": base = \Config.modules.settings.common
        default: base = \Config.modules.spacer.common
        }
        let prefix = "modules.\(name)."
        var rows: [ConfigKey] = [
            optionalBool(prefix + "hidden", section, base.appending(path: \.hidden),
                doc: "hide this module"),
        ]
        // front_app declares `icon` itself (bool toggle or SF Symbol string).
        if name != "front_app" {
            rows.append(optionalString(prefix + "icon", section, base.appending(path: \.icon),
                doc: "SF Symbol name for the module icon"))
        }
        rows += [
            optionalString(prefix + "icon_glyph", section, base.appending(path: \.iconGlyph),
                doc: "literal glyph used instead of an SF Symbol"),
            optionalString(prefix + "icon_font", section, base.appending(path: \.iconFont),
                doc: "font for icon_glyph, e.g. a Nerd Font"),
            optionalColor(prefix + "icon_color", section, base.appending(path: \.iconColor),
                doc: "icon color, #RRGGBB/#RRGGBBAA or { dark, light }"),
            optionalColor(prefix + "color", section, base.appending(path: \.color),
                doc: "text and icon color, #RRGGBB/#RRGGBBAA or { dark, light }"),
            optionalColor(prefix + "background", section, base.appending(path: \.background),
                doc: "module background color, #RRGGBB/#RRGGBBAA or { dark, light }"),
            optionalString(prefix + "font", section, base.appending(path: \.font),
                doc: "font name for this module"),
            optionalDouble(prefix + "font_size", section, base.appending(path: \.fontSize), range: .positive,
                doc: "font size for this module"),
            optionalEnumeration(prefix + "font_weight", section, base.appending(path: \.fontWeight),
                doc: "regular | medium | semibold | bold"),
            optionalDouble(prefix + "padding_x", section, base.appending(path: \.paddingX), range: .nonNegative,
                doc: "left/right inset inside this module"),
            optionalOnClick(prefix + "on_click", section, base.appending(path: \.onClick),
                doc: "click action: default | none | open <app bundle id | file path | URL>"),
        ]
        return rows
    }
}
