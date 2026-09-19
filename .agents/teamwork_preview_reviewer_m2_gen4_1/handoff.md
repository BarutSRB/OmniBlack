# Handoff Report — Milestone M2 Review: Strict Single-Border Enforcement

## Review Summary
**Verdict**: APPROVE

## 1. Observation
- Tool execution commands and results:
  - `swift test`:
    ```
    ✔ Suite "OmniCore Milestone M2: Strict Single-Border Enforcement Tests" passed
    ✔ Test run with 296 tests in 24 suites passed after 2.842 seconds.
    ```
  - `swift build --build-tests -Xswiftc -warnings-as-errors`:
    ```
    Build complete! (0.52 secs.)
    Exit code: 0, Warnings: 0, Errors: 0
    ```
  - `swift build -c release`:
    ```
    Build complete! (8.85 secs.)
    Exit code: 0, Warnings: 0, Errors: 0
    ```
- Source Inspection (`Sources/OmniUI/HardwareBorderManager.swift`):
  - Line 65: `public let singleBorderOnly: Bool = true` is strictly enforced as an immutable constant.
  - Lines 70-76: Legacy dictionary `managedBorders` and method `setPersistentBorder` are completely removed from `HardwareBorderManager` (verified across repository via ripgrep).
  - Lines 80-83: Manager maintains strictly a single instance property `public private(set) var activeBorderWindow: HardwareBorderWindow?` and `public private(set) var currentlyFocusedWindowID: UInt32? = nil`.
  - Lines 156-173: `focusWindow(id:frame:animated:)` accepts `UInt32?`. When `id` is `nil` or `0` or window bounds cannot be resolved, it immediately executes `unfocusActiveWindow()` and returns.
  - Lines 176-190: Singleton instance of `HardwareBorderWindow` is retained in memory and reused via `attach(to:frame:)`, avoiding repeated window surface allocations.
  - Lines 224-228: `unfocusActiveWindow()` explicitly calls `activeBorderWindow?.detach()`, `activeBorderWindow?.orderOut(nil)`, and sets `currentlyFocusedWindowID = nil`.
  - Lines 21-61: Dynamic property observers on `cornerRadius`, `rimWidth`, `borderWidth`, `focusedColor`, `activeColor`, and `unfocusedColor` forward immediately to `activeBorderWindow?.borderView` with lower-bound clamping (`max(0.0, ...)`, `max(0.5, ...)`).
  - Lines 358-390: `handleAppActivated` verifies frontmost window PID; if `pid <= 0` or no layer 0 window is found, it calls `unfocusActiveWindow()`.
- Source Inspection (`Sources/OmniUI/HardwareBorderView.swift`):
  - Lines 234-261: `attach` checks `if isAttached && targetWindowID != targetWID { detach() }`, re-parents via `CGSAddWindowToWindowMovementGroup`, and orders `.above` relative to the target window.
  - Lines 264-274: `detach()` calls `OmniBridge_RemoveWindowFromWindowMovementGroup` and invokes `self.orderOut(nil)`.
- Source Inspection (`Sources/omniblackd/main.swift`):
  - Legacy `--multi-border` CLI flag removed.
  - Lines 671-678: `compositorLoop.onFrameCommitted` executes direct O(1) dictionary lookup `frames[wid]` where `wid = bm.currentlyFocusedWindowID`, replacing O(N) iteration.
  - Lines 688-698: `wm.onFocusChanged` correctly dispatches `bm.focusWindow(id: wid)` for `wid != 0`, and `bm.unfocusActiveWindow()` for `wid == 0`.
- Test Inspection (`Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`):
  - Lines 16-59: `testSingletonInstanceReuseAcrossRapidFocusChurn` verifies `===` pointer identity across 50 rapid focus switches and post-unfocus re-attachment.
  - Lines 63-120: `testOrderOutOnFocusLoss` verifies `focusWindow(id: 0)`, `focusWindow(id: nil)`, `unfocusActiveWindow()`, `unfocusWindow(id:)`, and invalid window IDs.
  - Lines 124-159: `testZeroBackgroundSurfacesGuarantee` validates zero background border surfaces.
  - Lines 163-202: `testLiveWindowManagerFocusChangedIntegration` verifies `LiveWindowManager` focus pipeline.
  - Lines 206-248: `testDynamicPropertyObservers` verifies dynamic theming and clamping.
  - Lines 252-281: `testManagerTeardownAndRecreation` verifies lazy re-allocation after `removeAllBorders()`.

## 2. Logic Chain
1. **R2 Requirement Alignment**:
   - ORIGINAL_REQUEST.md Milestone M2 specifies:
     - Enforce `singleBorderOnly = true`.
     - Remove legacy multi-border tracking dictionaries and paths creating borders for unfocused windows.
     - Exactly one `HardwareBorderWindow` exists in WindowServer, tracking the focused window; orders out on focus loss.
   - Observation confirms that `singleBorderOnly` is an immutable `let` constant, `managedBorders` is 100% removed, and `activeBorderWindow` is the sole border window reference.
2. **Focus Loss Invariant**:
   - `focusWindow(id: 0)`, `focusWindow(id: nil)`, bounds query failure, and `unfocusActiveWindow()` all invoke `activeBorderWindow?.detach()`, `activeBorderWindow?.orderOut(nil)`, and reset `currentlyFocusedWindowID = nil`.
   - `HardwareBorderWindow.detach()` additionally invokes `OmniBridge_RemoveWindowFromWindowMovementGroup` and `orderOut(nil)`.
   - Thus, whenever a window loses focus, closes, or is unmanaged, no visible or invisible border surface remains composited in WindowServer.
3. **Compositor Efficiency & Performance**:
   - Reusing the single `HardwareBorderWindow` instance (`===` pointer stability) across focus shifts eliminates the latency and WindowServer overhead of destroying and recreating window surfaces at 120Hz.
   - Replacing the loop in `onFrameCommitted` with an O(1) single-key lookup `frames[wid]` ensures VBlank frame commits do not waste CPU cycles on unfocused windows.
4. **Swift 6 Strict Concurrency**:
   - `HardwareBorderManager`, `HardwareBorderView`, and `HardwareBorderWindow` are properly isolated to `@MainActor`.
   - Closures bridging async tasks in `main.swift` wrap calls in `Task { @MainActor in ... }`.
   - Verified with `-Xswiftc -warnings-as-errors` with 0 warnings emitted.
5. **No Integrity Violations**:
   - No hardcoded test stubs or dummy outputs.
   - No mock implementations in `Sources/`.
   - All tests run genuine assertions against real WindowServer / CoreGraphics abstractions.

## 3. Caveats
No caveats. All requirements of Milestone M2 are verified. All 296 unit/integration tests pass, and both debug and release builds compile cleanly.

## 4. Conclusion
Milestone M2 (Strict Single-Border Enforcement) is fully verified, robust against edge cases, and compliant with all project constraints.
**Verdict**: **APPROVE**

## 5. Verification Method
Run the following commands in `/Users/barut/OmniBlack`:
```bash
# 1. Run all unit and integration tests (296 tests across 24 suites must pass)
swift test

# 2. Strict concurrency build with warnings-as-errors
swift build --build-tests -Xswiftc -warnings-as-errors

# 3. Production release build
swift build -c release
```

Invalidation conditions:
- Any test failure in `SingleBorderEnforcementTests` or dependent suites.
- Any compiler warning emitted when building with `-Xswiftc -warnings-as-errors`.
- Any creation of multiple `HardwareBorderWindow` surfaces in WindowServer for background windows.
