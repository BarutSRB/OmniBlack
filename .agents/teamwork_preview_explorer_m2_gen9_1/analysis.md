# Comprehensive Code-Level Exploration & Implementation Strategy: Milestone M2
## Niri Infinite Horizontal Scrolling Ribbon Engine (Features 6, 7, 8, 9, 10, 11)

**Date**: 2026-09-22T03:45:15Z  
**Agent**: `teamwork_preview_explorer_m2_gen9_1`  
**Target Milestone**: Milestone M2 (Niri Infinite Horizontal Scrolling Ribbon Engine)  
**Target Packages**: `OmniCore`, `OmniBridge`, `omniblackd`, `OmniCoreTests`  
**Governing Documents**: `ORIGINAL_REQUEST.md` (header `## 2026-09-22T03:40:31Z`), `PROJECT.md`, `AGENTS.md`  

---

## 1. Executive Summary & Problem Scope

OmniBlack has successfully completed and certified Milestone M0 (Diagnostic Probes and WindowServer Transform Semantics) and Milestone M1 (Restricted & Private macOS SPI Parity, 100% elimination of public `AXUIElement` window mutations in production paths).

The objective of Milestone M2 is to implement the **Niri-inspired Infinite Horizontal Scrolling Ribbon Layout Engine** in `Sources/OmniCore`, achieving complete functional parity with modern scrollable tiling window managers (e.g. Niri for Wayland and OmniWM's scrollable ribbon architecture).

This milestone encompasses six foundational features defined in `PROJECT.md`:
1. **Feature 6 (Niri_Models)**: `ColumnWidth` (.proportion, .fixed, presets 1/3, 1/2, 2/3, 1/1), `ColumnDisplayMode` (.normal, .tabbed), `NiriWindowNode`, `NiriColumn`, `NiriRibbon`.
2. **Feature 7 (Niri_AxisSolver)**: 2-pass vertical constraint solver distributing column heights under min/max constraints and weights (`NiriAxisSolver.swift`).
3. **Feature 8 (Niri_LayoutEngine)**: Multi-workspace ribbon registry, display-specific usable tiling bounds, centering policies (`.always`, `.onOverflow`, `.never`), and viewport offset calculation (`NiriLayoutEngine.swift`).
4. **Feature 9 (Niri_DynamicOperations)**: Window consumption into adjacent columns (`consumeWindow`), window expulsion into new columns (`expelWindow`), column tab mode toggling, preset width cycling (`switchPresetWidth`).
5. **Feature 10 (Niri_TrackpadGestures)**: 120Hz continuous trackpad gesture scrolling via `MultitouchSupport.framework` contact frames, `RibbonSwipeCoordinator` with 1:1 displacement, rubber-banding, momentum projection, and spring snapping to column boundaries.
6. **Feature 11 (Niri_MultiDisplay)**: Per-display active ribbon tracking, display-local view offsets, and cross-display window migration.

All implementations must strictly satisfy:
- **AGENTS.md API Selection Hierarchy**: Window manipulation and geometry must strictly utilize private SkyLight SPIs (`_SLSMoveWindowWithGroup`, `_SLSSetWindowShape`, `SLSTransactionSetWindowLockedBounds`, `SLSTransactionSetWindowTransform`) with **zero public AX mutations**.
- **Swift 6 Strict Concurrency**: All Swift types must conform to `.swiftLanguageMode(.v6)` and compile with zero warnings and zero errors.
- **Zero Stub Policy**: Production implementations in `Sources/` must be 100% functional without placeholder returns.

---

## 2. Codebase Baseline & Gap Analysis

An exhaustive inspection of `Sources/OmniCore/`, `Sources/OmniBridge/`, `Sources/omniblackd/`, and `Tests/OmniCoreTests/` reveals the following findings:

### 2.1 State of Niri Data Structures in `Sources/OmniCore`
- **Current State**: None of the Niri files or data structures exist in `Sources/OmniCore`.
  - `NiriWindowNode.swift`: **Missing**
  - `NiriColumn.swift`: **Missing**
  - `NiriRibbon.swift`: **Missing**
  - `NiriAxisSolver.swift`: **Missing**
  - `NiriLayoutEngine.swift`: **Missing**
  - `RibbonSwipeCoordinator.swift`: **Missing**
- **Existing Layout Engines**:
  - `DwindleLayoutEngine.swift` (Hyprland-inspired BSP layout tree, split ratios, tabbed nodes, leaf solver).
  - `OverviewLayoutEngine.swift` (Mission Control overview grid solver, dynamic row/column layout).
- **Reference Implementation**:
  - In `/Users/barut/OmniWM/OmniWM/Sources/OmniWM/Core/Layout/Niri/`, a complete, battle-tested reference implementation of Niri layout algorithms, column consumption/expulsion, and constraint solvers exists (`NiriConstraintSolver.swift`, `NiriContainer.swift`, `NiriLayoutEngine+ColumnConsumption.swift`, `NiriLayoutEngine+ColumnExpulsion.swift`). This serves as an authoritative algorithmic template that can be ported and streamlined directly into `OmniCore`.

### 2.2 Live Window Manager & Layout Invocation (`LiveWindowManager.swift`)
- `LiveWindowManager` currently owns a single instance of `DwindleLayoutEngine`:
  ```swift
  public let engine: DwindleLayoutEngine
  ```
- Geometry calculation and application are performed in `applyLayoutToDisplayWithSolved`:
  1. `engine.solve(workspaceID: workspaceID, tilingArea: area) -> [WindowID: CGRect]`
  2. The **4-Stage Zero-Snap Transition Pipeline**:
     - **Stage 1**: Atomic pre-commit of visual transforms matching current rendered positions via `WindowTransactionContext.setVisualFrame(wid:visual:real:physicalSize:semantics: .absolute)`.
     - **Stage 2**: Physical window repositioning in WindowServer via `applyWindowServerGeometry(wid:targetBounds:)` using `OmniBridge_MoveWindowWithGroup(connection.connectionID, wid, targetBounds.origin)` and physical bounds inspection via `OmniBridge_GetWindowBounds`.
     - **Stage 3**: Registration of spring animation goal in `HyprlandPhysicsEngine` (`physics.animateWindow(wid:from:to:)`) without snapping.
     - **Stage 4**: On spring settle, `handleWindowSettled` commits `txn.setRestingFrame`.
- **Zero AX Mutations Invariant**:
  `LiveWindowManager` uses zero `AXUIElementSetAttributeValue` calls. Window movement is executed exclusively via private SkyLight SPIs and `SLSTransaction`.

### 2.3 Multitouch Support & Gesture Pipeline (`OmniBridge` & `HardwareTouchListener`)
- `Sources/OmniBridge/include/OmniBridge.h` and `OmniBridge.c`:
  - Fully implements dynamic loading of `/System/Library/PrivateFrameworks/MultitouchSupport.framework`.
  - Exposes `OmniBridge_CreateTouchListener`, `OmniBridge_CreateMockTouchListener`, `OmniBridge_StartTouchListener`, `OmniBridge_StopTouchListener`, `OmniBridge_DestroyTouchListener`, and `OmniBridge_InjectTouchFrameForTesting`.
  - Delivers `OmniTouchContact` frames with normalized coordinates $[0.0, 1.0]$ and velocities.
- `Sources/OmniCore/HardwareTouchListener.swift`:
  - Consumes raw contact frames on driver thread via `@convention(c)` trampoline.
  - Filters active contacts (states 3 and 4), applies 3-finger threshold, computes centroid and exponential moving average velocities.
  - Feeds `MultiTouchGestureEngine`.
- `Sources/OmniCore/MultiTouchGestureEngine.swift`:
  - Applies gating hysteresis ($10.0\,\text{pt}$) and directional angle checking.
  - Currently routes vertical swipes to `OverviewLayoutEngine` and horizontal swipes to `WorkspaceSwipeCoordinator` (workspace-to-workspace paging).
  - **Milestone M2 Requirement**: When operating in Niri layout mode, horizontal swipes must be routed to `RibbonSwipeCoordinator` for continuous 1:1 ribbon scrolling!

### 2.4 Existing Test Infrastructure
- `Tests/OmniCoreTests/` contains 58 test files utilizing the modern Swift Testing framework (`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`).
- Existing tests verify zero AX mutations (`RestrictedSPIParityTests`), touch ingestion (`HardwareTouchListenerTests`), compositor batching (`Milestone2EmpiricalChallengerTests`), and physics settling (`AnimationCurveTests`, `DisplayLinkTimebaseTests`).
- The build compiles cleanly in debug (`swift build`) and release (`swift build -c release` in 17.85s) with 0 warnings.

---

## 3. Detailed Architecture for Milestone M2

### 3.1 Feature 6: Niri Data Models (`NiriModels.swift` / `NiriWindowNode.swift`, `NiriColumn.swift`, `NiriRibbon.swift`)

#### Column Width Specification (`ColumnWidth`)
Represents the width specification of a column along the horizontal ribbon:
```swift
public enum ColumnWidth: Sendable, Hashable, Equatable, Codable {
    case proportion(CGFloat)
    case fixed(CGFloat)

    public static let presetOneThird = ColumnWidth.proportion(1.0 / 3.0)
    public static let presetOneHalf = ColumnWidth.proportion(0.5)
    public static let presetTwoThirds = ColumnWidth.proportion(2.0 / 3.0)
    public static let presetFull = ColumnWidth.proportion(1.0)

    public static let defaultPresets: [ColumnWidth] = [
        .presetOneThird,
        .presetOneHalf,
        .presetTwoThirds,
        .presetFull
    ]

    public func resolvedWidth(availableWidth: CGFloat, gaps: CGFloat = 0) -> CGFloat {
        switch self {
        case .proportion(let p):
            let usable = max(0, availableWidth - gaps)
            return max(50.0, (usable * p) - gaps)
        case .fixed(let w):
            return max(50.0, min(w, availableWidth))
        }
    }
}
```

#### Column Display Mode (`ColumnDisplayMode`)
```swift
public enum ColumnDisplayMode: String, Sendable, Hashable, Equatable, Codable {
    case normal  // Vertically tiled stacking of windows
    case tabbed  // Tabbed container: windows share full column frame, active tab on top
}
```

#### Niri Window Node (`NiriWindowNode`)
Describes a window positioned within a Niri column:
```swift
public final class NiriWindowNode: @unchecked Sendable, Identifiable, Hashable, Equatable {
    public let id: WindowID
    public var windowInfo: WindowInfo
    public var weight: CGFloat               // Distribution weight for 2-pass solver (default: 1.0)
    public var minHeight: CGFloat             // Minimum height constraint (default: 100.0)
    public var maxHeight: CGFloat?            // Optional maximum height constraint
    public var isFixed: Bool                  // If true, height is fixed to fixedHeight
    public var fixedHeight: CGFloat?          // Explicit fixed height in points
    public var cachedRect: CGRect             // Solved frame on screen
    public var physicalSize: CGSize           // Physical natural size for downscaling

    public init(
        window: WindowInfo,
        weight: CGFloat = 1.0,
        minHeight: CGFloat = 100.0,
        maxHeight: CGFloat? = nil,
        isFixed: Bool = false,
        fixedHeight: CGFloat? = nil
    ) {
        self.id = window.id
        self.windowInfo = window
        self.weight = max(0.1, weight)
        self.minHeight = max(10.0, minHeight)
        self.maxHeight = maxHeight
        self.isFixed = isFixed
        self.fixedHeight = fixedHeight
        self.cachedRect = window.bounds
        self.physicalSize = window.bounds.size
    }

    public static func == (lhs: NiriWindowNode, rhs: NiriWindowNode) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
```

#### Niri Column (`NiriColumn`)
A vertical column container hosting one or more window nodes:
```swift
public final class NiriColumn: @unchecked Sendable, Identifiable, Hashable, Equatable {
    public let id: UUID
    public var displayMode: ColumnDisplayMode
    public var width: ColumnWidth
    public var presetWidthIndex: Int?         // Index into preset width list if currently snapped
    public var windows: [NiriWindowNode]
    public var activeTileIndex: Int           // Active/focused window index in column
    public var cachedWidth: CGFloat           // Last resolved width in points
    public var cachedOriginX: CGFloat         // Solved horizontal position in ribbon space

    public var activeWindow: NiriWindowNode? {
        guard !windows.isEmpty, windows.indices.contains(activeTileIndex) else { return windows.first }
        return windows[activeTileIndex]
    }

    public var activeWindowID: WindowID? {
        activeWindow?.id
    }

    public var isTabbed: Bool {
        displayMode == .tabbed
    }

    public init(
        id: UUID = UUID(),
        displayMode: ColumnDisplayMode = .normal,
        width: ColumnWidth = .presetOneHalf,
        windows: [NiriWindowNode] = [],
        activeTileIndex: Int = 0
    ) {
        self.id = id
        self.displayMode = displayMode
        self.width = width
        self.windows = windows
        self.activeTileIndex = activeTileIndex
        self.cachedWidth = 0
        self.cachedOriginX = 0
    }

    public func contains(windowID: WindowID) -> Bool {
        windows.contains { $0.id == windowID }
    }

    public func window(for windowID: WindowID) -> NiriWindowNode? {
        windows.first { $0.id == windowID }
    }

    public func insert(window: NiriWindowNode, at index: Int? = nil) {
        if let idx = index, idx >= 0, idx <= windows.count {
            windows.insert(window, at: idx)
            activeTileIndex = idx
        } else {
            windows.append(window)
            activeTileIndex = windows.count - 1
        }
    }

    @discardableResult
    public func remove(windowID: WindowID) -> NiriWindowNode? {
        guard let idx = windows.firstIndex(where: { $0.id == windowID }) else { return nil }
        let removed = windows.remove(at: idx)
        if activeTileIndex >= windows.count {
            activeTileIndex = max(0, windows.count - 1)
        }
        return removed
    }

    public func selectTab(index: Int) -> WindowID? {
        guard windows.indices.contains(index) else { return nil }
        activeTileIndex = index
        return windows[index].id
    }

    public func cycleTab(forward: Bool = true) -> WindowID? {
        guard !windows.isEmpty else { return nil }
        if forward {
            activeTileIndex = (activeTileIndex + 1) % windows.count
        } else {
            activeTileIndex = (activeTileIndex - 1 + windows.count) % windows.count
        }
        return windows[activeTileIndex].id
    }

    public static func == (lhs: NiriColumn, rhs: NiriColumn) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
```

#### Centering Policy & Ribbon State Machine (`NiriRibbon`)
```swift
public enum CenterFocusedColumn: String, Sendable, Hashable, Equatable, Codable {
    case always       // Always centers the active column in the viewport
    case onOverflow   // Centers active column only when total columns exceed viewport width
    case never        // Keeps active column within viewport edges without forced centering
}

public final class NiriRibbon: @unchecked Sendable {
    private let lock = NSLock()

    public let workspaceID: UInt64
    public private(set) var columns: [NiriColumn] = []
    public var activeColumnIndex: Int = 0
    public var viewOffset: Double = 0.0
    public var targetViewOffset: Double = 0.0
    public var centerMode: CenterFocusedColumn = .onOverflow

    public var activeColumn: NiriColumn? {
        lock.lock()
        defer { lock.unlock() }
        guard !columns.isEmpty, columns.indices.contains(activeColumnIndex) else { return columns.first }
        return columns[activeColumnIndex]
    }

    public var focusedWindowID: WindowID? {
        activeColumn?.activeWindowID
    }

    public init(
        workspaceID: UInt64,
        columns: [NiriColumn] = [],
        centerMode: CenterFocusedColumn = .onOverflow
    ) {
        self.workspaceID = workspaceID
        self.columns = columns
        self.centerMode = centerMode
    }

    public func addColumn(_ column: NiriColumn, at index: Int? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let idx = index, idx >= 0, idx <= columns.count {
            columns.insert(column, at: idx)
            activeColumnIndex = idx
        } else {
            columns.append(column)
            activeColumnIndex = columns.count - 1
        }
    }

    @discardableResult
    public func removeColumn(id: UUID) -> NiriColumn? {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = columns.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = columns.remove(at: idx)
        if activeColumnIndex >= columns.count {
            activeColumnIndex = max(0, columns.count - 1)
        }
        return removed
    }

    public func findColumn(containing wid: WindowID) -> (column: NiriColumn, index: Int)? {
        lock.lock()
        defer { lock.unlock() }
        for (i, col) in columns.enumerated() {
            if col.contains(windowID: wid) {
                return (col, i)
            }
        }
        return nil
    }
}
```

---

### 3.2 Feature 7: 2-Pass Vertical Constraint Axis Solver (`NiriAxisSolver.swift`)

The vertical distribution of window heights within a column must adhere to minimum height constraints, fixed sizes, and proportional weights without floating-point drift or degenerate heights.

#### Mathematical Formulation
Given a column with available height $H_{\text{avail}}$, gap $g$, and $N$ windows:
1. Total gaps: $G = g \cdot (N - 1)$ (or $g \cdot (N + 1)$ with outer padding).
2. Usable vertical space: $H_{\text{usable}} = \max(0, H_{\text{avail}} - G)$.
3. Floors: $F_i = \max(1.0, \text{sanitizedMin}(h_{\min, i}))$.
4. **Floor Deficit Check**:
   If $\sum F_i > H_{\text{usable}}$, space is over-constrained. Scale floors proportionally:
   $$h_i = \max\left(1.0, F_i \cdot \frac{H_{\text{usable}}}{\sum F_j}\right)$$
5. **Pass 1: Fixed Allocation (`FixedAllocation`)**:
   - For windows with explicit fixed heights or pinned constraints, allocate $h_{\text{fixed}, i} = \text{clamp}(h_{\text{fixed}}, F_i, M_i)$.
   - Compute remaining space: $H_{\text{remaining}} = \max(0, H_{\text{usable}} - \sum h_{\text{fixed}})$.
6. **Pass 2: Weighted Distribution (`WeightedAllocation`)**:
   - For non-fixed windows with weights $w_i$, candidate threshold is $T_i = \frac{F_i}{w_i}$.
   - Sort candidates descending by $T_i$.
   - Iteratively check whether window's proportional share $S_i = H_{\text{remaining}} \cdot \frac{w_i}{\sum w}$ falls below $F_i$. If yes, pin window to $F_i$, subtract $F_i$ from $H_{\text{remaining}}$, deduct $w_i$ from pending weights, and redistribute remainder among unpinned candidates.
7. **Tabbed Column Solver (`solveTabbed`)**:
   - All windows share the full available height: $h_i = H_{\text{usable}}$ (bounded by constraints).

```swift
public enum NiriAxisSolver {
    public static let minimumRenderableSpan: CGFloat = 1.0

    public struct Input: Sendable, Hashable {
        public let weight: CGFloat
        public let minConstraint: CGFloat
        public let maxConstraint: CGFloat?
        public let isFixed: Bool
        public let fixedValue: CGFloat?

        public init(
            weight: CGFloat = 1.0,
            minConstraint: CGFloat = 100.0,
            maxConstraint: CGFloat? = nil,
            isFixed: Bool = false,
            fixedValue: CGFloat? = nil
        ) {
            self.weight = max(0.01, weight)
            self.minConstraint = max(0.0, minConstraint)
            self.maxConstraint = maxConstraint
            self.isFixed = isFixed
            self.fixedValue = fixedValue
        }
    }

    public struct Output: Sendable, Equatable {
        public let value: CGFloat
        public let wasConstrained: Bool

        public init(value: CGFloat, wasConstrained: Bool) {
            self.value = value
            self.wasConstrained = wasConstrained
        }
    }

    public static func solve(
        windows: [Input],
        availableSpace: CGFloat,
        gapSize: CGFloat,
        isTabbed: Bool = false
    ) -> [Output] {
        guard !windows.isEmpty else { return [] }

        if isTabbed {
            let usable = max(Self.minimumRenderableSpan, availableSpace - gapSize * 2)
            return windows.map { _ in Output(value: usable, wasConstrained: false) }
        }

        let totalGaps = gapSize * CGFloat(windows.count - 1)
        let usableSpace = max(0, availableSpace - totalGaps)
        let epsilon: CGFloat = 0.001

        let floors = windows.map { max(Self.minimumRenderableSpan, $0.minConstraint) }
        let floorSum = floors.reduce(0, +)

        // Over-constrained fallback: proportional downscaling of floors
        if floorSum > usableSpace + epsilon {
            let scale = usableSpace / max(epsilon, floorSum)
            return floors.map { Output(value: max(Self.minimumRenderableSpan, $0 * scale), wasConstrained: true) }
        }

        // Pass 1: Fixed Allocation
        var allocated = [CGFloat?](repeating: nil, count: windows.count)
        var fixedSum: CGFloat = 0.0
        for (i, w) in windows.enumerated() {
            if w.isFixed, let fixed = w.fixedValue {
                let clamped = min(max(fixed, floors[i]), w.maxConstraint ?? fixed)
                allocated[i] = clamped
                fixedSum += clamped
            }
        }

        let remainingSpace = max(0, usableSpace - fixedSum)
        let nonFixedIndices = windows.indices.filter { allocated[$0] == nil }

        // Pass 2: Weighted Distribution
        var totalWeight = nonFixedIndices.reduce(CGFloat(0)) { $0 + windows[$1].weight }
        if totalWeight < epsilon { totalWeight = 1.0 }

        var results = [CGFloat](repeating: 0, count: windows.count)
        for i in windows.indices {
            if let fixed = allocated[i] {
                results[i] = fixed
            }
        }

        // Pinning loop for minimum constraints
        var pinnedSum: CGFloat = 0.0
        var remainingWeight = totalWeight
        var unpinned = nonFixedIndices

        while !unpinned.isEmpty && remainingWeight > epsilon {
            let currentDistributable = max(0, remainingSpace - pinnedSum)
            var newlyPinned = false

            for idx in unpinned {
                let share = currentDistributable * (windows[idx].weight / remainingWeight)
                if share < floors[idx] - epsilon {
                    results[idx] = floors[idx]
                    pinnedSum += floors[idx]
                    remainingWeight -= windows[idx].weight
                    unpinned.removeAll { $0 == idx }
                    newlyPinned = true
                    break
                }
            }

            if !newlyPinned {
                for idx in unpinned {
                    results[idx] = max(floors[idx], currentDistributable * (windows[idx].weight / remainingWeight))
                }
                break
            }
        }

        return windows.enumerated().map { i, w in
            let val = max(Self.minimumRenderableSpan, results[i])
            let constrained = abs(val - floors[i]) <= epsilon || (w.maxConstraint.map { abs(val - $0) <= epsilon } ?? false)
            return Output(value: val, wasConstrained: constrained)
        }
    }
}
```

---

### 3.3 Feature 8: Niri Layout Engine (`NiriLayoutEngine.swift`)

The main layout engine coordinating ribbons across multiple workspaces and displays:

```swift
public final class NiriLayoutEngine: @unchecked Sendable {
    private let lock = NSLock()

    private var ribbons: [UInt64: NiriRibbon] = [:]
    private var displayAreas: [CGDirectDisplayID: CGRect] = [:]
    private var displayActiveWorkspaces: [CGDirectDisplayID: UInt64] = [:]
    private var floatingWindows: Set<WindowID> = []

    public var columnGap: CGFloat = 8.0
    public var windowGap: CGFloat = 8.0
    public var outerGaps: NSEdgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)

    public init() {}

    public func ribbon(for workspaceID: UInt64) -> NiriRibbon {
        lock.lock()
        defer { lock.unlock() }
        if let existing = ribbons[workspaceID] { return existing }
        let newRibbon = NiriRibbon(workspaceID: workspaceID)
        ribbons[workspaceID] = newRibbon
        return newRibbon
    }

    public func setDisplayArea(_ area: CGRect, for displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        displayAreas[displayID] = area
    }

    public func setActiveWorkspace(_ workspaceID: UInt64, for displayID: CGDirectDisplayID) {
        lock.lock()
        defer { lock.unlock() }
        displayActiveWorkspaces[displayID] = workspaceID
    }

    // Solves window bounding rectangles for the ribbon on the given display
    public func solve(workspaceID: UInt64, displayID: CGDirectDisplayID = 0) -> [WindowID: CGRect] {
        lock.lock()
        let r = ribbons[workspaceID] ?? {
            let newR = NiriRibbon(workspaceID: workspaceID)
            ribbons[workspaceID] = newR
            return newR
        }()
        let area = displayAreas[displayID] ?? CGRect(x: 0, y: 32, width: 1920, height: 1048)
        lock.unlock()

        return solveRibbon(ribbon: r, tilingArea: area)
    }

    public func solveRibbon(ribbon: NiriRibbon, tilingArea: CGRect) -> [WindowID: CGRect] {
        var solved: [WindowID: CGRect] = [:]
        guard !ribbon.columns.isEmpty else { return solved }

        let usableWidth = tilingArea.width - outerGaps.left - outerGaps.right
        let usableHeight = tilingArea.height - outerGaps.top - outerGaps.bottom

        // 1. Resolve column widths and compute column origins in ribbon space (relative to Column 0)
        var columnWidths: [CGFloat] = []
        var columnOriginsX: [CGFloat] = []
        var currentX: CGFloat = 0.0

        for col in ribbon.columns {
            let colWidth = col.width.resolvedWidth(availableWidth: usableWidth, gaps: columnGap)
            col.cachedWidth = colWidth
            col.cachedOriginX = currentX
            columnWidths.append(colWidth)
            columnOriginsX.append(currentX)
            currentX += colWidth + columnGap
        }

        let totalRibbonWidth = currentX - columnGap

        // 2. Compute Viewport Offset based on Centering Policy
        let activeIdx = min(max(0, ribbon.activeColumnIndex), ribbon.columns.count - 1)
        let activeColX = columnOriginsX[activeIdx]
        let activeColW = columnWidths[activeIdx]

        var targetOffset: Double = ribbon.viewOffset

        switch ribbon.centerMode {
        case .always:
            // Center the active column in the usable viewport
            let colCenter = activeColX + (activeColW / 2.0)
            targetOffset = Double(colCenter - (usableWidth / 2.0))

        case .onOverflow:
            if totalRibbonWidth > usableWidth {
                let colCenter = activeColX + (activeColW / 2.0)
                targetOffset = Double(colCenter - (usableWidth / 2.0))
            } else {
                targetOffset = 0.0 // All columns fit: start from left
            }

        case .never:
            // Keep active column within visible bounds [targetOffset, targetOffset + usableWidth]
            let leftEdge = Double(activeColX)
            let rightEdge = Double(activeColX + activeColW)
            if leftEdge < targetOffset {
                targetOffset = leftEdge
            } else if rightEdge > targetOffset + Double(usableWidth) {
                targetOffset = rightEdge - Double(usableWidth)
            }
        }

        // Apply clamping: do not scroll past boundaries unless rubber-banding
        let minScroll: Double = 0.0
        let maxScroll: Double = max(0.0, Double(totalRibbonWidth - usableWidth))
        let clampedOffset = max(minScroll, min(maxScroll, targetOffset))
        ribbon.targetViewOffset = clampedOffset
        let effectiveOffset = ribbon.viewOffset // Use current interpolated or interactive offset

        // 3. Solve vertical window placements per column
        for (i, col) in ribbon.columns.enumerated() {
            let screenX = tilingArea.minX + outerGaps.left + columnOriginsX[i] - CGFloat(effectiveOffset)
            let colW = columnWidths[i]

            if col.displayMode == .tabbed {
                // In tabbed mode, all windows in column share the full column rectangle
                let fullColRect = CGRect(x: screenX, y: tilingArea.minY + outerGaps.top, width: colW, height: usableHeight)
                for w in col.windows {
                    w.cachedRect = fullColRect
                    solved[w.id] = fullColRect
                }
            } else {
                // Normal mode: 2-pass vertical constraint solver
                let solverInputs = col.windows.map { w in
                    NiriAxisSolver.Input(
                        weight: w.weight,
                        minConstraint: w.minHeight,
                        maxConstraint: w.maxHeight,
                        isFixed: w.isFixed,
                        fixedValue: w.fixedHeight
                    )
                }
                let solvedHeights = NiriAxisSolver.solve(windows: solverInputs, availableSpace: usableHeight, gapSize: windowGap)

                var currentY = tilingArea.minY + outerGaps.top
                for (j, w) in col.windows.enumerated() {
                    let h = solvedHeights[j].value
                    let rect = CGRect(x: screenX, y: currentY, width: colW, height: h)
                    w.cachedRect = rect
                    solved[w.id] = rect
                    currentY += h + windowGap
                }
            }
        }

        return solved
    }
}
```

---

### 3.4 Feature 9: Dynamic Column Operations (`NiriLayoutEngine+DynamicOperations.swift`)

Dynamic window and column mutations:
1. **`consumeWindow(windowID:direction:)`**:
   - Moves window from its current column into an adjacent neighbor column (left or right).
   - If the source column becomes empty, collapses and removes the column from the ribbon.
   - Preserves tabbed status or expands the target column.
2. **`expelWindow(windowID:direction:)`**:
   - Extracts a window from a multi-window column into a new adjacent column.
   - Inserts the new column immediately to the left or right of the source column.
3. **`toggleColumnTabMode(columnID:)`**:
   - Toggles column between `.normal` and `.tabbed`.
4. **`switchPresetWidth(columnID:)`**:
   - Cycles column width through `ColumnWidth.defaultPresets` (1/3, 1/2, 2/3, 1/1).
5. **`moveColumn(direction:)`**:
   - Swaps adjacent columns along the ribbon.

```swift
extension NiriLayoutEngine {
    @discardableResult
    public func consumeWindow(windowID: WindowID, direction: Direction, workspaceID: UInt64 = 0) -> Bool {
        let r = ribbon(for: workspaceID)
        guard let (sourceCol, sourceIdx) = r.findColumn(containing: windowID) else { return false }
        guard let windowNode = sourceCol.window(for: windowID) else { return false }

        let targetIdx = (direction == .left) ? sourceIdx - 1 : sourceIdx + 1
        guard r.columns.indices.contains(targetIdx) else { return false }
        let targetCol = r.columns[targetIdx]

        // Remove from source
        sourceCol.remove(windowID: windowID)
        if sourceCol.windows.isEmpty {
            r.removeColumn(id: sourceCol.id)
        }

        // Insert into target
        targetCol.insert(window: windowNode)
        r.activeColumnIndex = (direction == .left) ? targetIdx : (sourceCol.windows.isEmpty ? sourceIdx : targetIdx)
        return true
    }

    @discardableResult
    public func expelWindow(windowID: WindowID, direction: Direction, workspaceID: UInt64 = 0) -> Bool {
        let r = ribbon(for: workspaceID)
        guard let (sourceCol, sourceIdx) = r.findColumn(containing: windowID) else { return false }
        guard sourceCol.windows.count > 1 else { return false } // Cannot expel single window
        guard let windowNode = sourceCol.remove(windowID: windowID) else { return false }

        let newCol = NiriColumn(displayMode: .normal, width: sourceCol.width, windows: [windowNode])
        let insertIdx = (direction == .left) ? sourceIdx : sourceIdx + 1
        r.addColumn(newCol, at: insertIdx)
        r.activeColumnIndex = insertIdx
        return true
    }

    @discardableResult
    public func toggleColumnTabMode(columnID: UUID, workspaceID: UInt64 = 0) -> ColumnDisplayMode? {
        let r = ribbon(for: workspaceID)
        guard let col = r.columns.first(where: { $0.id == columnID }) else { return nil }
        col.displayMode = (col.displayMode == .normal) ? .tabbed : .normal
        return col.displayMode
    }

    @discardableResult
    public func cycleColumnWidth(columnID: UUID, workspaceID: UInt64 = 0) -> ColumnWidth? {
        let r = ribbon(for: workspaceID)
        guard let col = r.columns.first(where: { $0.id == columnID }) else { return nil }
        let presets = ColumnWidth.defaultPresets
        let currentIdx = col.presetWidthIndex ?? 1 // default 1/2
        let nextIdx = (currentIdx + 1) % presets.count
        col.presetWidthIndex = nextIdx
        col.width = presets[nextIdx]
        return col.width
    }
}
```

---

### 3.5 Feature 10: 120Hz Continuous Trackpad Gesture Kinematics (`RibbonSwipeCoordinator.swift`)

Continuous trackpad gestures must achieve 1:1 physical tracking, asymptotic rubber-banding, momentum projection, and spring snapping to column boundaries.

#### Kinematics Formulation
- **Asymptotic Rubber-Banding Formula**:
  When $x < x_{\min}$, overscroll $d = x_{\min} - x$.
  $$x_{\text{effective}} = x_{\min} - \frac{d \cdot c}{1 + \frac{d}{b}}$$
  where $c = 0.55$ (elasticity coefficient) and $b = 300.0\,\text{pt}$ (elastic travel limit).
- **Momentum Projection**:
  Upon finger release with instantaneous velocity $v_x$, project final resting position:
  $$x_{\text{projected}} = x_{\text{release}} - v_x \cdot \tau$$
  where $\tau \approx 0.18\,\text{s}$ is the momentum decay constant.
- **Column Boundary Snapping**:
  Given column snap points $S = [s_0, s_1, \dots, s_k]$, find the snap point $s^*$ that minimizes $|s_i - x_{\text{projected}}|$.
- **Spring Settlement**:
  Drive position from $x_{\text{release}}$ to $s^*$ using critically damped spring ODE:
  $$\ddot{x} + 2\zeta\omega_n \dot{x} + \omega_n^2 (x - s^*) = 0$$
  with $\zeta = 1.0$ (critically damped) and $\omega_n = 28.0\,\text{rad/s}$ (settles in $\sim 200\,\text{ms}$ at 120Hz).

```swift
public enum RibbonSwipeState: Sendable, Equatable {
    case idle(offset: Double)
    case tracking(startOffset: Double, currentOffset: Double, velocity: Double)
    case settling(fromOffset: Double, targetOffset: Double, velocity: Double, elapsed: Double)
}

public final class RibbonSwipeCoordinator: @unchecked Sendable {
    private let lock = NSLock()

    public let tilingWidth: Double
    public let snapPointsProvider: @Sendable () -> (minOffset: Double, maxOffset: Double, snapPoints: [Double])

    public private(set) var state: RibbonSwipeState = .idle(offset: 0.0)
    public private(set) var currentOffset: Double = 0.0

    private var initialGestureOffset: Double = 0.0
    private var lastVelocityX: Double = 0.0

    public var isTracking: Bool {
        if case .tracking = state { return true }
        return false
    }

    public var isSettled: Bool {
        if case .idle = state { return true }
        return false
    }

    public init(
        tilingWidth: Double = 1920.0,
        snapPointsProvider: @escaping @Sendable () -> (minOffset: Double, maxOffset: Double, snapPoints: [Double])
    ) {
        self.tilingWidth = max(100.0, tilingWidth)
        self.snapPointsProvider = snapPointsProvider
    }

    public func gestureBegan(initialOffset: Double) {
        lock.lock()
        defer { lock.unlock() }
        self.initialGestureOffset = initialOffset
        self.currentOffset = initialOffset
        self.state = .tracking(startOffset: initialOffset, currentOffset: initialOffset, velocity: 0.0)
    }

    public func gestureChanged(deltaX: Double, velocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        guard case .tracking(let start, _, _) = state else { return }

        let (minOffset, maxOffset, _) = snapPointsProvider()
        // Natural scroll: swiping left (negative deltaX) advances ribbon right (increases offset)
        var rawOffset = currentOffset - deltaX

        // Rubber-band damping outside boundaries
        if rawOffset < minOffset {
            let overscroll = minOffset - rawOffset
            let damped = (overscroll * 0.55) / (1.0 + overscroll / 300.0)
            rawOffset = minOffset - damped
        } else if rawOffset > maxOffset {
            let overscroll = rawOffset - maxOffset
            let damped = (overscroll * 0.55) / (1.0 + overscroll / 300.0)
            rawOffset = maxOffset + damped
        }

        self.currentOffset = rawOffset
        self.lastVelocityX = velocityX
        self.state = .tracking(startOffset: start, currentOffset: rawOffset, velocity: velocityX)
    }

    public func gestureEnded(releaseVelocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        let (minOffset, maxOffset, snapPoints) = snapPointsProvider()
        // Momentum projection: tau = 0.18s
        let projected = currentOffset - (releaseVelocityX * 0.18)

        // Find nearest snap point
        var target = snapPoints.min(by: { abs($0 - projected) < abs($1 - projected) }) ?? currentOffset
        target = max(minOffset, min(maxOffset, target))

        self.state = .settling(fromOffset: currentOffset, targetOffset: target, velocity: releaseVelocityX, elapsed: 0.0)
    }

    public func step(dt: Double) -> (offset: Double, isSettled: Bool) {
        lock.lock()
        defer { lock.unlock() }

        switch state {
        case .idle(let off):
            return (off, true)

        case .tracking(_, let off, _):
            return (off, false)

        case .settling(let from, let target, let v0, let elapsed):
            let newElapsed = elapsed + dt
            let omega: Double = 28.0 // Critically damped spring
            let decay = exp(-omega * newElapsed)
            let displacement = from - target
            // Critically damped solution: x(t) = target + (displacement + (v0 + omega * displacement) * t) * e^(-omega * t)
            let pos = target + (displacement + (v0 + omega * displacement) * newElapsed) * decay
            let vel = ((v0 + omega * displacement) * (1.0 - omega * newElapsed) - omega * displacement) * decay

            if abs(pos - target) < 0.2 && abs(vel) < 1.0 {
                self.currentOffset = target
                self.state = .idle(offset: target)
                return (target, true)
            } else {
                self.currentOffset = pos
                self.state = .settling(fromOffset: from, targetOffset: target, velocity: v0, elapsed: newElapsed)
                return (pos, false)
            }
        }
    }
}
```

---

### 3.6 Feature 11: Multi-Display Ribbon Management & Migration

- Each physical display (`CGDirectDisplayID`) manages its active workspace ribbon independently.
- **Display-Local View Offsets**: Gesture scrolling on Display 1 never perturbs view offsets on Display 2.
- **Cross-Display Migration**:
  Moving a window from Display $A$ (Workspace $W_A$) to Display $B$ (Workspace $W_B$):
  ```swift
  public func migrateWindow(
      wid: WindowID,
      fromDisplay: CGDirectDisplayID,
      toDisplay: CGDirectDisplayID
  )
  ```
  1. Remove window from source display's ribbon.
  2. If source column is empty, collapse and remove the column.
  3. Insert window into target display's ribbon (creating a new column or consuming into active column).
  4. Perform atomic batch layout commit via `SLSTransaction` across both displays without any AX mutations!

---

## 4. LiveWindowManager Integration & Zero-AX Pipeline

### 4.1 Dual Layout Engine Support in `LiveWindowManager`
Currently, `LiveWindowManager` has:
```swift
public let engine: DwindleLayoutEngine
```
To support both Dwindle BSP and Niri Ribbon without breaking existing test contracts:
```swift
public enum LayoutEngineType: String, Sendable, Codable {
    case dwindle
    case ribbon
}

public var activeLayoutEngineType: LayoutEngineType = .dwindle
public let dwindleEngine: DwindleLayoutEngine
public let niriEngine: NiriLayoutEngine
```
In `applyLayoutToDisplayWithSolved`:
```swift
let solved: [WindowID: CGRect] = switch activeLayoutEngineType {
case .dwindle:
    dwindleEngine.solve(workspaceID: workspaceID, tilingArea: area)
case .ribbon:
    niriEngine.solve(workspaceID: workspaceID, displayID: displayID)
}
```
All subsequent stages (Stage 1 visual pre-commit, Stage 2 `OmniBridge_MoveWindowWithGroup`, Stage 3 spring registration, Stage 4 resting settle commit) execute identically, guaranteeing **100% zero AX mutations** for both layout engines!

---

## 5. Multitouch Hardware Ingestion Pipeline & Routing

In `Sources/OmniCore/MultiTouchGestureEngine.swift`:
```swift
public enum ActiveGestureMode: Sendable, Equatable {
    case none
    case verticalOverview
    case horizontalWorkspace
    case horizontalRibbon
}
```
When a horizontal swipe occurs:
- If `activeLayoutEngineType == .ribbon`, gesture is routed to `RibbonSwipeCoordinator`:
  - `ribbonCoordinator.gestureBegan(initialOffset: currentRibbonOffset)`
  - `ribbonCoordinator.gestureChanged(deltaX: dx, velocityX: vx)`
  - `ribbonCoordinator.gestureEnded(releaseVelocityX: vx)`
- The compositor animation loop steps `RibbonSwipeCoordinator` at 120Hz via display link, updating `niriEngine.ribbon(for: ws).viewOffset` and committing visual transforms synchronously via `SLSTransaction`.

---

## 6. Test Harness Strategy & Verification Patterns

The implementation must be validated by dedicated test suites in `Tests/OmniCoreTests/`:

1. **`NiriModelsTests.swift`**:
   - `ColumnWidth` proportion and fixed calculation, preset cycling.
   - `ColumnDisplayMode` tabbed vs normal invariants.
   - `NiriColumn` window insertion, removal, tab cycling.
   - `NiriRibbon` column insertion, removal, centering policy evaluation.
2. **`NiriAxisSolverTests.swift`**:
   - 2-pass constraint solver distributing vertical heights under weights and minimums.
   - Over-constrained floor scaling.
   - Fixed height preservation.
   - Pinned minimum constraint handling.
   - Tabbed mode uniform height sharing.
3. **`NiriLayoutEngineTests.swift`**:
   - Multi-column ribbon placement, column gaps, outer padding.
   - Viewport offset centering policies (`.always`, `.onOverflow`, `.never`).
   - Window consumption into adjacent columns (`consumeWindow`).
   - Window expulsion into new columns (`expelWindow`).
   - Column width preset switching (`switchPresetWidth`).
4. **`RibbonSwipeCoordinatorTests.swift`**:
   - 1:1 physical displacement tracking.
   - Asymptotic rubber-banding beyond ribbon boundaries.
   - Momentum projection and snapping to nearest column snap points.
   - Critically damped spring settlement at 120Hz.
5. **`NiriZeroAXIntegrationTests.swift`**:
   - Verification that `LiveWindowManager` with `niriEngine` executes layout commits with **zero public AX mutations** (`OmniBridge_GetAXMutationCount() == 0`).
   - Atomic `SLSTransaction` batching verification.

---

## 7. Actionable Implementation Plan (Step-by-Step)

| Step | Component / Action | Files Involved | Verification Command |
|---|---|---|---|
| 1 | Create Niri Data Models | `Sources/OmniCore/NiriModels.swift` | `swift build` |
| 2 | Implement 2-Pass Vertical Axis Solver | `Sources/OmniCore/NiriAxisSolver.swift` | `swift test --filter NiriAxisSolverTests` |
| 3 | Implement Niri Ribbon State & Layout Engine | `Sources/OmniCore/NiriRibbon.swift`, `Sources/OmniCore/NiriColumn.swift`, `Sources/OmniCore/NiriLayoutEngine.swift` | `swift test --filter NiriLayoutEngineTests` |
| 4 | Implement Dynamic Operations (Consume, Expel, Width Cycle) | `Sources/OmniCore/NiriLayoutEngine+DynamicOperations.swift` | `swift test --filter NiriDynamicOperationsTests` |
| 5 | Implement 120Hz Trackpad Ribbon Swipe Coordinator | `Sources/OmniCore/RibbonSwipeCoordinator.swift` | `swift test --filter RibbonSwipeCoordinatorTests` |
| 6 | Integrate Niri into `LiveWindowManager` & `MultiTouchGestureEngine` | `Sources/OmniCore/LiveWindowManager.swift`, `Sources/OmniCore/MultiTouchGestureEngine.swift` | `swift test --filter NiriZeroAXIntegrationTests` |
| 7 | Full Strict Concurrency & Acceptance Verification | All targets | `swift build -c release && swift test` |

---
*End of Analysis Report.*
