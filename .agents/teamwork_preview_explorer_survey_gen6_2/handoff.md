# Handoff Report: R0 & R2 Architecture Survey

**From:** `teamwork_preview_explorer_survey_gen6_2`  
**To:** `parent` (`8653fecb-0ead-471b-a436-434589bc065e`)  
**Type:** Hard Handoff (Investigation Complete)  
**Report Reference:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_2/survey_report.md`  

---

## 1. Observation

1. **Mach Ticks Timebase Skew in `OmniBridge.c:1428`**:
   - In `Sources/OmniBridge/OmniBridge.c:1428–1437`:
     ```c
     if (inNow && (inNow->flags & kCVTimeStampHostTimeValid)) {
         nowSeconds = (double)inNow->hostTime / 1000000000.0;
     } else {
         nowSeconds = CACurrentMediaTime();
     }
     ```
   - `inNow->hostTime` represents CPU clock ticks from `mach_absolute_time()`.
   - On Apple Silicon ARM64, the hardware clock ticks at 24 MHz, where $\text{numer}=125, \text{denom}=3$, meaning 1 tick $\approx 41.67$ ns. Dividing by $10^9$ treats each tick as 1 ns, creating a 41.67× timescale distortion. In `CompositorAnimationLoop.swift:120`, `dt` collapses to clamped `0.001`s, freezing physics oscillators.
2. **Resting Window Transform Coordinate Space**:
   - WindowServer's default compositor coordinate system (`.absolute`) evaluates window transforms as screen-to-surface mappings: $\mathbf{p}_{\text{surface}} = M \cdot \mathbf{p}_{\text{screen}}$.
   - For a window resting at physical frame $(fx, fy)$, mapping screen origin $(fx, fy) \to (0, 0)$ requires $M = \text{Translation}(-fx, -fy)$.
   - Committing $M = \mathbf{I}$ (`.identity`) forces screen $(0,0) \to (0,0)$, displacing or clipping the resting window.
3. **Unconditional Snap in `LiveWindowManager.swift:1272–1282`**:
   - In `LiveWindowManager.swift:1272`:
     ```swift
     for (wid, pid, rect) in toPosition {
         applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect)
     }
     ...
     txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
     ```
   - Even when `animated: true`, `applyPhysicalFrame` sends synchronous AX frame updates to the final destination, and `txn.setTile` locks bounds to `targetRect` and resets the transform on frame 0, snapping the window instantly and ignoring the registered spring.
4. **Decoupled Border & Overview AX Resizing**:
   - `HardwareBorderView.swift:279–284` animates via `NSAnimationContext.runAnimationGroup` (0.15s easeOut), lagging behind `CompositorAnimationLoop`'s spring physics.
   - `DaemonOverviewController` in `Sources/omniblackd/main.swift:606` invokes `windowManager?.applyPhysicalFrame` for every overview window, executing blocking AX resizes during Mission Control toggles instead of pure visual transforms.

---

## 2. Logic Chain

1. **Observation 1 $\implies$ Animation Inactivity**:
   Because `inNow->hostTime / 1e9` computes elapsed time at 1/41.67th of reality, `dt` in `handleDisplayLinkTick` falls below 0.001s on every 120Hz frame. This forces `dt = 0.001`, causing the spring solver to advance at a negligible rate or stall before reaching threshold.
   *Fix:* Implement `OmniBridge_HostTimeToSeconds` caching `mach_timebase_info` via `pthread_once`.
2. **Observation 2 $\implies$ Window Snapping & Misplacement**:
   In `WindowTransaction.swift:121`, `setTile` falls back to `setTransform(wid: wid, transform: .identity)`. In WindowServer's absolute coordinate system, this shifts the window's visual position to the display origin.
   *Fix:* Implement `WindowVisualTransform` supporting `TransformSemantics` (`.absolute` default, `.relativeToFrame` fallback), where resting windows commit `Translation(-fx, -fy)`.
3. **Observation 3 $\implies$ Stutter on Animation Trigger**:
   Because `applyPhysicalFrame` and `setTile` are executed immediately after `engine.applyLayout`, the physical and locked bounds jump to the destination before the first display tick.
   *Fix:* Adopt the 5-stage zero-snap pipeline:
   - Pre-commit visual frame matching current position (`setVisualFrame(wid, visual: current, real: target)`).
   - Single non-blocking AX write.
   - Register spring in `PhysicsEngine` without committing `setTile(final)`.
   - Step visual transforms on 120Hz VBlank via `CompositorAnimationLoop`.
   - Settle hook commits `setRestingFrame(wid, frame: target)`.
4. **Observation 4 $\implies$ Desynchronized Borders & Sluggish Overview**:
   Borders desynchronize because they are animated in AppKit instead of WindowServer transactions. Overview mode is slow because it resizes physical windows via AX.
   *Fix:*
   - Batch the border window's transform directly into `CompositorAnimationLoop.step`'s `SLSTransaction`.
   - Remove `applyPhysicalFrame` from `DaemonOverviewController` and animate overview entirely through `setVisualFrame`.
   - Add `windowsIn` popin (87% scale, alpha 0 $\to$ 1) in `handleWindowCreated`.

---

## 3. Caveats

1. **Hardware Timebase Uniformity**: The derivation assumes standard Apple Silicon timebase frequency (24 MHz). The proposed `OmniBridge_HostTimeToSeconds` dynamically queries `mach_timebase_info`, guaranteeing full compatibility with Intel Macs (where numer=1, denom=1) and virtual machines.
2. **Universal Owner Permission Gating**: WindowServer transforms on foreign application windows require Universal Ownership (`SLSSetUniversalOwner`). If running unentitled, `MotionPolicy` will cleanly gate animations off and fall back to instant AX layout.
3. **Border Clearance Geometry**: Border geometry must account for physical backing scale factors (`BorderGeometry.clearance(rimWidth, scale)`) to ensure `rimWidth` is not clipped at straight edges (handled by R1).

---

## 4. Conclusion

The root causes of animation failure and visual jumping are thoroughly diagnosed and mathematically grounded. The implementation blueprint in `survey_report.md` provides complete, Swift 6-compliant architectures for:
1. `OmniBridge_HostTimeToSeconds` (nanosecond-exact timebase conversion).
2. `WindowVisualTransform` & `TransformSemantics` (absolute resting translation invariant).
3. `Sources/OmniCore/AnimationCurve.swift` (cubic-bezier Newton-Raphson/bisection solver + Hyprland spring presets).
4. `PhysicsEngine.swift` (alpha track, presented rect queries, settle hooks, cancellation).
5. Zero-snap `LiveWindowManager` layout pipeline and lockstep border transaction batching.
6. Refactored `DaemonOverviewController`, `windowsIn` popin, and deterministic `MotionPolicy`.

The blueprint is ready for implementation by the coding agents.

---

## 5. Verification Method

To verify these findings and the resulting implementation:

1. **Timebase Accuracy & 120Hz Settling**:
   - Inspect `DisplayLinkTimebaseTests.swift`: verify `OmniBridge_HostTimeToSeconds` against known host ticks.
   - Run: `swift test --filter DisplayLinkTimebaseTests`.
2. **Transform Semantics & Resting Translations**:
   - Inspect `WindowVisualTransformTests.swift`: assert `restingTransform` for rect `(500, 300, 800, 600)` yields $tx = -500.0, ty = -300.0$.
   - Run: `swift test --filter WindowVisualTransformTests`.
3. **Layout Animation Commit & Zero Snapping**:
   - Run: `swift test --filter AnimatedLayoutCommitTests`.
4. **End-to-End Suite Integrity**:
   - Run: `swift test`.
5. **Hardware Diagnostic Probe**:
   - Run: `swift run omniblackd --probe-primitives`.
   - Verifies Universal Owner capability and executes diagnostic transforms on test panel.
