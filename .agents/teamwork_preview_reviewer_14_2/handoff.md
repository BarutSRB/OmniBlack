# Handoff Report — Independent Review & Adversarial Audit (Milestone 14)

**Agent**: `teamwork_preview_reviewer_14_2` (Reviewer 2, Roles: reviewer, critic)  
**Recipient**: `parent` (`565f5b08-a2b9-4eba-b97b-1ee30c3d883a`)  
**Date**: 2026-09-23  
**Handoff Type**: Hard Handoff (Review Complete)  
**Verdict**: **APPROVE**

---

## 1. Observation

1. **WindowVisualTransform Semantics (R1)**:
   - File: `Sources/OmniCore/WindowVisualTransform.swift:61-198`.
   - Default semantics is `TransformSemantics.relativeToFrame`.
   - In `restingTransform(forPhysicalRect:physicalSize:semantics:)` (lines 204–222), when dimensions match within `1e-6`, it returns `CGAffineTransform.identity`.
   - In `screenTransform(forPresentedRect:physicalRect:physicalSize:semantics:)` (lines 181–198), translation delta is computed as `dx = safePresented.origin.x - safePhysical.origin.x` and `dy = safePresented.origin.y - safePhysical.origin.y`. Scale is concatenated as $S \times T$ via `CGAffineTransform(scaleX: sx, y: sy).concatenating(CGAffineTransform(translationX: tx, y: ty))` in line 122.
   - Verified via `swift test --filter WindowVisualTransformTests` (18/18 passed in 0.059s) and `swift test --filter WindowVisualTransformChallengerTests` (8/8 passed in 0.045s).

2. **Zero Snap-and-Reverse Layout Pipeline (R2)**:
   - File: `Sources/OmniCore/LiveWindowManager.swift:2034-2063`.
   - In `applyLayoutToDisplayWithSolved`, legacy Stages 1 & 2 were completely deleted. Physical window frames are not repositioned before animations begin.
   - For windows where `currentRect != targetRect`, `physics.animateWindow(wid: wid, from: currentRect, to: targetRect)` is registered, leaving the physical frame steady.
   - Presentation during animation is driven purely via `SLSTransactionSetWindowTransform` at 120Hz in `CompositorAnimationLoop.swift:348-407`.
   - On spring settle, `handleWindowSettled(wid:restingFrame:)` (lines 1926–1948) atomically commits `txn.setRestingFrame(..., semantics: .relativeToFrame)`, sets alpha to 1.0, and executes `OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, restingFrame.origin)`.
   - Verified via `swift test --filter ZeroSnapLayoutPipelineChallengerTests` (3/3 passed in 0.040s) and `swift test --filter AnimatedLayoutCommitTests` (7/7 passed in 0.056s).

3. **DisplayLink Concurrency & Deadlock Elimination (R3)**:
   - File: `Sources/OmniCore/LiveWindowManager.swift:415-459`.
   - Created `WindowGeometryCache`, a thread-safe snapshot class with an unfair leaf lock providing `physicalBounds(for:)`, `physicalSize(for:)`, and `activeTiledFrames(for:)`.
   - In `CompositorAnimationLoop.swift:74-86`, coarse lock replaced by `stepLock` (tick serializer), `stateLock` (leaf lock for configuration/caches), and atomic `isRunning` flag.
   - In `step(dt:)` (lines 280–297), `stateLock` is held only to snapshot provider closures and caches (< 100ns), and is released before stepping sub-engines and committing transactions.
   - In `HyprlandPhysicsEngine.swift:386-397` and `WorkspaceSwipeCoordinator.swift:233-238`, completion and settle callbacks are dispatched strictly **after** unlocking.
   - Verified via `swift test --filter DisplayLinkConcurrencyDeadlockTests` (4/4 passed in 0.211s).

4. **Focus Border Anchoring & Natural Gesture Motion (R4)**:
   - File: `Sources/OmniUI/HardwareBorderWindow.swift:31-33`.
   - Added `surfaceFrameCG` converting Cocoa coordinates to CoreGraphics coordinates via `HardwareBorderManager.cocoaToCG`.
   - In `Sources/omniblackd/main.swift:1873-1881`, `borderRealFrame: abw.surfaceFrameCG` is passed to `ActiveBorderTrackInfo`.
   - In `CompositorAnimationLoop.swift:385-406`, the focus border transform is computed via `BorderGeometry.resolve` and batched in the same `SLSTransaction` as the target window.
   - In `main.swift:1566-1571`, `workspaceCoordinator.onSettled` calls `windowManager.switchToWorkspace(destWS, animated: false)`, preventing gesture snap-backs.
   - Verified via `swift test --filter SingleBorderEnforcementTests` (6/6 passed in 0.220s) and `DisplayLinkConcurrencyDeadlockTests.testNaturalGestureDisplacementDirection` (passed).

5. **Untouched Sizing (#3) Boundary**:
   - Inspected `Sources/OmniBridge/ClientResizeBridge.swift`, `Sources/OmniBridge/OmniBridge_ClientResize.*`, and `Sources/OmniCore/ClientResizePipeline.swift`.
   - `git diff` produces 0 lines diff. Sizing files remain completely untouched.

6. **Build & Strict Concurrency Verification**:
   - `swift build`: Exit code 0, 0 warnings, 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
   - `swift build -c release`: Exit code 0, 0 warnings, 0 errors.

---

## 2. Logic Chain

1. **From Observation 1**: WindowServer compositing applies affine matrices relative to the physical server origin ($X_{draw} = X_{phys} + tx$). Therefore, setting $tx = \Delta x = X_{visual} - X_{physical}$ ensures that when $X_{visual} = X_{physical}$, $tx = 0, ty = 0$, guaranteeing identity resting transform and subpixel hit-test alignment. Concatenating scale first ($S \times T$) ensures proper surface-local scaling without double-multiplying translation deltas.
2. **From Observation 2**: Moving a window's physical frame in WindowServer immediately triggers window server redrawing at the new coordinate. Keeping the physical frame fixed at the starting position while the matrix offsets the visual pixels at 120Hz, and updating physical bounds only upon settlement, eliminates all snap-and-reverse artifacts.
3. **From Observation 3**: Mutex cycles require two threads holding Lock 1 while requesting Lock 2. By moving geometry queries to a leaf snapshot cache (`WindowGeometryCache`), DisplayLink ticks never acquire `LiveWindowManager.lock`. By checking an atomic flag in `requestAnimation()`, window lifecycle events never acquire `CompositorAnimationLoop`'s tick lock. By dropping locks before executing settle callbacks, re-entrant deadlocks are impossible.
4. **From Observation 4**: In CoreGraphics, $Y=0$ is at the top of the primary screen; in Cocoa, $Y=0$ is at the bottom. Converting border frame to CoreGraphics coordinates via `cocoaToCG` aligns border window geometry with the target window, eliminating the $\approx -H_{screen}$ translation jump that previously caused borders to fly away to $(0, 0)$.

---

## 3. Caveats

1. **NativeClientResizeChallengerTests Failure**:
   - The test failure in `NativeClientResizeChallengerTests.swift` during full un-filtered `swift test` belongs exclusively to Milestone 3 (Sizing / Zero-AX Issue #3), which was explicitly skipped per user directive. Sizing files were verified untouched.
2. **Multi-Display Coordinate Conversion**:
   - `HardwareBorderManager.cocoaToCG` converts Cocoa coordinates relative to `NSScreen.screens.first?.frame.height`. For multi-monitor setups with differing vertical heights, the primary screen height serves as the authoritative CoreGraphics origin.

---

## 4. Conclusion

The implementation provided by Worker 1 satisfies all requirements of Milestone 14:
- Mathematical correctness of affine transforms in `WindowVisualTransform.swift` (strictly `.identity` at rest, $S \times T$ scale/translation concatenation).
- Elimination of snap-and-reverse layout transitions with steady physical frames during animation.
- Eradication of lock-inversion deadlocks and thread starvation via `WindowGeometryCache` and decoupled locks.
- Solid anchoring of focus borders and natural 1:1 gesture tracking.
- Strict adherence to project boundaries (Sizing #3 untouched) and Swift 6 strict concurrency.
- Zero integrity violations detected.

**Final Verdict**: **APPROVE**

---

## 5. Verification Method

To independently verify this evaluation:

1. **Verify Debug Build**:
   ```bash
   swift build
   ```
   *Expected*: Exit code 0, 0 warnings, 0 errors.

2. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected*: Exit code 0, 0 warnings, 0 errors.

3. **Verify Milestone Test Suites**:
   ```bash
   swift test --filter WindowVisualTransformTests \
              --filter WindowVisualTransformChallengerTests \
              --filter AnimatedLayoutCommitTests \
              --filter ZeroSnapLayoutPipelineChallengerTests \
              --filter Milestone2EmpiricalChallengerTests \
              --filter DisplayLinkConcurrencyDeadlockTests \
              --filter SingleBorderEnforcementTests \
              --filter LiveWindowManagerConcurrencyTests \
              --filter AnimationCurveTests \
              --filter DisplayLinkTimebaseTests
   ```
   *Expected*: 100% tests pass (82/82).

4. **Verify Sizing Boundary Rule**:
   ```bash
   git diff Sources/OmniBridge/ClientResizeBridge.swift Sources/OmniBridge/OmniBridge_ClientResize.* Sources/OmniCore/ClientResizePipeline.swift
   ```
   *Expected*: Zero diff.
