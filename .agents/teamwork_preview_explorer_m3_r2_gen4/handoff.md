# Milestone M3 (R3) Iteration 2 Investigation & Remediation Blueprint Report

**Agent**: `teamwork_preview_explorer_m3_r2_gen4`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_r2_gen4`  
**Date**: `2026-09-19T02:47:00Z`  
**Target Milestone**: Milestone M3 (R3 - Declarative TOML Configuration Engine & Live Hot-Reloading)  
**Status**: Investigation Complete — Ready for Worker Remediation  

---

## 1. Observation

Direct investigation of the failure evidence reports, compiler output, test executions, and source files revealed the following exact issues across four files:

### 1.1 Critical File Descriptor Double-Close & Recycled Descriptor Destruction in `ConfigWatcher.swift`
- **File**: `Sources/OmniCore/ConfigWatcher.swift`
- **Lines Observed**: 122–130, 161–170, 175–185, 187–196, 220–225
- **Direct Code Observations**:
  1. In `startDirectoryWatcherLocked()` (lines 122–130) and `startFileWatcherLocked()` (lines 161–170):
     ```swift
     src.setCancelHandler { [weak self, fd] in
         close(fd)
         guard let self = self else { return }
         self.lock.lock()
         if self.fileDescriptor == fd {
             self.fileDescriptor = -1
         }
         self.lock.unlock()
     }
     ```
  2. In `stopFileWatcherLocked()` (lines 175–185) and `stopDirectoryWatcherLocked()` (lines 187–196):
     ```swift
     private func stopFileWatcherLocked() {
         if let src = fileSource {
             src.cancel()
             self.fileSource = nil
         }
         if fileDescriptor >= 0 {
             close(fileDescriptor)
             fileDescriptor = -1
         }
         fileInode = 0
     }
     ```
  3. In `handleFileSystemEvent(fromFile:)` (lines 220–225):
     ```swift
     self.debounceWorkItem?.cancel()
     let item = DispatchWorkItem { [weak self] in
         guard let self = self else { return }
         self.executeDebouncedReload()
     }
     self.debounceWorkItem = item
     self.queue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
     ```
- **Empirical Failure Result (`swift test --filter ConfigWatcherAdversarialStressTests`)**:
  ```
  ✘ Test "Adversarial Invariant: Watcher cancel handler does NOT close recycled file descriptor" recorded an issue at ConfigWatcherAdversarialStressTests.swift:327:17: Expectation failed: flags != -1
  ↳ CRITICAL: ConfigWatcher double-closed and destroyed recycled descriptor 3! errno: 9
  ↳ flags != -1 → false
  ↳   flags → -1
  ```
- **Concurrency Defect**:
  `debounceWorkItem` is accessed and mutated in `handleFileSystemEvent` on background `queue` without acquiring `self.lock`, while `stop()` accesses and cancels `debounceWorkItem` under `self.lock` from caller threads.

---

### 1.2 Five Lexer / Parser / Serializer Edge Cases in `OmniConfig.swift`
- **File**: `Sources/OmniCore/OmniConfig.swift`
- **Lines Observed**: 340–361, 375–388, 599–636, 668–672, 680–696, 751–759, 813–840, 862–879, 1464–1534
- **Direct Code Observations**:
  1. **Hexadecimal Charset Omission (lines 668–672)**:
     ```swift
     private func isNumberPart(_ c: Character) -> Bool {
         isDigit(c) || c == "." || c == "_" || c == "e" || c == "E" || c == "+" || c == "-" ||
         c == "x" || c == "X" || c == "o" || c == "O" || c == "b" || c == "B" ||
         c == "i" || c == "n" || c == "f" || c == "a" // inf, nan
     }
     ```
     Omitted characters: `c`, `C`, `d`, `D`, `A`, `F`. Input `0xDEAD_BEEF` truncates at `D`, causing `unexpected token 'DEAD_BEEF', expected 'value'`.
  2. **Unconditional `[[` Tokenization Breaking Nested Inline Arrays (lines 340–361)**:
     `[[` and `]]` are unconditionally converted into `.doubleLeftBracket` and `.doubleRightBracket` in all contexts. When parsing `matrix = [[1, 2], [3, 4]]` or `nested = [[123]]`, `parseValue()` expects `.leftBracket` and throws `unexpected token '[['`.
  3. **Unescaped String Serialization Corrupting Regex Patterns (lines 1464–1534)**:
     `serialize()` interpolates string properties directly into double quotes (`title_regex = "\(reg)"`, `color = "\(borders.color)"`). Serializing a window rule with `titleRegex = "^com\\.apple\\..*"` produces `title_regex = "^com\.apple\..*"`. Re-parsing this string causes `TOMLLexer` to fail with `invalid escape sequence '\.'`.
  4. **Lenient Underscore Validation Adjacent to Decimal Points (lines 632–635)**:
     ```swift
     if raw.hasPrefix("_") || raw.hasSuffix("_") || raw.contains("__") {
         throw TOMLError.invalidNumber(raw, position: startPos)
     }
     ```
     Fails to reject underscores adjacent to decimal points (`1._0`, `1_.0`) or exponents (`1e_2`, `1_e2`), which violates the TOML 1.0 specification.
  5. **Unsigned `inf` and `nan` Rejected as Bare Keys (lines 376–388, 680–696)**:
     `tokenize()` only invokes `lexNumberIfPossible()` if the character is a digit, `+`, or `-`. Unsigned `inf` and `nan` fall through to `lexBareKeyOrKeyword()`, which emits `.bareKey("inf")` and `.bareKey("nan")`, rejected by `parseValue()` as unexpected tokens.

---

### 1.3 Compiler Warning in `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift`
- **File**: `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift`
- **Lines Observed**: Line 303:
  ```swift
  let initial = OmniConfig.default
  try initial.serialize().write(to: configURL, atomically: false, encoding: .utf8)
  ```
- **Command Output (`swift build --build-tests -Xswiftc -warnings-as-errors`)**:
  Exits with code 0 (`Build complete!`). Line 303 uses `let initial` and no other unmutated variable warnings remain in the test target.

---

### 1.4 Monotonic Rule Accumulation in `Sources/omniblackd/main.swift`
- **File**: `Sources/omniblackd/main.swift`
- **Lines Observed**: 758–761:
  ```swift
  wm.engine.settings = reloaded.dwindle.toDwindleSettings()
  wm.filterMatrix.floatingBundleIDs.formUnion(reloaded.rules.float)
  wm.filterMatrix.blacklistedOwnerNames.formUnion(reloaded.rules.ignore)
  wm.refreshDisplayGeometries()
  ```
- Using `.formUnion(...)` prevents rule removal upon hot-reload: deleted bundle IDs or ignored owner names remain permanently active in the daemon until restarted.

---

## 2. Logic Chain

1. **File Descriptor Lifecycle in GCD**:
   - According to Apple's Grand Central Dispatch specification for `DispatchSourceFileSystemObject`:
     *"The file descriptor associated with a file system source must not be closed until the cancellation handler has executed... Therefore, always close the file descriptor inside the source's cancellation handler, and do not close it when cancelling the source."*
   - When `stopFileWatcherLocked()` called `close(fileDescriptor)` synchronously, the Darwin kernel immediately freed that descriptor integer. When another thread opened `/dev/null` or wrote a file, Darwin assigned the freed lowest integer (e.g. `3`).
   - Subsequently, GCD executed the asynchronous cancel handler and ran `close(3)` on the recycled descriptor owned by the other thread, triggering POSIX Error 9 `EBADF`.
   - Furthermore, mutating `self.fileDescriptor = -1` inside the cancel handler raced against atomic save re-arms: `executeDebouncedReload()` called `stopFileWatcherLocked()` followed by `startFileWatcherLocked()`, opening a new descriptor `3`. The old cancel handler then ran, closing `3` and resetting `self.fileDescriptor = -1`, leaving the active watcher dead.
   - **Remediation Logic**:
     1. Delegate `close(fd)` exclusively to the cancel handler (`src.setCancelHandler { [fd] in close(fd) }`).
     2. In `stop...WatcherLocked()`, if `src != nil`, call `src.cancel()` and set `self.fileSource = nil` / `fileDescriptor = -1` without closing synchronously.
     3. Remove all references to `self` and descriptor mutation from the cancel handler.

2. **Inline Arrays vs Table Arrays**:
   - In TOML 1.0, table arrays `[[path]]` only appear at the statement level (start of a line), while inline arrays `[1, 2]` or nested inline arrays `[[1, 2], [3, 4]]` appear in expression values.
   - By tokenizing every `[` as `.leftBracket` and `]` as `.rightBracket`, `parseValue()` parses arbitrarily nested inline arrays recursively without error.
   - At the statement level in `parseRoot()`, two consecutive `.leftBracket` tokens denote an array of tables (`[[path]]`), perfectly disambiguating table headers from expressions.

3. **String Serialization Escaping**:
   - In TOML 1.0, basic strings enclosed in `"` require `\` and `"` to be escaped as `\\` and `\"`. Control characters (`\n`, `\r`, `\t`) must also be escaped.
   - Without escaping, regex patterns like `^com\.apple\..*` produce illegal escape sequences `\.` in TOML, failing config reload.

4. **Numeric Grammar Compliance**:
   - Underscores in numbers must only separate digits. Checking for `._`, `_.`, `e_`, `_e`, `E_`, `_E`, `x_`, `X_`, `o_`, `O_`, `b_`, `B_`, `+_`, `-_` rejects invalid inputs like `1._0`.
   - Hex digits include `0-9`, `a-f`, `A-F`. Checking `(c >= "a" && c <= "f") || (c >= "A" && c <= "F")` ensures `0xDEAD_BEEF` parses correctly.
   - Keyword resolution in `lexBareKeyOrKeyword()` for `"inf"` and `"nan"` directly maps to `.float(Double.infinity)` and `.float(Double.nan)` in value positions, matching `"true"` and `"false"`.

5. **Rule Replacement vs Accumulation**:
   - `WindowFilterMatrix` includes critical system daemons in `defaultBlacklistedOwnerNames` and settings panels in `defaultFloatingBundleIDs`.
   - On reload, assigning `WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)` and `WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)` fully replaces user rules while preserving system defaults.

---

## 3. Caveats

- **Test Suite Timing Jitter**: Parallel execution of 28+ test suites under unoptimized debug build can produce transient microsecond solve timing deviations in `OverviewLayoutEngineAdversarialTests.swift` (`p99Us < 50.0`) due to multicore test contention. The ConfigWatcher and TOML parser fixes are completely orthogonal to this solver benchmark.
- **Challenger Oracle Inversion**: Challenger 1's test file `TOMLParserStressAndFuzzTests.swift` contains 5 oracle tests (lines 572–652) originally written to assert that the bugs exist. When the Worker fixes the 5 bugs, these oracles must be updated to assert the *fixed* behavior so the suite continues to pass 100%.

---

## 4. Conclusion & Implementation Blueprint for Worker

The investigation confirms the exact lines and changes needed. Here is the concrete, step-by-step implementation blueprint:

### Step 1: Fix File Descriptor Lifecycle & Lock Synchronization in `Sources/OmniCore/ConfigWatcher.swift`

1. **Update `startDirectoryWatcherLocked()` (lines 122–130)**:
   ```swift
   src.setCancelHandler { [fd] in
       close(fd)
   }
   ```
   *(Remove `[weak self]`, lock acquisition, and `self.dirDescriptor = -1` mutation).*

2. **Update `startFileWatcherLocked()` (lines 161–170)**:
   ```swift
   src.setCancelHandler { [fd] in
       close(fd)
   }
   ```
   *(Remove `[weak self]`, lock acquisition, and `self.fileDescriptor = -1` mutation).*

3. **Update `stopFileWatcherLocked()` (lines 175–185)**:
   ```swift
   private func stopFileWatcherLocked() {
       if let src = fileSource {
           src.cancel()
           self.fileSource = nil
       } else if fileDescriptor >= 0 {
           close(fileDescriptor)
       }
       fileDescriptor = -1
       fileInode = 0
   }
   ```
   *(Do NOT close `fileDescriptor` synchronously when `fileSource != nil`; let `src.setCancelHandler` close `fd`).*

4. **Update `stopDirectoryWatcherLocked()` (lines 187–196)**:
   ```swift
   private func stopDirectoryWatcherLocked() {
       if let src = dirSource {
           src.cancel()
           self.dirSource = nil
       } else if dirDescriptor >= 0 {
           close(dirDescriptor)
       }
       dirDescriptor = -1
   }
   ```
   *(Do NOT close `dirDescriptor` synchronously when `dirSource != nil`; let `src.setCancelHandler` close `fd`).*

5. **Update `handleFileSystemEvent(fromFile:)` (lines 220–226)**:
   ```swift
   self.lock.lock()
   self.debounceWorkItem?.cancel()
   let item = DispatchWorkItem { [weak self] in
       guard let self = self else { return }
       self.executeDebouncedReload()
   }
   self.debounceWorkItem = item
   self.lock.unlock()

   self.queue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
   ```
   *(Ensure reading, cancelling, and mutating `self.debounceWorkItem` is synchronized under `self.lock`).*

---

### Step 2: Fix TOML Lexer, Parser, and Serializer in `Sources/OmniCore/OmniConfig.swift`

1. **Fix Hex Character Recognition in `isNumberPart(_:)` (lines 668–672)**:
   ```swift
   private func isNumberPart(_ c: Character) -> Bool {
       isDigit(c) || c == "." || c == "_" || c == "e" || c == "E" || c == "+" || c == "-" ||
       c == "x" || c == "X" || c == "o" || c == "O" || c == "b" || c == "B" ||
       c == "i" || c == "n" ||
       (c >= "a" && c <= "f") || (c >= "A" && c <= "F")
   }
   ```

2. **Fix Bracket Tokenization in `TOMLLexer.tokenize()` (lines 339–361)**:
   Tokenize every `[` as `.leftBracket(pos)` and every `]` as `.rightBracket(pos)`:
   ```swift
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
   ```

3. **Update Table and Array Table Parsing in `TOMLParser`**:
   - In `parseRoot()` (lines 741–759):
     ```swift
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
     ```
   - In `parseArrayTablePath()` (lines 813–840):
     ```swift
     private func parseArrayTablePath() throws -> [String] {
         var path: [String] = []
         while true {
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
     ```
   - In `parseTablePath()` (lines 786–811):
     ```swift
     private func parseTablePath() throws -> [String] {
         var path: [String] = []
         while true {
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
     ```

4. **Strict Number Underscore Validation in `lexNumberIfPossible()` (around lines 593–598)**:
   Place underscore validation before hex/oct/bin/float parsing:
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

5. **Special Float Constants `inf` and `nan` (lines 680–696 and 862–879)**:
   - In `lexBareKeyOrKeyword()`:
     ```swift
     if word == "true" { return .boolean(true, pos) }
     if word == "false" { return .boolean(false, pos) }
     if word == "inf" { return .float(Double.infinity, pos) }
     if word == "nan" { return .float(Double.nan, pos) }
     return .bareKey(word, pos)
     ```
   - In `parseKeySegment()`:
     ```swift
     case .float(let f, _):
         advance()
         if f.isNaN { return "nan" }
         if f == Double.infinity { return "inf" }
         if f == -Double.infinity { return "-inf" }
         return "\(f)"
     ```

6. **String Escaping in `serialize()` (lines 1464–1534)**:
   - Add helper:
     ```swift
     private static func escapeTOMLString(_ s: String) -> String {
         s.replacingOccurrences(of: "\\", with: "\\\\")
          .replacingOccurrences(of: "\"", with: "\\\"")
          .replacingOccurrences(of: "\n", with: "\\n")
          .replacingOccurrences(of: "\r", with: "\\r")
          .replacingOccurrences(of: "\t", with: "\\t")
     }
     ```
   - Apply `Self.escapeTOMLString(...)` to all string values: `borders.color`, `borders.unfocusedColor`, `dwindle.singleWindowMode`, `rules.float`, `rules.ignore`, `r.bundleID`, `r.titleRegex`, `hk.binding`, `hk.action`, `hk.modifiers`, `hk.key`, `hk.args`.

---

### Step 3: Verify Compiler Warning in `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift`
- Confirm line 303 is `let initial = OmniConfig.default`.

---

### Step 4: Fix Hot-Reload Rule Replacement in `Sources/omniblackd/main.swift`
- In `configWatcher.onConfigReloaded` (lines 758–761), replace `.formUnion(...)` with full set replacement:
  ```swift
  wm.engine.settings = reloaded.dwindle.toDwindleSettings()
  wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
  wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
  wm.refreshDisplayGeometries()
  ```

---

### Step 5: Update Challenger Oracles in `Tests/OmniCoreTests/TOMLParserStressAndFuzzTests.swift`
Update lines 572–652 to assert that the fixed behaviors succeed:
- `testHexAlphaDigitsLexerBugOracle`: Verify `0xDEAD_BEEF`, `0xCAFE`, `0x1A2B`, `0xFF` parse to correct `Int64` values.
- `testNestedInlineArraysWithoutWhitespaceBugOracle`: Verify `matrix = [[1, 2], [3, 4]]` and `nested = [[123]]` parse to nested arrays.
- `testUnderscoreAdjacentToDotViolationOracle`: Verify `1._0`, `1_.0`, `1e_2`, `1_e2` throw `TOMLError`.
- `testSerializerUnescapedBackslashesInRegexBugOracle`: Verify round-trip serialization and re-parsing of `titleRegex = "^com\\.apple\\..*"` preserves the string without escape errors.
- `testUnsignedInfAndNanBugOracle`: Verify `val = inf` parses to `Double.infinity` and `val = nan` parses to `Double.nan`.

---

## 5. Verification Method

To independently verify after the Worker implements the blueprint:

1. **Verify Strict Concurrency Compilation Zero Warnings**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected outcome*: Exit code 0, zero warnings, zero errors.

2. **Verify Recycled File Descriptor Invariant**:
   ```bash
   swift test --filter ConfigWatcherAdversarialStressTests
   ```
   *Expected outcome*: Exit code 0 (6/6 tests pass, including `testCancelHandlerRecycledDescriptorSafety` and `testFileDescriptorLeakChecks`).

3. **Verify ConfigWatcher Dual-Layer Suite**:
   ```bash
   swift test --filter ConfigWatcherTests
   ```
   *Expected outcome*: Exit code 0 (8/8 tests pass).

4. **Verify TOML Parser Stress, Fuzzing & Oracles**:
   ```bash
   swift test --filter TOMLParserStressAndFuzzTests
   ```
   *Expected outcome*: Exit code 0 (20/20 tests pass).

5. **Verify Baseline TOML Suite**:
   ```bash
   swift test --filter OmniConfigTests
   swift test --filter OmniConfigAdversarialTests
   ```
   *Expected outcome*: Exit code 0 (31/31 tests pass).

6. **Verify Production Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected outcome*: Exit code 0.

7. **Invalidation Conditions**:
   - Any recurrence of `Error Domain=NSPOSIXErrorDomain Code=9 "Bad file descriptor"`.
   - Any closed descriptor reported in `testCancelHandlerRecycledDescriptorSafety`.
   - Any compiler warning during `swift build --build-tests -Xswiftc -warnings-as-errors`.
