import Foundation

// MARK: - Mutable table under construction

/// Tracks how a table was created so redefinitions can be rejected:
/// - `.header`: opened by a `[a]` header or appended by `[[a]]`; cannot be reopened.
/// - `.implicitHeader`: created as a parent of `[a.b]` / `[[a.b]]`; may later be opened by `[a]`.
/// - `.dotted`: created by a dotted key `a.b = 1`; extensible by dotted keys, not headers.
/// - `.inline`: root of an inline table; never attached to the main tree.
final class TOMLTableBuilder {
    enum Origin {
        case implicitHeader
        case header
        case dotted
        case inline
    }

    var origin: Origin
    /// Position of the key segment or `[[header]]` that created this table.
    let position: TOMLPosition
    var values: [String: TOMLValue] = [:]
    var children: [String: TOMLTableBuilder] = [:]
    var arrays: [String: TOMLTableArray] = [:]
    var keyPositions: [String: TOMLPosition] = [:]

    init(origin: Origin, position: TOMLPosition) {
        self.origin = origin
        self.position = position
    }

    func freeze() -> TOMLTable {
        var entries = values
        for (key, child) in children {
            entries[key] = TOMLValue(kind: .table(child.freeze()), position: child.position)
        }
        for (key, array) in arrays {
            let elements = array.elements.map { element in
                TOMLValue(kind: .table(element.freeze()), position: element.position)
            }
            entries[key] = TOMLValue(kind: .array(elements), position: array.position)
        }
        return TOMLTable(entries: entries, keyPositions: keyPositions)
    }
}

/// Array created by `[[name]]` headers; each header appends one table element.
/// `position` is the key segment of the first `[[name]]` header.
final class TOMLTableArray {
    let position: TOMLPosition
    var elements: [TOMLTableBuilder] = []

    init(position: TOMLPosition) {
        self.position = position
    }
}
