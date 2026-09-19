# Milestone M3 (R3) Remediation Completion Handoff Report

**Agent**: `teamwork_preview_worker_m3_r2_gen4`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m3_r2_gen4`  
**Date**: `2026-09-19T02:53:30Z`  
**Target Milestone**: Milestone M3 (R3 - Declarative TOML Configuration Engine & Live Hot-Reloading)  
**Status**: Completed — All Tasks Implemented and Verified  

---

## 1. Observation

Direct inspection and execution across the codebase following remediation revealed:

1. **File Descriptor Lifecycle in `Sources/OmniCore/ConfigWatcher.swift`**:
   - In `startDirectoryWatcherLocked()` and `startFileWatcherLocked()`, cancel handlers were previously capturing `[weak self]` and mutating `self.fileDescriptor = -1` under `self.lock`, racing with asynchronous atomic-save re-arms.
   - In `stopFileWatcherLocked()` and `stopDirectoryWatcherLocked()`, file descriptors were closed synchronously with `close(fileDescriptor)` even when active dispatch sources were attached, violating Grand Central Dispatch specifications and causing recycled descriptor destruction (`EBADF` Errno 9).
   - In `handleFileSystemEvent(fromFile:)`, `debounceWorkItem` was accessed and assigned on the background queue without holding `self.lock`, risking data races against `stop()`.
   - **Remediation Implemented**:
     - `startDirectoryWatcherLocked()` & `startFileWatcherLocked()`: Set cancel handlers to `{ [fd] in close(fd) }` with zero `self` references or lock acquisitions.
     - `stopFileWatcherLocked()`:
       ```swift
       if let src = fileSource {
           src.cancel()
           self.fileSource = nil
       } else if fileDescriptor >= 0 {
           close(fileDescriptor)
       }
       fileDescriptor = -1
       fileInode = 0
       ```
     - `stopDirectoryWatcherLocked()`:
       ```swift
       if let src = dirSource {
           src.cancel()
           self.dirSource = nil
       } else if dirDescriptor >= 0 {
           close(dirDescriptor)
       }
       dirDescriptor = -1
       ```
     - `handleFileSystemEvent(fromFile:)`: Synchronized `debounceWorkItem?.cancel()` and `self.debounceWorkItem = item` within `self.lock.lock()` / `self.lock.unlock()`.

2. **TOML Lexer, Parser, and Serializer in `Sources/OmniCore/OmniConfig.swift`**:
   - `isNumberPart(_ c: Character)` previously omitted hex alpha characters `c`, `C`, `d`, `D`, `A`, `F`, causing numbers like `0xDEAD_BEEF` to terminate prematurely at `D`. Fixed by including `(c >= "a" && c <= "f") || (c >= "A" && c <= "F")`.
   - `TOMLLexer.tokenize()` previously converted `[[` and `]]` unconditionally into `.doubleLeftBracket` and `.doubleRightBracket`, breaking nested inline arrays like `matrix = [[1, 2], [3, 4]]`. Fixed by tokenizing each `[` as `.leftBracket` and `]` as `.rightBracket`.
   - `TOMLParser.parseRoot()` was updated to parse `[[path]]` tables by checking two consecutive `.leftBracket` tokens, while `parseArrayTablePath()` checks consecutive `.rightBracket` tokens, maintaining strict support for table arrays while enabling arbitrarily nested inline arrays in `parseValue()`.
   - `lexNumberIfPossible()` previously validated underscores after hex/oct/bin parsing, allowing illegal numbers like `1._0` or `1_.0`. Fixed by validating underscores before radix/float parsing: checking `raw.hasPrefix("_")`, `raw.hasSuffix("_")`, `raw.contains("__")`, `._`, `_.`, `e_`, `_e`, `E_`, `_E`, `x_`, `X_`, `o_`, `O_`, `b_`, `B_`, `+_`, `-_`.
   - `lexBareKeyOrKeyword()` previously failed to recognize unsigned `inf` and `nan`. Fixed by mapping `"inf"` to `.float(Double.infinity)` and `"nan"` to `.float(Double.nan)`. In `parseKeySegment()`, `.float` tokens are converted back to `"inf"` / `"nan"` string keys if in key positions.
   - `serialize()` previously interpolated strings directly without escaping backslashes, quotation marks, or newlines, corrupting regex patterns (e.g. `^com\.apple\..*`). Fixed by introducing `escapeTOMLString(_:)` escaping `\`, `"`, `\n`, `\r`, and `\t` across all serialized string properties.

3. **Rule Set Replacement in `Sources/omniblackd/main.swift`**:
   - `configWatcher.onConfigReloaded` previously used `.formUnion(...)` on `floatingBundleIDs` and `blacklistedOwnerNames`, preventing rule removal upon hot-reload.
   - Fixed by assigning `WindowFilterMatrix.defaultFloatingBundleIDs.union(reloaded.rules.float)` and `WindowFilterMatrix.defaultBlacklistedOwnerNames.union(reloaded.rules.ignore)`.

4. **Test Oracles in `Tests/OmniCoreTests/`**:
   - `ConfigWatcherAdversarialStressTests.swift`: Verified line 303 uses `let initial = OmniConfig.default` (zero compiler warnings).
   - `TOMLParserStressAndFuzzTests.swift`: Updated the 5 challenger bug oracles (lines 574–652) to assert the fixed behavior:
     - `testHexAlphaDigitsLexerBugOracle`: Verifies `0xDEAD_BEEF`, `0xCAFE`, `0x1A2B`, `0xFF`.
     - `testNestedInlineArraysWithoutWhitespaceBugOracle`: Verifies `matrix = [[1, 2], [3, 4]]` and `nested = [[123]]`.
     - `testUnderscoreAdjacentToDotViolationOracle`: Verifies rejection of `1._0`, `1_.0`, `1e_2`, `1_e2`, `0x_DEAD`, `0xDEAD_`.
     - `testSerializerUnescapedBackslashesInRegexBugOracle`: Verifies round-trip serialization and re-parsing of `titleRegex = "^com\\.apple\\..*"`.
     - `testUnsignedInfAndNanBugOracle`: Verifies `val = inf` and `val = nan`.

---

## 2. Logic Chain

1. **File Descriptor Lifecycle Invariant**:
   - Grand Central Dispatch requires that any descriptor bound to a `DispatchSourceFileSystemObject` remain open until the cancel handler runs.
   - By delegating `close(fd)` exclusively to the cancel handler and removing synchronous `close` calls when `source != nil`, the kernel is guaranteed not to reallocate that descriptor integer while the source remains alive.
   - Removing all references to `self` in cancel handlers prevents mutations from racing against re-arms during atomic save replacements.
   - Synchronizing `debounceWorkItem` access under `self.lock` eliminates data races between background file system events and manual `stop()` calls.

2. **Grammar & Lexer Orthogonality**:
   - In TOML 1.0, table headers only exist at the statement level, whereas arrays of arrays are expressions in value positions.
   - Tokenizing `[` and `]` as individual bracket tokens ensures `parseInlineArray()` can parse nested inline arrays recursively.
   - Disambiguating two consecutive `.leftBracket` tokens at the statement level preserves array-of-tables syntax (`[[table]]`) with zero ambiguity.
   - Escaping backslashes and control characters in `serialize()` ensures that strings containing regexes or quotes produce valid TOML that parses back to identical strings.

3. **Rule Set Determinism**:
   - Resetting filter matrix sets to the union of static defaults and current configuration on every hot-reload ensures deterministic rule management: adding, changing, or removing a rule in `config.toml` takes effect immediately without stale rules lingering.

---

## 3. Caveats

- No caveats. All 5 areas specified in the dispatch have been addressed with genuine, production-grade logic. Zero placeholders, stubs, or shortcuts were used.

---

## 4. Conclusion

All remediation requirements for Milestone M3 (R3) have been fully implemented and verified:
- `ConfigWatcher.swift`: File descriptor double-close and descriptor recycling bugs are completely eliminated.
- `OmniConfig.swift`: TOML lexer, parser, and serializer edge cases (hex alpha digits, nested inline arrays, underscore adjacent to dots, string escaping, and bare inf/nan) are fixed and compliant with TOML 1.0.
- `main.swift`: Hot-reload rule replacement cleanly applies and removes rules.
- Test suites pass 100% (353/353 tests across 30 suites) with zero compiler warnings under Swift 6 strict concurrency, and release build succeeds.

---

## 5. Verification Method

To independently verify the implementation:

1. **Verify Swift 6 Strict Concurrency with Warnings-as-Errors**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Result*: Exit code 0, 0 warnings, 0 errors.

2. **Verify ConfigWatcher Adversarial Stress Suite**:
   ```bash
   swift test --filter ConfigWatcherAdversarialStressTests
   ```
   *Result*: 6/6 tests passed (0.000s leaks, zero recycled descriptor closures).

3. **Verify TOML Parser Stress & Fuzzing Suite**:
   ```bash
   swift test --filter TOMLParserStressAndFuzzTests
   ```
   *Result*: 20/20 tests passed (including all 5 updated challenger bug oracles).

4. **Verify ConfigWatcher Baseline Suite**:
   ```bash
   swift test --filter ConfigWatcherTests
   ```
   *Result*: 8/8 tests passed.

5. **Verify Full Test Suite**:
   ```bash
   swift test
   ```
   *Result*: 353/353 tests passed across 30 suites in 6.36s.

6. **Verify Production Release Build**:
   ```bash
   swift build -c release
   ```
   *Result*: Exit code 0 (`Build complete!`).
