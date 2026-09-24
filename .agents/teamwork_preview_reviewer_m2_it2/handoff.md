# Milestone M2 Iteration 2 Review & Adversarial Challenge Report

**Author**: teamwork_preview_reviewer_m2_it2  
**Target Milestone**: M2 (Animation Core & Compositor Pipeline — Feedback Re-Review)  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m2_it2`  
**Handoff Type**: Hard  
**Verdict**: **APPROVE**

---

## 1. Observation

### 1.1 Direct Inspection of Implementation and Regression Fixes

1. **`Sources/OmniCore/LiveWindowManager.swift` (lines 1234–1259)**:
   - In `applyPhysicalFrame`:
     ```swift
     applyAXGeometry(wid: wid, pid: owningPID, targetBounds: targetBounds)

     lock.lock()
     if var managed = trackedWindows[wid] {
         managed.physicalBounds = targetBounds
         trackedWindows[wid] = managed
     }
     lock.unlock()
     ```
   - *Observation*: Direct calls to `applyPhysicalFrame` now explicitly record `managed.physicalBounds = targetBounds` into `trackedWindows` under `lock`.

2. **`Sources/OmniCore/LiveWindowManager.swift` (lines 1404–1423)**:
   - In `applyLayoutToDisplay`, within the animated Stage 4 branch when the window is stationary (`currentRect == targetRect`):
     ```swift
     } else {
         // Window is already at target: commit resting frame directly
         let physSize = self.physicalSize(for: wid) ?? targetRect.size
         _ = try? connection.withTransaction(synchronous: false) { txn in
             txn.setRestingFrame(
                 wid: wid,
                 frame: targetRect,
                 physicalSize: physSize,
                 semantics: .absolute
             )
             txn.setAlpha(wid: wid, alpha: 1.0)
         }
         lock.lock()
         if var managed = trackedWindows[wid] {
             managed.physicalBounds = targetRect
             trackedWindows[wid] = managed
         }
         lock.unlock()
     }
     ```
   - *Observation*: Windows that are already at their target bounds now immediately persist `managed.physicalBounds = targetRect` under `lock` rather than skipping state update.

3. **`Sources/OmniCore/LiveWindowManager.swift` (lines 1426–1441)**:
   - In `applyLayoutToDisplay`, within the immediate / non-animated fallback branch:
     ```swift
     // =================================================================
     // IMMEDIATE / NON-ANIMATED COMMIT
     // =================================================================
     for (wid, pid, targetRect) in toPosition {
         applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)
     }

     lock.lock()
     for (wid, _, targetRect) in toPosition {
         if var managed = trackedWindows[wid] {
             managed.physicalBounds = targetRect
             trackedWindows[wid] = managed
         }
     }
     lock.unlock()
     ```
   - *Observation*: In non-animated mode (`reduceMotion == true`, `--no-animations`, or unentitled Universal Owner fallback), all windows in `toPosition` have their `physicalBounds` updated under `lock`, resolving the previous defect where `manager.physicalBounds(for: wid)` returned stale un-tiled initial frames.

4. **`Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift` (lines 505–587)**:
   - In `testLiveWindowManagerFallbacks`:
     - Verifies `reduceMotion = true`: `#expect(managerReduceMotion.physicalBounds(for: 501) == tilingArea)`
     - Verifies `noAnimationsFlag = true`: `#expect(managerNoAnim.physicalBounds(for: 502) == solvedNoAnim[502])`
     - Verifies `isUniversalOwner = false`: `#expect(managerUnentitled.physicalBounds(for: 503) == solvedUnentitled[503])`
   - *Observation*: All fallback permutations assert exact matching against solved layout rects.

5. **`Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift` (lines 278–341)**:
   - In `testImmediateAndCurrentRectPhysicalBoundsTracking`:
     - Exercises single window creation with `reduceMotion = true` (`#expect(manager.physicalBounds(for: 801) == tilingArea)`).
     - Exercises multi-window layout split and re-apply when windows are already at target.
     - Exercises animated mode (`animated: true`) re-apply where `currentRect == targetRect` in Stage 4 (`#expect(animatedManager.physicalBounds(for: 803) == tilingArea)`).
   - *Observation*: Explicit regression test comprehensively covers both immediate and stationary branches.

---

### 1.2 Direct Inspection of Verification Commands and Tool Outputs

1. **`swift build`**:
   ```
   Building for debugging...
   Build complete! (0.48 secs.)
   Result: Exit code 0, 0 warnings, 0 errors under Swift 6 strict concurrency checks.
   ```

2. **`swift test --filter Milestone2EmpiricalChallengerTests`**:
   ```
   ◇ Suite "OmniCore Gen6 Challenger: Lockstep Border Tracking & Compositor Batching" (4/4 passed)
   ◇ Suite "OmniCore Gen6 Challenger: MotionPolicy Permutations & Immediate Fallback" (1/1 passed)
   ◇ Suite "OmniCore Gen6 Challenger: Zero-Snap Layout Transition Pipeline" (3/3 passed)
   ◇ Suite "OmniCore Gen6 Challenger: On-Demand DisplayLink Lifecycle & Idle Settling" (2/2 passed)
   ✔ Test run with 10 tests in 4 suites passed after 0.027 seconds.
   Result: Exit code 0, 0 failures.
   ```

3. **`swift test --filter AnimatedLayoutCommitTests`**:
   ```
   ◇ Suite "OmniCore Gen6: Animated Layout Commit, Lockstep Border & Motion Policy Suite" (7/7 passed)
   ✔ Test run with 7 tests in 1 suite passed after 0.032 seconds.
   Result: Exit code 0, 0 failures.
   ```

4. **`swift test --filter DisplayLinkTimebaseTests`**:
   ```
   ✔ Suite "OmniCore Gen6: DisplayLink Timebase & 120Hz Oscillator Suite" passed after 0.001 seconds (11/11 passed).
   Result: Exit code 0, 0 failures.
   ```

5. **`swift test --filter AnimationCurveTests`**:
   ```
   ✔ Suite "OmniCore Gen6: Animation Curve & Physics Parameter Suite" passed after 0.005 seconds (13/13 passed).
   Result: Exit code 0, 0 failures.
   ```

6. **`swift test --filter AnimationAndPhysicsChallengerTests`**:
   ```
   ✔ Suite "OmniCore Gen6 Challenger: Spring Dynamics & 120Hz Settling Oracles" (6/6 passed)
   ✔ Suite "OmniCore Gen6 Challenger: Cubic Bezier Solver Boundaries & Adversarial Oracles" (5/5 passed)
   ✔ Suite "OmniCore Gen6 Challenger: OmniBridge HostTimeToSeconds Hardware Timebase & Drift" (4/4 passed)
   ✔ Test run with 15 tests in 3 suites passed after 0.007 seconds.
   Result: Exit code 0, 0 failures.
   ```

7. **`swift test --no-parallel` (Full Test Suite)**:
   ```
   ✔ Test run with 590 tests in 60 suites passed after 25.728 seconds.
   Result: Exit code 0, 0 failures, 0 regressions across all 590 unit, integration, and challenger tests.
   ```

8. **`swift build -c release`**:
   ```
   Building for production...
   Build complete! (12.78 secs.)
   Result: Exit code 0, 0 warnings, 0 errors.
   ```

9. **`swift run omniblackd --check-env`**:
   ```
   Hardware Rims API: AVAILABLE (CALayer.rimColor)
   Result: Exit code 0.
   ```

10. **`swift run omniblackd --probe-primitives`**:
    ```
    [PASS] Step 1: Translation(-500, -300) (83 µs)
    [PASS] Step 2: Concat(Translation(-500, -300), Scale(2, 2)) (29 µs)
    [PASS] Step 3: RestingTransform Invariant & Baseline Restoration (26 µs)
    Resting Invariant Check: PASSED (Translation != .identity)
    Overall Status: ALL PRIMITIVE TESTS PASSED
    Result: Exit code 0.
    ```

---

## 2. Logic Chain

1. **Resolution of the Single Regression in Reviewer M2 1's Report**:
   - In Iteration 1, the immediate fallback path in `LiveWindowManager.applyLayoutToDisplay` called `applyAXGeometry` and submitted WindowServer resting frames, but failed to update `trackedWindows[wid]?.physicalBounds`.
   - In Iteration 2, Worker M2 it2 introduced explicit `lock.lock()` / `lock.unlock()` blocks updating `managed.physicalBounds = targetRect` in all three remaining paths:
     1. Direct `applyPhysicalFrame`: `managed.physicalBounds = targetBounds` (line 1247).
     2. Stationary branch (`currentRect == targetRect`) in animated mode: `managed.physicalBounds = targetRect` (line 1418).
     3. Immediate / non-animated fallback branch: `managed.physicalBounds = targetRect` for each window in `toPosition` (line 1436).
   - Together with the existing Stage 4 settle handler `handleWindowSettled`, every code path through `LiveWindowManager` that commits layout bounds now maintains synchronized, accurate `physicalBounds` in `trackedWindows`.
2. **Resting Geometry Invariant Restored**:
   - Because `commitRestingGeometry` calculates `managed.physicalBounds ?? managed.info.bounds`, the accurate persistence of `physicalBounds` ensures that daemon startup, reload, and shutdown routines always commit the solved layout frames rather than stale un-tiled initial coordinates.
3. **Integrity and Adversarial Verification**:
   - Zero hardcoded test return shortcuts or dummy facades exist in `Sources/` (searched for test IDs, verified real calculations).
   - Zero stubs remain in production targets.
   - All state mutations are protected by `NSRecursiveLock`, avoiding race conditions or re-entrancy deadlocks.
   - Concurrency compliance under Swift 6 strict mode is preserved with zero warnings.
   - All 590 tests pass cleanly without regressions.

---

## 3. Caveats

- In headless test execution where WindowServer connection is mocked or unentitled, `WindowServerConnection.current` operations and `OmniBridge_CopyWindowAXElement` return early without crashing, while internal layout engine, physics state, and `trackedWindows` bounds tracking operate authentically.
- No other caveats.

---

## 4. Conclusion

**Verdict: APPROVE**

Milestone M2 (Animation Core & Compositor Pipeline) has successfully passed all review criteria:
1. The hardware timebase scaling in `OmniBridge.c` accurately converts Mach ticks to seconds via `pthread_once` and `mach_timebase_info`, eliminating time distortion.
2. The animation and physics engines (`AnimationCurve.swift`, `PhysicsEngine.swift`) provide complete, mathematically rigorous implementations of cubic Bezier solvers and 5D spring physics.
3. `CompositorAnimationLoop.swift` batches window visual transforms and the active border transform into a single atomic `SLSTransaction` on each display link tick.
4. `LiveWindowManager.swift` implements the 4-stage zero-snap pipeline and now accurately tracks `physicalBounds` under lock across all immediate, animated, and stationary layout branches.
5. All 590 tests across 60 suites pass under `swift test --no-parallel` with zero errors, zero warnings, and clean release builds.

---

## 5. Verification Method

To independently verify this report:

1. **Build Verification**:
   ```bash
   swift build
   swift build -c release
   ```
   *Expected*: Exit code 0, 0 warnings.

2. **Challenger & Regression Tests**:
   ```bash
   swift test --filter Milestone2EmpiricalChallengerTests
   swift test --filter AnimatedLayoutCommitTests
   ```
   *Expected*: All 17 tests across 5 suites pass.

3. **Full Test Suite Execution**:
   ```bash
   swift test --no-parallel
   ```
   *Expected*: 590/590 tests pass in 60 suites.

4. **Hardware Environment & Primitives Validation**:
   ```bash
   swift run omniblackd --check-env
   swift run omniblackd --probe-primitives
   ```
   *Expected*: "Resting Invariant Check: PASSED", "Overall Status: ALL PRIMITIVE TESTS PASSED".

5. **Code Inspection**:
   - Check `Sources/OmniCore/LiveWindowManager.swift` lines 1245–1250, 1416–1422, and 1433–1440 to confirm `managed.physicalBounds` is recorded under `lock`.
