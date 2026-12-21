import Foundation
import os

/// Well-known paths and notification names.
enum RebarPaths {
    static var homeDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    /// `~/Library/Application Support/Spaceman` (read-only for rebar).
    static var spacemanSupportDirectory: URL {
        homeDirectory.appending(path: "Library/Application Support/Spaceman")
    }

    /// `~/.config/rebar/config.toml`, overridden by `$REBAR_CONFIG`.
    static var configURL: URL {
        if let override = ProcessInfo.processInfo.environment["REBAR_CONFIG"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        return homeDirectory.appending(path: ".config/rebar/config.toml")
    }

    /// Human-readable config path (`~/.config/rebar/config.toml` or the override).
    static var configDisplayPath: String {
        if let override = ProcessInfo.processInfo.environment["REBAR_CONFIG"], !override.isEmpty {
            return (override as NSString).abbreviatingWithTildeInPath
        }
        return "~/.config/rebar/config.toml"
    }

    /// Spaceman's `config.toml` (`SPACEMAN_CONFIG` override, matching spaceman
    /// `src/config/paths.rs:38-42`). Read-only for rebar.
    static var spacemanConfigURL: URL {
        if let override = ProcessInfo.processInfo.environment["SPACEMAN_CONFIG"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        return spacemanSupportDirectory.appending(path: "config.toml")
    }

    /// Rendered snapshot of an active Focus mode. The database lives under TCC
    /// (Full Disk Access); see decisions 41 and SPEC §13.
    static var focusDBDirectoryURL: URL {
        homeDirectory.appending(path: "Library/DoNotDisturb/DB")
    }

    static var focusAssertionsURL: URL {
        focusDBDirectoryURL.appending(path: "Assertions.json")
    }

    static var focusModeConfigurationsURL: URL {
        focusDBDirectoryURL.appending(path: "ModeConfigurations.json")
    }

    /// Unix socket for `rebar set` / `rebar get` (SPEC §14.7).
    static var controlSocketURL: URL {
        homeDirectory.appending(path: "Library/Caches/rebar/rebar.sock")
    }

    static var controlSocketDisplayPath: String {
        "~/Library/Caches/rebar/rebar.sock"
    }

    /// Pid file written by the running bar; read by `rebar bench` / `doctor`.
    static var pidFileURL: URL {
        homeDirectory.appending(path: "Library/Caches/rebar/bar.pid")
    }

    /// Distributed notification posted by `rebar reload`.
    static let reloadNotificationName = "com.rebar.reload"
    /// Hook for the settings window (milestone 12) and privacy mode (milestone 11).
    static let openSettingsNotificationName = "com.rebar.openSettings"
    static let privacyModeNotificationName = "com.rebar.privacyMode"

    /// Directory for user LaunchAgent plist installed by `rebar service install`.
    static var launchAgentURL: URL {
        homeDirectory.appending(path: "Library/LaunchAgents/com.rebar.bar.plist")
    }
}

enum Log {
    static let app = Logger(subsystem: "com.rebar", category: "app")
    static let config = Logger(subsystem: "com.rebar", category: "config")
    static let spaceman = Logger(subsystem: "com.rebar", category: "spaceman")
    static let render = Logger(subsystem: "com.rebar", category: "render")
    static let sources = Logger(subsystem: "com.rebar", category: "sources")
    static let cli = Logger(subsystem: "com.rebar", category: "cli")
    static let settings = Logger(subsystem: "com.rebar", category: "settings")
    static let control = Logger(subsystem: "com.rebar", category: "control")
}
