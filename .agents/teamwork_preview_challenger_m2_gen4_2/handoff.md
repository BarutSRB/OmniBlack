# Handoff Report — Milestone M2 Adversarial Verification (Challenger 2)

## 1. Observation
- Target Implementation Inspection:
  - File `Sources/OmniUI/HardwareBorderManager.swift`:
    - Lines 9-10: `@MainActor public final class HardwareBorderManager` ensures strict Swift 6 MainActor concurrency isolation.
    - Lines 21-61: `borderWidth`, `rimWidth`, `cornerRadius`, `focusedColor`, `activeColor`, and `unfocusedColor` include `didSet` observers that immediately propagate updates to `activeBorderWindow?.borderView`. Clamping logic (`max(0.5, rimWidth)`, `max(0.0, cornerRadius)`) prevents invalid boundary values.
    - Line 65: `public let singleBorderOnly: Bool = true` is strictly enforced as an immutable constant.
    - Line 80: `public private(set) var activeBorderWindow: HardwareBorderWindow?` guarantees exactly zero background overlay references exist.
    - Lines 156-201: `focusWindow(id:frame:animated:)` reuses existing `activeBorderWindow` across focus shifts (`border.attach(to:frame:)`) preserving singleton pointer identity (`===`). When `id == 0`, `id == nil`, or `isEnabled == false`, it calls `unfocusActiveWindow()`.
    - Lines 224-228: `unfocusActiveWindow()` unconditionally executes `activeBorderWindow?.detach()`, `activeBorderWindow?.orderOut(nil)`, and sets `currentlyFocusedWindowID = nil`.
    - Lines 249-257: `removeAllBorders()` detaches, orders out, closes, and deallocates `activeBorderWindow = nil`.
  - File `Sources/OmniUI/HardwareBorderView.swift`:
    - Lines 22-63: `@MainActor public final class HardwareBorderView: NSView` provides `borderWidth` and `activeColor` computed properties forwarding to `rimWidth` and `focusedColor`.
    - Lines 163-294: `@MainActor public final class HardwareBorderWindow: NSWindow` manages `attach(to:frame:)`, `detach()`, and movement group integration via `OmniBridge_AddWindowToWindowMovementGroup` / `OmniBridge_RemoveWindowFromWindowMovementGroup`.
  - File `Sources/omniblackd/main.swift`:
    - Lines 443-480: Instantiates `HardwareBorderManager` only when enabled, tracking focus with `bm.startTrackingFocus()` and `bm.refreshFocusedWindowFrame()`.
    - Lines 671-679: `compositorLoop.onFrameCommitted` runs on `@Sendable`, dispatching via `Task { @MainActor in ... }` with direct O(1) dictionary lookup on `frames[wid]` where `wid = bm.currentlyFocusedWindowID`.
    - Lines 688-700: `wm.onFocusChanged` dispatches to `@MainActor` calling `bm.focusWindow(id: wid)` when `wid != 0` and `bm.unfocusActiveWindow()` when `wid == 0`.
- Empirical Test Suite Construction & Execution:
  - Created `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift` containing 5 stress tests:
    - `testConcurrentFocusAndUnfocusStress`: 500 interleaved concurrent focus, unfocus, and property mutation operations across 10 detached worker tasks. Result: `passed after 0.346s` — singleton pointer identity (`===`) strictly preserved throughout.
    - `testZeroBackgroundSurfacesAcross100Transitions`: 100 sequential window focus shifts. Result: `passed after 0.201s` — verified at no point is a second `HardwareBorderWindow` instance created; total instances observed in WindowServer is strictly 1.
    - `testConcurrentPropertyMutationAndFocus`: Concurrent multi-threaded mutations of `borderWidth`, `cornerRadius`, and `activeColor` during active focus churn. Result: `passed after 0.050s` — synchronized without crash or race.
    - `testInactiveWindowUpdatesAndInvalidBoundsFallback`: Frame updates for inactive window IDs and zero-dimension fallback. Result: `passed after 0.003s` — active border frame remains intact and uncorrupted.
    - `testLifecycleToggleAndClamping`: Toggling `isEnabled = false` destroys borders immediately and prevents new allocations until re-enabled; negative values clamped. Result: `passed after 0.016s`.
- Build & Test Verification:
  - `swift build --build-tests -Xswiftc -warnings-as-errors`: Exit code 0, 0 warnings, 0 errors in 6.94s.
  - `swift build -c release`: Exit code 0, 0 errors in 9.00s.
  - `swift test`: All 309 tests across 26 suites passed in 6.349s.
  - `swift test --parallel`: All 309 tests across 26 suites passed in 6.280s.

## 2. Logic Chain
1. **Concurrency and Thread Safety**: Strict Swift 6 concurrency mode (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) is satisfied. Both UI classes (`HardwareBorderManager`, `HardwareBorderWindow`, `HardwareBorderView`) are strictly isolated to `@MainActor`. Asynchronous callbacks from the compositor animation loop and live window manager dispatch safely across isolation boundaries using `Task { @MainActor in ... }`.
2. **WindowServer Surface Integrity & Zero Leaks**: Milestone M2 requires strictly zero background border surfaces. Empirically tested across 100 focus transitions and 500 concurrent operations, `activeBorderWindow` is the sole overlay allocated. Pointer equality (`===`) checks confirm that the single border window is reused and repositioned rather than repeatedly destroyed and re-allocated, eliminating WindowServer surface creation latency.
3. **Focus Loss Invariant**: Calling `focusWindow(id: 0)`, `focusWindow(id: nil)`, or `unfocusActiveWindow()` unconditionally detaches the border from the movement group (`OmniBridge_RemoveWindowFromWindowMovementGroup`), executes `orderOut(nil)`, and sets `currentlyFocusedWindowID = nil`. The border window is removed from screen display with zero lingering presence.
4. **Dynamic Theming Property Observers**: Property observers on `borderWidth`, `activeColor`, `focusedColor`, and `cornerRadius` immediately re-render backing `CALayer` attributes (`layer.rimWidth`, `layer.rimColor`, `layer.cornerRadii` or fallback `borderColor`, `borderWidth`, `cornerRadius`) synchronously without daemon restarts. Boundary clamping ensures stability against malformed or negative inputs.
5. **No Regressions**: All 296 pre-existing tests plus 13 new M2 tests (6 worker tests in `SingleBorderEnforcementTests`, 5 challenger tests in `SingleBorderConcurrencyAndLeakStressTests`, and 2 additional challenger tests) pass with 100% success in both serial and parallel execution.

## 3. Caveats
No caveats. All invariants under Milestone M2 — concurrency thread safety, single-window surface integrity, zero background surface leaks, pointer identity preservation across rapid focus churn, orderOut on focus loss, and dynamic property observation — were empirically verified under Swift 6 strict concurrency.

## 4. Conclusion
**VERDICT: APPROVE**

The implementation of Milestone M2 in `HardwareBorderManager.swift`, `HardwareBorderView.swift`, and `Sources/omniblackd/main.swift` fully satisfies all architectural and functional requirements. Concurrency and thread safety are robust, WindowServer surface integrity is strictly maintained, zero background borders exist, and all compiler checks pass with zero warnings.

## 5. Verification Method
To independently reproduce and verify:
```bash
# 1. Compiler diagnostics: verify 0 warnings under Swift 6 strict concurrency
swift build --build-tests -Xswiftc -warnings-as-errors

# 2. Run single border tests (enforcement & adversarial stress suites)
swift test --filter SingleBorder

# 3. Full test suite execution (309/309 tests passing across 26 suites)
swift test

# 4. Parallel stress verification
swift test --parallel

# 5. Production release build
swift build -c release
```
Invalidation conditions:
- Any warning or error emitted with `-Xswiftc -warnings-as-errors`.
- `activeBorderWindow` pointer identity mutating across focus shifts (`===` check failure).
- More than 1 `HardwareBorderWindow` instance existing in memory or WindowServer.
- Any failure in `SingleBorderConcurrencyAndLeakStressTests` or existing suites.
