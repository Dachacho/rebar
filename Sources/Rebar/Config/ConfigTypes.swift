import Foundation

// MARK: - Enums (all raw values mirror the TOML strings in SPEC §6.1)

enum Appearance: String, Sendable, Equatable, CaseIterable {
    case auto
    case dark
    case light
}

enum BarDisplays: String, Sendable, Equatable, CaseIterable {
    case all
    case main
}

enum BarStyle: String, Sendable, Equatable, CaseIterable {
    case pills
    case solid
    case none
}

enum NotchMode: String, Sendable, Equatable, CaseIterable {
    case avoid
    case ignore
}

enum WorkspacesShow: String, Sendable, Equatable, CaseIterable {
    case occupied
    case all
}

enum WorkspacesLabel: String, Sendable, Equatable, CaseIterable {
    case id
    case none
}

/// Which workspaces show their app icons (`true`/`false` are accepted as `all`/`none`).
enum WorkspacesAppIcons: String, Sendable, Equatable, CaseIterable {
    case active
    case all
    case none
}

enum WorkspacesClick: String, Sendable, Equatable, CaseIterable {
    case none
    case `switch`
}

enum WifiShow: String, Sendable, Equatable, CaseIterable {
    case icon
    case iconLabel = "icon+label"
}

/// `on_click` common key (SPEC §14.1): the module's own action, nothing, or `open <target>`.
enum OnClickAction: Sendable, Equatable {
    case defaultAction
    case none
    case open(String)

    static var `default`: OnClickAction { .defaultAction }

    static func parse(_ raw: String) -> OnClickAction? {
        OnClickAction(rawValue: raw)
    }

    init?(rawValue raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "default" {
            self = .defaultAction
        } else if trimmed == "none" {
            self = .none
        } else if trimmed.hasPrefix("open ") {
            let target = trimmed.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else { return nil }
            self = .open(target)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .defaultAction: "default"
        case .none: "none"
        case .open(let target): "open \(target)"
        }
    }

    var tomlValue: String { rawValue }
}

typealias ModuleClickAction = OnClickAction

/// First column of the clock popup's month grid. `locale` follows the system calendar.
enum FirstWeekday: String, Sendable, Equatable, CaseIterable {
    case locale
    case sunday
    case monday
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday
}

// MARK: - Rules (SPEC §14.8)

enum PowerCondition: String, Sendable, Equatable, CaseIterable {
    case battery
    case ac
}

enum DisplayCondition: String, Sendable, Equatable, CaseIterable {
    case builtin
    case external
}

/// One `[[rules]]` entry's `when` table. Every set key must match; unset keys are ignored.
struct RuleCondition: Sendable, Equatable {
    var power: PowerCondition?
    var display: DisplayCondition?
    var app: String?
    var privacy: Bool?
}

/// Context rule evaluated in order; `hide` / `show` name modules (including `custom.<id>`).
struct Rule: Sendable, Equatable {
    var when: RuleCondition = RuleCondition()
    var hide: [String] = []
    var show: [String] = []
}

// MARK: - Bar / pill / layout

struct BarConfig: Sendable, Equatable {
    var height: Double = ConfigSchema.defaultDouble("bar.height")
    var displays: BarDisplays = ConfigSchema.defaultEnum("bar.displays")
    var style: BarStyle = ConfigSchema.defaultEnum("bar.style")
    var padding: Double = ConfigSchema.defaultDouble("bar.padding")
    var gap: Double = ConfigSchema.defaultDouble("bar.gap")
    var notch: NotchMode = ConfigSchema.defaultEnum("bar.notch")
    var font: String = ConfigSchema.defaultString("bar.font")
    var fontSize: Double = ConfigSchema.defaultDouble("bar.font_size")
    var fontWeight: FontWeight = ConfigSchema.defaultEnum("bar.font_weight")
    var iconSize: Double = ConfigSchema.defaultDouble("bar.icon_size")
    /// System blur behind a `solid` bar, like the macOS menu bar.
    var blur: Bool = ConfigSchema.defaultBool("bar.blur")
}

struct PillConfig: Sendable, Equatable {
    var height: Double = ConfigSchema.defaultDouble("pill.height")
    var radius: Double = ConfigSchema.defaultDouble("pill.radius")
    var paddingX: Double = ConfigSchema.defaultDouble("pill.padding_x")
    var border: Bool = ConfigSchema.defaultBool("pill.border")
}

enum LayoutSlot: Sendable, Equatable {
    case module(String)
    case group([String])

    var names: [String] {
        switch self {
        case .module(let name): [name]
        case .group(let names): names
        }
    }
}

struct LayoutConfig: Sendable, Equatable {
    var left: [LayoutSlot] = ConfigSchema.defaultSlots("layout.left")
    var center: [LayoutSlot] = ConfigSchema.defaultSlots("layout.center")
    var right: [LayoutSlot] = ConfigSchema.defaultSlots("layout.right")
}

// MARK: - Module configs

/// Keys accepted by every module table (SPEC §6.2). `nil` means "not set".
struct CommonModuleConfig: Sendable, Equatable {
    var hidden: Bool?
    var fontWeight: FontWeight?
    var icon: String?
    var iconGlyph: String?
    var iconFont: String?
    var iconColor: ColorPair?
    var color: ColorPair?
    var background: ColorPair?
    var font: String?
    var fontSize: Double?
    var paddingX: Double?
    var onClick: OnClickAction?
}

struct WorkspacesConfig: Sendable, Equatable {
    var show: WorkspacesShow = ConfigSchema.defaultEnum("modules.workspaces.show")
    var pinned: [String] = ConfigSchema.defaultStringArray("modules.workspaces.pinned")
    var appIcons: WorkspacesAppIcons = ConfigSchema.defaultEnum("modules.workspaces.app_icons")
    var maxIcons: Int = ConfigSchema.defaultInt("modules.workspaces.max_icons")
    var label: WorkspacesLabel = ConfigSchema.defaultEnum("modules.workspaces.label")
    var click: WorkspacesClick = ConfigSchema.defaultEnum("modules.workspaces.click")
    var scroll: Bool = ConfigSchema.defaultBool("modules.workspaces.scroll")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct FrontAppConfig: Sendable, Equatable {
    var icon: Bool = ConfigSchema.defaultBool("modules.front_app.icon")
    var maxChars: Int = ConfigSchema.defaultInt("modules.front_app.max_chars")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct NowPlayingConfig: Sendable, Equatable {
    var sources: [String] = ConfigSchema.defaultStringArray("modules.now_playing.sources")
    var format: String = ConfigSchema.defaultString("modules.now_playing.format")
    var maxChars: Int = ConfigSchema.defaultInt("modules.now_playing.max_chars")
    var hideWhenPaused: Bool = ConfigSchema.defaultBool("modules.now_playing.hide_when_paused")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct ClockConfig: Sendable, Equatable {
    var format: String = ConfigSchema.defaultString("modules.clock.format")
    /// Drawn before `format` in `text_muted`; empty hides it.
    var date: String = ConfigSchema.defaultString("modules.clock.date")
    /// First column of the popup's month grid; `.locale` follows the system calendar.
    var firstWeekday: FirstWeekday = ConfigSchema.defaultEnum("modules.clock.first_weekday")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct CpuConfig: Sendable, Equatable {
    var format: String = ConfigSchema.defaultString("modules.cpu.format")
    var interval: Double = ConfigSchema.defaultDouble("modules.cpu.interval")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct RamConfig: Sendable, Equatable {
    var format: String = ConfigSchema.defaultString("modules.ram.format")
    var interval: Double = ConfigSchema.defaultDouble("modules.ram.interval")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct BatteryConfig: Sendable, Equatable {
    var format: String = ConfigSchema.defaultString("modules.battery.format")
    var lowThreshold: Double = ConfigSchema.defaultDouble("modules.battery.low_threshold")
    /// Below this (and not charging) battery ink turns `danger`.
    var criticalThreshold: Double = ConfigSchema.defaultDouble("modules.battery.critical_threshold")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct WifiConfig: Sendable, Equatable {
    var show: WifiShow = ConfigSchema.defaultEnum("modules.wifi.show")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct SeparatorConfig: Sendable, Equatable {
    var glyph: String = ConfigSchema.defaultString("modules.separator.glyph")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct SpacerConfig: Sendable, Equatable {
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct SettingsConfig: Sendable, Equatable {
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct FocusConfig: Sendable, Equatable {
    /// Off by default: the only reliable in-process source is `~/Library/DoNotDisturb/DB`
    /// (Full Disk Access). Decision 42.
    var enabled: Bool = ConfigSchema.defaultBool("modules.focus.enabled")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct KeyboardConfig: Sendable, Equatable {
    var format: String = ConfigSchema.defaultString("modules.keyboard.format")
    var hideWhenSingle: Bool = ConfigSchema.defaultBool("modules.keyboard.hide_when_single")
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct CustomModuleConfig: Sendable, Equatable {
    var format: String = "{text}"
    var isPrivate: Bool = false
    var common: CommonModuleConfig = CommonModuleConfig()
}

/// Validation for `[modules.custom.<id>]` ids (decision 43).
enum CustomModuleID {
    static let maxLength = 64

    static func isValid(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= maxLength else { return false }
        let scalars = Array(id.unicodeScalars)
        guard let first = scalars.first, isAlphanumeric(first) else { return false }
        return scalars.allSatisfy { isAlphanumeric($0) || $0.value == 95 || $0.value == 45 }
    }

    private static func isAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.isASCII else { return false }
        return (scalar.value >= 48 && scalar.value <= 57)
            || (scalar.value >= 65 && scalar.value <= 90)
            || (scalar.value >= 97 && scalar.value <= 122)
    }
}

struct ModuleConfigs: Sendable, Equatable {
    var workspaces: WorkspacesConfig = WorkspacesConfig()
    var frontApp: FrontAppConfig = FrontAppConfig()
    var nowPlaying: NowPlayingConfig = NowPlayingConfig()
    var clock: ClockConfig = ClockConfig()
    var cpu: CpuConfig = CpuConfig()
    var ram: RamConfig = RamConfig()
    var battery: BatteryConfig = BatteryConfig()
    var wifi: WifiConfig = WifiConfig()
    var separator: SeparatorConfig = SeparatorConfig()
    var spacer: SpacerConfig = SpacerConfig()
    var focus: FocusConfig = FocusConfig()
    var keyboard: KeyboardConfig = KeyboardConfig()
    var settings: SettingsConfig = SettingsConfig()
    /// `[modules.custom.<id>]`, keyed by validated id (decision 43).
    var custom: [String: CustomModuleConfig] = [:]
}

// MARK: - Root config

struct Config: Sendable, Equatable {
    var version: Int = ConfigSchema.defaultInt("version")
    var theme: String = ConfigSchema.defaultString("theme")
    var appearance: Appearance = ConfigSchema.defaultEnum("appearance")
    var bar: BarConfig = BarConfig()
    var pill: PillConfig = PillConfig()
    var layout: LayoutConfig = LayoutConfig()
    var modules: ModuleConfigs = ModuleConfigs()
    var rules: [Rule] = []
    var themes: [String: ThemeOverrides] = [:]
}

/// Names of the modules that exist in v1 (SPEC §3 decision 6).
enum ModuleNames {
    static let all: [String] = [
        "workspaces", "front_app", "now_playing", "clock",
        "cpu", "ram", "battery", "wifi", "separator", "spacer",
        "focus", "keyboard", "settings",
    ]

    /// `custom.<id>` with a non-empty id.
    static func isCustom(_ name: String) -> Bool {
        guard name.hasPrefix("custom.") else { return false }
        return name.count > "custom.".count
    }

    static func isKnown(_ name: String) -> Bool {
        all.contains(name) || isCustom(name)
    }
}
