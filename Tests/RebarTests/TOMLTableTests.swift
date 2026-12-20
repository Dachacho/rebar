import Testing
@testable import Rebar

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

@Test func dottedKeysCreateAndMergeTables() throws {
    let source = #"""
    a.b.c = 1
    a.b.d = 2
    a.e = 3
    x.y = { z = true }
    """#
    let root = try parseRoot(source)
    #expect(Set(root.keyPositions.keys) == ["a", "x"])
    #expect(root.keyPositions["a"] == TOMLPosition(line: 1, column: 1))
    let a = try #require(table(root.entries["a"]))
    #expect(a.keyPositions["b"] == TOMLPosition(line: 1, column: 3))
    #expect(a.keyPositions["e"] == TOMLPosition(line: 3, column: 3))
    let ab = try #require(table(a.entries["b"]))
    #expect(ab.keyPositions["c"] == TOMLPosition(line: 1, column: 5))
    #expect(ab.keyPositions["d"] == TOMLPosition(line: 2, column: 5))
    #expect(ab.entries["c"]?.kind == .integer(1))
    #expect(ab.entries["c"]?.position == TOMLPosition(line: 1, column: 9))
    #expect(ab.entries["d"]?.kind == .integer(2))
    #expect(ab.entries["d"]?.position == TOMLPosition(line: 2, column: 9))
    #expect(a.entries["e"]?.kind == .integer(3))
    #expect(a.entries["e"]?.position == TOMLPosition(line: 3, column: 7))

    #expect(root.keyPositions["x"] == TOMLPosition(line: 4, column: 1))
    let x = try #require(table(root.entries["x"]))
    #expect(x.keyPositions["y"] == TOMLPosition(line: 4, column: 3))
    let xy = try #require(table(x.entries["y"]))
    #expect(x.entries["y"]?.position == TOMLPosition(line: 4, column: 7))
    #expect(xy.entries["z"]?.kind == .boolean(true))
    #expect(xy.entries["z"]?.position == TOMLPosition(line: 4, column: 13))
}

@Test func headersMergeSubTablesAndSuperTables() throws {
    let source = #"""
    [a.b]
    x = 1

    [a]
    y = 2

    [a.c]
    z = 3

    [a.b.d]
    w = 4
    """#
    let root = try parseRoot(source)
    #expect(root.keyPositions["a"] == TOMLPosition(line: 1, column: 2))
    #expect(Set(root.keyPositions.keys) == ["a"])
    let a = try #require(table(root.entries["a"]))
    #expect(Set(a.keyPositions.keys) == ["b", "y", "c"])
    #expect(a.keyPositions["b"] == TOMLPosition(line: 1, column: 4))
    #expect(a.keyPositions["y"] == TOMLPosition(line: 5, column: 1))
    #expect(a.keyPositions["c"] == TOMLPosition(line: 7, column: 4))
    #expect(a.entries["y"]?.kind == .integer(2))
    let ab = try #require(table(a.entries["b"]))
    #expect(ab.keyPositions["x"] == TOMLPosition(line: 2, column: 1))
    #expect(ab.keyPositions["d"] == TOMLPosition(line: 10, column: 6))
    #expect(ab.entries["x"]?.kind == .integer(1))
    let abc = try #require(table(a.entries["c"]))
    #expect(abc.entries["z"]?.kind == .integer(3))
    let abd = try #require(table(ab.entries["d"]))
    #expect(abd.entries["w"]?.kind == .integer(4))
    #expect(abd.keyPositions["w"] == TOMLPosition(line: 11, column: 1))
}

@Test func headerKeyPositionsPointAtEachSegment() throws {
    let source = "  [modules.workspaces]\n  [modules . front_app]\n[ a . b ]"
    let root = try parseRoot(source)
    #expect(Set(root.keyPositions.keys) == ["modules", "a"])
    #expect(root.keyPositions["modules"] == TOMLPosition(line: 1, column: 4))
    #expect(root.keyPositions["a"] == TOMLPosition(line: 3, column: 3))
    let modules = try #require(table(root.entries["modules"]))
    #expect(Set(modules.keyPositions.keys) == ["workspaces", "front_app"])
    #expect(modules.keyPositions["workspaces"] == TOMLPosition(line: 1, column: 12))
    #expect(modules.keyPositions["front_app"] == TOMLPosition(line: 2, column: 14))
    let a = try #require(table(root.entries["a"]))
    #expect(a.keyPositions["b"] == TOMLPosition(line: 3, column: 7))
}

@Test func quotedBareAndDottedKeysWithWhitespace() throws {
    let source = #"""
    "quoted key" = 1
    'literal key' = 2
    bare-key_1 = 3
    1234 = 4
    "" = 5
    "a.b".c = 6
    "escaped\"key" = 7
    "é" = 8
    """#
    let root = try parseRoot(source)
    #expect(root.entries["quoted key"]?.kind == .integer(1))
    #expect(root.entries["literal key"]?.kind == .integer(2))
    #expect(root.entries["bare-key_1"]?.kind == .integer(3))
    #expect(root.entries["1234"]?.kind == .integer(4))
    #expect(root.entries[""]?.kind == .integer(5))
    #expect(root.entries[""]?.position == TOMLPosition(line: 5, column: 6))
    #expect(root.keyPositions["a.b"] == TOMLPosition(line: 6, column: 1))
    let nested = try #require(table(root.entries["a.b"]))
    #expect(nested.keyPositions["c"] == TOMLPosition(line: 6, column: 7))
    #expect(nested.entries["c"]?.kind == .integer(6))
    #expect(nested.entries["c"]?.position == TOMLPosition(line: 6, column: 11))
    #expect(root.entries["escaped\"key"]?.kind == .integer(7))
    #expect(root.entries["escaped\"key"]?.position == TOMLPosition(line: 7, column: 18))
    #expect(root.entries["é"]?.kind == .integer(8))
    #expect(root.keyPositions["é"] == TOMLPosition(line: 8, column: 1))
    #expect(root.entries["é"]?.position == TOMLPosition(line: 8, column: 7))
}
