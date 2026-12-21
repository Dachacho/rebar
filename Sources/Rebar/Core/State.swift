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

/// Identity of one spaceman physical window (`PhysicalWindowId` in spaceman
/// `src/model.rs`: `{ app: { pid, launched_at }, window_id }`). `windowID` and
/// `launchedAt` stay optional because older state files/tests omit them.
struct WorkspaceWindowIdentity: Sendable, Equatable, Hashable {
    var pid: Int32
    var launchedAt: Int64?
    var windowID: Int?

    func matches(_ other: WorkspaceWindowIdentity) -> Bool {
        guard pid == other.pid else { return false }
        if let launchedAt, let otherLaunchedAt = other.launchedAt, launchedAt != otherLaunchedAt { return false }
        if let windowID, let otherWindowID = other.windowID, windowID != otherWindowID { return false }
        return true
    }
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
    /// Workspace ids whose focused window is floating (`square.on.square` indicator).
    var floating: Set<String> = []
    /// Raw workspaces with any floating window (used by the state-file fast path/fallback).
    var floatingCandidates: Set<String> = []
    /// Focused physical window from `debug.focused`; kept for fast-path floating matching.
    var focusedWindow: WorkspaceWindowIdentity? = nil
    /// True when `debug` included a `focused` key (so an empty `floating` means focused-tiled, not unknown).
    var hasFocusInfo: Bool = false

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
