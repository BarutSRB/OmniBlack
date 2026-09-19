# Handoff Report — Reviewer 1 (Milestone M1 Iteration 3)

## 1. Observation

### Verification of Assigned Fixes

#### A. Focus Protection in `Sources/OmniCore/LiveWindowManager.swift` (Lines 746–753)
Inspection of `handleWindowCreated`:
```swift
744:         applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
745: 
746:         let tree = engine.tree(for: managed.workspaceID)
747:         if let leaf = tree.root?.findNode(for: window.id), leaf.isTabbed, leaf.windowID != window.id {
748:             // Inactive tab update — do not steal focus or fire onFocusChanged
749:         } else {
750:             focusedWindowID = window.id
751:             onFocusChanged?(window.id, managed.ownerName, window.title)
752:         }
753:     }
```
- The unconditional `focusedWindowID = window.id` before insertion was removed.
- Updates to existing inactive tabs (`leaf.isTabbed && leaf.windowID != window.id`) leave `focusedWindowID` untouched and suppress `onFocusChanged`.
- New windows, active tabs, and non-tabbed tiled/floating windows continue to update `focusedWindowID` and fire `onFocusChanged`.
- Verified under `TabContainerAdversarialTests`: `✔ Test "Challenger Concurrency: Rapid concurrent background window updates on inactive tabs do not induce deadlocks or race conditions" passed after 0.461 seconds.`

#### B. Compiler & Build Verification
1. `swift build --build-tests -Xswiftc -warnings-as-errors`:
```
Build complete! (5.10 secs.)
Exit code: 0 (0 warnings, 0 errors under Swift 6 strict concurrency)
```
2. `swift build -c release`:
```
Building for production...
Build complete! (9.24 secs.)
Exit code: 0
```

#### C. Full Test Suite Execution (`swift test`)
Across 5 consecutive full-suite test runs of all 290 tests in 23 suites:
- **Run 1**: Failed with 1 issue in `WatchdogSupervisorBackoffTests.swift:97:9`:
  ```
  ✘ Test "Watchdog: Wall-Clock Scaled Backoff Timing Progression (0.05s -> 0.10s -> 0.20s)" recorded an issue at WatchdogSupervisorBackoffTests.swift:97:9: Expectation failed: s2 > s1
  ↳ Attempt 2 delay must exceed Attempt 1 delay
  ↳ s2 > s1 → false
  ↳   s2 → 0.108880708
  ↳   s1 → 0.131758958
  ```
- **Run 2**: Failed with 3 issues in `WatchdogSupervisorAdversarialTests.swift`:
  ```
  [EMPIRICAL BACKOFF CURVE TELEMETRY]
  - Attempt 1 (target 0.040s): 0.0407s
  - Attempt 2 (target 0.080s): 0.1821s (growth ratio: 4.47x)
  - Attempt 3 (target 0.160s, cap): 0.1605s (growth ratio: 0.88x)
  - Attempt 4 (target 0.160s, cap): 0.1627s (plateau ratio: 1.01x)
  - Attempt 5 (target 0.160s, cap): 0.1670s (plateau ratio: 1.03x)
  ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:91:9: Expectation failed: d2 >= 0.075 && d2 <= 0.180
  ↳ Attempt 2 duration (0.18206150000000001s) out of range [0.075, 0.180]
  ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:98:9: Expectation failed: d3 > d2
  ↳ Attempt 3 (0.16050604200000002s) must exceed Attempt 2 (0.18206150000000001s)
  ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:102:9: Expectation failed: ratio21 >= 1.05 && ratio21 <= 3.5
  ↳ Ratio d2/d1 (4.4688635247913595) should show growth near 2.0x
  ```
- **Run 3**: Failed with 4 issues across BOTH `WatchdogSupervisorAdversarialTests` and `WatchdogSupervisorBackoffTests`:
  ```
  - Attempt 1 (target 0.040s): 0.0426s
  - Attempt 2 (target 0.080s): 0.2324s (growth ratio: 5.46x)
  - Attempt 3 (target 0.160s, cap): 0.1612s (growth ratio: 0.69x)
  ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:91:9: Expectation failed: d2 >= 0.075 && d2 <= 0.180
  ✘ Suite "OmniCore Milestone 3: Watchdog Supervisor Exponential Backoff & Fault Resilience Tests" failed after 2.233 seconds with 1 issue.
  ```
- **Run 4**: Passed (290 tests in 23 suites in 2.807s).
- **Run 5**: Passed (290 tests in 23 suites in 2.785s).

---

## 2. Logic Chain

1. **Focus Protection Logic**:
   - `LiveWindowManager.handleWindowCreated` correctly inspects `tree.root?.findNode(for: window.id)`.
   - If the window is a member of `leaf.tabbedWindows` and is NOT the active tab (`leaf.windowID != window.id`), focus reassignment and callback dispatch are safely bypassed.
   - This change satisfies Requirement R1 and eliminates inactive tab focus stealing.

2. **Root Cause of Flaky Test Failures**:
   - Swift Testing executes test suites concurrently across a shared thread pool.
   - In `WatchdogSupervisorAdversarialTests.swift:60`:
     ```swift
     if observedDelays.count == restarts && observedDelays[0] <= 0.120 && observedDelays[1] > observedDelays[0] {
         break
     }
     ```
     When thread pool contention delays Attempt 2 to e.g. `0.182s` or `0.232s`, this `if` statement evaluates to `true` (since `observedDelays[0] <= 0.120` and `observedDelays[1] > observedDelays[0]`). The loop breaks on Trial 1 instead of continuing to Trial 2 or 3! Subsequently, lines 91 (`d2 <= 0.180`), 98 (`d3 > d2`), and 102 (`ratio21 <= 3.5`) fail. The retry loop has a logical flaw because its early exit criteria do not check whether Attempt 2 is within the validity bounds expected by downstream assertions.
   - In `WatchdogSupervisorBackoffTests.swift:70-104`:
     `testWatchdogScaledBackoffTimingProgression` has no multi-trial retry or warm-up. When all 23 suites launch simultaneously, cold-start thread scheduling occasionally delays Attempt 1 (target 0.05s) to `0.131s`. Attempt 2 completes in `0.108s`, causing `#expect(s2 > s1)` to fail.

3. **Integrity & Concurrency Assessment**:
   - No hardcoded test results, facade stubs, or shortcuts were found.
   - Both test suites use genuine wall-clock measurements via `ContinuousClock` on real `Task.sleep` delays.
   - Strict concurrency compliance is maintained across all targets with 0 warnings.

4. **Verdict Justification**:
   - Although the production implementation in `LiveWindowManager.swift` is completely correct, Dispatch Criterion 2 explicitly requires: "Full test suite passes (290/290 tests across 23 suites)."
   - Because `swift test` fails 60% of the time under parallel multi-suite execution, the test suite is not stable.
   - Therefore, the verdict must be `REQUEST_CHANGES` to fix the test retry conditions.

---

## 3. Caveats

- In isolated execution (`swift test --filter WatchdogSupervisorAdversarialTests` and `swift test --filter WatchdogSupervisorBackoffTests`), both test suites pass 100% of the time. The timing jitter only manifests under full-suite concurrent load.
- No changes to production source code in `Sources/` are needed; only the test loop bounds in `Tests/` require adjustment.

---

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

### Findings

#### [Major] Finding 1: Premature Loop Breakout in `WatchdogSupervisorAdversarialTests.swift`
- **Location**: `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift:60`
- **Why**: The loop condition `observedDelays[0] <= 0.120 && observedDelays[1] > observedDelays[0]` breaks out of the 3-trial retry loop even when `observedDelays[1]` exceeds the 0.180s assertion ceiling (observed at 0.182s and 0.232s). This bypasses trials 2 and 3 and triggers false-positive test failures on lines 91, 98, and 102.
- **Suggestion**: Ensure the breakout condition requires all progression criteria to be satisfied before breaking:
  ```swift
  if observedDelays.count == restarts &&
     observedDelays[0] >= 0.035 && observedDelays[0] <= 0.120 &&
     observedDelays[1] >= 0.075 && observedDelays[1] <= 0.180 &&
     observedDelays[2] > observedDelays[1] {
      break
  }
  ```

#### [Major] Finding 2: Unshielded Empirical Timing in `WatchdogSupervisorBackoffTests.swift`
- **Location**: `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift:70-104`
- **Why**: `testWatchdogScaledBackoffTimingProgression` contains no warm-up or multi-trial retry. Thread pool initialization delay causes Attempt 1 (0.05s nominal) to take 0.131s, exceeding Attempt 2 (0.108s) and failing `#expect(s2 > s1)`.
- **Suggestion**: Add a warm-up task sleep / spawn or wrap the test in a 2-trial loop matching `WatchdogSupervisorAdversarialTests`.

---

## 5. Verification Method

1. Run full test suite multiple times under parallel load:
   ```bash
   for i in {1..5}; do swift test || echo "Run $i FAILED"; done
   ```
   *Expected output after fix*: All 5 runs pass 290/290 tests with 0 failures.
2. Verify strict concurrency:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected output*: 0 warnings, 0 errors.
3. Verify release build:
   ```bash
   swift build -c release
   ```
   *Expected output*: Exit code 0.
