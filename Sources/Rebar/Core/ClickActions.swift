import AppKit
import Foundation

/// One module pill hit on a bar panel, in AppKit screen coordinates.
struct BarPillHit {
    var displayUUID: String
    var module: String
    var moduleRect: CGRect
    var barRect: CGRect
    var screenFrame: CGRect
    var scale: Double
}

/// Result of resolving a module click before it is performed.
enum ClickDestination: Sendable, Equatable {
    case popup(PopupKind)
    case open(String)
    case none
}

/// A validated `open <target>` target (SPEC §14.1).
enum ClickTarget: Sendable, Equatable {
    case url(URL)
    case bundleID(String)

    static func parse(_ raw: String) -> ClickTarget? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            return .url(URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath))
        }
        if let colon = trimmed.firstIndex(of: ":") {
            let scheme = String(trimmed[..<colon])
            let validScheme = !scheme.isEmpty && scheme.allSatisfy { character in
                character.isASCII && (character.isLetter || character.isNumber || character == "+" || character == "-" || character == ".")
            }
            if validScheme, let url = URL(string: trimmed), url.scheme != nil {
                return .url(url)
            }
            // A colon in an otherwise path-like string is still not a valid URL.
            if trimmed.contains("/") { return .url(URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)) }
            return nil
        }
        if trimmed.contains("/") {
            return .url(URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath))
        }
        return .bundleID(trimmed)
    }
}

/// Maps a module name plus its optional `on_click` to an action (SPEC §14.1).
enum ModuleClickResolver {
    static let wifiSettingsTarget = "x-apple.systempreferences:com.apple.wifi-settings-extension"
    static let focusSettingsTarget = "x-apple.systempreferences:com.apple.Focus-Settings.extension"
    static let keyboardSettingsTarget = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    static func destination(module: String, action: ModuleClickAction?) -> ClickDestination {
        switch action ?? .defaultAction {
        case .none:
            return .none
        case .open(let target):
            return .open(target)
        case .defaultAction:
            return defaultDestination(for: module)
        }
    }

    /// Default actions: clock/cpu/ram/battery open popups; wifi/focus/keyboard open
    /// their System Settings pane; everything else does nothing.
    static func defaultDestination(for module: String) -> ClickDestination {
        switch module {
        case "clock": return .popup(.clock)
        case "cpu": return .popup(.cpu)
        case "ram": return .popup(.ram)
        case "battery": return .popup(.battery)
        case "wifi": return .open(wifiSettingsTarget)
        case "focus": return .open(focusSettingsTarget)
        case "keyboard": return .open(keyboardSettingsTarget)
        default: return .none
        }
    }
}

/// Opens `on_click` targets with NSWorkspace only; never a shell or spawned process.
@MainActor
enum ClickOpener {
    @discardableResult
    static func open(target: String) -> Bool {
        guard let parsed = ClickTarget.parse(target) else {
            Log.app.error("on_click target is not a valid URL, path, or bundle id: \(target, privacy: .public)")
            return false
        }
        switch parsed {
        case .url(let url):
            return NSWorkspace.shared.open(url)
        case .bundleID(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                Log.app.error("on_click bundle id not found: \(bundleID, privacy: .public)")
                return false
            }
            return NSWorkspace.shared.open(url)
        }
    }

    static func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.open(url)
        } else {
            let fallback = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
            NSWorkspace.shared.open(fallback)
        }
    }
}
