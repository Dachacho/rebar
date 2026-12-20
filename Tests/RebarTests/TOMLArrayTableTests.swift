import Testing
@testable import Rebar

// Verbatim excerpt from ~/Library/Application Support/Spaceman/config.toml:
// settings tables followed by the first three `[[rules]]` array-of-tables blocks.
private let spacemanConfigExcerpt = #"""
# ~/Library/Application Support/Spaceman/config.toml
# Mirrors ../.aerospace.toml: 8px gaps, terminal/browser/chat/music workspaces.

version = 1

[settings]
hud = false

[settings.gaps]
inner = 8
outer = 8

# 1 = Terminal
[[rules]]
bundle_id = "com.mitchellh.ghostty"
action = "route"
workspace = 5

# 3 = Discord
[[rules]]
bundle_id = "com.hnc.Discord"
action = "route"
workspace = 3

# 4 = Spotify
[[rules]]
bundle_id = "com.spotify.client"
action = "route"
workspace = 4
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

private func expectError(
    _ source: String,
    line: Int,
    column: Int,
    contains fragment: String,
    _ label: String
) {
    do {
        _ = try TOMLParser.parse(source)
        Issue.record("\(label): expected a parse error but parsing succeeded")
    } catch {
        #expect(error.line == line, "\(label): line")
        #expect(error.column == column, "\(label): column")
        #expect(error.message.contains(fragment), "\(label): message `\(error.message)` missing `\(fragment)`")
    }
}

@Test func spacemanConfigExcerptParsesRulesArrayOfTables() throws {
    let root = try parseRoot(spacemanConfigExcerpt)
    #expect(Set(root.keyPositions.keys) == ["version", "settings", "rules"])
    #expect(root.entries["version"]?.kind == .integer(1))
    #expect(root.entries["version"]?.position == TOMLPosition(line: 4, column: 11))

    let settings = try #require(table(root.entries["settings"]))
    #expect(root.keyPositions["settings"] == TOMLPosition(line: 6, column: 2))
    #expect(root.entries["settings"]?.position == TOMLPosition(line: 6, column: 2))
    #expect(Set(settings.keyPositions.keys) == ["hud", "gaps"])
    #expect(settings.entries["hud"]?.kind == .boolean(false))
    #expect(settings.entries["hud"]?.position == TOMLPosition(line: 7, column: 7))

    let gaps = try #require(table(settings.entries["gaps"]))
    #expect(settings.keyPositions["gaps"] == TOMLPosition(line: 9, column: 11))
    #expect(settings.entries["gaps"]?.position == TOMLPosition(line: 9, column: 11))
    #expect(gaps.entries["inner"]?.kind == .integer(8))
    #expect(gaps.entries["inner"]?.position == TOMLPosition(line: 10, column: 9))
    #expect(gaps.entries["outer"]?.kind == .integer(8))
    #expect(gaps.entries["outer"]?.position == TOMLPosition(line: 11, column: 9))

    #expect(root.keyPositions["rules"] == TOMLPosition(line: 14, column: 3))
    #expect(root.entries["rules"]?.position == TOMLPosition(line: 14, column: 3))
    guard let rulesValue = root.entries["rules"], case .array(let rules) = rulesValue.kind else {
        Issue.record("rules is not an array")
        return
    }
    #expect(rules.count == 3)
    #expect(rules.map(\.position) == [
        TOMLPosition(line: 14, column: 3),
        TOMLPosition(line: 20, column: 3),
        TOMLPosition(line: 26, column: 3),
    ])
    let expected: [(bundleID: String, bundleLine: Int, workspace: Int, headerLine: Int)] = [
        ("com.mitchellh.ghostty", 15, 5, 14),
        ("com.hnc.Discord", 21, 3, 20),
        ("com.spotify.client", 27, 4, 26),
    ]
    for (index, rule) in rules.enumerated() {
        let expectedRule = expected[index]
        let ruleTable = try #require(table(rule))
        #expect(ruleTable.entries["bundle_id"]?.kind == .string(expectedRule.bundleID))
        #expect(ruleTable.entries["bundle_id"]?.position == TOMLPosition(line: expectedRule.bundleLine, column: 13))
        #expect(ruleTable.entries["action"]?.kind == .string("route"))
        #expect(ruleTable.entries["workspace"]?.kind == .integer(expectedRule.workspace))
        #expect(ruleTable.entries["workspace"]?.position == TOMLPosition(line: expectedRule.bundleLine + 2, column: 13))
        #expect(ruleTable.keyPositions["workspace"] == TOMLPosition(line: expectedRule.bundleLine + 2, column: 1))
        #expect(Set(ruleTable.keyPositions.keys) == ["bundle_id", "action", "workspace"])
    }
}

@Test func arrayOfTablesAppendMultipleElements() throws {
    let source = #"""
    [[rules]]
    name = "a"

    [[rules]]
    name = "b"
    """#
    let root = try parseRoot(source)
    #expect(root.keyPositions["rules"] == TOMLPosition(line: 1, column: 3))
    guard let rulesValue = root.entries["rules"], case .array(let rules) = rulesValue.kind else {
        Issue.record("rules is not an array")
        return
    }
    #expect(rulesValue.position == TOMLPosition(line: 1, column: 3))
    #expect(rules.count == 2)
    #expect(rules[0].kind == .table(TOMLTable(
        entries: ["name": TOMLValue(kind: .string("a"), position: TOMLPosition(line: 2, column: 8))],
        keyPositions: ["name": TOMLPosition(line: 2, column: 1)]
    )))
    #expect(rules[1].kind == .table(TOMLTable(
        entries: ["name": TOMLValue(kind: .string("b"), position: TOMLPosition(line: 5, column: 8))],
        keyPositions: ["name": TOMLPosition(line: 5, column: 1)]
    )))
    #expect(rules[0].position == TOMLPosition(line: 1, column: 3))
    #expect(rules[1].position == TOMLPosition(line: 4, column: 3))
}

@Test func arrayOfTablesWithDottedPathCreatesIntermediateTable() throws {
    let source = #"""
    [[a.b]]
    x = 1

    [[a.b]]
    x = 2

    [a]
    y = 3
    """#
    let root = try parseRoot(source)
    #expect(Set(root.keyPositions.keys) == ["a"])
    #expect(root.keyPositions["a"] == TOMLPosition(line: 1, column: 3))
    let a = try #require(table(root.entries["a"]))
    #expect(root.entries["a"]?.position == TOMLPosition(line: 1, column: 3))
    #expect(Set(a.keyPositions.keys) == ["b", "y"])
    #expect(a.keyPositions["b"] == TOMLPosition(line: 1, column: 5))
    #expect(a.keyPositions["y"] == TOMLPosition(line: 8, column: 1))
    #expect(a.entries["y"]?.kind == .integer(3))
    guard let bValue = a.entries["b"], case .array(let b) = bValue.kind else {
        Issue.record("a.b is not an array")
        return
    }
    #expect(bValue.position == TOMLPosition(line: 1, column: 5))
    #expect(b.count == 2)
    #expect(b[0].position == TOMLPosition(line: 1, column: 5))
    #expect(b[1].position == TOMLPosition(line: 4, column: 5))
    #expect(table(b[0])?.entries["x"]?.kind == .integer(1))
    #expect(table(b[0])?.entries["x"]?.position == TOMLPosition(line: 2, column: 5))
    #expect(table(b[1])?.entries["x"]?.kind == .integer(2))
    #expect(table(b[1])?.entries["x"]?.position == TOMLPosition(line: 5, column: 5))
}

@Test func headerTableCanContainArrayOfTables() throws {
    let source = #"""
    [a]
    x = 1

    [[a.b]]
    y = 2

    [[a.b]]
    y = 3
    """#
    let root = try parseRoot(source)
    let a = try #require(table(root.entries["a"]))
    #expect(a.entries["x"]?.kind == .integer(1))
    #expect(a.keyPositions["b"] == TOMLPosition(line: 4, column: 5))
    guard let bValue = a.entries["b"], case .array(let b) = bValue.kind else {
        Issue.record("a.b is not an array")
        return
    }
    #expect(b.count == 2)
    #expect(table(b[0])?.entries["y"]?.kind == .integer(2))
    #expect(table(b[1])?.entries["y"]?.kind == .integer(3))
    #expect(b[0].position == TOMLPosition(line: 4, column: 5))
    #expect(b[1].position == TOMLPosition(line: 7, column: 5))
}

@Test func nestedHeadersAfterArrayOfTablesTargetLastElement() throws {
    let source = #"""
    [[fruits]]
    name = "apple"

    [fruits.physical]
    color = "red"

    [[fruits.varieties]]
    name = "red delicious"

    [[fruits.varieties]]
    name = "granny smith"

    [[fruits]]
    name = "banana"

    [[fruits.varieties]]
    name = "plantain"
    """#
    let root = try parseRoot(source)
    #expect(root.keyPositions["fruits"] == TOMLPosition(line: 1, column: 3))
    guard let fruitsValue = root.entries["fruits"], case .array(let fruits) = fruitsValue.kind else {
        Issue.record("fruits is not an array")
        return
    }
    #expect(fruits.count == 2)
    #expect(fruits[0].position == TOMLPosition(line: 1, column: 3))
    #expect(fruits[1].position == TOMLPosition(line: 13, column: 3))

    let apple = try #require(table(fruits[0]))
    #expect(apple.entries["name"]?.kind == .string("apple"))
    #expect(apple.keyPositions["physical"] == TOMLPosition(line: 4, column: 9))
    let physical = try #require(table(apple.entries["physical"]))
    #expect(physical.entries["color"]?.kind == .string("red"))
    #expect(physical.entries["color"]?.position == TOMLPosition(line: 5, column: 9))
    #expect(apple.keyPositions["varieties"] == TOMLPosition(line: 7, column: 10))
    guard let varietiesValue = apple.entries["varieties"], case .array(let appleVarieties) = varietiesValue.kind else {
        Issue.record("apple varieties is not an array")
        return
    }
    #expect(appleVarieties.count == 2)
    #expect(table(appleVarieties[0])?.entries["name"]?.kind == .string("red delicious"))
    #expect(table(appleVarieties[1])?.entries["name"]?.kind == .string("granny smith"))
    #expect(appleVarieties[0].position == TOMLPosition(line: 7, column: 10))
    #expect(appleVarieties[1].position == TOMLPosition(line: 10, column: 10))

    let banana = try #require(table(fruits[1]))
    #expect(banana.entries["name"]?.kind == .string("banana"))
    #expect(banana.entries["physical"] == nil)
    guard let bananaVarietiesValue = banana.entries["varieties"],
          case .array(let bananaVarieties) = bananaVarietiesValue.kind else {
        Issue.record("banana varieties is not an array")
        return
    }
    #expect(bananaVarieties.count == 1)
    #expect(table(bananaVarieties[0])?.entries["name"]?.kind == .string("plantain"))
    #expect(bananaVarieties[0].position == TOMLPosition(line: 16, column: 10))
}

@Test func arrayOfTablesRejectsConflictingDefinitions() {
    expectError("[rules]\nx = 1\n[[rules]]", line: 3, column: 3,
                contains: "cannot be redefined as an array of tables", "array over header table")
    expectError("[[rules]]\n[rules]", line: 2, column: 2,
                contains: "array of tables and cannot be redefined as a table", "header over array")
    expectError("rules = 1\n[[rules]]", line: 2, column: 3,
                contains: "already defined as a value", "array over integer")
    expectError("rules = []\n[[rules]]", line: 2, column: 3,
                contains: "already defined as a value", "array over static array")
    expectError("[[a.b]]\n[[a]]", line: 2, column: 3,
                contains: "already defined and cannot be redefined as an array of tables", "array over implicit table")
    expectError("[[a]]\n[[a.b]]\n[a.b]", line: 3, column: 4,
                contains: "array of tables and cannot be redefined as a table", "header over nested array")
    expectError("[[a]]\n[[a]]\n[a]", line: 3, column: 2,
                contains: "array of tables and cannot be redefined as a table", "header over appended array")
    expectError("a = 1\n[[a.b]]", line: 2, column: 3,
                contains: "cannot be used as a table", "dotted array under value")
}

@Test func arrayOfTablesHeaderRequiresBalancedBrackets() {
    expectError("[[a]", line: 1, column: 5, contains: "expected `]]`", "single closing bracket at EOF")
    expectError("[[a]\n", line: 1, column: 5, contains: "expected `]]`", "single closing bracket before newline")
    expectError("[[a] ]", line: 1, column: 5, contains: "expected `]]`", "space between closing brackets")
    expectError("[[]]", line: 1, column: 3, contains: "expected a key", "empty array-of-tables header")
    expectError("[[ ]]", line: 1, column: 4, contains: "expected a key", "blank array-of-tables header")
    expectError("[[a b]]", line: 1, column: 5, contains: "expected `]`", "space in array-of-tables header")
    expectError("[[a]]]", line: 1, column: 6, contains: "unexpected `]`", "extra closing bracket")
    expectError("[[a]] x = 1", line: 1, column: 7, contains: "unexpected `x`", "value on array-of-tables header line")
    expectError("[[a]]\n[a", line: 2, column: 3, contains: "expected `]`", "unclosed header after array-of-tables")
}
