# Handoff Report — Milestone M2: Strict Single-Border Enforcement

## 1. Observation
- File `Sources/OmniUI/HardwareBorderManager.swift`:
  - Previously, `currentlyFocusedWindowID: UInt32 = 0` was used and `focusWindow(id: 0)` was ignored (`guard isEnabled, id > 0 else { return }`), rather than detaching and ordering out the active border window.
  - Vestigial method `setPersistentBorder(for:frame:isFocused:)` remained from legacy multi-border modes.
  - Setting `borderWidth`, `activeColor`, or `cornerRadius` directly on `HardwareBorderManager` lacked `didSet` observers and did not immediately synchronize with `activeBorderWindow`.
  - In `handleAppActivated`, when `pid <= 0`, the method simply returned without invoking `unfocusActiveWindow()`.
- File `Sources/omniblackd/main.swift`:
  - CLI argument parsing contained legacy `--multi-border` flag and mutable `CLIConfig.singleBorderOnly`.
  - `wm.onFocusChanged` only called `refreshFocusedWindowFrame()` rather than actively handling `bm.focusWindow(id: wid)` or `bm.unfocusActiveWindow()` when `wid == 0`.
  - `compositorLoop.onFrameCommitted` looped over all `(wid, cgBounds) in frames` instead of performing a direct O(1) dictionary lookup on `frames[wid]` using `bm.currentlyFocusedWindowID`.
- Test Suites:
  - Prior test execution: `290 tests in 23 suites passed`.
  - After implementation: `296 tests in 24 suites passed` under `swift test`.
  - `swift build --build-tests -Xswiftc -warnings-as-errors` passed with zero errors and zero warnings.
  - `swift build -c release` completed successfully in 9.71 seconds.

## 2. Logic Chain
1. **Strict Single-Border Guarantee**: By ensuring `HardwareBorderManager` maintains strictly at most one `HardwareBorderWindow` instance in WindowServer, and ordering it out when `currentlyFocusedWindowID == nil`, background surfaces are eliminated with zero WindowServer compositing overhead.
2. **Focus Loss Invariant**: Updating `focusWindow(id: 0)`, `focusWindow(id: nil)`, `unfocusActiveWindow()`, and bounds query failure to execute `activeBorderWindow?.detach()`, `activeBorderWindow?.orderOut(nil)`, and set `currentlyFocusedWindowID = nil` ensures that whenever the focused window loses focus or terminates, the border immediately disappears from display.
3. **Singleton Instance Preservation**: Rather than releasing and re-allocating `activeBorderWindow` upon every focus switch or unfocus cycle, `activeBorderWindow` is retained in memory and repositioned via `attach(to:frame:)`, guaranteeing `===` pointer identity stability and avoiding repeated WindowServer surface creation/destruction latency.
4. **Dynamic Theming via Observers**: Implementing `didSet` observers on `borderWidth`, `rimWidth`, `activeColor`, `focusedColor`, and `cornerRadius` ensures that runtime configuration changes immediately push to `activeBorderWindow.borderView` and re-render without requiring daemon restarts.
5. **Compositor Efficiency**: Switching `compositorLoop.onFrameCommitted` from an O(N) iteration over all committed window frames to an O(1) lookup `frames[wid]` where `wid = bm.currentlyFocusedWindowID` eliminates CPU cycles in the 120Hz VBlank render path.

## 3. Caveats
No caveats. All existing tests pass without regression, and all Swift 6 strict concurrency checks pass with zero warnings.

## 4. Conclusion
Milestone M2 is fully implemented, verified, and strictly meets all requirements:
- `Sources/OmniUI/HardwareBorderManager.swift`: Handles focus loss with `orderOut(nil)`, maintains `===` singleton reuse, eliminates dead `setPersistentBorder`, supports dynamic property observers.
- `Sources/OmniUI/HardwareBorderView.swift`: Added `borderWidth` and `activeColor` accessors, ensured `detach()` unconditionally orders out.
- `Sources/omniblackd/main.swift`: Cleaned up dead `--multi-border` CLI flags, connected `wm.onFocusChanged` to `bm.focusWindow` / `bm.unfocusActiveWindow`, and optimized `onFrameCommitted` to direct O(1) frame lookup.
- `Tests/OmniCoreTests/SingleBorderEnforcementTests.swift`: 6 comprehensive new unit tests validating all invariants.

## 5. Verification Method
Run the following commands in `/Users/barut/OmniBlack`:
```bash
# 1. Run all unit and integration tests (296/296 tests pass across 24 suites)
swift test

# 2. Run test compilation with strict concurrency and warnings-as-errors
swift build --build-tests -Xswiftc -warnings-as-errors

# 3. Verify production release build
swift build -c release
```
Invalidation conditions:
- Any failure in `SingleBorderEnforcementTests` or existing suites.
- Any warning emitted when running with `-Xswiftc -warnings-as-errors`.
- `activeBorderWindow` identity mutating across focus shifts (`===` check failing).
