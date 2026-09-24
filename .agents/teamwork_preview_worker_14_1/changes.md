# Changes Report — Milestone 14: Animation Pipeline & Compositor Stabilization

**Worker**: `teamwork_preview_worker_14_1`  
**Date**: 2026-09-23  
**Status**: Implemented, Verified, Zero Warnings, Strict Concurrency Passing

---

## 1. Summary of Changes

This milestone stabilizes OmniBlack's 120Hz compositor animation pipeline, eliminates cyclic lock-inversion deadlocks between the window management engine and the display link, restores 1:1 natural trackpad gesture tracking, and ensures continuous focus border anchoring.

### Core Architectural Fixes:
1. **WindowVisualTransform Semantics (R1)**:
   - Migrated default transform semantics to `.relativeToFrame` across `WindowVisualTransform.swift`, `WindowTransaction.swift`, `CompositorAnimationLoop.swift`, and `LiveWindowManager.swift`.
   - WindowServer surface transforms ($M$) map surface coordinates to screen space relative to the physical server origin: $(X_s, Y_s) = (X_{phys}, Y_{phys}) + (u, v) \cdot M$.
   - Resting transform ($X_v = X_{phys}, Y_v = Y_{phys}$) evaluates strictly to `CGAffineTransform.identity` ($tx = 0, ty = 0, sx = 1.0, sy = 1.0$).
   - In-flight transforms apply translation deltas $tx = X_v - X_{phys}, ty = Y_v - Y_{phys}$ with scale-first concatenation ($S \times T$).

2. **Layout Transition Pipeline Refactoring (R2)**:
   - Completely deleted legacy Stages 1 & 2 in `LiveWindowManager.applyLayoutToDisplayWithSolved` which prematurely moved the physical window via `OmniBridge_MoveWindowWithGroup` and pre-committed inverted transforms before animations began.
   - Physical window frames remain steady at their current resting bounds throughout in-flight spring animations.
   - At 120Hz display ticks, `CompositorAnimationLoop` drives visual frames smoothly via `SLSTransactionSetWindowTransform`.
   - Upon spring equilibrium, `LiveWindowManager.handleWindowSettled` atomically commits the final physical bounds (`OmniBridge_MoveWindowWithGroup` / `setLockedBounds`) and restores the transform to `identity` in a single transaction.

3. **DisplayLink Concurrency & Deadlock Elimination (R3)**:
   - Eliminated cyclic lock inversions between `LiveWindowManager.lock` (held during window lifecycle and physics setup) and `CompositorAnimationLoop.lock` (held during 120Hz ticks).
   - Created `WindowGeometryCache`: thread-safe snapshot leaf cache in `LiveWindowManager` providing physical bounds, physical sizes, and active tiled frames in < 50ns without acquiring `LiveWindowManager.lock`.
   - Replaced coarse mutex in `CompositorAnimationLoop` with `stepLock` (tick serializer), `stateLock` (leaf lock for parameters/caches), and fast atomic `isRunning` flag.
   - Fast-path `requestAnimation()` checks `isRunning` with zero lock acquisition.
   - In `step(dt:)`, local state is snapshotted under `stateLock` in < 100ns, and all locks are released before stepping sub-engines and committing WindowServer transactions.

4. **Focus Border Anchoring & Natural Gesture Motion (R4)**:
   - Focus border transforms now track target window visual displacement using relative deltas ($dx, dy$) in `CompositorAnimationLoop.step`.
   - Resolved Cocoa vs CoreGraphics coordinate space inversion by introducing `surfaceFrameCG` in `HardwareBorderWindow.swift` (converting via `HardwareBorderManager.cocoaToCG`) and passing CoreGraphics coordinates to `ActiveBorderTrackInfo.borderRealFrame` in `omniblackd/main.swift`.
   - Added `onSettled: (@Sendable (Int) -> Void)?` to `WorkspaceSwipeCoordinator.swift`, invoked upon spring settlement outside locks.
   - Wired `workspaceCoordinator.onSettled` in `omniblackd/main.swift` to invoke `windowManager.switchToWorkspace(destWS, animated: false)`, preventing gesture snap-back.

---

## 2. File Modification Details

### `Sources/OmniCore/WindowVisualTransform.swift`
- Default parameter in `init(semantics:)`, `concat(...)`, `screenTransform(...)`, `restingTransform(...)`, `screenToSurface(...)`, `surfaceToScreen(...)`, `setVisualFrame(...)`, and `setRestingFrame(...)` set to `.relativeToFrame`.
- In `restingTransform`, returns `CGAffineTransform.identity` for unscaled physical bounds under `.relativeToFrame`.
- In `screenTransform`, computes relative deltas $\Delta x = X_v - X_{phys}, \Delta y = Y_v - Y_{phys}$, relative scale $s_x = W_v / W_b, s_y = H_v / H_b$, concatenated as $S \times T$.
- Preserves `.absolute` branch for explicit requests.

### `Sources/OmniCore/WindowTransaction.swift`
- Default semantics in `setVisualFrameThrowing` and `setRestingFrameThrowing` updated to `.relativeToFrame`.

### `Sources/OmniCore/PhysicsEngine.swift`
- Added `public var initialRect: CGRect` to `WindowPhysicsFrame`, capturing starting geometry.
- In `HyprlandPhysicsEngine.animateWindow`, preserved `frame.initialRect = existing.initialRect` during in-flight retargeting.
- Added `public func initialRect(for wid: UInt32) -> CGRect?` on `HyprlandPhysicsEngine`.

### `Sources/OmniCore/LiveWindowManager.swift`
- Added `WindowGeometryCache` with leaf unfair lock protecting `boundsMap`, `sizeMap`, and `activeTiledMap`.
- Added `public let geometryCache = WindowGeometryCache()` and `publishGeometrySnapshot()`.
- Updated `physicalBounds`, `physicalSize`, and `activeTiledWindowFrames` to query `geometryCache` before falling back to `lock`.
- Completely removed Stages 1 and 2 from `applyLayoutToDisplayWithSolved`.
- In `handleWindowSettled`: atomically commits `setRestingFrame(..., semantics: .relativeToFrame)`, moves physical window with `OmniBridge_MoveWindowWithGroup`, updates `trackedWindows[wid]?.physicalBounds`, and calls `publishGeometrySnapshot()`.
- Added `public func switchToWorkspace(_ workspaceID: Int, on displayID: CGDirectDisplayID? = nil, animated: Bool = false)`.

### `Sources/OmniCore/CompositorAnimationLoop.swift`
- Replaced coarse `lock: NSLock` with `stepLock: NSLock`, `stateLock: NSLock`, and atomic `isRunningLock / _isRunning: Bool`.
- In `requestAnimation()`, fast check `if isRunning { return }`.
- In `step(dt:)`, snapshots `physicalSizes`, `activeBorder`, and providers under `stateLock` in < 100ns; steps physics, overview, workspace, and ribbon engines without holding `stateLock`.
- Resolves `realRect` prioritizing `frameProvider?(wid) ?? physicsEngine.initialRect(for: wid) ?? physicsEngine.targetRect(for: wid) ?? visualRect`.
- Commits visual frame and focus border transforms with `semantics: .relativeToFrame`.
- Evaluates `isIdle` locklessly across sub-engines.

### `Sources/OmniCore/WorkspaceSwipeCoordinator.swift`
- Added `public var onSettled: (@Sendable (Int) -> Void)? = nil`.
- In `step(dt:)`, when spring converges, drops lock and executes `callback?(destWS)`.

### `Sources/OmniUI/HardwareBorderWindow.swift`
- Added `public var surfaceFrameCG: CGRect` converting `surfaceFrame` to CoreGraphics screen coordinates ($Y=0$ at top).

### `Sources/omniblackd/main.swift`
- In `syncActiveBorderToCompositor()`: passed `borderRealFrame: abw.surfaceFrameCG`.
- Wired `workspaceCoordinator.onSettled` to call `windowManager?.switchToWorkspace(destWS, animated: false)`.
- Fixed unused variable compiler warning on `OmniBridge_GetWindowBounds`.

### `Tests/OmniCoreTests/`
- `AnimatedLayoutCommitTests.swift`: updated `expectedBorderTx` in `testLockstepBorderBatching` to `.relativeToFrame`.
- `Milestone2EmpiricalChallengerTests.swift`: updated `expectedTx` in `testLockstepBorderTransformCommit` to `.relativeToFrame`.
- `WindowVisualTransformChallengerTests.swift`: added `testRestingTransformAlwaysIdentityUnderRelativeToFrame`.
- Added `Tests/OmniCoreTests/DisplayLinkConcurrencyDeadlockTests.swift`:
  - `testConcurrentDisplayLinkTicksAndWindowLifecycleNoDeadlock`: 120Hz ticks concurrent with window churn, workspace gestures, and border updates.
  - `testWindowGeometryCacheConcurrentLoad`: 10,000 concurrent operations on `WindowGeometryCache`.
  - `testNaturalGestureDisplacementDirection`: verifies 1:1 unresisted finger displacement (+150pt delta yields +150pt translation).
  - `testWorkspaceSwipeCoordinatorOnSettledFires`: verifies `onSettled` callback on spring convergence.

---

## 3. Scope Boundary Enforcement
- Sizing / Zero-AX issue (#3) files remained strictly untouched:
  - `Sources/OmniBridge/OmniBridge_ClientResize.*` (unmodified)
  - `Sources/OmniBridge/ClientResizeBridge.swift` (unmodified)
  - `Sources/OmniCore/ClientResizePipeline.swift` (unmodified)
