# Technical Analysis Report: WindowVisualTransform Semantics & Layout Transition Pipeline Refactoring (R1 & R2)

**Author**: Explorer 1 (`teamwork_preview_explorer_survey_14_1`)  
**Date**: 2026-09-23  
**Status**: Completed Technical Investigation  
**Scope**: Requirements R1 & R2 (WindowVisualTransform Semantics & Zero Snap-and-Reverse Pipeline)  
**Target Modules**: `Sources/OmniCore/WindowVisualTransform.swift`, `Sources/OmniCore/CompositorAnimationLoop.swift`, `Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/WindowTransaction.swift`, `Sources/OmniCore/PhysicsEngine.swift`, and affected unit test suites in `Tests/OmniCoreTests/`.  
**Explicit Constraint**: Zero modifications to Sizing (#3) / `ClientResizePipeline` / `OmniBridge_ClientResize`.

---

## Executive Summary

OmniBlack's 120Hz compositor animation pipeline suffered from severe visual instability—specifically windows jumping instantly to `(0, 0)` on the display, snapping forward to destination bounds before reversing backwards towards the screen origin, and detached focus borders.

Our code-level technical survey has established the exact root cause:
1. **Flawed Mathematical Mental Model in `WindowVisualTransform.swift` (R1)**:  
   The previous author assumed WindowServer transforms map *Global Screen Space $\to$ Window Surface Space* and implemented `.absolute` semantics with translation vector:
   $$tx = -safePresented.origin.x, \quad ty = -safePresented.origin.y$$
   In reality, WindowServer composites window surfaces *relative to the window's physical server frame* using affine surface transform $M$:
   $$(X_{\text{screen}}, Y_{\text{screen}}) = (X_{\text{physical}}, Y_{\text{physical}}) + (u, v) \cdot M$$
   Applying $tx = -X_{\text{physical}}, ty = -Y_{\text{physical}}$ explicitly forces the surface to render at $(X_{\text{physical}} - X_{\text{physical}}, Y_{\text{physical}} - Y_{\text{physical}}) = (0, 0)$!
   Under the correct `.relativeToFrame` semantics, the transform expresses the relative delta between visual presentation and physical server frame:
   $$tx = X_{\text{presented}} - X_{\text{physical}}, \quad ty = Y_{\text{presented}} - Y_{\text{physical}}$$
   When a window is at rest ($X_{\text{presented}} = X_{\text{physical}}$), $tx = 0, ty = 0$, scale $= 1.0$, and the transform is strictly `CGAffineTransform.identity`.

2. **The "Snap-and-Reverse" Antipattern in `LiveWindowManager.swift` (R2)**:  
   `LiveWindowManager.applyLayoutToDisplayWithSolved` employed a broken 4-stage pipeline:
   - *Stage 1*: Dispatched an asynchronous transaction setting an inverted `.absolute` visual transform ($tx = -currentRect.x$).
   - *Stage 2*: Immediately moved the physical window in WindowServer via unbatched `OmniBridge_MoveWindowWithGroup(cid, wid, targetBounds.origin)`, snapping the physical frame to the destination before the animation even began!
   - *Stage 3*: Initiated physics spring from $currentRect$ to $targetRect$.
   - *Stage 4*: On spring settle, called `handleWindowSettled` to commit resting frame.
   Because Stage 2 snapped the physical window forward, and Stage 1 + Stage 3 applied a backwards-growing negative translation vector, the window visibly jumped forward, then animated backwards toward $(0, 0)$.

3. **Solution Architecture**:
   - Make `.relativeToFrame` the default and primary semantics throughout `WindowVisualTransform.swift`, `CompositorAnimationLoop.swift`, `LiveWindowManager.swift`, and `WindowTransaction.swift`.
   - Eliminate Stage 1 and Stage 2 from `applyLayoutToDisplayWithSolved`. During animations, the physical window server frame remains **completely steady** at its current physical bounds.
   - At 120Hz display ticks, `CompositorAnimationLoop` drives visual translation and scaling via `SLSTransactionSetWindowTransform` using $(X_v - X_{\text{phys}}, Y_v - Y_{\text{phys}})$.
   - Upon spring settling, `handleWindowSettled` atomically commits the final physical bounds (`setLockedBounds` / `OmniBridge_MoveWindowWithGroup`) and restores the transform to `.identity` in a single atomic transaction.
   - Realign all unit test suites that previously asserted negative coordinates or non-identity resting transforms.

---

## 1. Deep Dive: Requirement R1 (WindowVisualTransform Semantics)

### 1.1 Root Cause & Mathematical Analysis

In `Sources/OmniCore/WindowVisualTransform.swift`, `TransformSemantics` was defined with two cases:
```swift
public enum TransformSemantics: Sendable, Equatable, Hashable, CaseIterable, CustomStringConvertible {
    case absolute
    case relativeToFrame
}
```
In `WindowVisualTransform.screenTransform` (lines 167–194):
```swift
        switch semantics {
        case .absolute:
            let rawSX = backingSize.width / safePresented.width
            let rawSY = backingSize.height / safePresented.height
            let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

            return concat(
                translation: CGPoint(x: -safePresented.origin.x, y: -safePresented.origin.y),
                scale: CGSize(width: sx, height: sy),
                semantics: .absolute
            )

        case .relativeToFrame:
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
        }
```
And `concat` (lines 103–125):
```swift
        switch semantics {
        case .absolute:
            return CGAffineTransform(translationX: tx, y: ty)
                .concatenating(CGAffineTransform(scaleX: sx, y: sy))

        case .relativeToFrame:
            return CGAffineTransform(scaleX: sx, y: sy)
                .concatenating(CGAffineTransform(translationX: tx, y: ty))
        }
```

#### Why `.absolute` is Fundamentally Broken
1. **Coordinate Space Reversal**:  
   Under `.absolute`, `tx = -safePresented.origin.x`. The author believed that because a point $(x, y)$ inside a window has surface coordinates $(u, v) = (x - x_0, y - y_0)$, WindowServer required a matrix that transformed screen coordinates into surface coordinates.  
   However, `SLSTransactionSetWindowTransform` does **not** map screen coordinates to surface coordinates; it maps **surface coordinates to screen coordinates relative to the window's physical origin**.
2. **Double Origin Cancellation Leading to (0, 0)**:  
   WindowServer's compositor composites the window at:
   $$X_{\text{draw}} = X_{\text{physical}} + tx$$
   If $tx = -X_{\text{presented}}$ and the window is at rest ($X_{\text{physical}} = X_{\text{presented}}$):
   $$X_{\text{draw}} = X_{\text{physical}} - X_{\text{physical}} = 0$$
   $$Y_{\text{draw}} = Y_{\text{physical}} - Y_{\text{physical}} = 0$$
   Every resting window was shifted to the top-left origin $(0, 0)$ of the display!
3. **Inverted Scale Ratio**:  
   Under `.absolute`, $sx = \text{backingSize.width} / \text{safePresented.width}$. When shrinking a window to 50% size, $safePresented.width = 0.5 \times backingSize.width \implies sx = 2.0$. The matrix magnified the surface by 2x instead of scaling down to 0.5x!

#### Mathematical Proof of `.relativeToFrame` Correctness
In `.relativeToFrame`:
1. Scale ratio:
   $$s_x = \frac{W_{\text{presented}}}{W_{\text{backing}}}, \quad s_y = \frac{H_{\text{presented}}}{H_{\text{backing}}}$$
2. Translation deltas:
   $$\Delta x = X_{\text{presented}} - X_{\text{physical}}, \quad \Delta y = Y_{\text{presented}} - Y_{\text{physical}}$$
3. Matrix concatenation ($S \times T$):
   $$M = \begin{pmatrix} s_x & 0 & 0 \\ 0 & s_y & 0 \\ \Delta x & \Delta y & 1 \end{pmatrix}$$
4. Surface point $(u, v) \in [0, W_{\text{backing}}] \times [0, H_{\text{backing}}]$ composited at screen coordinates:
   $$X_{\text{screen}} = X_{\text{physical}} + \Delta x + u \cdot s_x = X_{\text{physical}} + (X_{\text{presented}} - X_{\text{physical}}) + u \cdot \frac{W_{\text{presented}}}{W_{\text{backing}}} = X_{\text{presented}} + u \cdot s_x$$
   - At the surface origin $(0, 0)$:
     $$X_{\text{screen}} = X_{\text{presented}}, \quad Y_{\text{screen}} = Y_{\text{presented}}$$
   - At the surface bottom-right corner $(W_{\text{backing}}, H_{\text{backing}})$:
     $$X_{\text{screen}} = X_{\text{presented}} + W_{\text{presented}} = \text{maxX}_{\text{presented}}$$
     $$Y_{\text{screen}} = Y_{\text{presented}} + H_{\text{presented}} = \text{maxY}_{\text{presented}}$$
   The window surface covers **precisely** $presentedRect$ on the screen.

### 1.2 Why Resting Windows Must Have Transform Strictly Equal to `CGAffineTransform.identity`

When a window is at rest at its solved layout position:
1. $X_{\text{presented}} = X_{\text{physical}} \implies \Delta x = 0$.
2. $Y_{\text{presented}} = Y_{\text{physical}} \implies \Delta y = 0$.
3. For all normally-sized windows (where $W_{\text{backing}} = W_{\text{presented}}$):
   $$s_x = 1.0, \quad s_y = 1.0$$
4. Substituting into matrix $M$:
   $$M_{\text{resting}} = \begin{pmatrix} 1 & 0 & 0 \\ 0 & 1 & 0 \\ 0 & 0 & 1 \end{pmatrix} \equiv \text{CGAffineTransform.identity}$$

#### Four Critical System Invariants Guaranteed by $M_{\text{resting}} \equiv \mathbf{I}$:
1. **Hit-Testing & Input Event Alignment**:  
   WindowServer routes mouse hover, clicks, and drag events using the physical window bounds. When $M = \mathbf{I}$, the physical frame and the rendered pixels coincide down to the subpixel. When $M \neq \mathbf{I}$, mouse clicks fall into empty space while visual buttons fail to respond.
2. **Drop Shadow & Window Frame Attachment**:  
   macOS WindowServer generates native shadows and manages movement groups (`SLSMoveWindowWithGroup`) relative to the physical frame. A non-identity resting transform detaches the window content from its native shadow and attached accessories (such as `HardwareBorderWindow`).
3. **GPU Compositor Bypass & Crisp Vector Typography**:  
   When a window transform is `.identity`, WindowServer's compositor can bypass bilinear texture filtering shaders, rendering backing store text and UI controls at 1:1 pixel perfection. Any residual non-identity affine transform forces continuous texture sampling and text blurring.
4. **Consistency with `setTile` in `WindowTransaction.swift`**:  
   In `WindowTransaction.swift:208`, steady-state tiling explicitly commits `txn.setTransform(wid: wid, transform: .identity)`. The rest of the codebase was in direct contradiction with this contract.

---

## 2. Deep Dive: Requirement R2 (Layout Transition Pipeline Refactoring)

### 2.1 The Legacy 4-Stage "Snap-and-Reverse" Pipeline

In `Sources/OmniCore/LiveWindowManager.swift` (lines 1909–1992), the layout transition pipeline was implemented as follows:
```swift
if animated && effectiveAnimationsEnabled, let physics = physicsEngine, connection.isActive {
    // --- STAGE 1: Pre-commit visual frame matching current position ---
    _ = try? connection.withTransaction(synchronous: false) { [self] txn in
        for (wid, _, targetRect) in toPosition {
            let currentRect = self.currentVisualRect(for: wid) ?? targetRect
            let physSize = self.physicalSize(for: wid) ?? targetRect.size
            txn.setVisualFrame(wid: wid, visual: currentRect, real: targetRect, physicalSize: physSize, semantics: .absolute)
            ...
        }
        ...
    }

    // --- STAGE 2: WindowServer physical movement and geometry update ---
    for (wid, _, targetRect) in toPosition {
        applyWindowServerGeometry(wid: wid, targetBounds: targetRect)
    }

    // --- STAGE 3: Register physics spring goal WITHOUT committing setTile(final) ---
    for (wid, _, targetRect) in toPosition {
        let currentRect = self.currentVisualRect(for: wid) ?? targetRect
        if currentRect != targetRect {
            physics.animateWindow(wid: wid, from: currentRect, to: targetRect)
        }
    }

    // --- STAGE 4: Settle hook commits setRestingFrame ---
    for (wid, _, targetRect) in toPosition {
        let currentRect = self.currentVisualRect(for: wid) ?? targetRect
        if currentRect != targetRect {
            physics.onSettle(wid: wid) { [weak self] settledWID in
                guard let self = self else { return }
                self.handleWindowSettled(wid: settledWID, restingFrame: targetRect)
            }
        }
        ...
    }
}
```

#### Anatomical Failure Breakdown of the 4-Stage Pipeline:
1. **Premature Physical Move (Stage 2)**:  
   `applyWindowServerGeometry` directly executes:
   `OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, targetBounds.origin)`
   This is an **unbatched direct CGS IPC call** outside any transaction. The physical window origin jumps immediately from $X_{\text{start}}$ to $X_{\text{target}}$ on screen before the animation even starts.
2. **Race Condition Between Stage 1 and Stage 2**:  
   Stage 1 is submitted asynchronously (`synchronous: false`). Stage 2 fires synchronous CGS Mach messages. WindowServer receives Stage 2's physical move either before or after Stage 1, producing an unavoidable visible single-frame snap.
3. **Compound Reversal Vector**:  
   In Stage 1, the transform was calculated as $tx = -currentRect.origin.x$ under `.absolute`.  
   When Stage 2 shifted the physical origin to $targetRect.origin.x$, the window rendered at:
   $$X_{\text{render}} = targetRect.origin.x - currentRect.origin.x$$
   Then Stage 3 began stepping physics from $currentRect$ to $targetRect$.  
   As $visualRect.x$ grew from $currentRect.x$ to $targetRect.x$, $tx = -visualRect.x$ became more and more negative.  
   The rendered position progressed from $(targetRect.x - currentRect.x)$ down to $(targetRect.x - targetRect.x) = 0$!  
   The window visibly snapped forward, then animated backwards until it hit $(0, 0)$.

### 2.2 The Refactored Zero Snap-and-Reverse Pipeline

The cardinal law of hardware-accelerated compositor animation:
> **Never displace the physical window server frame while an animation is in flight.**  
> Keep the physical frame fixed at its initial resting coordinates. Modulate the visual appearance purely via `SLSTransactionSetWindowTransform`. When and only when the animation settles into equilibrium, atomically commit the new physical bounds and reset the transform to `identity`.

#### Step-by-Step Architecture of the Refactored Pipeline:

```
[ Layout Event Triggered: New Target Rects Solved ]
                       │
                       ▼
 ┌────────────────────────────────────────────────────────┐
 │ 1. Inactive/Active Tab Group Visibility & Z-Order      │
 │    Committed in lightweight initial transaction        │
 └─────────────────────┬──────────────────────────────────┘
                       │
                       ▼
 ┌────────────────────────────────────────────────────────┐
 │ 2. Physical Frame Kept Steady                          │
 │    DO NOT call OmniBridge_MoveWindowWithGroup!         │
 │    DO NOT call setLockedBounds to targetRect!          │
 │    managed.physicalBounds remains at startRect         │
 └─────────────────────┬──────────────────────────────────┘
                       │
                       ▼
 ┌────────────────────────────────────────────────────────┐
 │ 3. Physics Spring Registration                         │
 │    physics.animateWindow(wid, from: current, to: target│
 │    physics.onSettle(wid) -> handleWindowSettled        │
 └─────────────────────┬──────────────────────────────────┘
                       │
                       ▼
 ┌────────────────────────────────────────────────────────┐
 │ 4. 120Hz CompositorAnimationLoop Execution             │
 │    realRect = physicalBounds (startRect)               │
 │    visualRect = physicsEngine.presentedRect            │
 │    dx = visualRect.x - realRect.x                      │
 │    dy = visualRect.y - realRect.y                      │
 │    SLSTransactionSetWindowTransform(Translation(dx, dy)│
 │    Window glides seamlessly toward target!             │
 └─────────────────────┬──────────────────────────────────┘
                       │ (Spring Settles: current == target)
                       ▼
 ┌────────────────────────────────────────────────────────┐
 │ 5. Atomic Settle Commit (handleWindowSettled)          │
 │    Single Atomic SLSTransaction:                       │
 │      txn.setLockedBounds(wid, restingFrame)            │
 │      txn.setTransform(wid, .identity)                  │
 │      txn.setAlpha(wid, 1.0)                            │
 │    OmniBridge_MoveWindowWithGroup(restingFrame.origin) │
 │    managed.physicalBounds = restingFrame               │
 └────────────────────────────────────────────────────────┘
```

### 2.3 Frame Handling During CompositorAnimationLoop

In `Sources/OmniCore/CompositorAnimationLoop.swift`, lines 324–333 previously evaluated:
```swift
let realRect: CGRect
if isOverviewActive {
    realRect = overviewEngine.closedFrame(for: wid) ?? visualRect
} else if let target = physicsEngine.targetRect(for: wid) {
    realRect = target
} else if let prov = frameProvider?(wid) {
    realRect = prov
} else {
    realRect = visualRect
}
```
Evaluating `physicsEngine.targetRect` **before** `frameProvider` corrupted the coordinate space during animations by treating the window as if it were already at `targetRect`.

#### Required `realRect` Resolution Order:
```swift
let realRect: CGRect
if isOverviewActive {
    realRect = overviewEngine.closedFrame(for: wid) ?? visualRect
} else if let prov = frameProvider?(wid) {
    // 1. Primary authority: Real physical bounds from LiveWindowManager
    realRect = prov
} else if let initial = physicsEngine.initialRect(for: wid) {
    // 2. Fallback: Initial starting frame recorded when animation began
    realRect = initial
} else if let target = physicsEngine.targetRect(for: wid) {
    // 3. Fallback: Target frame if already settled or unstarted
    realRect = target
} else {
    realRect = visualRect
}
```

In `Sources/OmniCore/PhysicsEngine.swift`, `WindowPhysicsFrame` must store `public let initialRect: CGRect` initialized from `current` in `init(...)`, with `public func initialRect(for wid: UInt32) -> CGRect?` exposed on `HyprlandPhysicsEngine`. This guarantees standalone unit tests and isolated components have the correct baseline even if `realFrameProvider` is omitted.

---

## 3. Inventory of Affected Files, Lines, and Proposed Code Changes

### 3.1 `Sources/OmniCore/WindowVisualTransform.swift`

| Lines | Current Implementation | Required Refactoring |
|---|---|---|
| 10–12 | `/// Resting transform is Translation(-frame.origin.x, -frame.origin.y) and NEVER .identity.` | Update doc comment: resting transform under `.relativeToFrame` is strictly `CGAffineTransform.identity`. |
| 60–63 | `public init(semantics: TransformSemantics = .absolute)` | Change default to `semantics: TransformSemantics = .relativeToFrame`. |
| 106 | `semantics: TransformSemantics = .absolute` in `concat(...)` | Change default to `.relativeToFrame`. |
| 161 | `semantics: TransformSemantics = .absolute` in `screenTransform(...)` | Change default to `.relativeToFrame`. |
| 204 | `semantics: TransformSemantics = .absolute` in `restingTransform(...)` | Change default to `.relativeToFrame`. |
| 265 | `semantics: TransformSemantics = .absolute` in `screenToSurface(...)` | Change default to `.relativeToFrame`. |
| 292 | `semantics: TransformSemantics = .absolute` in `surfaceToScreen(...)` | Change default to `.relativeToFrame`. |
| 352 | `semantics: TransformSemantics = .absolute` in `setVisualFrame(...)` | Change default to `.relativeToFrame`. |
| 369 | `semantics: TransformSemantics = .absolute` in `setRestingFrame(...)` | Change default to `.relativeToFrame`. |

### 3.2 `Sources/OmniCore/CompositorAnimationLoop.swift`

| Lines | Current Implementation | Required Refactoring |
|---|---|---|
| 324–333 | `realRect` resolution prioritizes `physicsEngine.targetRect` over `frameProvider`. | Prioritize `frameProvider?(wid)` first, followed by `physicsEngine.initialRect(for: wid)`. |
| 341 | `semantics: .absolute` in `txn.setVisualFrame` | Change to `semantics: .relativeToFrame`. |
| 343 | `WindowVisualTransform(semantics: .absolute)` | Change to `WindowVisualTransform(semantics: .relativeToFrame)`. |
| 367 | `semantics: .absolute` for active border `setVisualFrame` | Change to `semantics: .relativeToFrame`. |
| 369 | `WindowVisualTransform(semantics: .absolute)` for active border | Change to `WindowVisualTransform(semantics: .relativeToFrame)`. |
| 382–396 | Emulated test commit path uses `targetRect` and `.absolute` | Reorder `realRect` resolution and change to `.relativeToFrame`. |
| 410 | Emulated test commit path border transform uses `.absolute` | Change to `.relativeToFrame`. |

### 3.3 `Sources/OmniCore/LiveWindowManager.swift`

| Lines | Current Implementation | Required Refactoring |
|---|---|---|
| 1769 | `txn.setRestingFrame(..., semantics: .absolute)` | Change to `semantics: .relativeToFrame`. |
| 1829–1834 | `handleWindowSettled` calls `setRestingFrame(..., semantics: .absolute)` | Change to `semantics: .relativeToFrame`. Include `OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, restingFrame.origin)`. |
| 1914–1955 | Stages 1 & 2: Pre-commit visual frame with inverted tx and call `applyWindowServerGeometry` | **Delete Stages 1 & 2 entirely**. Keep physical window frame steady at its current physicalBounds. |
| 1957–1963 | Stage 3: Physics animation registration | Retain physics spring registration from `currentRect` to `targetRect`. |
| 1965–1991 | Stage 4: Settle hooks | Retain settle hook to `handleWindowSettled`, and for windows already at target, commit `setRestingFrame(..., semantics: .relativeToFrame)`. |
| 2018 | Immediate non-animated commit uses `.absolute` | Change to `semantics: .relativeToFrame`. |
| 2076, 2085 | `handleWindowSpaceChanged` uses `.absolute` | Change to `semantics: .relativeToFrame`. |
| 3168 | Special workspace transition uses `.absolute` | Change to `semantics: .relativeToFrame`. |

### 3.4 `Sources/OmniCore/WindowTransaction.swift`

| Lines | Current Implementation | Required Refactoring |
|---|---|---|
| 330 | `setVisualFrameThrowing(..., semantics: TransformSemantics = .absolute)` | Change default to `semantics: TransformSemantics = .relativeToFrame`. |
| 341 | `setRestingFrameThrowing(..., semantics: TransformSemantics = .absolute)` | Change default to `semantics: TransformSemantics = .relativeToFrame`. |

### 3.5 `Sources/OmniCore/PhysicsEngine.swift`

| Lines | Required Addition |
|---|---|
| 83–96 | In `WindowPhysicsFrame`, add `public let initialRect: CGRect = current`. |
| 174–182 | In `HyprlandPhysicsEngine.animateWindow`, pass `initialRect`. |
| 210+ | Add `public func initialRect(for wid: UInt32) -> CGRect?` on `HyprlandPhysicsEngine`. |

---

## 4. Test Realignment Analysis

The test suites in `Tests/OmniCoreTests/` contain tests that were intentionally authored to assert the flawed `.absolute` negative-translation behavior. When migrating to `.relativeToFrame`, these assertions will fail unless realigned.

### 4.1 `Tests/OmniCoreTests/WindowVisualTransformTests.swift`

1. **`testRestingTranslationPhysicalRect500_300` (lines 96–123)**:
   - *Current assertion*:
     ```swift
     #expect(resting.tx == -500.0)
     #expect(resting.ty == -300.0)
     #expect(resting != .identity)
     ```
   - *Realigned assertion*:
     ```swift
     #expect(resting == .identity)
     #expect(resting.tx == 0.0)
     #expect(resting.ty == 0.0)
     #expect(resting.a == 1.0)
     #expect(resting.d == 1.0)
     ```
2. **`testInstanceRestingTransformMatchesStatic` (lines 136–147)**:
   - *Current assertion*: Asserted `instanceResult.tx == -350.0`.
   - *Realigned assertion*: Assert `instanceResult == .identity` and matches static method.
3. **`testSendableAndConcurrentInvocation` (lines 431–445)**:
   - *Current assertion*:
     `#expect(resting.tx == -CGFloat(i * 100))`
   - *Realigned assertion*:
     `#expect(resting == .identity)`
4. **`testRestingTransformInvariantRandomizedBoundingBoxes` (lines 467–513)**:
   - *Current assertion*:
     `if abs(x) > 1e-6 || abs(y) > 1e-6 { #expect(resting != .identity) }`
   - *Realigned assertion*:
     Under `.relativeToFrame`, for ANY randomized bounding box, `resting == .identity`.

### 4.2 `Tests/OmniCoreTests/WindowVisualTransformChallengerTests.swift`

1. **`testRestingTransformNeverIdentityForNonZeroOrigin` (lines 13–69)**:
   - *Current suite title*: "Challenger: Resting transform for ANY non-zero origin NEVER returns .identity under .absolute semantics".
   - *Realigned suite title & assertion*: "Challenger: Resting transform for ANY physical rect is STRICTLY .identity under .relativeToFrame semantics".
     Assert `#expect(resting == .identity)` across all test coordinates and sizes!
2. **`testScaleConcatenationOrderMathematicalOracle` (lines 100–174)**:
   - Update to verify $S \times T$ order under `.relativeToFrame`.
3. **`testNegativeCoordinatesMultiDisplayStress` (lines 180–241)**:
   - Lines 205–210: Replace `#expect(resting.tx == -physical.origin.x)` with `#expect(resting == .identity)`.
4. **`testSubnormalAndZeroDimensionProtection` (lines 417–425)**:
   - Replace `#expect(resting != .identity)` with `#expect(resting == .identity)`.

### 4.3 `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift`

1. **`testLockstepBorderBatching` (lines 101–125)**:
   - Line 115:
     ```swift
     let expectedBorderTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
         visual: expectedBorderResolved.surfaceFrame,
         real: initialResolved.surfaceFrame,
         physicalSize: initialResolved.surfaceFrame.size
     )
     ```
   - Target window and border window both assert positive, forward translations matching their in-flight spring displacement.

### 4.4 `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift`

1. **`testLockstepBorderTransformCommit` (lines 55–82)**:
   - Line 68: Update `expectedTx` calculation to use `semantics: .relativeToFrame`.

---

## 5. Verification & Testing Strategy

To independently verify the implementation when executing Milestone 1:

1. **Unit Test Compilation & Execution**:
   ```bash
   swift test --filter WindowVisualTransformTests
   swift test --filter WindowVisualTransformChallengerTests
   swift test --filter AnimatedLayoutCommitTests
   swift test --filter Milestone2EmpiricalChallengerTests
   ```
2. **Whole Suite Run**:
   ```bash
   swift test
   ```
3. **Release Build Validation**:
   ```bash
   swift build -c release
   ```
4. **Mathematical Verification Invariants**:
   - For any bounding rect $R$, `WindowVisualTransform.restingTransform(forPhysicalRect: R) == .identity`.
   - During animation from $R_1$ to $R_2$, $tx(t) = presented.x(t) - R_1.x$, smoothly interpolating from $0.0 \to (R_2.x - R_1.x)$.
   - Neither $tx$ nor $ty$ ever jump to $-R_1.x$ or $-R_2.x$.

---
EOF
