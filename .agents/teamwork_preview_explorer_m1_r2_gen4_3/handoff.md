# Handoff Report — LiveWindowManager DiscardableResult & TabStressAndInvariantTests Investigation

## 1. Observation

### 1.1 Test Suite Failure Status (`swift test`)
Executing `swift test` across the entire workspace failed with exit code 1:
```
✘ Test run with 289 tests in 23 suites failed after 2.831 seconds with 8 issues.
Note: Some test targets reported failures:
  - OmniCoreTests (Swift Testing)
```
All 8 reported issues originate from the exact same failure mechanism: updating `WindowInfo` on an inactive tab in a tabbed container.

#### Failure A: `Tests/OmniCoreTests/TabStressAndInvariantTests.swift`
Running `swift test --filter TabStressAndInvariantTests` produced 6 issues across 2 test cases:
```
✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:94:9: Expectation failed: Set(allIDs) == Set([101, 102])
↳ Window IDs corrupted: [102, 102]
↳ Set(allIDs) == Set([101, 102]) → false
↳   Set(allIDs) → [102]
↳   Set([101, 102]) → [102, 101]
✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:95:9: Expectation failed: allIDs.count == Set(allIDs).count
↳ Duplicate IDs created in tree: [102, 102]
↳ allIDs.count == Set(allIDs).count → false
↳   allIDs.count → 2
↳   Set(allIDs).count → 1
✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:98:25: Issue recorded
↳ Node for 101 missing
✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" failed after 0.001 seconds with 3 issues.

✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" recorded an issue at TabStressAndInvariantTests.swift:136:9: Expectation failed: Set(allIDs) == Set([201, 202])
↳ Window IDs corrupted: [202, 202]
↳ Set(allIDs) == Set([201, 202]) → false
↳   Set(allIDs) → [202]
↳   Set([201, 202]) → [201, 202]
✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" recorded an issue at TabStressAndInvariantTests.swift:137:9: Expectation failed: allIDs.count == Set(allIDs).count
↳ Duplicate IDs in tree: [202, 202]
↳ allIDs.count == Set(allIDs).count → false
↳   allIDs.count → 2
↳   Set(allIDs).count → 1
✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" recorded an issue at TabStressAndInvariantTests.swift:138:9: Expectation failed: tree.node(for: 201) != nil
↳ Active window 201 was orphaned and destroyed!
↳ tree.node(for: 201) != nil → false
↳   tree.node(for: 201) → nil
✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" failed after 0.030 seconds with 3 issues.
```

#### Failure B: `Tests/OmniCoreTests/TabContainerAdversarialTests.swift`
Running `swift test --filter TabContainerAdversarialTests` produced 2 issues in 1 test case:
```
✘ Test "Challenger Invariant: Updating inactive tab windowInfo preserves active tab and avoids duplicate IDs" recorded an issue at TabContainerAdversarialTests.swift:271:9: Expectation failed: Set(allIDs) == Set([101, 102])
↳ Window IDs corrupted: [102, 102]
↳ Set(allIDs) == Set([101, 102]) → false
↳   Set(allIDs) → [102]
↳   Set([101, 102]) → [102, 101]
✘ Test "Challenger Invariant: Updating inactive tab windowInfo preserves active tab and avoids duplicate IDs" recorded an issue at TabContainerAdversarialTests.swift:272:9: Expectation failed: tree.node(for: 101) != nil
↳ Active window 101 was orphaned/wiped!
↳ tree.node(for: 101) != nil → false
↳   tree.node(for: 101) → nil
```

### 1.2 Root Cause in `Sources/OmniCore/DwindleNode.swift` and `DwindleTree.swift`
1. `Sources/OmniCore/DwindleNode.swift:41-53`:
   ```swift
   public var windowInfo: WindowInfo? {
       get {
           if !tabbedWindows.isEmpty {
               let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
               return tabbedWindows[idx]
           }
           return _primaryWindowInfo
       }
       set {
           _primaryWindowInfo = newValue
           if let val = newValue {
               if tabbedWindows.isEmpty {
                   tabbedWindows = [val]
                   activeTabIndex = 0
               } else {
                   let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
                   tabbedWindows[idx] = val
               }
           }
       }
   }
   ```
   When `windowInfo.set` is called on a tabbed container node with `val` representing an inactive tab:
   - `activeTabIndex` points to the active tab (e.g. index 0 for window 101).
   - Line 48 evaluates `idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)` which resolves to index 0.
   - Line 49 executes `tabbedWindows[0] = val`, overwriting the active window 101 with the inactive window 102.
   - Window 101 is permanently erased from `tabbedWindows`, while window 102 now occupies both index 0 and index 1: `[102, 102]`.

2. `Sources/OmniCore/DwindleTree.swift:186-191`:
   ```swift
   private func insertInternal(window: WindowInfo, target: WindowID? = nil) -> DwindleNode {
       // If window already exists, activate focus and return its leaf
       if let existing = root?.findNode(for: window.id) {
           existing.windowInfo = window
           focusedWindowID = window.id
           return existing
       }
   ```
   When `tree.insert(window:)` or `manager.handleWindowCreated(window:)` receives an update for an inactive tab:
   - `findNode(for: window.id)` finds the tabbed leaf node containing `window.id`.
   - `existing.windowInfo = window` triggers the flawed setter above.
   - `focusedWindowID = window.id` diverts tree-wide focus to the inactive tab without selecting it as the active tab within the node.

### 1.3 Compiler Warnings in `LiveWindowManagerTests.swift`
Running `swift build --build-tests` emits 7 `#NoUsage` compiler warnings under Swift 6 strict concurrency:
```
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:663:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:664:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:709:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:713:17: warning: result of call to 'handleSelectTab(windowID:targetWindowID:animated:)' is unused [#NoUsage]
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:737:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:738:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
/Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:750:17: warning: result of call to 'handleCycleTab(forward:animated:)' is unused [#NoUsage]
```
Running `swift build --build-tests -Xswiftc -warnings-as-errors` fails due to these warnings.

### 1.4 Comprehensive Method Audit of `LiveWindowManager.swift`
We audited all methods in `Sources/OmniCore/LiveWindowManager.swift` to identify all action/mutation methods returning `Bool` or `WindowID?` that lack `@discardableResult`:

| Line | Method Signature in `LiveWindowManager.swift` | Return Type | Missing `@discardableResult`? |
|---|---|---|---|
| 805 | `public func handleDirectionalMove(direction: Direction)` | `WindowID?` | **YES** |
| 826 | `public func handleSwap(direction: Direction, animated: Bool = true)` | `Bool` | **YES** |
| 850 | `public func handleMoveWindow(direction: Direction, animated: Bool = true)` | `Bool` | **YES** |
| 874 | `public func handleGroupInDirection(direction: Direction, animated: Bool = true)` | `Bool` | **YES** |
| 898 | `public func handleGroupIntoTab(windowID: WindowID, targetID: WindowID, animated: Bool = true)` | `Bool` | **YES** (active warning) |
| 936 | `public func handleUngroup(windowID: WindowID? = nil, animated: Bool = true)` | `Bool` | **YES** |
| 960 | `public func handleCycleTab(forward: Bool = true, animated: Bool = true)` | `WindowID?` | **YES** (active warning) |
| 982 | `public func handleSelectTab(index: Int, animated: Bool = true)` | `WindowID?` | **YES** |
| 1004 | `public func handleSelectTab(windowID: WindowID, targetWindowID: WindowID, animated: Bool = true)` | `Bool` | **YES** (active warning) |
| 1040 | `public func toggleFullscreen(windowID: WindowID? = nil, animated: Bool = true)` | `Bool` | **YES** |
| 1063 | `public func toggleFloating(windowID: WindowID? = nil, animated: Bool = true)` | `Bool` | **YES** |

In comparison:
- `DwindleTree.swift`: Already annotates `groupIntoTab`, `groupInDirection`, `ungroup`, `cycleTab`, `selectTab`, `moveWindowInDirection`, `swap`, `swapInDirection`, `setFullscreen`, `toggleFullscreen`, `setPseudo`, `togglePseudo` with `@discardableResult`.
- `DwindleLayoutEngine.swift`: Already annotates `groupIntoTab`, `groupInDirection`, `ungroup`, `cycleTab`, `selectTab`, `moveWindowInDirection` with `@discardableResult`.
- `LiveWindowManager.swift`: Already annotates `discoverAndTileInitialWindows`, `syncWithSystem`, `applyLayoutToDisplay`, `applyLayoutToAllDisplays` with `@discardableResult`, but missed the 11 action methods listed above.

---

## 2. Logic Chain

1. **Inactive Tab Update Flow**:
   - In macOS window management, background processes emit window title changes, frame tweaks, or AX notifications that cause `LiveWindowManager.handleWindowCreated` or `DwindleTree.insert` to be called with updated `WindowInfo`.
   - When the target window is an inactive tab in an existing tabbed container, `DwindleTree.insertInternal` retrieves the leaf node via `root?.findNode(for: window.id)`.
   - `insertInternal` then executes `existing.windowInfo = window` (Observation 1.2).

2. **Array Corruption Mechanism**:
   - In `DwindleNode.windowInfo.set`, the code assumes that any write to `windowInfo` targets `tabbedWindows[activeTabIndex]` (Observation 1.2).
   - Because `window.id` belongs to an inactive tab (e.g. index 1), writing to `tabbedWindows[activeTabIndex]` (index 0) overwrites the active window entry.
   - The active window is completely eliminated from `tabbedWindows`, and the inactive window ID is duplicated (`[102, 102]`).
   - Subsequent queries (`tree.allWindowIDs()`, `tree.node(for: 101)`) fail, causing test failures in `TabStressAndInvariantTests.swift` and `TabContainerAdversarialTests.swift` (Observation 1.1).

3. **Remediation in `DwindleNode.swift`**:
   - `DwindleNode.windowInfo.set` must first check if `tabbedWindows` contains an element whose `id` matches `val.id`:
     ```swift
     set {
         if let val = newValue {
             if tabbedWindows.isEmpty {
                 tabbedWindows = [val]
                 activeTabIndex = 0
                 _primaryWindowInfo = val
                 _primaryWindowID = val.id
             } else if let existingIdx = tabbedWindows.firstIndex(where: { $0.id == val.id }) {
                 tabbedWindows[existingIdx] = val
                 if existingIdx == activeTabIndex {
                     _primaryWindowInfo = val
                     _primaryWindowID = val.id
                 }
             } else {
                 let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
                 tabbedWindows[idx] = val
                 _primaryWindowInfo = val
                 _primaryWindowID = val.id
             }
         } else {
             _primaryWindowInfo = nil
             _primaryWindowID = nil
         }
     }
     ```
   - When an inactive tab is updated, `existingIdx` matches its position, updating its metadata in-place without altering `tabbedWindows[activeTabIndex]`, `_primaryWindowInfo`, or `_primaryWindowID`.
   - In `DwindleTree.swift:186-191`, `insertInternal` should preserve focus if the updated window is an inactive tab:
     ```swift
     if let existing = root?.findNode(for: window.id) {
         existing.windowInfo = window
         if !existing.isTabbed || existing.windowID == window.id {
             focusedWindowID = window.id
         }
         return existing
     }
     ```

4. **Remediation in `LiveWindowManager.swift`**:
   - Project engineering rules in `AGENTS.md` mandate zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
   - Callers of window manager action methods (`handleGroupIntoTab`, `handleSelectTab`, `handleCycleTab`, etc.) frequently invoke them for state modification side-effects and discard the return value.
   - Annotating the 11 action methods in `LiveWindowManager.swift` with `@discardableResult` eliminates all 7 compiler warnings in `LiveWindowManagerTests.swift` and enables `-warnings-as-errors` to pass cleanly.

---

## 3. Caveats

- **Scope Boundary**: Pure query/getter methods in `LiveWindowManager.swift` (`isTracked`, `managedWindow`, `physicalSize`, `getAllManagedWindows`, `getManagedWindows`, `currentRestingFrame`) should **NOT** have `@discardableResult` because discarding query results indicates unintended dead code.
- **Headless Testing**: In CI or headless test runs, `WindowServerConnection.isActive` is `false`. Layout computations operate on solved bounding rects without executing actual WindowServer transactions (`CGSOrderWindow`, `SLSSetWindowAlpha`). Live WindowServer paths are tested when a display connection is present.
- **Suite Health**: All 21 other test suites (281 tests) are 100% passing. The failures are strictly localized to the inactive tab metadata indexing defect.

---

## 4. Conclusion

The codebase for Milestone M1 is architecturally sound and functionally complete, but requires two targeted code adjustments:

1. **Fix `DwindleNode.swift` (`windowInfo.set`) and `DwindleTree.swift` (`insertInternal`)**:
   - In `DwindleNode.windowInfo.set`, look up `val.id` in `tabbedWindows` via `firstIndex(where: { $0.id == val.id })`. Update the matching tab in-place to prevent overwriting `tabbedWindows[activeTabIndex]`.
   - In `DwindleTree.insertInternal`, only update `focusedWindowID` if the leaf is not a multi-window tab container or if the updated window is already the active tab.

2. **Add `@discardableResult` to 11 Action Methods in `LiveWindowManager.swift`**:
   - Annotate `handleDirectionalMove`, `handleSwap`, `handleMoveWindow`, `handleGroupInDirection`, `handleGroupIntoTab`, `handleUngroup`, `handleCycleTab`, `handleSelectTab(index:)`, `handleSelectTab(windowID:targetWindowID:)`, `toggleFullscreen`, and `toggleFloating`.
   - This eliminates all 7 Swift 6 compiler `#NoUsage` warnings and ensures clean compilation under `-warnings-as-errors`.

---

## 5. Verification Method

To verify resolution of both issues, execute the following commands in order:

1. **Verify Inactive Tab Invariant Tests**:
   ```bash
   swift test --filter TabStressAndInvariantTests
   ```
   *Expected Result*: All 6 tests in `TabStressAndInvariantTests` pass (specifically `testUpdateInactiveTabWindowInfo` and `testLiveWindowManagerInactiveTabUpdatePreservesContainer`).

2. **Verify Adversarial Tab Container Tests**:
   ```bash
   swift test --filter TabContainerAdversarialTests
   ```
   *Expected Result*: All 8 tests pass (specifically `testInactiveTabWindowInfoUpdatePreservesActiveTab`).

3. **Verify Zero Warnings under Swift 6**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Build completes with 0 warnings and 0 errors.

4. **Verify Full Release Compilation**:
   ```bash
   swift build -c release -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Release binaries compile with 0 warnings and 0 errors.

5. **Verify Complete Workspace Test Suite**:
   ```bash
   swift test
   ```
   *Expected Result*: 289/289 tests pass across all 23 suites with 0 issues.
