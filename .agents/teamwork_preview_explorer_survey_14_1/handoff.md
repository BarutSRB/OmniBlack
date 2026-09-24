# Handoff Report: WindowVisualTransform Semantics & Layout Transition Pipeline Refactoring (R1 & R2)

**Agent**: Explorer 1 (`teamwork_preview_explorer_survey_14_1`)  
**Target Recipient**: Orchestrator / Implementer (Worker)  
**Date**: 2026-09-23  
**Handoff Type**: Hard (Technical Survey Complete)  
**Related Requirements**: R1 & R2 (WindowVisualTransform Semantics & Zero Snap-and-Reverse Pipeline)  

---

## 1. Observation

Direct code inspections and tool runs revealed:

1. **`Sources/OmniCore/WindowVisualTransform.swift` (lines 8–28, 60–63, 167–194)**:
   - Line 11 explicitly asserts:
     ```swift
     /// Resting transform is Translation(-frame.origin.x, -frame.origin.y) and NEVER .identity.
     case absolute
     ```
   - Default initializer specifies `semantics: TransformSemantics = .absolute` (line 61).
   - Under `.absolute`, `screenTransform` computes:
     ```swift
     let rawSX = backingSize.width / safePresented.width
     let rawSY = backingSize.height / safePresented.height
     let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

     return concat(
         translation: CGPoint(x: -safePresented.origin.x, y: -safePresented.origin.y),
         scale: CGSize(width: sx, height: sy),
         semantics: .absolute
     )
     ```
   - Under `.relativeToFrame` (lines 180–194), the code already contained the correct delta math:
     ```swift
     let rawSX = safePresented.width / backingSize.width
     let rawSY = safePresented.height / backingSize.height
     let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

     let dx = safePresented.origin.x - safePhysical.origin.x
     let dy = safePresented.origin.y - safePhysical.origin.y

     return concat(
         translation: CGPoint(x: dx, y: dy),
         scale: CGSize(width: sx, height: sy),
         semantics: .relativeToFrame
     )
     ```
     When $safePresented == safePhysical$ and $backingSize == safePhysical.size$, $dx = 0, dy = 0, sx = 1, sy = 1$, yielding `CGAffineTransform.identity`.

2. **`Sources/OmniCore/LiveWindowManager.swift` (lines 1909–1992)**:
   - Implements a broken 4-stage pipeline:
     - **Stage 1 (lines 1917–1931)**: Dispatches an asynchronous `withTransaction(synchronous: false)` with `txn.setVisualFrame(wid: visual: currentRect, real: targetRect, semantics: .absolute)`, computing $tx = -currentRect.origin.x$.
     - **Stage 2 (lines 1952–1954)**: Executes `applyWindowServerGeometry(wid: wid, targetBounds: targetRect)`, calling `OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, targetBounds.origin)`. This immediately relocates the physical window in WindowServer outside any transaction before animation starts.
     - **Stage 3 (lines 1957–1962)**: Starts `physics.animateWindow(wid: wid, from: currentRect, to: targetRect)`.
     - **Stage 4 (lines 1965–1971)**: Attaches `physics.onSettle` to call `handleWindowSettled(wid: restingFrame: targetRect)`.
   - `handleWindowSettled` (lines 1824–1844) commits `setRestingFrame` with `semantics: .absolute`.

3. **`Sources/OmniCore/CompositorAnimationLoop.swift` (lines 324–345, 363–375)**:
   - Line 327 prioritizes `physicsEngine.targetRect(for: wid)` **before** `frameProvider?(wid)`.
   - Hardcoded `semantics: .absolute` is passed in `txn.setVisualFrame` and `recordedTransforms` (lines 341, 343, 367, 369, 393, 410).

4. **Affected Unit Tests in `Tests/OmniCoreTests/`**:
   - `WindowVisualTransformTests.swift:107–116`:
     ```swift
     #expect(resting.tx == -500.0)
     #expect(resting.ty == -300.0)
     #expect(resting != .identity)
     ```
   - `WindowVisualTransformChallengerTests.swift:51–56`:
     ```swift
     #expect(
         resting != .identity,
         "Resting transform returned .identity for non-zero origin (\(x), \(y)) with size \(size) [\(desc)]"
     )
     ```
   - `AnimatedLayoutCommitTests.swift:115`:
     ```swift
     let expectedBorderTx = WindowVisualTransform(semantics: .absolute).visualTransform(...)
     ```
   - `Milestone2EmpiricalChallengerTests.swift:68`:
     ```swift
     let expectedTx = WindowVisualTransform(semantics: .absolute).visualTransform(...)
     ```

---

## 2. Logic Chain

1. **WindowServer Compositor Mechanics (Obs 1)**:  
   In macOS WindowServer, window surfaces are placed relative to the window's physical server frame: $(X_{\text{screen}}, Y_{\text{screen}}) = (X_{\text{physical}}, Y_{\text{physical}}) + (u, v) \cdot M$.
2. **Derivation of the (0, 0) Jump (Obs 1)**:  
   Setting $tx = -X_{\text{presented}}$ produces $X_{\text{screen}} = X_{\text{physical}} - X_{\text{presented}}$. When a window rests at its physical position ($X_{\text{physical}} = X_{\text{presented}}$), the rendered coordinate is $X_{\text{physical}} - X_{\text{physical}} = 0$. Hence, all resting windows were forced to display origin $(0, 0)$.
3. **Derivation of the Snap-and-Reverse Artifact (Obs 2)**:  
   In `LiveWindowManager`, Stage 2 moved the physical origin to $X_{\text{target}}$ immediately. Stage 1 set $tx = -X_{\text{current}}$, placing the surface at $X_{\text{target}} - X_{\text{current}}$. As the spring progressed from $X_{\text{current}} \to X_{\text{target}}$, $tx$ decreased from $-X_{\text{current}} \to -X_{\text{target}}$, causing the window to animate backwards from $(X_{\text{target}} - X_{\text{current}})$ down to $0$.
4. **Resolution via `.relativeToFrame` & Steady Physical Frame (Obs 1 & Obs 2)**:  
   - By eliminating Stages 1 & 2, the physical frame remains steady at $X_{\text{start}}$ during animation.
   - The visual transform is driven purely by relative deltas: $\Delta x = X_{\text{visual}}(t) - X_{\text{start}}$, which smoothly glides forward from $0 \to (X_{\text{target}} - X_{\text{start}})$.
   - In `CompositorAnimationLoop`, `realRect` must resolve to the steady physical frame (`frameProvider?(wid)` or `physicsEngine.initialRect`).
5. **Atomic Settle Commit (Obs 2)**:  
   On spring settle, calling `txn.setLockedBounds(wid, restingFrame)` and `txn.setTransform(wid, .identity)` in a single atomic transaction eliminates all visual snapping and leaves the window at rest with transform `.identity`.
6. **Test Realignment Requirement (Obs 4)**:  
   Because tests in `WindowVisualTransformTests` and `WindowVisualTransformChallengerTests` explicitly asserted $tx = -500.0$ and $resting \neq .identity$, migrating to `.relativeToFrame` requires updating these assertions to verify $resting == .identity$.

---

## 3. Caveats

1. **Sizing (#3) / `ClientResizePipeline` Untouched**: Per user instructions, sizing via `ClientResizePipeline` and `OmniBridge_ClientResize` is strictly preserved. Hardware downscale scale factors ($sx = targetBounds.width / physSize.width$) are preserved only for windows whose physical backing size exceeds their tile bounds.
2. **DisplayLink Concurrency (R3)**: While this investigation focuses on R1 and R2, implementers must ensure that calling `frameProvider?(wid)` from `CompositorAnimationLoop` does not acquire `LiveWindowManager.lock` in a way that causes lock-inversion deadlocks.
3. **Focus Border Synchronization (R4)**: The focus border window derives its visual transform relative to `borderRealFrame`. When both target window and border window use `.relativeToFrame`, both receive identical translation vectors $(\Delta x, \Delta y)$, moving in lockstep without flying to $(0, 0)$.

---

## 4. Conclusion

The technical investigation of R1 and R2 is complete:
- **R1 Solution**: Make `.relativeToFrame` the default and sole standard across `WindowVisualTransform.swift`, `CompositorAnimationLoop.swift`, `LiveWindowManager.swift`, and `WindowTransaction.swift`. Resting transforms are strictly `CGAffineTransform.identity`.
- **R2 Solution**: Eliminate Stages 1 and 2 from `applyLayoutToDisplayWithSolved`. The physical window frame remains steady during animations while `CompositorAnimationLoop` drives visual transforms via `SLSTransactionSetWindowTransform`. On spring settle, atomically commit `setLockedBounds` / `OmniBridge_MoveWindowWithGroup` and reset the transform to `.identity`.
- **Test Realignment**: Realign the 4 affected test files (`WindowVisualTransformTests.swift`, `WindowVisualTransformChallengerTests.swift`, `AnimatedLayoutCommitTests.swift`, `Milestone2EmpiricalChallengerTests.swift`).

Full implementation blueprint and replacement snippets are documented in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_1/report.md`.

---

## 5. Verification Method

1. **Test Commands**:
   ```bash
   swift test --filter WindowVisualTransformTests
   swift test --filter WindowVisualTransformChallengerTests
   swift test --filter AnimatedLayoutCommitTests
   swift test --filter Milestone2EmpiricalChallengerTests
   ```
2. **Files to Inspect**:
   - `Sources/OmniCore/WindowVisualTransform.swift`: Verify `init(semantics: = .relativeToFrame)` and resting transforms equal `.identity`.
   - `Sources/OmniCore/LiveWindowManager.swift`: Verify deletion of Stage 1 & 2 in `applyLayoutToDisplayWithSolved` and atomic commit in `handleWindowSettled`.
   - `Sources/OmniCore/CompositorAnimationLoop.swift`: Verify `realRect` resolution order and `.relativeToFrame` usage.
3. **Invalidation Conditions**:
   - Any test assertion failing because `resting != .identity`.
   - Any negative translation $tx < 0$ when animating a window to the right ($X_{\text{target}} > X_{\text{start}}$).
   - Any invocation of `OmniBridge_MoveWindowWithGroup` before physics has settled.
