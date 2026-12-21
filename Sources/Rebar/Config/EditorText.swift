import Foundation

/// Scalar-indexed view of a TOML source string. The parser counts positions in
/// Unicode scalars, so the editor does too; unchanged bytes are preserved as-is.
struct EditorText {
    var scalars: [Unicode.Scalar]
    /// Scalar offset of the start of each 0-based line.
    private(set) var lineStarts: [Int]

    init(_ source: String) {
        scalars = Array(source.unicodeScalars)
        var starts = [0]
        for (index, scalar) in scalars.enumerated() where scalar == "\n" {
            starts.append(index + 1)
        }
        lineStarts = starts
    }

    var lineCount: Int { lineStarts.count }
    var usesCRLF: Bool {
        for index in scalars.indices where scalars[index] == "\n" {
            return index > 0 && scalars[index - 1] == "\r"
        }
        return false
    }
    var newline: String { usesCRLF ? "\r\n" : "\n" }

    func offset(line: Int, column: Int) -> Int? {
        guard line >= 1, line <= lineStarts.count, column >= 1 else { return nil }
        let value = lineStarts[line - 1] + column - 1
        return value <= scalars.count ? value : nil
    }

    func line(of offset: Int) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// Content bounds of a 0-based line, excluding `\n` and a preceding `\r`.
    func contentRange(_ line: Int) -> Range<Int> {
        guard line >= 0, line < lineStarts.count else { return 0..<0 }
        let start = lineStarts[line]
        var end = line + 1 < lineStarts.count ? lineStarts[line + 1] - 1 : scalars.count
        if end > start, scalars[end - 1] == "\r" { end -= 1 }
        return start..<end
    }

    /// Full bounds including the line terminator.
    func fullRange(_ line: Int) -> Range<Int> {
        guard line >= 0, line < lineStarts.count else { return 0..<0 }
        let start = lineStarts[line]
        let end = line + 1 < lineStarts.count ? lineStarts[line + 1] : scalars.count
        return start..<end
    }

    func lineString(_ line: Int) -> String {
        let range = contentRange(line)
        return String(String.UnicodeScalarView(scalars[range]))
    }

    func string(in range: Range<Int>) -> String {
        let bounded = max(0, min(range.lowerBound, scalars.count))..<max(0, min(range.upperBound, scalars.count))
        return String(String.UnicodeScalarView(scalars[bounded]))
    }

    mutating func replace(_ range: Range<Int>, with replacement: String) {
        scalars.replaceSubrange(range, with: replacement.unicodeScalars)
        reindex()
    }

    private mutating func reindex() {
        var starts = [0]
        for (index, scalar) in scalars.enumerated() where scalar == "\n" {
            starts.append(index + 1)
        }
        lineStarts = starts
    }

    /// True when the line has no non-whitespace content or starts a comment.
    func isBlankOrComment(_ line: Int) -> Bool {
        let range = contentRange(line)
        for scalar in scalars[range] {
            if scalar == " " || scalar == "\t" { continue }
            return scalar == "#"
        }
        return true
    }

    func isHeaderLine(_ line: Int) -> Bool {
        let range = contentRange(line)
        var index = range.lowerBound
        while index < range.upperBound, scalars[index] == " " || scalars[index] == "\t" { index += 1 }
        return index < range.upperBound && scalars[index] == "["
    }

    /// Parses a `[table]` or `[[array]]` header line into its dotted path.
    func headerPath(_ line: Int) -> (path: [String], isArray: Bool)? {
        let range = contentRange(line)
        var index = range.lowerBound
        while index < range.upperBound, scalars[index] == " " || scalars[index] == "\t" { index += 1 }
        guard index < range.upperBound, scalars[index] == "[" else { return nil }
        index += 1
        var isArray = false
        if index < range.upperBound, scalars[index] == "[" {
            isArray = true
            index += 1
        }
        var segments: [String] = []
        while true {
            while index < range.upperBound, scalars[index] == " " || scalars[index] == "\t" { index += 1 }
            guard index < range.upperBound else { return nil }
            let scalar = scalars[index]
            if scalar == "\"" {
                guard let parsed = Self.scanBasicString(scalars, from: index, limit: range.upperBound) else { return nil }
                segments.append(parsed.value)
                index = parsed.end
            } else if scalar == "'" {
                guard let parsed = Self.scanLiteralString(scalars, from: index, limit: range.upperBound) else { return nil }
                segments.append(parsed.value)
                index = parsed.end
            } else {
                let start = index
                while index < range.upperBound {
                    let c = scalars[index]
                    let isBare = (c.value >= 0x61 && c.value <= 0x7A)
                        || (c.value >= 0x41 && c.value <= 0x5A)
                        || (c.value >= 0x30 && c.value <= 0x39)
                        || c == "_" || c == "-"
                    if !isBare { break }
                    index += 1
                }
                guard index > start else { return nil }
                segments.append(String(String.UnicodeScalarView(scalars[start..<index])))
            }
            while index < range.upperBound, scalars[index] == " " || scalars[index] == "\t" { index += 1 }
            guard index < range.upperBound else { return nil }
            if scalars[index] == "." {
                index += 1
                continue
            }
            if scalars[index] == "]" {
                index += 1
                if isArray {
                    guard index < range.upperBound, scalars[index] == "]" else { return nil }
                    index += 1
                }
                // Only whitespace or a comment may follow the closing bracket.
                while index < range.upperBound, scalars[index] == " " || scalars[index] == "\t" { index += 1 }
                if index < range.upperBound, scalars[index] != "#" { return nil }
                return (segments, isArray)
            }
            return nil
        }
    }

    // MARK: - Value scanning

    /// End offset (exclusive) of the TOML value that starts at `start`.
    func valueEnd(from start: Int) -> Int {
        let limit = scalars.count
        guard start < limit else { return start }
        let first = scalars[start]
        if first == "\"" {
            return Self.scanBasicString(scalars, from: start, limit: limit)?.end ?? limit
        }
        if first == "'" {
            return Self.scanLiteralString(scalars, from: start, limit: limit)?.end ?? limit
        }
        var index = start
        var depth = 0
        while index < limit {
            let scalar = scalars[index]
            if scalar == "\"" {
                index = Self.scanBasicString(scalars, from: index, limit: limit)?.end ?? limit
                continue
            }
            if scalar == "'" {
                index = Self.scanLiteralString(scalars, from: index, limit: limit)?.end ?? limit
                continue
            }
            if scalar == "#" {
                if depth == 0 { return index }
                while index < limit, scalars[index] != "\n" { index += 1 }
                continue
            }
            if scalar == "[" || scalar == "{" {
                depth += 1
                index += 1
                continue
            }
            if scalar == "]" || scalar == "}" {
                index += 1
                if depth > 0 { depth -= 1 }
                if depth == 0 { return index }
                continue
            }
            if depth == 0 {
                if scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "," {
                    return index
                }
            }
            index += 1
        }
        return index
    }

    static func scanBasicString(
        _ scalars: [Unicode.Scalar], from start: Int, limit: Int
    ) -> (value: String, end: Int)? {
        guard start < limit, scalars[start] == "\"" else { return nil }
        var index = start + 1
        var value: [Unicode.Scalar] = []
        while index < limit {
            let scalar = scalars[index]
            if scalar == "\"" { return (String(String.UnicodeScalarView(value)), index + 1) }
            if scalar == "\n" { return nil }
            if scalar == "\\" {
                index += 1
                guard index < limit else { return nil }
                let escaped = scalars[index]
                switch escaped {
                case "b": value.append("\u{08}")
                case "t": value.append("\t")
                case "n": value.append("\n")
                case "f": value.append("\u{0C}")
                case "r": value.append("\r")
                case "\"": value.append("\"")
                case "\\": value.append("\\")
                case "u", "U":
                    let digits = escaped == "u" ? 4 : 8
                    var code: UInt32 = 0
                    for offset in 1...digits {
                        guard index + offset < limit, let digit = hexValue(scalars[index + offset]) else { return nil }
                        code = code * 16 + digit
                    }
                    guard let unicode = Unicode.Scalar(code) else { return nil }
                    value.append(unicode)
                    index += digits
                default: return nil
                }
                index += 1
                continue
            }
            value.append(scalar)
            index += 1
        }
        return nil
    }

    static func scanLiteralString(
        _ scalars: [Unicode.Scalar], from start: Int, limit: Int
    ) -> (value: String, end: Int)? {
        guard start < limit, scalars[start] == "'" else { return nil }
        var index = start + 1
        var value: [Unicode.Scalar] = []
        while index < limit {
            let scalar = scalars[index]
            if scalar == "'" { return (String(String.UnicodeScalarView(value)), index + 1) }
            if scalar == "\n" { return nil }
            value.append(scalar)
            index += 1
        }
        return nil
    }

    private static func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        let v = scalar.value
        if v >= 0x30, v <= 0x39 { return v - 0x30 }
        if v >= 0x41, v <= 0x46 { return v - 0x41 + 10 }
        if v >= 0x61, v <= 0x66 { return v - 0x61 + 10 }
        return nil
    }
}
