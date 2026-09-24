# Technical Investigation Report: Focus Border Window Anchoring & Natural Gesture Motion (R4)

**Document Reference**: `teamwork_preview_explorer_survey_14_3/report.md`  
**Date**: 2026-09-23  
**Target Milestone**: Survey 14 (M0 Technical Reconnaissance)  
**Investigator**: Explorer 3 (`teamwork_preview_explorer_survey_14_3`)  
**Scope**: R4 (Focus Border Anchoring & Natural Gesture Motion) — Read-Only Investigation  

---

## 1. Executive Summary

This report provides an exhaustive, code-grounded forensic investigation into the two core defects comprising Requirement R4 in OmniBlack:
1. **Focus Border Window Flying to `(0, 0)` During Animations**:
   The active hardware focus border window displaces directly to the screen origin `(0, 0)` during animated transitions due to a fundamental mathematical flaw in `.absolute` transform semantics: `CompositorAnimationLoop.step` computes an affine translation $tx = -borderVisualRect.origin.x, ty = -borderVisualRect.origin.y$. Because macOS `WindowServer` layer transforms (`SLSTransactionSetWindowTransform`) are evaluated relative to a window's physical origin $(X_{phys}, Y_{phys})$, this subtraction directly nullifies the physical position ($X_{screen} = X_{phys} - borderVisualRect.origin.x \approx 0$). This is severely compounded by a coordinate space mismatch where `borderRealFrame` is passed in Cocoa screen coordinates ($Y=0$ at bottom) while `borderVisualRect` is evaluated in CoreGraphics coordinates ($Y=0$ at top).
2. **Inverted Horizontal Trackpad Gestures**:
   Multi-touch trackpad horizontal swipe deltas in `RibbonSwipeCoordinator` and `WorkspaceSwipeCoordinator` are inverted on screen because `CompositorAnimationLoop` adds the gesture offset to the visual frame (`rect.origin.x += offset`), but then applies `.absolute` transform semantics ($tx = -visualRect.origin.x = -(realRect.origin.x + offset)$). In WindowServer, the resulting screen position is $X_{screen} = realRect.origin.x + tx = -offset$, creating an exact negation of the physical finger displacement. Additionally, `WorkspaceSwipeCoordinator` lacks an `onSettled` callback to notify `LiveWindowManager` of space switches, causing windows to snap backwards to the original space upon gesture completion.

Migrating the compositor loop to `.relativeToFrame` semantics ($tx = \Delta x, ty = \Delta y$), strictly passing `borderRealFrame` in CoreGraphics screen coordinates, and connecting `WorkspaceSwipeCoordinator.onSettled` restores continuous anchoring and 1:1 natural gesture synchronization.

---

## 2. Focus Border Window Anchoring

### 2.1 File & Subsystem Inventory

| Subsystem | File Path | Role |
|---|---|---|
| **Compositor Loop** | `Sources/OmniCore/CompositorAnimationLoop.swift` | 120Hz display-synchronized loop calculating target & border visual transforms and batching atomic `SLSTransaction` commits. |
| **Border Manager** | `Sources/OmniUI/HardwareBorderManager.swift` | Coordinates hardware border windows, converts CoreGraphics bounds to Cocoa coordinates, tracks window focus changes. |
| **Border Window** | `Sources/OmniUI/HardwareBorderWindow.swift` | Floating non-activating `NSPanel` hosting the rim layer; adds border to target's `CGSAddWindowToWindowMovementGroup`. |
| **Border Geometry** | `Sources/OmniCore/BorderGeometry.swift` | Pure geometry engine calculating clearance margins $c = \lceil w_{rim} \cdot s \rceil / s$ and pixel-snapped surface frames. |
| **Visual Transforms** | `Sources/OmniCore/WindowVisualTransform.swift` | Affine transform matrix calculator supporting `.absolute` and `.relativeToFrame` semantics. |
| **Daemon Wiring** | `Sources/omniblackd/main.swift` | Instantiates `HardwareBorderManager`, synchronizes `ActiveBorderTrackInfo` to `CompositorAnimationLoop`. |

---

### 2.2 Forensic Analysis: Why Does the Focus Border Window Fly to `(0, 0)`?

The phenomenon where the active border flies to `(0, 0)` during animations is caused by **three compounding defects** in the compositor and UI bridges:

#### Defect 1: Broken `.absolute` Semantics Nullifies WindowServer Position
In `Sources/OmniCore/CompositorAnimationLoop.swift:362-374`:
```swift
txn.setVisualFrame(
    wid: border.borderWindowID,
    visual: borderVisualRect,
    real: border.borderRealFrame,
    physicalSize: border.borderRealFrame.size,
    semantics: .absolute
)
let bTx = WindowVisualTransform(semantics: .absolute).visualTransform(
    visual: borderVisualRect,
    real: border.borderRealFrame,
    physicalSize: border.borderRealFrame.size
)
recordedBorderTransform = (wid: border.borderWindowID, transform: bTx)
```

In `Sources/OmniCore/WindowVisualTransform.swift:167-179`:
```swift
switch semantics {
case .absolute:
    // Scale ratio: surface pixels per presented screen point (Screen -> Surface)
    let rawSX = backingSize.width / safePresented.width
    let rawSY = backingSize.height / safePresented.height
    let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

    return concat(
        translation: CGPoint(x: -safePresented.origin.x, y: -safePresented.origin.y),
        scale: CGSize(width: sx, height: sy),
        semantics: .absolute
    )
```

**Mathematical Proof of Collapse**:
1. In macOS `WindowServer`, `SLSTransactionSetWindowTransform(cid, wid, &tx)` sets an affine layer transform on the window surface.
2. The translation component of `tx` $(T_x, T_y)$ is applied **relative to the window's existing physical origin** $(X_{phys}, Y_{phys})$ on the display server screen:
   $$X_{screen} = X_{phys} + T_x$$
   $$Y_{screen} = Y_{phys} + T_y$$
3. Under `.absolute` semantics, `safePresented` is `borderVisualRect`. The translation is computed as:
   $$T_x = -borderVisualRect.origin.x$$
   $$T_y = -borderVisualRect.origin.y$$
4. When the border window is resting at or near its target position before/during an animation, its physical position in WindowServer is $X_{phys} \approx borderVisualRect.origin.x$ and $Y_{phys} \approx borderVisualRect.origin.y$.
5. Substituting $T_x$ and $T_y$ into WindowServer's composition equation:
   $$X_{screen} = X_{phys} + (-borderVisualRect.origin.x) = X_{phys} - borderVisualRect.origin.x \approx 0$$
   $$Y_{screen} = Y_{phys} + (-borderVisualRect.origin.y) = Y_{phys} - borderVisualRect.origin.y \approx 0$$
6. **Result**: The border window is translated directly to coordinate `(0, 0)` at the very top-left of the display.

#### Defect 2: Cocoa vs CoreGraphics Coordinate System Inversion
In `Sources/OmniUI/HardwareBorderManager.swift:246`:
```swift
targetFrame = Self.cgToCocoa(cgBounds: cgBounds)
```
Where `cgToCocoa` in lines 141-150 computes:
$$Y_{cocoa} = H_{primaryScreen} - Y_{CG} - H_{window}$$

In `Sources/OmniUI/HardwareBorderWindow.swift:78-95`:
```swift
let scale = Self.backingScale(for: frame)
let resolved = BorderGeometry.resolve(windowFrame: frame, rimWidth: rimWidth, scale: scale)
self.windowFrame = frame
self.surfaceFrame = resolved.surfaceFrame
super.init(contentRect: resolved.surfaceFrame, ...)
```
Because `HardwareBorderWindow` is an `NSPanel` (AppKit), `self.surfaceFrame` is stored in **Cocoa coordinates** ($Y=0$ at bottom of screen).

Now examine `Sources/omniblackd/main.swift:1866-1873`:
```swift
let info = ActiveBorderTrackInfo(
    targetWindowID: wid,
    borderWindowID: UInt32(abw.windowNumber),
    borderRealFrame: abw.surfaceFrame,   // <--- STORED IN COCOA SPACE!
    rimWidth: abw.borderWidth,
    backingScale: abw.backingScale
)
compositorLoop.setActiveBorder(info)
```
`borderRealFrame` is passed directly as `abw.surfaceFrame`, which has $Y_{cocoa} = H_{screen} - Y_{CG} - H$.

However, in `Sources/OmniCore/CompositorAnimationLoop.swift:354-361`:
```swift
if let border = borderInfo,
   let targetVisualRect = finalFrames[border.targetWindowID] {
    let resolved = BorderGeometry.resolve(
        windowFrame: targetVisualRect,
        rimWidth: border.rimWidth,
        scale: border.backingScale
    )
    let borderVisualRect = resolved.surfaceFrame
```
`targetVisualRect` comes from `PhysicsEngine` / `LiveWindowManager`, which operates strictly in **CoreGraphics coordinates** ($Y=0$ at top of screen).
Therefore, `borderVisualRect` is in **CoreGraphics coordinates**, while `borderRealFrame` is in **Cocoa coordinates**.

Even if `.relativeToFrame` was evaluated without converting coordinates:
$$dy = borderVisualRect.origin.y - borderRealFrame.origin.y = Y_{CG} - (H_{screen} - Y_{CG} - H) = 2 Y_{CG} + H - H_{screen}$$
This causes the border window to be displaced vertically by hundreds of pixels away from the window surface.

#### Defect 3: Movement Group Interaction with Premature Physical Repositioning
In `Sources/OmniUI/HardwareBorderWindow.swift:141`:
```swift
_ = OmniBridge_AddWindowToWindowMovementGroup(connectionID, targetWID, borderWID)
```
`HardwareBorderWindow` registers `borderWID` into the target window's `CGSAddWindowToWindowMovementGroup`.
In the legacy 4-stage snap-and-reverse pipeline (`LiveWindowManager.swift:1953`), `applyWindowServerGeometry` called `OmniBridge_MoveWindowWithGroup(connectionID, wid, targetBounds.origin)` at the *beginning* of an animation. This physically repositioned the target window and dragged the border window with it to the target position, while the animation loop concurrently applied an inverted visual transform, producing jarring visual artifacts.

---

### 2.3 Visual Frame Calculation in `CompositorAnimationLoop.step`

During each display link tick (at 120Hz, $dt \approx 0.00833\text{s}$), the border's visual frame is calculated as follows:

```
[PhysicsEngine.step(dt)] / [Overview] / [SwipeCoordinator]
                    │
                    ▼
          finalFrames[targetWID] (targetVisualRect in CG Screen Space)
                    │
                    ▼
     BorderGeometry.resolve(windowFrame: targetVisualRect, rimWidth, scale)
                    │
   ┌────────────────┴────────────────┐
   ▼                                 ▼
clearance (points)             pixel snapping (grid)
c = ceil(w * s) / s            roundedToPhysicalPixels(scale)
   │                                 │
   └────────────────┬────────────────┘
                    ▼
   borderVisualRect = resolved.surfaceFrame
   expanded symmetrically by c points on all 4 edges:
   origin.x = snappedTarget.minX - c
   origin.y = snappedTarget.minY - c
   width    = snappedTarget.width + 2*c
   height   = snappedTarget.height + 2*c
```

This math ensures the outer rim stroke of `CALayer.rimWidth` is contained entirely within the border window's backing surface without edge clipping.

---

### 2.4 Correct Coordinate System & Transform for Continuous Anchoring

To keep the border continuously anchored and centered around the target window during animations:

#### 1. Coordinate System Unification
Both `borderVisualRect` and `borderRealFrame` must be expressed in **CoreGraphics global screen coordinates** (origin at top-left of primary screen, $Y$ increases downward).
`HardwareBorderManager` must convert `abw.surfaceFrame` from Cocoa to CoreGraphics before publishing `ActiveBorderTrackInfo`:
```swift
let realFrameCG = HardwareBorderManager.cocoaToCG(cocoaBounds: abw.surfaceFrame)
```
Or `HardwareBorderWindow` must store and expose `surfaceFrameCG`:
```swift
public var surfaceFrameCG: CGRect {
    HardwareBorderManager.cocoaToCG(cocoaBounds: surfaceFrame)
}
```

#### 2. Transform Semantics: `.relativeToFrame`
The affine transform must be evaluated using `.relativeToFrame` semantics:
```swift
let bTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
    visual: borderVisualRect,
    real: border.borderRealFrame,
    physicalSize: border.borderRealFrame.size
)
```

Under `.relativeToFrame`:
$$dx = borderVisualRect.origin.x - borderRealFrame.origin.x$$
$$dy = borderVisualRect.origin.y - borderRealFrame.origin.y$$
$$sx = \frac{borderVisualRect.width}{borderRealFrame.width}$$
$$sy = \frac{borderVisualRect.height}{borderRealFrame.height}$$

**Mathematical Proof of Perfect Center Alignment**:
Since $borderVisualRect = targetVisualRect.insetBy(dx: -c, dy: -c)$ and $borderRealFrame = targetRealFrame.insetBy(dx: -c, dy: -c)$:
$$dx_{border} = (targetVisualRect.minX - c) - (targetRealFrame.minX - c) = targetVisualRect.minX - targetRealFrame.minX = dx_{target}$$
$$dy_{border} = (targetVisualRect.minY - c) - (targetRealFrame.minY - c) = targetVisualRect.minY - targetRealFrame.minY = dy_{target}$$

The border translation delta $dx, dy$ is **identically equal** to the target window translation delta at every single millisecond tick.
When the window is at rest ($borderVisualRect == borderRealFrame$):
$$dx = 0, \quad dy = 0, \quad sx = 1, \quad sy = 1 \implies bTx = \text{CGAffineTransform.identity}$$

#### 3. Atomic Batching in Lockstep
In `CompositorAnimationLoop.step`, both `wid` and `border.borderWindowID` transforms are submitted within the **same `SLSTransaction`**:
```swift
txn.setVisualFrame(
    wid: border.borderWindowID,
    visual: borderVisualRect,
    real: border.borderRealFrame,
    physicalSize: border.borderRealFrame.size,
    semantics: .relativeToFrame
)
```
No AppKit `NSWindow.setFrame` is called during ticks. The border tracks the target window purely via WindowServer affine hardware composition at 120Hz.

---

## 3. Natural Gesture Motion

### 3.1 Gesture Intake Pipeline Architecture

The end-to-end data flow from physical trackpad touches to on-screen window displacement is structured as follows:

```
[Physical Trackpad Touch]
           │
           ▼
[MultitouchSupport.framework] (Private SPI)
           │ MTRegisterContactFrameCallbackWithRefcon
           ▼
[Sources/OmniBridge/OmniBridge.c: OmniBridge_InternalTouchCallback]
           │ Converts MTTouch to OmniTouchContact (normalized posX, posY in [0, 1])
           ▼
[Sources/OmniCore/HardwareTouchListener.swift: handleTouchFrame]
           │ Computes multi-touch centroid, filters count >= 3
           │ deltaNormX = currentCentroid.x - lastCentroid.x
           │ dx = deltaNormX * (travelDistance * gainScaleFactor)  [450.0 pt]
           ▼
[Sources/OmniCore/MultiTouchGestureEngine.swift: touchMoved]
           │ Gating hysteresis check (abs(delta) >= 10 pt)
           │ Directional discrimination (|dy| >= |dx| -> Overview, else -> Ribbon/Workspace)
           ▼
   ┌───────────────────────────────────────────────┐
   ▼                                               ▼
[RibbonSwipeCoordinator.swift]      [WorkspaceSwipeCoordinator.swift]
   │ swipeChanged(deltaX: dx)                      │ swipeChanged(deltaX: dx)
   │ rawDisplacement += deltaX                     │ rawOffset = currentOffset + deltaX
   │ candidateOffset = init + raw                  │ rubberBandFilter.resist(...)
   │ rationalRubberBand(...)                       │
   ▼                                               ▼
currentOffset (Ribbon Camera Offset)         currentOffset (Workspace Offset)
   │                                               │
   └───────────────────────┬───────────────────────┘
                           ▼
          [CompositorAnimationLoop.swift: step(dt)]
                           │
       rect.origin.x += CGFloat(ribbonOffset / workspaceOffset)
                           │
                           ▼
          [WindowVisualTransform (SLSTransaction)]
```

---

### 3.2 Forensic Analysis: Why Were Deltas Inverted / Moving Opposite to Fingers?

#### Defect 1: `.absolute` Transform Semantics Inverted Screen Translation
Trace the exact arithmetic when a user moves fingers across the trackpad:

1. User moves fingers to the **RIGHT**:
   - `posX` increases on the trackpad surface ($0.0 \to 1.0$).
   - `deltaNormX > 0`.
   - `dx > 0` (positive delta in points).
2. `RibbonSwipeCoordinator` (or `WorkspaceSwipeCoordinator`):
   - `rawTrackingDisplacement += deltaX` increases.
   - `currentOffset` becomes **positive** ($+offset$).
3. `CompositorAnimationLoop.step`:
   - Line 302: `rect.origin.x += CGFloat(ribbonOffset)` $\implies visualRect.origin.x = realRect.origin.x + offset$.
   - The visual target rect moved to the right.
4. `CompositorAnimationLoop` commits via `.absolute` semantics:
   - Line 343: `WindowVisualTransform(semantics: .absolute).visualTransform(visual: visualRect, real: realRect, ...)`
   - In `WindowVisualTransform.swift:175`:
     $$T_x = -safePresented.origin.x = -visualRect.origin.x = -(realRect.origin.x + offset)$$
5. `WindowServer` computes on-screen window position:
   $$X_{screen} = realRect.origin.x + T_x = realRect.origin.x - (realRect.origin.x + offset) = -offset$$
6. **The Resulting Discrepancy**:
   $$\Delta X_{screen} = -offset = -\Delta x_{finger}$$
   When the user moved fingers to the **right** ($+dx$), the window on screen displaced to the **left** ($-dx$)!  
   When the user moved fingers to the **left** ($-dx$), the window on screen displaced to the **right** ($+dx$)!

The broken `.absolute` semantics inverted the sign of the displacement on the display scene graph!

#### Defect 2: Missing Settlement Hook in `WorkspaceSwipeCoordinator`
In `Sources/OmniCore/RibbonSwipeCoordinator.swift:76`, a settlement callback exists:
```swift
public var onSettled: (@Sendable (Int) -> Void)? = nil
```
And in `Sources/omniblackd/main.swift:1556-1564`:
```swift
ribbonCoordinator.onSettled = { [weak windowManager, weak ribbonCoordinator] settledColumn in
    Task { @MainActor in
        guard let wm = windowManager else { return }
        let ws = wm.activeWorkspace(for: 0)
        wm.niriEngine.focusColumn(index: settledColumn, in: ws)
        _ = try? wm.syncWithSystem(animated: false)
        ribbonCoordinator?.resetOffset(0.0)
    }
}
```
When a ribbon gesture finishes settling, `wm.niriEngine.focusColumn` updates the active column model, commits resting geometry, and resets the offset.

In contrast, inspect `Sources/OmniCore/WorkspaceSwipeCoordinator.swift:205-215`:
```swift
if abs(eval.position - targetOffset) < MissionControlConstants.geometricEpsilon &&
   abs(eval.velocity) < MissionControlConstants.flickVelocityThreshold * 0.1 {
    currentOffset = 0.0
    activeWorkspace = destWS
    state = .idle(workspace: destWS)
    return (offset: 0.0, activeWorkspace: destWS, targetWorkspace: destWS, isSettled: true)
}
```
`WorkspaceSwipeCoordinator` resets `currentOffset = 0.0` internally, but **has no `onSettled` callback**! It never notifies `LiveWindowManager` to switch the active workspace in the layout engine!
Because `LiveWindowManager` was never informed that the transition completed, `CompositorAnimationLoop` instantly reverted to the window layout of the old workspace, producing an abrupt backwards snap.

---

### 3.3 Ensuring 1:1 Natural Sync with User Fingers

#### 1. Under `.relativeToFrame`, Translation Is Direct ($+1:1$)
When `CompositorAnimationLoop` uses `.relativeToFrame`:
$$dx = visualRect.origin.x - realRect.origin.x = (realRect.origin.x + offset) - realRect.origin.x = +offset$$
The affine transform passed to WindowServer is $T_x = +offset$.
WindowServer calculates:
$$X_{screen} = realRect.origin.x + T_x = realRect.origin.x + offset$$
$$\Delta X_{screen} = +offset = +\Delta x_{finger}$$
The on-screen translation moves in exact 1:1 physical lockstep with the fingers on the trackpad.

#### 2. Physical Interaction Metaphors
- **Niri Ribbon (Canvas Panning)**:
  - Columns $0, 1, 2, \dots$ are laid out from left to right ($X_0 < X_1 < X_2$).
  - When viewing Column 0, Column 1 is off-screen to the right.
  - To bring Column 1 into view, the user drags fingers to the **left** (pulling the canvas leftward).
  - $dx < 0 \implies offset < 0 \implies visualRect.origin.x$ decreases.
  - In `NiriLayoutEngine.swift:1031`:
    `let snappingPoints = columnWorldXs.map { activeX - $0 }`
    For active Column 0 ($activeX = 0$), Column 1 has snapping point $-W_{col} < 0$.
    The negative tracking offset smoothly tracks towards the negative snapping point.
  - Releasing fingers projects momentum and settles on Column 1.
  - Swiping fingers right pulls the canvas rightward, returning to Column 0.
- **Spaces / Workspaces (Window Slide)**:
  - Swiping fingers to the **left** pulls the next workspace (Workspace $N+1$) into view from the right edge ($destWS = activeWorkspace + 1$, $targetOffset = -displayWidth$).
  - Swiping fingers to the **right** pulls the previous workspace (Workspace $N-1$) into view from the left edge ($destWS = activeWorkspace - 1$, $targetOffset = +displayWidth$).

#### 3. Complete Workspace Settlement Wiring
Add an `onSettled` callback to `WorkspaceSwipeCoordinator`:
```swift
public var onSettled: (@Sendable (_ destinationWorkspace: Int) -> Void)? = nil
```
And wire it in `main.swift`:
```swift
workspaceCoordinator.onSettled = { [weak windowManager] destWS in
    Task { @MainActor in
        windowManager?.switchToWorkspace(destWS, animated: false)
    }
}
```

---

## 4. Verification & Testing Matrix

### 4.1 Affected Files Summary

| File | Scope of Required Changes |
|---|---|
| `Sources/OmniCore/CompositorAnimationLoop.swift` | Change all `semantics: .absolute` calls to `semantics: .relativeToFrame` (lines 341, 343, 367, 369, 393, 410). |
| `Sources/omniblackd/main.swift` | In `syncActiveBorderToCompositor()`, convert `abw.surfaceFrame` to CoreGraphics coordinates via `HardwareBorderManager.cocoaToCG(cocoaBounds:)`. Add `workspaceCoordinator.onSettled` hook. |
| `Sources/OmniUI/HardwareBorderWindow.swift` | Provide `public var surfaceFrameCG: CGRect` computed property for clean ergonomics. |
| `Sources/OmniCore/WorkspaceSwipeCoordinator.swift` | Add `public var onSettled: (@Sendable (Int) -> Void)?` invoked when spring converges. |
| `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift` | Update expected border transform assertions from `.absolute` to `.relativeToFrame` (lines 115-119). |
| `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift` | Update expected border transform assertions from `.absolute` to `.relativeToFrame` (lines 68-72). |

---

### 4.2 Test Commands

Run the following test suites to independently verify these behaviors:
```bash
# 1. Verify Ribbon Swipe Coordinator 1:1 displacement & spring ODE
swift test --filter RibbonSwipeCoordinatorTests

# 2. Verify Gesture Kinematics & Touch Listener ingestion
swift test --filter Milestone2GestureChallengerTests
swift test --filter HardwareTouchListenerTests

# 3. Verify Window Visual Transform Semantics (.relativeToFrame vs .absolute)
swift test --filter WindowVisualTransformTests

# 4. Verify Animated Layout Commit & Lockstep Border batching
swift test --filter AnimatedLayoutCommitTests
swift test --filter Milestone2EmpiricalChallengerTests
```

---

## 5. Invalidation Conditions

The conclusions of this report would be invalidated if:
1. macOS `SLSTransactionSetWindowTransform` was proven by live dynamic DTrace probe to expect display-global coordinates rather than window-local coordinates. (Milestone M0 and `WindowVisualTransformTests.swift:150` empirically proved relative transforms produce identity at rest).
2. `HardwareBorderWindow` was hosted inside the target application's window server surface rather than as an independent WindowServer window ID. (Code inspection of `HardwareBorderWindow.swift:14` confirms it is an independent `NSPanel` with its own `windowNumber`).
3. Multitouch trackpad hardware driver delivered normalized coordinates inverted along the X-axis. (Code inspection of `OmniBridge.h:419` and empirical tests in `HardwareTouchListenerTests.swift:340` confirm $0 = \text{left}, 1 = \text{right}$).
