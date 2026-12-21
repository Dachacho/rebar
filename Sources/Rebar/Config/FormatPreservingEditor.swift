import Foundation

/// Format-preserving TOML edits (SPEC §14.9). Edits only the value span of an
/// existing key; inserts missing keys at the end of their table (creating the
/// table at the end of the file with the schema's one-line comment); removes a
/// key by deleting its line. Comments, blank lines and order are never touched.
struct FormatPreservingEditor: Sendable {
    private var text: String

    init(source: String) {
        self.text = source
    }

    var source: String { text }

    // MARK: - Public edits

    /// Sets a key. Existing keys replace only their value token; missing keys
    /// are inserted at the end of their table (or in a new table at EOF).
    mutating func set(
        path: [String],
        rawValue: String,
        comment: String? = nil,
        tableComment: String? = nil
    ) throws {
        let parsed: TOMLValue
        do {
            parsed = try TOMLParser.parse(text)
        } catch {
            throw FormatEditorError.invalidSource(error.description)
        }
        let doc = normalizedComment(comment)
        let tableDoc = normalizedComment(tableComment)
        if let existing = Self.lookup(parsed, path: path) {
            var view = EditorText(text)
            guard let start = view.offset(line: existing.position.line, column: existing.position.column) else {
                throw FormatEditorError.invalidPosition
            }
            let end = view.valueEnd(from: start)
            view.replace(start..<end, with: rawValue)
            text = view.string(in: 0..<view.scalars.count)
            return
        }
        try insert(path: path, rawValue: rawValue, comment: doc, tableComment: tableDoc, parsed: parsed)
    }

    /// Convenience overload driven by the schema (adds the schema's one-line doc).
    mutating func set(schema key: ConfigKey, rawValue: String) throws {
        try set(
            path: key.pathComponents,
            rawValue: rawValue,
            comment: key.doc,
            tableComment: ConfigSchema.tableDoc(key.tablePath)
        )
    }

    /// Removes a key by deleting its whole line. Missing keys are a no-op.
    mutating func remove(path: [String]) throws {
        let parsed: TOMLValue
        do {
            parsed = try TOMLParser.parse(text)
        } catch {
            throw FormatEditorError.invalidSource(error.description)
        }
        guard let existing = Self.lookup(parsed, path: path) else { return }
        var view = EditorText(text)
        let line = view.line(of: view.offset(line: existing.position.line, column: existing.position.column) ?? 0)
        view.replace(view.fullRange(line), with: "")
        text = view.string(in: 0..<view.scalars.count)
    }

    /// Appends a new `[[name]]` block at the end of the file, keeping everything before it.
    mutating func appendArrayTable(
        name: String,
        fields: [(key: String, rawValue: String, comment: String?)],
        tableComment: String? = nil
    ) throws {
        let parsed: TOMLValue
        do {
            parsed = try TOMLParser.parse(text)
        } catch {
            throw FormatEditorError.invalidSource(error.description)
        }
        _ = parsed
        var view = EditorText(text)
        var addition = ""
        if !view.scalars.isEmpty {
            if view.scalars.last != "\n" { addition += view.newline }
            if !endsWithBlankLine(view.scalars) { addition += view.newline }
        }
        if let tableDoc = normalizedComment(tableComment) {
            addition += "# \(tableDoc)" + view.newline
        }
        addition += "[[\(TOMLScalar.key(name))]]" + view.newline
        for field in fields {
            addition += keyLine(key: field.key, rawValue: field.rawValue, comment: field.comment, newline: view.newline)
        }
        view.replace(view.scalars.count..<view.scalars.count, with: addition)
        text = view.string(in: 0..<view.scalars.count)
    }

    /// Removes the `index`-th `[[name]]` block (header through its last key line),
    /// leaving surrounding comments and blank lines intact.
    mutating func removeArrayTableElement(name: String, index: Int) throws {
        let parsed: TOMLValue
        do {
            parsed = try TOMLParser.parse(text)
        } catch {
            throw FormatEditorError.invalidSource(error.description)
        }
        var view = EditorText(text)
        let headers = (0..<view.lineCount).filter { line in
            guard let header = view.headerPath(line) else { return false }
            return header.isArray && header.path == [name]
        }
        guard index >= 0, index < headers.count else { throw FormatEditorError.missingElement }
        let headerLine = headers[index]
        let blockEnd = headers[(index + 1)...].first ?? view.lineCount
        let lastLine = lastKeyLine(
            parsed: parsed, path: [name], index: index,
            headerLine: headerLine, blockEnd: blockEnd,
            in: view
        ) ?? headerLine
        view.replace(view.fullRange(headerLine).lowerBound..<view.fullRange(lastLine).upperBound, with: "")
        text = view.string(in: 0..<view.scalars.count)
    }

    // MARK: - Insertion

    private mutating func insert(
        path: [String], rawValue: String, comment: String?, tableComment: String?, parsed: TOMLValue
    ) throws {
        var view = EditorText(text)
        let tablePath = Array(path.dropLast())
        let key = path.last ?? ""
        let line = keyLine(key: key, rawValue: rawValue, comment: comment, newline: view.newline)

        // Array-of-tables element: ["rules", 3, "hide"].
        if let arrayName = tablePath.first, tablePath.count == 2, let elementIndex = Int(tablePath[1]) {
            let headers = (0..<view.lineCount).filter { line in
                guard let header = view.headerPath(line) else { return false }
                return header.isArray && header.path == [arrayName]
            }
            guard elementIndex >= 0, elementIndex < headers.count else { throw FormatEditorError.missingElement }
            let headerLine = headers[elementIndex]
            let blockEnd = headers[(elementIndex + 1)...].first ?? view.lineCount
            let lastLine = lastKeyLine(
                parsed: parsed, path: [arrayName], index: elementIndex,
                headerLine: headerLine, blockEnd: blockEnd, in: view
            ) ?? headerLine
            insertAfter(line: lastLine, content: line, in: &view)
            text = view.string(in: 0..<view.scalars.count)
            return
        }

        // Named table header `[a.b]`.
        if !tablePath.isEmpty {
            let headers = (0..<view.lineCount).filter { line in
                guard let header = view.headerPath(line) else { return false }
                return !header.isArray && header.path == tablePath
            }
            if let headerLine = headers.first {
                let blockEnd = (headerLine + 1..<view.lineCount).first(where: { view.isHeaderLine($0) }) ?? view.lineCount
                let lastLine = lastNamedKeyLine(
                    parsed: parsed, tablePath: tablePath,
                    headerLine: headerLine, blockEnd: blockEnd, in: view
                ) ?? headerLine
                insertAfter(line: lastLine, content: line, in: &view)
                text = view.string(in: 0..<view.scalars.count)
                return
            }
            createTable(
                tablePath: tablePath, keyLine: line, tableComment: tableComment, view: &view
            )
            text = view.string(in: 0..<view.scalars.count)
            return
        }

        // Root table: end of the root keys, before the first table header.
        let firstHeader = (0..<view.lineCount).first(where: { view.isHeaderLine($0) })
        let rootEnd = firstHeader ?? view.lineCount
        let lastLine = lastNamedKeyLine(
            parsed: parsed, tablePath: [], headerLine: -1, blockEnd: rootEnd, in: view
        )
        if let lastLine {
            insertAfter(line: lastLine, content: line, in: &view)
        } else if firstHeader != nil {
            let offset = view.lineStarts[0]
            view.replace(offset..<offset, with: line + view.newline)
        } else {
            let offset = view.scalars.count
            let prefix = view.scalars.isEmpty || view.scalars.last == "\n" ? "" : view.newline
            view.replace(offset..<offset, with: prefix + line + view.newline)
        }
        text = view.string(in: 0..<view.scalars.count)
    }

    private func createTable(
        tablePath: [String], keyLine: String, tableComment: String?, view: inout EditorText
    ) {
        var addition = ""
        if !view.scalars.isEmpty {
            if view.scalars.last != "\n" { addition += view.newline }
            if !endsWithBlankLine(view.scalars) { addition += view.newline }
        }
        if let tableDoc = normalizedComment(tableComment) {
            addition += "# \(tableDoc)" + view.newline
        }
        let header = "[" + tablePath.map { TOMLScalar.key($0) }.joined(separator: ".") + "]"
        addition += header + view.newline + keyLine + view.newline
        view.replace(view.scalars.count..<view.scalars.count, with: addition)
    }

    private func insertAfter(line: Int, content: String, in view: inout EditorText) {
        let offset = view.contentRange(line).upperBound
        view.replace(offset..<offset, with: view.newline + content)
    }

    private func keyLine(key: String, rawValue: String, comment: String?, newline: String) -> String {
        var line = "\(TOMLScalar.key(key)) = \(rawValue)"
        if let comment = normalizedComment(comment) {
            line += "  # \(comment)"
        }
        return line
    }

    // MARK: - Lookup helpers

    private func lastNamedKeyLine(
        parsed: TOMLValue, tablePath: [String], headerLine: Int, blockEnd: Int, in view: EditorText
    ) -> Int? {
        guard let tableValue = tablePath.isEmpty ? parsed : Self.lookup(parsed, path: tablePath),
              case .table(let table) = tableValue.kind else { return nil }
        var lines: [Int] = []
        for entry in table.entries.values {
            let line = entry.position.line - 1
            if line > headerLine, line < blockEnd { lines.append(line) }
        }
        return lines.max()
    }

    private func lastKeyLine(
        parsed: TOMLValue, path: [String], index: Int, headerLine: Int, blockEnd: Int, in view: EditorText
    ) -> Int? {
        guard let array = Self.lookup(parsed, path: path), case .array(let elements) = array.kind,
              index >= 0, index < elements.count, case .table(let table) = elements[index].kind else { return nil }
        var lines: [Int] = []
        for entry in table.entries.values {
            let line = entry.position.line - 1
            if line > headerLine, line < blockEnd { lines.append(line) }
        }
        return lines.max()
    }

    static func lookup(_ root: TOMLValue, path: [String]) -> TOMLValue? {
        var current: TOMLValue? = root
        for segment in path {
            guard let value = current else { return nil }
            if case .table(let table) = value.kind {
                current = table.entries[segment]
            } else if case .array(let items) = value.kind, let index = Int(segment) {
                current = index >= 0 && index < items.count ? items[index] : nil
            } else {
                return nil
            }
        }
        return current
    }

    private func endsWithBlankLine(_ scalars: [Unicode.Scalar]) -> Bool {
        guard let last = scalars.last, last == "\n" else { return false }
        var cursor = scalars.count - 2
        if cursor >= 0, scalars[cursor] == "\r" { cursor -= 1 }
        guard cursor >= 0 else { return false }
        if scalars[cursor] == "\n" { return true }
        if scalars[cursor] == "\r", cursor > 0, scalars[cursor - 1] == "\n" { return true }
        return false
    }

    private func normalizedComment(_ value: String?) -> String? {
        guard let value else { return nil }
        let singleLine = value
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return singleLine.isEmpty ? nil : singleLine
    }
}

enum FormatEditorError: Error, Sendable, Equatable, CustomStringConvertible {
    case invalidSource(String)
    case invalidPosition
    case missingElement

    var description: String {
        switch self {
        case .invalidSource(let message): "cannot edit invalid TOML: \(message)"
        case .invalidPosition: "could not locate the key in the source"
        case .missingElement: "the indexed table element does not exist"
        }
    }
}

/// Encodes values back to TOML tokens for the editor.
enum TOMLScalar {
    static func key(_ name: String) -> String {
        let bare = !name.isEmpty && name.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            let alpha = (v >= 0x61 && v <= 0x7A) || (v >= 0x41 && v <= 0x5A)
            let digit = v >= 0x30 && v <= 0x39
            return alpha || digit || scalar == "_" || scalar == "-"
        }
        return bare ? name : string(name)
    }

    static func string(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x5C: out += "\\\\"
            case 0x22: out += "\\\""
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    let hex = String(scalar.value, radix: 16, uppercase: true)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    static func bool(_ flag: Bool) -> String { flag ? "true" : "false" }
    static func int(_ value: Int) -> String { String(value) }

    static func double(_ value: Double) -> String {
        if value.isFinite, value == value.rounded(), abs(value) < 1e15 {
            return String(Int(value))
        }
        return String(value)
    }

    static func stringArray(_ values: [String]) -> String {
        "[" + values.map(string).joined(separator: ", ") + "]"
    }

    static func layoutSlot(_ slot: LayoutSlot) -> String {
        switch slot {
        case .module(let name): string(name)
        case .group(let names): "[" + names.map(string).joined(separator: ", ") + "]"
        }
    }

    static func layout(_ slots: [LayoutSlot]) -> String {
        "[" + slots.map(layoutSlot).joined(separator: ", ") + "]"
    }

    static func rawValue(_ value: SchemaValue) -> String {
        switch value {
        case .bool(let flag): bool(flag)
        case .int(let number): int(number)
        case .double(let number): double(number)
        case .string(let text): string(text)
        case .stringArray(let items): stringArray(items)
        }
    }

    static func colorHex(_ color: RGBA) -> String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        func hex2(_ value: Int) -> String {
            let digits = String(value, radix: 16)
            return digits.count < 2 ? "0" + digits : digits
        }
        let base = "#" + hex2(byte(color.r)) + hex2(byte(color.g)) + hex2(byte(color.b))
        let alpha = byte(color.a)
        return alpha < 255 ? base + hex2(alpha) : base
    }

    static func colorPair(_ pair: ColorPair) -> String {
        if pair.dark == pair.light { return string(colorHex(pair.dark)) }
        return "{ dark = \(string(colorHex(pair.dark))), light = \(string(colorHex(pair.light))) }"
    }
}
