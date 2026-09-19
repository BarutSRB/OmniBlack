# Architectural Implementation Plan: Live Window Registry & Overview Grid Solver (Requirement R4)

**Document**: `overview_grid_plan.md`  
**Author**: `teamwork_preview_explorer_m5_1` (Teamwork Explorer / Live Window Registry & Overview Grid Solver Specialist)  
**Date**: September 18, 2026  
**Target Scope**: Requirement R4 (Production Mission Control Overview Integration)  
**Workspace**: `/Users/barut/OmniBlack`  
**References**:
- `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (Update `2026-09-18T10:20:57Z`, Requirement R4)
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md` (Section 3)
- `Sources/OmniCore/OverviewLayoutEngine.swift`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/omniblackd/main.swift:280-333`

---

## 1. Executive Summary & Problem Formulation

In Requirement R4 of the authoritative user request (`ORIGINAL_REQUEST.md`), OmniBlack must transition from static demonstrations to a fully functional, production-grade Mission Control overview mode:
1. **Eliminate Static Mocks**: In `Sources/omniblackd/main.swift:303-333`, overview mode currently operates as an artificial test mode that registers 4 hardcoded fake windows (`wid: 1..4`, "Terminal", "VSCode", "Chrome", "Music"), advances 60 frames, and abruptly terminates the entire process via `exit(0)`.
2. **Wire Real Windows to Overview**: Connect `OverviewLayoutEngine` dynamically to the live list of currently managed application windows tracked by `LiveWindowManager` across all displays and spaces.
3. **Generalize Spatial Grid Layout**: Ensure `OverviewLayoutEngine` calculates unoccluded, aspect-ratio-preserving, non-overlapping grid layout rectangles for arbitrary window counts ($N = 1, 2, \dots, 30+$).
4. **Preserve and Restore Desktop Geometry**: Ensure pre-overview window frames are captured with sub-pixel fidelity so that exiting overview smoothly restores all windows to their exact tiled/floating desktop coordinates.

This document details the architectural design, mathematical solver models, Swift 6 strict concurrency guarantees, and drop-in code recipes to implement these capabilities without regression.

---

## 2. Forensic Analysis of Current Implementation

### 2.1 The 4-Mock Window Demo & Premature Termination in `main.swift`

In `Sources/omniblackd/main.swift:302-333`:
```swift
// Handle Overview Demonstration Commands
if let testMode = config.testOverview {
    print("[*] Running Mission Control overview demonstration (mode: \(testMode))...")
    // Register 4 mock windows
    overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 500), title: "Terminal", appName: "com.apple.Terminal")
    overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 900, y: 50, width: 950, height: 500), title: "Editor", appName: "com.microsoft.VSCode")
    overviewEngine.registerWindow(windowID: 3, closedFrame: CGRect(x: 50, y: 600, width: 900, height: 420), title: "Browser", appName: "com.google.Chrome")
    overviewEngine.registerWindow(windowID: 4, closedFrame: CGRect(x: 1000, y: 600, width: 850, height: 420), title: "Music", appName: "com.apple.Music")

    if testMode == "open" || testMode == "toggle" {
        overviewEngine.openOverview()
    } else {
        overviewEngine.closeOverview()
    }

    var frameCount = 0
    let dt = 1.0 / 120.0
    while frameCount < 60 {
        let stepRes = overviewEngine.step(dt: dt)
        if frameCount % 12 == 0 {
            print(String(format: "  Frame %02d (t=%.3fs): Progress=%.3f, SpacesBarH=%.1f pt, WindowsAnimating=%d",
                         frameCount, Double(frameCount) * dt, overviewEngine.currentProgress, stepRes.spacesBarFrame.height, stepRes.frames.count))
        }
        if stepRes.isSettled {
            print(String(format: "[+] Overview settled cleanly at frame %d (Progress=%.3f, SpacesBarH=%.1f pt).",
                         frameCount, overviewEngine.currentProgress, stepRes.spacesBarFrame.height))
            break
        }
        frameCount += 1
    }
    exit(0)
}
```

#### Deficits Identified:
1. **Premature Process Termination**: Calling `exit(0)` prevents `omniblackd` from ever entering the run loop or tiling actual windows when launched with `--overview-open` or `--overview-toggle`.
2. **Initialization Inversion**: `overviewEngine` is initialized at line 290, but `LiveWindowManager` is not initialized until line 418. As a result, overview demonstration code has zero awareness of actual system windows.
3. **Disconnection from Running Daemon**: In normal daemon mode (when `config.testOverview == nil`), `overviewEngine` is completely empty. When trackpad gestures (`MultiTouchGestureEngine`) or keyboard shortcuts attempt to open overview, zero window frames are computed.

---

### 2.2 Inspection of `OverviewLayoutEngine.swift`

In `Sources/OmniCore/OverviewLayoutEngine.swift`:
- Lines 9–39 define `OverviewWindowItem`:
  ```swift
  public struct OverviewWindowItem: Sendable, Equatable {
      public let windowID: UInt32
      public let closedFrame: CGRect
      public var openFrame: CGRect
      public let title: String
      public let appName: String
      public func interpolatedFrame(progress: Double) -> CGRect
  }
  ```
- Lines 48–81: `OverviewLayoutEngine` is `@unchecked Sendable` using `NSLock`.
- Lines 94–131: Methods `registerWindow`, `unregisterWindow`, `removeAll`.
- Lines 163–260: `recalculateGridLocked()` implements grid calculations.
- Lines 351–388: `step(dt: Double)` advances dual-rate springs (main windows vs Spaces Bar) and returns `(frames: [UInt32: CGRect], spacesBarFrame: CGRect, isSettled: Bool)`.

#### Deficits Identified:
1. **Encapsulation Gap**: `windows: [UInt32: OverviewWindowItem]` and `windowOrder: [UInt32]` are `private`. External modules (such as mouse hit-testing in explorer_m5_2 or test suites in explorer_m5_3) cannot query registered window IDs, count, or retrieve `closedFrame` without already knowing the window IDs.
2. **No Bulk Registration / Sync**: There is no direct API to synchronize the overview registry with an array of `ManagedWindow`s from `LiveWindowManager` in a single lock pass.
3. **Fixed Spacing on Ultra-Dense Grids**: For very large window counts ($N > 32$), fixed `cellSpacing = 24pt` consumes excessive screen area ($31 \times 24 = 744\text{pt}$), shrinking window thumbnails unnecessarily.

---

### 2.3 Inspection of `LiveWindowManager.swift`

In `Sources/OmniCore/LiveWindowManager.swift`:
- Lines 319–346 define `ManagedWindow`:
  ```swift
  public struct ManagedWindow: Sendable, Equatable, Identifiable {
      public var id: WindowID { info.id }
      public var info: WindowInfo
      public var bundleID: String?
      public var ownerName: String
      public var displayID: CGDirectDisplayID
      public var workspaceID: UInt64
      public var decision: WindowFilterDecision
      public var isFocused: Bool
  }
  ```
- Lines 363–368:
  ```swift
  private var trackedWindows: [WindowID: ManagedWindow] = [:]
  private var displayTilingAreas: [CGDirectDisplayID: CGRect] = [:]
  private var activeWorkspaces: [CGDirectDisplayID: UInt64] = [:]
  ```
- Lines 954–972 expose `managedWindowCount`, `isTracked(windowID:)`, `managedWindow(for:)`.

#### Deficits Identified:
1. **Missing Bulk Query**: There is no `getAllManagedWindows()` method.
2. **Stale Frame Metadata**: `ManagedWindow.info.bounds` contains the window's frame at time of creation or initial discovery, NOT its active solved tiling frame on screen. If used directly for `closedFrame`, overview animations would start from out-of-date coordinates rather than the window's real desktop tile!

---

## 3. Architecture & Design Specifications

### 3.1 Startup Reordering & Elimination of Mock in `omniblackd/main.swift`

#### Startup Sequence Flowchart:
```
  [omniblackd Startup]
           │
           ▼
  1. Parse Command-Line Arguments (config)
           │
           ▼
  2. Authenticate / Claim Universal Ownership
           │
           ▼
  3. Initialize Core Subsystems:
     - WindowServerConnection
     - HyprlandPhysicsEngine
     - DwindleLayoutEngine
     - LiveWindowManager (Discover & Tile Initial Windows)
           │
           ▼
  4. Initialize Overview & Gesture Subsystems:
     - OverviewLayoutEngine
     - WorkspaceSwipeCoordinator
     - MultiTouchGestureEngine (Connected to Overview & LiveWindowManager)
     - CompositorAnimationLoop
     - HardwareTouchListener
           │
           ▼
  5. Setup UI (Hardware Borders, Desktop Shell, Status Bar)
           │
           ▼
  6. Wire Overview Sync Helper:
     - syncOverviewWithLiveWindows(displayID:)
     - If config.testOverview is specified:
         * Synchronize real windows into OverviewLayoutEngine
         * If "open" / "toggle": trigger openOverview()
         * Do NOT call exit(0); let daemon run loop execute!
           │
           ▼
  7. Start LiveEventCoordinator & Enter Daemon RunLoop
```

#### Key Changes in `main.swift`:
1. **Move `LiveWindowManager` initialization before Section 3**:
   `LiveWindowManager` must be created early so initial window discovery and display geometry mapping happen before overview or gestures are initialized.
2. **Remove Lines 303–333 completely**:
   Eliminate the 4 mock windows (`wid: 1..4`), the 60-frame artificial step loop, and `exit(0)`.
3. **Implement Live Overview Synchronization Helper**:
   Provide a thread-safe helper function `syncOverviewWithLiveWindows(displayID:)` that pulls live managed windows and feeds them into `overviewEngine`.
4. **Hook `--overview-open` and `--overview-toggle` into the Live Daemon**:
   If `config.testOverview` is passed:
   - Call `syncOverviewWithLiveWindows()`.
   - Call `overviewEngine.openOverview()` or `overviewEngine.toggleOverview()`.
   - Print real window registration diagnostics.
   - Proceed normally to start the compositor loop and event coordinator, allowing the user to interact with the overview grid.

---

### 3.2 Design of `LiveWindowManager.getAllManagedWindows()`

To supply `OverviewLayoutEngine` with accurate window metadata and coordinates, `LiveWindowManager` must expose a thread-safe query that resolves each window's **current resting desktop frame**:

```swift
// MARK: - Live Window Registry Inspection

extension LiveWindowManager {
    /// Returns all currently tracked manageable windows across all displays and workspaces,
    /// with `info.bounds` updated to reflect each window's current solved desktop frame.
    public func getAllManagedWindows() -> [ManagedWindow] {
        lock.lock()
        defer { lock.unlock() }

        // Pre-solve active layouts for each display to obtain live resting frames
        var solvedFramesPerWorkspace: [UInt64: [WindowID: CGRect]] = [:]
        for (did, area) in displayTilingAreas {
            let ws = activeWorkspaces[did] ?? 0
            if solvedFramesPerWorkspace[ws] == nil {
                solvedFramesPerWorkspace[ws] = engine.solve(workspaceID: ws, tilingArea: area)
            }
        }

        var results: [ManagedWindow] = []
        results.reserveCapacity(trackedWindows.count)

        for (_, managed) in trackedWindows {
            var updated = managed
            if managed.decision.isTiled,
               let solvedFrame = solvedFramesPerWorkspace[managed.workspaceID]?[managed.id] {
                updated.info = WindowInfo(
                    id: managed.info.id,
                    owningPID: managed.info.owningPID,
                    level: managed.info.level,
                    bounds: solvedFrame,
                    title: managed.info.title
                )
            }
            results.append(updated)
        }

        return results
    }

    /// Returns managed windows residing on a specific physical or virtual display.
    public func getManagedWindows(forDisplay displayID: CGDirectDisplayID) -> [ManagedWindow] {
        getAllManagedWindows().filter { $0.displayID == displayID }
    }

    /// Returns managed windows residing on a specific workspace.
    public func getManagedWindows(forWorkspace workspaceID: UInt64) -> [ManagedWindow] {
        getAllManagedWindows().filter { $0.workspaceID == workspaceID }
    }

    /// Resolves the current live resting screen frame in Quartz coordinates for a specific window.
    public func currentRestingFrame(for windowID: WindowID) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        guard let managed = trackedWindows[windowID] else { return nil }
        if managed.decision.isTiled {
            let area = displayTilingAreas[managed.displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
            let solved = engine.solve(workspaceID: managed.workspaceID, tilingArea: area)
            return solved[windowID] ?? managed.info.bounds
        } else {
            return managed.info.bounds
        }
    }
}
```

#### Architectural Properties:
1. **Resting Frame Accuracy**: If a window is tiled in a Dwindle BSP tree, its bounds are dynamically solved against the display's usable area. If floating, its floating frame is preserved.
2. **Strict Concurrency (`Sendable`)**: `ManagedWindow` and `WindowInfo` are immutable value types conforming to `Sendable`. Returning an array by value eliminates shared mutable state.
3. **Thread Safety**: Access to `trackedWindows`, `displayTilingAreas`, and `activeWorkspaces` is protected by `LiveWindowManager`'s `NSRecursiveLock`.

---

### 3.3 Dynamic Overview Grid Solver ($N = 1, 2, \dots, 30+$)

#### 3.3.1 Mathematical Formulation of Grid Partitions
Let:
- $W_{\text{usable}} = W_{\text{display}} - 2 \cdot M_{\text{grid}}$
- $H_{\text{usable}} = H_{\text{display}} - H_{\text{spaces}} - 2 \cdot M_{\text{grid}}$
Where:
- $M_{\text{grid}} = 40\text{pt}$ (screen edge margin)
- $H_{\text{spaces}} = 80\text{pt}$ (Spaces Bar top clearance)

For $N$ windows, the solver determines the optimal column count $C$ and row count $R$:

| Window Count ($N$) | Columns ($C$) | Rows ($R$) | Max Capacity ($C \times R$) | Row Distribution ($r_0, r_1, \dots$) |
| :---: | :---: | :---: | :---: | :--- |
| **1** | 1 | 1 | 1 | Single window scaled by $\min(0.80 W_{\text{usable}}, 0.80 H_{\text{usable}})$ preserving aspect ratio |
| **2** | 2 | 1 | 2 | $[2]$ |
| **3** | 3 | 1 | 3 | $[3]$ |
| **4** | 2 | 2 | 4 | $[2, 2]$ |
| **5** | 3 | 2 | 6 | $[3, 2]$ (Bottom row has 2 centered items) |
| **6** | 3 | 2 | 6 | $[3, 3]$ |
| **7** | 4 | 2 | 8 | $[4, 3]$ (Bottom row has 3 centered items) |
| **8** | 4 | 2 | 8 | $[4, 4]$ |
| **9** | 3 | 3 | 9 | $[3, 3, 3]$ |
| **10..12** | 4 | 3 | 12 | 4 cols, 3 rows ($[4, 4, 2]$, $[4, 4, 3]$, or $[4, 4, 4]$) |
| **13..16** | 4 | 4 | 16 | 4 cols, 4 rows |
| **17..20** | 5 | 4 | 20 | 5 cols, 4 rows ($\lceil\sqrt{N}\rceil = 5$, $\lceil 20/5\rceil = 4$) |
| **21..25** | 5 | 5 | 25 | 5 cols, 5 rows ($\lceil\sqrt{N}\rceil = 5$, $\lceil 25/5\rceil = 5$) |
| **26..30** | 6 | 5 | 30 | 6 cols, 5 rows ($\lceil\sqrt{N}\rceil = 6$, $\lceil 30/6\rceil = 5$) |
| **31..36** | 6 | 6 | 36 | 6 cols, 6 rows ($\lceil\sqrt{N}\rceil = 6$, $\lceil 36/6\rceil = 6$) |
| **General $N \ge 17$** | $\lceil\sqrt{N}\rceil$ | $\lceil N / C \rceil$ | $C \times R \ge N$ | Dynamic grid with orphan horizontal centering |

#### 3.3.2 Adaptive Spacing for High Window Density
To prevent fixed gaps from consuming excessive screen real estate when $N \ge 32$:
$$S_{\text{effective}} = \begin{cases}
24.0\text{pt} & \text{if } C \le 4 \\
\max\left(10.0, 24.0 \cdot \frac{4.0}{C}\right) & \text{if } C > 4
\end{cases}$$
For example:
- $C = 4 \implies S = 24.0\text{pt}$
- $C = 6 \implies S = 16.0\text{pt}$
- $C = 8 \implies S = 12.0\text{pt}$

#### 3.3.3 Cell Geometry and Aspect-Fit Inscription
1. **Cell Dimensions**:
   $$W_{\text{cell}} = \frac{W_{\text{usable}} - (C - 1) \cdot S_{\text{effective}}}{C}$$
   $$H_{\text{cell}} = \frac{H_{\text{usable}} - (R - 1) \cdot S_{\text{effective}}}{R}$$
2. **Horizontal Centering of Incomplete Bottom Rows**:
   Let $k$ be the count of items in row $r$:
   $$k = \begin{cases}
   N \pmod C & \text{if } r = R - 1 \text{ and } (N \pmod C \ne 0) \\
   C & \text{otherwise}
   \end{cases}$$
   Row width:
   $$W_{\text{row}} = k \cdot W_{\text{cell}} + (k - 1) \cdot S_{\text{effective}}$$
   Row start $X$:
   $$X_{\text{rowStart}} = X_{\text{usableOrigin}} + \frac{W_{\text{usable}} - W_{\text{row}}}{2.0}$$
3. **Aspect-Fit Centering**:
   For window $i$ with resting frame aspect ratio $\alpha_i = w_{\text{closed}} / h_{\text{closed}}$:
   $$\text{fitW}_i = W_{\text{cell}}, \quad \text{fitH}_i = \frac{W_{\text{cell}}}{\alpha_i}$$
   $$\text{If } \text{fitH}_i > H_{\text{cell}} \implies \text{fitH}_i = H_{\text{cell}}, \quad \text{fitW}_i = H_{\text{cell}} \cdot \alpha_i$$
   The target `openFrame` is placed at:
   $$x_i = X_{\text{cellOrigin}} + \frac{W_{\text{cell}} - \text{fitW}_i}{2.0}$$
   $$y_i = Y_{\text{cellOrigin}} + \frac{H_{\text{cell}} - \text{fitH}_i}{2.0}$$

#### 3.3.4 Mathematical Proof of Non-Overlapping Invariant
1. **Vertical Disjointness**:
   For windows in different rows $r_1 < r_2$:
   $$y_{\text{cell}}(r_2) - (y_{\text{cell}}(r_1) + H_{\text{cell}}) = (r_2 - r_1) \cdot (H_{\text{cell}} + S) - H_{\text{cell}} \ge S > 0$$
   Since each window is strictly inscribed within its cell ($\text{fitH} \le H_{\text{cell}}$), no vertical intersection can exist.
2. **Horizontal Disjointness**:
   For distinct windows in the same row $c_1 < c_2$:
   $$x_{\text{cell}}(c_2) - (x_{\text{cell}}(c_1) + W_{\text{cell}}) = (c_2 - c_1) \cdot (W_{\text{cell}} + S) - W_{\text{cell}} \ge S > 0$$
   Since each window is strictly inscribed within its cell ($\text{fitW} \le W_{\text{cell}}$), no horizontal intersection can exist.
3. **Conclusion**:
   $$\forall i \ne j, \quad \text{openFrame}_i \cap \text{openFrame}_j = \emptyset$$
   Pairwise intersection area is identically zero for all $N \ge 1$.

---

### 3.4 Pre-Overview Frame Preservation & Smooth Restoration Architecture

#### Lifecycle State Diagram:
```
┌────────────────────────────────────────────────────────────────────────┐
│                        Normal Desktop State                            │
│  - Windows tiled by DwindleLayoutEngine & positioned on screen         │
│  - LiveWindowManager tracks active resting frames                      │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼ [Overview Triggered]
┌────────────────────────────────────────────────────────────────────────┐
│                        1. Frame Snapshot & Ingestion                   │
│  - Query LiveWindowManager.getAllManagedWindows()                      │
│  - Save each window's current desktop frame into closedFrame           │
│  - Register into OverviewLayoutEngine                                  │
│  - Calculate unoccluded openFrame grid                                 │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼ [Dual-Rate Springs Animate]
┌────────────────────────────────────────────────────────────────────────┐
│                        2. Flight to Overview                           │
│  - Interpolate r(t) = closedFrame + p(t) * (openFrame - closedFrame)   │
│  - Atomic VBlank commits via CompositorAnimationLoop (setLockedBounds) │
│  - Spaces Bar expands independently (T_response = 0.125s)              │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼ [Settled at p = 1.0]
┌────────────────────────────────────────────────────────────────────────┐
│                        3. Interactive Overview State                   │
│  - Windows rest in unoccluded grid                                     │
│  - Mouse click / Arrow keys navigate selection                         │
└───────────────────┬────────────────────────────────┬───────────────────┘
                    │                                │
                    ▼ [Option A: Cancel / Dismiss]   ▼ [Option B: Select Window]
┌───────────────────────────────────────┐ ┌──────────────────────────────┐
│  4A. Return All Windows               │ │  4B. Activate & Zoom Target  │
│  - closeOverview()                    │ │  - Order target above        │
│  - Springs return p: 1.0 -> 0.0       │ │  - Activate application PID  │
│  - Windows return to closedFrame      │ │  - Switch workspace if needed│
│  - Settles with zero position pop     │ │  - Close overview with focus │
└───────────────────┬───────────────────┘ └──────────────┬───────────────┘
                    │                                    │
                    └─────────────────┬──────────────────┘
                                      │
                                      ▼
┌────────────────────────────────────────────────────────────────────────┐
│                        Restored Desktop State                          │
│  - OverviewLayoutEngine isOverviewActive == false                      │
│  - Compositor loop yields back to normal desktop tiling physics        │
└────────────────────────────────────────────────────────────────────────┘
```

#### Preservation Invariants:
1. **Immutability of `closedFrame`**: During the entire duration that overview is open or transitioning, `closedFrame` remains constant. It serves as the ground-truth anchor for return flight.
2. **Asymmetric Spaces Bar Exit**: When returning from overview, `spacesBarExitSpring` collapses the Spaces Bar twice as fast ($T_{\text{response}} = 0.125\text{s}$) as the window grid ($T_{\text{response}} = 0.250\text{s}$), preventing the header from occluding upward-restoring windows.
3. **Smooth Hand-off to Compositor**: When $p(t) \to 0.0$ and `isSettled` becomes `true`, `OverviewLayoutEngine.isOverviewActive` becomes `false`. In `CompositorAnimationLoop.step(dt:)`:
   ```swift
   if isOverviewActive {
       // Overview takes precedence: windows are positioned according to overview grid
       for (wid, rect) in overviewResult.frames {
           finalFrames[wid] = rect
       }
   } else {
       // Standard desktop tiling physics
       finalFrames = physicsFrames
   }
   ```
   At the moment of settling, `overviewResult.frames` placed each window exactly at `closedFrame`. Thus, the transition from overview precedence to desktop physics occurs with $\Delta\mathbf{r} = 0$, guaranteeing zero visual popping or tearing.

---

### 3.5 Swift 6 Strict Concurrency & Quartz Display Alignment Verification

1. **Strict Concurrency (`.swiftLanguageMode(.v6)`)**:
   - `OverviewWindowItem`: Sendable struct with immutable `windowID`, `closedFrame`, `title`, `appName`.
   - `OverviewLayoutEngine`: `@unchecked Sendable` using `NSLock` guarding all mutations and reads.
   - `LiveWindowManager`: `@unchecked Sendable` using `NSRecursiveLock`.
   - `CompositorAnimationLoop`: `@unchecked Sendable` using `NSLock`.
   - All closures passed across boundaries (`onLayoutUpdated`, `onFrameCommitted`, etc.) are annotated `@Sendable`.
2. **Quartz Display Coordinate System**:
   - Primary display origin $(0, 0)$ is at top-left; $+Y$ points downward.
   - Both `LiveWindowManager` and `OverviewLayoutEngine` operate purely in Quartz display coordinates:
     - `usableOriginY = displayBounds.origin.y + spacesBarHeight + gridMargin`
     - Window frames are committed to WindowServer via `SLSTransactionSetWindowLockedBounds` without AppKit inversion.
     - Zero coordinate conversion is required between `LiveWindowManager` and `OverviewLayoutEngine`.

---

## 4. Concrete Implementation Recipes

### 4.1 Recipe 1: Enhancements to `Sources/OmniCore/OverviewLayoutEngine.swift`

Add public getters for registered windows, adaptive cell spacing for large $N$, and closed frame inspection:

```swift
// MARK: - In Sources/OmniCore/OverviewLayoutEngine.swift

extension OverviewLayoutEngine {
    /// Returns the registered closed resting frame for a window.
    public func closedFrame(for windowID: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]?.closedFrame
    }

    /// Returns all registered window IDs in their layout order.
    public var registeredWindowIDs: [UInt32] {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder
    }

    /// Returns the number of registered windows.
    public var windowCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder.count
    }

    /// Returns all registered overview window items.
    public var allWindows: [OverviewWindowItem] {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder.compactMap { windows[$0] }
    }

    /// Returns a specific overview window item if registered.
    public func windowItem(for windowID: UInt32) -> OverviewWindowItem? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]
    }
}
```

In `recalculateGridLocked()`:
Enhance `cellSpacing` calculation to dynamically scale down when $N \ge 32$:
```swift
let effectiveCellSpacing: CGFloat
if cols <= 4 {
    effectiveCellSpacing = cellSpacing
} else {
    effectiveCellSpacing = max(10.0, cellSpacing * 4.0 / CGFloat(cols))
}

let totalColGaps = effectiveCellSpacing * CGFloat(max(0, cols - 1))
let totalRowGaps = effectiveCellSpacing * CGFloat(max(0, rows - 1))
let cellW = max(10.0, (usableWidth - totalColGaps) / CGFloat(cols))
let cellH = max(10.0, (usableHeight - totalRowGaps) / CGFloat(rows))
```

---

### 4.2 Recipe 2: Enhancements to `Sources/OmniCore/LiveWindowManager.swift`

Add `getAllManagedWindows()`, display/workspace-filtered queries, and synchronization with `OverviewLayoutEngine`:

```swift
// MARK: - In Sources/OmniCore/LiveWindowManager.swift

extension LiveWindowManager {
    /// Returns all currently tracked manageable windows across all displays and workspaces,
    /// with `info.bounds` updated to reflect each window's current solved desktop frame.
    public func getAllManagedWindows() -> [ManagedWindow] {
        lock.lock()
        defer { lock.unlock() }

        var solvedPerWorkspace: [UInt64: [WindowID: CGRect]] = [:]
        for (did, area) in displayTilingAreas {
            let ws = activeWorkspaces[did] ?? 0
            if solvedPerWorkspace[ws] == nil {
                solvedPerWorkspace[ws] = engine.solve(workspaceID: ws, tilingArea: area)
            }
        }

        var results: [ManagedWindow] = []
        results.reserveCapacity(trackedWindows.count)

        for (_, managed) in trackedWindows {
            var copy = managed
            if managed.decision.isTiled,
               let solved = solvedPerWorkspace[managed.workspaceID]?[managed.id] {
                copy.info = WindowInfo(
                    id: managed.info.id,
                    owningPID: managed.info.owningPID,
                    level: managed.info.level,
                    bounds: solved,
                    title: managed.info.title
                )
            }
            results.append(copy)
        }
        return results
    }

    /// Returns managed windows residing on a specific physical or virtual display.
    public func getManagedWindows(forDisplay displayID: CGDirectDisplayID) -> [ManagedWindow] {
        getAllManagedWindows().filter { $0.displayID == displayID }
    }

    /// Returns managed windows residing on a specific workspace.
    public func getManagedWindows(forWorkspace workspaceID: UInt64) -> [ManagedWindow] {
        getAllManagedWindows().filter { $0.workspaceID == workspaceID }
    }

    /// Resolves the current live resting screen frame in Quartz coordinates for a specific window.
    public func currentRestingFrame(for windowID: WindowID) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        guard let managed = trackedWindows[windowID] else { return nil }
        if managed.decision.isTiled {
            let area = displayTilingAreas[managed.displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
            let solved = engine.solve(workspaceID: managed.workspaceID, tilingArea: area)
            return solved[windowID] ?? managed.info.bounds
        } else {
            return managed.info.bounds
        }
    }

    /// Synchronizes live managed windows on the specified display into an OverviewLayoutEngine instance.
    public func populateOverview(
        _ overviewEngine: OverviewLayoutEngine,
        displayID: CGDirectDisplayID = CGMainDisplayID()
    ) {
        lock.lock()
        defer { lock.unlock() }

        let displayArea = displayTilingAreas[displayID] ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
        overviewEngine.setDisplayBounds(displayArea)
        overviewEngine.removeAll()

        let windows = getManagedWindows(forDisplay: displayID)
        for w in windows {
            let frame = currentRestingFrame(for: w.id) ?? w.info.bounds
            overviewEngine.registerWindow(
                windowID: w.id,
                closedFrame: frame,
                title: w.info.title ?? "",
                appName: w.ownerName
            )
        }
    }
}
```

---

### 4.3 Recipe 3: Modifications to `Sources/omniblackd/main.swift`

Reorder startup so `LiveWindowManager` is initialized first, wire `overviewEngine` to live windows, and eliminate lines 303–333:

```swift
// MARK: - In Sources/omniblackd/main.swift

// Step A: Initialize Dwindle BSP Live Window Manager FIRST (after Universal Owner claim)
var windowManager: LiveWindowManager?
var eventCoordinator: LiveEventCoordinator?

let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)

if config.enableTiling && !config.dryRun {
    print("[*] Initializing Dwindle BSP Layout Engine & Live Window Manager...")
    let dwindleEngine = DwindleLayoutEngine(settings: .default)
    let wm = LiveWindowManager(
        engine: dwindleEngine,
        physicsEngine: physics,
        connection: connection,
        hasStatusBar: config.enableStatusBar,
        statusBarHeight: 32.0,
        menuBarHeight: 25.0
    )
    wm.refreshDisplayGeometries()

    let initialCount = wm.discoverAndTileInitialWindows(animated: false)
    print("[+] Discovered and tiled \(initialCount) active application window(s).")

    let ec = LiveEventCoordinator(windowManager: wm)
    ec.start()

    windowManager = wm
    eventCoordinator = ec
    print("[+] Live window lifecycle event listeners active (NSWorkspace & AXObserver).")
}

// Step B: Initialize Overview, Workspace, and Gesture Engines
let overviewEngine = OverviewLayoutEngine()
let workspaceCoordinator = WorkspaceSwipeCoordinator()
let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
let compositorLoop = CompositorAnimationLoop(
    connectionID: connection.connectionID,
    physicsEngine: physics,
    overviewEngine: overviewEngine,
    workspaceCoordinator: workspaceCoordinator
)
let touchListener = HardwareTouchListener(gestureEngine: gestureEngine)

// Helper to populate overview with live windows
func prepareOverviewWithLiveWindows(displayID: CGDirectDisplayID = CGMainDisplayID()) {
    if let wm = windowManager {
        wm.populateOverview(overviewEngine, displayID: displayID)
    }
}

// Step C: Handle Overview Initial Commands (WITHOUT premature exit(0))
if let testMode = config.testOverview {
    print("[*] Configuring Mission Control overview (mode: \(testMode))...")
    prepareOverviewWithLiveWindows()

    if testMode == "open" || testMode == "toggle" {
        overviewEngine.openOverview()
    } else {
        overviewEngine.closeOverview()
    }
    print("[+] Overview mode '\(testMode)' active with \(overviewEngine.windowCount) live window(s).")
}

// Step D: Start Hardware Touch Listener and Compositor Loop
if let gesture = config.simulatedGesture {
    print("[*] Simulating trackpad gesture: \(gesture.direction.rawValue) distance=\(gesture.distance) pt...")
    prepareOverviewWithLiveWindows()
    gestureEngine.simulateGesture(direction: gesture.direction, distance: gesture.distance)
    print(String(format: "[+] Gesture simulation complete. Overview progress=%.3f, Active mode=%@",
                 overviewEngine.currentProgress, String(describing: gestureEngine.activeMode)))
    exit(0)
} else {
    if touchListener.start() {
        print("[+] Live hardware multi-touch trackpad listener active (MultitouchSupport).")
    } else {
        print("[i] Multi-touch trackpad unavailable or not present (running in non-gesture mode).")
    }
}
```

---

## 5. Verification Plan & Test Matrix

To ensure zero regression and exhaustive validation of Requirement R4, the following test cases must be added:

| Test Identifier | File | Test Description | Success Criteria |
| :--- | :--- | :--- | :--- |
| `testGetAllManagedWindowsRestingFrames` | `LiveWindowManagerTests.swift` | Verify `getAllManagedWindows()` returns accurate resting solved frames for tiled windows and bounds for floating windows. | Returned bounds match `engine.solve()` output identically. |
| `testOverviewSolverArbitraryCounts` | `OverviewLayoutEngineTests.swift` | Test grid solving for $N \in \{1, 2, 3, 4, 5, 7, 10, 16, 25, 30, 48, 64\}$. | All $N$ produce zero pairwise overlap ($\text{area} < 0.001$), strictly inside display bounds. |
| `testOverviewAdaptiveCellSpacing` | `OverviewLayoutEngineTests.swift` | Verify that $N \ge 32$ reduces `effectiveCellSpacing` below 24pt while maintaining $\ge 10\text{pt}$. | Spacing shrinks smoothly; cells never collapse to $< 10\text{pt}$. |
| `testPreOverviewRestorationFidelity` | `Phase3Tests.swift` | Register 8 live windows, open overview ($p=1.0$), close overview ($p=0.0$), verify all final frames equal original `closedFrame`s. | Absolute difference $|\Delta\mathbf{r}| < 10^{-4}\text{pt}$ for all 8 windows. |
| `testPopulateOverviewFromLiveWindowManager` | `LiveWindowManagerTests.swift` | Verify `wm.populateOverview(engine)` accurately populates all manageable windows without missing any. | `engine.windowCount == wm.managedWindowCount`. |
| `testZeroMockInMain` | Release build verification | Build daemon and execute `omniblackd --overview-open --dry-run`. | Runs without crashing, prints live window count, does NOT terminate at frame 60. |

---

## 6. Summary of Architectural Guarantees

1. **Zero Mocks**: The hardcoded 4-fake-window demo is completely superseded by dynamic live window discovery and tracking.
2. **Zero Premature Termination**: The standalone `exit(0)` at frame 60 is eliminated; overview is an interactive state within the persistent daemon loop.
3. **Arbitrary Scalability**: $N = 1$ to $30+$ windows are laid out in mathematically unoccluded, aspect-ratio-preserving grids.
4. **Smooth Restoration**: Desktop resting frames are captured as `closedFrame` invariants and restored without visual jitter upon overview dismissal.
5. **Swift 6 Concurrency Compliance**: All types are `Sendable` with complete thread safety under `NSLock` and `NSRecursiveLock`.
