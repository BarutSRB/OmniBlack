# Handoff Report: Investigation of LiveWindowManager, applyLayout Z-Ordering, SLSTransaction Integration & Tabbed Container Tests

## 1. Observation

### File Organization & Workspace Layout
- `LiveWindowManager.swift` is located at `Sources/OmniCore/LiveWindowManager.swift` (not `Sources/OmniCore/WindowServer/LiveWindowManager.swift`). All 24 core Swift files reside directly under `Sources/OmniCore/`.
- Private SPI declarations reside in `Sources/OmniBridge/include/OmniBridge.h` and dynamic resolution occurs in `Sources/OmniBridge/OmniBridge.c`.
- WindowServer transaction abstractions reside in `Sources/OmniCore/WindowTransaction.swift`.
- Layout tree models and logic reside in `Sources/OmniCore/DwindleNode.swift`, `Sources/OmniCore/DwindleTree.swift`, and `Sources/OmniCore/DwindleLayoutEngine.swift`.
- Existing tests reside in `Tests/OmniCoreTests/`.

### Current Test Suite & Build Verification
- Command executed: `swift test` in `/Users/barut/OmniBlack`.
- Output:
  ```
  ✔ Test run with 267 tests in 21 suites passed after 2.785 seconds.
  ```
- Swift 6 strict concurrency checks (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`) pass with 0 warnings and 0 errors.

### Existing Tab Container Data Model & Tree Implementation
- `DwindleNode.swift` already defines:
  - Line 57: `public var tabbedWindows: [WindowInfo] = []`
  - Line 59: `public var activeTabIndex: Int = 0`
  - Line 62: `public var isTabbed: Bool { tabbedWindows.count > 1 }`
  - Line 67: `public var tabbedWindowIDs: [WindowID] { tabbedWindows.map(\.id) }`
  - Line 232: `public func addTab(window: WindowInfo, makeActive: Bool = true)`
  - Line 252: `public func removeTab(windowID: WindowID) -> Bool`
  - Line 278: `public func cycleTab(forward: Bool = true) -> WindowID?`
  - Line 293: `public func selectTab(at index: Int) -> WindowID?`
  - Line 304: `public func selectTab(windowID: WindowID) -> Bool`
- `DwindleTree.swift` implements the tree-level operations:
  - Line 358: `public func groupIntoTab(windowID: WindowID, targetID: WindowID) -> Bool`
  - Line 400: `public func groupInDirection(windowID: WindowID, direction: Direction) -> Bool`
  - Line 409: `public func ungroup(windowID: WindowID) -> Bool`
  - Line 435: `public func cycleTab(windowID: WindowID? = nil, forward: Bool = true) -> WindowID?`
  - Line 454: `public func selectTab(windowID: WindowID, index: Int) -> WindowID?`
  - Line 468: `public func selectTab(windowID: WindowID, targetWindowID: WindowID) -> Bool`
  - Line 482: `public func moveWindowInDirection(windowID: WindowID, direction: Direction) -> Bool`
  - Lines 857–861 & 924–928: In both single-window and multi-window iterative layout solves, every window in a tabbed leaf receives the identical bounding rectangle:
    ```swift
    if !node.tabbedWindows.isEmpty {
        for tw in node.tabbedWindows {
            output[tw.id] = targetRect
        }
    } else if let wid = node.windowID {
        output[wid] = targetRect
    }
    ```

### SLSTransaction Integration & Window Ordering Constants
- `Sources/OmniBridge/include/OmniBridge.h`:
  - Lines 92–95:
    ```c
    #define kDockBridgeOrderAbove   ((int32_t)1)
    #define kDockBridgeOrderBelow   ((int32_t)-1)
    #define kDockBridgeOrderOut     ((int32_t)0)
    #define kDockBridgeOrderIn      ((int32_t)1)
    ```
  - Line 290: `CGError OmniBridge_TransactionOrderWindow(void *txn, uint32_t wid, int32_t order, uint32_t relWid);`
  - Line 299: `CGError OmniBridge_TransactionSetWindowAlpha(void *txn, uint32_t wid, float alpha);`
  - Line 317: `CGError OmniBridge_TransactionSetWindowLockedBounds(void *txn, uint32_t wid, CGRect bounds);`
- `Sources/OmniCore/Models.swift`:
  - Lines 8–15:
    ```swift
    public enum WindowOrderMode: Int32, Sendable, Hashable, Equatable, Codable, CaseIterable, CustomStringConvertible {
        case above = 1
        case below = -1
        case out = 0
    ```
- `Sources/OmniCore/WindowTransaction.swift`:
  - Lines 49–58:
    ```swift
    public mutating func order(wid: UInt32, mode: WindowOrderMode, relativeTo relWid: UInt32 = 0) {
        guard isValid, let txn = self.rawTxn else {
            recordError(.transactionFailure(operation: "order: transaction invalidated", underlying: nil))
            return
        }
        let status = OmniBridge_TransactionOrderWindow(txn, wid, mode.rawOrder, relWid)
        if status != .success {
            recordError(.transactionFailure(operation: "OmniBridge_TransactionOrderWindow", underlying: status))
        }
    }
    ```
  - Lines 37–47: `setAlpha(wid: UInt32, alpha: Float)` with `max(0.0, min(1.0, alpha))`.
  - Lines 103–123: `setTile(wid: UInt32, targetBounds: CGRect, physicalSize: CGSize? = nil)` sets locked bounds and applies hardware scale downscaling transform if oversized.

### DwindleLayoutEngine `applyLayout` Implementation
- `Sources/OmniCore/DwindleLayoutEngine.swift`:
  - Lines 362–422: `applyLayout(workspaceID:displayID:tilingArea:transaction:physicsEngine:animated:)`
    - Gathers leaves: `let leaves = currentTree.root?.collectLeaves() ?? []`
    - Lines 386–408:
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
      }
      ```

### Gaps & Defects Observed in `LiveWindowManager.swift`
- **Missing Tab Management Methods on `LiveWindowManager`**:
  - `LiveWindowManager` has `handleGroupInDirection(direction:animated:)` (line 874), `handleUngroup(windowID:animated:)` (line 898), `handleCycleTab(forward:animated:)` (line 922), and `handleSelectTab(index:animated:)` (line 944).
  - **Missing**: `handleGroupIntoTab(windowID: WindowID, targetID: WindowID, animated: Bool = true) -> Bool`. `DwindleTree` and `DwindleLayoutEngine` implement `groupIntoTab`, but `LiveWindowManager` does not expose it. This is required for explicit tab grouping (e.g. via IPC socket control or drag-and-drop merging).
  - **Missing**: `handleSelectTab(windowID: WindowID, targetWindowID: WindowID, animated: Bool = true) -> Bool`. `DwindleTree` implements selecting by window ID, but `LiveWindowManager` only accepts an integer index.
- **Bypassed Transaction Z-Ordering in `LiveWindowManager.applyLayoutToDisplay`**:
  - Lines 1109–1130:
    ```swift
    let solved: [WindowID: CGRect]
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
        }) ?? engine.solve(workspaceID: workspaceID, tilingArea: area)
    } else {
        solved = engine.solve(workspaceID: workspaceID, tilingArea: area)
    }
    ```
  - When `animated == true` (default in all lifecycle events) and `physicsEngine != nil`:
    `LiveWindowManager` invokes the 5-parameter overload of `engine.applyLayout` without a transaction.
  - Subsequently, in lines 1148–1155:
    ```swift
    if connection.isActive && !toPosition.isEmpty {
        _ = try? connection.withTransaction(synchronous: false) { [self] txn in
            for (wid, _, targetRect) in toPosition {
                let physSize = self.physicalSize(for: wid) ?? targetRect.size
                txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
            }
        }
    }
    ```
    This transaction ONLY invokes `txn.setTile`. It does NOT invoke `txn.order` or `txn.setAlpha`.
  - Consequence: In animated layout updates (which occur during tab grouping, window creation, swapping, and cycling), inactive tabs are NEVER ordered `.below` and NEVER set to `alpha: 0.0`.
- **Accessibility Repositioning Perturbation**:
  - Lines 1143–1145: `applyPhysicalFrame` is called for every window in `toPosition`, which includes both active and inactive tabs in arbitrary dictionary key order.
  - If `OmniBridge_SetWindowPosition` or `SetWindowSize` on an inactive tab executes after the active tab, WindowServer or AppKit may bring the inactive tab forward unless Z-ordering is explicitly enforced after or within the transaction batch.
- **Off-Screen Window Pruning Hazard with `order(.out)`**:
  - In `LiveWindowManager.discoverWindows`:
    - Line 517: `let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]`
    - Line 672 in `syncWithSystem`:
      ```swift
      for (wid, managed) in previousTracked where newTracked[wid] == nil {
          engine.remove(windowID: wid, workspaceID: managed.workspaceID)
          axDecisionCache.removeValue(forKey: wid)
      }
      ```
    - If inactive tabs are hidden using `mode: .out` (`kDockBridgeOrderOut = 0`), WindowServer marks `kCGWindowIsOnscreen = false`. As a result, `discoverWindows` omits them, and `syncWithSystem` treats them as closed windows, removing them from the tree and destroying the tab container.

### Existing Test Suite Observations
- `Tests/OmniCoreTests/TabContainerTests.swift` contains 7 unit tests covering `DwindleTree`:
  1. `testGroupTwoWindowsIntoTab`
  2. `testGroupInDirection`
  3. `testCycleTabs`
  4. `testSelectTab`
  5. `testUngroupTab`
  6. `testRemoveOneTabPreservesGroup`
  7. `testMoveWindowInDirection`
- `Tests/OmniCoreTests/LiveWindowManagerTests.swift` (600 lines) contains 14 tests, but ZERO tests for tabbed containers:
  - No test for `handleGroupInDirection`.
  - No test for `handleUngroup`.
  - No test for `handleCycleTab`.
  - No test for `handleSelectTab`.
  - No test verifying that grouped windows share frames in `LiveWindowManager`.
  - No test verifying window destruction of an active vs inactive tab in `LiveWindowManager`.
  - No test verifying Z-ordering transactions for tabs.
- `Tests/OmniCoreTests/LiveWindowManagerConcurrencyTests.swift` (348 lines) tests concurrent lifecycle operations, but does not include tab grouping/cycling in its stress phases.

---

## 2. Logic Chain

1. **Step 1 — Window Geometry Sharing Invariant**:
   - `DwindleTree.solveInternal` (lines 857–861 and 924–928) iterates over `node.tabbedWindows` and assigns `output[tw.id] = targetRect` for every window in the container.
   - Therefore, all windows in a tabbed container are computed to occupy the exact same on-screen rectangle.

2. **Step 2 — Visual and Hit-Testing Invariants**:
   - Because all grouped windows share identical bounds, having multiple windows visible at the same spot causes visual corruption and unpredictable hit-testing.
   - Requirement R1 explicitly specifies: "atomically order active tab front (`.above`) and order inactive tabs behind (`.below`) or hide them so they never obstruct."
   - WindowServer supports two mechanisms:
     - `mode: .below` relative to `activeWid` with `alpha: 0.0`.
     - `mode: .out` (order out / unmap from display list).

3. **Step 3 — Rejection of `mode: .out` for Inactive Tabs**:
   - `LiveWindowManager.discoverWindows` queries `CGWindowListCopyWindowInfo([.optionOnScreenOnly, ...])`.
   - Windows ordered `.out` have `kCGWindowIsOnscreen == false`.
   - If `syncWithSystem` runs while inactive tabs are `.out`, they are missing from `liveWindows` and `newTracked`.
   - `syncWithSystem` (line 672) immediately executes `engine.remove(windowID: wid)`, pruning the inactive tab from the layout tree.
   - Therefore, ordering inactive tabs `.below` relative to `activeWid` with `alpha: 0.0` is required. This keeps the window technically "on-screen" for enumeration while rendering it completely invisible and physically behind the active tab, preventing obstruction and hit-test interception.

4. **Step 4 — Defect in `LiveWindowManager.applyLayoutToDisplay`**:
   - In `applyLayoutToDisplay` (lines 1109–1127), the branching logic checks `if let physics = physicsEngine, animated` first.
   - Because `physicsEngine` is typically present and `animated` defaults to `true`, the code executes `engine.applyLayout(physicsEngine: animated: true)` which takes no transaction.
   - The subsequent transaction batch in lines 1148–1155 only calls `txn.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)`.
   - Neither `txn.order` nor `txn.setAlpha` is called in lines 1148–1155.
   - Consequently, when animated layout is applied (during `handleGroupInDirection`, `handleCycleTab`, `handleSelectTab`, etc.), inactive tabs are never hidden or ordered below.

5. **Step 5 — Solution for `LiveWindowManager.applyLayoutToDisplay`**:
   - `DwindleLayoutEngine` already possesses the correct method:
     `applyLayout(workspaceID:displayID:tilingArea:transaction:physicsEngine:animated:)` (overload 2, lines 362–422).
   - In `applyLayoutToDisplay`:
     Whenever `connection.isActive`, the layout application should execute within `connection.withTransaction(synchronous: false)` using overload 2, passing both `transaction: &mutTxn`, `physicsEngine: self.physicsEngine`, and `animated: animated`.
   - In the transaction following physical repositioning (lines 1148–1155), `LiveWindowManager` should also re-enforce tab Z-ordering:
     For each leaf in `engine.tree(for: workspaceID).root?.collectLeaves()`:
     - If `leaf.isTabbed`:
       - Active tab: `txn.setAlpha(wid: activeID, alpha: 1.0)` and `txn.order(wid: activeID, mode: .above, relativeTo: 0)`
       - Inactive tabs: `txn.setAlpha(wid: tw.id, alpha: 0.0)` and `txn.order(wid: tw.id, mode: .below, relativeTo: activeID)`
   - This guarantees that even if AX repositioning or WindowServer events adjust window tiers, the atomic transaction leaves the active tab on top and inactive tabs below and transparent.

6. **Step 6 — API Completeness for `LiveWindowManager`**:
   - `handleGroupIntoTab(windowID: WindowID, targetID: WindowID, animated: Bool = true) -> Bool` must be added to `LiveWindowManager`.
   - `handleSelectTab(windowID: WindowID, targetWindowID: WindowID, animated: Bool = true) -> Bool` should be added to `LiveWindowManager`.

7. **Step 7 — Test Suite Gap & Requirements**:
   - New tests must be added to verify `LiveWindowManager` tab operations with mock/connection ID 0, verifying:
     - Directional grouping and explicit grouping via `LiveWindowManager`.
     - Cycling and selecting tabs updates `focusedWindowID`, active tab in tree, and fires `onFocusChanged`.
     - Window destruction of active vs inactive tabs in `LiveWindowManager`.
     - Layout frame equivalence across grouped tabs.
     - Atomic transaction batching verifying `.above`, `.below`, and `alpha` assignments.

---

## 3. Caveats

1. **Hardware / DisplayLink Availability**:
   - In automated test environments (CI or command line without a logged-in GUI session), WindowServer connection is often simulated or initialized with `connectionID: 0` to prevent modifying the host user's desktop. Tests verifying transactions should continue to support `connectionID: 0` and live connections conditionally.
2. **Accessibility IPC Delays**:
   - AXUIElement messaging has a configured 50ms timeout (`AXUIElementSetMessagingTimeout(axElem, 0.05)`). Inactive tabs must be repositioned without blocking on unresponsive apps.
3. **Multi-Display Cross-Space Grouping**:
   - Grouping across different displays or different workspace spaces is not supported; both windows must reside on the same workspace and display prior to grouping. `groupIntoTab` safely checks that both nodes belong to the same tree root.
4. **Scope Limitation**:
   - As an explorer, this investigation is strictly read-only. No source code modifications were made during this investigation.

---

## 4. Conclusion & Recommendations

### Summary Assessment
1. **Core Data Structure & Tree**:
   - `DwindleNode` and `DwindleTree` already have complete, robust implementations for tabbed containers (`tabbedWindows`, `activeTabIndex`, `isTabbed`, `groupIntoTab`, `groupInDirection`, `ungroup`, `cycleTab`, `selectTab`, `moveWindowInDirection`).
   - Solved layout correctly outputs identical rectangular coordinates for all windows within a tab group.

2. **WindowServer Z-Ordering & Transaction Defect**:
   - In `DwindleLayoutEngine.swift`, overload 2 of `applyLayout` correctly implements atomic `.above` (alpha 1.0) and `.below` (alpha 0.0) batching via `WindowTransactionContext`.
   - In `LiveWindowManager.swift`, `applyLayoutToDisplay` incorrectly branches away from overload 2 whenever `animated == true`, calling the non-transaction overload and leaving inactive tabs unhidden in the transaction commit.
   - Recommended Fix: Update `applyLayoutToDisplay` to always invoke `engine.applyLayout(..., transaction: &mutTxn, physicsEngine: self.physicsEngine, animated: animated)` when `connection.isActive`, and ensure lines 1148–1155 re-enforce the `.above` / `.below` / alpha values for tabbed container leaves.

3. **LiveWindowManager API Completion**:
   - Implement `handleGroupIntoTab(windowID:targetID:animated:)` in `LiveWindowManager` to match `tree.groupIntoTab`.
   - Implement `handleSelectTab(windowID:targetWindowID:animated:)` in `LiveWindowManager` to match `tree.selectTab`.

4. **Test Suite Expansion**:
   - Expand `Tests/OmniCoreTests/LiveWindowManagerTests.swift` with dedicated unit tests verifying tabbed container workflows in `LiveWindowManager`:
     - Grouping via `handleGroupInDirection` and `handleGroupIntoTab`.
     - Tab cycling forward and backward with `handleCycleTab`.
     - Direct tab selection via `handleSelectTab`.
     - Ungrouping via `handleUngroup`.
     - Active and inactive tab window destruction.
     - Frame equality validation.

---

## 5. Verification Method

### Test Execution Command
```bash
swift test
```
Current baseline: 267 tests in 21 suites passing. Any subsequent implementation must maintain 267+ passing tests and zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

### Files to Inspect for Verification
1. `Sources/OmniCore/LiveWindowManager.swift`:
   - Inspect `handleGroupIntoTab`, `handleGroupInDirection`, `handleUngroup`, `handleCycleTab`, and `handleSelectTab`.
   - Inspect `applyLayoutToDisplay` around lines 1100–1160 to verify `SLSTransaction` integration with active `.above` and inactive `.below` ordering.
2. `Sources/OmniCore/DwindleLayoutEngine.swift`:
   - Inspect lines 362–422 to verify `leaf.isTabbed` handling in `applyLayout`.
3. `Tests/OmniCoreTests/LiveWindowManagerTests.swift`:
   - Inspect added tests for tab grouping, cycling, selection, ungrouping, and destruction.
4. `Tests/OmniCoreTests/TabContainerTests.swift`:
   - Inspect tree-level tab tests.

### Invalidation Conditions
- Any test failure in `swift test`.
- Any Swift 6 concurrency warnings or errors.
- Inactive tabs remaining visible or intercepting mouse events over the active tab.
- Inactive tabs being pruned by `syncWithSystem` when using `CGWindowListCopyWindowInfo([.optionOnScreenOnly])`.
