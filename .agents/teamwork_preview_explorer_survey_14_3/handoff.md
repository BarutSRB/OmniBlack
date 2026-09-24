# Handoff Report: Focus Border Window Anchoring & Natural Gesture Motion (R4)

**Agent**: Explorer 3 (`teamwork_preview_explorer_survey_14_3`)  
**Parent Agent**: `teamwork_preview_orchestrator_14` (`565f5b08-a2b9-4eba-b97b-1ee30c3d883a`)  
**Milestone**: Survey 14 (M0 Technical Reconnaissance)  
**Deliverable Document**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_3/report.md`  
**Handoff Type**: Hard Handoff (Investigation Complete)  

---

## 1. Observation

Direct code observations from the inspected source files:

1. **`CompositorAnimationLoop.swift:353-375` (Border Transform Batching)**:
   ```swift
   if let border = borderInfo,
      let targetVisualRect = finalFrames[border.targetWindowID] {
       let resolved = BorderGeometry.resolve(
           windowFrame: targetVisualRect,
           rimWidth: border.rimWidth,
           scale: border.backingScale
       )
       let borderVisualRect = resolved.surfaceFrame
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
   }
   ```
   Both `txn.setVisualFrame` and `WindowVisualTransform` are explicitly invoked with `semantics: .absolute`.

2. **`WindowVisualTransform.swift:167-179` (`.absolute` Semantics Translation)**:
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
   Translation is strictly $tx = -safePresented.origin.x, ty = -safePresented.origin.y$.

3. **`HardwareBorderManager.swift:246` & `HardwareBorderWindow.swift:81-95` (Cocoa Coordinate Space)**:
   ```swift
   // HardwareBorderManager.swift:246
   targetFrame = Self.cgToCocoa(cgBounds: cgBounds)

   // HardwareBorderWindow.swift:81-95
   self.windowFrame = frame
   self.surfaceFrame = resolved.surfaceFrame
   super.init(contentRect: resolved.surfaceFrame, ...)
   ```
   The `HardwareBorderWindow` stores `self.surfaceFrame` in **Cocoa screen coordinates** ($Y=0$ at bottom of primary display: $Y_{cocoa} = H_{primaryScreen} - Y_{CG} - H_{window}$).

4. **`main.swift:1866-1873` (Cocoa Frame Passed as Real Frame)**:
   ```swift
   let info = ActiveBorderTrackInfo(
       targetWindowID: wid,
       borderWindowID: UInt32(abw.windowNumber),
       borderRealFrame: abw.surfaceFrame, // Stored in Cocoa coordinates!
       rimWidth: abw.borderWidth,
       backingScale: abw.backingScale
   )
   compositorLoop.setActiveBorder(info)
   ```
   `borderRealFrame` receives `abw.surfaceFrame` (Cocoa space), while `CompositorAnimationLoop`'s `finalFrames` receives window rects in CoreGraphics space ($Y=0$ at top).

5. **`CompositorAnimationLoop.swift:298-304` (Gesture Displacement Injection)**:
   ```swift
   } else if isRibbonActive || abs(ribbonOffset) > 0.1 {
       // Ribbon sliding active: offset regular window frames horizontally
       let baseFrames = !physicsFrames.isEmpty ? physicsFrames : (activeWindowsProvider?() ?? [:])
       for (wid, var rect) in baseFrames {
           rect.origin.x += CGFloat(ribbonOffset)
           finalFrames[wid] = rect
       }
   ```
   Horizontal gesture offset is added to `rect.origin.x`. Under `.absolute` semantics, `txn.setVisualFrame` subsequently maps this to $tx = -visualRect.origin.x = -(realRect.origin.x + ribbonOffset)$.

6. **`WorkspaceSwipeCoordinator.swift:205-215` (Missing Settlement Callback)**:
   ```swift
   if abs(eval.position - targetOffset) < MissionControlConstants.geometricEpsilon &&
      abs(eval.velocity) < MissionControlConstants.flickVelocityThreshold * 0.1 {
       currentOffset = 0.0
       activeWorkspace = destWS
       state = .idle(workspace: destWS)
       return (offset: 0.0, activeWorkspace: destWS, targetWorkspace: destWS, isSettled: true)
   }
   ```
   There is no `onSettled` callback in `WorkspaceSwipeCoordinator` to notify `LiveWindowManager` to switch the active workspace in the layout engine.

7. **Tool Verification**:
   - `swift test --filter RibbonSwipeCoordinatorTests` passes 8/8 tests.
   - `swift test --filter AnimatedLayoutCommitTests` passes 7/7 tests (test lines 115-119 assert `.absolute` semantics).
   - `swift test --filter WindowVisualTransformTests` passes 18/18 tests (test lines 150-157 confirm `restingTransform` under `.relativeToFrame` is strictly `CGAffineTransform.identity`).

---

## 2. Logic Chain

1. **Why the border window flies to `(0, 0)`**:
   - In macOS WindowServer, `SLSTransactionSetWindowTransform(cid, wid, &tx)` sets an affine layer transform evaluated relative to the window's physical origin $(X_{phys}, Y_{phys})$ on the display server screen: $X_{screen} = X_{phys} + T_x$ and $Y_{screen} = Y_{phys} + T_y$.
   - Based on Observation 1 and 2, `CompositorAnimationLoop.step` calculates $T_x = -borderVisualRect.origin.x$ and $T_y = -borderVisualRect.origin.y$.
   - Because the border window's physical position in WindowServer is $X_{phys} \approx borderVisualRect.origin.x$, substituting into the composition equation yields $X_{screen} = X_{phys} - borderVisualRect.origin.x \approx 0$ and $Y_{screen} = Y_{phys} - borderVisualRect.origin.y \approx 0$.
   - Therefore, the border window is displaced directly to `(0, 0)` during animation ticks.
   - Based on Observation 3 and 4, `borderRealFrame` has its vertical origin in Cocoa coordinates ($Y_{cocoa} = H_{screen} - Y_{CG} - H$), whereas `borderVisualRect` has its vertical origin in CoreGraphics coordinates ($Y_{CG}$). If a relative delta $dy$ were calculated without converting coordinates, $dy = Y_{CG} - Y_{cocoa} = 2 Y_{CG} + H - H_{screen}$, throwing the border off-screen.

2. **Why horizontal gestures were inverted**:
   - Based on Observation 5, during gesture tracking, `CompositorAnimationLoop` sets `visualRect.origin.x = realRect.origin.x + offset`.
   - Based on Observation 1 and 2, `setVisualFrame` under `.absolute` semantics computes $T_x = -visualRect.origin.x = -(realRect.origin.x + offset)$.
   - WindowServer computes on-screen position: $X_{screen} = realRect.origin.x + T_x = realRect.origin.x - (realRect.origin.x + offset) = -offset$.
   - Therefore, $\Delta X_{screen} = -\Delta(offset) = -\Delta x_{finger}$. Every positive finger delta translated to negative on-screen displacement, moving windows in the direction opposite to finger motion.
   - Under `.relativeToFrame` semantics, $T_x = dx = visualRect.origin.x - realRect.origin.x = +offset$, yielding $X_{screen} = realRect.origin.x + offset$, restoring 1:1 forward sync with user fingers.
   - Based on Observation 6, when a workspace swipe finished, `WorkspaceSwipeCoordinator` reset `currentOffset` to 0.0 without informing `LiveWindowManager` to switch the active workspace, causing the layout to snap backwards to the original workspace.

---

## 3. Caveats

1. **Scope Boundary**: Sizing issue (#3), `ClientResizePipeline.swift`, and `OmniBridge_ClientResize` were strictly left untouched in accordance with user instructions.
2. **Read-Only Investigation**: No production code files in `Sources/` or `Tests/` were modified during this investigation.
3. **Multi-Monitor Display Topologies**: For secondary displays positioned to the left or above the primary display (negative CoreGraphics coordinates), `HardwareBorderManager.cocoaToCG` must ensure the primary display height ($H_{primary}$) of `NSScreen.screens.first` is used consistently as the reference height.

---

## 4. Conclusion

1. **Focus Border Window Anchoring**:
   - Switch `CompositorAnimationLoop.step` to `.relativeToFrame` semantics for both target windows and the focus border window.
   - In `Sources/omniblackd/main.swift`, convert `abw.surfaceFrame` to CoreGraphics screen space via `HardwareBorderManager.cocoaToCG(cocoaBounds: abw.surfaceFrame)` before passing to `ActiveBorderTrackInfo`.
   - Under `.relativeToFrame`, $dx = borderVisualRect.origin.x - borderRealFrame.origin.x \equiv dx_{target}$ and $dy = borderVisualRect.origin.y - borderRealFrame.origin.y \equiv dy_{target}$, keeping the border window continuously centered around the target window at 120Hz without flying to `(0, 0)`.
2. **Natural Gesture Motion**:
   - Switching `CompositorAnimationLoop` to `.relativeToFrame` eliminates the sign flip ($X_{screen} = realRect.origin.x + offset$), restoring 1:1 natural finger-to-content displacement.
   - Add `public var onSettled: (@Sendable (Int) -> Void)?` to `WorkspaceSwipeCoordinator` and hook it in `main.swift` to invoke `windowManager.switchToWorkspace(destWS, animated: false)`.
3. **Test Realignments**:
   - Update assertions in `AnimatedLayoutCommitTests.swift` (lines 115-119) and `Milestone2EmpiricalChallengerTests.swift` (lines 68-72) to test `.relativeToFrame` instead of `.absolute`.

---

## 5. Verification Method

To independently verify the findings and proposed solutions:

1. **Inspect Source Locations**:
   - `Sources/OmniCore/CompositorAnimationLoop.swift:353-375` (border transform commit).
   - `Sources/OmniCore/WindowVisualTransform.swift:167-195` (`.absolute` vs `.relativeToFrame` math).
   - `Sources/omniblackd/main.swift:1866-1873` (`borderRealFrame: abw.surfaceFrame`).
   - `Sources/OmniCore/WorkspaceSwipeCoordinator.swift:205-215` (spring settlement logic).

2. **Run Test Suites**:
   ```bash
   swift test --filter RibbonSwipeCoordinatorTests
   swift test --filter Milestone2GestureChallengerTests
   swift test --filter WindowVisualTransformTests
   swift test --filter AnimatedLayoutCommitTests
   ```

3. **Invalidation Conditions**:
   - If WindowServer layer transforms `SLSTransactionSetWindowTransform` expected screen-absolute coordinates rather than layer-local coordinates, `.relativeToFrame` would produce displaced windows at rest. (Disproven by `WindowVisualTransformTests:150-157`).
   - If trackpad `posX` was 0 at right and 1 at left. (Disproven by `OmniBridge.h:419`).
