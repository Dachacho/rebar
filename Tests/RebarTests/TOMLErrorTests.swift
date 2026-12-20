import Testing
@testable import Rebar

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

@Test func rejectsDuplicateKeys() {
    expectError("a = 1\na = 2", line: 2, column: 1, contains: "duplicate key `a`", "top-level duplicate")
    expectError("[t]\nx = 1\nx = 2", line: 3, column: 1, contains: "duplicate key `x`", "table duplicate")
    expectError("a.b = 1\na.b = 2", line: 2, column: 3, contains: "duplicate key `b`", "dotted duplicate")
    expectError("a.b = 1\na = 2", line: 2, column: 1, contains: "duplicate key `a`", "value over table")
    expectError("a = 1\na.b = 2", line: 2, column: 1, contains: "already defined as a value", "dotted over value")
    expectError("t = { a = 1, a = 2 }", line: 1, column: 14, contains: "duplicate key `a`", "inline duplicate")
    expectError("t = { a = 1, a.b = 2 }", line: 1, column: 14, contains: "already defined as a value", "inline dotted over value")
    expectError("t = { a = 1 }\nt.a = 2", line: 2, column: 1, contains: "already defined as a value", "dotted over inline table")
    expectError("arr = [1, 2]\narr = [3]", line: 2, column: 1, contains: "duplicate key `arr`", "duplicate array key")
    expectError("\"a\" = 1\na = 2", line: 2, column: 1, contains: "duplicate key `a`", "quoted and bare duplicate")
}

@Test func rejectsTableRedefinition() {
    expectError("[a]\nx = 1\n[a]\ny = 2", line: 3, column: 2, contains: "already defined", "header twice")
    expectError("[a]\n[a.b]\n[a]", line: 3, column: 2, contains: "already defined", "super-table reopened")
    expectError("[a.b]\n[a.b]", line: 2, column: 4, contains: "already defined", "nested header twice")
    expectError("a.b = 1\n[a]", line: 2, column: 2, contains: "dotted keys", "header over dotted table")
    expectError("a = 1\n[a]", line: 2, column: 2, contains: "already defined as a value", "header over value")
    expectError("t = { a = 1 }\n[t]", line: 2, column: 2, contains: "already defined as a value", "header over inline table")
    expectError("[a.b]\nx = 1\n[a]\nb.y = 2", line: 4, column: 1, contains: "already defined by a header", "dotted key extending header table")
    expectError("[a]\nb = 1\n[a.b]", line: 3, column: 4, contains: "already defined as a value", "header over table key value")
    expectError("[a.b]\n[a]\nb = 1", line: 3, column: 1, contains: "duplicate key `b`", "key over sub-table")
}

@Test func rejectsInvalidTopLevelSyntax() {
    expectError("foo bar = 1", line: 1, column: 5, contains: "expected `=` after key `foo`", "missing equals")
    expectError("= 1", line: 1, column: 1, contains: "expected a key", "missing key")
    expectError("hello", line: 1, column: 6, contains: "expected `=`", "key without equals at EOF")
    expectError("a =", line: 1, column: 4, contains: "expected a value", "missing value at EOF")
    expectError("a = 1 2", line: 1, column: 7, contains: "unexpected `2`", "trailing number")
    expectError("a = 1 junk", line: 1, column: 7, contains: "unexpected `j`", "trailing word")
    expectError("a = 1 [b]", line: 1, column: 7, contains: "unexpected `[`", "trailing header on value line")
    expectError("[a] extra", line: 1, column: 5, contains: "unexpected `e`", "trailing after header")
    expectError("a..b = 1", line: 1, column: 3, contains: "expected a key", "double dot")
    expectError("a. = 1", line: 1, column: 4, contains: "expected a key, found `=`", "trailing dot")
    expectError(".a = 1", line: 1, column: 1, contains: "expected a key, found `.`", "leading dot")
    expectError("[]", line: 1, column: 2, contains: "expected a key", "empty header")
    expectError("[a", line: 1, column: 3, contains: "expected `]`", "unclosed header")
    expectError("[a b]", line: 1, column: 4, contains: "expected `]`", "space in header")
    expectError("[a.]", line: 1, column: 4, contains: "expected a key", "header trailing dot")
    expectError("[[a]", line: 1, column: 5, contains: "expected `]]`", "unclosed array-of-tables header")
    expectError("a = \"\"\"x\"\"\"", line: 1, column: 5, contains: "multi-line", "multiline basic string")
    expectError("a = '''x'''", line: 1, column: 5, contains: "multi-line", "multiline literal string")
    expectError("a = 1\rb = 2", line: 1, column: 6, contains: "U+000D", "lone carriage return")
}

@Test func rejectsMalformedValues() {
    expectError("a = @", line: 1, column: 5, contains: "expected a value", "unknown value token")
    expectError("a = .5", line: 1, column: 5, contains: "expected a value", "leading dot float")
    expectError("a = 01", line: 1, column: 6, contains: "leading zeros", "leading zero integer")
    expectError("a = 0_1", line: 1, column: 6, contains: "leading zeros", "leading zero underscore")
    expectError("a = 1__0", line: 1, column: 6, contains: "underscores", "double underscore")
    expectError("a = 1_", line: 1, column: 6, contains: "underscores", "trailing underscore")
    expectError("a = 1_.5", line: 1, column: 6, contains: "underscores", "underscore before dot")
    expectError("a = 1._5", line: 1, column: 7, contains: "expected a digit", "underscore after dot")
    expectError("a = 1.", line: 1, column: 7, contains: "expected a digit", "float missing fraction")
    expectError("a = 1.5e", line: 1, column: 9, contains: "expected a digit", "exponent missing digits")
    expectError("a = 1e+", line: 1, column: 8, contains: "expected a digit", "exponent missing digits after sign")
    expectError("a = +", line: 1, column: 6, contains: "expected a digit", "sign only")
    expectError("a = 0x10", line: 1, column: 6, contains: "unexpected `x`", "hex not supported")
    expectError("a = tru", line: 1, column: 5, contains: "invalid boolean", "truncated true")
    expectError("a = truex", line: 1, column: 5, contains: "invalid boolean", "true with suffix")
    expectError("a = falsey", line: 1, column: 5, contains: "invalid boolean", "false with suffix")
    expectError("a = 99999999999999999999", line: 1, column: 5, contains: "out of range", "integer overflow")
    expectError("a = 1e400", line: 1, column: 5, contains: "out of range", "float overflow")
}

@Test func rejectsMalformedStrings() {
    expectError("a = \"abc", line: 1, column: 5, contains: "unterminated string", "unterminated basic string")
    expectError("x = 1\na = \"abc\nb = 2", line: 2, column: 5, contains: "unterminated string", "basic string before newline")
    expectError("a = 'abc", line: 1, column: 5, contains: "unterminated string", "unterminated literal string")
    expectError("a = 'abc\nb = 1", line: 1, column: 5, contains: "unterminated string", "literal string before newline")
    expectError("a = \"abc\\", line: 1, column: 9, contains: "unterminated escape", "escape at EOF")
    expectError("a = \"abc\\\nb = 1", line: 1, column: 9, contains: "unterminated string", "escape before newline")
    expectError("a = \"bad \\q\"", line: 1, column: 10, contains: "invalid escape sequence `\\q`", "invalid escape")
    expectError("a = \"\\uD800\"", line: 1, column: 6, contains: "invalid unicode scalar", "surrogate escape")
    expectError("a = \"\\U00110000\"", line: 1, column: 6, contains: "invalid unicode scalar", "out of range unicode escape")
    expectError("a = \"\\u12\"", line: 1, column: 10, contains: "expected 4 hex digits", "short unicode escape")
    expectError("a = \"\\u12G4\"", line: 1, column: 10, contains: "expected 4 hex digits", "non-hex unicode escape")
    expectError("a = \"x\u{01}y\"", line: 1, column: 7, contains: "control character", "control character in basic string")
    expectError("a = 'x\u{01}y'", line: 1, column: 7, contains: "control character", "control character in literal string")
    expectError("\"unterminated = 1", line: 1, column: 1, contains: "unterminated string", "unterminated quoted key")
}

@Test func rejectsUnterminatedAndMalformedContainers() {
    expectError("a = [1, 2", line: 1, column: 5, contains: "unterminated array", "unterminated array")
    expectError("a = [\n  1,\n", line: 1, column: 5, contains: "unterminated array", "unterminated multiline array")
    expectError("a = [1 2]", line: 1, column: 8, contains: "expected `,` or `]`", "missing comma in array")
    expectError("a = [1,,2]", line: 1, column: 8, contains: "expected a value, found `,`", "double comma in array")
    expectError("a = [1, 2\nb = 3", line: 2, column: 1, contains: "expected `,` or `]`", "unseparated array value")
    expectError("a = { b = 1", line: 1, column: 5, contains: "unterminated inline table", "unterminated inline table")
    expectError("a = { b = 1,", line: 1, column: 5, contains: "unterminated inline table", "unterminated inline table after comma")
    expectError("a = { b = 1 c = 2 }", line: 1, column: 13, contains: "expected `,` or `}`", "missing comma in inline table")
    expectError("a = { b = 1\n}", line: 1, column: 12, contains: "newlines are not allowed", "newline in inline table")
    expectError("a = {\n}", line: 1, column: 6, contains: "newlines are not allowed", "newline in empty inline table")
    expectError("a = { b = 1\nc = 2 }", line: 1, column: 12, contains: "newlines are not allowed", "newline between inline table pairs")
    expectError("a = { , }", line: 1, column: 7, contains: "expected a key, found `,`", "comma without key in inline table")
    expectError("a = { b }", line: 1, column: 9, contains: "expected `=` after key `b`", "inline table pair without value")
    expectError("a = { b = }", line: 1, column: 11, contains: "expected a value, found `}`", "inline table missing value")
}

@Test func errorDescriptionFormatsLineAndColumn() {
    let error = TOMLError(line: 2, column: 3, message: "boom")
    #expect(error.line == 2 && error.column == 3 && error.message == "boom")
    #expect(error.description == "2:3: boom")
    #expect(String(describing: error) == "2:3: boom")

    do {
        _ = try TOMLParser.parse("a = 1\na = 2")
        Issue.record("expected a duplicate-key error")
    } catch {
        #expect(error.description == "2:1: duplicate key `a`")
    }
}
