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
    var themes: [String: ThemeOverrides] = [:]
}

/// Names of the modules that exist in v1 (SPEC §3 decision 6).
enum ModuleNames {
    static let all: [String] = [
        "workspaces", "front_app", "now_playing", "clock",
        "cpu", "ram", "battery", "wifi", "separator", "spacer",
    ]
}
