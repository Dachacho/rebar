import Foundation
import Testing
@testable import Rebar

private func specExample() throws -> String {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let text = try String(contentsOf: root.appending(path: "SPEC.md"), encoding: .utf8)
    guard let sectionStart = text.range(of: "### 6.1"),
          let fenceStart = text.range(of: "```toml\n", range: sectionStart.lowerBound..<text.endIndex),
          let fenceEnd = text.range(of: "```", range: fenceStart.upperBound..<text.endIndex) else {
        throw EditorTestError.missingSpecBlock
    }
    return String(text[fenceStart.upperBound..<fenceEnd.lowerBound])
}

private enum EditorTestError: Error { case missingSpecBlock }

@Test func editorRoundTripOfSpecExampleIsByteIdentical() throws {
    let example = try specExample()
    let editor = FormatPreservingEditor(source: example)
    #expect(editor.source == example)
    #expect(try ConfigLoader.decode(editor.source) == ConfigLoader.decode(example))
    #expect(editor.source.utf8.elementsEqual(example.utf8))
}

@Test func editorSetChangesExactlyIntendedValueBytes() throws {
    let source = "version = 1\n\n[bar]\nheight   = 28             # compact row\n"
    var editor = FormatPreservingEditor(source: source)
    try editor.set(path: ["bar", "height"], rawValue: "30")
    let expected = "version = 1\n\n[bar]\nheight   = 30             # compact row\n"
    #expect(editor.source == expected)

    var clock = FormatPreservingEditor(source: "version = 1\n[modules.clock]\nformat = \"%H:%M\"   # time\n")
    try clock.set(path: ["modules", "clock", "format"], rawValue: TOMLScalar.string("%H.%M"))
    #expect(clock.source == "version = 1\n[modules.clock]\nformat = \"%H.%M\"   # time\n")
}

@Test func editorSetHandlesArraysInlineTablesAndEscapes() throws {
    var editor = FormatPreservingEditor(source: "version = 1\n[layout]\nleft = [\"workspaces\", \"clock\"] # order\n")
    try editor.set(path: ["layout", "left"], rawValue: TOMLScalar.layout([.module("clock"), .group(["cpu", "ram"])]))
    #expect(editor.source == "version = 1\n[layout]\nleft = [\"clock\", [\"cpu\", \"ram\"]] # order\n")

    var color = FormatPreservingEditor(source: "version = 1\n[modules.clock]\ncolor = { dark = \"#fff000\", light = \"#000000\" } # ink\n")
    try color.set(
        path: ["modules", "clock", "color"],
        rawValue: "{ dark = \"#ffffff\", light = \"#111111\" }"
    )
    #expect(color.source == "version = 1\n[modules.clock]\ncolor = { dark = \"#ffffff\", light = \"#111111\" } # ink\n")

    var text = FormatPreservingEditor(source: "version = 1\n[modules.clock]\nformat = \"old\"\n")
    try text.set(path: ["modules", "clock", "format"], rawValue: TOMLScalar.string("a \"quoted\" \\ value"))
    #expect(text.source == "version = 1\n[modules.clock]\nformat = \"a \\\"quoted\\\" \\\\ value\"\n")
    #expect(try ConfigLoader.decode(text.source).modules.clock.format == "a \"quoted\" \\ value")
}

@Test func editorInsertPreservesCommentsBlankLinesAndTableBoundaries() throws {
    let source = """
    version = 1

    # bar comment
    [bar]
    height = 28  # existing trailing comment

    # clock comment
    [modules.clock]
    format = "%H:%M"
    """
    var editor = FormatPreservingEditor(source: source)
    try editor.set(
        path: ["bar", "blur"], rawValue: "true",
        comment: "System blur.", tableComment: "Bar geometry."
    )
    let expected = """
    version = 1

    # bar comment
    [bar]
    height = 28  # existing trailing comment
    blur = true  # System blur.

    # clock comment
    [modules.clock]
    format = "%H:%M"
    """
    #expect(editor.source == expected)
    #expect(try ConfigLoader.decode(editor.source).bar.blur == true)
}

@Test func editorInsertCreatesMissingTableAtEndWithSchemaComment() throws {
    let source = "version = 1\n\n# keep me\n[bar]\nheight = 28\n"
    var editor = FormatPreservingEditor(source: source)
    let key = try #require(ConfigSchema.key(at: ["privacy", "auto"]))
    try editor.set(schema: key, rawValue: "true")
    let expected = "version = 1\n\n# keep me\n[bar]\nheight = 28\n\n"
        + "# Privacy mode options.\n[privacy]\n"
        + "auto = true  # Hide private modules while the screen is shared or recorded.\n"
    #expect(editor.source == expected)
    #expect(try ConfigRules.parse(try TOMLParser.parse(editor.source)).privacy.auto == true)

    var clock = FormatPreservingEditor(source: "version = 1\n")
    let formatKey = try #require(ConfigSchema.key(at: ["modules", "clock", "format"]))
    try clock.set(schema: formatKey, rawValue: TOMLScalar.string("%H:%M"))
    #expect(clock.source.contains("# Clock and date in strftime format."))
    #expect(clock.source.contains("[modules.clock]"))
    #expect(try ConfigLoader.decode(clock.source).modules.clock.format == "%H:%M")
}

@Test func editorInsertRootKeyAtEndOfRootTable() throws {
    let source = "# heading\nversion = 1\n\n# bar\n[bar]\nheight = 28\n"
    var editor = FormatPreservingEditor(source: source)
    try editor.set(path: ["appearance"], rawValue: TOMLScalar.string("dark"))
    let expected = "# heading\nversion = 1\nappearance = \"dark\"\n\n# bar\n[bar]\nheight = 28\n"
    #expect(editor.source == expected)
}

@Test func editorRemoveDeletesOnlyTheKeyLine() throws {
    let source = """
    version = 1

    # bar comment
    [bar]
    height = 28
    gap = 16  # keep spacing
    padding = 16

    # trailing comment stays

    [pill]
    height = 22
    radius = 6
    """
    var editor = FormatPreservingEditor(source: source)
    try editor.remove(path: ["bar", "gap"])
    let expected = """
    version = 1

    # bar comment
    [bar]
    height = 28
    padding = 16

    # trailing comment stays

    [pill]
    height = 22
    radius = 6
    """
    #expect(editor.source == expected)
    // Removing a missing key is a no-op.
    let before = editor.source
    try editor.remove(path: ["bar", "nope"])
    #expect(editor.source == before)
}

@Test func editorCreateQuotedTableNameAndInsertIntoIt() throws {
    let source = "version = 1\n"
    var editor = FormatPreservingEditor(source: source)
    try editor.set(
        path: ["themes", "my.theme", "accent"], rawValue: TOMLScalar.string("#112233"),
        comment: "Accent.", tableComment: "Theme overrides."
    )
    #expect(editor.source.contains("[themes.\"my.theme\"]"))
    #expect(editor.source.contains("# Theme overrides."))
    #expect(editor.source.contains("accent = \"#112233\"  # Accent."))
    // A second key lands in the same quoted table.
    let countBefore = editor.source.components(separatedBy: "[themes.\"my.theme\"]").count
    try editor.set(path: ["themes", "my.theme", "text"], rawValue: TOMLScalar.string("#445566"), comment: "Text.")
    #expect(editor.source.components(separatedBy: "[themes.\"my.theme\"]").count == countBefore)
    #expect(editor.source.contains("text = \"#445566\"  # Text."))
    let config = try ConfigLoader.decode(editor.source)
    #expect(config.themes["my.theme"]?.accent == ColorPair(both: RGBA(hex: "#112233") ?? .clear))
}

@Test func editorPreservesCRLFLineEndings() throws {
    let source = "version = 1\r\n[bar]\r\nheight = 28 # comment\r\n"
    var editor = FormatPreservingEditor(source: source)
    try editor.set(path: ["bar", "height"], rawValue: "30")
    #expect(editor.source == "version = 1\r\n[bar]\r\nheight = 30 # comment\r\n")
    var inserted = FormatPreservingEditor(source: source)
    try inserted.set(path: ["bar", "gap"], rawValue: "12")
    #expect(inserted.source == "version = 1\r\n[bar]\r\nheight = 28 # comment\r\ngap = 12\r\n")
}
