import Foundation

// MARK: - Values (strings, numbers, booleans, arrays, inline tables)

extension TOMLParserEngine {
    mutating func parseValue() throws(TOMLError) -> TOMLValue {
        let position = here
        guard let scalar = peek() else {
            throw failure("expected a value, found end of input")
        }
        let kind: TOMLValue.Kind
        if scalar == "\"" || scalar == "'" {
            try rejectMultilineString()
            if scalar == "\"" {
                kind = .string(try parseBasicString())
            } else {
                kind = .string(try parseLiteralString())
            }
        } else if scalar == "[" {
            kind = .array(try parseArray())
        } else if scalar == "{" {
            kind = .table(try parseInlineTable())
        } else if scalar == "t" || scalar == "f" {
            kind = .boolean(try parseBoolean())
        } else if isDigit(scalar) || scalar == "+" || scalar == "-" || scalar == "i" || scalar == "n" {
            kind = try parseNumber()
        } else {
            throw failure("expected a value, found \(describe(scalar))")
        }
        return TOMLValue(kind: kind, position: position)
    }

    // MARK: Booleans

    private mutating func parseBoolean() throws(TOMLError) -> Bool {
        if matchKeyword("true") { return true }
        if matchKeyword("false") { return false }
        throw failure("invalid boolean; expected `true` or `false`")
    }

    mutating func matchKeyword(_ keyword: String) -> Bool {
        let keywordScalars = Array(keyword.unicodeScalars)
        for (offset, expected) in keywordScalars.enumerated() where peek(offset) != expected {
            return false
        }
        if let trailing = peek(keywordScalars.count), isBareKeyCharacter(trailing) {
            return false
        }
        for _ in keywordScalars.indices {
            advance()
        }
        return true
    }

    // MARK: Strings

    mutating func parseBasicString() throws(TOMLError) -> String {
        let start = here
        advance() // opening `"`
        var result = ""
        while true {
            guard let scalar = peek() else {
                throw failure("unterminated string", at: start)
            }
            if scalar == "\"" {
                advance()
                return result
            }
            if scalar == "\n" {
                throw failure("unterminated string", at: start)
            }
            if scalar == "\\" {
                let escapePosition = here
                advance()
                try parseEscape(into: &result, escapePosition: escapePosition)
                continue
            }
            if scalar == "\r" || (scalar.value < 0x20 && scalar != "\t") || scalar.value == 0x7F {
                throw failure("control character \(describe(scalar)) is not allowed in a string")
            }
            result.unicodeScalars.append(scalar)
            advance()
        }
    }

    private mutating func parseEscape(into result: inout String, escapePosition: TOMLPosition) throws(TOMLError) {
        guard let scalar = peek() else {
            throw failure("unterminated escape sequence", at: escapePosition)
        }
        advance()
        switch scalar {
        case "b": result.unicodeScalars.append("\u{08}")
        case "t": result.unicodeScalars.append("\t")
        case "n": result.unicodeScalars.append("\n")
        case "f": result.unicodeScalars.append("\u{0C}")
        case "r": result.unicodeScalars.append("\r")
        case "\"": result.unicodeScalars.append("\"")
        case "\\": result.unicodeScalars.append("\\")
        case "u": try appendUnicodeEscape(digits: 4, into: &result, escapePosition: escapePosition)
        case "U": try appendUnicodeEscape(digits: 8, into: &result, escapePosition: escapePosition)
        case "\n":
            throw failure("unterminated string", at: escapePosition)
        default:
            throw failure("invalid escape sequence `\\\(scalar)`", at: escapePosition)
        }
    }

    private mutating func appendUnicodeEscape(
        digits: Int,
        into result: inout String,
        escapePosition: TOMLPosition
    ) throws(TOMLError) {
        var value: UInt32 = 0
        for _ in 0..<digits {
            guard let scalar = peek(), let digit = hexDigit(scalar) else {
                throw failure("expected \(digits) hex digits in unicode escape, found \(describe(peek()))")
            }
            value = value * 16 + digit
            advance()
        }
        guard let scalar = Unicode.Scalar(value) else {
            throw failure("invalid unicode scalar in escape sequence", at: escapePosition)
        }
        result.unicodeScalars.append(scalar)
    }

    private func hexDigit(_ scalar: Unicode.Scalar) -> UInt32? {
        let value = scalar.value
        if value >= 0x30 && value <= 0x39 { return value - 0x30 }
        if value >= 0x41 && value <= 0x46 { return value - 0x41 + 10 }
        if value >= 0x61 && value <= 0x66 { return value - 0x61 + 10 }
        return nil
    }

    mutating func parseLiteralString() throws(TOMLError) -> String {
        let start = here
        advance() // opening `'`
        var result = ""
        while true {
            guard let scalar = peek() else {
                throw failure("unterminated string", at: start)
            }
            if scalar == "'" {
                advance()
                return result
            }
            if scalar == "\n" {
                throw failure("unterminated string", at: start)
            }
            if scalar == "\r" || (scalar.value < 0x20 && scalar != "\t") || scalar.value == 0x7F {
                throw failure("control character \(describe(scalar)) is not allowed in a string")
            }
            result.unicodeScalars.append(scalar)
            advance()
        }
    }

    // MARK: Numbers

    private mutating func parseNumber() throws(TOMLError) -> TOMLValue.Kind {
        let position = here
        var sign = ""
        if let scalar = peek(), scalar == "+" || scalar == "-" {
            if scalar == "-" { sign = "-" }
            advance()
        }
        if let scalar = peek(), scalar == "i" || scalar == "n" {
            if matchKeyword("inf") {
                return .float(sign == "-" ? -Double.infinity : Double.infinity)
            }
            if matchKeyword("nan") {
                return .float(Double.nan)
            }
            throw failure("invalid number", at: position)
        }
        let integerDigits = try scanDigits(allowLeadingZeros: false)
        if let scalar = peek(), scalar == "." {
            advance()
            let fractionDigits = try scanDigits(allowLeadingZeros: true)
            let exponent = try scanOptionalExponent()
            return try makeFloat(
                sign: sign,
                integer: integerDigits,
                fraction: fractionDigits,
                exponent: exponent,
                position: position
            )
        }
        if let scalar = peek(), scalar == "e" || scalar == "E" {
            let exponent = try scanExponent()
            return try makeFloat(
                sign: sign,
                integer: integerDigits,
                fraction: nil,
                exponent: exponent,
                position: position
            )
        }
        guard let value = Int(sign + integerDigits) else {
            throw failure("integer is out of range", at: position)
        }
        return .integer(value)
    }

    private mutating func scanDigits(allowLeadingZeros: Bool) throws(TOMLError) -> String {
        guard let first = peek(), isDigit(first) else {
            throw failure("expected a digit, found \(describe(peek()))")
        }
        var digits = ""
        if !allowLeadingZeros && first == "0" {
            digits.append("0")
            advance()
            if let next = peek(), isDigit(next) || next == "_" {
                throw failure("leading zeros are not allowed in numbers")
            }
            return digits
        }
        while let scalar = peek() {
            if isDigit(scalar) {
                digits.unicodeScalars.append(scalar)
                advance()
            } else if scalar == "_" {
                let underscorePosition = here
                guard let next = peek(1), isDigit(next) else {
                    throw failure("underscores in numbers must be between digits", at: underscorePosition)
                }
                advance()
            } else {
                break
            }
        }
        return digits
    }

    private mutating func scanOptionalExponent() throws(TOMLError) -> String? {
        guard let scalar = peek(), scalar == "e" || scalar == "E" else { return nil }
        return try scanExponent()
    }

    private mutating func scanExponent() throws(TOMLError) -> String {
        advance() // `e` / `E`
        var text = "e"
        if let scalar = peek(), scalar == "+" || scalar == "-" {
            if scalar == "-" { text = "e-" }
            advance()
        }
        let digits = try scanDigits(allowLeadingZeros: true)
        return text + digits
    }

    private func makeFloat(
        sign: String,
        integer: String,
        fraction: String?,
        exponent: String?,
        position: TOMLPosition
    ) throws(TOMLError) -> TOMLValue.Kind {
        var literal = sign + integer
        if let fraction {
            literal += "." + fraction
        }
        if let exponent {
            literal += exponent
        }
        guard let value = Double(literal), value.isFinite else {
            throw failure("float is out of range", at: position)
        }
        return .float(value)
    }

    // MARK: Arrays

    private mutating func parseArray() throws(TOMLError) -> [TOMLValue] {
        let start = here
        advance() // `[`
        var elements: [TOMLValue] = []
        while true {
            skipArrayTrivia()
            guard let scalar = peek() else {
                throw failure("unterminated array", at: start)
            }
            if scalar == "]" {
                advance()
                return elements
            }
            elements.append(try parseValue())
            skipArrayTrivia()
            guard let next = peek() else {
                throw failure("unterminated array", at: start)
            }
            if next == "," {
                advance()
                continue
            }
            if next == "]" {
                advance()
                return elements
            }
            throw failure("expected `,` or `]` in array, found \(describe(next))")
        }
    }

    private mutating func skipArrayTrivia() {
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

    // MARK: Inline tables

    private mutating func parseInlineTable() throws(TOMLError) -> TOMLTable {
        let start = here
        advance() // `{`
        let builder = TOMLTableBuilder(origin: .inline, position: start)
        while true {
            skipHorizontalSpace()
            guard let scalar = peek() else {
                throw failure("unterminated inline table", at: start)
            }
            if scalar == "}" {
                advance()
                return builder.freeze()
            }
            if scalar == "\n" {
                throw failure("newlines are not allowed inside inline tables")
            }
            let segments = try parseDottedKey()
            skipHorizontalSpace()
            guard let equals = peek(), equals == "=" else {
                let key = segments.map { $0.name }.joined(separator: ".")
                throw failure("expected `=` after key `\(key)`, found \(describe(peek()))")
            }
            advance()
            skipHorizontalSpace()
            let value = try parseValue()
            try insert(value, path: segments, into: builder)
            skipHorizontalSpace()
            guard let next = peek() else {
                throw failure("unterminated inline table", at: start)
            }
            if next == "," {
                advance()
                continue
            }
            if next == "}" {
                advance()
                return builder.freeze()
            }
            if next == "\n" {
                throw failure("newlines are not allowed inside inline tables")
            }
            throw failure("expected `,` or `}` in inline table, found \(describe(next))")
        }
    }
}
