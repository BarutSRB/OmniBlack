# Analysis: Dynamic Animation Styles & Exit Physics Pipeline (Milestone M3, Features 12 & 13)

**Author**: `teamwork_preview_explorer_m3_gen9_1`  
**Milestone**: M3 (Hyprland Dynamic Animations & Special Workspaces)  
**Target Subsystems**: Sources/OmniCore (`AnimationStyle.swift`, `WindowAnimationGeometry`, `LiveWindowManager.swift`, `CompositorAnimationLoop.swift`, `PhysicsEngine.swift`, `OmniConfig.swift`)  
**Timestamp**: 2026-09-22T04:04:00Z  

---

## 1. Executive Summary

Milestone M3 extends OmniBlack's native macOS WindowServer compositor to achieve feature parity with Hyprland's dynamic window animations. Specifically:
- **Feature 12 (`Hyprland_AnimationStyles`)**: Parameterized `AnimationStyle` supporting `.popin(minPercent: Double)`, directional/auto `.slide(direction: SlideDirection)`, `.slideFade(direction: SlideDirection)`, `.fade`, and `.gnomed`, coupled with `WindowAnimationGeometry` for entrance and exit state calculations.
- **Feature 13 (`Hyprland_ExitPhysics`)**: An unmapping and exit physics pipeline (`dyingWindows`) in `LiveWindowManager`. When a window closes or unmaps, instead of snapping or immediately vanishing, it transitions into a tracked `dyingWindows` state, steps its exit physics (scaling down, sliding offscreen, and fading opacity) to completion, and only then atomically orders the window out via private SkyLight SPI (`SLSTransactionOrderWindow(..., .out)`). Concurrently, remaining windows in the workspace retile immediately to fill the vacated space.

This document presents the detailed architectural design, mathematical formulations, evidence chain from existing implementations, and concrete Swift 6 implementation blueprints for both features.

---

## 2. Codebase Investigation & Evidence Chain

### 2.1 Existing Compositor & Physics Infrastructure

1. **`AnimationCurve.swift`**:
   - Defines `CubicBezierConfig` (presets: `linear`, `ease`, `overshoot`, `hyprlandBezier`) and Newton-Raphson + bisection `CubicBezierSolver` (`AnimationCurve.swift:46-150`).
   - Defines `SpringConfiguration` (mass, stiffness, damping, dampingRatio, angularFrequency) with presets `hyprlandSnappy` ($\zeta=0.82, \omega_n=34.0$), `hyprlandEasy` ($\zeta=0.90, \omega_n=26.0$), `criticallyDamped` ($\zeta=1.0$), and `missionControl` (`AnimationCurve.swift:159-281`).
   - Defines `AnimationCurve` unified enum (`.spring`, `.bezier`).

2. **`PhysicsEngine.swift`**:
   - `SpringState1D` (`PhysicsEngine.swift:7-71`): Closed-form analytical integration for critically damped, underdamped, and overdamped second-order differential equations.
   - `WindowPhysicsFrame` (`PhysicsEngine.swift:76-149`): 5-dimensional physics state $(x, y, w, h, \alpha)$. Evaluates spatial and fine-grained alpha equilibrium (`isSettled`). Supports `retarget` with $C^1$ velocity continuity.
   - `HyprlandPhysicsEngine` (`PhysicsEngine.swift:154-390`): Thread-safe coordinator for active window physics. Provides `animateWindow(wid:from:to:initialVelocity:fromAlpha:toAlpha:initialAlphaVelocity:)`, `onSettle(wid:handler:)`, and `step(dt:)`. Settles windows outside the internal lock to avoid re-entrancy deadlocks.

3. **`WindowVisualTransform.swift`**:
   - Computes affine transformations between presented screen coordinates and window-local surface coordinates under `.absolute` semantics (`WindowVisualTransform.swift:157-195`):
     $$\mathbf{T} = \text{Translation}(-\text{visual.x}, -\text{visual.y}) \times \text{Scale}\left(\frac{\text{backing.w}}{\text{visual.w}}, \frac{\text{backing.h}}{\text{visual.h}}\right)$$
   - Resting transform: $\text{Translation}(-\text{physical.x}, -\text{physical.y})$ (never `.identity`).
   - `WindowTransactionContext.setVisualFrame` and `setRestingFrame` extensions (`WindowVisualTransform.swift:344-379`).

4. **`CompositorAnimationLoop.swift`**:
   - Coordinates 120Hz VBlank ticks via `OmniBridge_CreateDisplayLink` (`CompositorAnimationLoop.swift:173-224`).
   - In `step(dt:)` (`CompositorAnimationLoop.swift:255-409`):
     - Steps `HyprlandPhysicsEngine` $\to$ gets `physicsFrames: [UInt32: CGRect]`.
     - Opens atomic `SLSTransaction` via `WindowServerConnection.withTransaction(synchronous: false)`.
     - Commits visual transform via `txn.setVisualFrame(...)` and opacity via `txn.setAlpha(wid: wid, alpha: alpha)`.
     - When all oscillators settle and grace period expires, transitions to idle.

5. **`LiveWindowManager.swift`**:
   - Currently, `handleWindowCreated` (`LiveWindowManager.swift:743-833`) contains hardcoded popin logic:
     ```swift
     let startW = targetRect.width * 0.87
     let startH = targetRect.height * 0.87
     let startX = targetRect.midX - (startW / 2.0)
     let startY = targetRect.midY - (startH / 2.0)
     let startRect = CGRect(x: startX, y: startY, width: startW, height: startH)
     physics.animateWindow(wid: window.id, from: startRect, to: targetRect, fromAlpha: 0.0, toAlpha: 1.0)
     ```
   - Currently, `handleWindowDestroyed` (`LiveWindowManager.swift:835-855`) immediately removes the window from `trackedWindows` and layout engines without any exit animation:
     ```swift
     let managed = trackedWindows.removeValue(forKey: wid)
     windowClassificationCache.removeValue(forKey: wid)
     if focusedWindowID == wid { focusedWindowID = nil }
     engine.remove(windowID: wid, workspaceID: ws)
     niriEngine.removeWindow(windowID: wid, from: ws)
     applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
     ```
   - Lacks `dyingWindows` state tracking and lacks parameterized exit animations.

6. **Hyprland Reference Implementation (`/Users/barut/OmniWM/Refrences/Hyprland`)**:
   - `WindowAnimationController.cpp:36-49`: `applyPopin` computes centered `ENDSIZE = (GOALSIZE * minPerc)` and `ENDPOS = GOALPOS + GOALSIZE / 2 - ENDSIZE / 2`.
   - `WindowAnimationController.cpp:51-64`: `applyGnomed` squashes height to 0 at window mid-Y.
   - `WindowAnimationController.cpp:66-121`: `applySlide` supports explicit edges (`top`, `bottom`, `left`, `right`) and `.auto` closest monitor-edge calculation by measuring distance from window center to monitor bounding box:
     $$\text{distances} = [\text{mid}.y - \text{mon}.y, \text{mon}.x + \text{mon}.w - \text{mid}.x, \text{mon}.y + \text{mon}.h - \text{mid}.y, \text{mid}.x - \text{mon}.x]$$
   - `WindowFadeout.cpp:51-103`: When a window unmaps, creates a fadeout animation context with `animateOut()`, runs the exit animation, and removes the window upon settling.

---

## 3. Architecture & Design Specification

### 3.1 Parameterized `AnimationStyle`

```swift
/// Specifies the directional vector for slide animations.
public enum SlideDirection: String, Sendable, Hashable, Equatable, Codable, CaseIterable {
    case auto
    case top
    case bottom
    case left
    case right
}

/// Parameterized window animation styles matching Hyprland's visual motion semantics.
public enum AnimationStyle: Sendable, Hashable, Equatable, Codable {
    /// Window scales smoothly from/to a centered fraction of its goal size with opacity fade.
    case popin(minPercent: Double)

    /// Window slides in/out across the specified monitor edge with full opacity.
    case slide(direction: SlideDirection)

    /// Window slides in/out across the specified monitor edge while simultaneously fading opacity.
    case slideFade(direction: SlideDirection)

    /// Window transitions opacity in place with zero spatial motion.
    case fade

    /// Window collapses vertically into a thin horizontal slit at its vertical midpoint.
    case gnomed
}
```

#### Defaults and Convenience Presets
- Standard default popin: `.popin(minPercent: 0.87)`
- Standard default slide: `.slide(direction: .auto)`
- Standard default slideFade: `.slideFade(direction: .auto)`

#### String Representation & Serialization
`AnimationStyle` supports parsing from Hyprland configuration strings:
- `"popin"`, `"popin 80%"`, `"popin 0.8"`
- `"slide"`, `"slide auto"`, `"slide top"`, `"slide bottom"`, `"slide left"`, `"slide right"`
- `"slidefade"`, `"slidefade auto"`, `"slidefade left"`, `"slidefade right"`
- `"fade"`
- `"gnomed"`, `"gnome"`

---

### 3.2 Closest Monitor-Edge Detection Formula

Given window frame $\mathbf{R} = (x, y, w, h)$ and display bounding box $\mathbf{M} = (M_x, M_y, M_w, M_h)$ in macOS CoreGraphics coordinates (where $y$ increases downward):
1. Compute window center:
   $$c_x = x + \frac{w}{2}, \quad c_y = y + \frac{h}{2}$$
2. Compute Euclidean/Manhattan perpendicular distances to the 4 edges:
   - Distance to Top ($y = M_y$):
     $$d_{\text{top}} = |c_y - M_y|$$
   - Distance to Bottom ($y = M_y + M_h$):
     $$d_{\text{bottom}} = |(M_y + M_h) - c_y|$$
   - Distance to Left ($x = M_x$):
     $$d_{\text{left}} = |c_x - M_x|$$
   - Distance to Right ($x = M_x + M_w$):
     $$d_{\text{right}} = |(M_x + M_w) - c_x|$$
3. Select edge $E^* = \arg\min \{ d_{\text{left}}, d_{\text{right}}, d_{\text{top}}, d_{\text{bottom}} \}$.
   Tie-breaking priority order: `.left`, `.right`, `.top`, `.bottom`.

---

### 3.3 `WindowAnimationGeometry`

`WindowAnimationGeometry` calculates the 5D boundary states $((x, y, w, h)_{\text{initial}}, \alpha_{\text{initial}})$ and $((x, y, w, h)_{\text{target}}, \alpha_{\text{target}})$ for entrances and exits:

```swift
public struct WindowAnimationGeometry: Sendable, Equatable {
    public var initialRect: CGRect
    public var targetRect: CGRect
    public var initialAlpha: Float
    public var targetAlpha: Float

    public init(
        initialRect: CGRect,
        targetRect: CGRect,
        initialAlpha: Float = 0.0,
        targetAlpha: Float = 1.0
    ) {
        self.initialRect = initialRect
        self.targetRect = targetRect
        self.initialAlpha = initialAlpha
        self.targetAlpha = targetAlpha
    }

    /// Resolves `.auto` to the nearest monitor edge.
    public static func resolveDirection(
        _ direction: SlideDirection,
        for rect: CGRect,
        in monitorBounds: CGRect
    ) -> SlideDirection {
        guard direction == .auto else { return direction }
        let mid = CGPoint(x: rect.midX, y: rect.midY)
        let distLeft = abs(mid.x - monitorBounds.minX)
        let distRight = abs(monitorBounds.maxX - mid.x)
        let distTop = abs(mid.y - monitorBounds.minY)
        let distBottom = abs(monitorBounds.maxY - mid.y)

        let minDist = min(distLeft, distRight, distTop, distBottom)
        if minDist == distLeft { return .left }
        if minDist == distRight { return .right }
        if minDist == distTop { return .top }
        return .bottom
    }

    /// Computes the offscreen projection rectangle for a given edge.
    public static func edgeOffsetRect(
        for direction: SlideDirection,
        rect: CGRect,
        in monitorBounds: CGRect
    ) -> CGRect {
        switch direction {
        case .left:
            return CGRect(x: monitorBounds.minX - rect.width, y: rect.origin.y, width: rect.width, height: rect.height)
        case .right:
            return CGRect(x: monitorBounds.maxX, y: rect.origin.y, width: rect.width, height: rect.height)
        case .top:
            return CGRect(x: rect.origin.x, y: monitorBounds.minY - rect.height, width: rect.width, height: rect.height)
        case .bottom:
            return CGRect(x: rect.origin.x, y: monitorBounds.maxY, width: rect.width, height: rect.height)
        case .auto:
            let resolved = resolveDirection(.auto, for: rect, in: monitorBounds)
            return edgeOffsetRect(for: resolved, rect: rect, in: monitorBounds)
        }
    }

    /// Computes entrance geometry for a window arriving at `targetRect`.
    public static func makeEntrance(
        targetRect: CGRect,
        style: AnimationStyle,
        monitorBounds: CGRect,
        targetAlpha: Float = 1.0
    ) -> WindowAnimationGeometry {
        let safeTarget = WindowVisualTransform.safeRect(targetRect)
        let safeMon = monitorBounds.isEmpty ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : monitorBounds

        switch style {
        case .popin(let minPercent):
            let p = max(0.01, min(1.0, minPercent))
            let w = max(1.0, safeTarget.width * CGFloat(p))
            let h = max(1.0, safeTarget.height * CGFloat(p))
            let x = safeTarget.midX - (w / 2.0)
            let y = safeTarget.midY - (h / 2.0)
            return WindowAnimationGeometry(
                initialRect: CGRect(x: x, y: y, width: w, height: h),
                targetRect: safeTarget,
                initialAlpha: 0.0,
                targetAlpha: targetAlpha
            )

        case .slide(let dir):
            let startRect = edgeOffsetRect(for: dir, rect: safeTarget, in: safeMon)
            return WindowAnimationGeometry(
                initialRect: startRect,
                targetRect: safeTarget,
                initialAlpha: targetAlpha, // slide maintains opacity
                targetAlpha: targetAlpha
            )

        case .slideFade(let dir):
            let startRect = edgeOffsetRect(for: dir, rect: safeTarget, in: safeMon)
            return WindowAnimationGeometry(
                initialRect: startRect,
                targetRect: safeTarget,
                initialAlpha: 0.0,
                targetAlpha: targetAlpha
            )

        case .fade:
            return WindowAnimationGeometry(
                initialRect: safeTarget,
                targetRect: safeTarget,
                initialAlpha: 0.0,
                targetAlpha: targetAlpha
            )

        case .gnomed:
            let w = safeTarget.width
            let h: CGFloat = 1.0
            let x = safeTarget.origin.x
            let y = safeTarget.midY
            return WindowAnimationGeometry(
                initialRect: CGRect(x: x, y: y, width: w, height: h),
                targetRect: safeTarget,
                initialAlpha: 0.0,
                targetAlpha: targetAlpha
            )
        }
    }

    /// Computes exit geometry for a window departing from `currentRect`.
    public static func makeExit(
        currentRect: CGRect,
        style: AnimationStyle,
        monitorBounds: CGRect,
        currentAlpha: Float = 1.0
    ) -> WindowAnimationGeometry {
        let safeCurrent = WindowVisualTransform.safeRect(currentRect)
        let safeMon = monitorBounds.isEmpty ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : monitorBounds

        switch style {
        case .popin(let minPercent):
            let p = max(0.01, min(1.0, minPercent))
            let w = max(1.0, safeCurrent.width * CGFloat(p))
            let h = max(1.0, safeCurrent.height * CGFloat(p))
            let x = safeCurrent.midX - (w / 2.0)
            let y = safeCurrent.midY - (h / 2.0)
            return WindowAnimationGeometry(
                initialRect: safeCurrent,
                targetRect: CGRect(x: x, y: y, width: w, height: h),
                initialAlpha: currentAlpha,
                targetAlpha: 0.0
            )

        case .slide(let dir):
            let endRect = edgeOffsetRect(for: dir, rect: safeCurrent, in: safeMon)
            return WindowAnimationGeometry(
                initialRect: safeCurrent,
                targetRect: endRect,
                initialAlpha: currentAlpha,
                targetAlpha: currentAlpha // stays visible until offscreen, then ordered out
            )

        case .slideFade(let dir):
            let endRect = edgeOffsetRect(for: dir, rect: safeCurrent, in: safeMon)
            return WindowAnimationGeometry(
                initialRect: safeCurrent,
                targetRect: endRect,
                initialAlpha: currentAlpha,
                targetAlpha: 0.0
            )

        case .fade:
            return WindowAnimationGeometry(
                initialRect: safeCurrent,
                targetRect: safeCurrent,
                initialAlpha: currentAlpha,
                targetAlpha: 0.0
            )

        case .gnomed:
            let w = safeCurrent.width
            let h: CGFloat = 1.0
            let x = safeCurrent.origin.x
            let y = safeCurrent.midY
            return WindowAnimationGeometry(
                initialRect: safeCurrent,
                targetRect: CGRect(x: x, y: y, width: w, height: h),
                initialAlpha: currentAlpha,
                targetAlpha: 0.0
            )
        }
    }
}
```

---

### 3.4 Unmapping / Exit Physics Pipeline (`dyingWindows`)

#### 1. Lifecycle State Machine
```
[Tracked Window]
       │
       ▼ (Window unmapped / closed / destroyed)
  ┌────────────────────────────────────────────────────────┐
  │ Remove from Layout Tree (DwindleTree / NiriRibbon)     │
  │ Remaining windows immediately retile to fill space     │
  └────────────────────────┬───────────────────────────────┘
                           │
             animated && effectiveAnimationsEnabled?
             ├── NO ──> [Atomic SLSTransactionOrderWindow(wid, .out)] ──> [Removed]
             └── YES
                  │
                  ▼
  ┌────────────────────────────────────────────────────────┐
  │ Enter `dyingWindows[wid]` State                        │
  │ Compute Exit Geometry via `WindowAnimationGeometry`    │
  │ Register 5D Physics Spring in `HyprlandPhysicsEngine`  │
  └────────────────────────┬───────────────────────────────┘
                           │
                           ▼ (120Hz VBlank DisplayLink)
  ┌────────────────────────────────────────────────────────┐
  │ `CompositorAnimationLoop.step(dt:)`                    │
  │ Computes visual transform: Tx(-visual) * Scale         │
  │ Modulates alpha: 1.0 -> 0.0                            │
  │ Atomically commits via SLSTransaction                  │
  └────────────────────────┬───────────────────────────────┘
                           │
                           ▼ (Physics Settles: displacement < 0.1, velocity < 0.5)
  ┌────────────────────────────────────────────────────────┐
  │ `handleDyingWindowSettled(wid:)`                       │
  │ Atomic SLSTransaction:                                 │
  │   - txn.order(wid: wid, mode: .out)                    │
  │   - txn.clearLockedBounds(wid: wid)                    │
  │   - txn.setAlpha(wid: wid, alpha: 0.0)                 │
  │ Remove from `dyingWindows`                             │
  └────────────────────────────────────────────────────────┘
```

#### 2. `DyingWindowState` Definition
```swift
public struct DyingWindowState: Sendable, Equatable {
    public let windowID: WindowID
    public let displayID: CGDirectDisplayID
    public let workspaceID: UInt64
    public let initialRect: CGRect
    public let targetRect: CGRect
    public let initialAlpha: Float
    public let targetAlpha: Float
    public let style: AnimationStyle
    public let physicalSize: CGSize?
    public let restingFrame: CGRect
    public let startTime: Double

    public init(
        windowID: WindowID,
        displayID: CGDirectDisplayID,
        workspaceID: UInt64,
        initialRect: CGRect,
        targetRect: CGRect,
        initialAlpha: Float,
        targetAlpha: Float,
        style: AnimationStyle,
        physicalSize: CGSize?,
        restingFrame: CGRect,
        startTime: Double = CACurrentMediaTime()
    ) {
        self.windowID = windowID
        self.displayID = displayID
        self.workspaceID = workspaceID
        self.initialRect = initialRect
        self.targetRect = targetRect
        self.initialAlpha = initialAlpha
        self.targetAlpha = targetAlpha
        self.style = style
        self.physicalSize = physicalSize
        self.restingFrame = restingFrame
        self.startTime = startTime
    }
}
```

#### 3. Modifications in `LiveWindowManager`
1. Add property:
   ```swift
   public private(set) var dyingWindows: [WindowID: DyingWindowState] = [:]
   public var defaultAnimationStyle: AnimationStyle = .popin(minPercent: 0.87)
   public var onDyingWindowSettled: (@Sendable (WindowID) -> Void)?
   ```
2. In `handleWindowCreated`:
   - If `wid` is in `dyingWindows`, remove it and cancel active exit animation (`physicsEngine?.cancelAnimation(wid:)`).
   - Use `WindowAnimationGeometry.makeEntrance` with the window's `animationStyle ?? defaultAnimationStyle` to calculate `initialRect` and `initialAlpha`, replacing the hardcoded 87% popin.
3. In `handleWindowDestroyed`:
   - Remove `managed = trackedWindows.removeValue(forKey: wid)`.
   - Remove from layout engines (`engine.remove`, `niriEngine.removeWindow`).
   - If `animated && effectiveAnimationsEnabled && physicsEngine != nil && connection.isActive`:
     - Obtain `currentRect = currentVisualRect(for: wid) ?? managed.physicalBounds ?? managed.info.bounds`.
     - Obtain `currentAlpha = physicsEngine?.presentedAlpha(for: wid) ?? 1.0`.
     - Compute `geom = WindowAnimationGeometry.makeExit(currentRect: currentRect, style: style, monitorBounds: monBounds, currentAlpha: currentAlpha)`.
     - Store in `dyingWindows[wid]`.
     - Animate in physics engine:
       `physics.animateWindow(wid: wid, from: geom.initialRect, to: geom.targetRect, fromAlpha: geom.initialAlpha, toAlpha: geom.targetAlpha)`
     - Attach settle callback:
       ```swift
       physics.onSettle(wid: wid) { [weak self] settledWID in
           self?.handleDyingWindowSettled(wid: settledWID)
       }
       ```
     - Apply layout to remaining windows:
       `applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)`
   - Else:
     - Order out immediately via `SLSTransactionOrderWindow(txn, wid, .out)`.
     - Clear locked bounds.
     - Apply layout to remaining windows.
4. In `handleDyingWindowSettled(wid:)`:
   - Check and remove from `dyingWindows`.
   - Commit atomic transaction ordering the window out:
     ```swift
     if connection.isActive {
         _ = try? connection.withTransaction(synchronous: false) { txn in
             txn.order(wid: wid, mode: .out)
             txn.clearLockedBounds(wid: wid)
             txn.setAlpha(wid: wid, alpha: 0.0)
         }
     }
     onDyingWindowSettled?(wid)
     ```
5. In `physicalBounds(for:)` and `physicalSize(for:)`:
   - Fallback to check `dyingWindows[wid]` if not found in `trackedWindows[wid]`, so `CompositorAnimationLoop` resolves the window's physical dimensions correctly throughout the exit animation.
6. In `commitRestingGeometry(clearBounds:)`:
   - If clearing bounds or shutting down, cancel all active dying window animations, order them out, and clear `dyingWindows`.

---

## 4. Concurrency & Safety Analysis (Swift 6)

1. **Sendability**:
   - `SlideDirection`: enum with no associated values $\to$ trivially `Sendable, Hashable, Equatable, Codable`.
   - `AnimationStyle`: enum with Double and SlideDirection associated values $\to$ `Sendable, Hashable, Equatable, Codable`.
   - `WindowAnimationGeometry`: value type struct with `CGRect` and `Float` $\to$ `Sendable, Equatable`.
   - `DyingWindowState`: immutable struct of `Sendable` value types $\to$ `Sendable, Equatable`.
2. **Lock Re-entrancy & Deadlock Prevention**:
   - `LiveWindowManager` uses `NSRecursiveLock`. Settle hooks invoked from `HyprlandPhysicsEngine` (`PhysicsEngine.swift:380-386`) are deliberately invoked outside `HyprlandPhysicsEngine`'s internal lock.
   - Settle callbacks re-acquire `LiveWindowManager.lock` safely.
3. **Zero AX Invariant**:
   - Window ordering uses `txn.order(wid: wid, mode: .out)` $\to$ `OmniBridge_TransactionOrderWindow(txn, wid, 0, 0)` $\to$ `s_fn_SLSTransactionOrderWindow`.
   - No `AXUIElement` or Cocoa/AppKit mutations exist in this pipeline.
4. **IEEE-754 Sanitization**:
   - All geometric calculations pass through `WindowVisualTransform.safeRect`, clamping non-finite values and enforcing `minPositiveDimension = 0.001` to prevent division-by-zero singularities.

---

## 5. Acceptance Test Coverage Plan

| Test File | Test Case | Target Invariant |
|---|---|---|
| `AnimationStyleTests.swift` | Popin scale geometry | $0 < \text{minPercent} \le 1.0$, centered origin calculation |
| `AnimationStyleTests.swift` | Slide closest monitor edge | `.auto` resolves accurately to nearest of 4 edges |
| `AnimationStyleTests.swift` | Slide offscreen projection | Window rect placed strictly outside monitor boundary |
| `AnimationStyleTests.swift` | SlideFade alpha modulation | Initial/target alpha follows entrance (0 $\to$ 1) and exit (1 $\to$ 0) |
| `AnimationStyleTests.swift` | Gnomed height squash | Target height is 1.0 (or min positive), centered at midY |
| `AnimationStyleTests.swift` | String parsing roundtrip | "popin 80%", "slide top", "fade", "gnomed" parse and encode |
| `ExitPhysicsPipelineTests.swift` | Unmapping enters dyingWindows | `handleWindowDestroyed` adds to `dyingWindows`, removes from layout |
| `ExitPhysicsPipelineTests.swift` | Remaining windows retile | Non-dying windows immediately receive new layout goals |
| `ExitPhysicsPipelineTests.swift` | Settle orders out | Settle callback commits `SLSTransactionOrderWindow(.out)` |
| `ExitPhysicsPipelineTests.swift` | Rapid re-creation cancellation | Re-creating a dying window aborts exit and resumes as active |
| `ExitPhysicsPipelineTests.swift` | Non-animated immediate exit | When animations disabled, immediate order-out occurs |
| `ExitPhysicsPipelineTests.swift` | Multi-window concurrent dying | Multiple windows closing simultaneously animate independently |

---
