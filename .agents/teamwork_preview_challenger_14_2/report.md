# Empirical Adversarial Challenge Report: R4 (Focus Border Anchoring & Natural Gesture Motion)

**Agent**: `teamwork_preview_challenger_14_2` (Challenger 2)  
**Parent Agent**: `teamwork_preview_orchestrator_14` (`565f5b08-a2b9-4eba-b97b-1ee30c3d883a`)  
**Date**: 2026-09-23  
**Status**: COMPLETE  
**Verdict**: `APPROVE`

---

## 1. Executive & Challenge Summary

**Overall Risk Assessment**: **LOW**

An exhaustive, adversarial verification and stress testing audit was conducted against OmniBlack's implementation of requirement **R4 (Focus Border Anchoring & Natural Gesture Motion)**.

Prior to Worker 1's refactoring, the pipeline suffered from three major behavioral pathologies:
1. **Focus Border Window Fly-Away to (0, 0)**: Inverted `.absolute` transform semantics forced border window translations of $tx = -B_{origin.x}, ty = -B_{origin.y}$, causing border panels in WindowServer to collapse to the top-left screen origin $(0, 0)$ whenever animated. Additionally, a mismatch between Cocoa coordinates (origin bottom-left) and CoreGraphics coordinates (origin top-left) induced severe vertical offset errors.
2. **Inverted or Disconnected Multi-Touch Trackpad Swipes**: Trackpad swipe deltas were previously decoupled or inverted in the compositor pipeline, failing to displace windows in natural 1:1 synchronization with the user's fingers.
3. **Workspace Swipe Transition Snap-Backs**: Workspace spring transitions settled without committing the target space in the window manager (`switchToWorkspace`), causing the display to snap back to the initial workspace upon gesture completion.

### Empirical Audit Outcomes
- **Focus Border Continuous Tracking**: Verified across 60 consecutive 120Hz display link animation ticks (`FocusBorderAndGestureAdversarialTests.testFocusBorderContinuouslyAnchoredDuringAnimation`). Active focus border window coordinates ($tx, ty, sx, sy$) track the target window visual rect with sub-millipoint precision ($< 10^{-3}$ pt) and stay within physical pixel snapping limits ($\le 0.5$ physical pixel), completely eliminating the $(0, 0)$ fly-away defect.
- **Natural 1:1 Gesture Displacement**: Verified for both Niri ribbons (`testRibbonSwipe1to1FingerTracking`) and workspaces (`testWorkspaceSwipeDisplacementDirectionAndMatrixCommit`). Positive horizontal swipe deltas produce positive visual displacements and committed affine matrix translations ($tx = +\Delta x$), while negative deltas produce negative displacements ($tx = -\Delta x$), tracking fingers 1:1 without drift or sign inversion.
- **Non-Reverting Workspace Transitions**: Verified across high-velocity flicks (`testWorkspaceTransitionSettlesToNextWorkspaceWithoutSnapBack`) and $>50\%$ travel threshold drags (`testWorkspaceTransitionSettlesToPreviousWorkspaceWithoutSnapBack`). In both scenarios, the spring transition settles cleanly to the target workspace, triggers `workspaceCoordinator.onSettled`, and transitions `windowManager.switchToWorkspace(destWS, animated: false)` permanently without snapping back.
- **Interrupted Lifecycle & In-Flight Catch-and-Drag**: Verified that sudden focus border teardown or target window destruction mid-flight executes safely without crashes (`testFocusBorderInterruptedLifecycleMidAnimation`), and in-flight settling transitions can be interrupted and reversed without coordinate jumps (`testWorkspaceTransitionInterruptedCatchAndDrag`).

---

## 2. Adversarial Challenges & Invariant Stress Tests

### Challenge 1: Border Coordinate Drift Under Multi-Axis Spring Animation
- **Assumption Challenged**: Border coordinates might drift, lag behind the window, or diverge under simultaneous scaling and translational spring oscillations.
- **Attack Scenario**: Subjected a target window to a coupled slide and spring oscillation from $(100, 150, 600, 400)$ to $(750, 350, 800, 550)$ over 60 ticks at 120Hz. Recorded every atomic `CompositorCommitRecord` emitted by `CompositorAnimationLoop.step`.
- **Observed Result**:
  - Border transform translation $tx, ty$ strictly matched expected relative deltas: $|tx - \Delta x| < 10^{-3}$ pt.
  - Border scale $sx, sy$ strictly matched relative size ratios: $|sx - (W_{v} / W_{phys})| < 10^{-3}$.
  - Computed distance to broken absolute semantics ($tx = -X_{v}$) exceeded $10.0$ pt across all ticks, demonstrating 0% incidence of the $(0, 0)$ collapse bug.
  - **Verdict**: PASS.

### Challenge 2: Natural Gesture Direction and Matrix Sign Under Trackpad Swipes
- **Assumption Challenged**: Multi-touch trackpad delta accumulation might invert signs when converting from normalized hardware contacts to window server affine matrices.
- **Attack Scenario**: Fed positive ($+250.0$ pt) and negative ($-400.0$ pt) swipe deltas into `WorkspaceSwipeCoordinator` and `CompositorAnimationLoop`. Queried the resulting `CompositorCommitRecord.windowTransforms`.
- **Observed Result**:
  - Positive delta $+250.0$ pt produced visual rect $X_{v} = X_{phys} + 250.0$ and affine transform matrix $tx = +250.0$ pt (zero sign inversion).
  - Subsequent negative delta produced visual rect $X_{v} = X_{phys} - 150.0$ and affine transform matrix $tx = -150.0$ pt.
  - Feeding arbitrary sequences of micro-deltas into `RibbonSwipeCoordinator` demonstrated exact 1:1 displacement fidelity without drift ($\Delta \text{offset} / \Delta x \equiv 1.000000$).
  - **Verdict**: PASS.

### Challenge 3: Workspace Transition Settle Invariant (Zero Snap-Back)
- **Assumption Challenged**: Upon spring convergence, the coordinator might revert `currentOffset` to $0.0$ before the window manager adopts the new workspace, causing an unwanted snap-back artifact.
- **Attack Scenario**:
  1. Triggered a leftward swipe with release velocity $v_0 = -300$ pt/s (exceeding the $150$ pt/s flick threshold).
  2. Triggered a rightward swipe with $600$ pt displacement (exceeding the $50\%$ display width threshold).
  3. Stepped the coordinator simulation until `isSettled == true`.
- **Observed Result**:
  - Case 1: Settled cleanly to `destWS = 2`, `onSettled` fired with parameter `2`, active workspace updated to `2`, resting offset reached $0.0$. Zero snap-back to workspace 1.
  - Case 2: Settled cleanly to `destWS = 2` (from workspace 3), `onSettled` fired with parameter `2`, active workspace updated to `2`, resting offset reached $0.0$. Zero snap-back to workspace 3.
  - Case 3: Incomplete low-velocity swipe ($100$ pt displacement, $v_0 = 0$) properly snapped back to workspace 2.
  - **Verdict**: PASS.

### Challenge 4: Mid-Animation Interruptions & Catch-and-Drag
- **Assumption Challenged**: Clearing the active focus border or catching a moving workspace in mid-flight could cause null pointer dereferences, divide-by-zero singularities, or visual teleportation.
- **Attack Scenario**:
  1. Mid-flight border removal: Invoked `loop.clearActiveBorder()` while a spring animation was active on tick 10, then continued stepping for 20 ticks.
  2. Catch-and-drag: Allowed a workspace settling spring to move from $-700$ pt toward $-1000$ pt for 10 ticks, then triggered `swipeBegan()` and reversed drag direction by $+300$ pt.
- **Observed Result**:
  - Mid-flight border clearing executed cleanly with zero crashes or exceptions; subsequent ticks stepped normal window physics without error.
  - Catch-and-drag sampled the instantaneous position and velocity from `spring.evaluate(at: elapsed)` with sub-microsecond precision ($|\Delta x| < 10^{-4}$ pt), resuming interactive tracking with zero visual discontinuity.
  - **Verdict**: PASS.

---

## 3. Stress Test Results Summary

| Suite / Test Target | Tests | Passed | Failed | Duration | Assessment |
|---------------------|-------|--------|--------|----------|------------|
| `FocusBorderAndGestureAdversarialTests` | 9 | 9 | 0 | 0.030s | PASS |
| `SingleBorderEnforcementTests` | 6 | 6 | 0 | 0.160s | PASS |
| `RibbonSwipeCoordinatorTests` | 8 | 8 | 0 | 0.001s | PASS |
| `Milestone2GestureChallengerTests` | 8 | 8 | 0 | 0.006s | PASS |
| `DisplayLinkConcurrencyDeadlockTests` | 4 | 4 | 0 | 0.245s | PASS |
| **Total R4 Empirical Gate** | **35** | **35** | **0** | **0.442s** | **100% PASS** |

### Build Integrity & Concurrency Verification
- `swift build`: **0 warnings, 0 errors** (0.80s).
- `swift build -c release`: **0 warnings, 0 errors** (19.98s).
- Boundary check (`git diff Sources/OmniBridge/ClientResizeBridge.swift Sources/OmniBridge/OmniBridge_ClientResize.* Sources/OmniCore/ClientResizePipeline.swift`): **0 diff (Completely Untouched)**.

---

## 4. Unchallenged Areas

- **Native Client Resize Issue #3**: Untouched by design per authoritative user instructions. Client resize pipeline and AX bypass mechanisms are handled independently in Issue #3 and remain segregated from this compositor stabilization milestone.

---

## 5. Final Recommendation

Requirement **R4 (Focus Border Anchoring & Natural Gesture Motion)** is thoroughly verified, robust against adversarial kinematics and concurrency stress, and mathematically sound.

**Verdict**: **APPROVE**
