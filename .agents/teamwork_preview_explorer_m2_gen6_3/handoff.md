# Handoff Report: M2 Compositor Animation Loop, Overview, Popin & Motion Policy

**Agent:** teamwork_preview_explorer_m2_gen6_3  
**Date:** 2026-09-19  
**Recipient:** 8653fecb-0ead-471b-a436-434589bc065e  
**Handoff Type:** Hard (Task Complete)  
**Specification Artifact:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_3/spec.md`

---

## 1. Observation

Direct code inspection of the OmniBlack codebase revealed four specific defects:

1. **Decoupled Border & Window Animation (Main Thread Jitter)**:
   - File: `Sources/omniblackd/main.swift:1238–1246`
     ```swift
     compositorLoop.onFrameCommitted = { @Sendable frames in
         Task { @MainActor in
             guard let bm = borderManager,
                   let wid = bm.currentlyFocusedWindowID,
                   let cgBounds = frames[wid] else { return }
             let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
             bm.updateWindowFrame(id: wid, frame: cocoaBounds, animated: false)
         }
     }
     ```
     On every frame commit from the 120Hz display link, an asynchronous `Task` is dispatched to the `@MainActor`, calling `updateWindowFrame`, which calls `NSWindow.setFrame(..., display: true)`. This decouples the border from the atomic WindowServer transaction, causing border jitter, 1–2 frame lag, and excessive main-thread load.
   - File: `Sources/OmniCore/CompositorAnimationLoop.swift:164–175`
     `step(dt:)` only commits target window tiles via `txn.setTile(wid: wid, targetBounds: rect, physicalSize: physSize)` without including the focused border in the transaction.

2. **Destructive Physical Layout in Overview**:
   - File: `Sources/omniblackd/main.swift:1071–1147` (`DaemonOverviewController`):
     ```swift
     func toggle() {
         if !overviewEngine.isOverviewActive {
             syncWindows()
             overviewEngine.openOverview()
             for wid in overviewEngine.allWindowIDs() {
                 if let openFrame = overviewEngine.openFrame(for: wid) {
                     windowManager?.applyPhysicalFrame(wid: wid, targetBounds: openFrame)
                 }
             }
         } ...
     ```
     `toggle()`, `dismiss()`, `confirmSelection()`, and `handleMouseDown()` iteratively call `applyPhysicalFrame`, issuing blocking Accessibility API calls that resize the actual application windows down to thumbnail dimensions, triggering unwanted document reflows.

3. **Missing Window Popin & Motion Policy**:
   - File: `Sources/OmniCore/LiveWindowManager.swift:692–753`:
     `handleWindowCreated` immediately calls `applyLayoutToDisplay`, snapping new windows onto screen without scaling or alpha transitions.
   - File: `Sources/OmniCore/PhysicsEngine.swift:127–173`:
     `WindowPhysicsFrame` only tracks `(x, y, width, height)` and lacks an `alpha` spring track.
   - File: `Sources/OmniCore/MotionPolicy.swift`:
     File does not exist in `Sources/OmniCore/`.

4. **Continuous Display Link Execution**:
   - File: `Sources/omniblackd/main.swift:990`:
     `compositorLoop.start()` is invoked once on startup and never stops, spinning even when all windows are stationary.

---

## 2. Logic Chain

1. **Lockstep Window & Border Batching**:
   - By observation, both the application window (`targetWID`) and the focused border window (`borderWID`) are valid WindowServer surfaces.
   - In `CompositorAnimationLoop.step(dt:)`, computing the border surface frame from the in-flight presented window rect using `BorderGeometry.resolve(windowFrame: visualRect, rimWidth: rimWidth, scale: scale)` yields the instantaneous surface coordinates.
   - Committing `txn.setVisualFrame(targetWID, ...)` and `txn.setVisualFrame(borderWID, ...)` in the **same** `SLSTransaction` guarantees that WindowServer renders both surfaces on the exact same display refresh tick.
   - This eliminates the need for `Task { @MainActor in bm.updateWindowFrame(...) }` during animation, freeing the AppKit main thread completely.

2. **On-Demand Display Link & 250ms Idle Grace Period**:
   - Display links consume CPU and GPU interrupts when active.
   - Starting `CompositorAnimationLoop` via `startIfNeeded()` when animations begin (`animateWindow`, `openOverview`, `workspaceSwipe`) ensures zero idle CPU/GPU consumption.
   - Accumulating `idleDuration += dt` when `isIdle` is true and stopping the link only after `idleDuration >= 0.250` (250ms) prevents thrashing when sequential layout operations occur within a quarter-second.
   - Dispatching `stop()` asynchronously prevents potential deadlocks inside the CoreVideo display link callback thread.

3. **Pure Visual Overview**:
   - `OverviewLayoutEngine` computes interpolated frames from `closedFrame` (real desktop rect) to `openFrame` (overview thumbnail).
   - In `CompositorAnimationLoop`, passing `visual = overviewRect` and `real = closedFrame` to `txn.setVisualFrame` uses GPU hardware affine scaling.
   - Eliminating `applyPhysicalFrame` from `DaemonOverviewController` ensures application processes never receive AX frame resize events during overview mode.

4. **87% Popin & Alpha Transition**:
   - Pre-committing `visual = 0.87 * targetRect` and `alpha = 0.0` in `LiveWindowManager.handleWindowCreated` before display presentation prevents full-size flashing.
   - Extending `WindowPhysicsFrame` with `alpha: SpringState1D` allows simultaneous scaling and opacity fading over ~200ms with Hyprland spring dynamics.

5. **Motion Policy Hierarchy**:
   - A single truth table evaluating configuration (`enabled`), CLI override (`--no-animations`), Universal Owner status, and system accessibility (`reduceMotion`) provides deterministic control across all 16 input permutations.

---

## 3. Caveats

- **Foreign Window Transform Permission**: Foreign window transforms require WindowServer Universal Owner entitlement. When running unentitled on a SIP-enabled system, `MotionPolicy` correctly disables animations to fall back to instant AX layout.
- **CoreVideo Stop Concurrency**: As documented in the specification, `CVDisplayLinkStop` must not be invoked synchronously from within the `CVDisplayLinkOutputCallback` thread itself; it must be dispatched asynchronously.
- **AppKit Resting Geometry Finalization**: While AppKit is completely bypassed during in-flight 120Hz ticks, `HardwareBorderWindow` must receive its final resting frame upon animation completion so Cocoa accessibility and window level hierarchies remain consistent.

---

## 4. Conclusion

The specification in `.agents/teamwork_preview_explorer_m2_gen6_3/spec.md` provides an end-to-end, zero-stub, Swift 6 compliant design covering:
1. Lockstep border and window batching in a single `SLSTransaction`.
2. On-demand display link start and 250ms idle stop.
3. Pure visual overview animations without destructive AX physical frame writes.
4. `windowsIn` popin animation (87% scale, alpha 0 -> 1).
5. Deterministic `MotionPolicy` with full 16-permutation truth table.
6. Comprehensive unit test suite `AnimatedLayoutCommitTests.swift`.

---

## 5. Verification Method

To verify the implementation once coded:
1. **Compilation**:
   ```bash
   swift build
   ```
   Must compile with 0 errors and 0 warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.
2. **Unit Test Suite**:
   ```bash
   swift test --filter AnimatedLayoutCommitTests
   ```
   Must pass all 8 unit tests:
   - `testMotionPolicyTruthTable` (16 permutations)
   - `testLockstepBorderBatching` (single transaction batching)
   - `testOnDemandStartAndIdleStop` (250ms idle lifecycle)
   - `testWindowsInPopinGeometry` (87% scale, center anchor, alpha 0 -> 1)
   - `testAnimationCancellation` (mid-flight freeze)
   - `testOverviewControllerPureVisualTransforms` (zero `applyPhysicalFrame` calls)
3. **Full Project Test Suite**:
   ```bash
   swift test
   ```
