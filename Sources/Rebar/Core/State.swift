import Foundation

// MARK: - Domain state published by sources

struct FrontAppInfo: Sendable, Equatable {
    var name: String
    var bundleID: String?
    var pid: Int32
}

struct NowPlayingInfo: Sendable, Equatable {
    var source: String
    var artist: String?
    var title: String?
    var isPlaying: Bool
}

struct BatteryInfo: Sendable, Equatable {
    var percent: Double
    var isPresent: Bool
    var isCharging: Bool
    /// True while plugged into AC (or on a desktop with no battery); drives `power` rules.
    var isOnAC: Bool = false
}

struct NetworkInfo: Sendable, Equatable {
    var isConnected: Bool
    var rssi: Int?
}

typealias WorkspaceID = String

enum Direction: Sendable, Equatable {
    case next
    case prev
}

struct WorkspaceApp: Sendable, Equatable, Hashable {
    var pid: Int32
    var launchedAt: Int64?
}

struct WorkspaceEntry: Sendable, Equatable {
    var id: String
    var apps: [WorkspaceApp]
}

/// Active workspace for one connected display (by CGDisplay UUID).
struct DisplayWorkspaceStatus: Sendable, Equatable {
    var displayUUID: String
    var activeWorkspace: String?
}

/// Immutable snapshot produced by `SpacemanProvider`.
struct WorkspaceSnapshot: Sendable, Equatable {
    var available: Bool = false
    var paused: Bool = false
    /// Workspaces `1`–`10` that have at least one window, with their apps.
    var occupied: [WorkspaceEntry] = []
    /// One entry per connected display.
    var displays: [DisplayWorkspaceStatus] = []
    /// `status.last_error` (SPEC §14.2, anomalyco/spaceman PR #695). Nil when spaceman reports none.
    var lastError: String? = nil

    static let unavailable = WorkspaceSnapshot()
}

struct SystemSample: Sendable, Equatable {
    var cpuPercent: Double?
    var ramPercent: Double?
}

/// Active Focus mode (decision 41). Only present when a Focus is on.
struct FocusInfo: Sendable, Equatable {
    var modeIdentifier: String?
    var name: String?
    var symbol: String?
}

/// Everything the modules need to render one frame.
struct BarState: Sendable, Equatable {
    var workspace: WorkspaceSnapshot = .unavailable
    /// Spaceman's `settings.workspace_order`: listed first, in this order.
    var workspaceOrder: [WorkspaceID] = []
    var frontApp: FrontAppInfo?
    var nowPlaying: NowPlayingInfo?
    var cpuPercent: Double?
    var ramPercent: Double?
    var battery: BatteryInfo?
    var network: NetworkInfo = NetworkInfo(isConnected: false, rssi: nil)
    var focus: FocusInfo?
    var custom: [String: CustomModuleValue] = [:]
    /// Privacy mode hides now playing, the front app name, workspace app icons, and private custom modules.
    var privacyMode: Bool = false
    /// Alias kept for privacy/rules call sites.
    var customModules: [String: CustomModuleValue] {
        get { custom }
        set { custom = newValue }
    }
}

/// Identity of a display, as used by the renderer and modules.
struct DisplayInfo: Sendable, Equatable, Hashable {
    var uuid: String
    var name: String
    var isMain: Bool
    /// True for a built-in display (`CGDisplayIsBuiltin`), used by `display` rules.
    var isBuiltin: Bool = false
}
