# Milestone M3 Challenger Report: Animation Styles & Unmapping Exit Physics Pipeline

**Verdict**: `APPROVE`

---

## 1. Observation

1. **Closest Edge Vector Calculation & Edge Case Hardening**:
   - `Sources/OmniCore/AnimationStyle.swift`:
     - Line 232: `WindowAnimationGeometry.resolveDirection` implements Manhattan perpendicular distance resolution with fallback to safe default monitor bounds `CGRect(x: 0, y: 0, width: 1920, height: 1080)` on empty display rects.
     - Lines 250-258: Deterministic tie-breaking priority order: `bottom -> left -> right -> top`.
     - Lines 262-282: `WindowAnimationGeometry.edgeOffsetRect` calculates strictly offscreen projected coordinates for `.top`, `.bottom`, `.left`, and `.right`.
     - Lines 384-397: `WindowAnimationGeometry.sanitize` guarantees finite positive rects (`w >= 1.0, h >= 1.0`) and clamped alphas in `[0.0, 1.0]`, neutralizing `NaN` and `+infinity`.

2. **Unmapping Exit Physics Pipeline & Mass-Destruction Bursts**:
   - `Sources/OmniCore/LiveWindowManager.swift`:
     - Lines 968-1046: `handleWindowDestroyed(wid:workspaceID:animated:)` removes windows immediately from `trackedWindows`, `windowClassificationCache`, and layout engines (`engine.remove`, `niriEngine.removeWindow`), permitting immediate, glitch-free retiling of surviving windows while placing departing windows into `dyingWindows[wid]`.
     - Lines 1022-1033: Registers animated 5D physics exit curves via `physicsEngine.animateWindow` and `physics.onSettle(wid:)`.
     - Lines 1548-1563: `handleDyingWindowSettled(wid:)` atomically removes the dying window from `dyingWindows`, executes an atomic `WindowTransaction` with `txn.order(wid: wid, mode: .out)`, `txn.clearLockedBounds(wid: wid)`, and `txn.setAlpha(wid: wid, alpha: 0.0)`, and triggers `onDyingWindowSettled?(wid)`.

3. **Dying Window Resurrection Mid-Flight**:
   - `Sources/OmniCore/LiveWindowManager.swift`:
     - Lines 810-814: In `handleWindowCreated`, if `dyingWindows[window.id] != nil`, it immediately executes:
       ```swift
       dyingWindows.removeValue(forKey: window.id)
       physicsEngine?.cancelAnimation(wid: window.id)
       ```
     - Line 1553: In `handleDyingWindowSettled`, `guard dying != nil else { return }` ensures that if a window was resurrected before settling, the settlement hook aborts and does NOT order out the resurrected window.

4. **Empirical Verification Suite**:
   - Created `Tests/OmniCoreTests/Milestone3AnimationChallengerTests.swift` containing 13 empirical stress tests:
     - `testScreenCenterTieBreaking`: Verified deterministic `.bottom` priority for 4-way and 2-way ties.
     - `testMultiMonitorCrossDisplaySpanning`: Verified offscreen projection for windows straddling multi-monitor seams and secondary monitors with negative origin (`x = -2560, y = -1440`).
     - `testZeroAndNegativeMonitorDimensions`: Verified resilience under `CGRect.zero`, negative dimensions, and `NaN`/`Inf` inputs.
     - `testRandomizedOffscreenProjectionInvariant`: 100-sample randomized oracle verifying zero visual overlap (`overlapArea == 0.0`) on offscreen exit.
     - `testAllAnimationStylesEntranceAndExitGeometry`: Verified geometry invariants for `.popin`, `.slide`, `.slideFade`, `.fade`, and `.gnomed`.
     - `testMassDestructionBurst100Windows`: 100 simultaneous window destructions stepped to completion; exactly 100 settle callbacks fired, 0 memory/state leaks.
     - `testInterleavedDestructionDuringInFlightExit`: 40 windows destroyed in two staggered waves during active physics steps.
     - `testDyingWindowResurrectionMidFlight`: Window destroyed, stepped 5 ticks into exit, resurrected via `handleWindowCreated`; verified exit cancelled, settle hook aborted, window live in layout engine.
     - `testRapidCycleResurrectionAndSubsequentDestruction`: Rapid Destroy -> Resurrect -> Destroy -> Settle cycle verified.
     - `testMassResurrectionUnderBurst`: 50-window burst with 25 windows resurrected halfway through; exactly 25 non-resurrected windows settled, 25 resurrected remained active.
     - `testPhysicalBoundsDyingLifecycle`: Verified `physicalBounds(for:)` returns restingFrame during dying and `nil` on settle.
     - `testImmediateDestructionBypassesDyingQueue`: Verified `animated: false` bypasses dying queue directly.
     - `testLayoutSwitchDuringDyingWindows`: Verified switching layout to `.ribbon` during dying exit does not contaminate Niri ribbon.

5. **Tool Invocations & Commands Executed**:
   - `swift test --filter Milestone3AnimationChallengerTests`: 13/13 tests passed in 0.722s.
   - `swift test --filter Animation`: 60/60 tests passed across 14 suites in 0.727s.
   - `swift build -c release`: Build complete (16.65s) with 0 errors and 0 warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

---

## 2. Logic Chain

1. **Closest Edge Vector Robustness**:
   - Observations 1 & 4 show that `WindowAnimationGeometry` handles center ties predictably using Manhattan perpendicular distances with `.bottom` priority.
   - For windows spanning multiple displays, the perpendicular distance to the boundary correctly directs the window toward the nearest display edge, and `edgeOffsetRect` projects the frame entirely offscreen (verified by the 100-sample randomized oracle having 0.0 overlap area).
   - In degenerate scenarios (`CGRect.zero`, negative sizes, `NaN`/`Inf`), the safe fallback display bounds and `sanitize()` methods sanitize geometries into positive, non-empty rectangles with valid alpha in `[0.0, 1.0]`.

2. **Unmapping Exit Physics Pipeline Integrity**:
   - Observations 2 & 4 confirm that under a rapid burst of 100 simultaneous window destructions, `LiveWindowManager` instantly detaches windows from active layout tracking (so remaining windows retile without delay) and moves all 100 windows into `dyingWindows`.
   - Analytical stepping of the physics engine advances each window along its exit trajectory until equilibrium is reached.
   - As each spring settles, `handleDyingWindowSettled` purges the window from `dyingWindows` and triggers atomic order-out.
   - The test verified that all 100 windows settled with zero leaked entries in `dyingWindows`, `trackedWindows`, or `activeFrames`.

3. **Dying Window Resurrection**:
   - Observations 3 & 4 demonstrate that when a dying window is re-created while in-flight, `handleWindowCreated` immediately purges it from `dyingWindows` and calls `physicsEngine.cancelAnimation(wid:)`.
   - Because `dyingWindows.removeValue(forKey: wid)` returns `nil` when the settle callback fires later, `handleDyingWindowSettled` safely aborts without ordering out or modifying the resurrected window.
   - Mass burst testing with 50% resurrection verified that only the non-resurrected windows were finalized, while resurrected windows remained active in the layout tree.

4. **Zero Ghost Surfaces & Exact Order Out**:
   - Observations 2, 4, and 5 confirm that all window order-outs and alpha clears (`txn.order(wid: wid, mode: .out)`, `txn.clearLockedBounds`, `txn.setAlpha(0.0)`) are committed atomically within `connection.withTransaction`.
   - `physicalBounds(for:)` continues to provide the valid resting frame while a window is in mid-exit, preventing race conditions with inspectors, and returns `nil` once settled.

---

## 3. Caveats

- **WindowServer Display Hardware**: Tests run in an automated testing environment where private WindowServer transactions execute via `OmniBridge` without a physical 120Hz display link attached. Actual hardware display link pacing is verified via `DisplayLinkTimebaseTests` and `CompositorAnimationLoop` benchmarks.
- **No other caveats**: All requirements of Features 12 and 13 have been empirically verified with rigorous stress testing.

---

## 4. Conclusion

Milestone M3 (Features 12 and 13: Animation Styles & Unmapping Exit Physics Pipeline) is **FULLY VERIFIED AND HARDENED**.
The implementation exhibits robust mathematical stability across edge cases, handles mass-destruction bursts cleanly without leaking surfaces or state, guarantees safe window resurrection, and strictly enforces zero ghost surfaces in WindowServer.

**Final Verdict**: `APPROVE`.

---

## 5. Verification Method

To independently verify this report:

```bash
# 1. Run the Milestone 3 Animation Challenger stress test suite
swift test --filter Milestone3AnimationChallengerTests

# 2. Run all animation and physics test suites
swift test --filter Animation

# 3. Verify strict Swift 6 release build
swift build -c release
```
