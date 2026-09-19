# Milestone M3 Iteration 3 Reviewer 2 Handoff Report

**Reviewer**: `teamwork_preview_reviewer_m3_r3_gen4_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_r3_gen4_2`  
**Date**: `2026-09-18T23:08:55Z`  
**Target Milestone**: Milestone M3 (Declarative TOML Engine, ConfigWatcher Hot-Reload, and Daemon Rule Synchronization)  
**Verdict**: **`APPROVE`**

---

## 1. Observation

### 1.1 Source Code Inspection
1. **`Sources/OmniCore/ConfigWatcher.swift`**:
   - **File Descriptor Lifecycle**:
     - `startDirectoryWatcherLocked()` opens `fd = open(directoryURL.path, O_EVTONLY)` and initializes `DispatchSource.makeFileSystemObjectSource` with `src.setCancelHandler { [fd] in close(fd) }`.
     - `startFileWatcherLocked()` verifies `fstat(fd, &st) == 0` (closing `fd` immediately if `fstat` fails) and attaches a cancel handler `src.setCancelHandler { [fd] in close(fd) }`.
     - `stopDirectoryWatcherLocked()` and `stopFileWatcherLocked()` invoke `src.cancel()` when `src != nil`, deferring `close(fd)` strictly to the cancel handler block. Fallback `close(descriptor)` only executes if no dispatch source was ever created.
     - Inode tracking in `executeDebouncedReload()` detects atomic editor saves (via `stat.st_ino != cachedInode` or stale descriptor) and executes a clean teardown and re-arm cycle without descriptor leaks or double closes.
   - **Concurrency Safety**:
     - Class is `@unchecked Sendable` protected by an internal `NSLock` and serialized on queue `com.omniblack.configwatcher`.
     - Work items for debounced reloads are cancelled and rescheduled atomically.

2. **`Sources/OmniCore/OmniConfig.swift`**:
   - **Lexer Error Propagation**:
     - Line 365 calls `if let numToken = try lexNumberIfPossible() {`. The previous `try?` call that swallowed syntax errors has been eliminated. Invalid numbers throw `TOMLError.invalidNumber` directly, avoiding ghost bareKey token creation.
   - **Hex Underscore Scoping**:
     - Lines 600–615 separate underscore validation between hex numbers (`0x`/`0X`) and non-hex numbers:
       ```swift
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
     - Valid hex literals containing digits `b`, `B`, `e`, `E` adjacent to underscores (such as `0xCAFE_BABE`, `0x1E_2F`, `0x01_e2`, `0x01_b2`) parse accurately to their corresponding integer values.
   - **Backward Compatibility**:
     - Full property aliases and snake_case getters/setters (`rimWidth`, `borderWidth`, `activeColor`, `focusedColor`, `cornerRadius`, `default_split_ratio`, `min_aspect_ratio`, `inner_gap`, `outer_gap`, `bundle_id`, `title_regex`) remain fully functional.
     - Non-throwing parsing helpers (`OmniConfig.parse(toml:)`, `OmniConfig.load(from:)`) and throwing variants (`parseThrowing`, `loadThrowing`) behave consistently across all existing call sites.

3. **`Sources/omniblackd/main.swift`**:
   - **Rule Set Synchronization**:
     - In `configWatcher.onConfigReloaded`:
       ```swift
       wm.filterMatrix.floatingBundleIDs = WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)
       wm.filterMatrix.blacklistedOwnerNames = WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)
       ```
     - `reloaded.rules.float` (`[String]`) and `reloaded.rules.ignore` (`[String]`) are unioned with `WindowFilterMatrix` system defaults, correctly producing `Set<String>` and updating `wm.filterMatrix` without type issues.
     - Layout engine settings and screen display geometries are refreshed followed by animated sync.
     - Border updates are dispatched via `Task { @MainActor in ... }` updating width, corner radius, and color, or calling `removeAllBorders()` when disabled.

---

## 2. Logic Chain

1. **Resource and File Descriptor Integrity**:
   - Ownership of `close(fd)` is delegated exclusively to GCD dispatch source cancellation handlers.
   - The test `testFileDescriptorLeakChecks` (50 start/stop cycles, 30 atomic re-arm cycles) verified zero descriptor leaks via `/dev/fd`.
   - The test `testCancelHandlerRecycledDescriptorSafety` (10 rapid stop-and-probe iterations) proved that cancellation handlers never close recycled file descriptors.

2. **Parser Correctness and Spec Compliance**:
   - By distinguishing hex radix literals from standard decimal/float notation, hex digits in `[A-Fa-f0-9]` with digit separator underscores are permitted while invalid radix prefixes (`0x_`) remain prohibited.
   - Removing `try?` in `TOMLLexer.tokenize()` guarantees that malformed numbers fail fast with explicit line and column coordinates rather than decaying into bare keys.
   - Challenger Oracles 6 and 7 in `TOMLParserStressAndFuzzTests.swift` pass with zero regressions.

3. **Daemon Integration & Concurrency**:
   - All tests compile with zero warnings under `-strict-concurrency=complete` and `-warnings-as-errors`.
   - Release binaries compile cleanly (`swift build -c release`).
   - The entire test suite of 359 tests across 30 test suites passes in 5.0 seconds.

---

## 3. Caveats

No caveats. The Milestone M3 system (`OmniConfig`, `ConfigWatcher`, and `main.swift` hot-reloading) has been audited, stress-tested, and independently verified against all functional, concurrency, and resource constraints.

---

## 4. Conclusion

**Verdict: `APPROVE`**

The Milestone M3 implementation is production-grade, spec-compliant, and fully verified.
- `ConfigWatcher` manages file descriptors with zero leaks and zero EBADF / double-close risks.
- `OmniConfig` adheres to TOML 1.0 specifications for numbers, strings, arrays, tables, and hex literals.
- `omniblackd/main.swift` hot-reloads configuration changes dynamically across layout, filtering rules, and borders.
- Zero stubs or mock fallbacks exist in production code paths.
- All strict concurrency checks and tests pass with 100% success rate.

---

## 5. Verification Method

To independently reproduce verification:

1. **Verify Strict Concurrency & Zero Warnings**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Result*: Build complete! (0 warnings, 0 errors, exit code 0)

2. **Verify Release Compilation**:
   ```bash
   swift build -c release
   ```
   *Result*: Build complete! (10.74s, exit code 0)

3. **Verify Entire Test Suite**:
   ```bash
   swift test
   ```
   *Result*: 359 tests in 30 suites passed after 5.000 seconds (0 failures, 0 unexpected, exit code 0).
