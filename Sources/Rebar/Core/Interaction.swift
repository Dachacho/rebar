import CoreGraphics
import Foundation

// MARK: - Click actions (SPEC §14.1)

/// What a left click on a module or workspace chip does.
enum ClickAction: Sendable, Equatable {
    case none
    /// `switch <id>` for a workspace chip.
    case switchWorkspace
    /// Module popup (host arrives in milestone 9).
    case popup
    /// Open the settings window (arrives in milestone 12, via notification hook).
    case openSettingsWindow
    /// Open an app bundle id, file path or URL with `NSWorkspace`.
    case open(String)
}

/// Resolves `on_click` and each module's own default action (SPEC §14.1).
enum ClickActionResolver {
    /// macOS System Settings deep links (permission-free URLs opened with `NSWorkspace`).
    static let wifiSettingsTarget = "x-apple.systempreferences:com.apple.wifi-settings-extension"
    static let focusSettingsTarget = "x-apple.systempreferences:com.apple.Focus-Settings.extension"

    static func defaultAction(for module: String, config: Config) -> ClickAction {
        switch module {
        case "workspaces":
            return config.modules.workspaces.click == .switch ? .switchWorkspace : .none
        case "wifi":
            return .open(wifiSettingsTarget)
        case "focus":
            return .open(focusSettingsTarget)
        case "clock", "cpu", "ram", "battery":
            return .popup
        case "settings":
            return .openSettingsWindow
        case "front_app", "now_playing", "separator", "spacer":
            return .none
        default:
            return .none
        }
    }

    static func apply(_ override: OnClickAction?, fallback: ClickAction) -> ClickAction {
        switch override {
        case nil:
            return fallback
        case .some(.none):
            return .none
        case .some(.open(let target)):
            return .open(target)
        case .some(.defaultAction):
            return fallback
        }
    }

    static func action(for module: String, config: Config) -> ClickAction {
        let common = commonConfig(for: module, config: config)
        return apply(common?.onClick, fallback: defaultAction(for: module, config: config))
    }

    /// A workspace chip's click action: `click` / `on_click` (same for every chip).
    static func workspaceChipAction(config: Config) -> ClickAction {
        let workspaces = config.modules.workspaces
        let fallback: ClickAction = workspaces.click == .switch ? .switchWorkspace : .none
        return apply(workspaces.common.onClick, fallback: fallback)
    }

    private static func commonConfig(for module: String, config: Config) -> CommonModuleConfig? {
        switch module {
        case "workspaces": return config.modules.workspaces.common
        case "front_app": return config.modules.frontApp.common
        case "now_playing": return config.modules.nowPlaying.common
        case "clock": return config.modules.clock.common
        case "cpu": return config.modules.cpu.common
        case "ram": return config.modules.ram.common
        case "battery": return config.modules.battery.common
        case "wifi": return config.modules.wifi.common
        case "separator": return config.modules.separator.common
        case "spacer": return config.modules.spacer.common
        case "settings": return config.modules.settings.common
        case "focus": return config.modules.focus.common
        default:
            guard module.hasPrefix("custom.") else { return nil }
            return config.modules.custom[String(module.dropFirst("custom.".count))]?.common
        }
    }
}

// MARK: - Scroll wheel stepping (SPEC §14.1)

/// Turns scroll-wheel deltas into workspace steps: one step per 40 pt of accumulated
/// normalized delta, at most one step per 120 ms. Natural scrolling is normalized so
/// the same physical gesture always moves the same way.
struct ScrollStepper: Sendable, Equatable {
    static let stepThreshold: Double = 40
    static let minimumInterval: Double = 0.12

    private var accumulated: Double = 0
    private var lastStepAt: Double?

    init() {}

    /// `deltaY` is `NSEvent.scrollingDeltaY`; `isInverted` is `isDirectionInvertedFromDevice`.
    /// Normalized positive (physical scroll up) → previous, negative (down) → next.
    mutating func add(deltaY: Double, isInverted: Bool, timestamp: Double) -> Direction? {
        guard deltaY.isFinite, deltaY != 0, timestamp.isFinite else { return nil }
        let normalized = isInverted ? -deltaY : deltaY
        accumulated += normalized
        guard abs(accumulated) >= Self.stepThreshold else { return nil }
        if let lastStepAt, timestamp - lastStepAt < Self.minimumInterval { return nil }
        let direction: Direction = accumulated > 0 ? .prev : .next
        accumulated -= direction == .prev ? Self.stepThreshold : -Self.stepThreshold
        lastStepAt = timestamp
        return direction
    }

    mutating func reset() {
        accumulated = 0
        lastStepAt = nil
    }
}

// MARK: - Hit regions

/// One clickable hoverable region in bar coordinates (origin bottom-left, y up).
struct BarHitRegion: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case workspaceChip(id: String)
        case module([String])
    }

    var kind: Kind
    var rect: CGRect
    var action: ClickAction
    var workspaceID: String?
    var hoverModules: Set<String>
}

// MARK: - Open targets

enum OpenTargetKind: Sendable, Equatable {
    case url(String)
    case file(String)
    case bundleID(String)
}

/// Classifies an `on_click = "open <target>"` argument without touching the filesystem.
enum OpenTarget {
    static func classify(_ raw: String) -> OpenTargetKind? {
        let target = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        if target.contains("://") || target.hasPrefix("x-apple.systempreferences:")
            || target.hasPrefix("file:") || target.hasPrefix("mailto:") {
            return .url(target)
        }
        let expanded = (target as NSString).expandingTildeInPath
        if target.hasPrefix("/") || target.hasPrefix("~") || target.hasPrefix("./") || target.contains("/") {
            return .file(expanded)
        }
        return .bundleID(target)
    }
}
