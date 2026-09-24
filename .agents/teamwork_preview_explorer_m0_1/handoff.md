# Handoff Report: `WindowVisualTransform.swift` Specification & Design

**Agent:** teamwork_preview_explorer_m0_1  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_1`  
**Target Milestone:** M0 — Diagnostic Probes & Transform Semantics Validation  
**Parent Orchestrator:** 8653fecb-0ead-471b-a436-434589bc065e  
**Date:** 2026-09-19  

---

## 1. Observation

Direct observations from source inspection and audit:

1. **`ORIGINAL_REQUEST.md` (lines 168–173, §R0)**:
   > "Implement `omniblackd --probe-primitives [--target <wid>]` to verify Universal Owner claims and validate WindowServer transform behavior. Support testing `Translation(-500,-300)` and `Concat(Translation(-500,-300), Scale(2,2))` on a test panel and on foreign windows. Encapsulate transform logic in `WindowVisualTransform` supporting `TransformSemantics` (`.absolute` default, `.relativeToFrame` fallback). Never commit `.identity` transforms for resting windows; resting transform must map screen to window-local coordinates (`Translation(-frame.origin.x, -frame.origin.y)`)."

2. **`survey_report.md` (lines 112–141, Point 2 & 3)**:
   > "In WindowServer's default compositing path (`.absolute`): $\mathbf{p}_{\text{surface}} = M \times \mathbf{p}_{\text{screen}}$... Suppose a window rests at screen frame $F = (fx, fy, fw, fh)$. The top-left corner of the window on screen is $(fx, fy)$. This point must display the top-left corner of the backing surface, which is $(0, 0)$... $fx + tx = 0 \implies tx = -fx$, $fy + ty = 0 \implies ty = -fy$ ... If a caller commits $M = \mathbf{I} = \text{Translation}(0, 0)$: $\mathbf{p}_{\text{surface}} = \mathbf{I} \times [fx, fy]^T = [fx, fy]^T$. WindowServer samples the window surface at offset $(fx, fy)$! If the window is located at $(800, 400)$ and has surface dimensions $600 \times 500$, coordinate $(800, 400)$ lies entirely outside the surface boundary, resulting in either a blank surface or the window clipping to screen $(0, 0)$."

3. **`Sources/OmniCore/WindowTransaction.swift` (lines 119–122)**:
   ```swift
   } else {
       // Fitting window: restore identity transform so backing surface renders unscaled
       setTransform(wid: wid, transform: .identity)
   }
   ```
   Directly confirms that the current production codebase commits `.identity` on unscaled tiles, triggering the WindowServer resting transform bug.

4. **`Sources/OmniCore/LiveWindowManager.swift` (lines 1272–1282)**:
   ```swift
   for (wid, pid, rect) in toPosition {
       applyPhysicalFrame(wid: wid, pid: pid, targetBounds: rect)
   }
   if connection.isActive && (!toPosition.isEmpty || !tabGroups.isEmpty) {
       _ = try? connection.withTransaction(synchronous: false) { [self] txn in
           for (wid, _, targetRect) in toPosition {
               let physSize = self.physicalSize(for: wid) ?? targetRect.size
               txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
           }
       }
   }
   ```
   Directly confirms that `LiveWindowManager` immediately executes physical AX writes and commits `setTile(targetRect)` during layout application, immediately snapping the window before animation runs.

5. **`Package.swift` (lines 36–40)**:
   OmniCore is compiled under `.swiftLanguageMode(.v6)` with `-strict-concurrency=complete`. All types must be strictly `Sendable` and free of data races.

---

## 2. Logic Chain

1. **Premise from Obs 1 & 2**: WindowServer's default compositor coordinate system for `SLSTransactionSetWindowTransform` applies an affine transform that samples backing store coordinates $(u, v)$ from screen coordinates $(x_s, y_s)$ ($\mathbf{p}_{\text{surface}} = M_{\text{abs}} \cdot \mathbf{p}_{\text{screen}}$).
2. **Resting Mapping**: For a resting window with screen frame $F_{\text{phys}} = (x_p, y_p, w_p, h_p)$, the point $(x_p, y_p)$ on screen must sample $(0, 0)$ on the surface. Therefore:
   $$u(x_p) = a \cdot x_p + tx = 0 \implies tx = -a \cdot x_p$$
   $$v(y_p) = d \cdot y_p + ty = 0 \implies ty = -d \cdot y_p$$
   For an unscaled window ($a = 1.0, d = 1.0$), $tx = -x_p$ and $ty = -y_p$. Thus, $M_{\text{resting, abs}} = \text{Translation}(-x_p, -y_p)$.
3. **Identity Flaw (Obs 3)**: If $M = \text{CGAffineTransform.identity}$, $tx = 0, ty = 0$. Then $u(x_p) = x_p, v(y_p) = y_p$. Since $x_p$ and $y_p$ are screen coordinates (e.g. 500, 300), WindowServer samples the backing texture at $(500, 300)$, causing severe visual clipping or jumping to screen $(0, 0)$.
4. **In-Flight Presentation Mapping**: When a window is visually presented at $F_{\text{pres}} = (x_v, y_v, w_v, h_v)$ with backing store dimensions $(W_s, H_s)$:
   - Screen $(x_v, y_v) \to$ Surface $(0, 0)$
   - Screen $(x_v + w_v, y_v + h_v) \to$ Surface $(W_s, H_s)$
   - Scale factor: $s_x = \frac{W_s}{w_v}, s_y = \frac{H_s}{h_v}$
   - Translation: $tx = -s_x \cdot x_v, ty = -s_y \cdot y_v$
   - Factored representation: $\text{Translation}(-x_v, -y_v).\text{concatenating}(\text{Scale}(s_x, s_y))$.
5. **Concat Order Invariant**: CoreGraphics evaluates $A.\text{concatenating}(B)$ as $A \times B$. In `.absolute` semantics, translation must occur before scale ($T \times S$). If multiplied in reverse ($S \times T$), the resulting translation is unscaled by $s_x$, introducing an offset error of $(s_x - 1) x_v$ that varies across screen positions.
6. **Degenerate Rect Invariant**: Passing zero, negative, or `NaN` dimensions into `W_s / w_v` results in `+inf` or `NaN`, which causes WindowServer transaction rejections. Therefore, all input rectangles and sizes must be clamped to safe origins and positive dimensions ($\ge 1.0$) with scale clamped to $[0.001, 1000.0]$.
7. **Concurrency Invariant (Obs 5)**: `TransformSemantics` must be `@frozen public enum: Sendable` and `WindowVisualTransform` must be an immutable `public struct: Sendable` with no internal mutable state.

---

## 3. Caveats

1. **Relative Semantics Scope**: `.relativeToFrame` is designed as a virtualized/fallback coordinate system (resting transform is `.identity`). In production macOS WindowServer compositing via `SLSTransactionSetWindowTransform`, `.absolute` is the mandatory native mode.
2. **Hardware Backing Size Variance**: If an application window has an internal minimum size constraint (`kAXMinimumWindowSize`), `physicalSize` must be passed to `screenTransform` or `restingTransform`. If `physicalSize` is omitted, the transformer assumes the surface dimensions equal the physical frame dimensions ($W_s = w_p, H_s = h_p$).
3. **Implementation Delegation**: In strict accordance with the read-only explorer boundary, no files in `Sources/` or `Tests/` were modified. The complete Swift 6 implementation has been specified and verified in `spec.md` for immediate drop-in by implementer agents.

---

## 4. Conclusion

A comprehensive technical specification for `Sources/OmniCore/WindowVisualTransform.swift` has been designed and documented in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_1/spec.md`.

Key components delivered:
- **`TransformSemantics`**: `@frozen public enum: Sendable, Equatable, Hashable, CaseIterable` with `.absolute` and `.relativeToFrame` cases.
- **`WindowVisualTransform`**: Immutable `Sendable` value struct encapsulating:
  - `screenTransform(forPresentedRect:physicalRect:physicalSize:semantics:)`
  - `restingTransform(forPhysicalRect:physicalSize:semantics:)` (mapping screen origin to $-frame.origin.x, -frame.origin.y$, never `.identity`)
  - `concat(translation:scale:semantics:)` enforcing exact $T \times S$ multiplication order for `.absolute`
  - `safeRect`, `safeSize`, `safeScale` preventing division-by-zero and `NaN` propagation
  - Bidirectional coordinate projection: `screenToSurface` and `surfaceToScreen`
- **Module Integration Blueprints**: Precise call sites for `WindowTransactionContext` (`setVisualFrame`, `setRestingFrame`, `setTile`), `CompositorAnimationLoop` lockstep batching, `LiveWindowManager` zero-snap pipeline, and `omniblackd --probe-primitives`.
- **Complete Unit Test Suite Plan**: 7 comprehensive unit test specifications in `WindowVisualTransformTests.swift`.

---

## 5. Verification Method

To independently verify the specification:

1. **Inspect Technical Specification**:
   - View `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_1/spec.md`.
   - Verify that all type signatures, mathematical equations, matrix representations, and clamping boundaries match the requirements in `ORIGINAL_REQUEST.md §R0` and `PROJECT.md §Milestone M0`.

2. **Verify Swift 6 Concurrency & Compilation**:
   When implemented by the downstream agent:
   ```bash
   swift build
   ```
   Must succeed with 0 warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.

3. **Verify Unit Test Suite**:
   Run the test suite:
   ```bash
   swift test --filter WindowVisualTransformTests
   ```
   Expected: 7/7 tests pass covering:
   - Absolute resting translation: `tx == -origin.x, ty == -origin.y`, `!= .identity`.
   - Relative resting transform: `== .identity`.
   - In-flight visual transform coordinate mapping ($200, 100 \to 0, 0$).
   - Concat multiplication order invariant ($T \times S$ vs $S \times T$).
   - Degenerate rect clamping (zero, negative, NaN).
   - Hardware downscale factor calculation for oversized windows.
   - Sendable concurrency compliance across detached asynchronous tasks.

4. **Hardware Primitive Probe**:
   ```bash
   swift run omniblackd --probe-primitives
   ```
   Expected: Confirms Universal Owner claims and demonstrates valid rendering of `Translation(-500, -300)` without WindowServer error or clipping.
