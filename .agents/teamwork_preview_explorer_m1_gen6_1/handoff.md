# Handoff Report: M1 Border Geometry, HardwareBorderView & HardwareBorderWindow

**Agent**: `teamwork_preview_explorer_m1_gen6_1`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Milestone**: M1 (Features 4, 5, 6, 7)  
**Date**: 2026-09-19  

---

## 1. Observation

Direct examination of the OmniBlack codebase revealed the following structural and algorithmic properties:
1. **Existing Window Hosting & Clipping**:
   - In `Sources/OmniUI/HardwareBorderView.swift:164`, `HardwareBorderWindow` is co-located inside `HardwareBorderView.swift` and declared as an `NSWindow` subclass (`public final class HardwareBorderWindow: NSWindow`).
   - In `HardwareBorderView.swift:131-139`, the private SkyLight hardware rim properties are set directly on the root layer:
     ```swift
     layer.rimColor = targetColor
     layer.rimWidth = Double(rimWidth)
     layer.rimOpacity = targetOpacity
     layer.cornerRadii = CACornerRadii(...)
     ```
   - In `HardwareBorderView.swift:245` (`attach`) and line 285 (`updateFrame`), the window frame is sized identically to the target application window frame:
     ```swift
     self.setFrame(frame, display: true)
     self.borderView.frame = CGRect(origin: .zero, size: frame.size)
     ```
     Because `layer.rimWidth` draws the stroke centered or outside the layer's geometric boundary, the straight edges extend beyond the `[0, 0, width, height]` backing surface and are clipped by WindowServer.
2. **Animation Gliding**:
   - In `HardwareBorderView.swift:278-283`:
     ```swift
     if animated {
         NSAnimationContext.runAnimationGroup { context in
             context.duration = 0.15
             context.timingFunction = CAMediaTimingFunction(name: .easeOut)
             self.animator().setFrame(newFrame, display: true)
         }
     }
     ```
     This asynchronous AppKit frame interpolation causes the border window to lag and glide independently of the target window during interactive resizing and window server transactions.
3. **Ordering & WindowServer SPIs**:
   - In `Sources/OmniBridge/include/OmniBridge.h:288`, `CGError OmniBridge_GetWindowLevel(int32_t cid, uint32_t wid, int32_t *outLevel)` queries the WindowServer level.
   - In `Sources/OmniBridge/include/OmniBridge.h:293`, `CGError OmniBridge_TransactionOrderWindow(void *txn, uint32_t wid, int32_t order, uint32_t relWid)` orders windows atomically within transactions.
   - In `Sources/OmniBridge/include/OmniBridge.h:306`, `CGError OmniBridge_TransactionSetWindowSystemLevel(void *txn, uint32_t wid, int32_t level)` sets the WindowServer window level.
   - In `Sources/OmniCore/WindowTransaction.swift:49-62` & `78-87`, `WindowTransactionContext` wraps these calls as `txn.orderWindow(wid:mode:relativeTo:)` and `txn.setSystemLevel(wid:level:)`.
   - In `HardwareBorderView.swift:251`, existing ordering uses public AppKit `self.order(.above, relativeTo: Int(targetWID))` without setting the WindowServer system level, leading to potential z-order mismatch with foreign windows.

---

## 2. Logic Chain

1. **Clearance Formulation**:
   - *From Observation 1*: The outer stroke extends outward by up to $w$ points. To align with the display's physical pixel grid at scale $s$, the clearance margin must be $c(w, s) = \lceil w \cdot s \rceil / s$.
   - For Retina ($s = 2.0$) and $w = 2.5\text{ pt}$, $c = \lceil 5.0 \rceil / 2.0 = 2.5\text{ pt}$.
   - For non-Retina ($s = 1.0$) and $w = 2.3\text{ pt}$, $c = \lceil 2.3 \rceil / 1.0 = 3.0\text{ pt}$.
2. **Surface Outset & Sublayer Inset**:
   - *From Observation 1*: Sizing the window to `surfaceFrame = windowFrame.insetBy(dx: -c, dy: -c).roundedToPhysicalPixels(scale: s)` provides $c$ points of clearance along every edge.
   - Hosting the rim stroke on a dedicated sublayer `rimLayer` positioned at `(c, c)` inside the expanded surface means the stroke extends outward into the clearance area and remains 100% inside `surfaceFrame`. Surface clipping on straight edges is completely eliminated.
   - Setting `rimLayer.cornerCurve = .continuous` delivers Apple's native continuous squircle corner curvature, matching modern macOS application windows.
3. **Panel Hosting & Glideless Positioning**:
   - *From Observation 2*: Replacing `NSWindow` with `NSPanel` (`[.borderless, .nonactivatingPanel]`, `isFloatingPanel = true`) prevents focus stealing.
   - Removing `NSAnimationContext.runAnimationGroup` and `animator().setFrame()` in favor of direct, synchronous `self.setFrame(surfaceFrame, display: true)` eliminates frame gliding and latency.
4. **Atomic Level & Order Synchronization**:
   - *From Observation 3*: By querying target window level using `OmniBridge_GetWindowLevel` and committing both `txn.setSystemLevel(wid: borderWID, level: targetLevel)` and `txn.orderWindow(wid: borderWID, mode: mode, relativeTo: targetWID)` within a single `SLSTransaction`, the border window is positioned at the exact same WindowServer level as the target window. Placing it `.below` allows the target window to occlude the inner area while the outer margin displays the unclipped rim.

---

## 3. Caveats

1. **AppKit vs CoreGraphics Coordinate Space**:
   - AppKit coordinates originate at the bottom-left of the primary display, while CoreGraphics / SkyLight coordinates originate at the top-left.
   - `HardwareBorderManager` already converts between coordinate systems via `cgToCocoa` and `cocoaToCG`. `BorderGeometry` operates strictly on whatever `CGRect` is passed to it, maintaining complete coordinate neutrality.
2. **Headless & Test Environments**:
   - In automated test runners where a live WindowServer connection may not be active or foreign window IDs are mock values, `OmniBridge_GetWindowLevel` will fail. The implementation includes an AppKit fallback path to ensure tests pass without error.
3. **Existing Test Suite Assertions**:
   - Existing tests in `Phase4Tests.swift` and `SingleBorderConcurrencyAndLeakStressTests.swift` asserting `border.frame == targetFrame` must be updated to check `border.windowFrame == targetFrame` and `border.surfaceFrame == expectedSurfaceFrame`.

---

## 4. Conclusion

A complete, drop-in ready specification has been designed and written to:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_1/spec.md`

Key deliverables defined in `spec.md`:
1. **`Sources/OmniCore/BorderGeometry.swift`**:
   - `clearance(width:scale:)` calculating $\lceil w \cdot s \rceil / s$ with defensive bounds.
   - `CGRect.roundedToPhysicalPixels(scale:)` snapping `minX`, `minY`, `maxX`, `maxY`.
   - `resolve(windowFrame:rimWidth:scale:)` returning `ResolvedBorderGeometry` with `surfaceFrame`, `rimLayerFrame`, `backingScale`, and `clearance`.
2. **`Sources/OmniUI/HardwareBorderView.swift`**:
   - Root layer as transparent, non-clipping container (`masksToBounds = false`, `backgroundColor = .clear`).
   - Dedicated `rimLayer` sublayer with `cornerCurve = .continuous`.
   - `updateGeometry(resolved:)` positioning `rimLayer` within `surfaceFrame`.
   - Smooth `CABasicAnimation` color transitions.
3. **`Sources/OmniUI/HardwareBorderWindow.swift`**:
   - `NSPanel` subclass (`[.borderless, .nonactivatingPanel]`, `isFloatingPanel = true`).
   - Dual-frame storage (`windowFrame`, `surfaceFrame`, `backingScale`).
   - Zero `NSAnimationContext` glide.
   - `reorder(mode:targetWindowID:)` via `SLSTransactionSetWindowSystemLevel` and `SLSTransactionOrderWindow`.
   - Movement group locking via `OmniBridge_AddWindowToWindowMovementGroup`.
4. **Test specifications**: Full implementation for `BorderGeometryTests.swift` and updates to `Phase4Tests.swift`.

---

## 5. Verification Method

1. **Inspection of Specifications**:
   - Read `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_1/spec.md` to review the full source code blueprints for `BorderGeometry.swift`, `HardwareBorderView.swift`, and `HardwareBorderWindow.swift`.
2. **Build and Test Verification**:
   - Compile debug build: `swift build` (verifies zero compiler warnings under Swift 6 strict concurrency).
   - Once implemented in M1, run tests: `swift test --filter BorderGeometryTests` and `swift test --filter Phase4Tests`.
3. **Invalidation Conditions**:
   - Any modification that sets `layer.rimWidth` on the root view layer instead of `rimLayer`.
   - Reintroducing `NSAnimationContext.runAnimationGroup` in `HardwareBorderWindow.updateFrame`.
   - Sizing `HardwareBorderWindow` to `windowFrame` instead of `surfaceFrame`.
