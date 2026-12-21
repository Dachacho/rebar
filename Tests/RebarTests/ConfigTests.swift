import Foundation
import Testing
@testable import Rebar

private let configSpecExample = """
version = 1
theme = "opencode"        # opencode (Anomaly) | system (macOS menu bar) | carbonfox | <name of a [themes.<name>] table>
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
padding_x = 0
border    = false

# Order is left-to-right as drawn. A nested array = several modules sharing one pill.
# Also available: "separator", "spacer", "focus", "keyboard", and "custom.<id>" for a [modules.custom.<id>] slot.
# A nested array shares one pill, e.g. ["cpu", "ram"].
[layout]
left   = ["workspaces", "now_playing"]
center = []
right  = ["front_app", "cpu", "ram", "keyboard", "focus", "wifi", "battery", "clock"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1","2","3","4","5"]
app_icons = "active"      # active | all | none   (true/false = all/none)
max_icons = 3
label     = "id"          # id | none
click     = "none"        # none | switch
scroll    = false         # scroll wheel → next/prev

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

[modules.cpu]
format   = "CPU {value}%"
interval = 10
[modules.ram]
format   = "RAM {value}%"
interval = 10
[modules.battery]
format        = "{percent}%"
low_threshold = 20        # below this → warning color
[modules.wifi]
show = "icon"             # icon | icon+label   (label = "online"/"offline")

[modules.keyboard]
format = "{short}"        # {short} = US, ABC, RU; {name} also available
hide_when_single = true   # hide when only one input source is enabled

[modules.focus]
enabled = false           # off by default: Focus database needs Full Disk Access

[modules.separator]
glyph = "│"

# Custom push slots (SPEC §14.7): define [modules.custom.<id>] and name it "custom.<id>" in [layout].
# [modules.custom.status]
# icon = "circle.fill"
# format = "{text}"       # {text} is replaced by the value pushed with `rebar set`
# private = false         # hidden in privacy mode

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
        modules: ModuleConfigs(nowPlaying: NowPlayingConfig(common: CommonModuleConfig(icon: "music.note")))
    )
    #expect(config == expected)
    #expect(config.theme == "opencode")
    #expect(config.appearance == .auto)
    #expect(config.layout.left == [.module("workspaces"), .module("now_playing")])
    #expect(config.layout.center.isEmpty)
    #expect(config.layout.right == [.module("front_app"), .module("cpu"), .module("ram"), .module("keyboard"), .module("focus"), .module("wifi"), .module("battery"), .module("clock")])
    #expect(config.modules.workspaces == WorkspacesConfig())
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
    #expect(config.modules.keyboard.format == "{short}")
    #expect(config.modules.keyboard.hideWhenSingle)
    #expect(!config.modules.focus.enabled)
    #expect(config.modules.custom.isEmpty)
    #expect(config.modules.separator.glyph == "│")
    #expect(config.themes.isEmpty)
}

@Test func defaultLayoutIncludesWifi() throws {
    let config = Config()
    let expected: [LayoutSlot] = [
        .module("front_app"), .module("cpu"), .module("ram"), .module("keyboard"),
        .module("focus"), .module("wifi"), .module("battery"), .module("clock"),
    ]
    #expect(config.layout.right == expected)
    let serialized = ConfigSerializer.toTOML(config)
    #expect(serialized.contains("right = [\"front_app\", \"cpu\", \"ram\", \"keyboard\", \"focus\", \"wifi\", \"battery\", \"clock\"]"))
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

@Test func configLoaderHandlesFrontAppIconKinds() throws {
    let toggle = try ConfigLoader.decode("version = 1\n[modules.front_app]\nicon = false\nmax_chars = 12\n")
    #expect(toggle.modules.frontApp.icon == false)
    #expect(toggle.modules.frontApp.maxChars == 12)
    #expect(toggle.modules.frontApp.common.icon == nil)
    let symbol = try ConfigLoader.decode("version = 1\n[modules.front_app]\nicon = \"app.fill\"\n")
    #expect(symbol.modules.frontApp.icon)
    #expect(symbol.modules.frontApp.common.icon == "app.fill")
    let bad = try #require(configDecodeFailure("version = 1\n[modules.front_app]\nicon = 3\n"))
    #expect(bad.kind == .validation)
    #expect(bad.line == 3)
}

@Test func configLoaderRejectsUnknownKeysAtKeyPosition() throws {
    let cases: [(source: String, line: Int, column: Int?, key: String)] = [
        ("version = 1\nbogus = true\n", 2, 1, "bogus"),
        ("version = 1\n[bar]\nheight = 36\ncolour = \"#fff\"\n", 4, 1, "colour"),
        ("version = 1\n[pill]\nwidth = 4\n", 3, 1, "width"),
        ("version = 1\n[layout]\nbottom = []\n", 3, 1, "bottom"),
        ("version = 1\n[modules.clock]\ntimezone = \"UTC\"\n", 3, 1, "timezone"),
        ("version = 1\n[modules.unknown]\nfoo = 1\n", 2, nil, "unknown"),
        ("version = 1\n[themes.mine]\nprimary = \"#ffffff\"\n", 3, 1, "primary"),
        ("version = 1\n[modules.clock]\ncolor = { dark = \"#ffffff\", light = \"#000000\", extra = \"#000000\" }\n", 3, nil, "extra"),
        ("version = 1\n[modules.clock.extra]\nvalue = 1\n", 2, nil, "extra"),
    ]
    for testCase in cases {
        let error = try #require(configDecodeFailure(testCase.source), "\(testCase.source)")
        #expect(error.kind == .validation)
        #expect(error.line == testCase.line)
        if let column = testCase.column { #expect(error.column == column) } else { #expect(error.column != nil) }
        #expect(error.message.contains(testCase.key))
    }
}

@Test func configLoaderRejectsInvalidEnumValuesAtKey() throws {
    let cases: [(source: String, line: Int, key: String)] = [
        ("version = 1\nappearance = \"dim\"\n", 2, "appearance"),
        ("version = 1\n[bar]\nstyle = \"glass\"\n", 3, "style"),
        ("version = 1\n[bar]\ndisplays = \"both\"\n", 3, "displays"),
        ("version = 1\n[bar]\nnotch = \"hide\"\n", 3, "notch"),
        ("version = 1\n[bar]\nfont_weight = \"thin\"\n", 3, "font_weight"),
        ("version = 1\n[bar]\nstyle = 1\n", 3, "style"),
        ("version = 1\n[modules.workspaces]\nshow = \"empty\"\n", 3, "show"),
        ("version = 1\n[modules.workspaces]\nlabel = \"name\"\n", 3, "label"),
        ("version = 1\n[modules.workspaces]\nclick = \"cycle\"\n", 3, "click"),
        ("version = 1\n[modules.wifi]\nshow = \"label\"\n", 3, "show"),
    ]
    for testCase in cases {
        let error = try #require(configDecodeFailure(testCase.source), "\(testCase.source)")
        #expect(error.kind == .validation)
        #expect(error.line == testCase.line)
        #expect(error.column == 1)
        #expect(error.message.contains(testCase.key))
    }
}

@Test func configLoaderRequiresVersionOne() throws {
    let missing = try #require(configDecodeFailure("theme = \"opencode\"\n"))
    #expect(missing.kind == .validation)
    #expect(missing.line == 1)
    #expect(missing.column == 1)
    let empty = try #require(configDecodeFailure(""))
    #expect(empty.kind == .validation)
    let wrong = try #require(configDecodeFailure("# comment\nversion = 2\n"))
    #expect(wrong.kind == .validation)
    #expect(wrong.line == 2)
    #expect(wrong.column == 1)
    let stringVersion = try #require(configDecodeFailure("version = \"1\"\n"))
    #expect(stringVersion.kind == .validation)
    #expect(stringVersion.line == 1)
    let floatVersion = try #require(configDecodeFailure("version = 1.0\n"))
    #expect(floatVersion.kind == .validation)
    #expect(floatVersion.line == 1)
}

@Test func configLoaderValidatesLayout() throws {
    let ok = try ConfigLoader.decode("""
    version = 1
    [layout]
    left = ["clock"]
    center = []
    right = [["cpu", "ram"], "spacer"]
    """)
    #expect(ok.layout.left == [.module("clock")])
    #expect(ok.layout.center == [])
    #expect(ok.layout.right == [.group(["cpu", "ram"]), .module("spacer")])

    let duplicate = try #require(configDecodeFailure("version = 1\n[layout]\nleft = [\"clock\", \"clock\"]\ncenter = []\nright = []\n"))
    #expect(duplicate.kind == .validation)
    #expect(duplicate.line == 3)
    #expect(duplicate.column == 18)
    #expect(duplicate.message.contains("duplicate"))

    let crossSection = try #require(configDecodeFailure("version = 1\n[layout]\nleft = [\"front_app\"]\n"))
    #expect(crossSection.kind == .validation)
    #expect(crossSection.message.contains("duplicate"))

    let unknown = try #require(configDecodeFailure("version = 1\n[layout]\nleft = [\"weather\"]\n"))
    #expect(unknown.kind == .validation)
    #expect(unknown.line == 3)
    #expect(unknown.column == 9)
    #expect(unknown.message.contains("weather"))

    let groupUnknown = try #require(configDecodeFailure("version = 1\n[layout]\nright = [[\"clock\", \"weather\"]]\n"))
    #expect(groupUnknown.kind == .validation)
    #expect(groupUnknown.line == 3)
    #expect(groupUnknown.message.contains("weather"))

    let emptyGroup = try #require(configDecodeFailure("version = 1\n[layout]\ncenter = [[]]\n"))
    #expect(emptyGroup.kind == .validation)
    #expect(emptyGroup.line == 3)

    let badEntry = try #require(configDecodeFailure("version = 1\n[layout]\ncenter = [1]\n"))
    #expect(badEntry.kind == .validation)
    let notArray = try #require(configDecodeFailure("version = 1\n[layout]\ncenter = \"clock\"\n"))
    #expect(notArray.kind == .validation)
}

@Test func configLoaderValidatesColors() throws {
    let plain = try ConfigLoader.decode("version = 1\n[modules.clock]\ncolor = \"#a1b2c3\"\n")
    #expect(plain.modules.clock.common.color == configPair("#a1b2c3"))
    let alpha = try ConfigLoader.decode("version = 1\n[modules.clock]\ncolor = \"#11223344\"\n")
    #expect(alpha.modules.clock.common.color == configPair("#11223344"))
    let two = try ConfigLoader.decode("version = 1\n[modules.clock]\ncolor = { dark = \"#111111\", light = \"#eeeeee\" }\n")
    #expect(two.modules.clock.common.color == configPair("#111111", "#eeeeee"))

    let failures = [
        "version = 1\n[modules.clock]\ncolor = \"#fff\"\n",
        "version = 1\n[modules.clock]\ncolor = \"112233\"\n",
        "version = 1\n[modules.clock]\ncolor = \"#12345g\"\n",
        "version = 1\n[modules.clock]\ncolor = 7\n",
        "version = 1\n[modules.clock]\ncolor = { dark = \"#111111\" }\n",
        "version = 1\n[modules.clock]\ncolor = { light = \"#111111\" }\n",
        "version = 1\n[modules.clock]\ncolor = { dark = \"nope\", light = \"#eeeeee\" }\n",
    ]
    for source in failures {
        let error = try #require(configDecodeFailure(source), "\(source)")
        #expect(error.kind == .validation)
        #expect(error.line == 3)
        #expect(error.column != nil)
    }
    let missing = try #require(configDecodeFailure("version = 1\n[modules.clock]\ncolor = { dark = \"#111111\" }\n"))
    #expect(missing.message.contains("light"))
    let invalidHex = try #require(configDecodeFailure("version = 1\n[modules.clock]\ncolor = \"#fff\"\n"))
    #expect(invalidHex.message.contains("#fff"))
}

@Test func configLoaderValidatesRangesAndTypes() throws {
    let failures = [
        "version = 1\n[bar]\nheight = 0\n", "version = 1\n[bar]\nheight = -4\n",
        "version = 1\n[bar]\nfont_size = 0\n", "version = 1\n[bar]\nicon_size = -1\n",
        "version = 1\n[bar]\npadding = -1\n", "version = 1\n[bar]\ngap = -1\n",
        "version = 1\n[bar]\nheight = \"36\"\n",
        "version = 1\n[pill]\nheight = 0\n", "version = 1\n[pill]\nradius = -1\n",
        "version = 1\n[pill]\npadding_x = -1\n", "version = 1\n[pill]\nborder = \"yes\"\n",
        "version = 1\n[modules.workspaces]\nmax_icons = -1\n", "version = 1\n[modules.workspaces]\nmax_icons = 2.5\n",
        "version = 1\n[modules.workspaces]\napp_icons = 1\n", "version = 1\n[modules.workspaces]\npinned = \"1\"\n",
        "version = 1\n[modules.workspaces]\npinned = [1, 2]\n",
        "version = 1\n[modules.front_app]\nmax_chars = 0\n",
        "version = 1\n[modules.now_playing]\nmax_chars = 0\n", "version = 1\n[modules.now_playing]\nsources = \"spotify\"\n",
        "version = 1\n[modules.now_playing]\nsources = [\"spotify\", 2]\n",
        "version = 1\n[modules.now_playing]\nhide_when_paused = \"no\"\n",
        "version = 1\n[modules.clock]\nformat = 5\n", "version = 1\n[modules.clock]\nhidden = \"yes\"\n",
        "version = 1\n[modules.cpu]\ninterval = 0\n", "version = 1\n[modules.cpu]\ninterval = -2.5\n",
        "version = 1\n[modules.ram]\ninterval = 0\n",
        "version = 1\n[modules.battery]\nlow_threshold = 101\n", "version = 1\n[modules.battery]\nlow_threshold = -1\n",
        "version = 1\n[modules.clock]\nfont_size = 0\n", "version = 1\n[modules.clock]\npadding_x = -1\n",
        "version = 1\n[modules.separator]\nglyph = 1\n",
    ]
    for source in failures {
        let error = try #require(configDecodeFailure(source), "\(source)")
        #expect(error.kind == .validation, "\(source)")
        #expect(error.line == 3, "\(source)")
        #expect(error.column != nil, "\(source)")
    }
    let ok = try ConfigLoader.decode("""
    version = 1
    [bar]
    height = 30.5
    font_size = 12.0
    [modules.cpu]
    interval = 2.5
    [modules.battery]
    low_threshold = 0
    [modules.workspaces]
    max_icons = 0
    """)
    #expect(ok.bar.height == 30.5)
    #expect(ok.bar.fontSize == 12)
    #expect(ok.modules.cpu.interval == 2.5)
    #expect(ok.modules.battery.lowThreshold == 0)
    #expect(ok.modules.workspaces.maxIcons == 0)
}
