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

/// Specifies the WindowServer z-ordering of the hardware border overlay relative to the focused application window.
public enum BorderOrder: String, Sendable, Equatable, Codable, CaseIterable {
    /// Render border behind target window (rim shows outside target frame clearance).
    case belowWindow = "below"
    /// Render border in front of target window (rim shows over target window edges).
    case aboveWindow = "above"

    /// Convenience aliases
    public static let below: BorderOrder = .belowWindow
    public static let above: BorderOrder = .aboveWindow
    public static let `default`: BorderOrder = .belowWindow

    /// Tolerant parser supporting various user string formats.
    public init(from string: String) {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "above", "abovewindow", "above_window", "over", "top":
            self = .aboveWindow
        case "below", "belowwindow", "below_window", "under", "bottom":
            self = .belowWindow
        default:
            self = .belowWindow
        }
    }

    /// Maps BorderOrder to the underlying WindowOrderMode used by WindowServer atomic transactions.
    public var windowOrderMode: WindowOrderMode {
        switch self {
        case .belowWindow: return .below
        case .aboveWindow: return .above
        }
    }
}

/// Configuration for hardware border overlays.
public struct BorderConfig: Sendable, Equatable, Codable {
    public var enabled: Bool
    public var width: CGFloat
    public var color: String
    public var unfocusedColor: String
    public var radius: CGFloat
    public var followSystemAXBorders: Bool

    // --- Milestone M3 Fields ---
    /// WindowServer relative z-ordering of the border window (.belowWindow default or .aboveWindow).
    public var order: BorderOrder

    /// Whether the border rim automatically mirrors the target window's physical corner radius.
    public var followWindowRadius: Bool

    /// Duration in seconds for border focus/unfocus color transitions (default 0.15s).
    public var fadeDuration: Double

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

    public var borderOrder: BorderOrder {
        get { order }
        set { order = newValue }
    }

    public var follow_window_radius: Bool {
        get { followWindowRadius }
        set { followWindowRadius = newValue }
    }

    public var fade_duration: Double {
        get { fadeDuration }
        set { fadeDuration = newValue }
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
        followSystemAXBorders: Bool = false,
        order: BorderOrder = .belowWindow,
        borderOrder: BorderOrder? = nil,
        followWindowRadius: Bool = true,
        follow_window_radius: Bool? = nil,
        fadeDuration: Double = 0.15,
        fade_duration: Double? = nil
    ) {
        self.enabled = enabled
        self.width = rimWidth ?? width
        self.color = focusedColor ?? activeColor ?? color
        self.unfocusedColor = inactiveColor ?? unfocusedColor
        self.radius = cornerRadius ?? radius
        self.followSystemAXBorders = followSystemAXBorders
        self.order = borderOrder ?? order
        self.followWindowRadius = follow_window_radius ?? followWindowRadius
        self.fadeDuration = fade_duration ?? fadeDuration
    }

    enum CodingKeys: String, CodingKey {
        case enabled, width, color, unfocusedColor, radius, followSystemAXBorders
        case order, followWindowRadius, fadeDuration
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? true
        self.width = (try? container.decode(CGFloat.self, forKey: .width)) ?? 2.5
        self.color = (try? container.decode(String.self, forKey: .color)) ?? "#33D17A"
        self.unfocusedColor = (try? container.decode(String.self, forKey: .unfocusedColor)) ?? "#00000000"
        self.radius = (try? container.decode(CGFloat.self, forKey: .radius)) ?? 10.0
        self.followSystemAXBorders = (try? container.decode(Bool.self, forKey: .followSystemAXBorders)) ?? false
        self.order = (try? container.decode(BorderOrder.self, forKey: .order)) ?? .belowWindow
        self.followWindowRadius = (try? container.decode(Bool.self, forKey: .followWindowRadius)) ?? true
        self.fadeDuration = (try? container.decode(Double.self, forKey: .fadeDuration)) ?? 0.15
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
    public var rulesV2: [WindowRuleV2]
    public var windowRuleV2Strings: [String]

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
        rules: [WindowRuleConfig] = [],
        rulesV2: [WindowRuleV2] = [],
        windowRuleV2Strings: [String] = []
    ) {
        self.float = float
        self.ignore = ignore
        self.rules = rules
        self.rulesV2 = rulesV2
        self.windowRuleV2Strings = windowRuleV2Strings
    }

    private enum CodingKeys: String, CodingKey {
        case float, ignore, rules
        case rulesV2 = "rules_v2"
        case windowRuleV2Strings = "window_rule_v2_strings"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.float = (try? container.decode([String].self, forKey: .float)) ?? [
            "com.apple.systempreferences",
            "com.apple.Settings",
            "com.apple.archiveutility",
            "com.apple.keychainaccess",
            "com.1password.1password"
        ]
        self.ignore = (try? container.decode([String].self, forKey: .ignore)) ?? [
            "Window Server", "Dock", "SystemUIServer", "ControlCenter",
            "NotificationCenter", "Spotlight", "Wallpaper"
        ]
        self.rules = (try? container.decode([WindowRuleConfig].self, forKey: .rules)) ?? []
        self.rulesV2 = (try? container.decode([WindowRuleV2].self, forKey: .rulesV2)) ?? []
        self.windowRuleV2Strings = (try? container.decode([String].self, forKey: .windowRuleV2Strings)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(float, forKey: .float)
        try container.encode(ignore, forKey: .ignore)
        try container.encode(rules, forKey: .rules)
        try container.encode(rulesV2, forKey: .rulesV2)
        try container.encode(windowRuleV2Strings, forKey: .windowRuleV2Strings)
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

/// Discrete window management events that can be assigned custom animation curves.
public enum AnimationEvent: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
    case windowOpen = "window_open"
    case windowClose = "window_close"
    case windowMove = "window_move"
    case workspaces = "workspaces"
    case overview = "overview"

    public var identifier: String { rawValue }
}

/// Declarative configuration for window manager motion dynamics, bezier timing curves,
/// harmonic spring oscillators, and event-to-curve bindings.
public struct AnimationConfig: Sendable, Equatable, Codable {
    public static let `default` = AnimationConfig()

    /// Master toggle for all window manager animations.
    public var enabled: Bool

    /// Dictionary of registered cubic bezier timing curves keyed by curve name.
    public var beziers: [String: CubicBezierConfig]

    /// Dictionary of registered second-order damped harmonic spring oscillators keyed by curve name.
    public var springs: [String: SpringConfiguration]

    /// Name of the curve to apply when a new window appears or opens.
    public var windowOpen: String

    /// Name of the curve to apply when a window closes or unmaps.
    public var windowClose: String

    /// Name of the curve to apply when a window changes position or tiles.
    public var windowMove: String

    /// Name of the curve to apply during workspace transitions.
    public var workspaces: String

    /// Name of the curve to apply when entering or exiting Mission Control overview.
    public var overview: String

    // --- Property Aliases for snake_case ---
    public var window_open: String {
        get { windowOpen }
        set { windowOpen = newValue }
    }

    public var window_close: String {
        get { windowClose }
        set { windowClose = newValue }
    }

    public var window_move: String {
        get { windowMove }
        set { windowMove = newValue }
    }

    public var defaultCurve: String {
        get { windowMove }
        set { windowMove = newValue }
    }

    // --- Standard Defaults ---
    public static let defaultBeziers: [String: CubicBezierConfig] = [
        "linear": .linear,
        "ease": .ease,
        "easeIn": .easeIn,
        "easeOut": .easeOut,
        "easeInOut": .easeInOut,
        "overshoot": .overshoot,
        "hyprland": .hyprlandBezier,
        "myBezier": .hyprlandBezier,
        "default": .hyprlandBezier
    ]

    public static let defaultSprings: [String: SpringConfiguration] = [
        "snappy": .hyprlandSnappy,
        "hyprlandSnappy": .hyprlandSnappy,
        "easy": .hyprlandEasy,
        "hyprlandEasy": .hyprlandEasy,
        "criticallyDamped": .criticallyDamped,
        "missionControl": .missionControl,
        "default": .hyprlandSnappy
    ]

    public init(
        enabled: Bool = true,
        beziers: [String: CubicBezierConfig] = Self.defaultBeziers,
        springs: [String: SpringConfiguration] = Self.defaultSprings,
        windowOpen: String = "snappy",
        window_open: String? = nil,
        windowClose: String = "snappy",
        window_close: String? = nil,
        windowMove: String = "snappy",
        window_move: String? = nil,
        workspaces: String = "easy",
        overview: String = "missionControl"
    ) {
        self.enabled = enabled
        self.beziers = beziers
        self.springs = springs
        self.windowOpen = window_open ?? windowOpen
        self.windowClose = window_close ?? windowClose
        self.windowMove = window_move ?? windowMove
        self.workspaces = workspaces
        self.overview = overview
    }

    enum CodingKeys: String, CodingKey {
        case enabled, beziers, springs
        case windowOpen = "window_open"
        case windowClose = "window_close"
        case windowMove = "window_move"
        case workspaces, overview
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? true
        self.beziers = (try? container.decode([String: CubicBezierConfig].self, forKey: .beziers)) ?? Self.defaultBeziers
        self.springs = (try? container.decode([String: SpringConfiguration].self, forKey: .springs)) ?? Self.defaultSprings
        self.windowOpen = (try? container.decode(String.self, forKey: .windowOpen)) ?? "snappy"
        self.windowClose = (try? container.decode(String.self, forKey: .windowClose)) ?? "snappy"
        self.windowMove = (try? container.decode(String.self, forKey: .windowMove)) ?? "snappy"
        self.workspaces = (try? container.decode(String.self, forKey: .workspaces)) ?? "easy"
        self.overview = (try? container.decode(String.self, forKey: .overview)) ?? "missionControl"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(beziers, forKey: .beziers)
        try container.encode(springs, forKey: .springs)
        try container.encode(windowOpen, forKey: .windowOpen)
        try container.encode(windowClose, forKey: .windowClose)
        try container.encode(windowMove, forKey: .windowMove)
        try container.encode(workspaces, forKey: .workspaces)
        try container.encode(overview, forKey: .overview)
    }

    // =========================================================================
    // MARK: - Curve Resolution Helpers
    // =========================================================================

    public func resolveCurve(named name: String) -> AnimationCurve? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Direct spring match
        if let spring = springs[trimmed] {
            return .spring(spring)
        }

        // 2. Direct bezier match
        if let bezier = beziers[trimmed] {
            return .bezier(bezier)
        }

        // 3. Case-insensitive dictionary match
        let lower = trimmed.lowercased()
        for (k, v) in springs where k.lowercased() == lower {
            return .spring(v)
        }
        for (k, v) in beziers where k.lowercased() == lower {
            return .bezier(v)
        }

        // 4. Standard static presets
        switch lower {
        case "snappy", "hyprlandsnappy":
            return .hyprlandSnappy
        case "easy", "hyprlandeasy":
            return .hyprlandEasy
        case "criticallydamped", "critical":
            return .criticallyDamped
        case "missioncontrol":
            return .missionControl
        case "linear":
            return .linear
        case "ease":
            return .ease
        case "easein":
            return .easeIn
        case "easeout":
            return .easeOut
        case "easeinout":
            return .easeInOut
        case "overshoot":
            return .overshoot
        case "hyprland", "hyprlandbezier", "mybezier":
            return .hyprlandBezier
        default:
            return nil
        }
    }

    public func resolveCurve(named name: String, fallback: AnimationCurve) -> AnimationCurve {
        resolveCurve(named: name) ?? fallback
    }

    public func curve(for event: AnimationEvent) -> AnimationCurve {
        switch event {
        case .windowOpen:
            return resolveCurve(named: windowOpen, fallback: .hyprlandSnappy)
        case .windowClose:
            return resolveCurve(named: windowClose, fallback: .hyprlandSnappy)
        case .windowMove:
            return resolveCurve(named: windowMove, fallback: .hyprlandSnappy)
        case .workspaces:
            return resolveCurve(named: workspaces, fallback: .hyprlandEasy)
        case .overview:
            return resolveCurve(named: overview, fallback: .missionControl)
        }
    }

    public func curve(forEventName name: String) -> AnimationCurve {
        if let event = AnimationEvent(rawValue: name.lowercased()) {
            return curve(for: event)
        }
        return resolveCurve(named: name, fallback: .hyprlandSnappy)
    }

    public func resolveCurve(for event: AnimationEvent) -> AnimationCurve {
        curve(for: event)
    }

    public func resolveCurve(for eventName: String) -> AnimationCurve {
        curve(forEventName: eventName)
    }

    public func spring(for event: AnimationEvent) -> SpringConfiguration? {
        curve(for: event).springConfiguration
    }

    public func bezier(for event: AnimationEvent) -> CubicBezierConfig? {
        curve(for: event).bezierConfiguration
    }
}

// =============================================================================
// MARK: - NiriConfig
// =============================================================================

/// Configuration settings for the Niri infinite horizontal scrolling ribbon engine.
public struct NiriConfig: Sendable, Equatable, Codable {
    public var gap: CGFloat
    public var defaultColumnWidth: ColumnWidth
    public var centerFocusedColumn: CenterFocusedColumn
    public var windowInset: CGFloat
    public var presetColumnWidths: [ColumnWidth]

    public init(
        gap: CGFloat = 8.0,
        defaultColumnWidth: ColumnWidth = .presetOneHalf,
        centerFocusedColumn: CenterFocusedColumn = .onOverflow,
        windowInset: CGFloat = 0.0,
        presetColumnWidths: [ColumnWidth] = ColumnWidth.defaultPresets
    ) {
        self.gap = max(0.0, gap)
        self.defaultColumnWidth = defaultColumnWidth
        self.centerFocusedColumn = centerFocusedColumn
        self.windowInset = max(0.0, windowInset)
        self.presetColumnWidths = presetColumnWidths
    }

    public func toNiriSettings() -> NiriSettings {
        NiriSettings(
            gap: gap,
            defaultWidth: defaultColumnWidth,
            centerMode: centerFocusedColumn,
            windowInset: windowInset
        )
    }

    // Property aliases for snake_case TOML
    public var default_column_width: ColumnWidth {
        get { defaultColumnWidth }
        set { defaultColumnWidth = newValue }
    }

    public var default_width: ColumnWidth {
        get { defaultColumnWidth }
        set { defaultColumnWidth = newValue }
    }

    public var center_focused_column: CenterFocusedColumn {
        get { centerFocusedColumn }
        set { centerFocusedColumn = newValue }
    }

    public var center_mode: CenterFocusedColumn {
        get { centerFocusedColumn }
        set { centerFocusedColumn = newValue }
    }

    public var window_inset: CGFloat {
        get { windowInset }
        set { windowInset = newValue }
    }

    public var preset_column_widths: [ColumnWidth] {
        get { presetColumnWidths }
        set { presetColumnWidths = newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case gap
        case defaultColumnWidth = "default_column_width"
        case centerFocusedColumn = "center_focused_column"
        case windowInset = "window_inset"
        case presetColumnWidths = "preset_column_widths"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.gap = (try? container.decode(CGFloat.self, forKey: .gap)) ?? 8.0
        self.defaultColumnWidth = (try? container.decode(ColumnWidth.self, forKey: .defaultColumnWidth)) ?? .presetOneHalf
        self.centerFocusedColumn = (try? container.decode(CenterFocusedColumn.self, forKey: .centerFocusedColumn)) ?? .onOverflow
        self.windowInset = (try? container.decode(CGFloat.self, forKey: .windowInset)) ?? 0.0
        self.presetColumnWidths = (try? container.decode([ColumnWidth].self, forKey: .presetColumnWidths)) ?? ColumnWidth.defaultPresets
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(gap, forKey: .gap)
        try container.encode(defaultColumnWidth, forKey: .defaultColumnWidth)
        try container.encode(centerFocusedColumn, forKey: .centerFocusedColumn)
        try container.encode(windowInset, forKey: .windowInset)
        try container.encode(presetColumnWidths, forKey: .presetColumnWidths)
    }
}

/// Configuration settings for multi-touch gestures and touch hotzone padding,
/// reflecting macOS 27.2 WindowManager.framework preferences.
public struct GestureConfig: Sendable, Equatable, Codable {
    public var tilingTouchHotzonePadding: Double
    public var hotEdgeSpaceSwitchTouchPadding: Double
    public var missionControlTopZoneTouchPadding: Double
    public var gestureHysteresis: Double

    public init(
        tilingTouchHotzonePadding: Double = 16.0,
        hotEdgeSpaceSwitchTouchPadding: Double = 12.0,
        missionControlTopZoneTouchPadding: Double = 20.0,
        gestureHysteresis: Double = 10.0
    ) {
        self.tilingTouchHotzonePadding = tilingTouchHotzonePadding
        self.hotEdgeSpaceSwitchTouchPadding = hotEdgeSpaceSwitchTouchPadding
        self.missionControlTopZoneTouchPadding = missionControlTopZoneTouchPadding
        self.gestureHysteresis = gestureHysteresis
    }

    // Property aliases for snake_case / camelCase
    public var tiling_touch_hotzone_padding: Double {
        get { tilingTouchHotzonePadding }
        set { tilingTouchHotzonePadding = newValue }
    }

    public var hot_edge_space_switch_touch_padding: Double {
        get { hotEdgeSpaceSwitchTouchPadding }
        set { hotEdgeSpaceSwitchTouchPadding = newValue }
    }

    public var mission_control_top_zone_touch_padding: Double {
        get { missionControlTopZoneTouchPadding }
        set { missionControlTopZoneTouchPadding = newValue }
    }

    public var gesture_hysteresis: Double {
        get { gestureHysteresis }
        set { gestureHysteresis = newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case tilingTouchHotzonePadding = "tiling_touch_hotzone_padding"
        case hotEdgeSpaceSwitchTouchPadding = "hot_edge_space_switch_touch_padding"
        case missionControlTopZoneTouchPadding = "mission_control_top_zone_touch_padding"
        case gestureHysteresis = "gesture_hysteresis"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tilingTouchHotzonePadding = (try? container.decode(Double.self, forKey: .tilingTouchHotzonePadding)) ?? 16.0
        self.hotEdgeSpaceSwitchTouchPadding = (try? container.decode(Double.self, forKey: .hotEdgeSpaceSwitchTouchPadding)) ?? 12.0
        self.missionControlTopZoneTouchPadding = (try? container.decode(Double.self, forKey: .missionControlTopZoneTouchPadding)) ?? 20.0
        self.gestureHysteresis = (try? container.decode(Double.self, forKey: .gestureHysteresis)) ?? 10.0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tilingTouchHotzonePadding, forKey: .tilingTouchHotzonePadding)
        try container.encode(hotEdgeSpaceSwitchTouchPadding, forKey: .hotEdgeSpaceSwitchTouchPadding)
        try container.encode(missionControlTopZoneTouchPadding, forKey: .missionControlTopZoneTouchPadding)
        try container.encode(gestureHysteresis, forKey: .gestureHysteresis)
    }
}

/// Root declarative configuration for OmniBlack.
public struct OmniConfig: Sendable, Equatable, Codable {
    public var borders: BorderConfig
    public var dwindle: DwindleConfig
    public var rules: RuleConfig
    public var hotkeys: [HotkeyBinding]
    public var animations: AnimationConfig
    public var niri: NiriConfig
    public var gestures: GestureConfig

    public init(
        borders: BorderConfig = BorderConfig(),
        dwindle: DwindleConfig = DwindleConfig(),
        rules: RuleConfig = RuleConfig(),
        hotkeys: [HotkeyBinding] = Self.defaultHotkeys,
        animations: AnimationConfig = AnimationConfig(),
        niri: NiriConfig = NiriConfig(),
        gestures: GestureConfig = GestureConfig()
    ) {
        self.borders = borders
        self.dwindle = dwindle
        self.rules = rules
        self.hotkeys = hotkeys
        self.animations = animations
        self.niri = niri
        self.gestures = gestures
    }

    enum CodingKeys: String, CodingKey {
        case borders, dwindle, rules, hotkeys, animations, niri, gestures
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.borders = (try? container.decode(BorderConfig.self, forKey: .borders)) ?? BorderConfig()
        self.dwindle = (try? container.decode(DwindleConfig.self, forKey: .dwindle)) ?? DwindleConfig()
        self.rules = (try? container.decode(RuleConfig.self, forKey: .rules)) ?? RuleConfig()
        self.hotkeys = (try? container.decode([HotkeyBinding].self, forKey: .hotkeys)) ?? Self.defaultHotkeys
        self.animations = (try? container.decode(AnimationConfig.self, forKey: .animations)) ?? AnimationConfig()
        self.niri = (try? container.decode(NiriConfig.self, forKey: .niri)) ?? NiriConfig()
        self.gestures = (try? container.decode(GestureConfig.self, forKey: .gestures)) ?? GestureConfig()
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
        order = "\(borders.order.rawValue)"
        follow_window_radius = \(borders.followWindowRadius)
        fade_duration = \(borders.fadeDuration)

        [animations]
        enabled = \(animations.enabled)
        window_open = "\(Self.escapeTOMLString(animations.windowOpen))"
        window_close = "\(Self.escapeTOMLString(animations.windowClose))"
        window_move = "\(Self.escapeTOMLString(animations.windowMove))"
        workspaces = "\(Self.escapeTOMLString(animations.workspaces))"
        overview = "\(Self.escapeTOMLString(animations.overview))"

        [animations.beziers]

        """

        for (name, bezier) in animations.beziers.sorted(by: { $0.key < $1.key }) {
            toml += "\(name) = [\(bezier.x1), \(bezier.y1), \(bezier.x2), \(bezier.y2)]\n"
        }

        for (name, spring) in animations.springs.sorted(by: { $0.key < $1.key }) {
            toml += "\n[animations.springs.\(name)]\n"
            toml += "damping_ratio = \(spring.dampingRatio)\n"
            toml += "angular_frequency = \(spring.angularFrequency)\n"
            toml += "mass = \(spring.mass)\n"
            toml += "stiffness = \(spring.stiffness)\n"
            toml += "damping = \(spring.damping)\n"
            toml += "velocity_threshold = \(spring.velocityThreshold)\n"
            toml += "displacement_threshold = \(spring.displacementThreshold)\n"
        }

        toml += """

        [dwindle]
        defaultSplitRatio = \(dwindle.defaultSplitRatio)
        splitWidthMultiplier = \(dwindle.splitWidthMultiplier)
        smartSplit = \(dwindle.smartSplit)
        innerGap = \(dwindle.innerGap)
        outerGap = \(dwindle.outerGap)
        singleWindowMode = "\(Self.escapeTOMLString(dwindle.singleWindowMode))"

        [niri]
        gap = \(niri.gap)
        default_column_width = "\(niri.defaultColumnWidth.description)"
        center_focused_column = "\(niri.centerFocusedColumn.rawValue)"
        window_inset = \(niri.windowInset)
        preset_column_widths = [\(niri.presetColumnWidths.map { "\"\(Self.escapeTOMLString($0.description))\"" }.joined(separator: ", "))]

        [gestures]
        tiling_touch_hotzone_padding = \(gestures.tilingTouchHotzonePadding)
        hot_edge_space_switch_touch_padding = \(gestures.hotEdgeSpaceSwitchTouchPadding)
        mission_control_top_zone_touch_padding = \(gestures.missionControlTopZoneTouchPadding)
        gesture_hysteresis = \(gestures.gestureHysteresis)

        [rules]
        float = [
        \(rules.float.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n"))
        ]
        ignore = [
        \(rules.ignore.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n"))
        ]

        """

        if !rules.windowRuleV2Strings.isEmpty {
            toml += "windowrulev2 = [\n"
            toml += rules.windowRuleV2Strings.map { "    \"\(Self.escapeTOMLString($0))\"" }.joined(separator: ",\n")
            toml += "\n]\n"
        }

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

        let stringRulesSet = Set(rules.windowRuleV2Strings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        for r in rules.rulesV2 {
            if stringRulesSet.contains(r.rawRule.trimmingCharacters(in: .whitespacesAndNewlines)) {
                continue
            }
            toml += "\n[[rules.v2]]\n"
            if let bid = r.criteria.appID { toml += "bundle_id = \"\(Self.escapeTOMLString(bid))\"\n" }
            if let app = r.criteria.appName { toml += "app_name = \"\(Self.escapeTOMLString(app))\"\n" }
            if let t = r.criteria.title { toml += "title = \"\(Self.escapeTOMLString(t))\"\n" }
            if let it = r.criteria.initialTitle { toml += "initial_title = \"\(Self.escapeTOMLString(it))\"\n" }
            if let fl = r.criteria.isFloating { toml += "is_floating = \(fl)\n" }
            if let fs = r.criteria.isFullscreen { toml += "is_fullscreen = \(fs)\n" }
            if let ws = r.criteria.workspace { toml += "workspace = \"\(Self.escapeTOMLString(ws))\"\n" }
            if let tg = r.criteria.tag { toml += "tag = \"\(Self.escapeTOMLString(tg))\"\n" }

            if let fl = r.effects.floating { toml += "floating = \(fl)\n" }
            if let ws = r.effects.workspace { toml += "target_workspace = \"\(Self.escapeTOMLString(ws))\"\n" }
            if let s = r.effects.size { toml += "size = [\(s.width), \(s.height)]\n" }
            if let p = r.effects.position { toml += "position = [\(p.x), \(p.y)]\n" }
            if let c = r.effects.center { toml += "center = \(c)\n" }
            if let n = r.effects.noInitialFocus { toml += "no_initial_focus = \(n)\n" }
            if let sr = r.effects.splitRatio { toml += "split_ratio = \(sr)\n" }
            if let cw = r.effects.columnWidth { toml += "column_width = \"\(cw.description)\"\n" }
            if let a = r.effects.animationStyle { toml += "animation_style = \"\(Self.escapeTOMLString(a.description))\"\n" }
            if let na = r.effects.noAnim { toml += "no_anim = \(na)\n" }
            if let op = r.effects.opacity { toml += "opacity = \(op)\n" }
            if let iop = r.effects.inactiveOpacity { toml += "inactive_opacity = \(iop)\n" }
            if let bw = r.effects.borderWidth { toml += "border_width = \(bw)\n" }
            if let bc = r.effects.borderColor {
                if let inact = bc.inactive {
                    toml += "border_color = \"\(String(format: "#%08X #%08X", bc.active, inact))\"\n"
                } else {
                    toml += "border_color = \"\(String(format: "#%08X", bc.active))\"\n"
                }
            }
            if let nb = r.effects.noBorder { toml += "no_border = \(nb)\n" }
            if let tg = r.effects.tag { toml += "apply_tag = \"\(Self.escapeTOMLString(tg))\"\n" }
            if let ig = r.effects.ignore { toml += "ignore = \(ig)\n" }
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

                case "order", "border_order", "borderOrder":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "borders.order", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.order = BorderOrder(from: s)

                case "follow_window_radius", "followWindowRadius":
                    guard let b = val.boolValue else {
                        throw TOMLError.typeMismatch(key: "borders.follow_window_radius", expected: "boolean", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.followWindowRadius = b

                case "fade_duration", "fadeDuration":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "borders.fade_duration", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    borders.fadeDuration = num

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

        // Decode windowrulev2 string arrays if present
        let wr2Val = root["windowrulev2"]
            ?? (root["rules"]?.tableValue?["windowrulev2"])
            ?? (root["rules"]?.arrayTableValue?.compactMap { $0["windowrulev2"] }.first)
        if let wr2Val = wr2Val, case .array(let arr) = wr2Val {
            for item in arr {
                if let s = item.stringValue {
                    rules.windowRuleV2Strings.append(s)
                    if let parsed = WindowRuleV2Parser.parse(ruleString: s) {
                        rules.rulesV2.append(parsed)
                    }
                }
            }
        }

        // Decode [[rules.v2]] or [[rules_v2]] table arrays
        var tablesV2: [[String: TOMLValue]] = []
        if let arrTbl = root["rules"]?.tableValue?["v2"]?.arrayTableValue {
            tablesV2.append(contentsOf: arrTbl)
        }
        if let arrTbl = root["rules.v2"]?.arrayTableValue {
            tablesV2.append(contentsOf: arrTbl)
        }
        if let arrTbl = root["rules_v2"]?.arrayTableValue {
            tablesV2.append(contentsOf: arrTbl)
        }

        for tbl in tablesV2 {
            var criteria = WindowRuleCriteria()
            var effects = WindowRuleEffects()

            // Criteria
            if let bid = tbl["bundle_id"]?.stringValue ?? tbl["bundleID"]?.stringValue ?? tbl["app_id"]?.stringValue ?? tbl["class"]?.stringValue {
                criteria.appID = bid
            }
            if let app = tbl["app_name"]?.stringValue ?? tbl["appName"]?.stringValue {
                criteria.appName = app
            }
            if let t = tbl["title"]?.stringValue {
                criteria.title = t
            }
            if let it = tbl["initial_title"]?.stringValue ?? tbl["initialTitle"]?.stringValue {
                criteria.initialTitle = it
            }
            if let fl = tbl["is_floating"]?.boolValue ?? tbl["isFloating"]?.boolValue {
                criteria.isFloating = fl
            }
            if let fs = tbl["is_fullscreen"]?.boolValue ?? tbl["isFullscreen"]?.boolValue {
                criteria.isFullscreen = fs
            }
            if let ws = tbl["workspace"]?.stringValue ?? tbl["onworkspace"]?.stringValue {
                criteria.workspace = ws
            }
            if let mt = tbl["match_tag"]?.stringValue {
                criteria.tag = mt
            } else if let tg = tbl["tag"]?.stringValue,
                      (tbl["apply_tag"] != nil || tbl["target_tag"] != nil || tbl["set_tag"] != nil) {
                criteria.tag = tg
            }

            // Effects
            if let fl = tbl["floating"]?.boolValue {
                effects.floating = fl
            }
            if let ws = tbl["target_workspace"]?.stringValue {
                effects.workspace = ws
            } else if let ws = tbl["workspace"]?.stringValue, criteria.workspace == nil {
                effects.workspace = ws
            }
            if let sArr = tbl["size"]?.arrayValue, sArr.count >= 2,
               let w = sArr[0].doubleValue, let h = sArr[1].doubleValue {
                effects.size = CGSize(width: CGFloat(w), height: CGFloat(h))
            } else if let sStr = tbl["size"]?.stringValue {
                let parts = sStr.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
                if parts.count >= 2, let w = Double(parts[0]), let h = Double(parts[1]) {
                    effects.size = CGSize(width: CGFloat(w), height: CGFloat(h))
                }
            }
            if let pArr = tbl["position"]?.arrayValue, pArr.count >= 2,
               let x = pArr[0].doubleValue, let y = pArr[1].doubleValue {
                effects.position = CGPoint(x: CGFloat(x), y: CGFloat(y))
            } else if let pStr = tbl["position"]?.stringValue ?? tbl["move"]?.stringValue {
                let parts = pStr.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
                if parts.count >= 2, let x = Double(parts[0]), let y = Double(parts[1]) {
                    effects.position = CGPoint(x: CGFloat(x), y: CGFloat(y))
                }
            }
            if let c = tbl["center"]?.boolValue {
                effects.center = c
            }
            if let n = tbl["no_initial_focus"]?.boolValue ?? tbl["noInitialFocus"]?.boolValue {
                effects.noInitialFocus = n
            }
            if let sr = tbl["split_ratio"]?.doubleValue ?? tbl["splitRatio"]?.doubleValue {
                effects.splitRatio = sr
            }
            if let cwStr = tbl["column_width"]?.stringValue ?? tbl["columnWidth"]?.stringValue {
                switch cwStr.lowercased() {
                case "1/3": effects.columnWidth = .presetOneThird
                case "1/2": effects.columnWidth = .presetOneHalf
                case "2/3": effects.columnWidth = .presetTwoThirds
                case "1/1", "1", "full": effects.columnWidth = .presetFull
                default:
                    if let d = Double(cwStr) {
                        effects.columnWidth = d <= 1.0 ? .proportion(CGFloat(d)) : .fixed(CGFloat(d))
                    }
                }
            }
            if let aStr = tbl["animation"]?.stringValue ?? tbl["animation_style"]?.stringValue ?? tbl["animationStyle"]?.stringValue {
                effects.animationStyle = AnimationStyle.parse(string: aStr)
            }
            if let na = tbl["no_anim"]?.boolValue ?? tbl["noAnim"]?.boolValue {
                effects.noAnim = na
            }
            if let op = tbl["opacity"]?.doubleValue {
                effects.opacity = Float(op)
            }
            if let iop = tbl["inactive_opacity"]?.doubleValue ?? tbl["inactiveOpacity"]?.doubleValue {
                effects.inactiveOpacity = Float(iop)
            }
            if let bw = tbl["border_width"]?.doubleValue ?? tbl["borderWidth"]?.doubleValue {
                effects.borderWidth = CGFloat(bw)
            }
            if let bc = tbl["border_color"]?.stringValue ?? tbl["borderColor"]?.stringValue {
                effects.borderColor = BorderColors(hex: bc)
            }
            if let nb = tbl["no_border"]?.boolValue ?? tbl["noBorder"]?.boolValue {
                effects.noBorder = nb
            }
            if let tg = tbl["apply_tag"]?.stringValue ?? tbl["target_tag"]?.stringValue ?? tbl["set_tag"]?.stringValue {
                effects.tag = tg
            } else if criteria.tag == nil, let tg = tbl["tag"]?.stringValue {
                effects.tag = tg
            }
            if let ig = tbl["ignore"]?.boolValue {
                effects.ignore = ig
            }

            rules.rulesV2.append(WindowRuleV2(rawRule: "[[rules.v2]]", effects: effects, criteria: criteria))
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

        // Decode Animations
        var animations = AnimationConfig()

        if let animVal = root["animations"] {
            guard case .table(let aTable) = animVal else {
                throw TOMLError.typeMismatch(key: "animations", expected: "table", actual: actualTypeDescription(animVal), position: nil)
            }

            for (key, val) in aTable {
                switch key {
                case "enabled":
                    guard let b = val.boolValue else {
                        throw TOMLError.typeMismatch(key: "animations.enabled", expected: "boolean", actual: actualTypeDescription(val), position: nil)
                    }
                    animations.enabled = b

                case "window_open", "windowOpen":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "animations.window_open", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    animations.windowOpen = s

                case "window_close", "windowClose":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "animations.window_close", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    animations.windowClose = s

                case "window_move", "windowMove":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "animations.window_move", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    animations.windowMove = s

                case "workspaces":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "animations.workspaces", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    animations.workspaces = s

                case "overview":
                    guard let s = val.stringValue else {
                        throw TOMLError.typeMismatch(key: "animations.overview", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    animations.overview = s

                case "beziers":
                    guard case .table(let bDict) = val else {
                        throw TOMLError.typeMismatch(key: "animations.beziers", expected: "table", actual: actualTypeDescription(val), position: nil)
                    }
                    for (name, bVal) in bDict {
                        if case .array(let coords) = bVal {
                            guard coords.count >= 4,
                                  let x1 = coords[0].doubleValue,
                                  let y1 = coords[1].doubleValue,
                                  let x2 = coords[2].doubleValue,
                                  let y2 = coords[3].doubleValue else {
                                throw TOMLError.typeMismatch(key: "animations.beziers.\(name)", expected: "array of 4 numbers [x1, y1, x2, y2]", actual: actualTypeDescription(bVal), position: nil)
                            }
                            animations.beziers[name] = CubicBezierConfig(x1: x1, y1: y1, x2: x2, y2: y2)
                        } else if case .table(let t) = bVal {
                            guard let x1 = t["x1"]?.doubleValue,
                                  let y1 = t["y1"]?.doubleValue,
                                  let x2 = t["x2"]?.doubleValue,
                                  let y2 = t["y2"]?.doubleValue else {
                                throw TOMLError.typeMismatch(key: "animations.beziers.\(name)", expected: "table with x1, y1, x2, y2", actual: actualTypeDescription(bVal), position: nil)
                            }
                            animations.beziers[name] = CubicBezierConfig(x1: x1, y1: y1, x2: x2, y2: y2)
                        } else {
                            throw TOMLError.typeMismatch(key: "animations.beziers.\(name)", expected: "array or table", actual: actualTypeDescription(bVal), position: nil)
                        }
                    }

                case "springs":
                    guard case .table(let sDict) = val else {
                        throw TOMLError.typeMismatch(key: "animations.springs", expected: "table", actual: actualTypeDescription(val), position: nil)
                    }
                    for (name, sVal) in sDict {
                        if case .table(let t) = sVal {
                            let mass = t["mass"]?.doubleValue ?? 1.0
                            let vThresh = t["velocity_threshold"]?.doubleValue ?? t["velocityThreshold"]?.doubleValue ?? 0.5
                            let dThresh = t["displacement_threshold"]?.doubleValue ?? t["displacementThreshold"]?.doubleValue ?? 0.1

                            if let k = (t["stiffness"]?.doubleValue ?? t["stiff"]?.doubleValue ?? t["k"]?.doubleValue),
                               let c = (t["damping"]?.doubleValue ?? t["damp"]?.doubleValue ?? t["c"]?.doubleValue) {
                                guard k > 0, c >= 0, mass > 0 else {
                                    throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "positive stiffness and mass, non-negative damping", actual: "stiffness=\(k), damping=\(c), mass=\(mass)", position: nil)
                                }
                                animations.springs[name] = SpringConfiguration(
                                    stiffness: k,
                                    damping: c,
                                    mass: mass,
                                    velocityThreshold: max(0.001, vThresh),
                                    displacementThreshold: max(0.001, dThresh)
                                )
                            } else if let zeta = (t["damping_ratio"]?.doubleValue ?? t["dampingRatio"]?.doubleValue ?? t["zeta"]?.doubleValue),
                                      let omega = (t["angular_frequency"]?.doubleValue ?? t["angularFrequency"]?.doubleValue ?? t["frequency"]?.doubleValue ?? t["omega"]?.doubleValue) {
                                guard omega > 0, zeta >= 0, mass > 0 else {
                                    throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "positive angular_frequency and mass, non-negative damping_ratio", actual: "omega=\(omega), zeta=\(zeta), mass=\(mass)", position: nil)
                                }
                                animations.springs[name] = SpringConfiguration(
                                    dampingRatio: zeta,
                                    angularFrequency: omega,
                                    mass: mass,
                                    velocityThreshold: max(0.001, vThresh),
                                    displacementThreshold: max(0.001, dThresh)
                                )
                            } else {
                                throw TOMLError.typeMismatch(
                                    key: "animations.springs.\(name)",
                                    expected: "table with (stiffness, damping) or (damping_ratio, angular_frequency)",
                                    actual: actualTypeDescription(sVal),
                                    position: nil
                                )
                            }
                        } else if case .array(let nums) = sVal {
                            guard nums.count >= 2,
                                  let val1 = nums[0].doubleValue,
                                  let val2 = nums[1].doubleValue else {
                                throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "array of at least 2 numbers [stiffness, damping]", actual: actualTypeDescription(sVal), position: nil)
                            }
                            let mass = nums.count >= 3 ? (nums[2].doubleValue ?? 1.0) : 1.0
                            guard val1 > 0, val2 >= 0, mass > 0 else {
                                throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "positive stiffness and mass, non-negative damping", actual: "stiffness=\(val1), damping=\(val2), mass=\(mass)", position: nil)
                            }
                            animations.springs[name] = SpringConfiguration(
                                stiffness: val1,
                                damping: val2,
                                mass: mass
                            )
                        } else {
                            throw TOMLError.typeMismatch(key: "animations.springs.\(name)", expected: "table or array", actual: actualTypeDescription(sVal), position: nil)
                        }
                    }

                default:
                    break
                }
            }
        }

        // Decode Niri
        var niri = NiriConfig()
        if let niriVal = root["niri"] {
            guard case .table(let nTable) = niriVal else {
                throw TOMLError.typeMismatch(key: "niri", expected: "table", actual: actualTypeDescription(niriVal), position: nil)
            }

            for (key, val) in nTable {
                switch key {
                case "gap":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "niri.gap", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    niri.gap = CGFloat(num)

                case "default_width", "default_column_width", "defaultColumnWidth":
                    if let s = val.stringValue {
                        switch s.lowercased() {
                        case "1/3": niri.defaultColumnWidth = .presetOneThird
                        case "1/2": niri.defaultColumnWidth = .presetOneHalf
                        case "2/3": niri.defaultColumnWidth = .presetTwoThirds
                        case "1/1", "1", "full": niri.defaultColumnWidth = .presetFull
                        default:
                            if let d = Double(s) {
                                niri.defaultColumnWidth = d <= 1.0 ? .proportion(CGFloat(d)) : .fixed(CGFloat(d))
                            }
                        }
                    } else if let num = val.doubleValue {
                        niri.defaultColumnWidth = num <= 1.0 ? .proportion(CGFloat(num)) : .fixed(CGFloat(num))
                    }

                case "center_mode", "center_focused_column", "centerFocusedColumn":
                    guard let s = val.stringValue?.lowercased() else {
                        throw TOMLError.typeMismatch(key: "niri.center_focused_column", expected: "string", actual: actualTypeDescription(val), position: nil)
                    }
                    switch s {
                    case "always": niri.centerFocusedColumn = .always
                    case "on_overflow", "onoverflow", "on-overflow": niri.centerFocusedColumn = .onOverflow
                    case "never": niri.centerFocusedColumn = .never
                    default: break
                    }

                case "window_inset", "windowInset":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "niri.window_inset", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    niri.windowInset = CGFloat(num)

                case "preset_column_widths", "presetColumnWidths":
                    guard case .array(let arr) = val else {
                        throw TOMLError.typeMismatch(key: "niri.preset_column_widths", expected: "array", actual: actualTypeDescription(val), position: nil)
                    }
                    var presets: [ColumnWidth] = []
                    for item in arr {
                        if let s = item.stringValue {
                            switch s.lowercased() {
                            case "1/3": presets.append(.presetOneThird)
                            case "1/2": presets.append(.presetOneHalf)
                            case "2/3": presets.append(.presetTwoThirds)
                            case "1/1", "1", "full": presets.append(.presetFull)
                            default:
                                if let d = Double(s) {
                                    presets.append(d <= 1.0 ? .proportion(CGFloat(d)) : .fixed(CGFloat(d)))
                                }
                            }
                        } else if let num = item.doubleValue {
                            presets.append(num <= 1.0 ? .proportion(CGFloat(num)) : .fixed(CGFloat(num)))
                        }
                    }
                    if !presets.isEmpty {
                        niri.presetColumnWidths = presets
                    }

                default:
                    break
                }
            }
        }

        // Decode Gestures
        var gestures = GestureConfig()
        if let gVal = root["gestures"] {
            guard case .table(let gTable) = gVal else {
                throw TOMLError.typeMismatch(key: "gestures", expected: "table", actual: actualTypeDescription(gVal), position: nil)
            }
            for (key, val) in gTable {
                switch key {
                case "tiling_touch_hotzone_padding", "tilingTouchHotzonePadding":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "gestures.tiling_touch_hotzone_padding", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    gestures.tilingTouchHotzonePadding = num
                case "hot_edge_space_switch_touch_padding", "hotEdgeSpaceSwitchTouchPadding":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "gestures.hot_edge_space_switch_touch_padding", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    gestures.hotEdgeSpaceSwitchTouchPadding = num
                case "mission_control_top_zone_touch_padding", "missionControlTopZoneTouchPadding":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "gestures.mission_control_top_zone_touch_padding", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    gestures.missionControlTopZoneTouchPadding = num
                case "gesture_hysteresis", "gestureHysteresis", "modal_hysteresis", "modalHysteresis":
                    guard let num = val.doubleValue else {
                        throw TOMLError.typeMismatch(key: "gestures.gesture_hysteresis", expected: "number", actual: actualTypeDescription(val), position: nil)
                    }
                    gestures.gestureHysteresis = num
                default:
                    break
                }
            }
        }

        return OmniConfig(
            borders: borders,
            dwindle: dwindle,
            rules: rules,
            hotkeys: hotkeys,
            animations: animations,
            niri: niri,
            gestures: gestures
        )
    }
}
