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

/// Selected keyboard input source plus the number of enabled sources.
struct KeyboardInfo: Sendable, Equatable {
    var shortName: String
    var name: String
    var enabledCount: Int
}

/// Everything the modules need to render one frame.
struct BarState: Sendable, Equatable {
    var workspace: WorkspaceSnapshot = .unavailable
    var frontApp: FrontAppInfo?
    var nowPlaying: NowPlayingInfo?
    var cpuPercent: Double?
    var ramPercent: Double?
    var battery: BatteryInfo?
    var network: NetworkInfo = NetworkInfo(isConnected: false, rssi: nil)
    var focus: FocusInfo?
    var keyboard: KeyboardInfo?
    var custom: [String: CustomModuleValue] = [:]
}

/// Identity of a display, as used by the renderer and modules.
struct DisplayInfo: Sendable, Equatable, Hashable {
    var uuid: String
    var name: String
    var isMain: Bool
}
