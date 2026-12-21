import Foundation
import Testing
@testable import Rebar

private let configSpecExample = """
version = 1

theme = "opencode"        # opencode (Anomaly) | system (macOS menu bar) | <name of a [themes.<name>] table>
appearance = "auto"       # auto | dark | light

[bar]
height   = 28             # Anomaly compact row; spaceman gaps.top: at least this, suggested height + 4
displays = "all"          # all | main
style    = "solid"        # solid (one bar + hairline) | pills (a box per module) | none
padding  = 16             # left/right inset of the whole bar (Anomaly row_px)
gap      = 16             # space between modules (4 pt grid)
notch    = "avoid"        # avoid | ignore
font      = "system"      # system (SF Pro, like the menu bar) | SF Mono | any installed font name
font_size = 13            # macOS menu bar size
font_weight = "regular"   # regular | medium | semibold | bold; one weight for everything
icon_size = 16            # Anomaly METRICS.icon
blur      = true          # system blur behind a solid bar, like the menu bar

# Module boxes (style = "pills") and the active-workspace capsule.
[pill]
height    = 22
radius    = 6               # OpenCode radius.md
padding_x = 0               # style = "pills" uses 8 (and bar.gap 8) until you set them
border    = false

# Order is left-to-right as drawn. A nested array = several modules sharing one pill.
# Also available: "separator", "spacer", "focus", and "custom.<id>" for a [modules.custom.<id>] slot.
# A nested array shares one pill, e.g. ["cpu", "ram"].
[layout]
left   = ["workspaces", "now_playing"]
center = []
right  = ["front_app", "cpu", "ram", "focus", "wifi", "battery", "clock", "settings"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1","2","3","4","5"]
app_icons = "all"         # all | active | none   (true/false = all/none)
max_icons = 1             # most app icons per workspace; fewer when space runs out
label     = "id"          # id | none
click     = "switch"      # none | switch
scroll    = true          # scroll wheel → next/prev

[modules.front_app]
icon      = false         # true = app icon before the name
max_chars = 40

[modules.now_playing]
sources   = ["spotify", "music"]
format    = "{artist} – {title}"
max_chars = 35
hide_when_paused = true
icon      = "music.note"

[modules.clock]
format = "%H:%M"          # strftime, drawn in `text`
date   = "%a %d"          # strftime, drawn first in `text_muted`; "" hides it; icon = "calendar" adds an icon
first_weekday = "locale"  # locale (system) | monday | sunday | tuesday | wednesday | thursday | friday | saturday

[modules.cpu]
format   = "CPU {value}%"
interval = 10

[modules.ram]
format   = "RAM {value}%"
interval = 10

[modules.battery]
format             = "{percent}%"
low_threshold      = 20   # below this → warning color
critical_threshold = 10   # below this → danger color

[modules.wifi]
show = "icon"             # icon | icon+label   (label = "online"/"offline")

[modules.focus]
enabled = false           # off by default: Focus database needs Full Disk Access

[modules.separator]
glyph = "│"

[modules.settings]
# on_click = "default"    # any module: default | none | open <bundle id | file path | URL>
# slider.horizontal.3 at icon_size; text_faint, hover → text; click opens settings

# Custom push slots (SPEC §14.7): define [modules.custom.<id>] and name it "custom.<id>" in [layout].
# [modules.custom.status]
# icon = "circle.fill"
# format = "{text}"       # {text} is replaced by the value pushed with `rebar set`
# private = false         # hidden in privacy mode

# Context rules (SPEC §14.8): evaluated in order; all keys in `when` must match.
# [[rules]]
# when = { power = "battery" }
# hide = ["cpu", "ram"]
"""

private func configPair(_ dark: String, _ light: String? = nil) -> ColorPair {
    ColorPair(dark: RGBA(hex: dark) ?? .clear, light: RGBA(hex: light ?? dark) ?? .clear)
}

private func configDecodeFailure(_ source: String, path: String? = nil) -> ConfigError? {
    do {
        _ = try ConfigLoader.decode(source, path: path)
        return nil
    } catch {
        return error
    }
}

@Test func configLoaderDecodesSpecExample() throws {
    let config = try ConfigLoader.decode(configSpecExample)
    let expected = Config(
        modules: ModuleConfigs(
            nowPlaying: NowPlayingConfig(common: CommonModuleConfig(icon: "music.note")),
            settings: SettingsConfig()
        )
    )
    #expect(config == expected)
    #expect(config.theme == "opencode")
    #expect(config.appearance == .auto)
    #expect(config.layout.left == [.module("workspaces"), .module("now_playing")])
    #expect(config.layout.center.isEmpty)
    #expect(config.layout.right == [.module("front_app"), .module("cpu"), .module("ram"), .module("focus"), .module("wifi"), .module("battery"), .module("clock"), .module("settings")])
    #expect(config.modules.workspaces == WorkspacesConfig())
    #expect(config.modules.workspaces.click == .switch)
    #expect(config.modules.workspaces.scroll == true)
    #expect(config.modules.settings == SettingsConfig())
    #expect(config.modules.frontApp == FrontAppConfig())
    #expect(config.modules.nowPlaying.sources == ["spotify", "music"])
    #expect(config.modules.nowPlaying.format == "{artist} – {title}")
    #expect(config.modules.nowPlaying.maxChars == 35)
    #expect(config.modules.nowPlaying.hideWhenPaused)
    #expect(config.modules.nowPlaying.common.icon == "music.note")
    #expect(config.modules.clock.format == "%H:%M")
    #expect(config.modules.clock.date == "%a %d")
    #expect(config.modules.clock.common.icon == nil)
    #expect(config.modules.cpu.format == "CPU {value}%")
    #expect(config.modules.cpu.interval == 10)
    #expect(config.modules.ram.format == "RAM {value}%")
    #expect(config.modules.battery.lowThreshold == 20)
    #expect(config.modules.wifi.show == .icon)
    #expect(!config.modules.focus.enabled)
    #expect(config.modules.custom.isEmpty)
    #expect(config.modules.separator.glyph == "│")
    #expect(config.themes.isEmpty)
}

@Test func defaultLayoutIncludesWifi() throws {
    let config = Config()
    let expected: [LayoutSlot] = [
        .module("front_app"), .module("cpu"), .module("ram"),
        .module("focus"), .module("wifi"), .module("battery"), .module("clock"),
        .module("settings"),
    ]
    #expect(config.layout.right == expected)
    let serialized = ConfigSerializer.toTOML(config)
    #expect(serialized.contains("right = [\"front_app\", \"cpu\", \"ram\", \"focus\", \"wifi\", \"battery\", \"clock\", \"settings\"]"))
    #expect(try ConfigLoader.decode(serialized).layout == config.layout)
}

@Test func configLoaderMergesPartialSectionsAndDecodesEnums() throws {
    let partial = try ConfigLoader.decode("""
    version = 1
    appearance = "dark"
    [bar]
    height = 40
    font_weight = "semibold"
    [pill]
    border = true
    """)
    #expect(partial.appearance == .dark)
    #expect(partial.bar.height == 40)
    #expect(partial.bar.style == .solid)
    #expect(partial.bar.fontWeight == .semibold)
    #expect(partial.pill.border)
    #expect(partial.pill.radius == 6)
    #expect(partial.layout == LayoutConfig())
    #expect(partial.modules == ModuleConfigs())

    let enums = try ConfigLoader.decode("""
    version = 1
    appearance = "light"
    [bar]
    displays = "main"
    style = "solid"
    notch = "ignore"
    font_weight = "bold"
    [modules.workspaces]
    show = "all"
    label = "none"
    click = "switch"
    [modules.wifi]
    show = "icon+label"
    """)
    #expect(enums.appearance == .light)
    #expect(enums.bar.displays == .main)
    #expect(enums.bar.style == .solid)
    #expect(enums.bar.notch == .ignore)
    #expect(enums.bar.fontWeight == .bold)
    #expect(enums.modules.workspaces.show == .all)
    #expect(enums.modules.workspaces.label == .none)
    #expect(enums.modules.workspaces.click == .switch)
    #expect(enums.modules.wifi.show == .iconLabel)
}

@Test func configLoaderDecodesCommonModuleKeys() throws {
    let config = try ConfigLoader.decode("""
    version = 1
    [modules.clock]
    hidden = true
    icon = "calendar"
    icon_glyph = "C"
    icon_font = "Nerd"
    icon_color = "#112233"
    color = { dark = "#ffffff", light = "#000000" }
    background = "#00000080"
    font = "Menlo"
    font_size = 12
    padding_x = 4
    """)
    let common = config.modules.clock.common
    #expect(common.hidden == true)
    #expect(common.icon == "calendar")
    #expect(common.iconGlyph == "C")
    #expect(common.iconFont == "Nerd")
    #expect(common.iconColor == configPair("#112233"))
    #expect(common.color == configPair("#ffffff", "#000000"))
    #expect(common.background == configPair("#00000080"))
    #expect(common.font == "Menlo")
    #expect(common.fontSize == 12)
    #expect(common.paddingX == 4)
    #expect(config.modules.clock.format == ClockConfig().format)
}
