import Foundation
import CoreGraphics

// MARK: - Position & Error Reporting

/// Exact position (1-indexed line and column) in a TOML document.
public struct TOMLPosition: Sendable, Equatable, Hashable, CustomStringConvertible {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    public var description: String {
        "line \(line), column \(column)"
    }
}

/// Structured syntax and decode errors for TOML parsing.
public enum TOMLError: Error, Sendable, Equatable, CustomStringConvertible {
    case unexpectedCharacter(Character, position: TOMLPosition)
    case unterminatedString(position: TOMLPosition)
    case invalidEscapeSequence(String, position: TOMLPosition)
    case invalidNumber(String, position: TOMLPosition)
    case unexpectedToken(token: String, expected: String, position: TOMLPosition)
    case unexpectedEOF(expected: String)
    case duplicateKey(key: String, position: TOMLPosition)
    case invalidTableHeader(header: String, position: TOMLPosition)
    case typeMismatch(key: String, expected: String, actual: String, position: TOMLPosition?)
    case syntaxError(line: Int, column: Int, message: String)
    case invalidEncoding

    public var line: Int? {
        switch self {
        case .syntaxError(let l, _, _):
            return l
        case .unexpectedCharacter(_, let pos),
             .unterminatedString(let pos),
             .invalidEscapeSequence(_, let pos),
             .invalidNumber(_, let pos),
             .unexpectedToken(_, _, let pos),
             .duplicateKey(_, let pos),
             .invalidTableHeader(_, let pos):
            return pos.line
        case .typeMismatch(_, _, _, let pos):
            return pos?.line
        default:
            return nil
        }
    }

    public var column: Int? {
        switch self {
        case .syntaxError(_, let c, _):
            return c
        case .unexpectedCharacter(_, let pos),
             .unterminatedString(let pos),
             .invalidEscapeSequence(_, let pos),
             .invalidNumber(_, let pos),
             .unexpectedToken(_, _, let pos),
             .duplicateKey(_, let pos),
             .invalidTableHeader(_, let pos):
            return pos.column
        case .typeMismatch(_, _, _, let pos):
            return pos?.column
        default:
            return nil
        }
    }

    public var message: String {
        description
    }

    public var description: String {
        switch self {
        case .unexpectedCharacter(let c, let pos):
            return "TOML Parse Error at \(pos): unexpected character '\(c)'"
        case .unterminatedString(let pos):
            return "TOML Parse Error at \(pos): unterminated string literal"
        case .invalidEscapeSequence(let seq, let pos):
            return "TOML Parse Error at \(pos): invalid escape sequence '\(seq)'"
        case .invalidNumber(let raw, let pos):
            return "TOML Parse Error at \(pos): invalid number format '\(raw)'"
        case .unexpectedToken(let tok, let exp, let pos):
            return "TOML Parse Error at \(pos): unexpected token '\(tok)', expected '\(exp)'"
        case .unexpectedEOF(let exp):
            return "TOML Parse Error at EOF: unexpected end of file, expected '\(exp)'"
        case .duplicateKey(let k, let pos):
            return "TOML Parse Error at \(pos): duplicate key '\(k)'"
        case .invalidTableHeader(let h, let pos):
            return "TOML Parse Error at \(pos): invalid table header '[\(h)]'"
        case .typeMismatch(let k, let exp, let act, let pos):
            let posStr = pos.map { " at \($0)" } ?? ""
            return "TOML Decode Error\(posStr): key '\(k)' expected \(exp), got \(act)"
        case .syntaxError(let l, let c, let msg):
            return "TOML Syntax Error at line \(l), column \(c): \(msg)"
        case .invalidEncoding:
            return "TOML Error: input is not valid UTF-8 text"
        }
    }
}

// MARK: - TOML AST Values

/// Strongly typed AST representation for parsed TOML values.
public enum TOMLValue: Sendable, Equatable {
    case string(String)
    case integer(Int64)
    case float(Double)
    case boolean(Bool)
    case array([TOMLValue])
    case table([String: TOMLValue])
    case arrayTable([[String: TOMLValue]])

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .integer(let i): return Int(i)
        case .float(let f): return Int(f)
        default: return nil
        }
    }

    public var int64Value: Int64? {
        switch self {
        case .integer(let i): return i
        case .float(let f): return Int64(f)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .float(let f): return f
        case .integer(let i): return Double(i)
        default: return nil
        }
    }

    public var cgFloatValue: CGFloat? {
        guard let d = doubleValue else { return nil }
        return CGFloat(d)
    }

    public var boolValue: Bool? {
        if case .boolean(let b) = self { return b }
        return nil
    }

    public var arrayValue: [TOMLValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var tableValue: [String: TOMLValue]? {
        if case .table(let t) = self { return t }
        return nil
    }

    public var arrayTableValue: [[String: TOMLValue]]? {
        switch self {
        case .arrayTable(let a):
            return a
        case .array(let a):
            let tables = a.compactMap { $0.tableValue }
            return tables.count == a.count ? tables : nil
        default:
            return nil
        }
    }

    public subscript(key: String) -> TOMLValue? {
        get {
            if case .table(let t) = self { return t[key] }
            return nil
        }
        set {
            if case .table(var t) = self {
                t[key] = newValue
                self = .table(t)
            }
        }
    }
}

// MARK: - TOML Lexer & Tokens

public enum TOMLToken: Sendable, Equatable {
    case equal(TOMLPosition)
    case period(TOMLPosition)
    case comma(TOMLPosition)
    case leftBracket(TOMLPosition)
    case rightBracket(TOMLPosition)
    case doubleLeftBracket(TOMLPosition)
    case doubleRightBracket(TOMLPosition)
    case leftBrace(TOMLPosition)
    case rightBrace(TOMLPosition)
    case newline(TOMLPosition)
    case string(String, TOMLPosition)
    case integer(Int64, TOMLPosition)
    case float(Double, TOMLPosition)
    case boolean(Bool, TOMLPosition)
    case bareKey(String, TOMLPosition)
    case eof(TOMLPosition)

    public var position: TOMLPosition {
        switch self {
        case .equal(let p), .period(let p), .comma(let p),
             .leftBracket(let p), .rightBracket(let p),
             .doubleLeftBracket(let p), .doubleRightBracket(let p),
             .leftBrace(let p), .rightBrace(let p),
             .newline(let p), .string(_, let p),
             .integer(_, let p), .float(_, let p),
             .boolean(_, let p), .bareKey(_, let p),
             .eof(let p):
            return p
        }
    }

    public var description: String {
        switch self {
        case .equal: return "="
        case .period: return "."
        case .comma: return ","
        case .leftBracket: return "["
        case .rightBracket: return "]"
        case .doubleLeftBracket: return "[["
        case .doubleRightBracket: return "]]"
        case .leftBrace: return "{"
        case .rightBrace: return "}"
        case .newline: return "newline"
        case .string(let s, _): return "\"\(s)\""
        case .integer(let i, _): return "\(i)"
        case .float(let f, _): return "\(f)"
        case .boolean(let b, _): return "\(b)"
        case .bareKey(let k, _): return k
        case .eof: return "end of file"
        }
    }
}

public final class TOMLLexer: @unchecked Sendable {
    private let chars: [Character]
    private var index: Int = 0
    private var line: Int = 1
    private var column: Int = 1

    public init(source: String) {
        self.chars = Array(source)
    }

    private var currentPosition: TOMLPosition {
        TOMLPosition(line: line, column: column)
    }

    private func peek(offset: Int = 0) -> Character? {
        let idx = index + offset
        guard idx < chars.count else { return nil }
        return chars[idx]
    }

    @discardableResult
    private func advance() -> Character? {
        guard index < chars.count else { return nil }
        let c = chars[index]
        index += 1
        if c == "\n" {
            line += 1
            column = 1
        } else {
            column += 1
        }
        return c
    }

    public func tokenize() throws -> [TOMLToken] {
        var tokens: [TOMLToken] = []

        while index < chars.count {
            let pos = currentPosition
            guard let c = peek() else { break }

            // Whitespace (spaces and tabs)
            if c == " " || c == "\t" || c == "\r" {
                advance()
                continue
            }

            // Newline
            if c == "\n" {
                advance()
                tokens.append(.newline(pos))
                continue
            }

            // Comment (# to end of line)
            if c == "#" {
                advance()
                while let next = peek(), next != "\n" {
                    advance()
                }
                continue
            }

            // Delimiters
            if c == "=" {
                advance()
                tokens.append(.equal(pos))
                continue
            }
            if c == "." {
                advance()
                tokens.append(.period(pos))
                continue
            }
            if c == "," {
                advance()
                tokens.append(.comma(pos))
                continue
            }
            if c == "{" {
                advance()
                tokens.append(.leftBrace(pos))
                continue
            }
            if c == "}" {
                advance()
                tokens.append(.rightBrace(pos))
                continue
            }

            // Brackets: [ and ]
            if c == "[" {
                advance()
                tokens.append(.leftBracket(pos))
                continue
            }
            if c == "]" {
                advance()
                tokens.append(.rightBracket(pos))
                continue
            }

            // Strings: "..." or '...'
            if c == "\"" {
                let str = try lexBasicString()
                tokens.append(.string(str, pos))
                continue
            }
            if c == "'" {
                let str = try lexLiteralString()
                tokens.append(.string(str, pos))
                continue
            }

            // Numbers, Booleans, or Bare Keys
            if isDigit(c) || c == "+" || c == "-" {
                if let numToken = try lexNumberIfPossible() {
                    tokens.append(numToken)
                    continue
                }
            }

            // Bare key or boolean
            if isBareKeyStart(c) {
                let token = try lexBareKeyOrKeyword()
                tokens.append(token)
                continue
            }

            throw TOMLError.unexpectedCharacter(c, position: pos)
        }

        tokens.append(.eof(currentPosition))
        return tokens
    }

    private func isDigit(_ c: Character) -> Bool {
        c >= "0" && c <= "9"
    }

    private func isBareKeyStart(_ c: Character) -> Bool {
        (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || isDigit(c) || c == "_" || c == "-"
    }

    private func isBareKeyChar(_ c: Character) -> Bool {
        isBareKeyStart(c)
    }

    private func lexBasicString() throws -> String {
        let startPos = currentPosition
        // Check for multiline """
        if peek(offset: 1) == "\"" && peek(offset: 2) == "\"" {
            advance()
            advance()
            advance()
            // If immediately followed by newline, strip it per TOML spec
            if peek() == "\r" && peek(offset: 1) == "\n" {
                advance()
                advance()
            } else if peek() == "\n" {
                advance()
            }

            var result = ""
            while true {
                guard let c = peek() else {
                    throw TOMLError.unterminatedString(position: startPos)
                }

                if c == "\"" && peek(offset: 1) == "\"" && peek(offset: 2) == "\"" {
                    advance()
                    advance()
                    advance()
                    return result
                }

                if c == "\\" {
                    advance()
                    guard let esc = peek() else {
                        throw TOMLError.unterminatedString(position: startPos)
                    }
                    if esc == "\n" {
                        advance()
                        // Trim whitespace until next non-whitespace
                        while let ws = peek(), ws == " " || ws == "\t" || ws == "\r" || ws == "\n" {
                            advance()
                        }
                        continue
                    } else if esc == "\r" && peek(offset: 1) == "\n" {
                        advance()
                        advance()
                        while let ws = peek(), ws == " " || ws == "\t" || ws == "\r" || ws == "\n" {
                            advance()
                        }
                        continue
                    }
                    result.append(try unescapeCharacter(esc, startPos: startPos))
                } else {
                    result.append(c)
                    advance()
                }
            }
        } else {
            // Single-line basic string "..."
            advance() // skip opening "
            var result = ""
            while true {
                guard let c = peek() else {
                    throw TOMLError.unterminatedString(position: startPos)
                }
                if c == "\n" || c == "\r" {
                    throw TOMLError.unterminatedString(position: startPos)
                }
                if c == "\"" {
                    advance()
                    return result
                }
                if c == "\\" {
                    advance()
                    guard let esc = peek() else {
                        throw TOMLError.unterminatedString(position: startPos)
                    }
                    result.append(try unescapeCharacter(esc, startPos: startPos))
                } else {
                    result.append(c)
                    advance()
                }
            }
        }
    }

    private func unescapeCharacter(_ esc: Character, startPos: TOMLPosition) throws -> Character {
        let escPos = currentPosition
        advance()
        switch esc {
        case "\"": return "\""
        case "\\": return "\\"
        case "b": return "\u{0008}"
        case "f": return "\u{000C}"
        case "n": return "\n"
        case "r": return "\r"
        case "t": return "\t"
        case "u":
            var hex = ""
            for _ in 0..<4 {
                guard let h = advance(), (h >= "0" && h <= "9") || (h >= "a" && h <= "f") || (h >= "A" && h <= "F") else {
                    throw TOMLError.invalidEscapeSequence("\\u\(hex)", position: escPos)
                }
                hex.append(h)
            }
            guard let val = UInt32(hex, radix: 16), let scalar = UnicodeScalar(val) else {
                throw TOMLError.invalidEscapeSequence("\\u\(hex)", position: escPos)
            }
            return Character(scalar)
        case "U":
            var hex = ""
            for _ in 0..<8 {
                guard let h = advance(), (h >= "0" && h <= "9") || (h >= "a" && h <= "f") || (h >= "A" && h <= "F") else {
                    throw TOMLError.invalidEscapeSequence("\\U\(hex)", position: escPos)
                }
                hex.append(h)
            }
            guard let val = UInt32(hex, radix: 16), let scalar = UnicodeScalar(val) else {
                throw TOMLError.invalidEscapeSequence("\\U\(hex)", position: escPos)
            }
            return Character(scalar)
        default:
            throw TOMLError.invalidEscapeSequence("\\\(esc)", position: escPos)
        }
    }

    private func lexLiteralString() throws -> String {
        let startPos = currentPosition
        if peek(offset: 1) == "'" && peek(offset: 2) == "'" {
            // Multiline literal string '''...'''
            advance()
            advance()
            advance()
            if peek() == "\r" && peek(offset: 1) == "\n" {
                advance()
                advance()
            } else if peek() == "\n" {
                advance()
            }

            var result = ""
            while true {
                guard let c = peek() else {
                    throw TOMLError.unterminatedString(position: startPos)
                }
                if c == "'" && peek(offset: 1) == "'" && peek(offset: 2) == "'" {
                    advance()
                    advance()
                    advance()
                    return result
                }
                result.append(c)
                advance()
            }
        } else {
            // Single-line literal string '...'
            advance()
            var result = ""
            while true {
                guard let c = peek() else {
                    throw TOMLError.unterminatedString(position: startPos)
                }
                if c == "\n" || c == "\r" {
                    throw TOMLError.unterminatedString(position: startPos)
                }
                if c == "'" {
                    advance()
                    return result
                }
                result.append(c)
                advance()
            }
        }
    }

    private func lexNumberIfPossible() throws -> TOMLToken? {
        let savedIndex = index
        let savedLine = line
        let savedCol = column
        let startPos = currentPosition

        var raw = ""
        while let c = peek(), isNumberPart(c) {
            raw.append(c)
            advance()
        }

        // Validate number syntax
        if raw.isEmpty {
            rollback(to: savedIndex, line: savedLine, col: savedCol)
            return nil
        }

        // Special floats
        let lower = raw.lowercased()
        if lower == "inf" || lower == "+inf" { return .float(Double.infinity, startPos) }
        if lower == "-inf" { return .float(-Double.infinity, startPos) }
        if lower == "nan" || lower == "+nan" { return .float(Double.nan, startPos) }
        if lower == "-nan" { return .float(Double.nan, startPos) }

        // Underscore validation: must not start or end with underscore, have consecutive underscores,
        // or have underscores adjacent to decimal point, exponent, radix prefix, or signs.
        if raw.hasPrefix("_") || raw.hasSuffix("_") || raw.contains("__") {
            throw TOMLError.invalidNumber(raw, position: startPos)
        }

        let isHex = raw.hasPrefix("0x") || raw.hasPrefix("0X")
        if isHex {
            if raw.contains("x_") || raw.contains("X_") {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
        } else {
            if raw.contains("._") || raw.contains("_.") ||
               raw.contains("e_") || raw.contains("_e") ||
               raw.contains("E_") || raw.contains("_E") ||
               raw.contains("x_") || raw.contains("X_") ||
               raw.contains("o_") || raw.contains("O_") ||
               raw.contains("b_") || raw.contains("B_") ||
               raw.contains("+_") || raw.contains("-_") {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
        }

        // Hex, Octal, Binary integers
        if raw.hasPrefix("0x") || raw.hasPrefix("0X") {
            let digits = String(raw.dropFirst(2)).replacingOccurrences(of: "_", with: "")
            if let val = Int64(digits, radix: 16) {
                return .integer(val, startPos)
            } else {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
        }
        if raw.hasPrefix("0o") || raw.hasPrefix("0O") {
            let digits = String(raw.dropFirst(2)).replacingOccurrences(of: "_", with: "")
            if let val = Int64(digits, radix: 8) {
                return .integer(val, startPos)
            } else {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
        }
        if raw.hasPrefix("0b") || raw.hasPrefix("0B") {
            let digits = String(raw.dropFirst(2)).replacingOccurrences(of: "_", with: "")
            if let val = Int64(digits, radix: 2) {
                return .integer(val, startPos)
            } else {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
        }

        let clean = raw.replacingOccurrences(of: "_", with: "")

        // Float detection (contains '.' or 'e'/'E')
        if clean.contains(".") || clean.contains("e") || clean.contains("E") {
            // Check for multiple dots e.g. 1.2.3
            let parts = clean.components(separatedBy: ".")
            if parts.count > 2 {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
            if let d = Double(clean) {
                return .float(d, startPos)
            } else {
                throw TOMLError.invalidNumber(raw, position: startPos)
            }
        }

        // Standard integer
        if let i = Int64(clean) {
            return .integer(i, startPos)
        }

        // If it starts with + or - and has letters that aren't inf/nan, rollback or throw
        if raw.hasPrefix("+") || raw.hasPrefix("-") {
            throw TOMLError.invalidNumber(raw, position: startPos)
        }

        // Otherwise rollback to bare key
        rollback(to: savedIndex, line: savedLine, col: savedCol)
        return nil
    }

    private func isNumberPart(_ c: Character) -> Bool {
        isDigit(c) || c == "." || c == "_" || c == "e" || c == "E" || c == "+" || c == "-" ||
        c == "x" || c == "X" || c == "o" || c == "O" || c == "b" || c == "B" ||
        c == "i" || c == "n" ||
        (c >= "a" && c <= "f") || (c >= "A" && c <= "F")
    }

    private func rollback(to idx: Int, line: Int, col: Int) {
        self.index = idx
        self.line = line
        self.column = col
    }

    private func lexBareKeyOrKeyword() throws -> TOMLToken {
        let pos = currentPosition
        var word = ""
        while let c = peek(), isBareKeyChar(c) {
            word.append(c)
            advance()
        }

        if word == "true" {
            return .boolean(true, pos)
        }
        if word == "false" {
            return .boolean(false, pos)
        }
        if word == "inf" {
            return .float(Double.infinity, pos)
        }
        if word == "nan" {
            return .float(Double.nan, pos)
        }

        return .bareKey(word, pos)
    }
}

// MARK: - TOML Parser

public final class TOMLParser: @unchecked Sendable {
    private let tokens: [TOMLToken]
    private var index: Int = 0

    public init(source: String) throws {
        let lexer = TOMLLexer(source: source)
        self.tokens = try lexer.tokenize()
    }

    private var current: TOMLToken {
        guard index < tokens.count else {
            return .eof(tokens.last?.position ?? TOMLPosition(line: 1, column: 1))
        }
        return tokens[index]
    }

    @discardableResult
    private func advance() -> TOMLToken {
        let tok = current
        if index < tokens.count {
            index += 1
        }
        return tok
    }

    private func consumeNewlines() {
        while case .newline = current {
            advance()
        }
    }

    public func parse() throws -> [String: TOMLValue] {
        var root: [String: TOMLValue] = [:]
        var currentTablePath: [String] = []
        var isInArrayTable = false

        while true {
            consumeNewlines()
            if case .eof = current { break }

            switch current {
            case .leftBracket:
                advance() // consume first [
                if case .leftBracket = current {
                    // Array of tables [[path]]
                    advance() // consume second [
                    let path = try parseArrayTablePath()
                    currentTablePath = path
                    isInArrayTable = true
                    try appendArrayTableElement(at: path, in: &root)
                    try expectEndOfLine()
                } else {
                    // Standard table [path]
                    let path = try parseTablePath()
                    currentTablePath = path
                    isInArrayTable = false
                    try ensureTableExists(at: path, in: &root)
                    try expectEndOfLine()
                }

            case .doubleLeftBracket:
                advance()
                let path = try parseArrayTablePath()
                currentTablePath = path
                isInArrayTable = true
                try appendArrayTableElement(at: path, in: &root)
                try expectEndOfLine()

            default:
                // Key-value pair
                let (keyPath, keyPos) = try parseDottedKey()
                guard case .equal = current else {
                    throw TOMLError.unexpectedToken(token: current.description, expected: "=", position: current.position)
                }
                advance() // consume =

                let value = try parseValue()
                try expectEndOfLine()

                // Insert into current context
                try insertKeyValue(
                    keyPath: keyPath,
                    value: value,
                    tablePath: currentTablePath,
                    isInArrayTable: isInArrayTable,
                    root: &root,
                    position: keyPos
                )
            }
        }

        return root
    }

    private func parseTablePath() throws -> [String] {
        var path: [String] = []

        while true {
            if case .rightBracket = current {
                if path.isEmpty {
                    throw TOMLError.invalidTableHeader(header: "", position: current.position)
                }
                advance()
                return path
            }

            let seg = try parseKeySegment()
            path.append(seg)

            if case .period = current {
                advance()
                continue
            } else if case .rightBracket = current {
                advance()
                return path
            } else {
                throw TOMLError.unexpectedToken(token: current.description, expected: "]", position: current.position)
            }
        }
    }

    private func parseArrayTablePath() throws -> [String] {
        var path: [String] = []

        while true {
            if case .rightBracket = current {
                if path.isEmpty {
                    throw TOMLError.invalidTableHeader(header: "", position: current.position)
                }
                advance() // consume first ]
                guard case .rightBracket = current else {
                    throw TOMLError.invalidTableHeader(header: "", position: current.position)
                }
                advance() // consume second ]
                return path
            } else if case .doubleRightBracket = current {
                if path.isEmpty {
                    throw TOMLError.invalidTableHeader(header: "", position: current.position)
                }
                advance()
                return path
            }

            let seg = try parseKeySegment()
            path.append(seg)

            if case .period = current {
                advance()
                continue
            } else if case .rightBracket = current {
                advance() // consume first ]
                guard case .rightBracket = current else {
                    throw TOMLError.invalidTableHeader(header: path.joined(separator: "."), position: current.position)
                }
                advance() // consume second ]
                return path
            } else if case .doubleRightBracket = current {
                advance()
                return path
            } else {
                throw TOMLError.unexpectedToken(token: current.description, expected: "]]", position: current.position)
            }
        }
    }

    private func parseDottedKey() throws -> ([String], TOMLPosition) {
        var path: [String] = []
        let startPos = current.position

        while true {
            let seg = try parseKeySegment()
            path.append(seg)

            if case .period = current {
                advance()
                continue
            } else {
                break
            }
        }

        return (path, startPos)
    }

    private func parseKeySegment() throws -> String {
        switch current {
        case .bareKey(let k, _):
            advance()
            return k
        case .string(let s, _):
            advance()
            return s
        case .integer(let i, _):
            advance()
            return "\(i)"
        case .boolean(let b, _):
            advance()
            return "\(b)"
        case .float(let f, _):
            advance()
            if f.isNaN { return "nan" }
            if f == Double.infinity { return "inf" }
            if f == -Double.infinity { return "-inf" }
            return "\(f)"
        default:
            throw TOMLError.unexpectedToken(token: current.description, expected: "key identifier", position: current.position)
        }
    }

    private func parseValue() throws -> TOMLValue {
        switch current {
        case .string(let s, _):
            advance()
            return .string(s)
        case .integer(let i, _):
            advance()
            return .integer(i)
        case .float(let f, _):
            advance()
            return .float(f)
        case .boolean(let b, _):
            advance()
            return .boolean(b)
        case .leftBracket:
            return try parseInlineArray()
        case .leftBrace:
            return try parseInlineTable()
        default:
            throw TOMLError.unexpectedToken(token: current.description, expected: "value", position: current.position)
        }
    }

    private func parseInlineArray() throws -> TOMLValue {
        advance() // consume [
        var elements: [TOMLValue] = []

        while true {
            consumeNewlines()
            if case .rightBracket = current {
                advance()
                return .array(elements)
            }

            let val = try parseValue()
            elements.append(val)

            consumeNewlines()
            if case .comma = current {
                advance()
                consumeNewlines()
                if case .rightBracket = current {
                    advance()
                    return .array(elements)
                }
            } else if case .rightBracket = current {
                advance()
                return .array(elements)
            } else {
                throw TOMLError.unexpectedToken(token: current.description, expected: ", or ]", position: current.position)
            }
        }
    }

    private func parseInlineTable() throws -> TOMLValue {
        advance() // consume {
        var table: [String: TOMLValue] = [:]

        while true {
            if case .rightBrace = current {
                advance()
                return .table(table)
            }

            let (keyPath, keyPos) = try parseDottedKey()
            guard case .equal = current else {
                throw TOMLError.unexpectedToken(token: current.description, expected: "=", position: current.position)
            }
            advance()

            let val = try parseValue()
            guard keyPath.count == 1 else {
                throw TOMLError.syntaxError(line: keyPos.line, column: keyPos.column, message: "dotted keys not supported in inline tables")
            }
            let key = keyPath[0]
            if table[key] != nil {
                throw TOMLError.duplicateKey(key: key, position: keyPos)
            }
            table[key] = val

            if case .comma = current {
                advance()
            } else if case .rightBrace = current {
                advance()
                return .table(table)
            } else {
                throw TOMLError.unexpectedToken(token: current.description, expected: ", or }", position: current.position)
            }
        }
    }

    private func expectEndOfLine() throws {
        switch current {
        case .newline:
            advance()
        case .eof:
            break
        default:
            throw TOMLError.unexpectedToken(token: current.description, expected: "newline or end of file", position: current.position)
        }
    }

    private func ensureTableExists(at path: [String], in root: inout [String: TOMLValue]) throws {
        // Traverse and ensure
        func helper(remaining: [String], current: inout [String: TOMLValue]) {
            guard let first = remaining.first else { return }
            let rest = Array(remaining.dropFirst())
            if rest.isEmpty {
                if current[first] == nil {
                    current[first] = .table([:])
                } else if case .arrayTable(let arr) = current[first] {
                    // Convert arrayTable to hybrid table preserving arrayTable
                    current[first] = .table(["__arrayTable__": .arrayTable(arr)])
                }
            } else {
                if case .table(var sub) = current[first] {
                    helper(remaining: rest, current: &sub)
                    current[first] = .table(sub)
                } else if case .arrayTable(let arr) = current[first] {
                    var sub: [String: TOMLValue] = ["__arrayTable__": .arrayTable(arr)]
                    helper(remaining: rest, current: &sub)
                    current[first] = .table(sub)
                } else {
                    var sub: [String: TOMLValue] = [:]
                    helper(remaining: rest, current: &sub)
                    current[first] = .table(sub)
                }
            }
        }
        helper(remaining: path, current: &root)
    }

    private func appendArrayTableElement(at path: [String], in root: inout [String: TOMLValue]) throws {
        func helper(remaining: [String], current: inout [String: TOMLValue]) {
            guard let first = remaining.first else { return }
            let rest = Array(remaining.dropFirst())
            if rest.isEmpty {
                if case .arrayTable(var arr) = current[first] {
                    arr.append([:])
                    current[first] = .arrayTable(arr)
                } else if case .array(var arr) = current[first] {
                    arr.append(.table([:]))
                    current[first] = .array(arr)
                } else if case .table(var dict) = current[first] {
                    // Table already exists at this key; store array table inside it
                    if case .arrayTable(var arr) = dict["__arrayTable__"] {
                        arr.append([:])
                        dict["__arrayTable__"] = .arrayTable(arr)
                    } else {
                        dict["__arrayTable__"] = .arrayTable([[:]])
                    }
                    current[first] = .table(dict)
                } else {
                    current[first] = .arrayTable([[:]])
                }
            } else {
                if case .table(var sub) = current[first] {
                    helper(remaining: rest, current: &sub)
                    current[first] = .table(sub)
                } else {
                    var sub: [String: TOMLValue] = [:]
                    helper(remaining: rest, current: &sub)
                    current[first] = .table(sub)
                }
            }
        }
        helper(remaining: path, current: &root)
    }

    private func insertKeyValue(
        keyPath: [String],
        value: TOMLValue,
        tablePath: [String],
        isInArrayTable: Bool,
        root: inout [String: TOMLValue],
        position: TOMLPosition
    ) throws {
        if isInArrayTable {
            try insertIntoActiveArrayTable(keyPath: keyPath, value: value, arrayPath: tablePath, in: &root, position: position)
        } else if !tablePath.isEmpty {
            try insertIntoTable(keyPath: tablePath + keyPath, value: value, in: &root, position: position)
        } else {
            try insertIntoTable(keyPath: keyPath, value: value, in: &root, position: position)
        }
    }

    private func insertIntoTable(keyPath: [String], value: TOMLValue, in table: inout [String: TOMLValue], position: TOMLPosition) throws {
        guard let first = keyPath.first else { return }
        let rest = Array(keyPath.dropFirst())

        if rest.isEmpty {
            if table[first] != nil {
                throw TOMLError.duplicateKey(key: first, position: position)
            }
            table[first] = value
        } else {
            if case .table(var sub) = table[first] {
                try insertIntoTable(keyPath: rest, value: value, in: &sub, position: position)
                table[first] = .table(sub)
            } else if table[first] == nil {
                var sub: [String: TOMLValue] = [:]
                try insertIntoTable(keyPath: rest, value: value, in: &sub, position: position)
                table[first] = .table(sub)
            } else {
                throw TOMLError.duplicateKey(key: first, position: position)
            }
        }
    }

    private func insertIntoActiveArrayTable(
        keyPath: [String],
        value: TOMLValue,
        arrayPath: [String],
        in root: inout [String: TOMLValue],
        position: TOMLPosition
    ) throws {
        guard let first = arrayPath.first else { return }
        let rest = Array(arrayPath.dropFirst())

        if rest.isEmpty {
            if case .arrayTable(var arr) = root[first], !arr.isEmpty {
                var last = arr.removeLast()
                try insertIntoTable(keyPath: keyPath, value: value, in: &last, position: position)
                arr.append(last)
                root[first] = .arrayTable(arr)
            } else if case .array(var arr) = root[first], !arr.isEmpty, case .table(var last) = arr.removeLast() {
                try insertIntoTable(keyPath: keyPath, value: value, in: &last, position: position)
                arr.append(.table(last))
                root[first] = .array(arr)
            } else if case .table(var dict) = root[first], case .arrayTable(var arr) = dict["__arrayTable__"], !arr.isEmpty {
                var last = arr.removeLast()
                try insertIntoTable(keyPath: keyPath, value: value, in: &last, position: position)
                arr.append(last)
                dict["__arrayTable__"] = .arrayTable(arr)
                root[first] = .table(dict)
            }
        } else {
            if case .table(var sub) = root[first] {
                try insertIntoActiveArrayTable(keyPath: keyPath, value: value, arrayPath: rest, in: &sub, position: position)
                root[first] = .table(sub)
            }
        }
    }
}

// MARK: - OmniConfig Data Models

/// Configuration for hardware border overlays.
public struct BorderConfig: Sendable, Equatable, Codable {
    public var enabled: Bool
    public var width: CGFloat
    public var color: String
    public var unfocusedColor: String
    public var radius: CGFloat
    public var followSystemAXBorders: Bool

    public var rimWidth: CGFloat {
        get { width }
        set { width = newValue }
    }

    public var borderWidth: CGFloat {
        get { width }
        set { width = newValue }
    }

    public var focusedColor: String {
        get { color }
        set { color = newValue }
    }

    public var activeColor: String {
        get { color }
        set { color = newValue }
    }

    public var inactiveColor: String {
        get { unfocusedColor }
        set { unfocusedColor = newValue }
    }

    public var cornerRadius: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    public init(
        enabled: Bool = true,
        width: CGFloat = 2.5,
        rimWidth: CGFloat? = nil,
        color: String = "#33D17A",
        focusedColor: String? = nil,
        activeColor: String? = nil,
        unfocusedColor: String = "#00000000",
        inactiveColor: String? = nil,
        radius: CGFloat = 10.0,
        cornerRadius: CGFloat? = nil,
        followSystemAXBorders: Bool = false
    ) {
        self.enabled = enabled
        self.width = rimWidth ?? width
        self.color = focusedColor ?? activeColor ?? color
        self.unfocusedColor = inactiveColor ?? unfocusedColor
        self.radius = cornerRadius ?? radius
        self.followSystemAXBorders = followSystemAXBorders
    }
}

/// Configuration for Hyprland-style Dwindle BSP layout.
public struct DwindleConfig: Sendable, Equatable, Codable {
    public var defaultSplitRatio: CGFloat
    public var splitWidthMultiplier: CGFloat
    public var smartSplit: Bool
    public var innerGap: CGFloat
    public var outerGaps: GapInsets
    public var singleWindowMode: String

    public var default_split_ratio: CGFloat {
        get { defaultSplitRatio }
        set { defaultSplitRatio = newValue }
    }

    public var minAspectRatio: CGFloat {
        get { splitWidthMultiplier }
        set { splitWidthMultiplier = newValue }
    }

    public var min_aspect_ratio: CGFloat {
        get { splitWidthMultiplier }
        set { splitWidthMultiplier = newValue }
    }

    public var inner_gaps: CGFloat {
        get { innerGap }
        set { innerGap = newValue }
    }

    public var innerGaps: CGFloat {
        get { innerGap }
        set { innerGap = newValue }
    }

    public var outer_gaps: CGFloat {
        get { outerGap }
        set { outerGap = newValue }
    }

    public var outerGap: CGFloat {
        get { outerGaps.top }
        set { outerGaps = GapInsets(all: newValue) }
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGap: CGFloat = 8.0,
        outerGaps: GapInsets? = nil,
        singleWindowMode: String = "fullscreen"
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = outerGaps ?? GapInsets(all: outerGap)
        self.singleWindowMode = singleWindowMode
    }

    public func toDwindleSettings() -> DwindleSettings {
        let mode: SingleWindowMode
        switch singleWindowMode.lowercased() {
        case "tiled": mode = .tiled
        case "fit": mode = .fit
        default: mode = .fullscreen
        }
        return DwindleSettings(
            defaultSplitRatio: defaultSplitRatio,
            splitWidthMultiplier: splitWidthMultiplier,
            smartSplit: smartSplit,
            innerGap: innerGap,
            outerGaps: outerGaps,
            singleWindowMode: mode
        )
    }
}

/// Specific window rule for matching application windows.
public struct WindowRuleConfig: Sendable, Equatable, Codable {
    public var bundleID: String?
    public var titleRegex: String?
    public var floating: Bool?
    public var workspace: UInt64?
    public var ignore: Bool?

    public var bundle_id: String? {
        get { bundleID }
        set { bundleID = newValue }
    }

    public var title_regex: String? {
        get { titleRegex }
        set { titleRegex = newValue }
    }

    public init(
        bundleID: String? = nil,
        bundle_id: String? = nil,
        titleRegex: String? = nil,
        title_regex: String? = nil,
        floating: Bool? = nil,
        workspace: UInt64? = nil,
        ignore: Bool? = nil
    ) {
        self.bundleID = bundle_id ?? bundleID
        self.titleRegex = title_regex ?? titleRegex
        self.floating = floating
        self.workspace = workspace
        self.ignore = ignore
    }
}

/// Window filtering and exclusion rules.
public struct RuleConfig: Sendable, Equatable, Codable {
    public var float: [String]
    public var ignore: [String]
    public var rules: [WindowRuleConfig]

    public init(
        float: [String] = [
            "com.apple.systempreferences",
            "com.apple.Settings",
            "com.apple.archiveutility",
            "com.apple.keychainaccess",
            "com.1password.1password"
        ],
        ignore: [String] = [
            "Window Server", "Dock", "SystemUIServer", "ControlCenter",
            "NotificationCenter", "Spotlight", "Wallpaper"
        ],
        rules: [WindowRuleConfig] = []
    ) {
        self.float = float
        self.ignore = ignore
        self.rules = rules
    }

    public var allFloatingBundleIDs: Set<String> {
        var set = Set(float)
        for r in rules where r.floating == true {
            if let bid = r.bundleID { set.insert(bid) }
        }
        return set
    }

    public var allIgnoredNames: Set<String> {
        var set = Set(ignore)
        for r in rules where r.ignore == true {
            if let bid = r.bundleID { set.insert(bid) }
        }
        return set
    }
}

/// Individual keyboard shortcut mapping.
public struct HotkeyBinding: Sendable, Equatable, Codable {
    public var key: String?
    public var modifiers: [String]
    public var binding: String
    public var action: String
    public var args: [String]

    public init(
        binding: String,
        action: String,
        args: [String] = []
    ) {
        self.binding = binding
        self.action = action
        self.args = args

        let parts = binding.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count > 1 {
            self.modifiers = Array(parts.dropLast())
            self.key = parts.last
        } else if parts.count == 1 {
            self.modifiers = []
            self.key = parts[0]
        } else {
            self.modifiers = []
            self.key = nil
        }
    }

    public init(
        key: String,
        modifiers: [String] = [],
        action: String,
        args: [String] = []
    ) {
        self.key = key
        self.modifiers = modifiers
        self.action = action
        self.args = args
        if modifiers.isEmpty {
            self.binding = key
        } else {
            self.binding = (modifiers + [key]).joined(separator: "+")
        }
    }
}

/// Root declarative configuration for OmniBlack.
public struct OmniConfig: Sendable, Equatable, Codable {
    public var borders: BorderConfig
    public var dwindle: DwindleConfig
    public var rules: RuleConfig
    public var hotkeys: [HotkeyBinding]

    public init(
        borders: BorderConfig = BorderConfig(),
        dwindle: DwindleConfig = DwindleConfig(),
        rules: RuleConfig = RuleConfig(),
        hotkeys: [HotkeyBinding] = Self.defaultHotkeys
    ) {
        self.borders = borders
        self.dwindle = dwindle
        self.rules = rules
        self.hotkeys = hotkeys
    }

    public static let defaultHotkeys: [HotkeyBinding] = [
        HotkeyBinding(binding: "Option+Left Arrow", action: "focus_left"),
        HotkeyBinding(binding: "Option+Right Arrow", action: "focus_right"),
        HotkeyBinding(binding: "Option+Up Arrow", action: "focus_up"),
        HotkeyBinding(binding: "Option+Down Arrow", action: "focus_down"),
        HotkeyBinding(binding: "Option+h", action: "focus_left"),
        HotkeyBinding(binding: "Option+l", action: "focus_right"),
        HotkeyBinding(binding: "Option+k", action: "focus_up"),
        HotkeyBinding(binding: "Option+j", action: "focus_down"),

        HotkeyBinding(binding: "Option+Shift+Left Arrow", action: "swap_left"),
        HotkeyBinding(binding: "Option+Shift+Right Arrow", action: "swap_right"),
        HotkeyBinding(binding: "Option+Shift+Up Arrow", action: "swap_up"),
        HotkeyBinding(binding: "Option+Shift+Down Arrow", action: "swap_down"),
        HotkeyBinding(binding: "Option+Shift+h", action: "swap_left"),
        HotkeyBinding(binding: "Option+Shift+l", action: "swap_right"),
        HotkeyBinding(binding: "Option+Shift+k", action: "swap_up"),
        HotkeyBinding(binding: "Option+Shift+j", action: "swap_down"),

        HotkeyBinding(binding: "Control+Option+Left Arrow", action: "move_left"),
        HotkeyBinding(binding: "Control+Option+Right Arrow", action: "move_right"),
        HotkeyBinding(binding: "Control+Option+Up Arrow", action: "move_up"),
        HotkeyBinding(binding: "Control+Option+Down Arrow", action: "move_down"),

        HotkeyBinding(binding: "Option+g", action: "group_tab"),
        HotkeyBinding(binding: "Option+u", action: "ungroup_tab"),
        HotkeyBinding(binding: "Option+BracketRight", action: "cycle_tab_forward"),
        HotkeyBinding(binding: "Option+BracketLeft", action: "cycle_tab_backward"),

        HotkeyBinding(binding: "Option+f", action: "toggle_fullscreen"),
        HotkeyBinding(binding: "Option+Shift+Space", action: "toggle_floating"),

        HotkeyBinding(binding: "Option+Tab", action: "toggle_overview"),
        HotkeyBinding(binding: "Option+Space", action: "toggle_overview"),
        HotkeyBinding(binding: "Command+Option+Space", action: "toggle_overview"),
        HotkeyBinding(binding: "Command+Option+o", action: "toggle_overview"),

        HotkeyBinding(binding: "Option+Equal", action: "split_ratio_grow"),
        HotkeyBinding(binding: "Option+Minus", action: "split_ratio_shrink"),
        HotkeyBinding(binding: "Option+r", action: "toggle_split"),
        HotkeyBinding(binding: "Option+Shift+r", action: "reload_config")
    ]

    public static let `default` = OmniConfig()

    public static var defaultConfigURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/omniblack/config.toml")
    }

    // MARK: - TOML Serialization

    private static func escapeTOMLString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
         .replacingOccurrences(of: "\n", with: "\\n")
         .replacingOccurrences(of: "\r", with: "\\r")
         .replacingOccurrences(of: "\t", with: "\\t")
    }

    public func serialize() -> String {
        var toml = """
        # OmniBlack Desktop Environment Configuration
        # Location: ~/.config/omniblack/config.toml
        # Changes are automatically reloaded via compositor hot-reload.

        [borders]
        enabled = \(borders.enabled)
        width = \(borders.width)
        color = "\(Self.escapeTOMLString(borders.color))"
        unfocused_color = "\(Self.escapeTOMLString(borders.unfocusedColor))"
        radius = \(borders.radius)
        followSystemAXBorders = \(borders.followSystemAXBorders)

        [dwindle]
        defaultSplitRatio = \(dwindle.defaultSplitRatio)
        splitWidthMultiplier = \(dwindle.splitWidthMultiplier)
        smartSplit = \(dwindle.smartSplit)
        innerGap = \(dwindle.innerGap)
        outerGap = \(dwindle.outerGap)
        singleWindowMode = "\(Self.escapeTOMLString(dwindle.singleWindowMode))"

        [rules]
        float = [
        \(rules.float.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n"))
        ]
        ignore = [
        \(rules.ignore.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n"))
        ]

        """

        for r in rules.rules {
            toml += "\n[[rules]]\n"
            if let bid = r.bundleID {
                toml += "bundle_id = \"\(Self.escapeTOMLString(bid))\"\n"
            }
            if let reg = r.titleRegex {
                toml += "title_regex = \"\(Self.escapeTOMLString(reg))\"\n"
            }
            if let fl = r.floating {
                toml += "floating = \(fl)\n"
            }
            if let ws = r.workspace {
                toml += "workspace = \(ws)\n"
            }
            if let ig = r.ignore {
                toml += "ignore = \(ig)\n"
            }
        }

        for hk in hotkeys {
            toml += "\n[[hotkeys]]\n"
            toml += "binding = \"\(Self.escapeTOMLString(hk.binding))\"\n"
            toml += "action = \"\(Self.escapeTOMLString(hk.action))\"\n"
            if !hk.modifiers.isEmpty {
                let mods = hk.modifiers.map { "\"\(Self.escapeTOMLString($0))\"" }.joined(separator: ", ")
                toml += "modifiers = [\(mods)]\n"
            }
            if let k = hk.key {
                toml += "key = \"\(Self.escapeTOMLString(k))\"\n"
            }
            if !hk.args.isEmpty {
                let a = hk.args.map { "\"\(Self.escapeTOMLString($0))\"" }.joined(separator: ", ")
                toml += "args = [\(a)]\n"
            }
        }

        toml += "\n"
        return toml
    }

    public func serializeToTOML() -> String {
        serialize()
    }

    // MARK: - TOML Parsing & Decoding

    /// Non-throwing backward-compatible parser returning default config on failure.
    public static func parse(toml: String) -> OmniConfig {
        (try? parseThrowing(toml: toml)) ?? .default
    }

    /// Strict parser throwing detailed `TOMLError` on syntax or decode failure.
    public static func parseThrowing(toml: String) throws -> OmniConfig {
        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()
        return try decode(from: root)
    }

    /// Alias for throwing parser.
    public static func parse(throwing toml: String) throws -> OmniConfig {
        try parseThrowing(toml: toml)
    }

    /// Alias for strict throwing parser.
    public static func parse(strict toml: String) throws -> OmniConfig {
        try parseThrowing(toml: toml)
    }

    public static func load(from url: URL = defaultConfigURL) -> OmniConfig {
        guard let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8) else {
            return .default
        }
        return parse(toml: str)
    }

    public static func loadThrowing(from url: URL = defaultConfigURL) throws -> OmniConfig {
        let data = try Data(contentsOf: url)
        guard let str = String(data: data, encoding: .utf8) else {
            throw TOMLError.invalidEncoding
        }
        return try parseThrowing(toml: str)
    }

    public func save(to url: URL = defaultConfigURL) throws {
        let parentDir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        let tomlString = serialize()
        try tomlString.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func actualTypeDescription(_ value: TOMLValue) -> String {
        switch value {
        case .string: return "string"
        case .integer: return "integer"
        case .float: return "float"
        case .boolean: return "boolean"
        case .array: return "array"
        case .table: return "table"
        case .arrayTable: return "array of tables"
        }
    }

    private static func decode(from root: [String: TOMLValue]) throws -> OmniConfig {
        var borders = BorderConfig()
        var dwindle = DwindleConfig()
        var rules = RuleConfig()
        var hotkeys: [HotkeyBinding] = []
        var hotkeysFound = false

        // Decode Borders
        if let bordersVal = root["borders"] {
            guard case .table(let bTable) = bordersVal else {
                throw TOMLError.typeMismatch(key: "borders", expected: "table", actual: actualTypeDescription(bordersVal), position: nil)
            }
            for (key, val) in bTable {
                switch key {
                case "enabled":
                    guard let b = val.boolValue else {
                        throw TOMLError.typeMismatch(key: "borders.enabled", expected: "boolean", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.enabled = b

                case "width", "rim_width", "rimWidth", "border_width", "borderWidth":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "borders.width", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.width = CGFloat(num)

                case "color", "focused_color", "focusedColor", "active_color", "activeColor":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "borders.color", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.color = s

                case "unfocused_color", "unfocusedColor", "inactive_color", "inactiveColor":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "borders.unfocused_color", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.unfocusedColor = s

                case "radius", "corner_radius", "cornerRadius":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "borders.radius", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.radius = CGFloat(num)

                case "follow_system_ax_borders", "followSystemAXBorders":
                    guard let b = val.boolValue else {
                        throw TOMLError.typeMismatch(key: "borders.followSystemAXBorders", expected: "boolean", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.followSystemAXBorders = b

                default:
                    break
                }
            }
        }

        // Decode Dwindle
        if let dwindleVal = root["dwindle"] {
            guard case .table(let dTable) = dwindleVal else {
                throw TOMLError.typeMismatch(key: "dwindle", expected: "table", actual: actualTypeDescription(dwindleVal), position: nil)
            }
            for (key, val) in dTable {
                switch key {
                case "default_split_ratio", "defaultSplitRatio":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "dwindle.defaultSplitRatio", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    dwindle.defaultSplitRatio = CGFloat(num)

                case "split_width_multiplier", "splitWidthMultiplier", "min_aspect_ratio", "minAspectRatio":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "dwindle.splitWidthMultiplier", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    dwindle.splitWidthMultiplier = CGFloat(num)

                case "smart_split", "smartSplit":
                    guard let b = val.boolValue else {
                        throw TOMLError.typeMismatch(key: "dwindle.smartSplit", expected: "boolean", actual: actualTypeDescription(val), position: nil)
                    }
                    dwindle.smartSplit = b

                case "inner_gap", "innerGap", "inner_gaps", "innerGaps":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "dwindle.innerGap", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    dwindle.innerGap = CGFloat(num)

                case "outer_gap", "outerGap", "outer_gaps", "outerGaps":
                    if let num = val.doubleValue {
                        dwindle.outerGaps = GapInsets(all: CGFloat(num))
                    } else if case .table(let gapTable) = val {
                        let top = gapTable["top"]?.doubleValue.map { CGFloat($0) } ?? 0
                        let left = gapTable["left"]?.doubleValue.map { CGFloat($0) } ?? 0
                        let bottom = gapTable["bottom"]?.doubleValue.map { CGFloat($0) } ?? 0
                        let right = gapTable["right"]?.doubleValue.map { CGFloat($0) } ?? 0
                        dwindle.outerGaps = GapInsets(top: top, left: left, bottom: bottom, right: right)
                    } else {
                        throw TOMLError.typeMismatch(key: "dwindle.outerGap", expected: "number or table", actual: actualTypeDescription(val), position: nil)
                    }

                case "single_window_mode", "singleWindowMode":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "dwindle.singleWindowMode", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    dwindle.singleWindowMode = s

                default:
                    break
                }
            }
        }

        // Decode Rules
        if let rulesVal = root["rules"] {
            if case .table(let rTable) = rulesVal {
                for (key, val) in rTable {
                    switch key {
                    case "float":
                        guard case .array(let arr) = val else {
                            throw TOMLError.typeMismatch(key: "rules.float", expected: "array", actual: actualTypeDescription(val), position: nil)
                        }
                        var stringArr: [String] = []
                        for item in arr {
                            guard let s = item.stringValue else {
                                throw TOMLError.typeMismatch(key: "rules.float element", expected: "string", actual: actualTypeDescription(item), position: nil)
                            }
                            stringArr.append(s)
                        }
                        rules.float = stringArr

                    case "ignore":
                        guard case .array(let arr) = val else {
                            throw TOMLError.typeMismatch(key: "rules.ignore", expected: "array", actual: actualTypeDescription(val), position: nil)
                        }
                        var stringArr: [String] = []
                        for item in arr {
                            guard let s = item.stringValue else {
                                throw TOMLError.typeMismatch(key: "rules.ignore element", expected: "string", actual: actualTypeDescription(item), position: nil)
                            }
                            stringArr.append(s)
                        }
                        rules.ignore = stringArr

                    default:
                        break
                    }
                }
                if let arrayTables = rTable["__arrayTable__"]?.arrayTableValue {
                    var windowRules: [WindowRuleConfig] = []
                    for tbl in arrayTables {
                        let bid = tbl["bundle_id"]?.stringValue ?? tbl["bundleID"]?.stringValue
                        let regex = tbl["title_regex"]?.stringValue ?? tbl["titleRegex"]?.stringValue
                        let floating = tbl["floating"]?.boolValue
                        let workspace = tbl["workspace"]?.int64Value.map { UInt64($0) }
                        let ignore = tbl["ignore"]?.boolValue
                        windowRules.append(WindowRuleConfig(
                            bundleID: bid,
                            titleRegex: regex,
                            floating: floating,
                            workspace: workspace,
                            ignore: ignore
                        ))
                    }
                    rules.rules = windowRules
                }
            } else if let arrayTables = rulesVal.arrayTableValue {
                // [[rules]] array of tables
                var windowRules: [WindowRuleConfig] = []
                for tbl in arrayTables {
                    let bid = tbl["bundle_id"]?.stringValue ?? tbl["bundleID"]?.stringValue
                    let regex = tbl["title_regex"]?.stringValue ?? tbl["titleRegex"]?.stringValue
                    let floating = tbl["floating"]?.boolValue
                    let workspace = tbl["workspace"]?.int64Value.map { UInt64($0) }
                    let ignore = tbl["ignore"]?.boolValue
                    windowRules.append(WindowRuleConfig(
                        bundleID: bid,
                        titleRegex: regex,
                        floating: floating,
                        workspace: workspace,
                        ignore: ignore
                    ))
                }
                rules.rules = windowRules
            }
        }

        // Decode Hotkeys: [[hotkeys]]
        if let hkVal = root["hotkeys"] {
            hotkeysFound = true
            if let arrayTables = hkVal.arrayTableValue {
                for tbl in arrayTables {
                    let action = tbl["action"]?.stringValue ?? ""
                    let binding = tbl["binding"]?.stringValue
                    let key = tbl["key"]?.stringValue
                    let modifiers = tbl["modifiers"]?.arrayValue?.compactMap { $0.stringValue } ?? []
                    let args = tbl["args"]?.arrayValue?.compactMap { $0.stringValue } ?? []

                    if let b = binding {
                        var hk = HotkeyBinding(binding: b, action: action, args: args)
                        if !modifiers.isEmpty { hk.modifiers = modifiers }
                        if let k = key { hk.key = k }
                        hotkeys.append(hk)
                    } else if let k = key {
                        hotkeys.append(HotkeyBinding(key: k, modifiers: modifiers, action: action, args: args))
                    }
                }
            }
        }

        if !hotkeysFound || hotkeys.isEmpty {
            hotkeys = Self.defaultHotkeys
        }

        return OmniConfig(
            borders: borders,
            dwindle: dwindle,
            rules: rules,
            hotkeys: hotkeys
        )
    }
}
