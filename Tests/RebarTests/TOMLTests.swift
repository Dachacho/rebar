import Testing
@testable import Rebar

// SPEC §6.1 "Full example (this is also the default)", copied verbatim.
private let specExampleTOML = #"""
version = 1

theme = "opencode"        # opencode | carbonfox | <name of a [themes.<name>] table>
appearance = "auto"       # auto | dark | light

[bar]
height   = 36
displays = "all"          # all | main
style    = "pills"        # pills | solid | none   (solid = one full-width background)
padding  = 8              # left/right inset of the whole bar
gap      = 4              # space between pills
notch    = "avoid"        # avoid | ignore
font      = "SF Mono"
font_size = 13
font_weight = "medium"    # regular | medium | semibold | bold
icon_size = 13

[pill]
height    = 24
radius    = 6
padding_x = 8
border    = false

# Order is left-to-right as drawn. A nested array = several modules sharing one pill.
[layout]
left   = ["workspaces", "separator", "now_playing"]
center = ["front_app"]
right  = ["wifi", "battery", ["cpu", "ram"], "clock"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1","2","3","4","5"]
app_icons = true
max_icons = 3
label     = "id"          # id | none
click     = "none"        # none | switch
scroll    = false         # scroll wheel → next/prev

[modules.front_app]
icon      = true          # app icon before the name
max_chars = 40

[modules.now_playing]
sources   = ["spotify", "music"]
format    = "{artist} – {title}"
max_chars = 35
hide_when_paused = true
icon      = "music.note"

[modules.clock]
format = "%d/%m %H:%M"    # strftime
icon   = "calendar"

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

[modules.separator]
glyph = "│"
"""#

// SPEC §6.3 themes example, copied verbatim.
private let themeExampleTOML = #"""
[themes.mine]
bar_bg   = "#00000000"
pill_bg  = { dark = "#242424", light = "#fafafa" }
text     = { dark = "#fafafa", light = "#161616" }
accent   = "#3b5cf6"
"""#

private func parseRoot(_ source: String) throws -> TOMLTable {
    let value = try TOMLParser.parse(source)
    guard case .table(let table) = value.kind else {
        Issue.record("root value is not a table")
        return .empty
    }
    return table
}

private func table(_ value: TOMLValue?) -> TOMLTable? {
    guard let value, case .table(let table) = value.kind else { return nil }
    return table
}

private func stringArray(_ values: [(String, Int, Int)]) -> TOMLValue.Kind {
    .array(values.map { TOMLValue(kind: .string($0.0), position: TOMLPosition(line: $0.1, column: $0.2)) })
}

@Test func emptyAndCommentOnlySourcesParseToEmptyRoot() throws {
    for source in ["", "   \n\t\n", "# just a comment", "# one\n# two", "\n\n# three\n"] {
        let value = try TOMLParser.parse(source)
        #expect(value.position == TOMLPosition(line: 1, column: 1))
        #expect(value.kind == .table(.empty))
        #expect(value["missing"] == nil)
    }
    let root = try parseRoot("# c\n")
    #expect(root.entries.isEmpty)
    #expect(root.keyPositions.isEmpty)
}

@Test func parsesSpecExampleTopLevelAndBar() throws {
    let root = try parseRoot(specExampleTOML)
    #expect(root.entries["version"]?.kind == .integer(1))
    #expect(root.entries["version"]?.position == TOMLPosition(line: 1, column: 11))
    #expect(root.keyPositions["version"] == TOMLPosition(line: 1, column: 1))
    #expect(root.entries["theme"]?.kind == .string("opencode"))
    #expect(root.entries["theme"]?.position == TOMLPosition(line: 3, column: 9))
    #expect(root.entries["appearance"]?.kind == .string("auto"))
    #expect(root.entries["appearance"]?.position == TOMLPosition(line: 4, column: 14))
    #expect(root.keyPositions["bar"] == TOMLPosition(line: 6, column: 2))
    #expect(root.entries["bar"]?.position == TOMLPosition(line: 6, column: 2))
    #expect(Set(root.keyPositions.keys) == ["version", "theme", "appearance", "bar", "pill", "layout", "modules"])

    let bar = try #require(table(root.entries["bar"]))
    #expect(bar.entries.count == 10)
    #expect(bar.keyPositions["height"] == TOMLPosition(line: 7, column: 1))
    #expect(bar.keyPositions["icon_size"] == TOMLPosition(line: 16, column: 1))
    #expect(bar.entries["height"]?.kind == .integer(36))
    #expect(bar.entries["height"]?.position == TOMLPosition(line: 7, column: 12))
    #expect(bar.entries["displays"]?.kind == .string("all"))
    #expect(bar.entries["style"]?.kind == .string("pills"))
    #expect(bar.entries["padding"]?.kind == .integer(8))
    #expect(bar.entries["gap"]?.kind == .integer(4))
    #expect(bar.entries["notch"]?.kind == .string("avoid"))
    #expect(bar.entries["font"]?.kind == .string("SF Mono"))
    #expect(bar.entries["font_size"]?.kind == .integer(13))
    #expect(bar.entries["font_weight"]?.kind == .string("medium"))
    #expect(bar.entries["icon_size"]?.kind == .integer(13))
}

@Test func parsesSpecExamplePillLayoutAndModules() throws {
    let root = try parseRoot(specExampleTOML)

    let pill = try #require(table(root.entries["pill"]))
    #expect(pill.entries["height"]?.kind == .integer(24))
    #expect(pill.entries["radius"]?.kind == .integer(6))
    #expect(pill.entries["padding_x"]?.kind == .integer(8))
    #expect(pill.entries["border"]?.kind == .boolean(false))
    #expect(pill.entries["border"]?.position == TOMLPosition(line: 22, column: 13))
    #expect(pill.keyPositions["border"] == TOMLPosition(line: 22, column: 1))

    let layout = try #require(table(root.entries["layout"]))
    #expect(layout.entries["left"]?.kind == stringArray([
        ("workspaces", 26, 11), ("separator", 26, 25), ("now_playing", 26, 38),
    ]))
    #expect(layout.entries["left"]?.position == TOMLPosition(line: 26, column: 10))
    #expect(layout.entries["center"]?.kind == stringArray([("front_app", 27, 11)]))
    #expect(layout.entries["center"]?.position == TOMLPosition(line: 27, column: 10))
    guard let rightValue = layout.entries["right"], case .array(let right) = rightValue.kind else {
        Issue.record("layout.right is not an array")
        return
    }
    #expect(rightValue.position == TOMLPosition(line: 28, column: 10))
    #expect(right.count == 4)
    #expect(right[0].kind == .string("wifi") && right[0].position == TOMLPosition(line: 28, column: 11))
    #expect(right[1].kind == .string("battery") && right[1].position == TOMLPosition(line: 28, column: 19))
    #expect(right[2].kind == stringArray([("cpu", 28, 31), ("ram", 28, 38)]))
    #expect(right[2].position == TOMLPosition(line: 28, column: 30))
    #expect(right[3].kind == .string("clock") && right[3].position == TOMLPosition(line: 28, column: 46))

    #expect(root.keyPositions["modules"] == TOMLPosition(line: 30, column: 2))
    let modules = try #require(table(root.entries["modules"]))
    let modulePositions: [(String, Int)] = [
        ("workspaces", 30), ("front_app", 39), ("now_playing", 43), ("clock", 50),
        ("cpu", 54), ("ram", 58), ("battery", 62), ("wifi", 66), ("separator", 69),
    ]
    #expect(Set(modules.keyPositions.keys) == Set(modulePositions.map { $0.0 }))
    for (name, lineNumber) in modulePositions {
        #expect(modules.keyPositions[name] == TOMLPosition(line: lineNumber, column: 10), "\(name) header position")
        #expect(modules.entries[name] != nil, "\(name) table exists")
    }

    let workspaces = try #require(table(modules.entries["workspaces"]))
    #expect(workspaces.entries["show"]?.kind == .string("occupied"))
    #expect(workspaces.entries["pinned"]?.kind == .array([]))
    #expect(workspaces.entries["pinned"]?.position == TOMLPosition(line: 32, column: 13))
    #expect(workspaces.entries["app_icons"]?.kind == .boolean(true))
    #expect(workspaces.entries["max_icons"]?.kind == .integer(3))
    #expect(workspaces.entries["label"]?.kind == .string("id"))
    #expect(workspaces.entries["click"]?.kind == .string("none"))
    #expect(workspaces.entries["scroll"]?.kind == .boolean(false))

    let frontApp = try #require(table(modules.entries["front_app"]))
    #expect(frontApp.entries["icon"]?.kind == .boolean(true))
    #expect(frontApp.entries["max_chars"]?.kind == .integer(40))

    let nowPlaying = try #require(table(modules.entries["now_playing"]))
    #expect(nowPlaying.entries["sources"]?.kind == stringArray([("spotify", 44, 14), ("music", 44, 25)]))
    #expect(nowPlaying.entries["format"]?.kind == .string("{artist} – {title}"))
    #expect(nowPlaying.entries["format"]?.position == TOMLPosition(line: 45, column: 13))
    #expect(nowPlaying.entries["max_chars"]?.kind == .integer(35))
    #expect(nowPlaying.entries["hide_when_paused"]?.kind == .boolean(true))
    #expect(nowPlaying.entries["icon"]?.kind == .string("music.note"))
    #expect(nowPlaying.entries["icon"]?.position == TOMLPosition(line: 48, column: 13))

    let clock = try #require(table(modules.entries["clock"]))
    #expect(clock.entries["format"]?.kind == .string("%d/%m %H:%M"))
    #expect(clock.entries["format"]?.position == TOMLPosition(line: 51, column: 10))
    #expect(clock.entries["icon"]?.kind == .string("calendar"))

    let cpu = try #require(table(modules.entries["cpu"]))
    #expect(cpu.entries["format"]?.kind == .string("CPU {value}%"))
    #expect(cpu.entries["interval"]?.kind == .integer(10))
    #expect(cpu.entries["format"]?.position == TOMLPosition(line: 55, column: 12))

    let ram = try #require(table(modules.entries["ram"]))
    #expect(ram.entries["format"]?.kind == .string("RAM {value}%"))
    #expect(ram.entries["interval"]?.kind == .integer(10))
    #expect(ram.entries["interval"]?.position == TOMLPosition(line: 60, column: 12))

    let battery = try #require(table(modules.entries["battery"]))
    #expect(battery.entries["format"]?.kind == .string("{percent}%"))
    #expect(battery.entries["low_threshold"]?.kind == .integer(20))
    #expect(battery.entries["low_threshold"]?.position == TOMLPosition(line: 64, column: 17))

    let wifi = try #require(table(modules.entries["wifi"]))
    #expect(wifi.entries["show"]?.kind == .string("icon"))
    #expect(wifi.entries["show"]?.position == TOMLPosition(line: 67, column: 8))

    let separator = try #require(table(modules.entries["separator"]))
    #expect(separator.entries["glyph"]?.kind == .string("│"))
    #expect(separator.entries["glyph"]?.position == TOMLPosition(line: 70, column: 9))
}

@Test func parsesInlineTableThemeExample() throws {
    let root = try parseRoot(themeExampleTOML)
    #expect(root.keyPositions["themes"] == TOMLPosition(line: 1, column: 2))
    let themes = try #require(table(root.entries["themes"]))
    #expect(themes.keyPositions["mine"] == TOMLPosition(line: 1, column: 9))
    #expect(themes.entries["mine"]?.position == TOMLPosition(line: 1, column: 9))

    let mine = try #require(table(themes.entries["mine"]))
    #expect(mine.keyPositions["bar_bg"] == TOMLPosition(line: 2, column: 1))
    #expect(mine.entries["bar_bg"]?.kind == .string("#00000000"))
    #expect(mine.entries["bar_bg"]?.position == TOMLPosition(line: 2, column: 12))
    #expect(mine.entries["accent"]?.kind == .string("#3b5cf6"))
    #expect(mine.entries["accent"]?.position == TOMLPosition(line: 5, column: 12))

    let pillBg = try #require(table(mine.entries["pill_bg"]))
    #expect(mine.entries["pill_bg"]?.position == TOMLPosition(line: 3, column: 12))
    #expect(pillBg.keyPositions["dark"] == TOMLPosition(line: 3, column: 14))
    #expect(pillBg.keyPositions["light"] == TOMLPosition(line: 3, column: 32))
    #expect(pillBg.entries["dark"]?.kind == .string("#242424"))
    #expect(pillBg.entries["dark"]?.position == TOMLPosition(line: 3, column: 21))
    #expect(pillBg.entries["light"]?.kind == .string("#fafafa"))
    #expect(pillBg.entries["light"]?.position == TOMLPosition(line: 3, column: 40))

    let text = try #require(table(mine.entries["text"]))
    #expect(text.entries["dark"]?.kind == .string("#fafafa"))
    #expect(text.entries["light"]?.kind == .string("#161616"))
    #expect(text.keyPositions["dark"] == TOMLPosition(line: 4, column: 14))
    #expect(text.keyPositions["light"] == TOMLPosition(line: 4, column: 32))
}

@Test func commentsAreIgnoredOutsideStrings() throws {
    let source = #"""
    # leading comment [not.a.table] "not a string
    a = 1 # trailing
    [t] # header comment
    "k#ey" = "v#alue" # more
    b = [
      # comment inside array
      2, # and after
    ] # after array
    if = "contains # hash"
    """#
    let root = try parseRoot(source)
    #expect(root.entries["a"]?.kind == .integer(1))
    let t = try #require(table(root.entries["t"]))
    #expect(t.entries["k#ey"]?.kind == .string("v#alue"))
    #expect(t.entries["b"]?.kind == .array([TOMLValue(kind: .integer(2), position: TOMLPosition(line: 7, column: 3))]))
    #expect(t.entries["if"]?.kind == .string("contains # hash"))
}

@Test func crlfByteOrderMarkAndUnicodeColumns() throws {
    let root = try parseRoot("\u{FEFF}a = 1\r\nb = \"é\"\r\n")
    #expect(root.entries["a"]?.kind == .integer(1))
    #expect(root.entries["b"]?.kind == .string("é"))
    #expect(root.entries["b"]?.position == TOMLPosition(line: 2, column: 5))

    let unicode = try parseRoot("\"é\" = [1, 2]\n\"😀\" = true")
    #expect(unicode.keyPositions["é"] == TOMLPosition(line: 1, column: 1))
    #expect(unicode.entries["é"]?.position == TOMLPosition(line: 1, column: 7))
    #expect(unicode.keyPositions["😀"] == TOMLPosition(line: 2, column: 1))
    #expect(unicode.entries["😀"]?.position == TOMLPosition(line: 2, column: 7))
}

@Test func subscriptsAccessNestedTablesOnly() throws {
    let root = try parseRoot("a = 1\nt = { b = { c = 2 } }\n[s]\nk = 'v'")
    let rootValue = TOMLValue(kind: .table(root), position: TOMLPosition(line: 1, column: 1))
    #expect(rootValue["a"]?.kind == .integer(1))
    #expect(rootValue["t"]?["b"]?["c"]?.kind == .integer(2))
    #expect(rootValue["s"]?["k"]?.kind == .string("v"))
    #expect(rootValue["a"]?["x"] == nil)
    #expect(rootValue["missing"] == nil)
    #expect(root.entries["a"]?["x"] == nil)
}
