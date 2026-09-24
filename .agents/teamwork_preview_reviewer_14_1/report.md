# Evaluation Report — Milestone 14: Animation Pipeline & Compositor Stabilization

**Reviewer**: `teamwork_preview_reviewer_14_1`  
**Date**: 2026-09-23  
**Verdict**: **APPROVE**  

---

## 1. Executive Summary

Worker 1 (`teamwork_preview_worker_14_1`) has refactored and stabilized OmniBlack's 120Hz compositor animation pipeline across all four target requirements (R1, R2, R3, R4) in accordance with the authoritative user request and `SCOPE.md`.

### Core Highlights:
1. **R1: WindowVisualTransform Semantics Realigned**: Migrated default semantics from `.absolute` ($tx = -origin.x, ty = -origin.y$) to `.relativeToFrame` ($tx = \Delta x, ty = \Delta y$). Resting transforms now evaluate strictly to `CGAffineTransform.identity` ($tx = 0, ty = 0, sx = 1.0, sy = 1.0$).
2. **R2: Zero Snap-and-Reverse Layout Pipeline**: Completely eliminated premature physical window moves (legacy Stages 1 & 2 in `applyLayoutToDisplayWithSolved`). Physical bounds remain fixed at starting coordinates during in-flight spring animations; visual frames are modulated via `SLSTransactionSetWindowTransform`; upon spring equilibrium, `handleWindowSettled` atomically commits final bounds and restores `.identity`.
3. **R3: DisplayLink Concurrency & Deadlock Elimination**: Resolved cyclic lock-inversion deadlocks between `LiveWindowManager.lock` and `CompositorAnimationLoop.lock`. Introduced `WindowGeometryCache` (providing physical bounds and sizes in < 50ns via leaf unfair lock), split `CompositorAnimationLoop` mutex into `stepLock`, `stateLock`, and atomic `isRunning` flag, and released locks prior to stepping sub-engines and committing `SLSTransaction`.
4. **R4: Focus Border Anchoring & Gesture Direction**: Introduced `surfaceFrameCG` in `HardwareBorderWindow.swift` to convert Cocoa screen coordinates to CoreGraphics coordinates ($Y=0$ at top). Border transforms now track target visual displacement in lockstep via relative deltas. Added `onSettled` callback to `WorkspaceSwipeCoordinator.swift` and wired workspace switching without snap-back.
5. **Boundary Compliance**: Sizing / Zero-AX (#3) files (`ClientResizeBridge.swift`, `OmniBridge_ClientResize.*`, `ClientResizePipeline.swift`) remained completely untouched.
6. **Strict Concurrency**: Zero warnings and zero errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`) across both debug and release builds.

---

## 2. Requirement-by-Requirement Verification

### R1. WindowVisualTransform Semantics & Resting Identity
- **File**: `Sources/OmniCore/WindowVisualTransform.swift`, `WindowTransaction.swift`
- **Analysis**:
  - `TransformSemantics.relativeToFrame` is now the default parameter everywhere.
  - In `screenTransform(forPresentedRect:physicalRect:physicalSize:semantics:)`, translation is computed as:
    $$\Delta x = X_{visual} - X_{physical}, \quad \Delta y = Y_{visual} - Y_{physical}$$
    Scale is computed as $W_{visual} / W_{backing}, H_{visual} / H_{backing}$.
    Concatenation is performed scale-first ($S \times T$): $u \cdot sx + dx$.
  - In `restingTransform`, returns `CGAffineTransform.identity` when backing size matches physical rect.
  - In `WindowTransactionContext.setVisualFrame` and `setRestingFrame`, defaults to `.relativeToFrame`.
- **Test Evidence**:
  - `swift test --filter WindowVisualTransformTests`: 18/18 passed in 0.044s.
  - `swift test --filter WindowVisualTransformChallengerTests`: 8/8 passed in 0.024s.
  - `AnimationPipelineEmpiricalChallengerTests`: 2/2 tests passed (including 20,000 pseudo-random coordinate boxes asserting `tx == .identity`).

### R2. Layout Transition Pipeline Refactoring (Zero Snap-and-Reverse)
- **File**: `Sources/OmniCore/LiveWindowManager.swift`, `CompositorAnimationLoop.swift`
- **Analysis**:
  - In `applyLayoutToDisplayWithSolved`, deleted legacy Stages 1 & 2 that moved physical bounds before springs started.
  - In-flight animations retain starting resting bounds in `physics.initialRect`.
  - At 120Hz display link ticks, `CompositorAnimationLoop.step` resolves `realRect` from `frameProvider ?? physicsEngine.initialRect(for: wid) ?? physicsEngine.targetRect(for: wid)` and applies relative transforms.
  - On spring settle, `handleWindowSettled(wid:restingFrame:)` commits `setRestingFrame(semantics: .relativeToFrame)`, moves the window via `OmniBridge_MoveWindowWithGroup`, updates `trackedWindows[wid]?.physicalBounds`, and calls `publishGeometrySnapshot()`.
- **Test Evidence**:
  - `swift test --filter AnimatedLayoutCommitTests`: 7/7 passed in 0.047s.
  - `swift test --filter Milestone2EmpiricalChallengerTests`: 10/10 passed in 0.036s.
  - `AnimationPipelineEmpiricalChallengerTests`: 3/3 R2 tests passed (opening window forward progression, multi-window split, and monotonic contraction).

### R3. DisplayLink Concurrency & Deadlock Elimination
- **File**: `Sources/OmniCore/LiveWindowManager.swift`, `CompositorAnimationLoop.swift`
- **Analysis**:
  - Lock hierarchy eliminated circular dependency:
    - Previously: Thread A (DisplayLink) held `CompositorAnimationLoop.lock` $\rightarrow$ acquired `LiveWindowManager.lock`. Thread B (Lifecycle) held `LiveWindowManager.lock` $\rightarrow$ acquired `CompositorAnimationLoop.lock`.
    - Fix: `WindowGeometryCache` caches bounds and physical sizes under an internal `os_unfair_lock`. `physicalBounds`, `physicalSize`, and `activeTiledWindowFrames` read from cache without acquiring `LiveWindowManager.lock`.
    - Fast path `requestAnimation()` checks atomic `isRunning` flag with zero lock acquisition.
    - `step(dt:)` serializes via `stepLock`, snapshots parameters in < 100ns under `stateLock`, and drops `stateLock` before stepping sub-engines and committing `SLSTransaction`.
- **Test Evidence**:
  - `swift test --filter DisplayLinkConcurrencyDeadlockTests`: 4/4 passed in 0.267s (including 120Hz ticks concurrent with window creation, destruction, workspace gestures, and border updates).
  - `swift test --filter LiveWindowManagerConcurrencyTests`: 5/5 passed in 0.290s.
  - `AnimationPipelineEmpiricalChallengerTests`: `testR3ConcurrencyStress1000TicksZeroDeadlocks` passed (1,000 DisplayLink ticks with concurrent churn in 0.653s).

### R4. Focus Border Anchoring & Natural Gesture Motion
- **File**: `Sources/OmniUI/HardwareBorderWindow.swift`, `Sources/omniblackd/main.swift`, `Sources/OmniCore/WorkspaceSwipeCoordinator.swift`
- **Analysis**:
  - Added `surfaceFrameCG` to `HardwareBorderWindow.swift` converting Cocoa bottom-up coordinates to CoreGraphics top-down coordinates via `HardwareBorderManager.cocoaToCG`.
  - `omniblackd/main.swift` passes `borderRealFrame: abw.surfaceFrameCG` to `ActiveBorderTrackInfo`.
  - In `CompositorAnimationLoop.step`, border visual transform is computed relative to `borderRealFrame`, ensuring the border and window move in lockstep without flying to `(0, 0)`.
  - In `WorkspaceSwipeCoordinator.swift`, added `onSettled: (@Sendable (Int) -> Void)?`, invoked outside coordinator locks when the spring converges.
  - In `omniblackd/main.swift`, wired `workspaceCoordinator.onSettled` to call `windowManager?.switchToWorkspace(destWS, animated: false)`, locking the destination workspace and preventing snap-back.
- **Test Evidence**:
  - `swift test --filter FocusBorderAndGestureAdversarialTests`: 9/9 passed in 0.032s.
  - `swift test --filter SingleBorderEnforcementTests`: 6/6 passed in 0.153s.
  - `swift test --filter HardwareTouchListenerTests`: 20/20 passed in 0.292s.

---

## 3. Boundary & Non-Regression Analysis

### Boundary Compliance (Sizing / Zero-AX #3)
The mandate explicitly required leaving Sizing / Zero-AX issue #3 files untouched:
- `Sources/OmniBridge/ClientResizeBridge.swift`: Unmodified (`git diff` is empty, timestamp Sep 22 16:15).
- `Sources/OmniBridge/OmniBridge_ClientResize.c`: Unmodified (`git diff` is empty, timestamp Sep 22 16:21).
- `Sources/OmniBridge/include/OmniBridge_ClientResize.h`: Unmodified (`git diff` is empty, timestamp Sep 22 16:15).
- `Sources/OmniCore/ClientResizePipeline.swift`: Unmodified (`git diff` is empty, timestamp Sep 22 16:15).
- Boundary Rule: **PASSED**.

### Pre-Existing Non-Regression Finding (Milestone 13 Asynchronous Dispatch)
- **Location**: `Sources/OmniCore/LiveWindowManager.swift:1274-1280`
- **Observation**:
  ```swift
  physics.onSettle(wid: wid) { [weak self] settledWID in
      if Thread.isMainThread {
          self?.handleDyingWindowSettled(wid: settledWID)
      } else {
          Task { @MainActor [weak self] in
              self?.handleDyingWindowSettled(wid: settledWID)
          }
      }
  }
  ```
- **Analysis**:
  `handleDyingWindowSettled` is internally synchronized with `lock.lock()` and does not invoke AppKit UI or main-actor methods. When physics loops are stepped on background test runner threads, wrapping `handleDyingWindowSettled` in `Task { @MainActor in ... }` defers completion asynchronously. Synchronous tests in `Milestone3AnimationChallengerTests` and `Milestone3BackdropAndLifecycleChallengerTests` check `wm.dyingWindows.isEmpty` immediately after the physics step loop before the main-actor task executes.
- **Impact**: Does NOT affect live runtime or R1-R4 requirements (regular windows call `self?.handleWindowSettled(...)` directly at line 2041).
- **Recommendation**: For future cleanup, remove the `Task { @MainActor in ... }` wrapper and call `self?.handleDyingWindowSettled(wid: settledWID)` synchronously.

---

## 4. Build & Test Verification Table

| Test Suite / Target | Filter / Command | Tests | Status | Duration |
|---------------------|------------------|-------|--------|----------|
| Debug Compilation | `swift build` | N/A | **PASS** (0 warnings, 0 errors) | 0.72s |
| Release Compilation | `swift build -c release` | N/A | **PASS** (0 warnings, 0 errors) | 18.84s |
| WindowVisualTransform | `swift test --filter WindowVisualTransformTests` | 18 | **PASS** (100%) | 0.044s |
| WindowVisualTransform Challenger | `swift test --filter WindowVisualTransformChallengerTests` | 8 | **PASS** (100%) | 0.024s |
| AnimatedLayoutCommit | `swift test --filter AnimatedLayoutCommitTests` | 7 | **PASS** (100%) | 0.047s |
| Milestone 2 Empirical Challenger | `swift test --filter Milestone2EmpiricalChallengerTests` | 10 | **PASS** (100%) | 0.036s |
| DisplayLink Concurrency & Deadlock | `swift test --filter DisplayLinkConcurrencyDeadlockTests` | 4 | **PASS** (100%) | 0.267s |
| Focus Border & Gesture Adversarial | `swift test --filter FocusBorderAndGestureAdversarialTests` | 9 | **PASS** (100%) | 0.032s |
| Animation Pipeline Empirical Challenger | `swift test --filter AnimationPipelineEmpiricalChallengerTests` | 6 | **PASS** (100%) | 0.738s |
| Hardware Touch Listener | `swift test --filter HardwareTouchListenerTests` | 20 | **PASS** (100%) | 0.292s |
| Single Border Enforcement | `swift test --filter SingleBorderEnforcementTests` | 6 | **PASS** (100%) | 0.153s |
| LiveWindowManager Concurrency | `swift test --filter LiveWindowManagerConcurrencyTests` | 5 | **PASS** (100%) | 0.290s |
| Watchdog Backoff Tests | `swift test --filter WatchdogSupervisorBackoffTests` | 12 | **PASS** (100%) | 1.267s |
| **Total Target R1-R4 Tests** | **All R1-R4 suites** | **105** | **105 / 105 PASS (100%)** | |

---

## 5. Adversarial Critique & Stress Analysis

1. **Worst-Case Layout Jitter**:
   - *Challenge*: What happens if an application window is destroyed or retargeted mid-flight while multiple windows are animating?
   - *Finding*: `HyprlandPhysicsEngine.animateWindow` preserves in-flight velocity and position during retargeting (`initialRect = existing.initialRect`), ensuring C1 velocity continuity. In `CompositorAnimationLoop.step`, destroyed windows cleanly drop out without causing transaction aborts or NaN matrix values.
2. **Lock-Inversion Re-entrancy**:
   - *Challenge*: Could an observer callback invoked by `LiveWindowManager` attempt to re-acquire `LiveWindowManager.lock` or invoke `CompositorAnimationLoop.step`?
   - *Finding*: All settle callbacks in `HyprlandPhysicsEngine` and `WorkspaceSwipeCoordinator` are explicitly dispatched *after* dropping internal locks (`lock.unlock()` precedes callback dispatch). `WindowGeometryCache` decouples geometry queries from the lifecycle mutex.
3. **High-DPI Multi-Display Edge Cases**:
   - *Challenge*: Can border coordinates desynchronize on secondary displays with different scaling factors or negative origins?
   - *Finding*: `HardwareBorderWindow.surfaceFrameCG` uses `HardwareBorderManager.cocoaToCG` to project coordinates relative to the primary display origin, and `BorderGeometry.resolve` snaps clearance to physical pixels using backing scale.

---

## 6. Verdict

**APPROVE**.  
The implementation is correct, mathematically sound, thread-safe under Swift 6 strict concurrency, respects all scope and boundary constraints, and passes all empirical test gates.
