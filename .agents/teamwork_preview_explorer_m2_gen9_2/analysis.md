# Architectural Analysis: Multi-Display Ribbon Registry, Usable Tiling Bounds, and Daemon Integration (Milestone M2)

**Author:** teamwork_preview_explorer_m2_gen9_2  
**Date:** 2026-09-22T03:45:00Z  
**Target Milestone:** Milestone M2 — Niri Infinite Horizontal Scrolling Ribbon Engine (Features 6, 7, 8, 9, 10, 11)  
**Target Subsystems:** `Sources/OmniCore/` (`LiveWindowManager.swift`, `NiriLayoutEngine.swift`, `NiriRibbon.swift`, `NiriColumn.swift`, `NiriAxisSolver.swift`, `RibbonSwipeCoordinator.swift`, `CompositorAnimationLoop.swift`), `Sources/OmniUI/DesktopShellWindow.swift`, `Sources/omniblackd/main.swift`  

---

## 1. Executive Summary & Problem Scope

Milestone M2 introduces a Niri-inspired horizontal scrolling column ribbon layout engine into OmniBlack while preserving full compatibility with the existing Hyprland-style Dwindle binary space partitioning (BSP) tree. To transition from a single-screen desktop paradigm to an enterprise-grade multi-display desktop environment, OmniBlack requires:

1. **A Multi-Display Ribbon Registry:** Managing independent horizontal ribbons for every connected display and virtual workspace, with display-specific usable tiling bounds that dynamically account for menu bars, dock geometries, notch safe areas, and hardware border clearance insets.
2. **Display-Local Coordinate Translation:** Converting abstract ribbon-world coordinates ($X \in [0, \infty)$) into display-local viewport coordinates ($X_{viewport} \in [0, W_{display}]$) and finally into global Quartz screen coordinates, supporting three distinct column centering policies (`.always`, `.onOverflow`, `.never`).
3. **Cross-Display Window Migration:** Providing clean window transfers between ribbons across different physical monitors, atomically managing WindowServer space reassignment via `SLSTransactionMoveWindowsToSpace`, updating tracking metadata, and preserving visual continuity across differing display scales.
4. **Dual-Mode Layout Switching:** Allowing seamless, in-place toggling between Dwindle BSP tiling and Niri infinite ribbons (`omniblackd msg set-layout <dwindle|ribbon>`) without dropping windows or resetting focus.
5. **Continuous 120Hz Gesture Intake:** Coupling raw trackpad contact frames from `MultitouchSupport.framework` through `RibbonSwipeCoordinator` into `LiveWindowManager`'s `CompositorAnimationLoop` at 120Hz ProMotion refresh rates, applying pure 2D affine transforms via `SLSTransaction` to achieve zero-jitter, lockstep-border tracking without frame aliasing or thread contention.

---

## 2. Existing Display, Space, and Workspace Tracking

### 2.1 Code-Level Audit of Existing Components

#### 1. Display Tracking in `LiveWindowManager.swift`
- **State Dictionaries:**
  - `displayTilingAreas: [CGDirectDisplayID: CGRect]` (line 370)
  - `activeWorkspaces: [CGDirectDisplayID: UInt64]` (line 371)
  - `trackedWindows: [WindowID: ManagedWindow]` (line 369)
- **Geometry Refresh:**
  - In `refreshDisplayGeometries()` (lines 434–482):
    ```swift
    var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    if CGGetActiveDisplayList(16, &displayIDs, &count) == .success && count > 0 {
        for i in 0..<Int(count) {
            let did = displayIDs[i]
            let bounds = CGDisplayBounds(did)
            let usable = Self.calculateUsableTilingArea(
                displayBounds: bounds,
                hasStatusBar: hasStatusBar,
                statusBarHeight: statusBarHeight,
                menuBarHeight: menuBarHeight
            )
            displayTilingAreas[did] = usable
            engine.setDisplayArea(usable, for: did)
        }
    }
    ```
- **Usable Area Calculation:**
  - `calculateUsableTilingArea` (lines 418–432) currently computes:
    ```swift
    let topMargin: CGFloat = hasStatusBar ? statusBarHeight : menuBarHeight
    return CGRect(
        x: displayBounds.origin.x,
        y: displayBounds.origin.y + topMargin,
        width: displayBounds.width,
        height: max(100.0, displayBounds.height - topMargin)
    )
    ```
  - **Identified Gap:** The existing implementation only subtracts a static top margin. It **does not subtract dock reservations** (bottom, left, or right), **does not reserve perimeter clearance for the focused hardware border rim**, and assumes a uniform top margin across all monitors regardless of whether secondary displays display a menu bar.

#### 2. Display Tracking in `DesktopShellManager.swift` (`Sources/OmniUI/DesktopShellWindow.swift`)
- `DesktopShellManager` (lines 88–172) is an `@MainActor` class managing `[CGDirectDisplayID: DesktopShellWindow]`.
- Listens to `NSApplication.didChangeScreenParametersNotification` (line 116).
- Iterates `NSScreen.screens`, querying `screen.frame` and mapping the screen number to `CGDirectDisplayID`.
- Creates a borderless `NSWindow` at `kCGDesktopWindowLevel` with `.canJoinAllSpaces`.
- **Coordinate Space Divergence:** `NSScreen.frame` is in Cocoa coordinates (origin at bottom-left of primary screen), whereas `LiveWindowManager` and WindowServer SPIs operate strictly in Quartz coordinates (origin at top-left of primary display).

#### 3. Space Tracking in `SpaceManager.swift` (`Sources/OmniCore/SpaceManager.swift`)
- Calls `OmniBridge_CopyManagedDisplaySpaces(connection.connectionID)` to retrieve WindowServer's space topology (lines 26–37).
- Parses `Display Identifier`, `Current Space.id64` (active space), and the full list of managed space IDs (lines 41–120).
- Correlates display UUIDs with `OmniBridge_CopyDisplayUUID(did)` to link `CGDirectDisplayID` to `activeSpaceID` (lines 138–180).
- In `LiveWindowManager.refreshDisplayGeometries()` (lines 467–481):
  Synchronizes `activeWorkspaces[d.id] = spaceID` and invokes `engine.setActiveWorkspace(spaceID, for: d.id)`.

#### 4. Event Notification Observers
- `LiveEventCoordinator.swift`:
  - Registers `CGDisplayRegisterReconfigurationCallback` (line 341).
  - Listens to `NSApplication.didChangeScreenParametersNotification` (line 345) to trigger `windowManager.refreshDisplayGeometries()`.
- `WindowServerEventObserver.swift`:
  - Subscribes to SkyLight notification 1508 (`kOmniSLSNotifyWindowFocusChanged`).
  - When `wid == 0`, it emits `WindowServerEvent.spaceChanged` (line 46).

---

## 3. Multi-Display Ribbon Registry & Usable Tiling Bounds

### 3.1 Registry Architecture

In Niri's spatial paradigm, a workspace is an infinite horizontal ribbon containing an ordered sequence of columns. In a multi-display macOS system, every connected display $D \in \mathcal{D}$ can independently display a workspace ribbon $W_D \in \mathcal{W}$.

```text
[Display 1: 2560x1440 (Built-in)]                     [Display 2: 3840x2160 (External 4K)]
+-----------------------------------+                 +---------------------------------------------+
| Active Workspace: 1               |                 | Active Workspace: 2                         |
| Usable Bounds: (0, 32, 2560, 1408)|                 | Usable Bounds: (2560, 0, 3840, 2160)        |
| Ribbon: [Col 0] [Col 1] [Col 2]   |                 | Ribbon: [Col 0] [Col 1]                     |
| ViewOffset: 450.0 pt              |                 | ViewOffset: 0.0 pt                          |
+-----------------------------------+                 +---------------------------------------------+
```

The registry must map both:
1. **Per-Workspace Ribbon Storage:** `ribbons: [UInt64: NiriRibbon]` — preserves the full column order, tabbed states, and view offset for each workspace, even when inactive.
2. **Display-to-Active-Workspace Binding:** `displayActiveWorkspaces: [CGDirectDisplayID: UInt64]` — determines which ribbon is currently rendered on each screen.
3. **Display-Specific Usable Bounds:** `displayTilingAreas: [CGDirectDisplayID: CGRect]` — stores the solved usable screen area in Quartz coordinates for each monitor.

### 3.2 Dynamic Usable Tiling Bounds Calculation

To ensure tiled columns do not collide with native macOS chrome or clip hardware borders, the usable bounds calculation must be enhanced:

$$\text{Bounds}_{\text{usable}}(D) = \begin{cases}
X = D_x + \text{Inset}_{\text{left}} + \Delta_{\text{border}} \\
Y = D_y + \text{Inset}_{\text{top}} + \Delta_{\text{border}} \\
W = D_w - (\text{Inset}_{\text{left}} + \text{Inset}_{\text{right}}) - 2 \cdot \Delta_{\text{border}} \\
H = D_h - (\text{Inset}_{\text{top}} + \text{Inset}_{\text{bottom}}) - 2 \cdot \Delta_{\text{border}}
\end{cases}$$

Where:
- $D_x, D_y, D_w, D_h$ are the raw hardware bounds from `CGDisplayBounds(did)`.
- $\Delta_{\text{border}} = \text{BorderGeometry.clearance}(\text{width}: \text{rimWidth}, \text{scale}: \text{backingScale})$ guarantees the hardware border window has sufficient padding at the monitor edges without straight-edge clipping.
- $\text{Inset}_{\text{top}}$:
  - If custom status bar enabled: `statusBarHeight` ($32\,\text{pt}$).
  - Else if menu bar is visible on display $D$: $25\,\text{pt}$ (or $34\text{--}38\,\text{pt}$ if the display features a camera notch, determined via `NSScreen.safeAreaInsets.top`).
- $\text{Inset}_{\text{bottom}}, \text{Inset}_{\text{left}}, \text{Inset}_{\text{right}}$ (Dock Insets):
  - When Apple's Dock is active and pinned to display $D$:
    - Convert `NSScreen.visibleFrame` to Quartz coordinates to extract exact dock reservation.
    - If Dock is auto-hidden or OmniBlack has claimed the `com.apple.dock.server` bootstrap port, dock insets evaluate to $0$.

```swift
public struct UsableTilingBoundsSolver {
    public static func calculate(
        displayID: CGDirectDisplayID,
        displayBounds: CGRect,
        hasStatusBar: Bool,
        statusBarHeight: CGFloat = 32.0,
        menuBarHeight: CGFloat = 25.0,
        dockInsets: NSEdgeInsets = NSEdgeInsetsZero,
        borderClearance: CGFloat = 0.0
    ) -> CGRect {
        let topChrome: CGFloat = hasStatusBar ? statusBarHeight : menuBarHeight
        let effectiveTop = max(topChrome, dockInsets.top) + borderClearance
        let effectiveBottom = dockInsets.bottom + borderClearance
        let effectiveLeft = dockInsets.left + borderClearance
        let effectiveRight = dockInsets.right + borderClearance

        let x = displayBounds.origin.x + effectiveLeft
        let y = displayBounds.origin.y + effectiveTop
        let width = max(200.0, displayBounds.width - (effectiveLeft + effectiveRight))
        let height = max(200.0, displayBounds.height - (effectiveTop + effectiveBottom))

        return CGRect(x: x, y: y, width: width, height: height)
    }
}
```

---

## 4. Viewport Offsets & Coordinate Translations

### 4.1 Coordinate Space Transformations

Niri window layout operates across three distinct coordinate domains:

```text
[1. Ribbon World Coordinates]
X_ribbon: 0.0 ------- [Col 0: w0] -- g -- [Col 1: w1] -- g -- [Col 2: w2] ------> +inf
                              ^
                              | viewOffset (e.g. 400.0 pt)
                              v
[2. Display Viewport Coordinates]
X_viewport = X_ribbon - viewOffset
[ Visible Screen Area: 0.0 ......................... UsableWidth ]

                              v  + Bounds_usable.origin
[3. Global WindowServer Quartz Coordinates]
X_quartz = Bounds_usable.origin.x + X_viewport
Y_quartz = Bounds_usable.origin.y + Y_column_window
```

#### 1. Column Positioning in Ribbon World
Given column widths $w_0, w_1, \dots, w_{n-1}$ and column gap $g$:
$$X_{\text{col}}(0) = 0$$
$$X_{\text{col}}(i) = \sum_{k=0}^{i-1} (w_k + g)$$
The total width of the ribbon is $W_{\text{ribbon}} = \sum_{k=0}^{n-1} w_k + (n-1)g$.

#### 2. Viewport Offset Calculation & Centering Policies
Let $W_{\text{usable}}$ be `displayTilingArea.width`, $i_{\text{active}}$ be `activeColumnIndex`, and $w_{\text{active}}$ be the width of column $i_{\text{active}}$.
The center of the active column in ribbon coordinates is:
$$C_{\text{active}} = X_{\text{col}}(i_{\text{active}}) + \frac{w_{\text{active}}}{2}$$

- **Policy 1: `.always`**  
  The active column is strictly centered on screen:
  $$\text{TargetViewOffset} = C_{\text{active}} - \frac{W_{\text{usable}}}{2}$$
- **Policy 2: `.onOverflow`**  
  - If $W_{\text{ribbon}} \le W_{\text{usable}}$: All columns fit on screen. Offset is anchored at $0$ (or centered globally: $\frac{W_{\text{ribbon}} - W_{\text{usable}}}{2}$).
  - If $W_{\text{ribbon}} > W_{\text{usable}}$: The active column is centered ($\text{TargetViewOffset} = C_{\text{active}} - \frac{W_{\text{usable}}}{2}$).
- **Policy 3: `.never`**  
  The viewport only shifts when the active column extends beyond the visible boundary:
  - If $X_{\text{col}}(i_{\text{active}}) < \text{viewOffset}$:  
    $\text{TargetViewOffset} = X_{\text{col}}(i_{\text{active}})$ (left align).
  - If $X_{\text{col}}(i_{\text{active}}) + w_{\text{active}} > \text{viewOffset} + W_{\text{usable}}$:  
    $\text{TargetViewOffset} = X_{\text{col}}(i_{\text{active}}) + w_{\text{active}} - W_{\text{usable}}$ (right align).
  - Else: $\text{TargetViewOffset} = \text{viewOffset}$ (no scroll).

#### 3. 2-Pass Vertical Axis Solver (`NiriAxisSolver`)
Within column $i$, total usable height $H_{\text{usable}} = \text{displayTilingArea.height}$ is distributed among $M$ windows separated by gap $g$:
- **Pass 1 (Natural Constraint Accumulation):** Sum fixed heights, min/max bounds, and weight proportions.
- **Pass 2 (Height Allocation & Y-Offset Assignment):** Compute $(y_j, h_j)$ for each window $j \in [0, M-1]$.
- For `.tabbed` display mode: All windows share the full column rectangle $(0, 0, w_i, H_{\text{usable}})$, and inactive tabs are hidden/demoted via Z-ordering and alpha.

---

## 5. Cross-Display Window Migration

When moving a window $W$ from Display A ($D_A$, Workspace $S_A$) to Display B ($D_B$, Workspace $S_B$):

```text
Display A (did_A, ws_A)                         Display B (did_B, ws_B)
+-------------------------+                     +-------------------------+
| Ribbon A                |                     | Ribbon B                |
| [Col 0] [Col 1: W]      | -- Migrate W --->   | [Col 0] [Col 1] [Col 2: W]
+-------------------------+                     +-------------------------+
            |                                               ^
            v                                               |
  1. Remove W from Ribbon A                       2. Insert W into Ribbon B
  3. Re-solve Ribbon A on D_A                     4. Re-solve Ribbon B on D_B
            \                                               /
             +---------------------------------------------+
                                     |
                                     v
                 5. Atomic WindowServer SLSTransaction:
                    - Move W to Space S_B (Opcode 0x1B / 0x2A)
                    - Physical Move: _SLSMoveWindowWithGroup to D_B
                    - In-flight visual transform from D_A to D_B
                    - Settle to resting frame on D_B
```

### 5.1 Call Chain & Transaction Sequence

1. **Model Mutation:**
   - Call `niriEngine.expelWindow(windowID: W, workspaceID: S_A)`.
   - If the source column on Ribbon A becomes empty, prune it and update `activeColumnIndex`.
   - Call `niriEngine.insert(window: W, workspaceID: S_B, displayID: did_B)`.
2. **WindowServer Space Reassignment:**
   - If $S_A \neq S_B$, call `txn.moveWindow(wid: W, toSpace: S_B)` (binding WindowServer space assignment via `OmniBridge_TransactionMoveWindowsToSpace`).
3. **Tracking Update:**
   - In `LiveWindowManager`:
     ```swift
     lock.lock()
     if var managed = trackedWindows[W] {
         managed.displayID = did_B
         managed.workspaceID = S_B
         trackedWindows[W] = managed
     }
     lock.unlock()
     ```
4. **Physical Move & Zero-Snap Visual Handoff:**
   - Solved frame on Display B is $R_B$. Current visual frame on Display A is $R_A$.
   - **Stage 1 (Hold Visual Frame):** `txn.setVisualFrame(wid: W, visual: R_A, real: R_B, semantics: .absolute)` keeps the window rendering on Display A without a 1-frame flash.
   - **Stage 2 (Physical Shift):** `OmniBridge_MoveWindowWithGroup(connectionID, W, R_B.origin)` moves WindowServer's internal window coordinates to Display B.
   - **Stage 3 (Cross-Display Animation):** `physicsEngine.animateWindow(wid: W, from: R_A, to: R_B)` animates the window across the screen boundary.
   - **Stage 4 (Settlement Commit):** When settled, `txn.setRestingFrame(wid: W, frame: R_B)` locks the final bounds on Display B.
   - Simultaneously, remaining windows on Display A and Display B are updated in the same `SLSTransaction`.

---

## 6. Dual-Mode Layout Switching (Dwindle $\longleftrightarrow$ Ribbon)

OmniBlack must support runtime switching between Dwindle BSP tiling and Niri horizontal ribbons:

```swift
public enum LayoutMode: String, Sendable, Equatable, Codable {
    case dwindle
    case ribbon
}
```

### 6.1 State Conversion Strategy

| Conversion Path | Source Structure | Target Structure | Algorithm |
|---|---|---|---|
| **Dwindle $\to$ Ribbon** | `DwindleTree` (BSP nodes) | `NiriRibbon` (Columns) | 1. Flatten leaf nodes ordered left-to-right by centroid $x$.<br>2. Tabbed leaf containers become `.tabbed` columns with identical tab order.<br>3. Non-tabbed leaves become individual `.normal` columns.<br>4. Default column width initialized to `1/2` preset or proportion based on prior width.<br>5. Preserve focused window as active column. |
| **Ribbon $\to$ Dwindle** | `NiriRibbon` (Columns) | `DwindleTree` (BSP nodes) | 1. Initialize empty `DwindleTree`.<br>2. Sequentially insert columns left-to-right.<br>3. For `.tabbed` columns, create a single node and call `groupIntoTab` for each member.<br>4. Preserve active tab and focused window. |

### 6.2 Architectural Integration in `LiveWindowManager`

Rather than replacing `DwindleLayoutEngine`, `LiveWindowManager` coordinates both engines:
```swift
public final class LiveWindowManager: @unchecked Sendable {
    public var layoutMode: LayoutMode = .dwindle
    public let dwindleEngine: DwindleLayoutEngine
    public let niriEngine: NiriLayoutEngine

    // engine points to dwindleEngine for backward compatibility with existing tests
    public var engine: DwindleLayoutEngine { dwindleEngine }

    public func setLayoutMode(_ mode: LayoutMode, animated: Bool = true) {
        lock.lock()
        guard mode != layoutMode else {
            lock.unlock()
            return
        }
        layoutMode = mode
        syncLayoutEnginesLocked()
        lock.unlock()

        applyLayoutToAllDisplays(animated: animated)
    }
}
```

In `applyLayoutToDisplayWithSolved`:
```swift
let solved: [WindowID: CGRect]
switch layoutMode {
case .dwindle:
    solved = dwindleEngine.solve(workspaceID: workspaceID, tilingArea: area)
case .ribbon:
    solved = niriEngine.solve(workspaceID: workspaceID, displayID: displayID)
}
```

---

## 7. Continuous Trackpad Gestures & 120Hz Compositor Pipeline

### 7.1 Multi-Touch Gesture Intake Architecture

```text
[Trackpad Hardware]
        | Raw MTContact frames (~125-200 Hz)
        v
[HardwareTouchListener] (Driver Thread)
        | Filter active contacts (state 3/4)
        | Multi-finger centroid & rolling velocity
        v
[MultiTouchGestureEngine] (3-Finger Gating: Hysteresis = 10pt, Angle <= 30 deg)
        |
        +---> Vertical: OverviewLayoutEngine (Mission Control)
        |
        +---> Horizontal: RibbonSwipeCoordinator
                    |
                    +-- 1:1 displacement tracking
                    +-- Rational asymptotic rubber-banding
                    +-- Exponential momentum decay
                    +-- Critically damped harmonic oscillator
```

### 7.2 The Problem of Jitter, Aliasing & Race Conditions

Directly committing `SLSTransaction` on every touch callback from the driver thread produces severe issues:
1. **Thread Race & Lock Contention:** The IOKit touch callback thread (~125–200Hz) and the WindowServer display link thread (120Hz ProMotion) race to lock shared data structures and commit Mach IPC transactions out of order.
2. **Frame Aliasing & Judder:** Committing transactions out of sync with display VBlank causes dropped frames or multiple commits within a single refresh cycle, producing visible stutter.
3. **WindowServer Boundary Thrashing:** Calling physical move SPIs (`_SLSMoveWindow`) during continuous touch interaction forces WindowServer to mutate internal bounds trees 125 times per second.

### 7.3 The Zero-Jitter Solution: Decoupled Producer-Consumer Architecture

```text
[Driver Thread]                                [120Hz VBlank Thread]
HardwareTouchListener                          CompositorAnimationLoop
        |                                              |
        v                                              | VBlank Tick (dt = 8.33ms)
RibbonSwipeCoordinator.gestureChanged(...)             v
Updates internal offset & velocity buffer <--- step(dt) samples RibbonSwipeCoordinator
(Lock-free / fast mutex, NO SLSTransaction)            |
                                                       v
                                               Evaluate visual rects:
                                               X_vis = X_rest + DeltaX_ribbon
                                                       |
                                                       v
                                               Single Atomic SLSTransaction:
                                               - txn.setVisualFrame for all ribbon windows
                                               - txn.setVisualFrame for focused border rim
                                               - Synchronized to hardware VBlank!
```

#### 1. Decoupled State Tracking in `RibbonSwipeCoordinator`
- `gestureChanged(deltaX: Double, velocityX: Double)`:
  - Accumulates delta $X$ with 1:1 displacement.
  - Applies Apple's rational asymptotic rubber-banding at boundaries:
    $$f(x) = \frac{x \cdot d \cdot c}{d + c \cdot x}$$
    where $c = 0.55$, $d = 0.30 \times W_{\text{usable}}$.
  - Smooths release velocity using a time-windowed rolling sample ring buffer ($120\,\text{ms}$ window).
  - **Crucial Invariant:** Performs zero transaction commits and zero AppKit calls.

#### 2. Momentum & Spring Handoff at Lift-Off
- `gestureEnded(releaseVelocityX: Double)`:
  - Projects resting displacement: $x_{\text{proj}} = x_{\text{release}} + v_{\text{release}} \cdot \tau$ ($\tau \approx 0.150\text{--}0.328\,\text{s}$).
  - Evaluates snap target column:
    - If $|v_{\text{release}}| \ge 400.0\,\text{pt/s}$ (flick threshold): override midpoint and snap to adjacent column in flick direction.
    - Else: snap to nearest column boundary ($50\%$ geometric midpoint rule).
  - Transitions state to `.settling` with a critically damped harmonic oscillator ($\zeta = 1.0, \omega_0 \approx 31.62\,\text{rad/s}$):
    $$x(t) = x_{\text{target}} + e^{-\beta t} (y_0 + (\dot{y}_0 + \beta y_0) t)$$
    Guaranteeing exact $C^1$ tangential velocity continuity at release without hesitation or jump.

#### 3. 120Hz Display Link Step & Compositor Commit
- In `CompositorAnimationLoop.step(dt:)`:
  ```swift
  // 1. Step Ribbon Swipe Coordinator
  let ribbonResult = ribbonCoordinator.step(dt: dt)
  let ribbonOffset = ribbonResult.offset

  // 2. Adjust visual frames for all windows on the active display ribbon
  if abs(ribbonOffset) > 0.01 {
      for (wid, rect) in ribbonWindows {
          var visualRect = rect
          visualRect.origin.x += CGFloat(ribbonOffset)
          finalFrames[wid] = visualRect
      }
  }
  ```
- **Pure Affine Transforms:** Windows are positioned via `SLSTransactionSetWindowTransform` (Opcode 0x1C) using `WindowVisualTransform.screenTransform(visual: visualRect, real: restingRect)`.
- **Zero AppKit Work:** WindowServer samples the pre-existing `IOSurface` backing textures without requiring applications to redraw or resize.
- **Lockstep Border Batching:** The focused window's hardware border window has its transform computed via `BorderGeometry.resolve` and batched into the **exact same `SLSTransaction`**, ensuring rim and window move in lockstep without jitter.
- **Settlement Finalization:** When $|x(t) - x_{\text{target}}| < 10^{-4}$ (or $t \ge 375\,\text{ms}$):
  - Final column indices and `viewOffset` are locked into `NiriRibbon`.
  - A single resting geometry commit (`setRestingFrame`) updates WindowServer bounds and resets the affine transform to `Translation(-origin.x, -origin.y)`.

---

## 8. Proposed Interface Contracts for Milestone M2

### 8.1 Niri Layout Engine Models (`Sources/OmniCore/NiriModels.swift`)
```swift
public enum ColumnWidth: Sendable, Hashable, Equatable, Codable {
    case proportion(CGFloat)
    case fixed(CGFloat)

    public static let oneThird = ColumnWidth.proportion(1.0 / 3.0)
    public static let oneHalf = ColumnWidth.proportion(1.0 / 2.0)
    public static let twoThirds = ColumnWidth.proportion(2.0 / 3.0)
    public static let full = ColumnWidth.proportion(1.0)
}

public enum ColumnDisplayMode: Sendable, Hashable, Equatable, Codable {
    case normal
    case tabbed
}

public enum CenterFocusedColumn: String, Sendable, Hashable, Equatable, Codable {
    case always
    case onOverflow = "on-overflow"
    case never
}

public final class NiriWindowNode: @unchecked Sendable, Identifiable {
    public let id: WindowID
    public var windowInfo: WindowInfo
    public var heightConstraint: CGFloat?
    public var weight: CGFloat

    public init(id: WindowID, windowInfo: WindowInfo, heightConstraint: CGFloat? = nil, weight: CGFloat = 1.0) {
        self.id = id
        self.windowInfo = windowInfo
        self.heightConstraint = heightConstraint
        self.weight = weight
    }
}

public final class NiriColumn: @unchecked Sendable, Identifiable {
    public let id: UUID
    public var displayMode: ColumnDisplayMode
    public var width: ColumnWidth
    public var windows: [NiriWindowNode]
    public var activeTileIndex: Int

    public var activeWindowID: WindowID? {
        guard !windows.isEmpty, activeTileIndex >= 0, activeTileIndex < windows.count else { return nil }
        return windows[activeTileIndex].id
    }
}

public final class NiriRibbon: @unchecked Sendable {
    public let workspaceID: UInt64
    public var columns: [NiriColumn]
    public var activeColumnIndex: Int
    public var viewOffset: Double
    public var centerMode: CenterFocusedColumn

    public init(
        workspaceID: UInt64,
        columns: [NiriColumn] = [],
        activeColumnIndex: Int = 0,
        viewOffset: Double = 0.0,
        centerMode: CenterFocusedColumn = .onOverflow
    ) {
        self.workspaceID = workspaceID
        self.columns = columns
        self.activeColumnIndex = activeColumnIndex
        self.viewOffset = viewOffset
        self.centerMode = centerMode
    }
}
```

### 8.2 NiriLayoutEngine Interface (`Sources/OmniCore/NiriLayoutEngine.swift`)
```swift
public final class NiriLayoutEngine: @unchecked Sendable {
    public private(set) var ribbons: [UInt64: NiriRibbon] = [:]
    public private(set) var displayAreas: [CGDirectDisplayID: CGRect] = [:]
    public private(set) var displayActiveWorkspaces: [CGDirectDisplayID: UInt64] = [:]

    public var gap: CGFloat
    public var windowInset: CGFloat

    public init(gap: CGFloat = 8.0, windowInset: CGFloat = 0.0) {
        self.gap = gap
        self.windowInset = windowInset
    }

    public func ribbon(for workspaceID: UInt64) -> NiriRibbon
    public func setDisplayArea(_ area: CGRect, for displayID: CGDirectDisplayID)
    public func setActiveWorkspace(_ workspaceID: UInt64, for displayID: CGDirectDisplayID)

    // Layout Solver
    public func solve(workspaceID: UInt64, displayID: CGDirectDisplayID) -> [WindowID: CGRect]

    // Dynamic Column & Window Operations
    public func insert(window: WindowInfo, target: WindowID? = nil, workspaceID: UInt64, displayID: CGDirectDisplayID)
    public func remove(windowID: WindowID, workspaceID: UInt64)
    public func consumeWindow(windowID: WindowID, workspaceID: UInt64)
    public func expelWindow(windowID: WindowID, workspaceID: UInt64)
    public func switchPresetWidth(windowID: WindowID, workspaceID: UInt64)
    public func toggleColumnTabbed(windowID: WindowID, workspaceID: UInt64)
    public func cycleTab(windowID: WindowID?, forward: Bool, workspaceID: UInt64)
}
```

### 8.3 RibbonSwipeCoordinator Interface (`Sources/OmniCore/RibbonSwipeCoordinator.swift`)
```swift
public final class RibbonSwipeCoordinator: @unchecked Sendable {
    public private(set) var currentOffset: Double
    public private(set) var isTracking: Bool
    public private(set) var isSettling: Bool

    public func gestureBegan(initialOffset: Double)
    public func gestureChanged(deltaX: Double, velocityX: Double)
    public func gestureEnded(releaseVelocityX: Double)
    public func gestureCancelled()
    public func step(dt: Double) -> (offset: Double, isSettled: Bool)
}
```

---

## 9. Conclusion

The architectural investigation confirms that OmniBlack's foundation (Restricted/Private SPI parity, `WindowTransactionContext`, `WindowVisualTransform`, and `CompositorAnimationLoop`) provides the necessary primitives to implement Niri infinite ribbons and 120Hz trackpad gestures with zero regressions.

By decoupling touch ingestion from compositor rendering, computing independent per-display usable tiling bounds, and isolating ribbon coordinate systems, OmniBlack will achieve feature parity with Niri while maintaining full adherence to Swift 6 strict concurrency, the zero-stub policy, and atomic `SLSTransaction` batching.
