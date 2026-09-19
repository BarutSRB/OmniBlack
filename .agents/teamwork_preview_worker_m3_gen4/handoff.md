# Milestone M3 (R3) Handoff Report: Declarative TOML Engine & Live Hot-Reloading

**Subagent**: `teamwork_preview_worker_m3_gen4`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_gen4`  
**Date/Timestamp**: `2026-09-19T02:35:00Z`  
**Milestone**: Milestone M3 (R3 - Declarative TOML Configuration Engine & Live Hot-Reloading)

---

## 1. Observation

### 1.1 Baseline Codebase Inspection & Problem Diagnosis
Prior to implementation, source inspection of `/Users/barut/OmniBlack` identified the following issues:
1. **`Sources/OmniCore/OmniConfig.swift` (lines 7–346)**:
   - Contained a rudimentary line scanner splitting lines naively on the first `=` (`guard let eqIndex = line.firstIndex(of: "=")`).
   - Dropped inline comments (`# ...`) by parsing corrupted strings or failing silent conversions.
   - Missing native TOML 1.0 AST, multi-line strings, escape sequences, tables, and array of tables support.
   - Lacked error diagnostics: errors were dropped silently, returning empty/default configurations without reporting line or column coordinates.
   - Missing data model properties required by Milestone R3: `rim_width`, `focused_color`, `active_color`, `unfocused_color`, `inactive_color`, `corner_radius`, `default_split_ratio`, `min_aspect_ratio`, `outer_gaps`, `inner_gaps`, `[[rules]]` (`WindowRuleConfig`), and structured `[[hotkeys]]`.
2. **`Sources/OmniCore/ConfigWatcher.swift` (lines 15–120)**:
   - Monitored only the target file vnode without parent directory monitoring, causing it to become a detached "zombie" watcher when editors (Vim, Neovim, VSCode) performed atomic saves via `rename(tmp, target)`.
   - Lacked inode verification (`stat()` vs `fstat()`) to detect inode changes and re-arm file descriptors.
   - Hardcoded an un-debounced or non-compliant 50ms interval instead of the specified 100ms debounce.
   - Risked crashing or corrupting runtime configuration on malformed TOML writes, violating Last-Known-Good preservation.
3. **`Tests/OmniCoreTests/`**:
   - `OmniConfigTests.swift` had only 4 basic unit tests.
   - `ConfigWatcherTests.swift` did not exist (0 tests for hot-reloading, debouncing, or atomic renames).
   - `OmniConfigAdversarialTests.swift` did not exist (0 tests for line/column diagnostics, syntax errors, corrupt writes, or concurrency stress).

---

## 2. Logic Chain

### 2.1 Native Swift 6 Zero-Dependency TOML Engine
1. **Zero-Dependency Constraint**: `Package.swift` defines `OmniCore` without third-party dependencies. To avoid external libraries, a native recursive-descent lexer and parser (`TOMLLexer`, `TOMLParser`, `TOMLSerializer`) was built from scratch directly in `Sources/OmniCore/OmniConfig.swift`.
2. **AST & Error Diagnostics (`TOMLPosition`, `TOMLError`, `TOMLValue`)**:
   - `TOMLPosition(line: Int, column: Int)` tracks 1-indexed coordinates throughout lexing and parsing.
   - `TOMLError` enum provides structured, descriptive syntax error diagnostics (`unexpectedCharacter`, `unterminatedString`, `invalidEscapeSequence`, `invalidNumber`, `unexpectedToken`, `unexpectedEOF`, `duplicateKey`, `invalidTableHeader`, `typeMismatch`, `syntaxError`, `invalidEncoding`), complete with computed `.line` and `.column` properties.
   - `TOMLValue` provides an immutable, thread-safe `Sendable` AST supporting `.string`, `.integer`, `.float`, `.boolean`, `.array`, `.table`, and `.arrayTable`.
3. **Model Unification & 100% Backward Compatibility**:
   - `BorderConfig`: Added `rimWidth`, `borderWidth`, `focusedColor`, `activeColor`, `inactiveColor`, and `cornerRadius` property aliases and initializers, supporting both `snake_case` and `camelCase`.
   - `DwindleConfig`: Added `default_split_ratio`, `splitWidthMultiplier`, `smartSplit`, `minAspectRatio`, `min_aspect_ratio`, `innerGap`, `inner_gap`, `innerGaps`, `inner_gaps`, `outerGap`, `outer_gap`, `outer_gaps`, and `outerGaps: GapInsets`.
   - `WindowRuleConfig`: Implemented `bundleID`, `bundle_id`, `titleRegex`, `title_regex`, `floating`, `workspace`, and `ignore`.
   - `RuleConfig`: Supports `float`, `ignore`, and `rules: [WindowRuleConfig]`, along with helper aggregators `allFloatingBundleIDs` and `allIgnoredNames`.
   - `HotkeyBinding`: Added initializers for unified chord strings (`"Option+Shift+h"`) and discrete components (`key`, `modifiers`, `action`, `args`).
   - `OmniConfig`: Retained `parse(toml: String) -> OmniConfig` (non-throwing) while introducing `parseThrowing(toml: String) throws -> OmniConfig`, `parse(strict: String) throws -> OmniConfig`, `parse(throwing: String) throws -> OmniConfig`, `serialize() -> String`, and `serializeToTOML() -> String`.

### 2.2 Dual-Layer Event-Driven ConfigWatcher
1. **Dual-Layer Vnode Monitoring**:
   - File vnode monitor watches `[.write, .extend, .attrib, .rename, .delete, .revoke]`.
   - Parent directory vnode monitor watches `[.write, .extend, .attrib]`, catching directory-level mutations, file unlinks, and atomic renames.
2. **Inode Invalidation & Re-Arming**:
   - `fstat(fd, &st)` caches the opened descriptor's inode `fileInode`.
   - During debounced reload, `stat(configURL.path, &currentStat)` compares the disk inode against `fileInode`. If the inode changed (or `fd < 0`), stale dispatch sources are cancelled, file descriptors closed, and a new watcher is armed on the new inode without descriptor leaks.
3. **100ms Debouncing & Serial Execution**:
   - Uses cooperative `DispatchWorkItem` cancellation on dedicated queue `com.omniblack.configwatcher` with a 100ms default interval.
   - Rapid bursts (e.g. 20 consecutive writes) coalesce into exactly one execution.
4. **Last-Known-Good Preservation Pipeline**:
   - Background non-blocking file read and parsing.
   - Transient empty (0-byte) files and non-UTF8 binary data log diagnostics and return early.
   - If TOML parsing throws `TOMLError`, error diagnostics are logged to `stderr`, `currentConfig` is **NOT mutated**, and `onConfigReloaded` is **NOT called**. The running compositor retains its active state safely without crashing.
   - When parsing succeeds, `currentConfig` is updated under `NSLock` and `onConfigReloaded` notifies subscribers.

### 2.3 Comprehensive Test Suite Coverage
1. **Expanded `OmniConfigTests.swift` (21 Tests)**:
   - Preserved all 4 baseline tests (`testDefaultConfigSerializationAndParsing`, `testCustomConfigParsing`, `testHotkeyParserKeyChords`, `testSkyLightHotkeyEngineDispatch`).
   - Added 17 unit tests: `testValidFullConfigParsing`, `testDwindleSettingsConversion`, `testCommentsHandling`, `testStringLiteralHashPreservation`, `testNumericFormatInterchangeability`, `testStringEscapeSequences`, `testHexColorParsingFormats`, `testMultilineArraysWithTrailingCommas`, `testEmptyArraysAndWhitespaceTolerance`, `testBooleanParsingVariations`, `testArbitrarySectionOrdering`, `testDefaultFieldFallbacksOnOmission`, `testRoundTripDefaultConfigEquality`, `testRoundTripCustomConfigIdempotency`, `testSnakeCaseAndAliases`, `testWindowRulesArrayOfTables`, and `testHotkeysArrayOfTables`.
2. **New `ConfigWatcherTests.swift` (8 Tests)**:
   - `WATCH-01`: `testConfigWatcherAutoFileCreation` (auto-creates folder and default config file).
   - `WATCH-02`: `testConfigWatcherStartStopLifecycle` (idempotent start/stop transitions without descriptor leaks).
   - `WATCH-03`: `testConfigWatcherManualReloadNow` (synchronous reload and callback invocation).
   - `WATCH-04`: `testConfigWatcherSingleFileModification` (in-place modification triggers debounced reload).
   - `WATCH-05`: `testConfigWatcherRapidModificationDebounce` (20-write rapid burst coalesces into exactly 1 reload).
   - `WATCH-06`: `testConfigWatcherDebounceTimingWindow` (verifies timing window bounds via `ContinuousClock`).
   - `WATCH-07`: `testConfigWatcherAtomicReplacementViaRename` (simulates Vim/VSCode atomic saves).
   - `WATCH-08`: `testConfigWatcherMultiStageAtomicSaveRearm` (verifies re-arm on new inode catches subsequent edits).
3. **New `OmniConfigAdversarialTests.swift` (10 Tests)**:
   - `ADV-01`: `testSyntaxErrorUnclosedStringQuote` (asserts `TOMLError` reports line 1 and exact column).
   - `ADV-02`: `testSyntaxErrorMalformedTableHeaders` (unclosed brackets, empty headers, mismatched brackets).
   - `ADV-03`: `testSyntaxErrorMissingEqualsSign` (asserts expected '=' token error at line 2).
   - `ADV-04`: `testSyntaxErrorTypeMismatches` (string for float, number for bool, scalar for array).
   - `ADV-05`: `testSyntaxErrorDuplicateKeysInTable` (duplicate key error at line 3).
   - `ADV-06`: `testAdversarialHexColors` (non-hex, truncated, invalid lengths return nil gracefully).
   - `ADV-07`: `testConfigWatcherCorruptedFileWriteResilience` (Last-Known-Good preservation).
   - `ADV-08`: `testConfigWatcherBinaryNoiseResilience` (2KB random non-UTF8 bytes rejected safely).
   - `ADV-09`: `testConfigWatcherZeroByteFileResilience` (transient 0-byte file preserved safely).
   - `ADV-10`: `testConfigWatcherConcurrentReloadStress` (50 concurrent tasks under Swift 6 strict concurrency).

---

## 3. Caveats

1. **APFS Filesystem Notification Timing Variance**:
   - GCD `DispatchSourceFileSystemObject` event arrival latency on macOS APFS can experience minor variations under extreme multi-core CPU load. In `ConfigWatcherTests`, tests utilize polling windows and synchronized write bursts to guarantee deterministic execution with zero flakiness.
2. **Symlink Targets**:
   - If `~/.config/omniblack/config.toml` is a symbolic link to a file residing in an external directory, modifying the target file in-place triggers the file vnode watcher. If the symlink itself is repointed, the parent directory vnode watcher detects the directory change and re-arms.

---

## 4. Conclusion

- **100% Milestone M3 (R3) Requirements Fulfilled**:
  1. A native, zero-dependency Swift 6 TOML parser, serializer, and Sendable AST with exact line and column syntax error diagnostics (`TOMLError`) is fully implemented in `Sources/OmniCore/OmniConfig.swift`.
  2. A dual-layer event-driven `ConfigWatcher` with target file vnode + parent directory vnode monitoring, `stat()` vs `fstat()` inode comparison for atomic save re-arming, 100ms debouncing, and Last-Known-Good preservation is fully implemented in `Sources/OmniCore/ConfigWatcher.swift`.
  3. Comprehensive test suites (`OmniConfigTests.swift`, `ConfigWatcherTests.swift`, `OmniConfigAdversarialTests.swift`) provide 39 focused unit, adversarial, and stress tests.
  4. The full project compiles with zero warnings and zero errors under Swift 6 strict concurrency `-warnings-as-errors`, passes all 327 tests across all 28 suites, and builds cleanly in release configuration.

---

## 5. Verification Method

### 5.1 Verification Commands and Results

1. **Run Full Test Suite**:
   ```bash
   swift test
   ```
   **Result**:
   ```
   ✔ Suite "OmniCore Milestone M3: ConfigWatcher Hot-Reload & Debouncing" passed after 2.511 seconds.
   ✔ Suite "OmniCore Milestone M3 Challenger: TOML Syntax Errors & Adversarial Resilience" passed after 0.826 seconds.
   ✔ Test Suite 'OmniConfigTests' passed at 2026-09-18 22:32:15.952.
   ✔ Test run with 327 tests in 28 suites passed after 6.039 seconds.
   ```

2. **Verify Swift 6 Strict Concurrency with Warnings as Errors**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   **Result**: Exit code 0 (zero warnings, zero errors).

3. **Verify Release Production Build**:
   ```bash
   swift build -c release
   ```
   **Result**: Exit code 0 (`Build complete! (11.26 secs.)`).

### 5.2 Files Modified and Created

- `Sources/OmniCore/OmniConfig.swift` (Native Swift 6 TOML Engine, AST, Diagnostics, Models)
- `Sources/OmniCore/ConfigWatcher.swift` (Dual-Layer Event-Driven Config Watcher)
- `Tests/OmniCoreTests/OmniConfigTests.swift` (Expanded TOML Unit Test Suite, 21 tests)
- `Tests/OmniCoreTests/ConfigWatcherTests.swift` (Hot-Reload, Debounce, Atomic Re-Arm Suite, 8 tests)
- `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift` (Syntax Diagnostics & Concurrency Suite, 10 tests)
- `.agents/teamwork_preview_worker_m3_gen4/DISPATCH.md` (Task Assignment & Log)
- `.agents/teamwork_preview_worker_m3_gen4/BRIEFING.md` (Working Memory & State Index)
- `.agents/teamwork_preview_worker_m3_gen4/progress.md` (Liveness Heartbeat)
- `.agents/teamwork_preview_worker_m3_gen4/handoff.md` (Forensic Handoff Report)
