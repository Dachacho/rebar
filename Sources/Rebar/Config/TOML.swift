import Foundation

/// A 1-based line/column location in a TOML source string.
struct TOMLPosition: Sendable, Equatable {
    var line: Int
    var column: Int
}

/// A syntax error with a 1-based source location.
struct TOMLError: Error, Sendable, Equatable, CustomStringConvertible {
    var line: Int
    var column: Int
    var message: String

    var description: String {
        "\(line):\(column): \(message)"
    }
}

/// A TOML table: its entries plus the source location where each direct key
/// (including segments of dotted keys and `[a.b]` headers) was defined.
struct TOMLTable: Sendable, Equatable {
    var entries: [String: TOMLValue]
    var keyPositions: [String: TOMLPosition]

    static let empty = TOMLTable(entries: [:], keyPositions: [:])
}

/// A parsed TOML value together with the location of its first character.
struct TOMLValue: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case string(String)
        case integer(Int)
        case float(Double)
        case boolean(Bool)
        case array([TOMLValue])
        case table(TOMLTable)
    }

    var kind: Kind
    var position: TOMLPosition

    /// Looks up a key when this value is a table; `nil` otherwise.
    subscript(key: String) -> TOMLValue? {
        guard case .table(let table) = kind else { return nil }
        return table.entries[key]
    }
}

/// Hand-written TOML subset parser. See `.opencode/contract.md` §1.
enum TOMLParser {
    /// Parses `source` and returns the root table as a `.table` value at 1:1.
    /// Empty, whitespace-only, or comment-only input yields an empty root table.
    static func parse(_ source: String) throws(TOMLError) -> TOMLValue {
        var engine = TOMLParserEngine(source: source)
        let table = try engine.parseDocument()
        return TOMLValue(kind: .table(table), position: TOMLPosition(line: 1, column: 1))
    }
}
