# Handoff Report — DwindleLayoutEngine Geometry, Tab Bounding Rect Sharing & Edge Cases

- **Agent**: `teamwork_preview_explorer_m1_gen4_2`
- **Role**: Codebase Explorer (Dwindle Layout Engine & Geometry)
- **Target Milestone**: Milestone M1 (Tabbed / Grouped Containers in Dwindle BSP & Live Window Manager — R1)
- **Date**: 2026-09-19T01:24:00Z

---

## 1. Observation

### 1.1 Codebase File Locations
While `PROJECT.md` refers to `Sources/OmniCore/Layout/DwindleLayoutEngine.swift`, the directory structure in `Sources/OmniCore/` is flat:
- `Sources/OmniCore/DwindleLayoutEngine.swift` (549 lines)
- `Sources/OmniCore/DwindleTree.swift` (997 lines)
- `Sources/OmniCore/DwindleNode.swift` (412 lines)
- `Sources/OmniCore/LiveWindowManager.swift` (1359 lines)
- `Sources/OmniCore/WindowTransaction.swift` (252 lines)
- `Sources/OmniCore/Models.swift` (402 lines)
- `Tests/OmniCoreTests/TabContainerTests.swift` (187 lines)

### 1.2 Layout Geometry Solving in `DwindleLayoutEngine` & `DwindleTree`
In `Sources/OmniCore/DwindleLayoutEngine.swift:313-319`:
```swift
    /// Solves the layout for the specified workspace and tiling area bounds.
    public func solve(
        workspaceID: UInt64 = 0,
        tilingArea: CGRect
    ) -> [WindowID: CGRect] {
        let t = tree(for: workspaceID)
        return t.solve(in: tilingArea)
    }
```
In `Sources/OmniCore/DwindleTree.swift:809-865`:
- `solve(in:)` records `self.lastTilingArea = tilingArea` and delegates to `solveInternal(in:)`.
- **Single-window mode** (`DwindleTree.swift:824-842`):
  If `leaves.count == 1`:
  - If `leaf.isFullscreen`: `singleRect = tilingArea`.
  - Else switches on `settings.singleWindowMode`:
    - `.fullscreen`: `singleRect = tilingArea`.
    - `.tiled`: `singleRect = insetRect(tilingArea, by: settings.outerGaps)`.
    - `.fit`: insets by `outerGaps` and computes a square with `side = min(inset.width, inset.height)` centered in `inset`.
  - If `leaf.isPseudo` with valid `naturalBounds`, clamps dimensions to natural bounds and centers.
  - Generates output:
    ```swift
    leaf.rect = singleRect
    var singleOut: [WindowID: CGRect] = [:]
    if !leaf.tabbedWindows.isEmpty {
        for tw in leaf.tabbedWindows {
            singleOut[tw.id] = singleRect
        }
    } else if let wid = leaf.windowID {
        singleOut[wid] = singleRect
    }
    return singleOut
    ```
- **Multi-window iterative solver** (`DwindleTree.swift:846-964`):
  - Insets the display bounding box once by `settings.outerGaps`:
    `let usableArea = insetRect(tilingArea, by: settings.outerGaps)`
  - Iterates through the tree using DFS stack `stack = [SolveItem(node: rootNode, rect: usableArea)]`.
  - For containers (`node.isContainer`):
    - `fraction = node.fraction` (derived from `splitRatio`, clamped to `[0.05, 0.95]`, default `0.5` for ratio `1.0`).
    - `gap = settings.innerGap`.
    - For `.horizontal`: splits width `totalUsableWidth = max(0, availableRect.width - gap)`. Clamps `firstWidth` with `minW = min(settings.minWindowSize.width, max(0, totalUsableWidth / 2.0))`. Generates `r1` (left) and `r2` (right with `gap` offset).
    - For `.vertical`: splits height `totalUsableHeight = max(0, availableRect.height - gap)`. Clamps `firstHeight` with `minH`. Generates `r1` (top) and `r2` (bottom with `gap` offset).
  - For leaves (`node.isLeaf`):
    - Sets `node.rect = targetRect` (clamped to at least 1x1 pt, centered if `isPseudo`).
    - Maps all window IDs to `targetRect`:
      ```swift
      if !node.tabbedWindows.isEmpty {
          for tw in node.tabbedWindows {
              output[tw.id] = targetRect
          }
      } else if let wid = node.windowID {
          output[wid] = targetRect
      }
      ```
  - Fullscreen override (`DwindleTree.swift:853-862`):
    If any leaf in `leaves` has `isFullscreen == true`, its rect and output entries are overridden to `tilingArea`, while preserving background windows' solved frames in `output`.

### 1.3 Bounding Rect Sharing for Tabbed Windows
In `Sources/OmniCore/DwindleNode.swift:56-69`:
```swift
    /// List of windows grouped into this tabbed container node.
    public var tabbedWindows: [WindowInfo] = []
    /// Index of the currently active tab window.
    public var activeTabIndex: Int = 0

    /// Whether this leaf node represents a tabbed group containing multiple windows.
    public var isTabbed: Bool {
        tabbedWindows.count > 1
    }
```
In `Sources/OmniCore/DwindleLayoutEngine.swift:386-408`:
```swift
        for leaf in leaves {
            if leaf.isTabbed {
                let activeID = leaf.windowID
                for tw in leaf.tabbedWindows {
                    let targetRect = solved[tw.id] ?? leaf.rect
                    let physSize = physSizes[tw.id] ?? tw.bounds.size
                    if tw.id == activeID {
                        if animated, let physics = physicsEngine {
                            let current = previousFrames[tw.id] ?? targetRect
                            physics.animateWindow(wid: tw.id, from: current, to: targetRect)
                        } else {
                            transaction.setTile(wid: tw.id, targetBounds: targetRect, physicalSize: physSize)
                        }
                        transaction.setAlpha(wid: tw.id, alpha: 1.0)
                        transaction.order(wid: tw.id, mode: .above, relativeTo: 0)
                    } else {
                        transaction.setTile(wid: tw.id, targetBounds: targetRect, physicalSize: physSize)
                        transaction.setAlpha(wid: tw.id, alpha: 0.0)
                        if let activeWid = activeID {
                            transaction.order(wid: tw.id, mode: .below, relativeTo: activeWid)
                        }
                    }
                }
            } else if let wid = leaf.windowID, let targetRect = solved[wid] { ... }
```
- Every window `tw` in `leaf.tabbedWindows` receives the exact same `targetRect`.
- Active tab (`tw.id == activeID`) is ordered `.above` (raised to top) with `alpha: 1.0`.
- Inactive tabs are ordered `.below` the active window with `alpha: 0.0` (hidden from screen display and hit-testing).

### 1.4 Layout Output Structures
Currently:
- `solve(...) -> [WindowID: CGRect]` returns a dictionary mapping `WindowID` to its solved `CGRect`.
- All windows in a tabbed group receive identical `CGRect` entries in `[WindowID: CGRect]`.
- Differentiating active from inactive tabs is performed downstream by querying `leaf.isTabbed`, `leaf.activeTabIndex`, `leaf.windowID`, or `tree.tabbedWindows(for:)`.
- No dedicated `WindowLayoutItem` struct currently exists in `OmniCore`.

### 1.5 Edge Case Observations
1. **`DwindleNode.removeTab` Active Index Shift Bug** (`DwindleNode.swift:252-274`):
   ```swift
   public func removeTab(windowID: WindowID) -> Bool {
       guard let index = tabbedWindows.firstIndex(where: { $0.id == windowID }) else { ... }
       tabbedWindows.remove(at: index)
       if tabbedWindows.isEmpty {
           _primaryWindowID = nil
           _primaryWindowInfo = nil
           activeTabIndex = 0
       } else {
           if activeTabIndex >= tabbedWindows.count {
               activeTabIndex = max(0, tabbedWindows.count - 1)
           }
           _primaryWindowID = tabbedWindows[activeTabIndex].id
           _primaryWindowInfo = tabbedWindows[activeTabIndex]
       }
       return true
   }
   ```
   If `index < activeTabIndex`, the array shifts left, but `activeTabIndex` is NOT decremented. For example, in `[W0, W1, W2]` with active index 1 (`W1`), removing `W0` leaves `[W1, W2]`. Since `1 < 2`, `activeTabIndex` remains 1, pointing to `W2`! Removing an inactive prior tab unexpectedly jumps the active tab to the subsequent window.

2. **`DwindleTree.focusedWindowID` Does Not Update Active Tab** (`DwindleTree.swift:117` & `LiveWindowManager.swift:771-786`):
   `focusedWindowID: WindowID?` is a plain property without `didSet`. When an inactive tab receives focus (via Dock, Cmd+Tab, or external activation), `focusedWindowID` is set to that window, but `node.activeTabIndex` remains unchanged. When `applyLayout` runs, `leaf.windowID` still returns the previous active tab, so the newly focused window remains suppressed at `alpha = 0.0` under the old tab.

3. **`LiveWindowManager.applyLayoutToDisplay` Bypasses Transaction When Animated** (`LiveWindowManager.swift:1084-1105`):
   ```swift
   if let physics = physicsEngine, animated {
       solved = engine.applyLayout(
           workspaceID: workspaceID,
           displayID: displayID,
           tilingArea: area,
           physicsEngine: physics,
           animated: true
       )
   } else if connection.isActive {
       solved = (try? connection.withTransaction(synchronous: false) { [self] mutTxn in
           self.engine.applyLayout(
               workspaceID: workspaceID,
               displayID: displayID,
               tilingArea: area,
               transaction: &mutTxn,
               physicsEngine: self.physicsEngine,
               animated: false
           )
       }) ...
   }
   ```
   When `animated == true`, it invokes the transaction-less overload of `applyLayout`, which enqueues physics oscillators but does NOT execute the atomic WindowServer transaction setting `alpha: 0.0` or `.below` ordering for inactive tabs!

4. **`findNeighbor` Identity Comparison** (`DwindleTree.swift:595`):
   ```swift
   for leaf in allLeaves where leaf.windowID != windowID
   ```
   If `windowID` is an inactive tab in `current`, `leaf.windowID` (active tab) != `windowID`, so `current` evaluates itself as a candidate neighbor. Checking `where leaf !== current` is strictly correct.

5. **`swap` Operates on Active Tab Only** (`DwindleTree.swift:558-567`):
   `swap(windowA:windowB:)` assigns `nodeA.windowInfo = nodeB.windowInfo`. Because `DwindleNode.windowInfo` setter only mutates `tabbedWindows[activeTabIndex]`, swapping a tabbed node swaps only the currently active tab window and leaves the remaining tabs in the container.

---

## 2. Logic Chain

1. **Geometry Solving Correctness**:
   - `DwindleLayoutEngine.solve(workspaceID:tilingArea:)` passes `tilingArea` to `DwindleTree.solve(in:)` (Observation 1.2).
   - In `DwindleTree`, outer gaps are inset once at the display perimeter (`usableArea = insetRect(tilingArea, by: settings.outerGaps)`).
   - Internal splits recursively subdivide width or height subtracting `settings.innerGap` and applying `node.fraction` clamped between 0.05 and 0.95.
   - Each leaf gets a non-overlapping rectangular tile. Therefore, spatial geometry partitioning is structurally sound.

2. **Bounding Rect Sharing for Tabbed Windows**:
   - In `DwindleNode`, a tabbed group is stored in a single leaf node (`tabbedWindows: [WindowInfo]`) with a single `rect: CGRect` (Observation 1.3).
   - In `DwindleTree.solveIterative` (lines 901-907), the solver iterates over `node.tabbedWindows`, assigning `output[tw.id] = targetRect` for every window in the container.
   - Therefore, all tabbed windows strictly share the exact same solved bounding rectangle.
   - Verified by test in `Tests/OmniCoreTests/TabContainerTests.swift:30-34`: `#expect(solved[101] == solved[102])`.

3. **Z-Ordering & Occlusion Prevention**:
   - In `DwindleLayoutEngine.applyLayout(..., transaction: inout WindowTransactionContext, ...)` (Observation 1.3):
     - Active tab receives `setTile`, `setAlpha(1.0)`, and `order(.above, relativeTo: 0)`.
     - Inactive tabs receive `setTile`, `setAlpha(0.0)`, and `order(.below, relativeTo: activeWid)`.
   - By locking the inactive tabs' bounds to the same geometry, their backing buffers are already sized to the tile. By ordering them `.below` with `alpha: 0.0`, they are invisible and do not intercept mouse events or obstruct the active tab.
   - This enables zero-latency tab switching without frame stutter or visual snapping.

4. **Root Cause of Edge Case 1 (`removeTab` active index jump)**:
   - When tab at `index` is removed from `tabbedWindows`, all elements with indices `> index` shift left by 1.
   - If `index < activeTabIndex`, the previously active tab now resides at `activeTabIndex - 1`.
   - Because `DwindleNode.removeTab` only checks `if activeTabIndex >= tabbedWindows.count`, `activeTabIndex` is unchanged, erroneously activating whatever window shifted into `activeTabIndex`.
   - Fix: decrement `activeTabIndex` if `index < activeTabIndex`.

5. **Root Cause of Edge Case 2 (Inactive tab receiving focus remaining hidden)**:
   - When `focusedWindowID` is updated on `DwindleTree`, the leaf node's `activeTabIndex` is not synchronized.
   - During layout commit, `leaf.windowID` returns `tabbedWindows[activeTabIndex].id`, which remains the old active tab.
   - As a result, the newly focused window is kept at `alpha: 0.0` and ordered below.
   - Fix: auto-select the tab in `DwindleTree.focusedWindowID.didSet` or `LiveWindowManager.handleWindowFocused`.

6. **Root Cause of Edge Case 3 (Animated layout bypassing atomic transaction)**:
   - `LiveWindowManager.applyLayoutToDisplay` branches on `if let physics = physicsEngine, animated` and calls the 5-parameter overload without `WindowTransactionContext`.
   - In that overload, no WindowServer transaction is opened, so `setAlpha` and `order` are never committed to WindowServer.
   - Fix: always open `conn.withTransaction` and call the 6-parameter `applyLayout` passing both `transaction: &txn`, `physicsEngine: physicsEngine`, and `animated: animated`.

---

## 3. Caveats

- **Nested Tabs**: The current data model does NOT support nested tab containers (tabs inside tabs) because `tabbedWindows` is `[WindowInfo]` rather than `[DwindleNode]`. This is consistent with Hyprland and standard tiling window manager semantics and is intentional.
- **Hardware Scale Transforms with Oversized Windows**: If a tabbed window has minimum size limits (`kAXMinimumWindowSize` or AppKit constraints) and cannot shrink to the tile, `setTile` applies an affine hardware scale transform via `SLSTransactionSetWindowTransform`. Both active and inactive windows in the tab group receive `setTile` with their respective `physicalSize`.
- **System Integrity / Real System APIs**: Investigation was conducted on the real source files in `/Users/barut/OmniBlack`. No stubs or simulated data models were found in `DwindleLayoutEngine.swift`, `DwindleTree.swift`, or `DwindleNode.swift`.

---

## 4. Conclusion

1. **Geometry Solving**: `DwindleLayoutEngine` and `DwindleTree` correctly solve binary space partitioned bounding rectangles with outer gaps and inner gaps, supporting single-window modes (`fullscreen`, `tiled`, `fit`), aspect-ratio-based smart splitting, and pseudo-tiling.
2. **Bounding Rect Sharing**: Tabbed containers are represented as a single leaf `DwindleNode` with `tabbedWindows: [WindowInfo]`. `solve()` maps every window in `tabbedWindows` to the exact same `CGRect`.
3. **Z-Ordering & Alpha**: `DwindleLayoutEngine.applyLayout` with `WindowTransactionContext` atomically orders the active tab `.above` with alpha 1.0 and inactive tabs `.below` the active window with alpha 0.0.
4. **Actionable Recommendations for Implementation / Bug Fixes**:
   - **Fix 1**: In `DwindleNode.swift:266`, add index adjustment when removing tabs:
     ```swift
     if index < activeTabIndex {
         activeTabIndex = max(0, activeTabIndex - 1)
     } else if activeTabIndex >= tabbedWindows.count {
         activeTabIndex = max(0, tabbedWindows.count - 1)
     }
     ```
   - **Fix 2**: In `DwindleTree.swift:117`, add `didSet` on `focusedWindowID`:
     ```swift
     public var focusedWindowID: WindowID? {
         didSet {
             if let wid = focusedWindowID, let node = root?.findNode(for: wid), node.isTabbed {
                 node.selectTab(windowID: wid)
             }
         }
     }
     ```
   - **Fix 3**: In `LiveWindowManager.swift:1084-1105`, ensure `applyLayoutToDisplay` always passes `transaction: &txn` even when `animated == true`, so tab visibility and Z-ordering are never skipped during animated layout transitions.
   - **Fix 4**: In `DwindleTree.swift:595`, change `leaf.windowID != windowID` to `leaf !== current` in `findNeighbor`.
   - **Fix 5 (Model Enhancement)**: Add `WindowLayoutItem` to provide rich layout descriptions (active/inactive status, tab index, total tabs, target alpha) for UI inspectors and test assertions.

---

## 5. Verification Method

### 5.1 Verification Commands
Run unit and integration test suites:
```bash
swift test --filter TabContainerTests
swift test --filter DwindleTests
swift test --filter LiveWindowManagerTests
swift test
```

### 5.2 Files to Inspect
- `Sources/OmniCore/DwindleLayoutEngine.swift`: lines 313-422
- `Sources/OmniCore/DwindleTree.swift`: lines 327-432, 809-964
- `Sources/OmniCore/DwindleNode.swift`: lines 56-69, 230-312
- `Sources/OmniCore/LiveWindowManager.swift`: lines 1070-1135
- `Tests/OmniCoreTests/TabContainerTests.swift`: lines 1-187

### 5.3 Invalidation Conditions
- Any test where two windows in the same tab group receive differing bounding rectangles from `solve()`.
- Any state where an inactive tab window in a tab group has `alpha > 0.0` or is ordered above the active tab in WindowServer.
- Any regression where removing an inactive prior tab shifts the active window unexpectedly.
- Any compiler warning under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
