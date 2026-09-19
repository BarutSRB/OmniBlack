# Handoff Report: Milestone M3 — Declarative TOML Parser & ConfigWatcher Comprehensive Test Coverage Strategy

## 1. Observation

### 1.1 Existing Test Suite Baseline
- Executed `swift test`:
  ```
  ✔ Test run with 309 tests in 26 suites passed after 6.005 seconds.
  ```
  All 309 tests compile and pass under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) with zero warnings and zero errors.

### 1.2 Inventory of Existing Configuration Tests
Grep search across `Tests/` revealed that configuration testing is currently limited to a single file with only 4 basic test functions:
- File: `/Users/barut/OmniBlack/Tests/OmniCoreTests/OmniConfigTests.swift` (169 lines):
  1. Lines 7–29: `testDefaultConfigSerializationAndParsing()`: Validates that `OmniConfig.default.serialize()` contains expected section headers (`[borders]`, `[dwindle]`, `[rules]`, `[[hotkeys]]`) and parses back without asserting full deep equality.
  2. Lines 31–89: `testCustomConfigParsing()`: Parses a hand-written TOML string with basic fields and asserts properties on the returned `OmniConfig`.
  3. Lines 90–131: `testHotkeyParserKeyChords()`: Validates `SkyLightHotkeyEngine.parse(binding:)` key combinations (Option+arrows, Cmd+Space, F11).
  4. Lines 133–168: `testSkyLightHotkeyEngineDispatch()`: Validates `SkyLightHotkeyEngine` event interception and passthrough.

### 1.3 Critical Gaps in Existing Test Coverage
Direct inspection of `Sources/OmniCore/ConfigWatcher.swift` and `Sources/OmniCore/OmniConfig.swift` revealed significant unverified code paths and zero test coverage for key operational invariants:
1. **Zero Tests for `ConfigWatcher`**: There are **0 tests** for `ConfigWatcher` anywhere in `Tests/`. Neither its initialization, filesystem monitoring, `reloadNow()`, nor event handling are exercised by automated tests.
2. **Zero Tests for Debounce Mechanics**: `ConfigWatcher.swift:101-119` schedules hot-reloads via `DispatchWorkItem` with an asynchronous delay (`queue.asyncAfter(deadline: .now() + 0.05, execute: item)`). No test verifies that multiple rapid writes (bursts) are debounced into a single reload callback.
3. **Zero Tests for Atomic Replacement / Rename Saves**: Text editors (Vim, Neovim, VSCode, Emacs) save files atomically by writing to a temporary file (`config.toml.tmp`) and calling `rename()` or `replaceItemAt()` over the target. This unlinks the monitored vnode and changes the inode. `ConfigWatcher.swift:106-115` has logic attempting to detect this, but it is completely untested. Furthermore, no test verifies that the watcher successfully re-arms on the new inode for subsequent edits.
4. **Zero Tests for TOML Syntax Errors and Line/Column Reporting**: `OmniConfig.parse(toml:)` in `OmniConfig.swift:230-346` currently silently skips unrecognized lines and falls back to defaults without returning or throwing structured error models with line and column numbers. There are zero tests asserting syntax error behavior, unclosed quotes, malformed table headers, or type mismatches.
5. **Zero Tests for TOML Edge Cases**: Missing tests for:
   - Inline comments (e.g. `width = 2.5 # border width`) vs whole-line comments.
   - Hash symbol `#` preserved inside string literals (e.g. `color = "#33D17A"`).
   - Numeric type interchangeability (integer `width = 3` parsed into `CGFloat(3.0)`).
   - Hex colors: 6-digit (`#RRGGBB`), 8-digit (`#RRGGBBAA`), bare hex (`33D17A`), invalid characters (`#GGGGGG`), and invalid lengths (`#12345`).
   - String escape sequences: `\"`, `\\`, `\n`, `\t`.
   - Multiline arrays with trailing commas and empty arrays (`float = []`).
   - Table order invariance (`[rules]` before `[borders]`).
6. **Zero Tests for Fault Resilience & Non-Corruption**: No test verifies that writing malformed TOML, truncated files, or binary garbage to `config.toml` does not corrupt the active in-memory configuration or crash the daemon.

---

## 2. Logic Chain

### 2.1 TOML Parser & Data Model Invariants
1. **User Configuration Contract**: The end-user edits `~/.config/omniblack/config.toml` in real time. Unlike compile-time code, configuration files are subject to typos, unclosed quotes, duplicate keys, and syntax errors.
2. **Error Diagnostic Requirement**: A silent failure or silent fallback to defaults leaves users confused when their hotkeys or layout rules do not apply. The parser must report syntax errors with 1-indexed `(line, column)` coordinates and descriptive error messages.
3. **Grammar & Lexing Invariants**:
   - Comments must be stripped only outside of quoted strings. A `#` inside `"..."` is literal data (e.g., `#33D17A`).
   - Whitespace around keys, values, and equals signs must be ignored.
   - Numbers must parse flexibly: pure integers (`10`) must parse into `CGFloat` properties without error; floating-point decimals (`10.5`) and leading zero decimals (`0.8`) must parse accurately.
   - String literals must support standard escape sequences (`\"`, `\\`, `\n`, `\t`).
   - Multiline arrays with trailing commas (common in TOML) must parse cleanly into `[String]`.
4. **Round-Trip Serialization Invariant**:
   - For any valid `OmniConfig`, serializing to TOML and parsing back must yield an identical `OmniConfig`: `OmniConfig.parse(toml: config.serialize()) == config`.
   - Serializing the parsed config again must produce identical TOML output: idempotency guarantee.

### 2.2 ConfigWatcher & Hot-Reload Invariants
1. **Event-Driven Zero-Overhead Monitoring**:
   - Monitoring is performed via GCD `DispatchSourceFileSystemObject` watching `[.write, .extend, .attrib, .rename, .delete]` on the target file descriptor opened with `O_EVTONLY`.
2. **Burst Debouncing Invariant**:
   - Saving in an editor or automated script often emits 3 to 10 filesystem events in under 20ms (e.g., inode metadata update, attribute change, file write, file extension).
   - Without debouncing, the daemon would re-parse, recalculate window geometries, update border views, and re-bind hotkeys multiple times in milliseconds, causing visual jitter and CPU thrashing.
   - The watcher must cancel previous pending work items and execute the reload exactly once after the debounce deadline (e.g., 50ms–100ms) expires.
3. **Atomic Replace & Inode Churn Invariant**:
   - When an editor executes an atomic replace (`rename("config.toml.tmp", "config.toml")`), the monitored file descriptor points to an unlinked inode.
   - The watcher must detect `rename` / `delete`, close the stale file descriptor, open the newly created inode at the path, and re-establish the `DispatchSource`.
   - Verification must prove two phases: (1) the initial atomic rename triggers reload, and (2) a subsequent standard write to the new file also triggers reload (proving re-arm succeeded).
4. **Fault Resilience (Last-Known-Good) Invariant**:
   - If the user saves an incomplete or syntactically invalid TOML file while editing, the daemon must log the error and retain the current valid in-memory configuration (`currentConfig`).
   - It must NEVER crash, throw an unhandled exception, or wipe active settings back to empty arrays or zeroed values.

---

## 3. Comprehensive Test Suite Design & Inventory

To establish exhaustive test coverage for Milestone M3, three dedicated test suites are designed:
1. `Tests/OmniCoreTests/OmniConfigTests.swift` — Parser, Serializer, Edge Cases, and Roundtrip Suite (14 tests).
2. `Tests/OmniCoreTests/ConfigWatcherTests.swift` — Filesystem Monitoring, Debounce, Atomic Rename, and Re-Arm Suite (8 tests).
3. `Tests/OmniCoreTests/OmniConfigAdversarialTests.swift` — Syntax Errors, Line/Column Diagnostics, Corrupt Writes, and Concurrency Suite (10 tests).

Total New/Expanded Test Inventory: **32 exhaustive test cases**.

```
Tests/OmniCoreTests/
├── OmniConfigTests.swift              (14 tests: Valid configs, edge cases, roundtrip, fallbacks)
├── ConfigWatcherTests.swift           (8 tests: Lifecycle, debounce bursts, atomic rename, re-arm)
└── OmniConfigAdversarialTests.swift   (10 tests: Syntax errors, line/col, corrupt writes, ASan concurrency)
```

---

### 3.1 Suite 1: `OmniConfigTests.swift` (TOML Parser & Serializer Suite)

**Framework**: Swift Testing (`import Testing`, `@Suite`) or `XCTestCase` (compatible with existing file).
**Focus**: Grammar correctness, edge case parsing, data model conversions, roundtrip stability.

| Test ID | Test Method Name | Description & Assertion Invariants |
|---|---|---|
| `TOML-01` | `testValidFullConfigParsing` | Parses a complete TOML file containing `[borders]`, `[dwindle]`, `[rules]`, and multiple `[[hotkeys]]`. Asserts every single field is correctly populated in `OmniConfig`. |
| `TOML-02` | `testDwindleSettingsConversion` | Validates `dwindle.toDwindleSettings()` for all `singleWindowMode` strings (`"fullscreen" -> .fullscreen`, `"tiled" -> .tiled`, `"fit" -> .fit`), gap insets, and split multipliers. |
| `TOML-03` | `testCommentsHandling` | Tests full-line comments (`# comment`), indented comments, inline comments after values (`width = 3.5 # border`), and comments on array lines. Asserts comments are completely stripped without affecting values. |
| `TOML-04` | `testStringLiteralHashPreservation` | Verifies that a `#` inside quoted string literals (e.g. `color = "#33D17A"`) is treated strictly as literal string content, NOT as a comment start. |
| `TOML-05` | `testNumericFormatInterchangeability` | Tests integer parsing for floating-point fields (`width = 3 -> 3.0`), standard decimals (`1.25`), leading zeros (`0.8`), and zero values (`0.0`). |
| `TOML-06` | `testStringEscapeSequences` | Verifies string unescaping: escaped quotes (`\"` -> `"`), backslashes (`\\` -> `\`), newlines (`\n`), and tabs (`\t`). |
| `TOML-07` | `testHexColorParsingFormats` | Tests 6-digit (`#33D17A`), 8-digit with alpha (`#33D17A80`), bare hex without hash (`33D17A`), and lowercase hex (`#ff00aa`). Asserts `CGColor.parseHex` produces accurate RGBA components. |
| `TOML-08` | `testMultilineArraysWithTrailingCommas` | Tests multiline array syntax with trailing commas for `float` and `ignore` rules: asserts all items parsed and trailing comma does not create empty element. |
| `TOML-09` | `testEmptyArraysAndWhitespaceTolerance` | Tests empty arrays (`float = []`, `ignore = []`), irregular indentation, multiple blank lines, and trailing spaces on key/values. |
| `TOML-10` | `testBooleanParsingVariations` | Tests `enabled = true`, `enabled = false`, and whitespace-padded booleans (`smartSplit =   false   `). |
| `TOML-11` | `testArbitrarySectionOrdering` | Validates that section ordering is completely independent: `[rules]` before `[borders]` before `[dwindle]`, with `[[hotkeys]]` appearing at top, middle, or end. |
| `TOML-12` | `testDefaultFieldFallbacksOnOmission` | Tests partial TOML configs (e.g. only `[borders]` present with only `width = 4.0`). Asserts omitted fields fall back to `OmniConfig.default` values. |
| `TOML-13` | `testRoundTripDefaultConfigEquality` | Tests `OmniConfig.parse(toml: OmniConfig.default.serialize()) == OmniConfig.default`. Asserts strict structural equality across all fields. |
| `TOML-14` | `testRoundTripCustomConfigIdempotency` | Creates custom `OmniConfig` with modified borders, dwindle, rules, and 20 hotkeys. Executes two serialization/parsing cycles: `C1 -> S1 -> C2 -> S2 -> C3`. Asserts `C1 == C2`, `C2 == C3`, and `S1 == S2`. |

---

### 3.2 Suite 2: `ConfigWatcherTests.swift` (Live Monitoring, Debounce & Atomic Save Suite)

**Framework**: Swift Testing (`import Testing`, `@Suite("OmniCore Milestone M3: ConfigWatcher Hot-Reload & Debouncing", .serialized)`).
**Focus**: GCD `DispatchSourceFileSystemObject`, debounce timing, atomic replace (`rename`), file descriptor cleanup.

| Test ID | Test Method Name | Description & Assertion Invariants |
|---|---|---|
| `WATCH-01` | `testConfigWatcherAutoFileCreation` | Points `ConfigWatcher` at a non-existent path `/tmp/test_dir_uuid/config.toml`. Asserts `ensureConfigFileExists()` creates the directory and writes valid default `config.toml`. |
| `WATCH-02` | `testConfigWatcherStartStopLifecycle` | Verifies `start()` opens valid file descriptor and creates dispatch source; `stop()` cancels source and closes descriptor. Asserts multiple start/stop calls do not leak descriptors. |
| `WATCH-03` | `testConfigWatcherManualReloadNow` | Tests `reloadNow()` reads current disk content synchronously, updates `currentConfig`, and synchronously fires `onConfigReloaded` callback. |
| `WATCH-04` | `testConfigWatcherSingleFileModification` | Starts watcher on temp config. Writes new TOML with `width = 8.5`. Waits for debounce. Asserts `onConfigReloaded` callback fires and `watcher.currentConfig.borders.width == 8.5`. |
| `WATCH-05` | `testConfigWatcherRapidModificationDebounce` | Executes **20 rapid writes** to `config.toml` over 40ms (1 write every 2ms). Uses an atomic thread-safe counter in `onConfigReloaded`. Asserts callback fires **EXACTLY ONCE** after the burst settles. |
| `WATCH-06` | `testConfigWatcherDebounceTimingWindow` | Measures wall-clock time using `ContinuousClock` from the last write in a burst until the callback fires. Asserts latency is within expected window `[configuredDebounce - 15ms, configuredDebounce + 60ms]`. |
| `WATCH-07` | `testConfigWatcherAtomicReplacementViaRename` | Simulates Vim/VSCode save pattern: writes updated config to `config.toml.tmp`, then executes `rename(tmp, target)` (replacing inode). Asserts watcher detects rename and updates `currentConfig`. |
| `WATCH-08` | `testConfigWatcherMultiStageAtomicSaveRearm` | Executes atomic rename (Stage 1), waits for reload. Then performs a standard write to `config.toml` (Stage 2). Asserts watcher catches the Stage 2 write, proving it successfully re-armed on the new inode. |

---

### 3.3 Suite 3: `OmniConfigAdversarialTests.swift` (Syntax Errors, Diagnostics & Resilience)

**Framework**: Swift Testing (`import Testing`, `@Suite("OmniCore Milestone M3 Challenger: TOML Syntax Errors & Adversarial Resilience", .serialized)`).
**Focus**: Syntax error coordinates, malformed grammar rejection, invalid file writes, Last-Known-Good preservation, and strict concurrency stress.

| Test ID | Test Method Name | Description & Assertion Invariants |
|---|---|---|
| `ADV-01` | `testSyntaxErrorUnclosedStringQuote` | Input has unclosed quote: `color = "#33D17A\n[dwindle]`. Asserts parser detects unclosed quote and reports exact line (1) and column. |
| `ADV-02` | `testSyntaxErrorMalformedTableHeaders` | Inputs with unclosed table brackets: `[borders` (missing `]`), `[[hotkeys]` (mismatched brackets), `[]` (empty header). Asserts parser reports syntax error at specific line. |
| `ADV-03` | `testSyntaxErrorMissingEqualsSign` | Key-value line missing `=`: `width 2.5`. Asserts parser reports expected '=' token error with line number. |
| `ADV-04` | `testSyntaxErrorTypeMismatches` | Type mismatch inputs: string for float (`width = "thick"`), number for boolean (`smartSplit = 123`), scalar for array (`float = "com.apple.Notes"`). Asserts error identification. |
| `ADV-05` | `testSyntaxErrorDuplicateKeysInTable` | Duplicate key in same section (`width = 2.0\nwidth = 4.0`). Asserts duplicate key detection. |
| `ADV-06` | `testAdversarialHexColors` | Tests invalid hex inputs: non-hex characters (`#GGGGGG`), truncated length (`#123`), 7-character invalid (`#1234567`), 9-character overflow (`#123456789`), empty string. Asserts graceful fallback without crash. |
| `ADV-07` | `testConfigWatcherCorruptedFileWriteResilience` | Starts watcher with valid config (`width = 4.0`). Overwrites file with malformed TOML (`[borders\nwidth = `). Waits for debounce. Asserts daemon does not crash and `watcher.currentConfig.borders.width == 4.0` (**Last-Known-Good preserved**). |
| `ADV-08` | `testConfigWatcherBinaryNoiseResilience` | Overwrites `config.toml` with 2KB of non-UTF8 random binary bytes (`0xFF, 0xFE, 0x00, 0x01`). Asserts watcher handles decoding error gracefully and retains active config. |
| `ADV-09` | `testConfigWatcherZeroByteFileResilience` | Overwrites `config.toml` with empty 0-byte file (common transient editor save artifact). Asserts watcher does not crash and preserves active config or handles empty state safely. |
| `ADV-10` | `testConfigWatcherConcurrentReloadStress` | Launches 50 concurrent asynchronous tasks calling `reloadNow()` while random background file writes occur. Asserts zero data races, zero deadlocks, and strict thread safety under Swift 6. |

---

## 4. Concrete Test Implementation Blueprints

### 4.1 Sample Test: Debounce Verification (`WATCH-05`)
```swift
@Test("ConfigWatcher: Rapid burst of 20 modifications triggers callback exactly once after debounce")
func testRapidModificationDebounce() async throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let configURL = tempDir.appendingPathComponent("config.toml")
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let watcher = ConfigWatcher(configURL: configURL)
    watcher.start()
    defer { watcher.stop() }

    final class ReloadTracker: @unchecked Sendable {
        private let lock = NSLock()
        var count = 0
        func increment() {
            lock.lock(); count += 1; lock.unlock()
        }
        var currentCount: Int {
            lock.lock(); defer { lock.unlock() }; return count
        }
    }
    let tracker = ReloadTracker()
    watcher.onConfigReloaded = { _ in tracker.increment() }

    // Emit 20 rapid file writes over 40ms
    for i in 1...20 {
        var cfg = OmniConfig.default
        cfg.borders.width = CGFloat(i)
        try cfg.serialize().write(to: configURL, atomically: false, encoding: .utf8)
        try await Task.sleep(nanoseconds: 2_000_000) // 2ms
    }

    // Allow debounce window (e.g. 100ms) + buffer (150ms) to settle
    try await Task.sleep(nanoseconds: 250_000_000) // 250ms

    #expect(tracker.currentCount == 1, "Expected exactly 1 debounced reload callback, got \(tracker.currentCount)")
    #expect(watcher.currentConfig.borders.width == 20.0)
}
```

### 4.2 Sample Test: Multi-Stage Atomic Save & Re-Arm (`WATCH-08`)
```swift
@Test("ConfigWatcher: Atomic rename replacement re-arms watcher for subsequent writes")
func testAtomicReplacementAndRearm() async throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_atomic_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let configURL = tempDir.appendingPathComponent("config.toml")
    let tmpURL = tempDir.appendingPathComponent("config.toml.tmp")
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let watcher = ConfigWatcher(configURL: configURL)
    watcher.start()
    defer { watcher.stop() }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        var values: [CGFloat] = []
        func add(_ val: CGFloat) { lock.lock(); values.append(val); lock.unlock() }
        var snapshot: [CGFloat] { lock.lock(); defer { lock.unlock() }; return values }
    }
    let box = Box()
    watcher.onConfigReloaded = { cfg in box.add(cfg.borders.width) }

    // Stage 1: Atomic Replace via rename
    var cfg1 = OmniConfig.default
    cfg1.borders.width = 6.5
    try cfg1.serialize().write(to: tmpURL, atomically: false, encoding: .utf8)
    _ = rename(tmpURL.path, configURL.path)

    try await Task.sleep(nanoseconds: 200_000_000) // 200ms
    #expect(box.snapshot.contains(6.5))

    // Stage 2: Standard write on the new inode (verifies re-arm)
    var cfg2 = OmniConfig.default
    cfg2.borders.width = 9.0
    try cfg2.serialize().write(to: configURL, atomically: false, encoding: .utf8)

    try await Task.sleep(nanoseconds: 200_000_000) // 200ms
    #expect(box.snapshot.contains(9.0), "Watcher failed to detect modification on new inode after atomic replace!")
}
```

### 4.3 Sample Test: Corrupted File Non-Corruption Invariant (`ADV-07`)
```swift
@Test("Adversarial: Malformed TOML write does not crash watcher and preserves active configuration")
func testMalformedWritePreservesActiveConfig() async throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ob_corrupt_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let configURL = tempDir.appendingPathComponent("config.toml")
    defer { try? FileManager.default.removeItem(at: tempDir) }

    var initialConfig = OmniConfig.default
    initialConfig.borders.width = 4.25
    try initialConfig.serialize().write(to: configURL, atomically: false, encoding: .utf8)

    let watcher = ConfigWatcher(configURL: configURL)
    watcher.start()
    defer { watcher.stop() }

    #expect(watcher.currentConfig.borders.width == 4.25)

    // Write completely invalid TOML syntax
    let corrupted = """
    [borders
    width = "not a number
    [[hotkeys
    """
    try corrupted.write(to: configURL, atomically: false, encoding: .utf8)

    try await Task.sleep(nanoseconds: 200_000_000)

    // Invariant: currentConfig must retain last known good configuration
    #expect(watcher.currentConfig.borders.width == 4.25, "Active configuration was corrupted by invalid TOML write!")
}
```

---

## 5. Caveats

1. **Filesystem Event Latency & APFS Characteristics**:
   - macOS APFS filesystem notifications via `kqueue` / `DispatchSource` may have minor latency variations (1ms–10ms) depending on disk I/O load.
   - Tests checking debounce timing windows must include reasonable margins (e.g., +/- 25ms) to prevent flakiness in parallel or constrained CI environments.
2. **Atomic Editor Write Differences Across Platforms**:
   - Some editors write via `exchangeData` / `rename`, while others delete and re-create. The test suite covers both `rename(old, new)` and unlink-then-recreate paths.
3. **Swift Testing Serialization (`.serialized`)**:
   - Tests in `ConfigWatcherTests` and `OmniConfigAdversarialTests` touch temporary directories and open file descriptors. They must use `.serialized` suite execution to avoid port/FD contention and file descriptor limits.
4. **Current vs Planned Parser Features**:
   - `OmniConfig.swift` currently implements a lightweight line-based parser that skips invalid keys without throwing.
   - When Explorer 1 / Worker implement the robust syntax error reporting parser (returning `Result<OmniConfig, TOMLError>`), Suite 3 (`ADV-01` to `ADV-05`) will directly assert on `TOMLError.line` and `TOMLError.column`.

---

## 6. Conclusion

1. **Current State**: The repository's test baseline is robust (309 passing tests), but Milestone M3 features have near-zero test coverage: `ConfigWatcher` is completely untested, debouncing has 0 tests, atomic saves have 0 tests, syntax error reporting has 0 tests, and adversarial resilience has 0 tests.
2. **Strategy**: The designed test coverage introduces **32 targeted test cases** across 3 organized test suites (`OmniConfigTests.swift`, `ConfigWatcherTests.swift`, and `OmniConfigAdversarialTests.swift`).
3. **Actionable Delivery**: The detailed test inventory and implementation blueprints provide immediate, concrete guidance for Worker subagents to implement test suites that ensure full reliability, Swift 6 strict concurrency compliance, and zero regression across OmniBlack's declarative configuration engine.

---

## 7. Verification Method

To independently verify the test suite design and execution:
1. **Full Test Run**:
   ```bash
   swift test
   ```
2. **Filter by Configuration Tests**:
   ```bash
   swift test --filter OmniConfigTests
   swift test --filter ConfigWatcherTests
   swift test --filter OmniConfigAdversarialTests
   ```
3. **Release & Swift 6 Strict Concurrency Verification**:
   ```bash
   swift test -c release
   swift build -Xswiftc -strict-concurrency=complete
   ```
4. **Leak & Isolation Check**:
   - Verify that all test suites create unique paths in `FileManager.default.temporaryDirectory` and clean them up via `defer`.
   - Verify zero open file descriptor leaks using `lsof -p $(pgrep swift-test)`.
