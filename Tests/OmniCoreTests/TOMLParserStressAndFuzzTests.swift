import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
import OmniUI

@Suite("Milestone M3 Challenger: TOML Parser Stress & Fuzzing Suite", .serialized)
struct TOMLParserStressAndFuzzTests {

    // MARK: - 1. Deeply Nested Structures

    @Test("Adversarial: Deeply nested table headers (20 levels) parse correctly")
    func testDeeplyNestedTables20Levels() throws {
        let levels = (1...20).map { "level\($0)" }.joined(separator: ".")
        let toml = """
        [\(levels)]
        deep_key = "deep_value"
        numeric_leaf = 42
        """

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        var current = root
        for i in 1...19 {
            let key = "level\(i)"
            guard let nextVal = current[key], case .table(let subTable) = nextVal else {
                Issue.record("Expected table at level\(i)")
                return
            }
            current = subTable
        }

        guard let leafTableVal = current["level20"], case .table(let leafTable) = leafTableVal else {
            Issue.record("Expected table at level20")
            return
        }

        #expect(leafTable["deep_key"]?.stringValue == "deep_value")
        #expect(leafTable["numeric_leaf"]?.intValue == 42)
    }

    @Test("Adversarial: Deeply nested inline tables (10 levels) parse correctly")
    func testDeeplyNestedInlineTables10Levels() throws {
        var toml = "root = "
        for i in 1...10 {
            toml += "{ level\(i) = "
        }
        toml += "999"
        for _ in 1...10 {
            toml += " }"
        }
        toml += "\n"

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        guard let rootVal = root["root"] else {
            Issue.record("Missing 'root'")
            return
        }

        var current = rootVal
        for i in 1...10 {
            guard case .table(let dict) = current, let next = dict["level\(i)"] else {
                Issue.record("Failed navigating inline table at level\(i)")
                return
            }
            current = next
        }

        #expect(current.intValue == 999)
    }

    @Test("Adversarial: Deeply nested inline arrays with whitespace parse correctly")
    func testDeeplyNestedInlineArraysWithWhitespace() throws {
        var toml = "nested = "
        for _ in 1...12 {
            toml += "[ "
        }
        toml += "12345"
        for _ in 1...12 {
            toml += " ]"
        }
        toml += "\n"

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        guard var current = root["nested"] else {
            Issue.record("Missing 'nested'")
            return
        }

        for _ in 1...12 {
            guard case .array(let arr) = current, let first = arr.first else {
                Issue.record("Failed navigating nested array")
                return
            }
            current = first
        }

        #expect(current.intValue == 12345)
    }

    @Test("Adversarial: Nested array of tables across multiple segments")
    func testDeepArrayOfTablesNesting() throws {
        let toml = """
        [[cluster.node.services]]
        name = "auth"
        port = 8080

        [[cluster.node.services]]
        name = "billing"
        port = 8081
        """

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        guard let clusterVal = root["cluster"], case .table(let cluster) = clusterVal,
              let nodeVal = cluster["node"], case .table(let node) = nodeVal,
              let servicesVal = node["services"],
              let services = servicesVal.arrayTableValue else {
            Issue.record("Failed navigating deep array of tables")
            return
        }

        #expect(services.count == 2)
        #expect(services[0]["name"]?.stringValue == "auth")
        #expect(services[0]["port"]?.intValue == 8080)
        #expect(services[1]["name"]?.stringValue == "billing")
        #expect(services[1]["port"]?.intValue == 8081)
    }

    // MARK: - 2. Mixed Quotes, Multiline Strings & Escapes

    @Test("Adversarial: Multiline string with line-continuation backslash and escaped quotes")
    func testMultilineStringsEscapesAndContinuation() throws {
        let toml = """
        continuation = \"\"\"
        The quick brown \\
            fox jumps over \\
            the lazy dog.\"\"\"

        escaped_quotes = \"\"\"Here is a \\\"quote\\\" inside.\"\"\"
        escaped_slashes = \"C:\\\\Program Files\\\\OmniBlack\"
        control_chars = \"\\t\\n\\r\\b\\f\"
        unicode_4hex = \"\\u0041\\u00E9\\u2603\"
        unicode_8hex = \"\\U0001F600\"
        """

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        #expect(root["continuation"]?.stringValue == "The quick brown fox jumps over the lazy dog.")
        #expect(root["escaped_quotes"]?.stringValue == "Here is a \"quote\" inside.")
        #expect(root["escaped_slashes"]?.stringValue == "C:\\Program Files\\OmniBlack")
        #expect(root["control_chars"]?.stringValue == "\t\n\r\u{0008}\u{000C}")
        #expect(root["unicode_4hex"]?.stringValue == "Aé☃")
        #expect(root["unicode_8hex"]?.stringValue == "😀")
    }

    @Test("Adversarial: Multiline literal strings preserve raw characters without unescaping")
    func testMultilineLiteralStringsRaw() throws {
        let toml = """
        regex = '''
        [a-z0-9_.-]+@[a-z0-9.-]+\\.[a-z]{2,}
        '''
        raw_slashes = '''C:\\Windows\\System32\\drivers'''
        quotes_in_literal = '''"Hello", she said, 'this is raw'.'''
        """

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        #expect(root["regex"]?.stringValue == "[a-z0-9_.-]+@[a-z0-9.-]+\\.[a-z]{2,}\n")
        #expect(root["raw_slashes"]?.stringValue == "C:\\Windows\\System32\\drivers")
        #expect(root["quotes_in_literal"]?.stringValue == "\"Hello\", she said, 'this is raw'.")
    }

    @Test("Adversarial: Bare keys, quoted keys with symbols and dots, and comments")
    func testBareAndQuotedKeys() throws {
        let toml = """
        # Global configuration
        bare-key_123 = "simple"
        "quoted.key.with.dots" = "dotted"
        "with whitespace and #hash" = "symbols"
        1234 = "numeric bare key"
        true = "boolean bare key"
        """

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        #expect(root["bare-key_123"]?.stringValue == "simple")
        #expect(root["quoted.key.with.dots"]?.stringValue == "dotted")
        #expect(root["with whitespace and #hash"]?.stringValue == "symbols")
        #expect(root["1234"]?.stringValue == "numeric bare key")
        #expect(root["true"]?.stringValue == "boolean bare key")
    }

    // MARK: - 3. Number Formats & Validation

    @Test("Adversarial: Valid and edge-case numeric formats parse accurately")
    func testNumericRepresentations() throws {
        let toml = """
        hex_digits = 0x1234
        oct1 = 0o755
        oct2 = 0o7_5_5
        bin1 = 0b1101_0010
        dec_pos = +42
        dec_neg = -12345
        dec_grouped = 1_000_000
        float_exp_pos = 1e6
        float_exp_neg = 2.5e-3
        float_exp_cap = +3.14E+2
        float_pos_inf = +inf
        float_neg_inf = -inf
        float_pos_nan = +nan
        float_neg_nan = -nan
        """

        let parser = try TOMLParser(source: toml)
        let root = try parser.parse()

        #expect(root["hex_digits"]?.int64Value == 0x1234)
        #expect(root["oct1"]?.int64Value == 493)
        #expect(root["oct2"]?.int64Value == 493)
        #expect(root["bin1"]?.int64Value == 0b1101_0010)
        #expect(root["dec_pos"]?.int64Value == 42)
        #expect(root["dec_neg"]?.int64Value == -12345)
        #expect(root["dec_grouped"]?.int64Value == 1_000_000)
        #expect(root["float_exp_pos"]?.doubleValue == 1000000.0)
        #expect(root["float_exp_neg"]?.doubleValue == 0.0025)
        #expect(root["float_exp_cap"]?.doubleValue == 314.0)

        #expect(root["float_pos_inf"]?.doubleValue == Double.infinity)
        #expect(root["float_neg_inf"]?.doubleValue == -Double.infinity)
        #expect(root["float_pos_nan"]?.doubleValue?.isNaN == true)
        #expect(root["float_neg_nan"]?.doubleValue?.isNaN == true)
    }

    @Test("Adversarial: Malformed numbers and underscore violations are rejected")
    func testMalformedNumberRejections() {
        let malformedInputs = [
            "num = 1.2.3",
            "num = _123",
            "num = 123_",
            "num = 1__00",
            "num = +",
            "num = -",
            "num = ++1",
            "num = --1",
            "num = 0x",
            "num = 0xG1",
            "num = 0o",
            "num = 0o89",
            "num = 0b",
            "num = 0b12",
            "num = 1e",
            "num = 1e-",
            "num = 1e+"
        ]

        for input in malformedInputs {
            #expect(throws: TOMLError.self, "Expected \(input) to throw TOMLError") {
                _ = try TOMLParser(source: input).parse()
            }
        }
    }

    // MARK: - 4. Invalid Dates & Times Cleanly Rejected

    @Test("Adversarial: Bare date/datetime formats throw TOMLError without crashing")
    func testInvalidDatesAndTimesRejection() {
        let dateInputs = [
            "date = 2026-09-18",
            "datetime = 2026-09-18T22:35:00Z",
            "time = 12:34:56",
            "partial = 2026-09"
        ]

        for input in dateInputs {
            #expect(throws: TOMLError.self) {
                _ = try TOMLParser(source: input).parse()
            }
        }
    }

    // MARK: - 5. Unclosed Delimiters & Syntax Violations

    @Test("Adversarial: Unclosed delimiters and syntax errors throw descriptive TOMLError")
    func testUnclosedSyntaxRejection() {
        let syntaxErrorInputs: [(String, String)] = [
            ("arr = [1, 2, 3", "Unclosed inline array"),
            ("tbl = { a = 1, b = 2", "Unclosed inline table"),
            ("str = \"unclosed string", "Unclosed single-line basic string"),
            ("str = \"\"\"unclosed multiline", "Unclosed multiline basic string"),
            ("str = 'unclosed literal", "Unclosed single-line literal string"),
            ("str = '''unclosed multiline literal", "Unclosed multiline literal string"),
            ("[unclosed_table", "Unclosed table header"),
            ("[[unclosed_array_table", "Unclosed array of tables header"),
            ("[]", "Empty table header"),
            ("[[]]", "Empty array of tables header"),
            ("key = 1 2", "Unexpected token after value"),
            ("key == 1", "Double equals sign"),
            ("= 10", "Missing key before equals"),
            ("k = [1, 2,, 3]", "Double comma in array")
        ]

        for (input, description) in syntaxErrorInputs {
            #expect(throws: TOMLError.self, "\(description) should throw TOMLError") {
                _ = try TOMLParser(source: input).parse()
            }
        }
    }

    // MARK: - 6. Duplicate Keys & Collision Enforcement

    @Test("Adversarial: Duplicate keys and collisions throw duplicateKey error")
    func testDuplicateKeysAndCollisions() {
        // Direct duplicate in same table
        let dup1 = """
        [borders]
        width = 2.0
        width = 4.0
        """
        #expect(throws: TOMLError.self) {
            _ = try TOMLParser(source: dup1).parse()
        }

        // Dotted key duplicate
        let dup2 = """
        a.b.c = 1
        a.b.c = 2
        """
        #expect(throws: TOMLError.self) {
            _ = try TOMLParser(source: dup2).parse()
        }

        // Inline table duplicate
        let dup3 = """
        val = { key = 1, key = 2 }
        """
        #expect(throws: TOMLError.self) {
            _ = try TOMLParser(source: dup3).parse()
        }

        // Scalar key then table collision
        let dup4 = """
        a = "scalar"
        [a]
        b = 1
        """
        #expect(throws: TOMLError.self) {
            _ = try TOMLParser(source: dup4).parse()
        }
    }

    // MARK: - 7. Large Configuration Stress Test (1,500+ lines)

    @Test("Adversarial: Large configuration (1,500+ lines) parses in under 250ms")
    func testLargeConfiguration1500LinesStress() throws {
        var lines: [String] = []

        lines.append("[borders]")
        lines.append("enabled = true")
        lines.append("width = 3.5")
        lines.append("color = \"#33D17A\"")
        lines.append("unfocused_color = \"#1E1E2E\"")
        lines.append("radius = 12.0")
        lines.append("followSystemAXBorders = false")
        lines.append("")

        lines.append("[dwindle]")
        lines.append("defaultSplitRatio = 1.1")
        lines.append("splitWidthMultiplier = 1.25")
        lines.append("smartSplit = true")
        lines.append("innerGap = 10.0")
        lines.append("outerGap = 12.0")
        lines.append("singleWindowMode = \"fullscreen\"")
        lines.append("")

        lines.append("[rules]")
        lines.append("float = [")
        for i in 1...150 {
            lines.append("    \"com.test.floatApp\(i)\",")
        }
        lines.append("]")
        lines.append("ignore = [")
        for i in 1...150 {
            lines.append("    \"IgnoreDaemon\(i)\",")
        }
        lines.append("]")
        lines.append("")

        for i in 1...100 {
            lines.append("[[rules]]")
            lines.append("bundle_id = \"com.test.managedApp\(i)\"")
            lines.append("title_regex = \".*AppTitle\(i).*\"")
            lines.append("floating = \(i % 2 == 0)")
            lines.append("workspace = \(i % 10 + 1)")
            lines.append("ignore = false")
            lines.append("")
        }

        for i in 1...250 {
            lines.append("[[hotkeys]]")
            lines.append("binding = \"Option+Shift+\(i)\"")
            lines.append("action = \"action_command_\(i)\"")
            lines.append("key = \"\(i)\"")
            lines.append("modifiers = [\"Option\", \"Shift\"]")
            lines.append("args = [\"arg_\(i)\"]")
            lines.append("")
        }

        let largeToml = lines.joined(separator: "\n")
        #expect(lines.count >= 1500, "Generated config has \(lines.count) lines")

        let clock = ContinuousClock()
        let elapsed = try clock.measure {
            let config = try OmniConfig.parseThrowing(toml: largeToml)
            #expect(config.borders.width == 3.5)
            #expect(config.rules.float.count == 150)
            #expect(config.rules.ignore.count == 150)
            #expect(config.rules.rules.count == 100)
            #expect(config.hotkeys.count == 250)
        }

        #expect(elapsed < .milliseconds(250), "Parsing 1500 lines took \(elapsed), exceeded 250ms limit")
    }

    // MARK: - 8. Round-Trip Fuzzing (100 Iterations)

    @Test("Adversarial: Round-trip serialization idempotency across 100 variations")
    func testRoundTripFuzzing100Variations() throws {
        let colors = ["#FFFFFF", "#000000", "#33D17A", "#FF0055", "#00AABBCC", "#1E1E2EFF"]
        let modes = ["fullscreen", "fit", "tiled"]
        let baseChords = ["h", "j", "k", "l", "Left Arrow", "Right Arrow", "Space", "Return", "Tab", "f"]

        for iteration in 1...100 {
            var config = OmniConfig()

            // Border fuzzing
            config.borders.enabled = (iteration % 2 == 0)
            config.borders.width = CGFloat(iteration) * 0.25
            config.borders.color = colors[iteration % colors.count]
            config.borders.unfocusedColor = colors[(iteration + 1) % colors.count]
            config.borders.radius = CGFloat(iteration % 25)
            config.borders.followSystemAXBorders = (iteration % 3 == 0)

            // Dwindle fuzzing
            config.dwindle.defaultSplitRatio = CGFloat(0.5 + Double(iteration % 20) * 0.1)
            config.dwindle.splitWidthMultiplier = CGFloat(1.0 + Double(iteration % 10) * 0.1)
            config.dwindle.smartSplit = (iteration % 2 == 1)
            config.dwindle.innerGap = CGFloat(iteration % 30)
            config.dwindle.outerGap = CGFloat(iteration % 40)
            config.dwindle.singleWindowMode = modes[iteration % modes.count]

            // Rules fuzzing
            config.rules.float = (1...(iteration % 5 + 1)).map { "com.fuzz.app\($0)_\(iteration)" }
            config.rules.ignore = (1...(iteration % 4 + 1)).map { "FuzzDaemon\($0)_\(iteration)" }
            config.rules.rules = (1...(iteration % 6 + 1)).map { idx in
                WindowRuleConfig(
                    bundleID: "com.fuzz.window\(idx)_\(iteration)",
                    titleRegex: "Title_\(idx)",
                    floating: (idx % 2 == 0),
                    workspace: UInt64(idx),
                    ignore: (idx % 3 == 0)
                )
            }

            // Hotkeys fuzzing
            config.hotkeys = (1...(iteration % 8 + 1)).map { idx in
                let key = baseChords[idx % baseChords.count]
                let chord = "Option+\(key)"
                return HotkeyBinding(
                    binding: chord,
                    action: "fuzz_action_\(idx)_\(iteration)",
                    args: ["param\(idx)"]
                )
            }

            // Round trip 1: config -> toml1 -> config1
            let toml1 = config.serialize()
            let config1 = try OmniConfig.parseThrowing(toml: toml1)

            #expect(config1.borders == config.borders, "Mismatch on borders iteration \(iteration)")
            #expect(config1.dwindle == config.dwindle, "Mismatch on dwindle iteration \(iteration)")
            #expect(config1.rules == config.rules, "Mismatch on rules iteration \(iteration)")
            #expect(config1.hotkeys == config.hotkeys, "Mismatch on hotkeys iteration \(iteration)")

            // Round trip 2: config1 -> toml2 -> config2
            let toml2 = config1.serialize()
            #expect(toml1 == toml2, "Serialization divergence on iteration \(iteration)")

            let config2 = try OmniConfig.parseThrowing(toml: toml2)
            #expect(config1 == config2, "Second round-trip divergence on iteration \(iteration)")
        }
    }

    // MARK: - 9. Corrupt Grammar & Property-Based Fuzzing

    @Test("Adversarial: Fuzzing parser with 500 mutated, corrupted, and randomized inputs")
    func testCorruptGrammarFuzzing500Inputs() {
        let seeds: [String] = [
            OmniConfig.default.serialize(),
            "[borders]\nwidth = 2.0\n",
            "[[hotkeys]]\nbinding = \"Option+h\"\n",
            "key = \"value\"\n",
            "arr = [1, 2, 3]\n",
            "tbl = { a = 1 }\n"
        ]

        var rng = UInt64(0xDEADBEEFCAFE)
        func nextRandom() -> UInt64 {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return rng
        }

        for i in 1...500 {
            let seed = seeds[Int(nextRandom() % UInt64(seeds.count))]
            var chars = Array(seed)

            let mutationType = nextRandom() % 6
            switch mutationType {
            case 0:
                if !chars.isEmpty {
                    let cut = Int(nextRandom() % UInt64(chars.count))
                    chars = Array(chars.prefix(cut))
                }
            case 1:
                let delimiters: [Character] = ["[", "]", "{", "}", "=", "\"", "'", "#", "\\", "\0", "\n", "\r"]
                let insertChar = delimiters[Int(nextRandom() % UInt64(delimiters.count))]
                let pos = chars.isEmpty ? 0 : Int(nextRandom() % UInt64(chars.count))
                chars.insert(insertChar, at: pos)
            case 2:
                if !chars.isEmpty {
                    let pos = Int(nextRandom() % UInt64(chars.count))
                    let randAscii = Character(UnicodeScalar(UInt8(nextRandom() % 128)))
                    chars[pos] = randAscii
                }
            case 3:
                chars.append(contentsOf: Array(repeating: "[", count: 10))
            case 4:
                chars.append(contentsOf: Array(repeating: "\"", count: 7))
            default:
                let scalarVal = UInt32(nextRandom() % 0x10FFFF)
                if let scalar = UnicodeScalar(scalarVal) {
                    chars.append(Character(scalar))
                }
            }

            let mutatedString = String(chars)

            // Invariant 1: Non-throwing parser MUST NEVER crash
            let safeResult = OmniConfig.parse(toml: mutatedString)
            #expect(safeResult.borders.width >= 0)

            // Invariant 2: Throwing parser either succeeds or throws TOMLError, never fatalError
            do {
                _ = try TOMLParser(source: mutatedString).parse()
            } catch is TOMLError {
                // Expected structured error
            } catch {
                Issue.record("Unexpected non-TOMLError thrown on iteration \(i): \(error)")
            }
        }
    }

    // MARK: - 10. Empirical Challenger Bug Oracles (Confirmed Failure Modes)

    @Test("Challenger Oracle 1: Lexer correctly parses hexadecimal integers with alpha digits c, d, A, F")
    func testHexAlphaDigitsLexerBugOracle() throws {
        let input = """
        hex1 = 0xDEAD_BEEF
        hex2 = 0xCAFE
        hex3 = 0x1A2B
        hex4 = 0xFF
        """
        let parsed = try TOMLParser(source: input).parse()
        #expect(parsed["hex1"]?.int64Value == Int64(0xDEAD_BEEF))
        #expect(parsed["hex2"]?.int64Value == 0xCAFE)
        #expect(parsed["hex3"]?.int64Value == 0x1A2B)
        #expect(parsed["hex4"]?.int64Value == 0xFF)
    }

    @Test("Challenger Oracle 2: Lexer and parser correctly parse nested inline arrays without whitespace [[1, 2]]")
    func testNestedInlineArraysWithoutWhitespaceBugOracle() throws {
        let input = """
        matrix = [[1, 2], [3, 4]]
        nested = [[123]]
        """
        let parsed = try TOMLParser(source: input).parse()
        guard let matrix = parsed["matrix"]?.arrayValue,
              let nested = parsed["nested"]?.arrayValue else {
            Issue.record("Failed to extract array values")
            return
        }
        #expect(matrix.count == 2)
        #expect(matrix[0].arrayValue?.compactMap { $0.intValue } == [1, 2])
        #expect(matrix[1].arrayValue?.compactMap { $0.intValue } == [3, 4])
        #expect(nested.count == 1)
        #expect(nested[0].arrayValue?.compactMap { $0.intValue } == [123])
    }

    @Test("Challenger Oracle 3: Float underscore validation strictly rejects underscores adjacent to decimal/exponent")
    func testUnderscoreAdjacentToDotViolationOracle() {
        let invalidInputs = [
            "val = 1._0",
            "val = 1_.0",
            "val = 1e_2",
            "val = 1_e2",
            "val = 0x_DEAD",
            "val = 0xDEAD_"
        ]
        for input in invalidInputs {
            #expect(throws: TOMLError.self, "Expected \(input) to throw TOMLError") {
                _ = try TOMLParser(source: input).parse()
            }
        }
    }

    @Test("Challenger Oracle 4: Serializer correctly escapes backslashes in regex strings for round-trip parsing")
    func testSerializerUnescapedBackslashesInRegexBugOracle() throws {
        var cfg = OmniConfig()
        let regex = "^com\\.apple\\..*"
        cfg.rules.rules = [WindowRuleConfig(titleRegex: regex)]
        let serialized = cfg.serialize()

        // Verifies that serializer properly escapes backslashes
        #expect(serialized.contains("title_regex = \"^com\\\\.apple\\\\..*\""))

        let reloaded = try OmniConfig.parseThrowing(toml: serialized)
        #expect(reloaded.rules.rules.first?.titleRegex == regex)
    }

    @Test("Challenger Oracle 5: Unsigned inf and nan are correctly parsed as float constants")
    func testUnsignedInfAndNanBugOracle() throws {
        let infInput = "val = inf"
        let parsedInf = try TOMLParser(source: infInput).parse()
        #expect(parsedInf["val"]?.doubleValue == Double.infinity)

        let nanInput = "val = nan"
        let parsedNan = try TOMLParser(source: nanInput).parse()
        guard let d = parsedNan["val"]?.doubleValue else {
            Issue.record("Expected double value for nan")
            return
        }
        #expect(d.isNaN)
    }

    // MARK: - 11. Milestone M3 R2 Challenger 1 Empirical Bug Oracles & Adversarial Tests

    @Test("Challenger Oracle 6: Hex integers with valid digit separators adjacent to B, b, E, e parse correctly (0xCAFE_BABE, 0x1E_2F)")
    func testHexDigitsAdjacentToUnderscoreBugOracle() throws {
        let input = """
        hex_cafebabe = 0xCAFE_BABE
        hex_1e_2f = 0x1E_2F
        hex_ab_cd = 0xAB_CD
        hex_1b_2c = 0x1B_2C
        hex_01_e2 = 0x01_E2
        hex_lower_e = 0x01_e2
        hex_lower_b = 0x01_b2
        hex_upper_x = 0XCAFE_BABE
        """
        let parsed = try TOMLParser(source: input).parse()
        #expect(parsed["hex_cafebabe"]?.int64Value == 0xCAFE_BABE)
        #expect(parsed["hex_1e_2f"]?.int64Value == 0x1E_2F)
        #expect(parsed["hex_ab_cd"]?.int64Value == 0xAB_CD)
        #expect(parsed["hex_1b_2c"]?.int64Value == 0x1B_2C)
        #expect(parsed["hex_01_e2"]?.int64Value == 0x01_E2)
        #expect(parsed["hex_lower_e"]?.int64Value == 0x01_E2)
        #expect(parsed["hex_lower_b"]?.int64Value == 0x01_B2)
        #expect(parsed["hex_upper_x"]?.int64Value == 0xCAFE_BABE)
    }

    @Test("Challenger Oracle 7: TOMLLexer does not swallow invalidNumber errors with try? into ghost bareKey tokens")
    func testLexerTokenizeDoesNotSwallowInvalidNumberBugOracle() {
        let invalidCases = [
            ("num = 1.2.3", "1.2.3"),
            ("num = 1._0", "1._0"),
            ("num = 0x_DEAD", "0x_DEAD"),
            ("num = 1e_2", "1e_2")
        ]
        for (input, expectedRaw) in invalidCases {
            do {
                _ = try TOMLParser(source: input).parse()
                Issue.record("Expected \(input) to fail parsing")
            } catch let error as TOMLError {
                switch error {
                case .invalidNumber(let raw, _):
                    #expect(raw == expectedRaw)
                case .unexpectedToken(let tok, _, _):
                    Issue.record("Bug: TOMLLexer swallowed invalidNumber via try? and produced ghost token '\(tok)' for \(input)")
                default:
                    Issue.record("Expected invalidNumber error for \(input), got: \(error)")
                }
            } catch {
                Issue.record("Unexpected error type for \(input): \(error)")
            }
        }
    }



    @Test("Adversarial: Deeply nested inline arrays without whitespace up to 20 levels")
    func testDeeplyNestedInlineArraysWithoutWhitespaceAdversarial() throws {
        // 4 levels without whitespace: [[[[1]]]]
        let fourLevel = "arr = [[[[1]]]]"
        let p4 = try TOMLParser(source: fourLevel).parse()
        guard let a4 = p4["arr"]?.arrayValue?[0].arrayValue?[0].arrayValue?[0].arrayValue?[0].intValue else {
            Issue.record("Failed to extract 4-level nested array element")
            return
        }
        #expect(a4 == 1)

        // 10 levels: [[[[[[[[[[42]]]]]]]]]]
        var tenLevel = "val = "
        for _ in 0..<10 { tenLevel.append("[") }
        tenLevel.append("42")
        for _ in 0..<10 { tenLevel.append("]") }
        let p10 = try TOMLParser(source: tenLevel).parse()
        var cur10 = p10["val"]
        for _ in 0..<10 {
            cur10 = cur10?.arrayValue?.first
        }
        #expect(cur10?.intValue == 42)

        // 20 levels: [[[[[[[[[[[[[[[[[[[[99]]]]]]]]]]]]]]]]]]]]
        var twentyLevel = "val = "
        for _ in 0..<20 { twentyLevel.append("[") }
        twentyLevel.append("99")
        for _ in 0..<20 { twentyLevel.append("]") }
        let p20 = try TOMLParser(source: twentyLevel).parse()
        var cur20 = p20["val"]
        for _ in 0..<20 {
            cur20 = cur20?.arrayValue?.first
        }
        #expect(cur20?.intValue == 99)

        // Complex multi-element nested array without whitespace
        let matrix2x2x2 = "matrix = [[[[1],[2]],[[3],[4]]]]"
        let pMatrix = try TOMLParser(source: matrix2x2x2).parse()
        #expect(pMatrix["matrix"]?.arrayValue?.count == 1)

        // Empty nested arrays without whitespace
        let emptyNested = "empty = [[[]],[]]"
        let pEmpty = try TOMLParser(source: emptyNested).parse()
        #expect(pEmpty["empty"]?.arrayValue?.count == 2)

        // Unbalanced bracket rejections
        let unbalanced = [
            "a = [[[[1]]]",
            "a = [[[1]]]]",
            "a = [[[[[1]]]]",
            "a = [[1, 2], [3, 4]]]"
        ]
        for unb in unbalanced {
            #expect(throws: TOMLError.self, "Expected \(unb) to throw TOMLError") {
                _ = try TOMLParser(source: unb).parse()
            }
        }
    }

    @Test("Adversarial: Multiline regex strings and complex escape sequences")
    func testMultilineRegexAndComplexEscapesAdversarial() throws {
        let input = #"""
        regex_basic = "^[a-zA-Z0-9_.+-]+@[a-zA-Z0-9-]+\\.[a-zA-Z0-9-.]+$"
        regex_multiline = """
        ^[a-zA-Z0-9_.-]+
        \\@[a-zA-Z0-9-]+
        \\.[a-z]{2,4}$
        """
        escapes = "\b\f\n\r\t\"\\\u0041\U0001F600"
        line_cont = """
        The quick brown \
        fox jumps over \
        the lazy dog."""
        literal_multiline = '''
        ^\d{3}-\d{2}-\d{4}$
        '''
        """#

        let parsed = try TOMLParser(source: input).parse()
        #expect(parsed["regex_basic"]?.stringValue?.contains("\\.") == true)
        #expect(parsed["regex_multiline"]?.stringValue?.contains("\\@") == true)
        #expect(parsed["escapes"]?.stringValue?.contains("A") == true)
        #expect(parsed["escapes"]?.stringValue?.contains("😀") == true)
        #expect(parsed["line_cont"]?.stringValue == "The quick brown fox jumps over the lazy dog.")
        #expect(parsed["literal_multiline"]?.stringValue?.contains("^\\d{3}") == true)

        // Serializer round-trip stress with adversarial regexes
        var config = OmniConfig()
        let complexRegexes = [
            "^com\\.apple\\.terminal\\.[0-9]+$",
            "^/System/Applications/.*\\.app$",
            "Window \"Special\" Title with \\ Backslash and \t Tab and \n Newline"
        ]
        config.rules.rules = complexRegexes.map { WindowRuleConfig(titleRegex: $0) }
        let serialized = config.serialize()

        let reloaded = try OmniConfig.parseThrowing(toml: serialized)
        #expect(reloaded.rules.rules.count == complexRegexes.count)
        for i in 0..<complexRegexes.count {
            #expect(reloaded.rules.rules[i].titleRegex == complexRegexes[i])
        }
    }

    @Test("Adversarial: Special floats (inf/nan), keys, and scientific notation")
    func testSpecialFloatsAndScientificNotationAdversarial() throws {
        let toml = """
        inf_bare = inf
        inf_pos = +inf
        inf_neg = -inf
        nan_bare = nan
        nan_pos = +nan
        nan_neg = -nan
        float_arr = [inf, -inf, nan, +nan, 1.0e-5, -2.5E+3]
        inline_tbl = { pos = inf, neg = -inf, n = nan }

        [inf]
        val = inf

        [nan]
        val = nan
        """

        let root = try TOMLParser(source: toml).parse()
        #expect(root["inf_bare"]?.doubleValue == Double.infinity)
        #expect(root["inf_pos"]?.doubleValue == Double.infinity)
        #expect(root["inf_neg"]?.doubleValue == -Double.infinity)
        #expect(root["nan_bare"]?.doubleValue?.isNaN == true)
        #expect(root["nan_pos"]?.doubleValue?.isNaN == true)
        #expect(root["nan_neg"]?.doubleValue?.isNaN == true)

        guard let arr = root["float_arr"]?.arrayValue else {
            Issue.record("Expected float_arr")
            return
        }
        #expect(arr[0].doubleValue == Double.infinity)
        #expect(arr[1].doubleValue == -Double.infinity)
        #expect(arr[2].doubleValue?.isNaN == true)
        #expect(arr[3].doubleValue?.isNaN == true)
        #expect(arr[4].doubleValue == 1.0e-5)
        #expect(arr[5].doubleValue == -2500.0)

        guard let tbl = root["inline_tbl"]?.tableValue else {
            Issue.record("Expected inline_tbl")
            return
        }
        #expect(tbl["pos"]?.doubleValue == Double.infinity)
        #expect(tbl["neg"]?.doubleValue == -Double.infinity)
        #expect(tbl["n"]?.doubleValue?.isNaN == true)

        #expect(root["inf"]?.tableValue?["val"]?.doubleValue == Double.infinity)
        #expect(root["nan"]?.tableValue?["val"]?.doubleValue?.isNaN == true)

        // Invalid float case sensitivity in value position
        let invalidFloats = [
            "v = INF",
            "v = NAN",
            "v = Inf",
            "v = NaN",
            "v = 1._0",
            "v = 1_.0",
            "v = 1e_2",
            "v = 1_e2",
            "v = 1E_2",
            "v = 1_E2",
            "v = _1.0",
            "v = 1.0_",
            "v = 1.0e_1",
            "v = 1.0e1_"
        ]
        for inv in invalidFloats {
            #expect(throws: TOMLError.self, "Expected \(inv) to throw TOMLError") {
                _ = try TOMLParser(source: inv).parse()
            }
        }
    }

    @Test("Adversarial: Fuzzing TOML parser with 200 combinations of extreme hex, arrays, regex, and floats")
    func testFuzzingTOMLParserExtremeCombinations() {
        let baseTemplates = [
            "hex = 0xDEAD_BEEF\n",
            "hex2 = 0xCAFE_BABE\n",
            "arr = [[[[1]]]]\n",
            "matrix = [[1, 2], [3, 4]]\n",
            "flt = inf\n",
            "flt2 = -inf\n",
            "flt3 = nan\n",
            "regex = \"^com\\\\.apple\\\\..*\"\n"
        ]

        for seed in 0..<200 {
            var input = ""
            for (idx, tmpl) in baseTemplates.enumerated() {
                if (seed & (1 << (idx % 8))) != 0 {
                    input += tmpl
                }
            }
            if input.isEmpty { input = "val = 1\n" }

            // Mutate randomly
            if seed % 3 == 0 {
                input = input.replacingOccurrences(of: "DEAD", with: "BEEF")
            } else if seed % 3 == 1 {
                input = input.replacingOccurrences(of: "]]]]", with: "]]")
            }

            do {
                _ = try TOMLParser(source: input).parse()
            } catch is TOMLError {
                // Expected structured error
            } catch {
                Issue.record("Unexpected error on seed \(seed): \(error)")
            }
        }
    }
}

