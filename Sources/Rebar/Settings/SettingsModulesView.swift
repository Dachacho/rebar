import AppKit
import Foundation

/// Display names and icons for modules, shared by Layout, Modules and Rules.
enum SettingsModuleCatalog {
    static func title(_ name: String) -> String {
        switch name {
        case "workspaces": "Workspaces"
        case "front_app": "Front app"
        case "now_playing": "Now playing"
        case "clock": "Clock"
        case "cpu": "CPU"
        case "ram": "Memory"
        case "battery": "Battery"
        case "wifi": "Wi-Fi"
        case "separator": "Separator"
        case "spacer": "Spacer"
        case "focus": "Focus"
        case "settings": "Settings button"
        default: ModuleNames.isCustom(name) ? String(name.dropFirst("custom.".count)) : name
        }
    }

    static func symbol(_ name: String) -> String {
        switch name {
        case "workspaces": "square.split.2x1"
        case "front_app": "macwindow"
        case "now_playing": "music.note"
        case "clock": "clock"
        case "cpu": "cpu"
        case "ram": "memorychip"
        case "battery": "battery.75percent"
        case "wifi": "wifi"
        case "separator": "line.diagonal"
        case "spacer": "arrow.left.and.right"
        case "focus": "moon"
        case "settings": "slider.horizontal.3"
        default: "puzzlepiece.extension"
        }
    }
}

/// Modules: one card per module with the settings people change. Colours, fonts, icons and
/// click actions stay in config.toml (said once, in the caption).
@MainActor
final class SettingsModulesPage: SettingsPage {
    private static let configurable = [
        "workspaces", "front_app", "now_playing", "clock", "cpu", "ram", "battery", "wifi", "focus", "separator",
    ]

    init(model: SettingsConfigModel) {
        super.init(model: model, title: "Modules")
        let layout = model.config.layout
        let inBar = (layout.left + layout.center + layout.right).flatMap(\.names)
        let ordered = inBar.filter(Self.configurable.contains) + Self.configurable.filter { !inBar.contains($0) }
        for name in ordered {
            let rows = rows(for: name)
            guard !rows.isEmpty else { continue }
            let suffix = inBar.contains(name) ? "" : " · not in the bar"
            addSection(SettingsModuleCatalog.title(name) + suffix, rows: rows)
        }
        addCaption("Colours, fonts, icons and click actions for each module are set in config.toml.")
    }

    required init?(coder: NSCoder) { nil }

    private func rows(for name: String) -> [NSView] {
        let b = binder
        let m = ["modules", name]
        switch name {
        case "workspaces":
            return [
                SettingsRow("Show", control: b.choice(m + ["show"], [("occupied", "In use"), ("all", "All")], segmented: true)),
                SettingsRow("Always show", description: "Even when empty", control: b.list(m + ["pinned"], placeholder: "1, 2, 3")),
                SettingsRow("App icons", control: b.choice(
                    m + ["app_icons"], [("all", "All"), ("active", "Active"), ("none", "None")], segmented: true
                )),
                SettingsRow("Most app icons", control: b.number(m + ["max_icons"], min: 0, max: 12)),
                SettingsRow("Label", control: b.choice(m + ["label"], [("id", "Number"), ("none", "None")], segmented: true)),
                SettingsRow("Click", control: b.choice(m + ["click"], [("switch", "Switch"), ("none", "Nothing")], segmented: true)),
                SettingsRow("Scroll to switch", control: b.toggle(m + ["scroll"])),
            ]
        case "front_app":
            return [
                SettingsRow("App icon", control: b.toggle(m + ["icon"])),
                SettingsRow("Longest name", control: b.number(m + ["max_chars"], unit: "characters", min: 1, max: 200)),
            ]
        case "now_playing":
            return [
                SettingsRow("Format", description: "{artist} and {title}", control: b.text(m + ["format"])),
                SettingsRow("Longest line", control: b.number(m + ["max_chars"], unit: "characters", min: 1, max: 200)),
                SettingsRow("Hide when paused", control: b.toggle(m + ["hide_when_paused"])),
                SettingsRow("Players", control: b.list(m + ["sources"], placeholder: "spotify, music")),
            ]
        case "clock":
            return [
                SettingsRow("Time", description: "strftime, e.g. %H:%M", control: b.text(m + ["format"], width: 120)),
                SettingsRow("Date", description: "Drawn before the time; empty hides it", control: b.text(m + ["date"], width: 120)),
                SettingsRow("Week starts on", control: b.choice(m + ["first_weekday"], [
                    ("locale", "System"), ("monday", "Monday"), ("sunday", "Sunday"), ("saturday", "Saturday"),
                    ("tuesday", "Tuesday"), ("wednesday", "Wednesday"), ("thursday", "Thursday"), ("friday", "Friday"),
                ], segmented: false)),
            ]
        case "cpu", "ram":
            return [
                SettingsRow("Format", description: "{value} is the percentage", control: b.text(m + ["format"], width: 120)),
                SettingsRow("Update every", control: b.number(m + ["interval"], unit: "s", min: 1, max: 3600)),
            ]
        case "battery":
            return [
                SettingsRow("Format", description: "{percent} is the charge", control: b.text(m + ["format"], width: 120)),
                SettingsRow("Low below", control: b.number(m + ["low_threshold"], unit: "%", min: 0, max: 100)),
                SettingsRow("Critical below", control: b.number(m + ["critical_threshold"], unit: "%", min: 0, max: 100)),
            ]
        case "wifi":
            return [
                SettingsRow("Show", control: b.choice(m + ["show"], [("icon", "Icon"), ("icon+label", "Icon and label")], segmented: true)),
            ]
        case "focus":
            return [
                SettingsRow("Show Focus", description: "Needs Full Disk Access for rebar", control: b.toggle(m + ["enabled"])),
            ]
        case "separator":
            return [
                SettingsRow("Glyph", control: b.text(m + ["glyph"], width: SettingsMetrics.numberFieldW)),
            ]
        default:
            return []
        }
    }
}
