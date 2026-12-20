import Foundation

// MARK: - Parser engine

/// Single-use parser state. Not `Sendable`: it lives entirely inside one
/// `TOMLParser.parse` call and is never shared across concurrency domains.
struct TOMLParserEngine {
    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var line = 1
    private var column = 1
    private let root = TOMLTableBuilder(origin: .header, position: TOMLPosition(line: 1, column: 1))
    private var current: TOMLTableBuilder

    init(source: String) {
        var normalized = source
        if normalized.hasPrefix("\u{FEFF}") {
            normalized.removeFirst()
        }
        if normalized.contains("\r\n") {
            normalized = normalized.replacingOccurrences(of: "\r\n", with: "\n")
        }
        scalars = Array(normalized.unicodeScalars)
        current = root
    }

    // MARK: Scanner primitives

    var here: TOMLPosition {
        TOMLPosition(line: line, column: column)
    }

    var isAtEnd: Bool {
        index >= scalars.count
    }

    func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        let target = index + offset
        return target < scalars.count ? scalars[target] : nil
    }

    @discardableResult
    mutating func advance() -> Unicode.Scalar {
        let scalar = scalars[index]
        index += 1
        if scalar == "\n" {
            line += 1
            column = 1
        } else {
            column += 1
        }
        return scalar
    }

    func failure(_ message: String, at position: TOMLPosition) -> TOMLError {
        TOMLError(line: position.line, column: position.column, message: message)
    }

    func failure(_ message: String) -> TOMLError {
        TOMLError(line: line, column: column, message: message)
    }

    func describe(_ scalar: Unicode.Scalar?) -> String {
        guard let scalar else { return "end of input" }
        switch scalar {
        case "\n": return "end of line"
        case "\t": return "tab"
        default:
            if scalar.value >= 0x20 && scalar.value < 0x7F {
                return "`\(scalar)`"
            }
            return String(format: "U+%04X", scalar.value)
        }
    }

    func isHorizontalSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t"
    }

    func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x30 && scalar.value <= 0x39
    }

    func isBareKeyCharacter(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        if value >= 0x61 && value <= 0x7A { return true } // a-z
        if value >= 0x41 && value <= 0x5A { return true } // A-Z
        if value >= 0x30 && value <= 0x39 { return true } // 0-9
        return scalar == "_" || scalar == "-"
    }

    mutating func skipHorizontalSpace() {
        while let scalar = peek(), isHorizontalSpace(scalar) {
            advance()
        }
    }

    mutating func skipComment() {
        while let scalar = peek(), scalar != "\n" {
            advance()
        }
    }

    mutating func finishLine(after context: String) throws(TOMLError) {
        skipHorizontalSpace()
        if let scalar = peek(), scalar == "#" {
            skipComment()
        }
        if isAtEnd { return }
        if let scalar = peek(), scalar == "\n" {
            advance()
            return
        }
        throw failure("unexpected \(describe(peek())) after \(context); expected a newline or comment")
    }

    // MARK: Document

    mutating func parseDocument() throws(TOMLError) -> TOMLTable {
        while true {
            skipBlankLinesAndComments()
            guard let scalar = peek() else { break }
            if scalar == "[" {
                try parseTableHeader()
                try finishLine(after: "table header")
            } else {
                try parseKeyValueLine()
                try finishLine(after: "value")
            }
        }
        return root.freeze()
    }

    private mutating func skipBlankLinesAndComments() {
        while let scalar = peek() {
            if isHorizontalSpace(scalar) || scalar == "\n" {
                advance()
            } else if scalar == "#" {
                skipComment()
            } else {
                return
            }
        }
    }

    // MARK: Key / value lines

    private mutating func parseKeyValueLine() throws(TOMLError) {
        let segments = try parseDottedKey()
        skipHorizontalSpace()
        guard let scalar = peek(), scalar == "=" else {
            let key = segments.map { $0.name }.joined(separator: ".")
            throw failure("expected `=` after key `\(key)`, found \(describe(peek()))")
        }
        advance()
        skipHorizontalSpace()
        let value = try parseValue()
        try insert(value, path: segments, into: current)
    }

    // MARK: Keys

    mutating func parseDottedKey() throws(TOMLError) -> [(name: String, position: TOMLPosition)] {
        var segments: [(name: String, position: TOMLPosition)] = []
        while true {
            skipHorizontalSpace()
            let position = here
            let name = try parseKeySegment()
            segments.append((name: name, position: position))
            skipHorizontalSpace()
            guard let scalar = peek(), scalar == "." else {
                return segments
            }
            advance()
        }
    }

    private mutating func parseKeySegment() throws(TOMLError) -> String {
        guard let scalar = peek() else {
            throw failure("expected a key, found end of input")
        }
        if isBareKeyCharacter(scalar) {
            var name = ""
            while let next = peek(), isBareKeyCharacter(next) {
                name.unicodeScalars.append(advance())
            }
            return name
        }
        if scalar == "\"" {
            try rejectMultilineString()
            return try parseBasicString()
        }
        if scalar == "'" {
            try rejectMultilineString()
            return try parseLiteralString()
        }
        throw failure("expected a key, found \(describe(scalar))")
    }

    mutating func rejectMultilineString() throws(TOMLError) {
        guard let first = peek(), let second = peek(1), let third = peek(2),
              second == first, third == first else {
            return
        }
        throw failure("multi-line strings are not supported")
    }

    // MARK: Table headers

    private mutating func parseTableHeader() throws(TOMLError) {
        advance() // first `[`
        var isArrayHeader = false
        if let next = peek(), next == "[" {
            isArrayHeader = true
            advance()
        }
        skipHorizontalSpace()
        let segments = try parseDottedKey()
        skipHorizontalSpace()
        guard let scalar = peek(), scalar == "]" else {
            throw failure("expected `]` to close table header, found \(describe(peek()))")
        }
        advance()
        if isArrayHeader {
            guard let second = peek(), second == "]" else {
                throw failure("expected `]]` to close array-of-tables header, found \(describe(peek()))")
            }
            advance()
        }

        var table = root
        for (offset, segment) in segments.enumerated() {
            let isLast = offset == segments.count - 1
            if isLast {
                table = isArrayHeader
                    ? try appendArrayElement(parent: table, name: segment.name, at: segment.position)
                    : try openExplicitTable(parent: table, name: segment.name, at: segment.position)
            } else {
                table = try openParentTable(parent: table, name: segment.name, at: segment.position)
            }
        }
        current = table
    }

    private func openExplicitTable(
        parent: TOMLTableBuilder,
        name: String,
        at position: TOMLPosition
    ) throws(TOMLError) -> TOMLTableBuilder {
        if parent.arrays[name] != nil {
            throw failure("key `\(name)` is an array of tables and cannot be redefined as a table", at: position)
        }
        if let existing = parent.children[name] {
            switch existing.origin {
            case .implicitHeader:
                existing.origin = .header
                return existing
            case .header:
                throw failure("table `\(name)` is already defined", at: position)
            case .dotted:
                throw failure("table `\(name)` was already defined by dotted keys", at: position)
            case .inline:
                throw failure("key `\(name)` is already defined", at: position)
            }
        }
        if parent.values[name] != nil {
            throw failure("key `\(name)` is already defined as a value", at: position)
        }
        let child = TOMLTableBuilder(origin: .header, position: position)
        parent.children[name] = child
        parent.keyPositions[name] = position
        return child
    }

    /// Handles `[[name]]`: appends a fresh header table to the array at `name`,
    /// creating the array on the first occurrence.
    private func appendArrayElement(
        parent: TOMLTableBuilder,
        name: String,
        at position: TOMLPosition
    ) throws(TOMLError) -> TOMLTableBuilder {
        let element = TOMLTableBuilder(origin: .header, position: position)
        if let array = parent.arrays[name] {
            array.elements.append(element)
            return element
        }
        if parent.children[name] != nil {
            throw failure(
                "table `\(name)` is already defined and cannot be redefined as an array of tables",
                at: position
            )
        }
        if parent.values[name] != nil {
            throw failure(
                "key `\(name)` is already defined as a value and cannot be redefined as an array of tables",
                at: position
            )
        }
        let array = TOMLTableArray(position: position)
        array.elements.append(element)
        parent.arrays[name] = array
        parent.keyPositions[name] = position
        return element
    }

    /// Resolves an intermediate header segment. An array-of-tables segment
    /// refers to its most recently appended element, per TOML header rules.
    private func openParentTable(
        parent: TOMLTableBuilder,
        name: String,
        at position: TOMLPosition
    ) throws(TOMLError) -> TOMLTableBuilder {
        if let array = parent.arrays[name] {
            guard let last = array.elements.last else {
                throw failure("array of tables `\(name)` has no elements", at: position)
            }
            return last
        }
        if let existing = parent.children[name] {
            switch existing.origin {
            case .dotted:
                throw failure("table `\(name)` was already defined by dotted keys", at: position)
            case .implicitHeader, .header, .inline:
                return existing
            }
        }
        if parent.values[name] != nil {
            throw failure(
                "key `\(name)` cannot be used as a table because it is already defined as a value",
                at: position
            )
        }
        let child = TOMLTableBuilder(origin: .implicitHeader, position: position)
        parent.children[name] = child
        parent.keyPositions[name] = position
        return child
    }

    // MARK: Insertion

    func insert(
        _ value: TOMLValue,
        path: [(name: String, position: TOMLPosition)],
        into table: TOMLTableBuilder
    ) throws(TOMLError) {
        guard let leaf = path.last else { return }
        var target = table
        for segment in path.dropLast() {
            if target.arrays[segment.name] != nil {
                throw failure(
                    "key `\(segment.name)` is an array of tables and cannot be extended with dotted keys",
                    at: segment.position
                )
            }
            if let existing = target.children[segment.name] {
                switch existing.origin {
                case .dotted:
                    target = existing
                case .header, .implicitHeader:
                    throw failure(
                        "table `\(segment.name)` was already defined by a header and cannot be extended with dotted keys",
                        at: segment.position
                    )
                case .inline:
                    throw failure("inline table `\(segment.name)` cannot be extended", at: segment.position)
                }
            } else if target.values[segment.name] != nil {
                throw failure("key `\(segment.name)` is already defined as a value", at: segment.position)
            } else {
                let child = TOMLTableBuilder(origin: .dotted, position: segment.position)
                target.children[segment.name] = child
                target.keyPositions[segment.name] = segment.position
                target = child
            }
        }
        if target.values[leaf.name] != nil
            || target.children[leaf.name] != nil
            || target.arrays[leaf.name] != nil {
            throw failure("duplicate key `\(leaf.name)`", at: leaf.position)
        }
        target.values[leaf.name] = value
        target.keyPositions[leaf.name] = leaf.position
    }
}
