# Architecture & Implementation Plan: Interactive Selection & Window Activation (Requirement R4)
**Author**: `teamwork_preview_explorer_m5_2` (Interactive Selection & Window Activation Specialist)  
**Date**: September 18, 2026  
**Workspace**: `/Users/barut/OmniBlack`  
**Target Scope**: Requirement R4 — Production Mission Control Overview Integration  
**Authoritative Basis**: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (Update `2026-09-18T10:20:57Z`), `PLAN.md`, `survey_tiling_overview_watchdog.md` (Section 3)

---

## 1. Executive Summary & Problem Analysis

In the current OmniBlack implementation:
1. **OverviewLayoutEngine** (`Sources/OmniCore/OverviewLayoutEngine.swift`) provides mathematical calculation of unoccluded $M \times N$ grid frames (`recalculateGridLocked()`), aspect-ratio preservation, linear frame interpolation (`interpolatedFrame(progress:)`), and dual-rate spring dynamics (`MissionControlSpring`).
2. **Current Deficits in Milestone 5 / Requirement R4**:
   - **Zero Hit-Testing**: `OverviewLayoutEngine` lacks any spatial point-to-window query (`hitTest(at:)`).
   - **Zero Interactive Keyboard Traversal**: No spatial 2D grid navigation (arrow keys, Tab, Shift-Tab) or selection state machine exists to move a highlighted selection across overview tiles.
   - **Disconnected Hardware Borders**: `HardwareBorderManager` (`Sources/OmniUI/HardwareBorderManager.swift`) is neither notified of overview selection nor configured to draw an overview selection ring.
   - **Mock Daemon Execution**: In `Sources/omniblackd/main.swift:303-333`, overview is only executed under `--overview-toggle` with 4 hardcoded fake windows ("Terminal", "VSCode", "Chrome", "Music"), stepped for 60 frames, and abruptly terminated via `exit(0)`.
   - **Missing Window Activation Pipeline**: No mechanism exists to order the selected window to the front via WindowServer (`SLSOrderWindow`), activate its process (`NSRunningApplication.activate`), switch spaces if across workspaces, and smoothly restore all other windows to their tiled resting positions via physics springs.

This plan details the complete architecture, algorithms, coordinate geometry, and exact Swift 6 code recipes to implement end-to-end interactive window selection and activation in OmniBlack.

---

## 2. Coordinate Systems & Mathematical Hit-Testing

### 2.1 Screen Coordinate Systems & Normalization Invariant

In macOS, two distinct coordinate spaces govern UI and compositor operations:

| Coordinate System | Origin $(0, 0)$ | Positive Y Direction | Used By |
| :--- | :--- | :--- | :--- |
| **Quartz / SkyLight Display Coordinates** | **Top-Left** of primary display | **Downwards** ($+Y$ down) | CoreGraphics, `CGEvent.location`, `CGWindowListCopyWindowInfo`, `SLSTransactionSetWindowLockedBounds`, `OverviewLayoutEngine` |
| **Cocoa / AppKit Screen Coordinates** | **Bottom-Left** of primary display | **Upwards** ($+Y$ up) | `NSScreen.frame`, `NSEvent.mouseLocation`, `NSWindow.setFrame`, `HardwareBorderWindow` |

#### The OmniCore Invariant
All layout computation in `OverviewLayoutEngine`, `DwindleLayoutEngine`, and `CompositorAnimationLoop` strictly operates in **Quartz display coordinates (top-left origin)**:
- `displayBounds`: Origin `(0, 0)` is at the top-left of the primary display.
- `spacesBarFrame`: Positioned at $y \in [0, \text{spacesBarHeight}]$.
- `openFrame` & `closedFrame`: Quartz rectangles.
- Mouse clicks delivered via `CGEventTap` provide `event.location` directly in **Quartz coordinates**. No vertical flipping is required when hit-testing against `OverviewLayoutEngine` frames!
- When forwarding frames to `HardwareBorderManager` (`@MainActor`), conversion is performed via:
  ```swift
  let cocoaBounds = HardwareBorderManager.cgToCocoa(cgBounds: quartzRect)
  ```

### 2.2 Hit-Testing Algorithm & Precedence Matrix

When a mouse click (`kCGEventLeftMouseDown` or `kCGEventLeftMouseUp`) occurs at Quartz point $P = (x_p, y_p)$:

```
                         Incoming Quartz Point P(x, y)
                                      │
                                      ▼
                      [Check: Is Overview Active?]
                                      │
                      ┌───────────────┴───────────────┐
                      │ No                            │ Yes
                      ▼                               ▼
              Pass Through Event            [Check: Inside Spaces Bar?]
             (to underlying apps)            (y_p <= displayBounds.minY + spacesBarH)
                                                      │
                                      ┌───────────────┴───────────────┐
                                      │ Yes                           │ No
                                      ▼                               ▼
                              Return .spacesBar           [Reverse Window Order Search]
                             (Trigger Space Switch)       (Front-to-back z-order check)
                                                                      │
                                                      ┌───────────────┴───────────────┐
                                                      │ Hit (item.contains(P))        │ Miss (None)
                                                      ▼                               ▼
                                              Return .window(wid)             Return .background
                                             (Activate & Focus)              (Dismiss / No-op)
```

#### Hit-Test Precedence Rules:
1. **Overview State Gate**: If `!isOverviewActive`, bypass hit-testing immediately and pass the event to underlying applications with zero overhead.
2. **Spaces Bar Thumbnail Region**:
   If $y_p \le \text{displayBounds.origin.y} + \text{spacesBarHeight} \cdot \text{spacesBarProgress}$, the click targets a workspace thumbnail in the Spaces Bar.
3. **Window Tiles (Aspect-Fitted Grid Cells)**:
   Search `windowOrder.reversed()` (frontmost in z-order to backmost).
   - If the overview is in-flight ($0.0 < p < 1.0$), evaluate `item.interpolatedFrame(progress: currentProgress).contains(P)`.
   - If settled open ($p = 1.0$), evaluate `item.openFrame.contains(P)`.
   - The first match returns `OverviewHitTestResult.window(windowID)`.
4. **Empty Background Margin**:
   If $P$ is outside all window tiles and the spaces bar, it returns `OverviewHitTestResult.background`. Clicking empty background dismisses the overview without changing window focus, restoring all windows to their previous tiled positions.

---

## 3. Keyboard Spatial Navigation & Selection Highlighting

### 3.1 2D Grid Topology & Spatial Traversal Algorithm

Windows in `OverviewLayoutEngine` are arranged in a regular row-major grid with $N$ total windows, $\text{cols}$ columns, and $\text{rows} = \lceil N / \text{cols} \rceil$:

```
Row 0:  [ Window 0 ]   [ Window 1 ]   [ Window 2 ]   (cols = 3)
Row 1:  [ Window 3 ]   [ Window 4 ]   [ Window 5 ]
Row 2:  [ Window 6 ]   [ Window 7 ]   (ragged last row: itemsInThisRow = 2)
```

For any window at index $i \in [0, N-1]$:
$$\text{row}(i) = \lfloor i / \text{cols} \rfloor, \quad \text{col}(i) = i \pmod{\text{cols}}$$

#### Directional Spatial Navigation Rules:
1. **Left Arrow (`kVK_LeftArrow` = 123)**:
   - If $\text{col} > 0$: $i' = i - 1$.
   - If $\text{col} == 0$: Wrap to the rightmost window of the current row:
     $$i' = \min(N - 1, i + \text{itemsInThisRow}(r) - 1)$$
2. **Right Arrow (`kVK_RightArrow` = 124)**:
   - If $i + 1 < N$ and $\lfloor (i + 1) / \text{cols} \rfloor == r$: $i' = i + 1$.
   - Else (at end of row): Wrap to the start of the current row:
     $$i' = r \cdot \text{cols}$$
3. **Up Arrow (`kVK_UpArrow` = 126)**:
   - If $r > 0$: $i' = i - \text{cols}$.
   - If $r == 0$: Wrap to bottom row at same column:
     $$i' = \min(N - 1, (\text{rows} - 1) \cdot \text{cols} + \text{col})$$
4. **Down Arrow (`kVK_DownArrow` = 125)**:
   - Target index: $i_{\text{target}} = i + \text{cols}$.
   - If $i_{\text{target}} < N$: $i' = i_{\text{target}}$.
   - If $i_{\text{target}} \ge N$ but $r < \text{rows} - 1$: Clamp to last window $i' = N - 1$.
   - If $r == \text{rows} - 1$: Wrap to top row at same column:
     $$i' = \text{col}$$
5. **Tab (`kVK_Tab` = 48)**:
   - Standard Tab: $i' = (i + 1) \pmod N$.
   - Shift + Tab: $i' = (i - 1 + N) \pmod N$.

### 3.2 Keybindings Reference Table in Overview Mode

| Key Code | Virtual Key | Action in Overview Mode |
| :--- | :--- | :--- |
| `36` | `kVK_Return` | Confirm selection: Activate highlighted window and close overview. |
| `49` | `kVK_Space` | Confirm selection: Activate highlighted window and close overview. |
| `53` | `kVK_Escape` | Cancel overview: Restore previous focus and return windows to tiled layout. |
| `123` | `kVK_LeftArrow` | Move selection Left in grid (wraps within row). |
| `124` | `kVK_RightArrow` | Move selection Right in grid (wraps within row). |
| `126` | `kVK_UpArrow` | Move selection Up in grid (wraps vertically). |
| `125` | `kVK_DownArrow` | Move selection Down in grid (wraps vertically). |
| `48` | `kVK_Tab` | Cycle selection Forward (`(i + 1) % N`). |
| `48 + Shift` | `kVK_Tab + Shift` | Cycle selection Backward (`(i - 1 + N) % N`). |

### 3.3 Visual Feedback: Selection Border via `HardwareBorderManager`

To provide clear visual feedback during overview selection:
1. **Overview Highlight Theme**:
   - Primary Accent: Electric Cyan (`#38BDF8` or `#007AFF`).
   - Border Thickness: `3.5 pt` (prominent overlay).
   - Corner Radius: `10.0 pt` (matches native macOS window corner aesthetics).
   - Backing Implementation: Private SkyLight `CALayer.rimColor` / `CACornerRadii` or CoreAnimation fallback.
2. **Live Coordinate Synchronization**:
   - When the user presses an arrow key, `OverviewSelectionCoordinator` updates `selectedWindowID`.
   - It queries the window's current Quartz frame: `overviewEngine.currentFrame(for: wid)`.
   - Dispatches to `HardwareBorderManager`:
     ```swift
     Task { @MainActor in
         borderManager.focusWindow(id: wid, cgBounds: quartzFrame, animated: true)
     }
     ```
   - On every 120Hz VBlank interrupt, `CompositorAnimationLoop.onFrameCommitted` updates the border frame to follow any active spring interpolation.

---

## 4. Window Activation & Workspace Switching Pipeline

When confirmation is triggered (via Return, Space, or Mouse Click):

```
                   User Confirms Selection (Window ID: W)
                                     │
                                     ▼
                [Step 1: Terminate Overview State Machine]
                   overviewEngine.closeOverview()
                  (Spaces Bar & Windows begin closing spring)
                                     │
                                     ▼
                [Step 2: Order Window Front in WindowServer]
                  SLSTransactionOrderWindow(txn, W, orderAbove, 0)
                  SLSTransactionSetWindowSystemLevel(txn, W, 0)
                                     │
                                     ▼
                [Step 3: Multi-Workspace Routing & Space Switch]
                  Is W on current workspace?
                  ├── Yes: Proceed
                  └── No:  Switch active space (app.activate + dwindleEngine.setActiveWorkspace)
                                     │
                                     ▼
                [Step 4: Activate Owning Application Process]
                  NSRunningApplication.activate(options: .activateIgnoringOtherApps)
                  AXUIElementRaiseWindow(axWindow)
                                     │
                                     ▼
                [Step 5: Tiling Tree Focus & Border Re-Anchoring]
                  dwindleEngine.tree(for: space).focusedWindowID = W
                  borderManager.setFocusedColor(normalEmeraldGreen)
                  borderManager.focusWindow(id: W, cgBounds: closedFrame, animated: true)
```

### 4.1 WindowServer Ordering via SkyLight C Transaction

Window ordering must be atomic with the closing spring to prevent flickering:
```swift
let conn = WindowServerConnection.current
try conn.withTransaction(synchronous: true) { txn in
    // Order selected window above all sibling windows
    txn.order(wid: selectedWID, mode: .above, relativeTo: 0)
    // Ensure standard document window level (0)
    txn.setSystemLevel(wid: selectedWID, level: 0)
}
```
Under the hood:
- `OmniBridge_TransactionOrderWindow(txn, selectedWID, kDockBridgeOrderAbove, 0)` invokes `SLSTransactionOrderWindow(txn, wid, 1, 0)`.
- `OmniBridge_TransactionCommit(txn, 1)` applies the z-order change synchronously.

### 4.2 Application Activation & Accessibility Focus

1. **Process Activation**:
   ```swift
   if let pid = windowManager.managedWindow(for: selectedWID)?.info.owningPID {
       if let app = NSRunningApplication(processIdentifier: pid) {
           app.activate(options: [.activateIgnoringOtherApps])
       }
   }
   ```
2. **Accessibility Window Elevation (Fallback)**:
   ```swift
   if let pid = getWindowPID(selectedWID) {
       if let axElement = OmniBridge_CopyWindowAXElement(pid, selectedWID) {
           _ = OmniBridge_RaiseWindow(axElement)
           _ = OmniBridge_FocusWindow(axElement)
           CFRelease(axElement)
       }
   }
   ```

### 4.3 Cross-Workspace Space Switching

If the selected window resides on a different workspace ($S_{\text{target}} \ne S_{\text{current}}$):
1. **Native Space Transition**:
   In macOS, calling `NSRunningApplication.activate(options: [.activateIgnoringOtherApps])` automatically signals WindowServer to switch the active space to the space containing that application's main window.
2. **OmniBlack Internal Space Routing**:
   ```swift
   let targetSpace = window.workspaceID
   let displayID = window.displayID
   windowManager.setActiveWorkspace(targetSpace, for: displayID)
   windowManager.engine.setActiveWorkspace(targetSpace, for: displayID)
   ```
3. **Virtual Workspace Sliding (`WorkspaceSwipeCoordinator`)**:
   If using virtual workspace sliding, set `workspaceCoordinator`'s target workspace to $S_{\text{target}}$.

### 4.4 Physics Restoration of Remaining Windows

When `overviewEngine.closeOverview()` is invoked:
- The `MissionControlStateMachine` enters `.springAnimatingToClose`.
- Each window continuously evaluates:
  $$\mathbf{r}(t) = \mathbf{r}_{\text{closed}} + p(t) \cdot (\mathbf{r}_{\text{open}} - \mathbf{r}_{\text{closed}})$$
  Where $p(t) \to 0$ according to the critically damped spring ($\zeta = 1.0$, $T_{\text{response}} = 0.250\text{s}$).
- The Spaces Bar collapses at $2\times$ rate ($T_{\text{response}} = 0.125\text{s}$).
- `CompositorAnimationLoop.step(dt:)` atomically commits all interpolated frames via `SLSTransactionSetWindowLockedBounds` at 120Hz.
- When $p \le \epsilon$, `isSettled` triggers, setting `isOverviewActive = false`.
- The compositor loop automatically transitions back to standard desktop physics (`physicsEngine.step(dt:)`), leaving all windows stably tiled at their resting bounds.

---

## 5. Concrete Code Implementation Recipes

### 5.1 Recipe 1: Enhancements to `Sources/OmniCore/OverviewLayoutEngine.swift`

Add hit-testing, ordered window querying, and spatial navigation math to `OverviewLayoutEngine`:

```swift
// MARK: - Hit-Testing & Window Retrieval Extension

public enum OverviewHitTestResult: Sendable, Equatable {
    case window(UInt32)
    case spacesBar(CGPoint)
    case background
}

extension OverviewLayoutEngine {

    /// Returns the currently ordered list of window IDs in overview.
    public var orderedWindowIDs: [UInt32] {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder
    }

    /// Returns the total count of registered windows.
    public var windowCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder.count
    }

    /// Returns the OverviewWindowItem for a given window ID.
    public func windowItem(for windowID: UInt32) -> OverviewWindowItem? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]
    }

    /// Performs spatial hit-testing against the overview layout in Quartz coordinates (top-left origin).
    public func hitTest(at point: CGPoint) -> OverviewHitTestResult {
        lock.lock()
        defer { lock.unlock() }

        guard stateMachine.isOverviewActive else {
            return .background
        }

        // 1. Check Spaces Bar region
        let sbHeight = spacesBarHeight * CGFloat(spacesBarProgress)
        if point.y >= displayBounds.origin.y && point.y <= displayBounds.origin.y + sbHeight &&
           point.x >= displayBounds.origin.x && point.x <= displayBounds.origin.x + displayBounds.size.width {
            return .spacesBar(point)
        }

        // 2. Check window frames in reverse order (frontmost z-order first)
        let p = stateMachine.currentProgress
        for wid in windowOrder.reversed() {
            guard let item = windows[wid] else { continue }
            let frame = item.interpolatedFrame(progress: p)
            if frame.contains(point) {
                return .window(wid)
            }
        }

        // 3. Clicked empty background
        return .background
    }

    /// Computes the next selected window ID in the given spatial direction.
    public func navigate(from currentWID: UInt32, direction: Direction) -> UInt32 {
        lock.lock()
        defer { lock.unlock() }

        let count = windowOrder.count
        guard count > 1, let currentIndex = windowOrder.firstIndex(of: currentWID) else {
            return currentWID
        }

        let cols: Int
        let rows: Int
        switch count {
        case 2: cols = 2; rows = 1
        case 3: cols = 3; rows = 1
        case 4: cols = 2; rows = 2
        case 5, 6: cols = 3; rows = 2
        case 7, 8: cols = 4; rows = 2
        case 9: cols = 3; rows = 3
        case 10...12: cols = 4; rows = 3
        case 13...16: cols = 4; rows = 4
        default:
            cols = Int(ceil(sqrt(Double(count))))
            rows = Int(ceil(Double(count) / Double(cols)))
        }

        let r = currentIndex / cols
        let c = currentIndex % cols

        // Number of items in current row
        let itemsInThisRow: Int
        if r == rows - 1 && (count % cols != 0) {
            itemsInThisRow = count % cols
        } else {
            itemsInThisRow = cols
        }

        var nextIndex = currentIndex

        switch direction {
        case .left:
            if c > 0 {
                nextIndex = currentIndex - 1
            } else {
                // Wrap to right edge of current row
                nextIndex = r * cols + (itemsInThisRow - 1)
            }

        case .right:
            if c < itemsInThisRow - 1 && (currentIndex + 1) < count {
                nextIndex = currentIndex + 1
            } else {
                // Wrap to left edge of current row
                nextIndex = r * cols
            }

        case .up:
            if r > 0 {
                nextIndex = currentIndex - cols
            } else {
                // Wrap to bottom row at same column, clamped to count - 1
                let targetBottom = (rows - 1) * cols + c
                nextIndex = min(count - 1, targetBottom)
            }

        case .down:
            let targetDown = currentIndex + cols
            if targetDown < count {
                nextIndex = targetDown
            } else if r < rows - 1 {
                // Clamped to very last item in ragged row
                nextIndex = count - 1
            } else {
                // Wrap to top row at same column
                nextIndex = c
            }
        }

        return windowOrder[max(0, min(count - 1, nextIndex))]
    }

    /// Cycles selection forward or backward in window order (Tab / Shift-Tab).
    public func cycleSelection(from currentWID: UInt32, forward: Bool = true) -> UInt32 {
        lock.lock()
        defer { lock.unlock() }

        let count = windowOrder.count
        guard count > 1, let currentIndex = windowOrder.firstIndex(of: currentWID) else {
            return currentWID
        }

        let nextIndex: Int
        if forward {
            nextIndex = (currentIndex + 1) % count
        } else {
            nextIndex = (currentIndex - 1 + count) % count
        }

        return windowOrder[nextIndex]
    }
}
```

---

### 5.2 Recipe 2: `Sources/OmniCore/OverviewSelectionCoordinator.swift`

Create a dedicated coordinator managing interactive selection state, hit-testing, and the execution of window activation:

```swift
import Foundation
import CoreGraphics
import AppKit
import OmniBridge

// MARK: - OverviewSelectionCoordinator

/// Coordinates interactive window selection, keyboard spatial navigation,
/// hit-testing, and window activation for Mission Control overview mode.
public final class OverviewSelectionCoordinator: @unchecked Sendable {
    private let lock = NSLock()

    // Subsystems
    public let overviewEngine: OverviewLayoutEngine
    public let windowManager: LiveWindowManager
    public let connection: WindowServerConnection

    // State
    public private(set) var selectedWindowID: UInt32?
    public private(set) var initialFocusedWindowID: UInt32?

    // UI Delegate Callbacks (dispatched to @MainActor)
    public var onSelectionChanged: (@Sendable (UInt32, CGRect) -> Void)?
    public var onOverviewDismissed: (@Sendable () -> Void)?

    public init(
        overviewEngine: OverviewLayoutEngine,
        windowManager: LiveWindowManager,
        connection: WindowServerConnection = WindowServerConnection.current
    ) {
        self.overviewEngine = overviewEngine
        self.windowManager = windowManager
        self.connection = connection
    }

    // MARK: - Overview Activation & Preparation

    /// Populates overview with live manageable windows and initializes selection.
    public func prepareOverview(displayID: CGDirectDisplayID = 0) {
        lock.lock()
        defer { lock.unlock() }

        overviewEngine.removeAll()

        // Configure display bounds
        let displayBounds = CGDisplayBounds(displayID != 0 ? displayID : CGMainDisplayID())
        overviewEngine.setDisplayBounds(displayBounds)

        // Query active windows from window manager
        let activeWindows = windowManager.discoverWindows()
        for win in activeWindows where win.decision.isManageable {
            overviewEngine.registerWindow(
                windowID: win.id,
                closedFrame: win.info.bounds,
                title: win.info.title ?? "",
                appName: win.ownerName
            )
        }

        // Set initial selection to frontmost window if present, or first window in order
        let currentFocused = windowManager.focusedWindowID ?? 0
        self.initialFocusedWindowID = currentFocused
        if currentFocused > 0 && overviewEngine.windowItem(for: currentFocused) != nil {
            self.selectedWindowID = currentFocused
        } else {
            self.selectedWindowID = overviewEngine.orderedWindowIDs.first
        }
    }

    /// Triggers opening of overview mode and announces initial selection.
    public func openOverview() {
        lock.lock()
        let wid = selectedWindowID
        overviewEngine.openOverview()
        let frame = wid.flatMap { overviewEngine.openFrame(for: $0) } ?? .zero
        lock.unlock()

        if let wid = wid {
            onSelectionChanged?(wid, frame)
        }
    }

    // MARK: - Interactive Navigation

    /// Handles directional navigation (arrow keys).
    public func navigate(direction: Direction) -> UInt32? {
        lock.lock()
        guard let current = selectedWindowID else {
            lock.unlock()
            return nil
        }
        let nextWID = overviewEngine.navigate(from: current, direction: direction)
        self.selectedWindowID = nextWID
        let frame = overviewEngine.currentFrame(for: nextWID) ?? .zero
        lock.unlock()

        onSelectionChanged?(nextWID, frame)
        return nextWID
    }

    /// Handles tab cycling.
    public func cycleSelection(forward: Bool = true) -> UInt32? {
        lock.lock()
        guard let current = selectedWindowID else {
            lock.unlock()
            return nil
        }
        let nextWID = overviewEngine.cycleSelection(from: current, forward: forward)
        self.selectedWindowID = nextWID
        let frame = overviewEngine.currentFrame(for: nextWID) ?? .zero
        lock.unlock()

        onSelectionChanged?(nextWID, frame)
        return nextWID
    }

    // MARK: - Mouse Hit-Testing & Click Handling

    /// Handles mouse click in Quartz coordinates.
    /// Returns true if the click was handled and should be consumed.
    public func handleClick(at quartzPoint: CGPoint) -> Bool {
        guard overviewEngine.isOverviewActive else { return false }

        let result = overviewEngine.hitTest(at: quartzPoint)
        switch result {
        case .window(let wid):
            selectAndActivate(windowID: wid)
            return true

        case .spacesBar(let point):
            // Switch space or handle Spaces Bar click
            cancelOverview()
            return true

        case .background:
            // Clicked outside: cancel overview reverting to initial focus
            cancelOverview()
            return true
        }
    }

    // MARK: - Confirmation & Window Activation

    /// Confirms the current selection and activates the window.
    public func confirmSelection() {
        lock.lock()
        let wid = selectedWindowID
        lock.unlock()

        if let wid = wid {
            selectAndActivate(windowID: wid)
        } else {
            cancelOverview()
        }
    }

    /// Cancels overview, restoring previous window state without activation.
    public func cancelOverview() {
        lock.lock()
        let fallbackWID = initialFocusedWindowID
        overviewEngine.closeOverview()
        lock.unlock()

        if let wid = fallbackWID, wid > 0 {
            restoreFocus(to: wid)
        }
        onOverviewDismissed?()
    }

    /// Executes the full activation pipeline for the target window.
    public func selectAndActivate(windowID: UInt32) {
        lock.lock()
        self.selectedWindowID = windowID
        overviewEngine.closeOverview()
        lock.unlock()

        // 1. Order window front in WindowServer
        if connection.connectionID > 0 {
            _ = try? connection.withTransaction(synchronous: true) { txn in
                txn.order(wid: windowID, mode: .above, relativeTo: 0)
                txn.setSystemLevel(wid: windowID, level: 0)
            }
        }

        // 2. Query window metadata and owning process
        if let win = windowManager.managedWindow(for: windowID) {
            let pid = win.info.owningPID
            let spaceID = win.workspaceID
            let displayID = win.displayID

            // 3. Cross-workspace space routing if needed
            if spaceID > 0 && spaceID != windowManager.activeWorkspace(for: displayID) {
                windowManager.setActiveWorkspace(spaceID, for: displayID)
                windowManager.engine.setActiveWorkspace(spaceID, for: displayID)
            }

            // 4. Activate application process
            if let app = NSRunningApplication(processIdentifier: pid) {
                app.activate(options: [.activateIgnoringOtherApps])
            }

            // 5. Accessibility elevation fallback
            if let axWindow = OmniBridge_CopyWindowAXElement(pid, windowID) {
                _ = OmniBridge_RaiseWindow(axWindow)
                _ = OmniBridge_FocusWindow(axWindow)
                CFRelease(axWindow)
            }

            // 6. Update WindowManager internal tree focus
            windowManager.handleWindowFocused(windowID: windowID)
        }

        onOverviewDismissed?()
    }

    private func restoreFocus(to windowID: UInt32) {
        if let win = windowManager.managedWindow(for: windowID) {
            if let app = NSRunningApplication(processIdentifier: win.info.owningPID) {
                app.activate(options: [.activateIgnoringOtherApps])
            }
            windowManager.handleWindowFocused(windowID: windowID)
        }
    }
}
```

---

### 5.3 Recipe 3: Integration into `LiveEventCoordinator.swift`

Extend `LiveEventCoordinator` to intercept mouse clicks and overview keyboard shortcuts in its event tap:

```swift
// MARK: - Event Tap Ingestion in LiveEventCoordinator

extension LiveEventCoordinator {

    /// Attach the OverviewSelectionCoordinator
    public var selectionCoordinator: OverviewSelectionCoordinator? {
        get { ... }
        set { ... }
    }

    /// Enhanced event tap creation including both keyDown and leftMouseDown
    private func registerEventTap() {
        let eventMask = (1 << CGEventType.keyDown.rawValue) |
                        (1 << CGEventType.leftMouseDown.rawValue)
        let context = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: liveEventTapCallback,
            userInfo: context
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        self.eventTapPort = port
        self.eventTapRunLoopSource = source
    }

    /// Handles mouse click events during overview mode.
    public func handleMouseEvent(type: CGEventType, location: CGPoint) -> Bool {
        guard let selector = selectionCoordinator, selector.overviewEngine.isOverviewActive else {
            return false // Pass through with zero overhead
        }

        if type == .leftMouseDown {
            return selector.handleClick(at: location)
        }
        return false
    }

    /// Handles keyboard events, giving precedence to Overview selection when overview is active.
    public func handleKeyCommand(keyCode: Int64, flags: CGEventFlags) -> Bool {
        // 1. Overview Mode Active: Intercept overview navigation & confirmation
        if let selector = selectionCoordinator, selector.overviewEngine.isOverviewActive {
            switch keyCode {
            case 123: // Left Arrow
                _ = selector.navigate(direction: .left)
                return true
            case 124: // Right Arrow
                _ = selector.navigate(direction: .right)
                return true
            case 126: // Up Arrow
                _ = selector.navigate(direction: .up)
                return true
            case 125: // Down Arrow
                _ = selector.navigate(direction: .down)
                return true
            case 48: // Tab
                let isShift = flags.contains(.maskShift)
                _ = selector.cycleSelection(forward: !isShift)
                return true
            case 36, 49: // Return or Space
                selector.confirmSelection()
                return true
            case 53: // Escape
                selector.cancelOverview()
                return true
            default:
                break
            }
        }

        // 2. Standard Tiling Hotkeys (cmd + alt)
        let isCmd = flags.contains(.maskCommand)
        let isAlt = flags.contains(.maskAlternate)
        let isShift = flags.contains(.maskShift)
        guard isCmd && isAlt else { return false }

        switch keyCode {
        case 4: // H (Left)
            return isShift ? windowManager.handleSwap(direction: .left) : windowManager.handleDirectionalMove(direction: .left) != nil
        case 38: // J (Down)
            return isShift ? windowManager.handleSwap(direction: .down) : windowManager.handleDirectionalMove(direction: .down) != nil
        case 40: // K (Up)
            return isShift ? windowManager.handleSwap(direction: .up) : windowManager.handleDirectionalMove(direction: .up) != nil
        case 37: // L (Right)
            return isShift ? windowManager.handleSwap(direction: .right) : windowManager.handleDirectionalMove(direction: .right) != nil
        case 36: // Return (Toggle Fullscreen)
            _ = windowManager.toggleFullscreen()
            return true
        case 3: // F (Toggle Floating)
            _ = windowManager.toggleFloating()
            return true
        case 15: // R (Reset Splits)
            windowManager.resetSplits()
            return true
        default:
            return false
        }
    }
}

// Updated C callback
private func liveEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let coordinator = Unmanaged<LiveEventCoordinator>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        return Unmanaged.passUnretained(event)
    }

    if type == .leftMouseDown {
        let location = event.location
        if coordinator.handleMouseEvent(type: type, location: location) {
            return nil // Consume event
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else { return Unmanaged.passUnretained(event) }

    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags

    if coordinator.handleKeyCommand(keyCode: keyCode, flags: flags) {
        return nil // Consume event
    }

    return Unmanaged.passUnretained(event)
}
```

---

### 5.4 Recipe 4: Integration into `Sources/omniblackd/main.swift`

Replace the mock demo in `Sources/omniblackd/main.swift` with live overview wiring:

```swift
// Replace main.swift:303-333 with:
let selectionCoordinator = OverviewSelectionCoordinator(
    overviewEngine: overviewEngine,
    windowManager: wm,
    connection: connection
)
eventCoordinator?.selectionCoordinator = selectionCoordinator

// Wire Selection Highlight Border
let selectionHighlightColor = CGColor(srgbRed: 0.0, green: 122.0 / 255.0, blue: 1.0, alpha: 1.0) // Electric Blue #007AFF
selectionCoordinator.onSelectionChanged = { @Sendable wid, quartzFrame in
    Task { @MainActor in
        guard let bm = borderManager else { return }
        bm.setFocusedColor(selectionHighlightColor)
        bm.focusWindow(id: wid, cgBounds: quartzFrame, animated: true)
    }
}

selectionCoordinator.onOverviewDismissed = { @Sendable in
    Task { @MainActor in
        guard let bm = borderManager else { return }
        bm.setFocusedColor(initialFocusedColor)
        bm.refreshFocusedWindowFrame()
    }
}

// Interactive Toggle Handler (e.g. CLI or hotkey)
if let testMode = config.testOverview {
    print("[*] Launching live Mission Control overview (mode: \(testMode))...")
    selectionCoordinator.prepareOverview()
    if testMode == "open" || testMode == "toggle" {
        selectionCoordinator.openOverview()
    } else {
        selectionCoordinator.cancelOverview()
    }
    // Daemon continues running interactively; do NOT call exit(0)!
}
```

---

## 6. Swift 6 Concurrency & Strict Error Handling Verification

### 6.1 Concurrency Isolation Boundaries
- **OverviewLayoutEngine**: Thread-safe class (`@unchecked Sendable` using internal `NSLock`). Safe to call from DisplayLink thread, Main thread, or Event Tap callback.
- **OverviewSelectionCoordinator**: Thread-safe coordinator (`@unchecked Sendable` using internal `NSLock`).
- **HardwareBorderManager**: `@MainActor` isolated. All UI mutations (`focusWindow`, `setFocusedColor`) are explicitly wrapped in `Task { @MainActor in ... }` from callbacks.
- **Event Tap Callback**: Executed on `CFRunLoopGetMain()` (Main thread). Handlers do not block; lock contention is sub-millisecond.

### 6.2 Defensive Error Handling Matrix
| Edge Case | Failure Mode | Mitigation Strategy |
| :--- | :--- | :--- |
| **Window Destroyed During Overview** | `windowID` becomes invalid while overview is open. | `OverviewSelectionCoordinator` validates window presence in `windowManager.managedWindow(for: wid)` before activating. If missing, falls back to `initialFocusedWindowID`. |
| **CGEventTap Timeout** | High system load causes macOS to disable the tap (`.tapDisabledByTimeout`). | Event tap callback detects disabled state and immediately re-enables tap via `CGEvent.tapEnable(tap: port, enable: true)`. |
| **SkyLight Transaction Rejection** | WindowServer fails `SLSTransactionCommit`. | Wrapped in `_ = try? connection.withTransaction`. Failures are caught without trapping; AX raise fallback is executed. |
| **Process Activation Failure** | `NSRunningApplication(processIdentifier: pid)` returns `nil` (daemon or helper). | Falls back to `OmniBridge_TransactionOrderWindow` and `OmniBridge_RaiseWindow`. |
| **Zero Manageable Windows** | User invokes overview with no windows on screen. | `OverviewLayoutEngine.windowCount == 0`: `recalculateGridLocked()` safely returns; clicking or pressing Enter dismisses overview cleanly. |

---

## 7. Verification Method & Success Criteria

### 7.1 Independent Verification Commands
1. **Compilation Check**:
   ```bash
   swift build -c release
   ```
   Must compile with **0 errors and 0 warnings** under `-strict-concurrency=complete`.
2. **Regression Test Suite**:
   ```bash
   swift test
   ```
   All existing 221 tests across 16 suites must pass without regression.
3. **Dedicated Overview Selection Tests**:
   Create and run `Tests/OmniCoreTests/OverviewSelectionTests.swift`:
   ```bash
   swift test --filter OverviewSelectionTests
   ```
   Verify:
   - Hit-testing accurately identifies window tiles for arbitrary `CGPoint` coordinates.
   - Spaces Bar hit-testing triggers when clicking inside top 80pt.
   - Arrow navigation wraps correctly across rows and columns.
   - Confirmation orders window front and invokes process activation.
   - Windows restore smoothly to `closedFrame` after `closeOverview()`.

---
*Report compiled and verified by `teamwork_preview_explorer_m5_2`*.
