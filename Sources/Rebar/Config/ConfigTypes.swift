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
    var height: Double = 28
    var displays: BarDisplays = .all
    var style: BarStyle = .solid
    var padding: Double = 16
    var gap: Double = 16
    var notch: NotchMode = .avoid
    var font: String = "system"
    var fontSize: Double = 13
    var fontWeight: FontWeight = .regular
    var iconSize: Double = 16
    /// System blur behind a `solid` bar, like the macOS menu bar.
    var blur: Bool = true
}

struct PillConfig: Sendable, Equatable {
    var height: Double = 22
    var radius: Double = 6
    var paddingX: Double = 0
    var border: Bool = false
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
    var left: [LayoutSlot] = [
        .module("workspaces"), .module("now_playing"),
    ]
    var center: [LayoutSlot] = []
    var right: [LayoutSlot] = [
        .module("front_app"), .module("cpu"), .module("ram"), .module("wifi"), .module("battery"), .module("clock"),
    ]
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
    var show: WorkspacesShow = .occupied
    var pinned: [String] = []
    var appIcons: WorkspacesAppIcons = .active
    var maxIcons: Int = 3
    var label: WorkspacesLabel = .id
    var click: WorkspacesClick = .none
    var scroll: Bool = false
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct FrontAppConfig: Sendable, Equatable {
    var icon: Bool = false
    var maxChars: Int = 40
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct NowPlayingConfig: Sendable, Equatable {
    var sources: [String] = ["spotify", "music"]
    var format: String = "{artist} – {title}"
    var maxChars: Int = 35
    var hideWhenPaused: Bool = true
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct ClockConfig: Sendable, Equatable {
    var format: String = "%H:%M"
    /// Drawn before `format` in `text_muted`; empty hides it.
    var date: String = "%a %d"
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct CpuConfig: Sendable, Equatable {
    var format: String = "CPU {value}%"
    var interval: Double = 10
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct RamConfig: Sendable, Equatable {
    var format: String = "RAM {value}%"
    var interval: Double = 10
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct BatteryConfig: Sendable, Equatable {
    var format: String = "{percent}%"
    var lowThreshold: Double = 20
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct WifiConfig: Sendable, Equatable {
    var show: WifiShow = .icon
    var common: CommonModuleConfig = CommonModuleConfig()
}

struct SeparatorConfig: Sendable, Equatable {
    var glyph: String = "│"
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
    var version: Int = 1
    var theme: String = "opencode"
    var appearance: Appearance = .auto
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
