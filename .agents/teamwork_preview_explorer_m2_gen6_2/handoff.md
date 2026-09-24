# Handoff Report: Physics Engine, Window Transaction, and Zero-Snap Layout Pipeline Design (M2)

**Agent ID:** teamwork_preview_explorer_m2_gen6_2  
**Parent Orchestrator:** 8653fecb-0ead-471b-a436-434589bc065e  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2`  
**Date:** 2026-09-19  

---

## 1. Observation

1. **Snapping Defect at `Sources/OmniCore/LiveWindowManager.swift:1272–1282`**:
   Line 1272 calls:
   ```swift
   for (wid, pid, rect) in toPosition {
       applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect)
   }
   ```
   At lines 1209–1213 in `applyPhysicalFrame`:
   ```swift
   if connection.isActive {
       _ = try? connection.withTransaction(synchronous: false) { [physSize] txn in
           txn.setTile(wid: wid, targetBounds: targetBounds, physicalSize: physSize)
       }
   }
   ```
   And immediately followed at lines 1278–1282 in `applyLayoutToDisplay`:
   ```swift
   _ = try? connection.withTransaction(synchronous: false) { [self] txn in
       for (wid, _, targetRect) in toPosition {
           let physSize = self.physicalSize(for: wid) ?? targetRect.size
           txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
       }
   ```
   Both calls execute `setTile`, which locks the bounds and sets the WindowServer transform to identity or static scale on frame 0, completely overriding any active or planned visual animation.

2. **Absence of Alpha Track in `Sources/OmniCore/PhysicsEngine.swift:127–138`**:
   `WindowPhysicsFrame` only tracks 4 dimensions:
   ```swift
   public struct WindowPhysicsFrame: Sendable, Equatable {
       public var x: SpringState1D
       public var y: SpringState1D
       public var width: SpringState1D
       public var height: SpringState1D
   ```
   There is no alpha oscillator, preventing window popin animations (`windowsIn`) from fading in ($0.0 \to 1.0$).

3. **Alpha Settling Threshold Incompatibility in `PhysicsEngine.swift:75–78`**:
   `SpringState1D.isSettled` evaluates:
   ```swift
   abs(current - target) < config.displacementThreshold &&
   abs(velocity) < config.velocityThreshold
   ```
   In `SpringConfiguration`, `displacementThreshold = 0.1`. While 0.1 pt is sub-pixel in spatial coordinates, 0.1 in alpha represents 10% opacity. Evaluating alpha with the spatial threshold would cause a fade-in to settle prematurely at 90% opacity (0.90) rather than 100%.

4. **Private SkyLight SPI Verification for Movement Groups and Clear Locked Bounds**:
   Runtime probing via `dlopen`/`dlsym` on `/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight` confirmed:
   - `SLSTransactionMoveWindowWithGroup: true` (Address `0x18a4edd70`). Disassembly shows ARM64 registers: `x0` (transaction pointer), `x1` (wid), `d0` (delta.x), `d1` (delta.y).
   - `SLSTransactionClearWindowLockedBounds: true` (Address `0x18a4ed9e8`). Disassembly shows registers: `x0` (transaction pointer), `x1` (wid).

5. **Existing Coordinate Transform Implementation in `Sources/OmniCore/WindowVisualTransform.swift`**:
   `WindowVisualTransform.screenTransform` and `restingTransform` are already implemented for `.absolute` and `.relativeToFrame` semantics. Under `.absolute` semantics, resting transform is `Translation(-physicalRect.origin.x, -physicalRect.origin.y)` and never `.identity`.

---

## 2. Logic Chain

1. From **Observation 1**, windows snap immediately to their final layout positions on frame 0 because `applyPhysicalFrame` and `applyLayoutToDisplay` both commit `txn.setTile` directly before the display link can render.
2. Therefore, to eliminate snapping, layout updates when `animated: true` must NOT commit `setTile(final)`. Instead, they must follow a phased pipeline:
   - **Stage 1**: Pre-commit `txn.setVisualFrame(wid: visual: currentRect, real: targetRect)`. Because the window's physical frame will be `targetRect`, but the GPU visual transform maps `targetRect` back to `currentRect`, WindowServer continues presenting the window at its initial position on frame 0 with zero visual movement.
   - **Stage 2**: Perform a single non-blocking AX write (`applyAXGeometry`) to set the foreign process's physical frame to `targetRect`. This call must be decoupled from `applyPhysicalFrame` so that no WindowServer transaction is committed.
   - **Stage 3**: Register the spring animation goal in `physicsEngine.animateWindow(wid: from: currentRect, to: targetRect)` without committing any bounds locking.
   - **Stage 4**: When `physicsEngine` steps forward at 120Hz and eventually settles into equilibrium, invoke a registered settle hook (`onSettle`) that commits `txn.setRestingFrame(wid: frame: targetRect)`.
3. From **Observation 2 and 3**, supporting `windowsIn` popin requires adding an `alpha: SpringState1D` track to `WindowPhysicsFrame` with a dedicated fine-grained settling threshold ($< 0.005$ displacement, $< 0.01$ velocity) so the fade reaches full opacity.
4. From **Observation 4**, WindowServer provides private SPIs `SLSTransactionMoveWindowWithGroup` and `SLSTransactionClearWindowLockedBounds`. Binding these in `OmniBridge` allows `WindowTransactionContext` to expose `moveWindowWithGroup(wid:delta:)` and `clearLockedBounds(wid:)`, complying with the Private API priority rule.
5. Adding `commitRestingGeometry(clearBounds:)` on startup establishes a clean resting baseline for all detected windows, and on shutdown ensures all windows are cleanly released from in-flight visual transforms and locked bounds.

---

## 3. Caveats

1. **AXUIElement Responsiveness**: Foreign applications that are beachballing or not responding to Accessibility events may experience delayed physical frame updates. Setting `AXUIElementSetMessagingTimeout(axElem, 0.05)` limits stalling to 50ms per window.
2. **Multi-Display Quartz Offsets**: In multi-display setups with negative screen coordinates (e.g. secondary display positioned to the left of the primary display), `WindowVisualTransform.screenTransform` handles negative offsets correctly (`tx = -origin.x`), but display tiling areas must be accurately maintained per display ID.
3. **No Direct Code Modifications**: As a read-only explorer, no source files were modified during this investigation. All designs and code specifications have been written to `spec.md` in this directory.

---

## 4. Conclusion

The specification in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2/spec.md` is complete, fully grounded in the codebase, and actionable. It provides the exact design and implementation for:
1. `Sources/OmniCore/PhysicsEngine.swift`:
   - 5D spring oscillator (`alpha: SpringState1D` alongside $x, y, w, h$).
   - Dedicated fine-grained alpha settling criteria.
   - Presented geometry tracking: `presentedRect(wid:)`, `presentedAlpha(wid:)`, `presentedFrame(wid:)`.
   - Thread-safe settle hooks: `onSettle(wid: @Sendable (wid) -> Void)` executed outside locks.
   - Animation cancellation: `cancelAnimation(wid:)` and `cancelAllAnimations()`.
2. `Sources/OmniCore/WindowTransaction.swift` & `OmniBridge`:
   - Bindings for `SLSTransactionMoveWindowWithGroup` and `SLSTransactionClearWindowLockedBounds`.
   - `WindowTransactionContext` methods: `setVisualFrame`, `setRestingFrame`, `moveWindowWithGroup(wid:delta:)`, and `clearLockedBounds(wid:)`.
3. `Sources/OmniCore/LiveWindowManager.swift`:
   - 4-Stage Zero-Snap Pipeline in `applyLayoutToDisplay`: (1) Pre-commit visual frame, (2) Non-blocking AX write, (3) Physics spring registration without `setTile(final)`, (4) Settle hook committing `setRestingFrame`.
   - `commitRestingGeometry(clearBounds:)` integrated into startup and shutdown.
   - `windowsIn` 87% popin animation with simultaneous alpha fade.

---

## 5. Verification Method

To independently verify this design and its subsequent implementation:

1. **Compile & Strict Concurrency Check**:
   ```bash
   swift build
   ```
   Must compile cleanly with 0 warnings under `.swiftLanguageMode(.v6)` (`-strict-concurrency=complete`).

2. **Inspect Specification Artifact**:
   Inspect `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2/spec.md` to review the architectural diagrams, mathematical derivations, and Swift implementations.

3. **Verify Existing and New Test Suites**:
   Run:
   ```bash
   swift test --filter WindowVisualTransformTests
   swift test --filter LiveWindowManagerTests
   ```
   When implemented, run the new `AnimatedLayoutCommitTests`:
   ```bash
   swift test --filter AnimatedLayoutCommitTests
   ```
   Invalidation conditions: Any occurrence of visual snapping on frame 0, premature alpha settling below 0.995, or deadlock during `onSettle` callback invocation indicates an invalidation of the specified invariants.
