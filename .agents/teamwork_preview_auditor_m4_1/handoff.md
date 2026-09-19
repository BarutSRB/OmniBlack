# Forensic Audit Report: Milestone M4 (Restricted & Private SkyLight Hotkey Engine)

**Auditor Agent**: `teamwork_preview_auditor_m4_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m4_1`  
**Target**: Milestone M4 (Restricted & Private SkyLight Hotkey Engine)  
**Profile**: General Project (Development Mode from `ORIGINAL_REQUEST.md`)  
**Date / Timestamp**: 2026-09-18T23:27:40-04:00  

---

## Verdict: INTEGRITY VIOLATION

The work product fails mandatory forensic checks:
1. **Phase 2.1 Failure**: `swift build --build-tests -Xswiftc -warnings-as-errors` fails to compile due to an illegal `@convention` function cast in `Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift:794`.
2. **Phase 2.3 & 3.1 Failure**: `swift test` and `swift test --filter SkyLightHotkeyEngineTests` fail due to an implementation defect in `SkyLightHotkeyEngine.parse(binding:)` in `Sources/OmniCore/SkyLightHotkeyEngine.swift:125-142`, which erroneously accepts malformed key strings with leading or consecutive plus delimiters (e.g. `"+h"`, `"++"`).

---

## 1. Observation

### 1.1 Summary of Systematic Phase Results

| Check | Requirement | Result | Evidence / Notes |
|---|---|:---:|---|
| **Phase 1.1** | Stub / Dummy Detection | **PASS** | No stubs, dummy returns, or fake mocks in hotkey engine paths (`Sources/OmniBridge/OmniBridge.c`, `Sources/OmniCore/SkyLightHotkeyEngine.swift`, `Sources/omniblackd/main.swift`). |
| **Phase 1.2** | Facade Implementation Detection | **PASS** | Genuine dynamic symbol resolution via `OmniBridge_ResolveSkyLightSymbol`, real C wrapper implementations (`OmniBridge_CreateEventTap`, `OmniBridge_SetEventTapTimeout`, `OmniBridge_EnableEventTap`, `OmniBridge_SetGlobalHotKeyOperatingMode`), real 7-param vs 6-param fallbacks, and real auto-recovery event dropping. |
| **Phase 1.3** | Pre-Populated Artifact Detection | **PASS** | Zero pre-populated test result files or hardcoded test attestations in repository paths. |
| **Phase 2.1** | Swift 6 Strict Concurrency (`-warnings-as-errors`) | **FAIL** | Compiler error in `SkyLightHotkeyEngineTests.swift:794:26`. |
| **Phase 2.2** | Production Release Build (`swift build -c release`) | **PASS** | Clean build with exit code 0 in 10.68s. |
| **Phase 2.3** | Full Test Suite (`swift test`) | **FAIL** | 2 test failures across test suites (`SkyLightHotkeyEngineTests` and `SkyLightHotkeyAdversarialTests`). |
| **Phase 3.1** | `swift test --filter SkyLightHotkeyEngineTests` | **FAIL** | Test 11 failed with 1 issue (`SkyLightHotkeyEngine.parse(binding: "+h") == nil` returned false). |
| **Phase 3.2** | `swift test --filter HotkeyAndDownscaleTests` | **PASS** | 15 of 15 tests passed in 0.047s. |

---

### 1.2 Verbatim Command Outputs & Failures

#### 1. Phase 2.1: `swift build --build-tests -Xswiftc -warnings-as-errors`
**Command**:
```bash
swift build --build-tests -Xswiftc -warnings-as-errors
```
**Verbatim Output**:
```
error: SwiftCompile normal arm64 /Users/barut/OmniBlack/Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift failed with a nonzero exit code. Command line:     cd /Users/barut
    builtin-SwiftPerFileCompile SkyLightHotkeyEngineTests.swift
/Users/barut/OmniBlack/Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift:794:26: error: 'unsafeBitCast' from function type '@Sendable (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?' (aka '@Sendable (UnsafePointer<Int8>) -> Optional<UnsafeMutableRawPointer>') to '@convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?' (aka '@convention(c) (Optional<UnsafePointer<Int8>>) -> Optional<UnsafeMutableRawPointer>') changes '@convention' and is undefined; use an implicit conversion to change conventions
792 |     func testAdversarialDynamicSymbolResolutionFallbackSafety() async {
793 |         // 1. Adversarial string and pointer edge cases for OmniBridge_ResolveSkyLightSymbol
794 |         let rawResolve = unsafeBitCast(OmniBridge_ResolveSkyLightSymbol, to: (@convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?).self)
    |                          `- error: 'unsafeBitCast' from function type '@Sendable (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?' (aka '@Sendable (UnsafePointer<Int8>) -> Optional<UnsafeMutableRawPointer>') to '@convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?' (aka '@convention(c) (Optional<UnsafePointer<Int8>>) -> Optional<UnsafeMutableRawPointer>') changes '@convention' and is undefined; use an implicit conversion to change conventions
795 |         #expect(rawResolve(nil) == nil, "NULL symbol name must safely return NULL")
796 |         #expect(OmniBridge_ResolveSkyLightSymbol("") == nil, "Empty symbol name must safely return NULL")
error: Build failed
```

---

#### 2. Phase 2.2: `swift build -c release`
**Command**:
```bash
swift build -c release
```
**Verbatim Output**:
```
Building for production...
Build complete! (10.68 secs.)
[Exit code: 0]
```

---

#### 3. Phase 2.3: `swift test`
**Command**:
```bash
swift test
```
**Verbatim Output**:
```
✘ Test "Adversarial 1.2: Plus Delimiter Edge Cases and Malformed Sequences" recorded an issue at SkyLightHotkeyAdversarialTests.swift:32:9: Expectation failed: SkyLightHotkeyEngine.parse(binding: "++") == nil
✘ Test "Adversarial 1.2: Plus Delimiter Edge Cases and Malformed Sequences" failed after 0.007 seconds with 1 issue.
✘ Suite "OmniCore: SkyLight Hotkey Engine Adversarial Challenge & Stress Suite" failed after 1.550 seconds with 1 issue.
✘ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" recorded an issue at SkyLightHotkeyEngineTests.swift:896:9: Expectation failed: SkyLightHotkeyEngine.parse(binding: "+h") == nil
✘ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" failed after 0.001 seconds with 1 issue.
✘ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" failed after 1.568 seconds with 1 issue.
✘ Test run with 388 tests in 32 suites failed after 5.098 seconds with 2 issues.
Note: Some test targets reported failures:
  - OmniCoreTests (Swift Testing)
```

---

#### 4. Phase 3.1: `swift test --filter SkyLightHotkeyEngineTests`
**Command**:
```bash
swift test --filter SkyLightHotkeyEngineTests
```
**Verbatim Output**:
```
◇ Test run started.
↳ Testing Library Version: 2070
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" started.
✔ Test "Test 1: KeyChord String Parsing for Modifiers, Single Keys, Arrows, Symbols, Brackets, Aliases" passed after 0.001 seconds.
✔ Test "Test 2: Event Tap Callback Invocation: Handled Events Swallowed (nil), Unhandled Passed Through" passed after 0.021 seconds.
✔ Test "Test 3: Auto-Recovery Callback: Recovers on tapDisabledByTimeout and tapDisabledByUserInput and Returns nil" passed after 0.001 seconds.
✔ Test "Test 4: Zero Timeout, Global Hotkey Operating Mode, and Dynamic Symbol Resolution via OmniBridge" passed after 0.017 seconds.
✔ Test "Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock (loadBindings Dynamic Swap)" passed after 0.006 seconds.
✔ Test "Test 6: Action Dispatch Mapping Verification for All Default Hotkeys" passed after 0.051 seconds.
✔ Test "Test 7: Adversarial: Burst Disabled Cycles (.tapDisabledByTimeout & .tapDisabledByUserInput) Unconditionally Return Nil with Zero Dummy Event Leakage" passed after 0.002 seconds.
✔ Test "Test 8: Adversarial: High-Concurrency Multithreaded Hot-Reloading: loadBindings vs Concurrent Callbacks" passed after 0.073 seconds.
✔ Test "Test 9: Adversarial: Start / Stop Idempotency, Repeated Cycles & Concurrent Race Resilience" passed after 0.037 seconds.
✔ Test "Test 10: Adversarial: Dynamic Symbol Resolution Fallback Safety & C Bridge Invariants" passed after 0.003 seconds.
◇ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" started.
✘ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" recorded an issue at SkyLightHotkeyEngineTests.swift:896:9: Expectation failed: SkyLightHotkeyEngine.parse(binding: "+h") == nil
↳ SkyLightHotkeyEngine.parse(binding: "+h") == nil → false
↳   SkyLightHotkeyEngine.parse(binding: "+h") → KeyChord(keyCode: 4, modifiers: __C.CGEventFlags(rawValue: 0))
↳     some → KeyChord(keyCode: 4, modifiers: __C.CGEventFlags(rawValue: 0))
↳       keyCode → 4
↳       modifiers → CGEventFlags(rawValue: 0)
↳         rawValue → 0
✘ Test "Test 11: Adversarial: KeyChord Adversarial Fuzzing & Boundary Parsing" failed after 0.001 seconds with 1 issue.
✘ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" failed after 0.217 seconds with 1 issue.
✘ Test run with 11 tests in 1 suite failed after 0.217 seconds with 1 issue.
```

---

#### 5. Phase 3.2: `swift test --filter HotkeyAndDownscaleTests`
**Command**:
```bash
swift test --filter HotkeyAndDownscaleTests
```
**Verbatim Output**:
```
◇ Test run started.
↳ Testing Library Version: 2070
↳ Target Platform: arm64e-apple-macos14.0
◇ Suite "OmniCore: SkyLight Hotkey Engine & Window Downscaling Tests" started.
✔ Test "KeyChord: Normalizes Modifier Flags and Discards Device-Dependent Bits" passed after 0.001 seconds.
✔ Test "KeyChord Parsing: Arrow Keys, Hyphenated Aliases, and Editing Keys" passed after 0.001 seconds.
✔ Test "KeyChord Parsing: Plus, Minus, Equal, and Bracket Edge Cases" passed after 0.001 seconds.
✔ Test "KeyChord Parsing: Overview Hotkeys (Option+Tab, Command+Option+Space, Cmd+Alt+o)" passed after 0.001 seconds.
✔ Test "SkyLightHotkeyEngine: Event Interception Suppresses Handled Keys and Bypasses Unhandled" passed after 0.022 seconds.
✔ Test "SkyLightHotkeyEngine: Lifecycle Start and Stop Manages RunLoop and Tap" passed after 0.015 seconds.
✔ Test "Window Downscaling Math: Oversized Window Fits Strictly Inside Target Tile" passed after 0.001 seconds.
✔ Test "Window Downscaling Math: Asymmetric Constraints (Only Width Exceeds Tile)" passed after 0.001 seconds.
✔ Test "Window Downscaling Math: Fitting Window Restores Identity Transform" passed after 0.001 seconds.
✔ Test "Window Downscaling Math: Adversarial Degenerate and Zero Dimensions Clamped to Safe Lower Bound" passed after 0.001 seconds.
✔ Test "WindowTransactionContext: setTile Atomically Dispatches Scale Transform or Locked Bounds" passed after 0.001 seconds.
✔ Test "DwindleLayoutEngine: Tracks Physical Window Sizes and Applies Downscale in applyLayout" passed after 0.001 seconds.
✔ Test "CompositorAnimationLoop: Hardware Downscaling via physicalSizeProvider Under 120Hz Budget" passed after 0.001 seconds.
✔ Test "LiveWindowManager: Queries Physical Size and Applies Scaled Tile Bounds" passed after 0.007 seconds.
✔ Test "OmniBridge: OmniBridge_SetWindowTransform Validates Parameters Gracefully" passed after 0.001 seconds.
✔ Suite "OmniCore: SkyLight Hotkey Engine & Window Downscaling Tests" passed after 0.046 seconds.
✔ Test run with 15 tests in 1 suite passed after 0.047 seconds.
```

---

## 2. Logic Chain

1. **Strict Concurrency Compiler Failure (`SkyLightHotkeyEngineTests.swift:794`)**:
   - *Observation*: `unsafeBitCast(OmniBridge_ResolveSkyLightSymbol, to: (@convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?).self)` is invoked.
   - *Logic*: In Swift 6, casting a `@Sendable` Swift function type to an unannotated `@convention(c)` type that changes convention or optionality of parameters via `unsafeBitCast` produces undefined behavior and triggers a compiler diagnostic.
   - *Impact*: Under `-warnings-as-errors`, this diagnostic causes `swift build --build-tests -Xswiftc -warnings-as-errors` to exit with a non-zero code. This directly violates Acceptance Criterion R6 / Phase 2.1.

2. **Parser Boundary Defect (`Sources/OmniCore/SkyLightHotkeyEngine.swift:125-142`)**:
   - *Observation*:
     ```swift
     if trimmed == "+" {
         modifierString = ""
         keyPart = "+"
     } else if trimmed.hasSuffix("++") {
         let prefixEnd = trimmed.index(trimmed.endIndex, offsetBy: -2)
         modifierString = String(trimmed[..<prefixEnd])
         keyPart = "+"
     ...
     } else {
         guard let lastPlus = trimmed.lastIndex(of: "+") else { ... }
         modifierString = String(trimmed[..<lastPlus])
         keyPart = String(trimmed[trimmed.index(after: lastPlus)...]).trimmingCharacters(in: .whitespaces)
     }
     ```
   - *Logic*:
     - When `trimmed == "++"`, `trimmed.hasSuffix("++")` matches, resulting in `prefixEnd = index 0`, `modifierString = ""`, and `keyPart = "+"`. Since `keyCode(for: "+")` is 24, `"++"` parses into `KeyChord(keyCode: 24, modifiers: [])` instead of returning `nil`.
     - When `trimmed == "+h"`, `trimmed.lastIndex(of: "+")` is index 0. `modifierString` becomes `""`, and `keyPart` becomes `"h"`. Since `keyCode(for: "h")` is 4, `"+h"` parses into `KeyChord(keyCode: 4, modifiers: [])` instead of being rejected as an invalid leading plus delimiter.
   - *Impact*:
     - `SkyLightHotkeyEngineTests.swift:896`: `testAdversarialKeyChordFuzzing` expects `SkyLightHotkeyEngine.parse(binding: "+h") == nil`. It returns a valid chord, failing Test 11.
     - `SkyLightHotkeyAdversarialTests.swift:32`: expects `SkyLightHotkeyEngine.parse(binding: "++") == nil`. It returns a valid chord, failing Adversarial Test 1.2.
     - As a consequence, `swift test` fails with 2 issues.

3. **Integrity Rule Invalidation**:
   - The Integrity Forensics protocol dictates: *"A project that doesn't build or whose tests don't run is automatically flagged. If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product."*
   - Because Phase 2.1, Phase 2.3, and Phase 3.1 failed, the verdict must be `INTEGRITY VIOLATION`.

---

## 3. Caveats

- **Production Target Integrity**: The production runtime implementation (`Sources/OmniBridge/OmniBridge.c`, `Sources/OmniCore/SkyLightHotkeyEngine.swift`, and `Sources/omniblackd/main.swift`) contains zero dummy stubs, zero simulated mocks, and genuine SkyLight SPI dynamic resolution and event tap lifecycle logic.
- **Production Release Build**: `swift build -c release` succeeds with exit code 0 and zero warnings.
- The failure is isolated to test code convention casting in `SkyLightHotkeyEngineTests.swift:794` and boundary parsing validation for leading/consecutive plus characters in `SkyLightHotkeyEngine.parse(binding:)`.

---

## 4. Conclusion

Milestone M4 receives a verdict of **INTEGRITY VIOLATION** due to:
1. Failure of `swift build --build-tests -Xswiftc -warnings-as-errors` (`SkyLightHotkeyEngineTests.swift:794:26`).
2. Failure of `swift test` (2 test expectation failures).
3. Failure of `swift test --filter SkyLightHotkeyEngineTests` (Test 11 failure on `parse(binding: "+h")`).

To remediate:
1. In `Sources/OmniCore/SkyLightHotkeyEngine.swift`:
   - Enforce that `trimmed.hasPrefix("+")` and `trimmed != "+"` returns `nil`.
   - In the `trimmed.hasSuffix("++")` branch, require that `modifierString` is non-empty and does not end with `+` (e.g. `"Option++"` is valid, but `"++"` or `"Option+++"` is invalid).
2. In `Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift:794`:
   - Replace the illegal `unsafeBitCast` function convention cast with an appropriate C function pointer invocation or remove the undefined cast.

---

## 5. Verification Method

To reproduce all findings:

1. **Verify Strict Concurrency Build Failure**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Fails with `'unsafeBitCast' ... changes '@convention' and is undefined`.

2. **Verify Full Test Suite Failure**:
   ```bash
   swift test
   ```
   *Expected Result*: Fails with 2 issues (at `SkyLightHotkeyEngineTests.swift:896` and `SkyLightHotkeyAdversarialTests.swift:32`).

3. **Verify Dedicated Hotkey Engine Test Failure**:
   ```bash
   swift test --filter SkyLightHotkeyEngineTests
   ```
   *Expected Result*: Test 11 fails on `parse(binding: "+h") == nil`.

4. **Invalidation Conditions**:
   - Successful build under `swift build --build-tests -Xswiftc -warnings-as-errors` with 0 warnings and 0 errors.
   - 100% pass rate under `swift test`.
   - 11/11 tests passing in `SkyLightHotkeyEngineTests`.
