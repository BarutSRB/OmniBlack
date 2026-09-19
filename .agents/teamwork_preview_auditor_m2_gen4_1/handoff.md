# Forensic Integrity Audit Report — Milestone M2: Strict Single-Border Enforcement

**Work Product**: Milestone M2 (`Sources/OmniUI/HardwareBorderManager.swift`, `Sources/OmniUI/HardwareBorderView.swift`, `Sources/omniblackd/main.swift`, `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`)
**Auditor**: teamwork_preview_auditor_m2_gen4_1
**Profile**: General Project (Integrity Mode: `development` per `ORIGINAL_REQUEST.md`)
**Verdict**: **CLEAN**

---

## 1. Observation

### 1.1 Source Code Verification
- `Sources/OmniUI/HardwareBorderManager.swift`:
  - Line 65: `public let singleBorderOnly: Bool = true` is an immutable constant enforcing the single-border invariant at the type level.
  - Line 80: `public private(set) var activeBorderWindow: HardwareBorderWindow?` is the sole overlay instance.
  - Line 83: `public private(set) var currentlyFocusedWindowID: UInt32? = nil` accurately tracks focus state as an optional.
  - Lines 156–201 (`focusWindow`):
    - Lines 157–160: When `id == 0`, `id == nil`, or `!isEnabled`, unconditionally calls `unfocusActiveWindow()`.
    - Lines 167–172: When `OmniBridge_GetWindowBounds` returns an error or non-positive dimensions, unconditionally calls `unfocusActiveWindow()`.
    - Lines 176–190: Lazily instantiates and reuses `activeBorderWindow` across focus shifts, avoiding surface churn.
  - Lines 224–228 (`unfocusActiveWindow`):
    ```swift
    public func unfocusActiveWindow() {
        activeBorderWindow?.detach()
        activeBorderWindow?.orderOut(nil)
        currentlyFocusedWindowID = nil
    }
    ```
    Directly detaches WindowServer movement groups, orders out the floating NSWindow via `orderOut(nil)`, and nulls the focused window ID.
  - Lines 21–61: `cornerRadius`, `rimWidth`, `borderWidth`, `focusedColor`, `activeColor`, and `unfocusedColor` feature real `didSet` observers that push mutations immediately to `activeBorderWindow?.borderView`.
  - Lines 249–257 (`removeAllBorders`): Fully tears down the active window (`detach()`, `orderOut(nil)`, `close()`, `activeBorderWindow = nil`, `currentlyFocusedWindowID = nil`).
- `Sources/OmniUI/HardwareBorderView.swift`:
  - Lines 54–63: Real `borderWidth` and `activeColor` computed properties mapped to `rimWidth` and `focusedColor`.
  - Lines 105–151 (`applyStyles`): Checks `omniwm_layer_border_available()`. If true, sets private CALayer rim SPI properties (`rimColor`, `rimWidth`, `rimOpacity`, `CACornerRadii`); if false, cleanly falls back to standard CALayer border properties (`cornerRadius`, `borderColor`, `borderWidth`, `opacity`).
  - Lines 264–274 (`detach`): Unconditionally calls `OmniBridge_RemoveWindowFromWindowMovementGroup` and `orderOut(nil)` without blocking guards.
- `Sources/omniblackd/main.swift`:
  - Legacy `--multi-border` flag and mutable `CLIConfig.singleBorderOnly` are completely excised (0 matches across repo).
  - Lines 671–678: `compositorLoop.onFrameCommitted` performs an O(1) dictionary lookup `frames[wid]` where `wid = bm.currentlyFocusedWindowID`, replacing prior O(N) iteration loops.
  - Lines 688–699: `wm.onFocusChanged` is wired directly to `bm.focusWindow(id: wid)` when `wid != 0` and `bm.unfocusActiveWindow()` when `wid == 0`.

### 1.2 Prohibited Patterns Scan
- Grepped entire codebase for `managedBorders`: **0 matches found**.
- Grepped entire codebase for `setPersistentBorder`: **0 matches found**.
- Grepped entire codebase for `multi-border`: **0 matches found**.
- Grepped `Sources/OmniUI/` for `TODO`, `FIXME`, `dummy`, `stub`, `notimplemented`: **0 matches found**.
- Verified zero dummy returns, simulated logic, or facade patterns in production code paths.

### 1.3 Build and Strict Concurrency Verification
- `swift build --build-tests -Xswiftc -warnings-as-errors`:
  - Exit code: `0`
  - Output: `Build complete! (5.15 secs.)`
  - Strict Concurrency: Swift 6 complete (`.swiftLanguageMode(.v6)`), 0 warnings, 0 errors.
- `swift build -c release`:
  - Exit code: `0`
  - Output: `Build complete! (9.00 secs.)`

### 1.4 Test Suite Execution
- Executed `swift test`:
  - Exit code: `0`
  - Total tests: **309 passed** across **26 suites** in 6.360 seconds.
  - `Suite "OmniCore Milestone M2: Strict Single-Border Enforcement Tests"`: **6/6 passed** (0.142s).
  - `Suite "OmniCore Milestone M2 Challenger: Single-Border Invariants & Adversarial Churn"`: **8/8 passed** (3.378s).
  - `Suite "Milestone M2 Challenger: Single-Border Concurrency & Leak Stress Tests"`: **5/5 passed** (0.978s).
  - `Suite "OmniCore Phase 4: Hardware UI, Obsidian Shell & Status Bar Tests"`: **12/12 passed** (6.360s).

---

## 2. Logic Chain

1. **Zero-Stub & Genuine Logic Invariant**: Direct source examination confirms all border-related methods implement genuine WindowServer/CALayer operations. Private SkyLight SPIs (`CALayer.rimColor`, `CGSAddWindowToWindowMovementGroup`, `CGSRemoveWindowFromWindowMovementGroup`) and fallback standard CALayer styling are actively executed.
2. **Legacy Elimination Invariant**: `managedBorders` and `setPersistentBorder` have been eliminated from the repository with zero vestigial remnants. CLI flags enforcing multi-border modes were purged.
3. **Single-Border Enforcement Invariant**: `singleBorderOnly` is an immutable constant (`public let singleBorderOnly: Bool = true`). The class maintains at most one `activeBorderWindow` instance, preventing background window overlay creation and eliminating WindowServer compositor memory/surface overhead.
4. **Focus Loss Invariant**: Invocations of `focusWindow(id: 0)`, `focusWindow(id: nil)`, `unfocusActiveWindow()`, and failed bounds queries unconditionally trigger `orderOut(nil)` and detach the WindowServer movement group.
5. **Concurrency & Type Safety Invariant**: The code compiles under Swift 6 strict concurrency with `-warnings-as-errors` emitting zero warnings. All state modifications are isolated to `@MainActor`.
6. **Empirical Validation**: All 309 unit, integration, and challenger stress tests pass without failures under `swift test`.

---

## 3. Caveats

No caveats. All Milestone M2 requirements have been implemented, tested, and validated empirically.

---

## 4. Conclusion

**Verdict: CLEAN**

The Milestone M2 work product strictly adheres to all architectural requirements and user rules:
- **Zero stubs / Zero dummy returns**: Every code path in `Sources/OmniUI/HardwareBorderManager.swift` and `HardwareBorderView.swift` executes genuine system logic.
- **Zero legacy multi-border dictionaries**: `managedBorders` and `setPersistentBorder` are completely removed.
- **Strict single-border enforcement**: `singleBorderOnly = true` is enforced; exactly one `HardwareBorderWindow` exists; window is ordered out on focus loss.
- **Swift 6 Strict Concurrency**: 0 warnings under `-Xswiftc -warnings-as-errors`.
- **Test Integrity**: 309/309 tests pass across 26 test suites.

The work product is approved without reservations.

---

## 5. Verification Method

To independently reproduce and verify this audit:

```bash
# 1. Verify zero legacy multi-border references
grep -rn "managedBorders" Sources/ Tests/
grep -rn "setPersistentBorder" Sources/ Tests/
grep -rn "multi-border" Sources/ Tests/

# 2. Verify Swift 6 strict concurrency with warnings as errors
swift build --build-tests -Xswiftc -warnings-as-errors

# 3. Verify production release build
swift build -c release

# 4. Run full test suite (all 309 tests in 26 suites)
swift test

# 5. Run specific Milestone M2 single-border suites
swift test --filter SingleBorderEnforcementTests
swift test --filter SingleBorderAdversarialTests
swift test --filter SingleBorderConcurrencyAndLeakStressTests
```

**Invalidation conditions**:
- Any occurrences of `managedBorders` or `setPersistentBorder` in `Sources/`.
- Failure of `singleBorderOnly` to remain immutable `true`.
- Any compiler warning under `swift build --build-tests -Xswiftc -warnings-as-errors`.
- Any failure in `SingleBorderEnforcementTests` or dependent test suites.
