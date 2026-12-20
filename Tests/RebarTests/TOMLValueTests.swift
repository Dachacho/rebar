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

@Test func basicStringsDecodeEscapesAndUnicode() throws {
    let source = #"""
    a = "quote:\" slash:\\ tab:\t nl:\n cr:\r bs:\b ff:\f"
    b = "\u0041\u00e9\u2502\U0001F600"
    c = ""
    d = "literal – en dash and │ box and # hash"
    e = "é"
    """#
    let root = try parseRoot(source)
    #expect(root.entries["a"]?.kind == .string("quote:\" slash:\\ tab:\t nl:\n cr:\r bs:\u{08} ff:\u{0C}"))
    #expect(root.entries["a"]?.position == TOMLPosition(line: 1, column: 5))
    #expect(root.entries["b"]?.kind == .string("Aé│😀"))
    #expect(root.entries["c"]?.kind == .string(""))
    #expect(root.entries["c"]?.position == TOMLPosition(line: 3, column: 5))
    #expect(root.entries["d"]?.kind == .string("literal – en dash and │ box and # hash"))
    #expect(root.entries["e"]?.kind == .string("é"))
    #expect(root.entries["e"]?.position == TOMLPosition(line: 5, column: 5))
}

@Test func literalStringsPreserveBackslashes() throws {
    let source = #"""
    path = 'C:\Users\note.txt'
    quoted = 'a"b'
    empty = ''
    hash = '# not a comment'
    unicode = '│ – é'
    'quoted key' = 1
    """#
    let root = try parseRoot(source)
    #expect(root.entries["path"]?.kind == .string(#"C:\Users\note.txt"#))
    #expect(root.entries["quoted"]?.kind == .string("a\"b"))
    #expect(root.entries["empty"]?.kind == .string(""))
    #expect(root.entries["hash"]?.kind == .string("# not a comment"))
    #expect(root.entries["unicode"]?.kind == .string("│ – é"))
    #expect(root.entries["quoted key"]?.kind == .integer(1))
    #expect(root.keyPositions["quoted key"] == TOMLPosition(line: 6, column: 1))
    #expect(root.entries["quoted key"]?.position == TOMLPosition(line: 6, column: 16))
}

@Test func integersSupportSignsAndUnderscores() throws {
    let cases: [(String, Int)] = [
        ("0", 0), ("+17", 17), ("-42", -42), ("1_000_000", 1_000_000),
        ("-1_2_3", -123), ("9223372036854775807", Int.max), ("-9223372036854775808", Int.min),
    ]
    for (literal, expected) in cases {
        let root = try parseRoot("value = " + literal)
        #expect(root.entries["value"]?.kind == .integer(expected), "\(literal)")
        #expect(root.entries["value"]?.position == TOMLPosition(line: 1, column: 9), "\(literal)")
    }
}

@Test func floatsSupportDecimalsExponentsAndSpecialValues() throws {
    let cases: [(String, Double)] = [
        ("3.14", 3.14), ("-0.5", -0.5), ("+1.0", 1.0), ("5e3", 5_000), ("1e-3", 0.001),
        ("1E+5", 100_000), ("6.022e23", 6.022e23), ("1_000.5", 1_000.5), ("0.000", 0),
        ("1e06", 1_000_000), ("inf", .infinity), ("+inf", .infinity), ("-inf", -.infinity),
    ]
    for (literal, expected) in cases {
        let root = try parseRoot("value = " + literal)
        #expect(root.entries["value"]?.kind == .float(expected), "\(literal)")
        #expect(root.entries["value"]?.position == TOMLPosition(line: 1, column: 9), "\(literal)")
    }
    let nanRoot = try parseRoot("value = nan")
    guard case .float(let nan)? = nanRoot.entries["value"]?.kind else {
        Issue.record("nan did not parse as a float")
        return
    }
    #expect(nan.isNaN)
}

@Test func booleansParseExactKeywords() throws {
    let root = try parseRoot("t = true\nf = false")
    #expect(root.entries["t"]?.kind == .boolean(true))
    #expect(root.entries["t"]?.position == TOMLPosition(line: 1, column: 5))
    #expect(root.entries["f"]?.kind == .boolean(false))
    #expect(root.entries["f"]?.position == TOMLPosition(line: 2, column: 5))
}

@Test func arraysSupportMultilineCommentsTrailingCommasAndNesting() throws {
    let source = #"""
    nested = ["a", ["b", "c"]]
    multiline = [
      1, # first
      2,
      3, # trailing comma next
    ]
    empty = []
    emptyCommented = [ # nothing
    ]
    mixed = [1, "two", true, 3.5, [false], { k = "v" }]
    """#
    let root = try parseRoot(source)
    #expect(root.entries["nested"]?.kind == .array([
        TOMLValue(kind: .string("a"), position: TOMLPosition(line: 1, column: 11)),
        TOMLValue(
            kind: .array([
                TOMLValue(kind: .string("b"), position: TOMLPosition(line: 1, column: 17)),
                TOMLValue(kind: .string("c"), position: TOMLPosition(line: 1, column: 22)),
            ]),
            position: TOMLPosition(line: 1, column: 16)
        ),
    ]))
    #expect(root.entries["nested"]?.position == TOMLPosition(line: 1, column: 10))

    guard let multilineValue = root.entries["multiline"], case .array(let multiline) = multilineValue.kind else {
        Issue.record("multiline is not an array")
        return
    }
    #expect(multilineValue.position == TOMLPosition(line: 2, column: 13))
    #expect(multiline.map(\.kind) == [.integer(1), .integer(2), .integer(3)])
    #expect(multiline.map(\.position) == [
        TOMLPosition(line: 3, column: 3),
        TOMLPosition(line: 4, column: 3),
        TOMLPosition(line: 5, column: 3),
    ])

    #expect(root.entries["empty"]?.kind == .array([]))
    #expect(root.entries["emptyCommented"]?.kind == .array([]))
    #expect(root.entries["emptyCommented"]?.position == TOMLPosition(line: 8, column: 18))

    guard let mixedValue = root.entries["mixed"], case .array(let mixed) = mixedValue.kind else {
        Issue.record("mixed is not an array")
        return
    }
    #expect(mixedValue.position == TOMLPosition(line: 10, column: 9))
    #expect(mixed.count == 6)
    #expect(mixed[0].kind == .integer(1) && mixed[0].position == TOMLPosition(line: 10, column: 10))
    #expect(mixed[1].kind == .string("two"))
    #expect(mixed[2].kind == .boolean(true))
    #expect(mixed[3].kind == .float(3.5))
    guard case .array(let innerFlag) = mixed[4].kind,
          case .table(let inlineTable) = mixed[5].kind else {
        Issue.record("mixed nested values have unexpected kinds")
        return
    }
    #expect(innerFlag.count == 1 && innerFlag[0].kind == .boolean(false))
    #expect(inlineTable.entries["k"]?.kind == .string("v"))
}

@Test func inlineTablesSupportNestedAndDottedKeys() throws {
    let source = #"""
    point = { x = 1, y = 2 }
    nested = { a = { b = true }, c = "hi" }
    dotted = { a.b = 1, a.c = 2 }
    empty = {}
    trailing = { k = 1, }
    """#
    let root = try parseRoot(source)

    #expect(root.entries["point"]?.position == TOMLPosition(line: 1, column: 9))
    let point = try #require(table(root.entries["point"]))
    #expect(point.keyPositions["x"] == TOMLPosition(line: 1, column: 11))
    #expect(point.keyPositions["y"] == TOMLPosition(line: 1, column: 18))
    #expect(point.entries["x"]?.kind == .integer(1))
    #expect(point.entries["x"]?.position == TOMLPosition(line: 1, column: 15))
    #expect(point.entries["y"]?.kind == .integer(2))
    #expect(point.entries["y"]?.position == TOMLPosition(line: 1, column: 22))

    let nested = try #require(table(root.entries["nested"]))
    #expect(nested.entries["c"]?.kind == .string("hi"))
    #expect(nested.keyPositions["a"] == TOMLPosition(line: 2, column: 12))
    let innerA = try #require(table(nested.entries["a"]))
    #expect(innerA.keyPositions["b"] == TOMLPosition(line: 2, column: 18))
    #expect(innerA.entries["b"]?.kind == .boolean(true))
    #expect(innerA.entries["b"]?.position == TOMLPosition(line: 2, column: 22))

    let dotted = try #require(table(root.entries["dotted"]))
    #expect(dotted.keyPositions["a"] == TOMLPosition(line: 3, column: 12))
    let dottedA = try #require(table(dotted.entries["a"]))
    #expect(dottedA.keyPositions["b"] == TOMLPosition(line: 3, column: 14))
    #expect(dottedA.keyPositions["c"] == TOMLPosition(line: 3, column: 23))
    #expect(dottedA.entries["b"]?.kind == .integer(1))
    #expect(dottedA.entries["b"]?.position == TOMLPosition(line: 3, column: 18))
    #expect(dottedA.entries["c"]?.kind == .integer(2))
    #expect(dottedA.entries["c"]?.position == TOMLPosition(line: 3, column: 27))

    #expect(root.entries["empty"]?.kind == .table(.empty))
    #expect(root.entries["empty"]?.position == TOMLPosition(line: 4, column: 9))

    let trailing = try #require(table(root.entries["trailing"]))
    #expect(root.entries["trailing"]?.position == TOMLPosition(line: 5, column: 12))
    #expect(trailing.keyPositions["k"] == TOMLPosition(line: 5, column: 14))
    #expect(trailing.entries["k"]?.kind == .integer(1))
    #expect(trailing.entries["k"]?.position == TOMLPosition(line: 5, column: 18))
}
