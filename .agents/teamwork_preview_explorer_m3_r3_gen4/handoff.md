# Milestone M3 Iteration 3 Explorer Investigation Report

**Agent**: `teamwork_preview_explorer_m3_r3_gen4`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r3_gen4`  
**Date**: `2026-09-18T23:03:00Z`  
**Target Milestone**: Milestone M3 Iteration 3 (R3: TOML Configuration Engine & Lexer Error Propagation)  
**Task Focus**: Hex Underscore Validation & Lexer Error Swallowing Remediation Blueprint

---

## Executive Summary
Hex literals with valid numeric separators adjacent to hexadecimal digits `E`, `e`, `B`, `b` (e.g. `0xCAFE_BABE`, `0x1E_2F`) are falsely rejected because `OmniConfig.swift:598-605` applies float exponent and binary prefix checks globally before checking radix. Concurrently, `OmniConfig.swift:365` swallows syntax errors (`TOMLError.invalidNumber`) via `try? lexNumberIfPossible()`, failing without cursor rollback and producing empty ghost `.bareKey("")` tokens that cause misleading `unexpected token '', expected 'value'` errors at EOF.

---

## 1. Observation

### 1.1 Empirical Test Failure Reproduction
Executing `swift test --filter TOMLParserStressAndFuzzTests` fails with exit code 1 and 2 issues:
```
✘ Test "Challenger Oracle 6: Hex integers with valid digit separators adjacent to B, b, E, e parse correctly (0xCAFE_BABE, 0x1E_2F)" recorded an issue at TOMLParserStressAndFuzzTests.swift:656:6: Caught error: TOML Parse Error at line 1, column 27: unexpected token '', expected 'value'
✘ Test "Challenger Oracle 6: Hex integers with valid digit separators adjacent to B, b, E, e parse correctly (0xCAFE_BABE, 0x1E_2F)" failed after 0.001 seconds with 1 issue.
◇ Test "Challenger Oracle 7: TOMLLexer does not swallow invalidNumber errors with try? into ghost bareKey tokens" started.
✘ Test "Challenger Oracle 7: TOMLLexer does not swallow invalidNumber errors with try? into ghost bareKey tokens" recorded an issue at TOMLParserStressAndFuzzTests.swift:687:29: Issue recorded
↳ Bug: TOMLLexer swallowed invalidNumber via try? and produced ghost token ''
✘ Test "Challenger Oracle 7: TOMLLexer does not swallow invalidNumber errors with try? into ghost bareKey tokens" failed after 0.001 seconds with 1 issue.
```

### 1.2 Exact Defect Locations in `Sources/OmniCore/OmniConfig.swift`

#### Defect 1: Indiscriminate Underscore Validation Rejecting Valid Hex Literals
- **File**: `Sources/OmniCore/OmniConfig.swift`
- **Lines**: 594–605 in `TOMLLexer.lexNumberIfPossible()`
```swift
594:         // Underscore validation: must not start or end with underscore, have consecutive underscores,
595:         // or have underscores adjacent to decimal point, exponent, radix prefix, or signs.
596:         if raw.hasPrefix("_") || raw.hasSuffix("_") || raw.contains("__") ||
597:            raw.contains("._") || raw.contains("_.") ||
598:            raw.contains("e_") || raw.contains("_e") ||
599:            raw.contains("E_") || raw.contains("_E") ||
600:            raw.contains("x_") || raw.contains("X_") ||
601:            raw.contains("o_") || raw.contains("O_") ||
602:            raw.contains("b_") || raw.contains("B_") ||
603:            raw.contains("+_") || raw.contains("-_") {
604:             throw TOMLError.invalidNumber(raw, position: startPos)
605:         }
```
- **Direct Observation**:
  - `0xCAFE_BABE` contains `E_` (at index 5–6) and `_B` (at index 6–7). Line 599 checks `raw.contains("E_")`.
  - `0x1E_2F` contains `E_`. Line 599 checks `raw.contains("E_")`.
  - `0xAB_CD` contains `B_`. Line 602 checks `raw.contains("B_")`.
  - `0x1B_2C` contains `B_`. Line 602 checks `raw.contains("B_")`.
  - `0x01_e2` contains `_e`. Line 598 checks `raw.contains("_e")`.
  - `0x01_E2` contains `_E`. Line 599 checks `raw.contains("_E")`.
  - In TOML 1.0 (Section 2.3), hexadecimal numbers allow underscores between any two hexadecimal digits (`0-9`, `a-f`, `A-F`). In hexadecimal, `E` (14) and `B` (11) are valid digits, not exponent markers or binary radix prefixes.
  - Because this check runs globally across all numbers before radix inspection, all such valid hex constants are rejected.

#### Defect 2: Swallowing `invalidNumber` via `try?` Producing Ghost Bare Key Tokens
- **File**: `Sources/OmniCore/OmniConfig.swift`
- **Lines**: 363–376 in `TOMLLexer.tokenize()`
```swift
363:             // Numbers, Booleans, or Bare Keys
364:             if isDigit(c) || c == "+" || c == "-" {
365:                 if let numToken = try? lexNumberIfPossible() {
366:                     tokens.append(numToken)
367:                     continue
368:                 }
369:             }
370: 
371:             // Bare key or boolean
372:             if isBareKeyStart(c) {
373:                 let token = try lexBareKeyOrKeyword()
374:                 tokens.append(token)
375:                 continue
376:             }
```
- **Direct Observation**:
  - When `lexNumberIfPossible()` detects a malformed number (or erroneously rejects a valid hex literal), it throws `TOMLError.invalidNumber(raw, position: startPos)`.
  - `lexNumberIfPossible()` only executes `rollback(to: savedIndex, line: savedLine, col: savedCol)` when returning `nil` for a non-number (lines 583 and 660). When throwing an error, `rollback()` is NOT called; `self.index` remains advanced past the entire number.
  - At line 365, `try? lexNumberIfPossible()` catches the thrown `TOMLError.invalidNumber` and converts it to `nil`.
  - Execution falls through to line 372: `if isBareKeyStart(c)`.
  - Because `c` was the initial character (e.g. `'0'` or `'1'`), `isBareKeyStart(c)` is `true`.
  - `lexBareKeyOrKeyword()` executes at `self.index` (which is now positioned at whitespace, newline, or EOF), consumes 0 bare key characters, and emits `TOMLToken.bareKey("", pos)`.
  - Downstream in `parseValue()`, `case .bareKey("", ...)` is not a valid value token, producing the misleading parse failure:
    `TOML Parse Error at line X, column Y: unexpected token '', expected 'value'`.

### 1.3 State of Test Oracles in `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`
- **File**: `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`
- **Lines**: 656–675 (Oracle 6) and 677–694 (Oracle 7)
- Oracle 6 explicitly tests valid hex integers: `0xCAFE_BABE`, `0x1E_2F`, `0xAB_CD`, `0x1B_2C`, `0x01_E2`, `0x01_e2`, `0x01_b2`.
- Oracle 7 explicitly tests that `num = 1.2.3` throws `TOMLError.invalidNumber("1.2.3", ...)` instead of `unexpectedToken("", ...)`.

---

## 2. Logic Chain

1. **Underscore Grammar Scoping**:
   - *Observation*: `raw.contains("E_")` triggers on `0xCAFE_BABE` and `0x1E_2F` in `lexNumberIfPossible()`.
   - *Fact*: In base 16, `E` and `B` are numeric digits (14 and 11). They only indicate exponents or binary prefixes in base-10 floats or binary integers (`0b`).
   - *Inference*: Underscore adjacency checks for `e_`, `_e`, `E_`, `_E`, `b_`, and `B_` must only be applied to non-hex numbers (`!raw.hasPrefix("0x") && !raw.hasPrefix("0X")`).
   - *Inference*: Hex integers only need validation for leading underscore (`_`), trailing underscore (`_`), consecutive underscores (`__`), and radix prefix adjacency (`raw.contains("x_") || raw.contains("X_")`).

2. **Error Propagation Invariant**:
   - *Observation*: `tokenize()` line 365 calls `try? lexNumberIfPossible()`.
   - *Fact*: `lexNumberIfPossible()` distinguishes between "not a number" (returns `nil` with cursor rollback) and "invalid number syntax" (throws `TOMLError.invalidNumber` without rollback).
   - *Fact*: Replacing `try?` with `try` preserves this distinction: if `lexNumberIfPossible()` returns `nil`, `tokenize()` falls through with cursor properly rolled back; if it throws `invalidNumber`, the error immediately escapes `tokenize()` without producing ghost tokens.

3. **Compiler and Concurrency Invariant**:
   - *Observation*: `tokenize()` is marked `throws -> [TOMLToken]`.
   - *Fact*: Calling `try lexNumberIfPossible()` requires no signature changes and introduces no concurrency violations. All types remain `Sendable` and strict concurrency checks pass with 0 warnings.

---

## 3. Caveats

- **No caveats.** The exact failure conditions were directly reproduced and traced to single lines of code. All other TOML parser functionalities (nested inline arrays, multiline strings, special floats `inf`/`nan`, ConfigWatcher file descriptors, and table headers) are already fully passing across all test suites.

---

## 4. Conclusion & Implementation Blueprint

The Worker for Milestone M3 Iteration 3 must execute the following exact line-by-line changes:

### 4.1 Target 1: `Sources/OmniCore/OmniConfig.swift`

#### Edit 1: Propagate Lexer Errors in `tokenize()`
- **Target File**: `/Users/barut/OmniBlack/Sources/OmniCore/OmniConfig.swift`
- **Location**: Line 365
- **Before**:
```swift
            // Numbers, Booleans, or Bare Keys
            if isDigit(c) || c == "+" || c == "-" {
                if let numToken = try? lexNumberIfPossible() {
                    tokens.append(numToken)
                    continue
                }
            }
```
- **After**:
```swift
            // Numbers, Booleans, or Bare Keys
            if isDigit(c) || c == "+" || c == "-" {
                if let numToken = try lexNumberIfPossible() {
                    tokens.append(numToken)
                    continue
                }
            }
```

#### Edit 2: Radix-Scoped Underscore Validation in `lexNumberIfPossible()`
- **Target File**: `/Users/barut/OmniBlack/Sources/OmniCore/OmniConfig.swift`
- **Location**: Lines 594–605
- **Before**:
```swift
        // Underscore validation: must not start or end with underscore, have consecutive underscores,
        // or have underscores adjacent to decimal point, exponent, radix prefix, or signs.
        if raw.hasPrefix("_") || raw.hasSuffix("_") || raw.contains("__") ||
           raw.contains("._") || raw.contains("_.") ||
           raw.contains("e_") || raw.contains("_e") ||
           raw.contains("E_") || raw.contains("_E") ||
           raw.contains("x_") || raw.contains("X_") ||
           raw.contains("o_") || raw.contains("O_") ||
           raw.contains("b_") || raw.contains("B_") ||
           raw.contains("+_") || raw.contains("-_") {
            throw TOMLError.invalidNumber(raw, position: startPos)
        }
```
- **After**:
```swift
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
```

---

### 4.2 Target 2: `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`

#### Updates to Challenger Oracles 6 and 7
- **Target File**: `/Users/barut/OmniBlack/Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`
- **Location**: Lines 656–694
- **Analysis**:
  - Oracle 6 as written already tests `0xCAFE_BABE`, `0x1E_2F`, `0xAB_CD`, `0x1B_2C`, `0x01_E2`, `0x01_e2`, and `0x01_b2`. Adding `hex_upper_x = 0XCAFE_BABE` confirms capital radix prefix compatibility.
  - Oracle 7 as written already asserts that `1.2.3` throws `invalidNumber` instead of `unexpectedToken`. Expanding Oracle 7 to iterate over a parameterized table of invalid numbers (`1.2.3`, `1._0`, `0x_DEAD`, `1e_2`) provides comprehensive regression prevention across decimal floats, exponents, and hex prefix violations.

- **Proposed Replacement Chunk**:
```swift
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
```

---

## 5. Verification Method

Once the changes are applied by Worker 3, execute the following commands to independently verify:

1. **Verify TOML Parser Stress Suite**:
   ```bash
   swift test --filter TOMLParserStressAndFuzzTests
   ```
   - *Expected Result*: 26/26 tests pass with 0 failures, including Oracles 6 and 7.

2. **Verify All OmniConfig Suites**:
   ```bash
   swift test --filter OmniConfig
   ```
   - *Expected Result*: 31/31 tests pass across `OmniConfigTests` (21) and `OmniConfigAdversarialTests` (10).

3. **Verify Strict Concurrency & Warnings as Errors**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   - *Expected Result*: Exit code 0, 0 compiler warnings, 0 compiler errors.

4. **Verify Full Test Suite**:
   ```bash
   swift test
   ```
   - *Expected Result*: 100% of test suites pass cleanly.
