# Handoff Report — Milestone M1 Challenger: Tabbed / Grouped Containers

## 1. Observation

1. **Adversarial Stress Test Suite Execution**:
   Created and ran empirical test suite `Tests/OmniCoreTests/TabStressAndInvariantTests.swift` via `swift test --filter TabStressAndInvariantTests`.
   - `testRapidPermutationFuzzing`: Rapid permutations of `groupIntoTab`, `cycleTab`, `selectTab`, `ungroup`, `moveWindowInDirection` across N=2, 3, 5, 10 windows (150 random permutations per N) PASSED.
   - `testLiveWindowManagerTabPermutations`: Multi-window permutations in `LiveWindowManager` PASSED.
   - `testInactiveTabAlphaAndZOrderInTransaction`: Inactive tab Z-order (`.below`, `.above`) and alpha suppression (1.0 active, 0.0 inactive) PASSED.
   - `testEdgeCasesAndErrorBoundaries`: Out-of-bounds tab selection, self-grouping rejection, 1-window ungroup rejection PASSED.
   - `testUpdateInactiveTabWindowInfo`: **FAILED**.
   - `testLiveWindowManagerInactiveTabUpdatePreservesContainer`: **FAILED**.

2. **Invariant Violation Telemetry (Verbatim Output)**:
   ```
   ✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:94:9: Expectation failed: Set(allIDs) == Set([101, 102])
   ↳ Window IDs corrupted: [102, 102]
   ↳ Set(allIDs) == Set([101, 102]) → false
   ↳   Set(allIDs) → [102]
   ↳   Set([101, 102]) → [101, 102]
   ✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:95:9: Expectation failed: allIDs.count == Set(allIDs).count
   ↳ Duplicate IDs created in tree: [102, 102]
   ↳ allIDs.count == Set(allIDs).count → false
   ↳   allIDs.count → 2
   ↳   Set(allIDs).count → 1
   ✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:98:25: Issue recorded
   ↳ Node for 101 missing
   ```
   ```
   ✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" recorded an issue at TabStressAndInvariantTests.swift:136:9: Expectation failed: Set(allIDs) == Set([201, 202])
   ↳ Window IDs corrupted: [202, 202]
   ↳ Set(allIDs) == Set([201, 202]) → false
   ↳   Set(allIDs) → [202]
   ↳   Set([201, 202]) → [202, 201]
   ✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" recorded an issue at TabStressAndInvariantTests.swift:137:9: Expectation failed: allIDs.count == Set(allIDs).count
   ↳ Duplicate IDs in tree: [202, 202]
   ↳ allIDs.count == Set(allIDs).count → false
   ↳   allIDs.count → 2
   ↳   Set(allIDs).count → 1
   ✘ Test "Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab" recorded an issue at TabStressAndInvariantTests.swift:138:9: Expectation failed: tree.node(for: 201) != nil
   ↳ Active window 201 was orphaned and destroyed!
   ↳ tree.node(for: 201) != nil → false
   ↳   tree.node(for: 201) → nil
   ```

3. **Source Code Inspection**:
   - `Sources/OmniCore/DwindleNode.swift:41-53`:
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
   - `Sources/OmniCore/DwindleTree.swift:186-191`:
     ```swift
     // If window already exists, activate focus and return its leaf
     if let existing = root?.findNode(for: window.id) {
         existing.windowInfo = window
         focusedWindowID = window.id
         return existing
     }
     ```

## 2. Logic Chain

1. **Window Update Propagation**: When an existing window in a tabbed group receives a title update, bounds change, or re-sync from `LiveWindowManager` / WindowServer, `tree.insert(window: window)` is invoked.
2. **Target Node Resolution**: `tree.insertInternal` correctly finds the enclosing leaf node (`existing = root?.findNode(for: window.id)`).
3. **Clobbering Active Tab**: At line 188 of `DwindleTree.swift`, `existing.windowInfo = window` is executed. In `DwindleNode.swift`, the setter unconditionally writes to `tabbedWindows[idx]` where `idx = activeTabIndex`.
4. **Invariant Breakdown**:
   - When `window.id` is an *inactive* tab (e.g. Window 102) and `activeTabIndex` points to the *active* tab (e.g. Window 101 at index 0):
   - `tabbedWindows[0]` is overwritten with Window 102.
   - `tabbedWindows` becomes `[Window 102, Window 102]`.
   - Window 101 is permanently deleted from `tabbedWindows` and becomes an untracked orphan.
   - Window 102 is duplicated in `tabbedWindows`.
   - The invariant `allIDs.count == Set(allIDs).count` fails.
   - Window 101 can never be selected, cycled, ungrouped, or closed.
5. **Prescribed Fix for Worker**:
   In `Sources/OmniCore/DwindleNode.swift`, `windowInfo` setter must check if `val.id` matches an existing element in `tabbedWindows` before falling back to `activeTabIndex`:
   ```swift
   set {
       _primaryWindowInfo = newValue
       if let val = newValue {
           if tabbedWindows.isEmpty {
               tabbedWindows = [val]
               activeTabIndex = 0
           } else if let existingIndex = tabbedWindows.firstIndex(where: { $0.id == val.id }) {
               tabbedWindows[existingIndex] = val
           } else {
               let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
               tabbedWindows[idx] = val
           }
       }
   }
   ```

## 3. Caveats

- Basic tab permutations (`groupIntoTab`, `cycleTab`, `selectTab`, `ungroup`, `moveWindowInDirection`) that do not involve window re-insertion/update pass with 100% integrity.
- Release compilation succeeds (`swift build -c release`).
- Headless test execution does not execute live WindowServer transactions, but transaction building and logic pass.

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

A critical invariant violation exists in `Sources/OmniCore/DwindleNode.swift`: updating window information on any inactive tab in a tabbed container permanently destroys/orphans the active tab and duplicates the inactive tab ID in the tree.

The worker must apply the fix to `DwindleNode.swift` and ensure all tests in `TabStressAndInvariantTests.swift` pass.

## 5. Verification Method

1. Run the challenger stress and invariant test suite:
   ```bash
   swift test --filter TabStressAndInvariantTests
   ```
   **Expected before fix**: 2 tests fail (`testUpdateInactiveTabWindowInfo` and `testLiveWindowManagerInactiveTabUpdatePreservesContainer`) with `Window IDs corrupted: [102, 102]`.
   **Expected after fix**: All 6 tests in `TabStressAndInvariantTests` pass.

2. Run full test suite:
   ```bash
   swift test
   ```
   **Expected after fix**: 100% passing across all suites.
