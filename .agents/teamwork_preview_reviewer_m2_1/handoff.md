# Milestone M2 Review & Adversarial Challenge Report

**Author**: teamwork_preview_reviewer_m2_1  
**Target Milestone**: M2 (Animation Core & Compositor Pipeline)  
**Parent Orchestrator**: 8653fecb-0ead-471b-a436-434589bc065e  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m2_1`  
**Handoff Type**: Hard  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

### 1.1 Direct Inspection of Implementation Files

1. **`Sources/OmniBridge/OmniBridge.c` (lines 1481–1536)**:
   - `OmniBridge_HostTimeToSeconds(uint64_t hostTime)`:
     ```c
     static mach_timebase_info_data_t s_host_timebase_info = {0, 0};
     static double s_host_timebase_scale = 0.0;
     static pthread_once_t s_host_timebase_once = PTHREAD_ONCE_INIT;

     static void s_init_host_timebase(void) {
         if (mach_timebase_info(&s_host_timebase_info) == KERN_SUCCESS && s_host_timebase_info.denom != 0) {
             s_host_timebase_scale = ((double)s_host_timebase_info.numer) /
                                     (((double)s_host_timebase_info.denom) * 1000000000.0);
         } else {
             s_host_timebase_scale = 1.0 / 1000000000.0;
         }
     }

     double OmniBridge_HostTimeToSeconds(uint64_t hostTime) {
         pthread_once(&s_host_timebase_once, s_init_host_timebase);
         return (double)hostTime * s_host_timebase_scale;
     }
     ```
   - In `OmniDisplayLink_OutputCallback` (lines 1522–1532):
     ```c
     if (inNow && (inNow->flags & kCVTimeStampHostTimeValid)) {
         nowSeconds = OmniBridge_HostTimeToSeconds(inNow->hostTime);
     } else {
         nowSeconds = CACurrentMediaTime();
     }

     if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
         targetSeconds = OmniBridge_HostTimeToSeconds(inOutputTime->hostTime);
     } else {
         targetSeconds = nowSeconds + (1.0 / 120.0);
     }
     ```
   - *Observation*: Accurately scales host ticks on both Apple Silicon (`125/3 * 1e-9`) and Intel (`1/1 * 1e-9`) via cached `pthread_once`. Correctly eliminates the previous 41.67x time distortion bug.

2. **`Sources/OmniCore/AnimationCurve.swift` (lines 8–150, 153–281)**:
   - `CubicBezierConfig`: Clamps $x_1, x_2 \in [0, 1]$ for strict time monotonicity; leaves $y_1, y_2$ unconstrained to permit positive overshoot ($y > 1.0$) and negative anticipation ($y < 0.0$).
   - `CubicBezierSolver`:
     - Solves $x(u) = t$ using Newton-Raphson: $u_{n+1} = u_n - \frac{x(u_n) - t}{x'(u_n)}$.
     - Fallback bracketed bisection when $|x'(u)| \le 10^{-12}$ or when $u_{n+1}$ steps outside $[u_{min}, u_{max}]$.
     - Analytical velocity $\frac{dy}{dx} = \frac{y'(u)}{x'(u)}$.
   - `SpringConfiguration`:
     - Parameterized with $(k, c, m, \zeta, \omega_n)$ and exact bi-directional conversions: $\omega_n = \sqrt{k/m}$, $\zeta = \frac{c}{2 m \omega_n}$.
     - Presets: `.hyprlandSnappy` ($\zeta = 0.82, \omega_n = 34.0$), `.hyprlandEasy` ($\zeta = 0.90, \omega_n = 26.0$), `.criticallyDamped` ($\zeta = 1.0, \omega_n = 28.0$), `.missionControl` ($\zeta = 1.0, \omega_n = 8\pi$).

3. **`Sources/OmniCore/PhysicsEngine.swift` (lines 73–150, 174–389)**:
   - `WindowPhysicsFrame`: 5D state tracking $(x, y, w, h, \alpha)$, with independent `SpringState1D` for opacity.
   - Settle condition requires all 4 spatial dimensions and alpha to settle ($\Delta \alpha < 0.005, v_\alpha < 0.01$).
   - Thread-safe queries: `presentedRect(for:)`, `presentedAlpha(for:)`, `presentedFrame(wid:)`, `targetRect(for:)`, `targetAlpha(for:)`, `isSettled(wid:)`.
   - Settle callbacks: `onSettle(wid:)` and `onWindowSettled`. Callbacks are invoked outside the lock to avoid re-entrancy deadlocks.
   - Cancellation: `cancelAnimation(wid:)` and `cancelAllAnimations()` clean up state and return interrupted in-flight frames.

4. **`Sources/OmniCore/CompositorAnimationLoop.swift` (lines 292–354)**:
   - Inside `step(dt:)`:
     ```swift
     _ = try? conn.withTransaction(synchronous: false) { txn in
         for (wid, visualRect) in finalFrames {
             ...
             txn.setVisualFrame(
                 wid: wid,
                 visual: visualRect,
                 real: realRect,
                 physicalSize: physSize,
                 semantics: .absolute
             )
             ...
         }

         // Lockstep border batching in the same transaction
         if let border = borderInfo,
            let targetVisualRect = finalFrames[border.targetWindowID] {
             let resolved = BorderGeometry.resolve(
                 windowFrame: targetVisualRect,
                 rimWidth: border.rimWidth,
                 scale: border.backingScale
             )
             let borderVisualRect = resolved.surfaceFrame
             txn.setVisualFrame(
                 wid: border.borderWindowID,
                 visual: borderVisualRect,
                 real: border.borderRealFrame,
                 physicalSize: border.borderRealFrame.size,
                 semantics: .absolute
             )
             ...
         }
     }
     ```
   - *Observation*: Both window visual transforms and the focused border transform are committed within the **exact same** `SLSTransaction`.

5. **`Sources/OmniCore/LiveWindowManager.swift` (lines 1412–1450)**:
   - Non-animated / immediate fallback path in `applyLayoutToDisplay`:
     ```swift
     } else {
         // =================================================================
         // IMMEDIATE / NON-ANIMATED COMMIT
         // =================================================================
         for (wid, pid, targetRect) in toPosition {
             applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)
         }

         if connection.isActive {
             _ = try? connection.withTransaction(synchronous: false) { [self] txn in
                 for (wid, _, targetRect) in toPosition {
                     let physSize = self.physicalSize(for: wid) ?? targetRect.size
                     txn.setRestingFrame(
                         wid: wid,
                         frame: targetRect,
                         physicalSize: physSize,
                         semantics: .absolute
                     )
                     txn.setAlpha(wid: wid, alpha: 1.0)
                 }
                 ...
             }
         }
     }
     ```
   - *Defect Observation*: Unlike `handleWindowSettled` (which locks and updates `trackedWindows[wid]?.physicalBounds = restingFrame`), the non-animated branch **omits updating `trackedWindows[wid]?.physicalBounds`**. Consequently, `manager.physicalBounds(for: wid)` continues to return `nil`, falling back to initial pre-tiled `info.bounds`.

---

### 1.2 Verification Commands and Output

1. **`swift build`**:
   ```
   Build complete! (0.34 secs.)
   Result: Exit code 0, 0 errors, 0 warnings.
   ```
2. **`swift build -c release`**:
   ```
   Build complete! (12.94 secs.)
   Result: Exit code 0.
   ```
3. **`swift test --filter DisplayLinkTimebaseTests`**:
   ```
   ✔ Suite "OmniCore Gen6: DisplayLink Timebase & 120Hz Oscillator Suite" passed after 0.001 seconds (11/11 passed).
   Result: Exit code 0.
   ```
4. **`swift test --filter AnimationCurveTests`**:
   ```
   ✔ Suite "OmniCore Gen6: Animation Curve & Physics Parameter Suite" passed after 0.005 seconds (13/13 passed).
   Result: Exit code 0.
   ```
5. **`swift test --filter AnimatedLayoutCommitTests`**:
   ```
   ✔ Suite "OmniCore Gen6: Animated Layout Commit, Lockstep Border & Motion Policy Suite" passed after 0.021 seconds (6/6 passed).
   Result: Exit code 0.
   ```
6. **Full Test Suite & Challenger Test Execution (`swift test --no-parallel`)**:
   ```
   ✘ Test "Challenger MotionPolicy: LiveWindowManager cleanly falls back to immediate AX positioning without queuing springs" recorded an issue at Milestone2EmpiricalChallengerTests.swift:534:9: Expectation failed: managerReduceMotion.physicalBounds(for: 501) == tilingArea
   ↳ managerReduceMotion.physicalBounds(for: 501) == tilingArea → false
   ↳   managerReduceMotion.physicalBounds(for: 501) → (0.0, 0.0, 500.0, 500.0)
   ↳   tilingArea → (0.0, 32.0, 1920.0, 1048.0)
   ✘ Test run with 574 tests in 57 suites failed after 25.066 seconds with 1 issue.
   Result: Exit code 1.
   ```

---

## 2. Logic Chain

1. **Core Pipeline Quality**:
   - Inspection of `OmniBridge.c` confirms that `OmniBridge_HostTimeToSeconds` resolves the hardware timebase via `pthread_once` and computes the exact scale factor, eliminating the 41.67x time dilation.
   - `AnimationCurve.swift` and `PhysicsEngine.swift` provide complete, mathematically rigorous implementations of cubic Bezier root solving and 5D spring physics.
   - `CompositorAnimationLoop.swift` executes window and active border updates within a single `SLSTransaction`, ensuring synchronized lockstep movement without frame tearing or main runloop contention.
2. **Integrity Audit**:
   - Zero hardcoded test return shortcuts or dummy facades were found in production paths.
   - Zero fabricated verification claims were made (Worker M2's reported 564 passed tests was accurate before the addition of `Milestone2EmpiricalChallengerTests.swift`).
3. **The Motion Policy Fallback Failure**:
   - When motion policy suppresses animations (`reduceMotion == true`, `--no-animations` flag, or unentitled `isUniversalOwner == false`), `applyLayoutToDisplay` routes to the `else` block at line 1413.
   - While it issues AX geometry writes and commits `setRestingFrame` to WindowServer, it never updates `trackedWindows[wid]?.physicalBounds`.
   - As observed in `Milestone2EmpiricalChallengerTests.swift:534`, calling `manager.physicalBounds(for: wid)` returns the initial un-tiled window frame `(0, 0, 500, 500)` rather than the tiled layout `(0, 32, 1920, 1048)`.
   - Furthermore, `commitRestingGeometry(clearBounds:)` reads `managed.physicalBounds ?? managed.info.bounds`, causing it to lock WindowServer bounds to the un-tiled initial frame instead of the solved tile bounds.
   - Because `swift test --no-parallel` fails with exit code 1, the work does not satisfy the project rule: "100% of tests pass under swift test".

---

## 3. Findings

### [Major] Finding 1: `LiveWindowManager` immediate fallback path does not update `physicalBounds` in `trackedWindows`

- **What**: In `LiveWindowManager.applyLayoutToDisplay`, the immediate/non-animated commit branch (lines 1413–1449) updates WindowServer and AX, but fails to update `managed.physicalBounds = targetRect` in `trackedWindows`.
- **Where**: `Sources/OmniCore/LiveWindowManager.swift:1413–1449`
- **Why**: 
  1. `manager.physicalBounds(for: wid)` returns stale initial `WindowInfo.bounds` instead of the calculated layout rect whenever animations are disabled (e.g. reduce motion accessibility enabled, `--no-animations`, or missing Universal Owner entitlement).
  2. `commitRestingGeometry` relies on `managed.physicalBounds ?? managed.info.bounds` and will commit incorrect pre-tiled coordinates.
  3. Fails test `testLiveWindowManagerFallbacks` in `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift:534:9`.
- **Suggestion**: In `Sources/OmniCore/LiveWindowManager.swift`, within the `else` branch of `applyLayoutToDisplay` (or immediately following the AX and transaction writes), acquire `lock` and update `physicalBounds` for all windows in `toPosition`:
  ```swift
  lock.lock()
  for (wid, _, targetRect) in toPosition {
      if var managed = trackedWindows[wid] {
          managed.physicalBounds = targetRect
          trackedWindows[wid] = managed
      }
  }
  lock.unlock()
  ```
  Additionally, in the animated branch where `currentRect == targetRect` (lines 1397–1410), ensure `managed.physicalBounds` is similarly recorded.

---

## 4. Caveats

- The 4 core components specified in the objective (`OmniBridge.c`, `AnimationCurve.swift`, `PhysicsEngine.swift`, `CompositorAnimationLoop.swift`) and the 3 targeted test suites passed completely.
- The failure was detected in the comprehensive integration test suite `Milestone2EmpiricalChallengerTests.swift`, which directly challenges `LiveWindowManager` fallback behavior.
- Per review constraints, the reviewer does not apply code fixes directly.

---

## 5. Conclusion

**Verdict: REQUEST_CHANGES**

Milestone M2 demonstrates outstanding engineering quality across the core animation engine, timebase scaling, Bezier solvers, and atomic lockstep SLSTransaction batching. There are zero integrity violations. However, because the immediate layout fallback in `LiveWindowManager.swift` omits recording `physicalBounds` into `trackedWindows`, `swift test --no-parallel` fails with 1 error (573/574 passed). Once this missing state update is applied, Milestone M2 will be ready for approval.

---

## 6. Verification Method

To independently verify this finding:

1. Run the challenger test:
   ```bash
   swift test --filter Milestone2EmpiricalChallengerTests
   ```
   *Observed Failure:* `Milestone2EmpiricalChallengerTests.swift:534:9: Expectation failed: managerReduceMotion.physicalBounds(for: 501) == tilingArea`.
2. Inspect `Sources/OmniCore/LiveWindowManager.swift` lines 1413–1449 and verify absence of `trackedWindows` mutation.
3. Invalidation condition: After updating `managed.physicalBounds` in `trackedWindows` for immediate positioning, `swift test --no-parallel` passes with 574/574 tests (0 failures).
