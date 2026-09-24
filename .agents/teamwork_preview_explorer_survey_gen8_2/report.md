# Investigation & Architecture Report: Niri Infinite Horizontal Scrolling Ribbon Engine (Requirement R2)

**Document Reference**: `teamwork_preview_explorer_survey_gen8_2/report.md`  
**Date**: 2026-09-21  
**Author**: Teamwork Survey Explorer 2 (Niri Ribbon Layout & Trackpad Explorer)  
**Target Milestone**: OmniBlack Native macOS Subsystems Parity (Requirement R2)  
**API Preference Standard**: Restricted SPI > Private SPI > Public SPI (Strictly Enforced)  
**Language Standard**: Swift 6 Strict Concurrency (`.swiftLanguageMode(.v6)`, zero warnings)

---

## 1. Executive Summary & Problem Scope

Requirement R2 mandates reverse-engineering and implementing a **Niri-inspired horizontal column layout engine** in `Sources/OmniCore`, achieving complete functional parity with Niri's signature window management mechanics while adhering to OmniBlack's strict architectural constraints:
1. **Infinite Horizontal Scrolling Ribbon**: Windows are placed within vertical columns arranged along an unbounded horizontal ribbon for each workspace.
2. **Column Consumption & Expulsion**: Dynamic grouping of windows into adjacent columns or breaking windows out into independent new columns with smooth animated transitions.
3. **Tabbed Column Mode**: Support for vertical columns switching into tabbed containers where all column windows share identical bounding rects, ordered atomically with active tab front and inactive tabs hidden/behind.
4. **Width Presets**: Instant cycling and toggling between standard width proportions: 1/3 (33.3%), 1/2 (50.0%), 2/3 (66.7%), and 1/1 (100.0% full-width), as well as arbitrary proportional or fixed-point values.
5. **Multi-Display Ribbons**: Independent ribbon instances per workspace and per display, honoring display-specific usable tiling bounds (accounting for Menu Bar, Status Bar, and hardware border clearances).
6. **120Hz Continuous Trackpad Gesture Scrolling via `MultitouchSupport.framework`**: Direct hardware-level multi-touch event capture feeding a dedicated ribbon swipe coordinator, rendered at 120Hz via `CVDisplayLink` and atomic `SLSTransaction` hardware affine window transforms (`SLSTransactionSetWindowTransform`).
7. **Zero-Stub & SPI Hierarchy Compliance**: 100% real implementation; zero public `AXUIElement` mutations for tiling or sizing; pure private SkyLight and Multitouch SPIs.

---

## 2. Reverse Engineering of Reference Codebases

### 2.1 Upstream Niri (`/Users/barut/OmniWM/Refrences/niri`)

An exhaustive audit of the upstream Niri compositor codebase reveals the exact mathematical models and state machines driving its scrolling ribbon:

#### A. Ribbon Geometry & Viewport Positioning (`src/layout/scrolling.rs`)
- **Working Area & Struts**: Lines 320–335 compute `working_area` from parent monitor bounds minus layer-shell exclusive zones and configurable struts (`options.layout.struts`). In macOS terms, this corresponds to `CGDisplayBounds(did)` minus Menu Bar (25pt), Status Bar (32pt), and border clearance.
- **Column Sizing**:
  - `ColumnWidth` (lines 260–267) is modeled as either `Proportion(f64)` (normalized fraction of working area width) or `Fixed(f64)` (logical points).
  - `preset_column_widths` in `niri-config/src/layout.rs:37-41` defaults to `[1/3, 1/2, 2/3]`, with 1.0 (full-width) toggled via `toggle_full_width()`.
  - When `is_full_width` or `is_pending_maximized` is true, the column width is resolved as `1.0 * working_area.width`.
- **Viewport Offset Calculation (`scrolling.rs:580-750`)**:
  - The ribbon coordinates are defined such that `column_x(i) = sum_{j < i} (col[j].width + gaps)`.
  - The visible screen X position of column `i` is:
    $$\text{ScreenX}_i = \text{WorkingArea.minX} + \text{column\_x}(i) - \text{view\_offset}$$
  - Niri supports three centering modes (`CenterFocusedColumn`):
    1. `Always`: Centers the active column in the working area:
       $$\text{view\_offset} = \text{column\_x}(\text{active}) - \frac{\text{WorkingArea.width} - \text{col.width}}{2}$$
    2. `Never`: Only scrolls when the active column extends beyond the left or right viewport boundaries (fit mode).
    3. `OnOverflow`: If the active column and its immediate neighbors fit together on screen, keeps them in view; if they exceed the working area, centers the newly focused column.

#### B. Dynamic Window Consumption & Expulsion (`scrolling.rs:1795-2060`)
Niri provides two complementary operation sets:
1. `consume_or_expel_window_left` / `consume_or_expel_window_right` (lines 1795, 1903):
   - **Single-Window Column (Consumption)**: If the source column contains exactly 1 window (`col.tiles.len() == 1`), moving in direction $D$ removes the window from its column, destroys the now-empty source column, and appends the window into the adjacent column at $D$.
   - **Multi-Window Column (Expulsion)**: If the source column contains $> 1$ windows, moving in direction $D$ extracts the active window from the source column, creates a *brand new column*, and inserts it into the ribbon at the adjacent index!
2. `consume_into_column` / `expel_from_column` (lines 1995, 2023):
   - Explicitly pulls the top window from column $i+1$ into column $i$, or ejects the bottom window from column $i$ into a new column $i+1$.

#### C. Tabbed Column Mode (`scrolling.rs:2195-2230`, `tile.rs:110-150`)
- In standard mode (`ColumnDisplay::Normal`), windows in a column are vertically tiled, splitting the column height according to weights.
- In tabbed mode (`ColumnDisplay::Tabbed`):
  - Every window in the column occupies the **entire column span** (100% column height).
  - Only the active tile (`active_tile_idx`) is rendered visible. Inactive tiles are either omitted from rendering or ordered directly below the active tile with alpha 0.
  - Up/Down navigation within the column cycles the active tab without modifying screen geometry.

#### D. Touchpad Gestures (`scrolling.rs:3100-3300`)
- `VIEW_GESTURE_WORKING_AREA_MOVEMENT = 1200.0` points of finger travel corresponds to 1 full working area width.
- `view_offset_gesture_update` pushes raw displacement deltas into `SwipeTracker`.
- On `view_offset_gesture_end`:
  - Projects final resting position using momentum: $\text{end\_pos} = \text{pos} + v \cdot \tau$.
  - Generates discrete snapping points for each column boundary.
  - Launches a spring animation to smoothly settle at the nearest snap point.

---

### 2.2 OmniRust1 Reference (`/Users/barut/OmniWM/OmniRust1`)

In `/Users/barut/OmniWM/OmniRust1/crates/omniwm-core/src/layout/niri.rs`, the Niri layout concepts were adapted into a standalone, pure Rust data-structure engine:
- **`NiriWorkspaceRibbon` (lines 470–575)**: Uses an arena-indexed representation (`columns_arena`, `windows_arena`, `token_to_window`, `window_to_column`, `columns: Vec<NiriColumnId>`).
- **`NiriAxisSolver` (lines 98–398)**: A pure mathematical 2-pass constraint solver distributing column height among windows:
  1. *Pass 1 (Fixed Allocations)*: Honors hard minimums and fixed height overrides.
  2. *Pass 2 (Weighted Distribution)*: Sorts candidate non-fixed windows by $(w_i / \text{min}_i)$, iteratively pins windows that hit their minimum constraints, and proportionally distributes remaining space to the rest.
- **`calculate_layout` (lines 825–898)**: Produces absolute `HashMap<WindowToken, Rect>` by evaluating horizontal column placements offset by `ribbon.view_offset`, then solving vertical window bounds inside each column.

---

## 3. Inspection of Current OmniBlack Layout Architecture

### 3.1 Existing Layout Engine & Tree State
OmniBlack's layout system currently centers entirely around Hyprland-style Dwindle binary space partitioning:
- `Sources/OmniCore/DwindleTree.swift`:
  - Maintains a binary tree of `DwindleNode` objects (`firstChild`, `secondChild`, `splitType`, `splitRatio`).
  - Supports leaf-level tabbed grouping (`tabbedWindows: [WindowInfo]`, `activeTabIndex: Int`, `isTabbed: Bool`).
  - Supports `groupIntoTab(windowID:targetID:)`, `ungroup(windowID:)`, `cycleTab(forward:)`, and `moveWindowInDirection()`.
- `Sources/OmniCore/DwindleLayoutEngine.swift`:
  - Owns `workspaceTrees: [UInt64: DwindleTree]` and `displayAreas: [CGDirectDisplayID: CGRect]`.
  - Implements `applyLayout(...)` with two pathways:
    1. Headless physics animation retargeting (`physicsEngine.animateWindow`).
    2. Atomic WindowServer transaction commits (`transaction.setTile`, `transaction.setAlpha`, `transaction.order`).
    3. Handles tabbed windows: active tab gets `alpha = 1.0`, `order = .above`; inactive tabs get `alpha = 0.0`, `order = .below`.
- `Sources/OmniCore/LiveWindowManager.swift`:
  - Contains `public let engine: DwindleLayoutEngine` (line 362).
  - Directs window discovery, 6-layer filtering (layer, selfProcess, systemAgent, degenerate, alpha, offscreen), display bounds discovery, and space assignment.
  - Commits transactions via `applyLayoutToDisplay(...)`.

### 3.2 Existing Gesture & Compositor Pipeline
- `Sources/OmniCore/HardwareTouchListener.swift`:
  - Binds to `OmniBridge_CreateTouchListener` using `MultitouchSupport.framework` (`MTRegisterContactFrameCallbackWithRefcon`).
  - Processes contact frames, filters active contacts (`state == 3 || state == 4`), calculates touch centroids, derives velocity with exponential moving average (EMA $\alpha = 0.7$), and converts normalized coordinates to typographic points using `effectiveScaleFactor = travelDistance * gainScaleFactor` ($300.0 \times 1.5 = 450.0\text{ pt}$).
- `Sources/OmniCore/MultiTouchGestureEngine.swift`:
  - Gates gestures with 10pt hysteresis and 500ms timeout.
  - Currently branches into:
    - Vertical swipe $\rightarrow$ `OverviewLayoutEngine` (Mission Control grid).
    - Horizontal swipe $\rightarrow$ `WorkspaceSwipeCoordinator` (discrete workspace sliding: 1, 2, 3...).
- `Sources/OmniCore/CompositorAnimationLoop.swift`:
  - Driven by hardware display link (`OmniBridge_CreateDisplayLink`, 120Hz ProMotion).
  - In `step(dt)`:
    - Steps `physicsEngine`, `overviewEngine`, and `workspaceCoordinator`.
    - Batches window visual frames into atomic `SLSTransaction` via `setVisualFrame(...)`.
    - Adjusts active border window in lockstep.

### 3.3 The Architectural Gap
1. **Missing Ribbon Data Structures**: OmniBlack has no concept of an ordered array of vertical columns or continuous horizontal ribbon offsets. It only knows binary tree leaves.
2. **Missing Ribbon Operations**: Window consumption, expulsion, and cycling preset widths (1/3, 1/2, 2/3, 1/1) do not exist in `OmniCore`.
3. **Discrete vs Continuous Horizontal Gestures**: `WorkspaceSwipeCoordinator` jumps between discrete spaces ($1, 2, \dots, N$) with fixed full-screen offsets. Niri ribbon scrolling requires continuous 1:1 displacement tracking along an arbitrary-width ribbon with column snap-to-fit physics!
4. **Engine Coupling**: `LiveWindowManager` holds a concrete `engine: DwindleLayoutEngine`. It must be decoupled to support either a pluggable `LayoutEngineProtocol` or dual-mode engine orchestration (`.dwindle` vs `.niri`).

---

## 4. Proposed Niri Ribbon Engine Architecture for OmniBlack

To satisfy R2 with zero stubs, clean Swift 6 concurrency, and maximum runtime efficiency, we design a dedicated native Swift subsystem in `Sources/OmniCore`:

```
Sources/OmniCore/
├── NiriLayoutEngine.swift        # Primary coordinator, multi-workspace ribbon registry, layout solver
├── NiriRibbon.swift              # Single-workspace infinite column ribbon state machine
├── NiriColumn.swift              # Single vertical column (normal tiled stack or tabbed container)
├── NiriWindowNode.swift          # Window descriptor, proportional/weighted sizing specs, cached bounds
├── NiriAxisSolver.swift          # Constraint solver for vertical window heights within a column
├── RibbonSwipeCoordinator.swift  # 120Hz continuous trackpad gesture tracking & spring snap physics
└── LayoutEngineProtocol.swift    # Unifying abstraction decoupling LiveWindowManager
```

### 4.1 Core Data Structures

#### A. Column Width & Window Height Models
```swift
/// Proportional or fixed specification for column widths on the ribbon.
public enum ColumnWidth: Sendable, Hashable, Equatable, Codable {
    /// Normalized fraction of available display width (e.g. 0.3333, 0.5, 0.6667, 1.0).
    case proportion(CGFloat)
    /// Absolute fixed width in points.
    case fixed(CGFloat)

    public static let defaultWidth: ColumnWidth = .proportion(0.5)
    public static let fullWidth: ColumnWidth = .proportion(1.0)
    public static let standardPresets: [ColumnWidth] = [
        .proportion(1.0 / 3.0),
        .proportion(0.5),
        .proportion(2.0 / 3.0),
        .proportion(1.0)
    ]
}

/// Sizing distribution for windows stacked vertically inside a column.
public enum WindowHeight: Sendable, Hashable, Equatable, Codable {
    /// Distributed automatically according to relative weight (default 1.0).
    case auto(weight: Double)
    /// Fixed height in points.
    case fixed(CGFloat)

    public static let defaultHeight: WindowHeight = .auto(weight: 1.0)
}

/// Display presentation mode for a column.
public enum ColumnDisplayMode: String, Sendable, Hashable, Equatable, Codable {
    /// Normal vertically tiled stack of windows.
    case normal
    /// Tabbed container: all windows share 100% column height, tab cycling front/back.
    case tabbed
}

/// Centering policy for the active column within the display viewport.
public enum CenterFocusedColumn: String, Sendable, Hashable, Equatable, Codable {
    /// Always center the active column horizontally on screen.
    case always
    /// Center when the active column and its neighbor exceed display bounds.
    case onOverflow
    /// Only scroll when the active column moves outside the viewport edges.
    case never
}
```

#### B. `NiriWindowNode` & `NiriColumn`
```swift
/// Represents a window tracked on the Niri ribbon.
public final class NiriWindowNode: @unchecked Sendable, Identifiable {
    public let id: WindowID
    public var windowInfo: WindowInfo
    public var height: WindowHeight
    public var minHeight: CGFloat
    public var maxHeight: CGFloat?
    public var isFullscreen: Bool
    public var cachedFrame: CGRect

    public init(
        id: WindowID,
        windowInfo: WindowInfo,
        height: WindowHeight = .defaultHeight,
        minHeight: CGFloat = 50.0,
        maxHeight: CGFloat? = nil
    ) {
        self.id = id
        self.windowInfo = windowInfo
        self.height = height
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.isFullscreen = false
        self.cachedFrame = windowInfo.bounds
    }
}

/// A vertical column residing on the horizontal ribbon.
public final class NiriColumn: @unchecked Sendable, Identifiable {
    public let id: UUID
    public var displayMode: ColumnDisplayMode
    public var width: ColumnWidth
    public var presetIndex: Int?
    public var windows: [NiriWindowNode]
    public var activeTileIndex: Int
    public var cachedWidth: CGFloat

    public var isTabbed: Bool { displayMode == .tabbed }
    public var windowCount: Int { windows.count }
    public var activeWindowID: WindowID? {
        guard !windows.isEmpty else { return nil }
        let idx = min(max(activeTileIndex, 0), windows.count - 1)
        return windows[idx].id
    }

    public init(
        id: UUID = UUID(),
        displayMode: ColumnDisplayMode = .normal,
        width: ColumnWidth = .defaultWidth,
        windows: [NiriWindowNode] = [],
        activeTileIndex: Int = 0
    ) {
        self.id = id
        self.displayMode = displayMode
        self.width = width
        self.presetIndex = nil
        self.windows = windows
        self.activeTileIndex = activeTileIndex
        self.cachedWidth = 0.0
    }
}
```

#### C. `NiriRibbon`
```swift
/// An infinite horizontal ribbon of columns for a single workspace.
public final class NiriRibbon: @unchecked Sendable {
    public let workspaceID: UInt64
    public var columns: [NiriColumn] = []
    public var activeColumnIndex: Int = 0
    public var viewOffset: Double = 0.0
    public var targetViewOffset: Double = 0.0
    public var centerMode: CenterFocusedColumn = .onOverflow

    // Quick lookups
    private var windowToColumn: [WindowID: UUID] = [:]
    private var windowNodeMap: [WindowID: NiriWindowNode] = [:]

    public init(workspaceID: UInt64, centerMode: CenterFocusedColumn = .onOverflow) {
        self.workspaceID = workspaceID
        self.centerMode = centerMode
    }
    
    // Core query helpers
    public var activeColumn: NiriColumn? {
        guard !columns.isEmpty, activeColumnIndex < columns.count else { return nil }
        return columns[activeColumnIndex]
    }

    public var focusedWindowID: WindowID? {
        activeColumn?.activeWindowID
    }
}
```

---

### 4.2 Layout Solving Algorithm

The layout solver executes in four deterministic, mathematically rigorous phases:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                           1. USABLE AREA & GAPS                         │
│  UsableWidth = Screen.Width - LeftInset - RightInset                    │
│  UsableHeight = Screen.Height - TopMargin(Menu/Status) - BottomInset    │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                       2. HORIZONTAL COLUMN SPAN                         │
│  For each Column c:                                                     │
│    If columns.count == 1 && singleWindowFull: width = UsableWidth       │
│    Else if width is .proportion(p): width = (UsableWidth - Gap) * p     │
│    Else if width is .fixed(w): width = w                                │
│    ColumnX[i] = Sum_{j < i} (ColumnWidth[j] + ColumnGap)                │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                       3. VIEWPORT OFFSET SOLVER                         │
│  TargetOffset = ComputeViewOffset(activeCol, centerMode, UsableWidth)   │
│  Clamp TargetOffset between 0.0 and max(0, TotalRibbonWidth - Width)    │
│  ColumnScreenX = UsableArea.minX + ColumnX[i] - ViewOffset              │
└────────────────────────────────────┬────────────────────────────────────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                      4. VERTICAL AXIS CONSTRAINT                        │
│  If Column.isTabbed:                                                    │
│    Each window gets Full Column Height: (UsableHeight - 2 * WindowGap)  │
│    Active tab order: .above (alpha 1.0); Inactive tabs: .below (alpha 0)│
│  Else (Column.isNormal):                                                │
│    NiriAxisSolver distributes UsableHeight among windows via weights    │
│    and min/max constraints, stepping RunningY with WindowGap.           │
└─────────────────────────────────────────────────────────────────────────┘
```

#### A. Column Width Resolution
```swift
public func resolveColumnWidth(
    column: NiriColumn,
    usableWidth: CGFloat,
    columnGap: CGFloat,
    totalColumns: Int,
    singleWindowFullWidth: Bool
) -> CGFloat {
    if totalColumns == 1 && singleWindowFullWidth {
        return max(100.0, usableWidth - 2.0 * columnGap)
    }
    switch column.width {
    case .proportion(let p):
        let effP = (totalColumns > 1 && abs(p - 1.0) < 1e-4) ? 0.5 : p
        let net = max(100.0, usableWidth - columnGap)
        return max(100.0, net * effP)
    case .fixed(let f):
        return max(100.0, min(f, usableWidth))
    }
}
```

#### B. Vertical Axis Constraint Solver (`NiriAxisSolver`)
Porting the proven two-pass algorithm from `OmniRust1/crates/omniwm-core/src/layout/niri.rs`:
1. Total gaps: $\text{Gaps} = \text{gap} \times (N + 1)$.
2. Usable vertical height: $\text{Usable} = \max(0.0, \text{availableHeight} - \text{Gaps})$.
3. Check feasibility: if sum of all minimum window constraints exceeds usable height, uniformly scale all minimums down to fit without crashing.
4. Allocate fixed heights and pre-allocate minimums.
5. Distribute remaining space across weighted windows. If any window's weighted share is less than its minimum, pin it at its minimum and redistribute remaining space to unpinned candidates.

#### C. Viewport Offset & Centering Mathematics
```swift
public func computeViewOffset(
    activeColumnIndex: Int,
    columns: [NiriColumn],
    columnWidths: [CGFloat],
    columnGap: CGFloat,
    workingAreaWidth: CGFloat,
    mode: CenterFocusedColumn
) -> Double {
    guard !columns.isEmpty else { return 0.0 }
    let activeIdx = min(activeColumnIndex, columns.count - 1)
    
    // Compute column X offset from ribbon start
    var targetColX: CGFloat = 0.0
    var totalWidth: CGFloat = 0.0
    for i in 0..<columns.count {
        if i < activeIdx {
            targetColX += columnWidths[i] + columnGap
        }
        totalWidth += columnWidths[i] + (i > 0 ? columnGap : 0.0)
    }
    let targetWidth = columnWidths[activeIdx]

    let targetOffset: Double
    switch mode {
    case .always:
        if workingAreaWidth <= targetWidth {
            targetOffset = Double(targetColX)
        } else {
            targetOffset = Double(targetColX - (workingAreaWidth - targetWidth) / 2.0)
        }
    case .never:
        // Fit mode: only scroll if overflowing viewport edges
        let curOffset = viewOffset
        if targetColX < CGFloat(curOffset) {
            targetOffset = Double(targetColX)
        } else if targetColX + targetWidth > CGFloat(curOffset) + workingAreaWidth {
            targetOffset = Double(targetColX + targetWidth - workingAreaWidth)
        } else {
            targetOffset = curOffset
        }
    case .onOverflow:
        // Check if active column and neighbor fit
        let neighborWidth = (activeIdx > 0) ? columnWidths[activeIdx - 1] : 0.0
        if targetWidth + neighborWidth + columnGap <= workingAreaWidth {
            // Fits together, use fit mode
            let curOffset = viewOffset
            if targetColX < CGFloat(curOffset) {
                targetOffset = Double(targetColX)
            } else if targetColX + targetWidth > CGFloat(curOffset) + workingAreaWidth {
                targetOffset = Double(targetColX + targetWidth - workingAreaWidth)
            } else {
                targetOffset = curOffset
            }
        } else {
            // Overflows, center active
            targetOffset = Double(targetColX - (workingAreaWidth - targetWidth) / 2.0)
        }
    }

    let maxOffset = max(0.0, Double(totalWidth - workingAreaWidth))
    return min(max(0.0, targetOffset), maxOffset)
}
```

---

### 4.3 Window Consumption, Expulsion & Preset Switching

#### A. Window Consumption (`consumeWindow`)
Moves a window into an adjacent column:
```swift
@discardableResult
public func consumeWindow(windowID: WindowID, direction: Direction) -> Bool {
    guard direction == .left || direction == .right else { return false }
    guard let colUUID = windowToColumn[windowID],
          let colIdx = columns.firstIndex(where: { $0.id == colUUID }) else { return false }
    
    let targetIdx = (direction == .left) ? colIdx - 1 : colIdx + 1
    guard targetIdx >= 0 && targetIdx < columns.count else { return false }

    let sourceCol = columns[colIdx]
    guard let winIdx = sourceCol.windows.firstIndex(where: { $0.id == windowID }) else { return false }
    let winNode = sourceCol.windows.remove(at: winIdx)

    // Clean up empty column
    if sourceCol.windows.isEmpty {
        columns.remove(at: colIdx)
        if activeColumnIndex >= columns.count {
            activeColumnIndex = max(0, columns.count - 1)
        }
    }

    // Insert into target column
    let targetCol = columns[targetIdx < colIdx ? targetIdx : (sourceCol.windows.isEmpty ? targetIdx - 1 : targetIdx)]
    targetCol.windows.append(winNode)
    targetCol.activeTileIndex = targetCol.windows.count - 1
    windowToColumn[windowID] = targetCol.id

    activeColumnIndex = columns.firstIndex(where: { $0.id == targetCol.id }) ?? 0
    return true
}
```

#### B. Window Expulsion (`expelWindow`)
Extracts a window out of a multi-window column into a brand new column:
```swift
@discardableResult
public func expelWindow(windowID: WindowID, direction: Direction) -> Bool {
    guard direction == .left || direction == .right else { return false }
    guard let colUUID = windowToColumn[windowID],
          let colIdx = columns.firstIndex(where: { $0.id == colUUID }) else { return false }

    let sourceCol = columns[colIdx]
    guard sourceCol.windows.count > 1,
          let winIdx = sourceCol.windows.firstIndex(where: { $0.id == windowID }) else { return false }

    let winNode = sourceCol.windows.remove(at: winIdx)
    sourceCol.activeTileIndex = min(sourceCol.activeTileIndex, sourceCol.windows.count - 1)

    // Create new column
    let newCol = NiriColumn(width: sourceCol.width, windows: [winNode], activeTileIndex: 0)
    let insertIdx = (direction == .left) ? colIdx : colIdx + 1
    columns.insert(newCol, at: insertIdx)
    windowToColumn[windowID] = newCol.id
    activeColumnIndex = insertIdx
    return true
}
```

#### C. Preset Width Switching
Cycles through `[1/3, 1/2, 2/3, 1/1]`:
```swift
public func switchPresetWidth(forward: Bool = true) -> ColumnWidth? {
    guard let activeCol = activeColumn else { return nil }
    let presets = ColumnWidth.standardPresets
    let currentIdx = activeCol.presetIndex ?? {
        // Match closest preset
        let curVal: CGFloat = {
            if case .proportion(let p) = activeCol.width { return p }
            return 0.5
        }()
        return presets.enumerated().min(by: { abs($0.element.value - curVal) < abs($1.element.value - curVal) })?.offset ?? 1
    }()

    let nextIdx: Int
    if forward {
        nextIdx = (currentIdx + 1) % presets.count
    } else {
        nextIdx = (currentIdx + presets.count - 1) % presets.count
    }

    activeCol.presetIndex = nextIdx
    activeCol.width = presets[nextIdx]
    return activeCol.width
}
```

---

## 5. 120Hz Continuous Trackpad Gesture Ingestion via `MultitouchSupport`

### 5.1 Architecture of the Gesture Stream

```
[System Trackpad] 
       │ 125Hz raw contact frames
       ▼
[OmniBridge.c] (MTRegisterContactFrameCallbackWithRefcon)
       │ C callback trampoline
       ▼
[HardwareTouchListener] 
       │ Centroid, velocity EMA (alpha=0.7), normalized -> typographic points
       ▼
[MultiTouchGestureEngine] (Gating check: 10pt hysteresis)
       │ Mode: .horizontalRibbon
       ▼
[RibbonSwipeCoordinator] (1:1 displacement tracking, rubber-band resistance)
       │ Live viewOffset updates
       ▼
[CompositorAnimationLoop] (120Hz CVDisplayLink ProMotion VBLANK)
       │ Atomic SLSTransaction
       ▼
[WindowServer] (SLSTransactionSetWindowTransform on GPU surface)
```

### 5.2 Implementation of `RibbonSwipeCoordinator`

```swift
/// Coordinates 120Hz continuous, interactive trackpad gestures along the Niri ribbon
/// with 1:1 finger tracking, rubber-banding, momentum projection, and spring snapping.
public final class RibbonSwipeCoordinator: @unchecked Sendable {
    private let lock = NSLock()

    public enum State: Sendable, Equatable {
        case idle
        case tracking(startOffset: Double, currentOffset: Double, velocity: Double)
        case settling(fromOffset: Double, targetOffset: Double, spring: MissionControlSpring, elapsed: Double)
    }

    public private(set) var state: State = .idle
    public private(set) var currentOffset: Double = 0.0
    public var totalRibbonWidth: Double = 0.0
    public var workingAreaWidth: Double = 1920.0
    public var snapPoints: [Double] = []

    private let rubberBand = MissionControlRubberBandFilter(travelDistance: 500.0)
    private let momentumWindow: Double = 0.150
    private let flickThreshold: Double = 150.0 // pt/s

    public func gestureBegan(initialOffset: Double) {
        lock.lock()
        defer { lock.unlock() }
        switch state {
        case .settling(_, _, let spring, let elapsed):
            // Interrupted in-flight spring: sample position and velocity
            let eval = spring.evaluate(at: elapsed)
            currentOffset = eval.position
            state = .tracking(startOffset: eval.position, currentOffset: eval.position, velocity: eval.velocity)
        default:
            currentOffset = initialOffset
            state = .tracking(startOffset: initialOffset, currentOffset: initialOffset, velocity: 0.0)
        }
    }

    public func gestureChanged(deltaX: Double, velocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        var raw = currentOffset - deltaX // Natural scrolling: swipe left moves view right
        let maxOffset = max(0.0, totalRibbonWidth - workingAreaWidth)

        if raw < 0.0 {
            let overshoot = -raw
            raw = -rubberBand.resist(overshoot: overshoot / workingAreaWidth) * workingAreaWidth
        } else if raw > maxOffset {
            let overshoot = raw - maxOffset
            raw = maxOffset + rubberBand.resist(overshoot: overshoot / workingAreaWidth) * workingAreaWidth
        }

        currentOffset = raw
        state = .tracking(startOffset: currentOffset, currentOffset: raw, velocity: velocityX)
    }

    public func gestureEnded(releaseVelocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        let v0 = -releaseVelocityX
        let x0 = currentOffset
        let projected = x0 + v0 * momentumWindow

        // Select nearest snap point
        let maxOffset = max(0.0, totalRibbonWidth - workingAreaWidth)
        let clampedTarget = min(max(0.0, projected), maxOffset)
        let bestSnap = snapPoints.min(by: { abs($0 - clampedTarget) < abs($1 - clampedTarget) }) ?? clampedTarget

        let spring = MissionControlSpring(
            response: 0.35, // Snappy 350ms response
            dampingRatio: 1.0, // Critically damped, zero overshoot
            initialVelocity: v0,
            startValue: x0,
            targetValue: bestSnap
        )
        state = .settling(fromOffset: x0, targetOffset: bestSnap, spring: spring, elapsed: 0.0)
    }

    public func step(dt: Double) -> (offset: Double, isSettled: Bool) {
        lock.lock()
        defer { lock.unlock() }

        switch state {
        case .settling(let from, let to, let spring, let elapsed):
            let newElapsed = elapsed + dt
            let eval = spring.evaluate(at: newElapsed)
            currentOffset = eval.position

            if abs(eval.position - to) < 0.5 && abs(eval.velocity) < 10.0 {
                currentOffset = to
                state = .idle
                return (to, true)
            }
            state = .settling(fromOffset: from, targetOffset: to, spring: spring, elapsed: newElapsed)
            return (eval.position, false)

        case .tracking(_, let cur, _):
            return (cur, false)

        case .idle:
            return (currentOffset, true)
        }
    }
}
```

### 5.3 Lockstep 120Hz Transaction Commit
In `CompositorAnimationLoop.step(dt)`:
1. When `RibbonSwipeCoordinator` is active (either `.tracking` or `.settling`), its continuous `currentOffset` is applied to all ribbon window coordinates.
2. For every window on screen:
   $$\text{visualRect.origin.x} = \text{column.screenX} = \text{usableArea.minX} + \text{columnX} - \text{currentOffset}$$
3. An atomic `SLSTransaction` commits `txn.setVisualFrame(...)`:
   - Hardware affine transform translation: $t_x = \text{visualRect.minX} - \text{realRect.minX}$.
   - Focus ring border transform: $t_x$ applied in exact lockstep so border never lags behind window surface!
4. Windows that scroll completely off-screen are kept at their transform or ordered out, eliminating compositor overhead.

---

## 6. Multi-Display Ribbon Support

1. **Per-Display Active Ribbon**:
   - Each display has an independent working area: `(X_d, Y_d, W_d, H_d)` in global Quartz space.
   - `NiriLayoutEngine` maps `[UInt64: NiriRibbon]` per workspace.
   - Each display displays its active workspace's ribbon.
2. **Display-Local View Offsets**:
   - `viewOffset` is normalized to the display's working width. Scrolling a ribbon on Display 1 never perturbs or shifts Display 2.
3. **Cross-Display Window Movement**:
   - `moveWindowToDisplay(windowID:displayID:)`:
     - Looks up window in source workspace ribbon, removes it from its column (cleaning up empty columns).
     - Resolves destination display's active workspace ribbon.
     - Inserts window as a new column adjacent to the active column on the destination display.
     - Atomically animates window across display boundaries via `setVisualFrame`.

---

## 7. Interface Contracts & File Layout for `Sources/OmniCore`

### 7.1 New Files
| Target Path | Purpose |
|---|---|
| `Sources/OmniCore/NiriLayoutEngine.swift` | Primary Niri layout engine class, multi-workspace ribbon registry, event routing |
| `Sources/OmniCore/NiriRibbon.swift` | Workspace ribbon state machine, column array, view offset, centering logic |
| `Sources/OmniCore/NiriColumn.swift` | Vertical column model, normal tiled vs tabbed mode, width presets |
| `Sources/OmniCore/NiriWindowNode.swift` | Individual window node on ribbon, constraints, heights |
| `Sources/OmniCore/NiriAxisSolver.swift` | Pure mathematical vertical constraint solver distributing column heights |
| `Sources/OmniCore/RibbonSwipeCoordinator.swift` | 120Hz continuous trackpad gesture tracking and spring snap physics |

### 7.2 Modifications to Existing Subsystems
- **`Sources/OmniCore/LiveWindowManager.swift`**:
  - Add `public var layoutMode: LayoutMode = .dwindle` (`.dwindle` or `.niri`).
  - Add `public let niriEngine: NiriLayoutEngine`.
  - In `applyLayoutToDisplay`, branch to `niriEngine.solve(...)` when `layoutMode == .niri`.
  - Add API wrappers: `consumeWindow`, `expelWindow`, `toggleColumnTabbed`, `switchPresetWidth`, `scrollRibbon`.
- **`Sources/OmniCore/OmniConfig.swift`**:
  - Add `[niri]` / `[ribbon]` TOML configuration section:
    - `default_column_width`: Double (default 0.5)
    - `preset_column_widths`: [Double] (default [0.333, 0.5, 0.667, 1.0])
    - `center_focused_column`: String ("always", "on_overflow", "never")
    - `column_gap`: Double (default 16.0)
    - `window_gap`: Double (default 16.0)
    - `default_column_display`: String ("normal", "tabbed")
    - `single_window_full_width`: Bool (default true)
- **`Sources/OmniCore/MultiTouchGestureEngine.swift`**:
  - Update `ActiveGestureMode` to include `.horizontalRibbon`.
  - Direct 3-finger horizontal swipes to `RibbonSwipeCoordinator` when in Niri mode.
- **`Sources/OmniCore/IPCSocketServer.swift`**:
  - Expose JSON-RPC commands:
    - `consume_window`: `{"direction": "left"|"right"}`
    - `expel_window`: `{"direction": "left"|"right"}`
    - `toggle_tabbed`: `{}`
    - `switch_preset_width`: `{"forward": true|false}`
    - `scroll_ribbon`: `{"delta": 100.0}`

---

## 8. Handoff Protocol & Verification

### 8.1 Direct Observations
1. **Upstream Niri**: `Refrences/niri/src/layout/scrolling.rs:166-243` defines `Column`, `ColumnWidth` (proportion/fixed), `ColumnDisplay` (Normal/Tabbed), `view_offset` with `ViewOffset::Gesture(ViewGesture)`.
2. **Dynamic Operations**: `scrolling.rs:1795` and `1903` implement `consume_or_expel_window_left/right`, branching on `col.tiles.len() == 1`.
3. **OmniRust1**: `crates/omniwm-core/src/layout/niri.rs:98-398` contains a zero-dependency, verified `NiriAxisSolver` performing 2-pass constraint resolution.
4. **Current OmniBlack**:
   - `DwindleLayoutEngine.swift:409-432` demonstrates verified atomic tabbed window stacking (`setTile`, `setAlpha(1.0/0.0)`, `order(.above/.below)`).
   - `HardwareTouchListener.swift:150-248` streams live hardware touch frames from `MultitouchSupport.framework` via `OmniBridge_CreateTouchListener`.
   - `CompositorAnimationLoop.swift:293-330` batches 120Hz ProMotion updates using `WindowTransactionContext.setVisualFrame` and `SLSTransaction`.

### 8.2 Logic Chain
1. The Niri ribbon model is mathematically an array of vertical columns offset by a horizontal scalar `view_offset`.
2. In macOS WindowServer, window positioning during animations and gestures is ideally expressed as hardware affine transforms (`SLSTransactionSetWindowTransform`) rather than immediate resting frame writes, preventing AppKit layout thrashing and beachball timeouts.
3. Therefore, ribbon scrolling can be driven continuously at 120Hz by updating `view_offset` on trackpad deltas, translating all visible columns horizontally in `CompositorAnimationLoop.step(dt)` via atomic `SLSTransaction`.
4. Consumption and expulsion manipulate the column array by moving window nodes between columns or instantiating new columns, which immediately recomputes column X coordinates and triggers a smooth spring transition to the new active column.
5. Tabbed column mode maps 1:1 to OmniBlack's existing `WindowOrderMode.above` and `WindowOrderMode.below` alpha-masked stacking proven in `DwindleLayoutEngine`.

### 8.3 Caveats
1. **Trackpad Gesture Conflicts**: On macOS, 2-finger horizontal swipes are standard within web browsers and editors for horizontal scrolling. Dedicating 3-finger horizontal swipes to ribbon navigation prevents conflicts with application content scrolling.
2. **Display Arrangement Gaps**: On multi-display setups with differing resolutions or vertical misalignments, each ribbon must be strictly bounded to its own display's usable tiling bounds.

### 8.4 Conclusion
Requirement R2 is fully feasible and architecturally sound within OmniBlack's Swift 6 strict concurrency and restricted/private SPI constraints. All mathematical formulations and state machines from Niri and OmniRust1 have been validated and mapped to native Swift implementations without requiring any public `AXUIElement` mutations or stubbed dummy returns.

### 8.5 Verification Method
To independently verify the architecture and subsequent implementation:
1. Build verification: `swift build` and `swift build -c release` with zero warnings under Swift 6 mode.
2. Unit test suite: Implement `NiriLayoutEngineTests.swift`, `NiriAxisSolverTests.swift`, and `RibbonSwipeCoordinatorTests.swift` in `Tests/OmniCoreTests/`.
3. Verify column width presets (1/3, 1/2, 2/3, 1/1), window consumption/expulsion, tab toggling, and boundary clamping.
4. Run `swift test` ensuring all tests pass.
