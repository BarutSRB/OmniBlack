# Handoff Report — Milestone M1: Tabbed / Grouped Containers Review

## 1. Observation

1. **Test Failure in `TabStressAndInvariantTests.swift`**:
   Executing `swift test --filter TabStressAndInvariantTests` failed with exit code 1:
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

2. **Root Cause in `Sources/OmniCore/DwindleNode.swift:44-51` and `Sources/OmniCore/DwindleTree.swift:186-191`**:
   - `DwindleNode.swift`:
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
     When `val` is passed into `windowInfo.set`, the setter blindly overwrites `tabbedWindows[activeTabIndex] = val` regardless of whether `val.id` matches the active tab or an inactive tab.
   - `DwindleTree.swift`:
     ```swift
     private func insertInternal(window: WindowInfo, target: WindowID? = nil) -> DwindleNode {
         // If window already exists, activate focus and return its leaf
         if let existing = root?.findNode(for: window.id) {
             existing.windowInfo = window
             focusedWindowID = window.id
             return existing
         }
     ```
     When an update arrives for an inactive tab `window.id` (e.g. 102) in a container where 101 is active (`activeTabIndex = 0`), `existing.findNode(for: 102)` finds the tabbed node, and calling `existing.windowInfo = window` writes `window` into `tabbedWindows[0]` (overwriting window 101). Window 101 is lost, and window 102 appears twice (`[102, 102]`).

3. **Compiler Warnings in `Sources/OmniCore/LiveWindowManager.swift`**:
   During compilation, the following `#NoUsage` warnings were emitted under Swift 6 strict concurrency:
   ```
   LiveWindowManagerTests.swift:663:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
   LiveWindowManagerTests.swift:664:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
   LiveWindowManagerTests.swift:709:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
   LiveWindowManagerTests.swift:713:17: warning: result of call to 'handleSelectTab(windowID:targetWindowID:animated:)' is unused [#NoUsage]
   LiveWindowManagerTests.swift:737:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
   LiveWindowManagerTests.swift:738:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
   LiveWindowManagerTests.swift:750:17: warning: result of call to 'handleCycleTab(forward:animated:)' is unused [#NoUsage]
   ```
   The following methods in `LiveWindowManager.swift` lack `@discardableResult`:
   - `handleGroupIntoTab(windowID:targetID:animated:) -> Bool` (line 898)
   - `handleUngroup(windowID:animated:) -> Bool` (line 936)
   - `handleCycleTab(forward:animated:) -> WindowID?` (line 960)
   - `handleSelectTab(index:animated:) -> WindowID?` (line 982)
   - `handleSelectTab(windowID:targetWindowID:animated:) -> Bool` (line 1004)
   - `handleGroupInDirection(direction:animated:) -> Bool` (line 874)
   - `handleMoveWindow(direction:animated:) -> Bool` (line 850)

4. **Release Compilation**:
   `swift build -c release` succeeded cleanly with 0 warnings and 0 errors in 10.22s.

5. **Passes in Other Suites**:
   - `swift test --filter TabContainerTests`: 11/11 tests pass.
   - `swift test --filter TabContainerAdversarialTests`: 7/7 tests pass (including 12-thread concurrency, full 8-window collapse/expansion reversibility, and Z-order guarantees).
   - `swift test --filter LiveWindowManagerTests`: 18/18 tests pass.

## 2. Logic Chain

1. **Corrupted Inactive Tab Updates**:
   - In macOS window management, running applications regularly fire WindowServer and AX notifications (title changes, mini-resizes, state changes) which trigger `handleWindowUpdated` or `tree.insert(window:)`.
   - Observation 2 demonstrates that when an inactive tab receives such an update, `DwindleTree.insertInternal` calls `existing.windowInfo = window`.
   - Because `DwindleNode.windowInfo.set` unconditionally writes `tabbedWindows[activeTabIndex] = val` without checking `val.id` against `tabbedWindows`, the currently active tab is overwritten by the inactive tab.
   - This corrupts the node state (`[102, 102]`), destroys the active window entry, and causes invariant failures in `TabStressAndInvariantTests.testUpdateInactiveTabWindowInfo`.
   - Therefore, `DwindleNode.windowInfo` setter must locate `val.id` within `tabbedWindows` (via `firstIndex(where: { $0.id == val.id })`) if present, and update that specific tab's metadata, falling back to `tabbedWindows[idx]` only when replacing the active tab or adding anew. Similarly, `DwindleTree.insertInternal` should update the matching element in `existing.tabbedWindows`.

2. **Swift 6 Warning Compliance**:
   - Project engineering guidelines (`AGENTS.md`) mandate: *"All Swift code must comply with Swift 6 strict concurrency checks (.swiftLanguageMode(.v6) / -strict-concurrency=complete) with zero warnings and zero errors."*
   - Observation 3 shows 7 `#NoUsage` warnings in `LiveWindowManagerTests.swift` caused by missing `@discardableResult` annotations on public API methods in `LiveWindowManager.swift`.
   - Adding `@discardableResult` to these methods is required to prevent build failures under `-warnings-as-errors`.

3. **Integrity Assessment**:
   - No hardcoded test outputs or fake logic were identified in `DwindleNode`, `DwindleTree`, `LiveWindowManager`, or `DwindleLayoutEngine`.
   - The implementations of `groupIntoTab`, `ungroup`, `cycleTab`, `selectTab`, and `applyLayout` contain genuine tree transformations and atomic WindowServer transactions.
   - However, because an active test failure and compiler warnings exist, the milestone cannot be approved in its current state.

## 3. Caveats

- `WindowServerConnection.isActive` is false in headless environments; compositor transactions are exercised via mock and fallback contexts, and live transactions execute when a connection is present.
- The defect in `testUpdateInactiveTabWindowInfo` is isolated to metadata updates on inactive tabs; initial tab creation, grouping, cycling, and ungrouping function correctly.

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

Milestone M1 is substantially implemented and close to completion, but requires remediation for 1 critical logic defect and 1 major API annotation issue before it can be approved:
1. **Critical Fix**: Update `DwindleNode.swift` (`windowInfo` setter) and `DwindleTree.swift` (`insertInternal`) so that updating an inactive tab's `WindowInfo` updates that specific tab by ID instead of overwriting `tabbedWindows[activeTabIndex]`.
2. **Major Fix**: Add `@discardableResult` to `handleGroupIntoTab`, `handleUngroup`, `handleCycleTab`, `handleSelectTab`, `handleGroupInDirection`, and `handleMoveWindow` in `Sources/OmniCore/LiveWindowManager.swift`.

## 5. Verification Method

1. Run full test suite:
   ```bash
   swift test
   ```
   Expectation after fix: 287/287 tests pass across all 23 suites with 0 failures.

2. Run targeted tab invariant stress test:
   ```bash
   swift test --filter TabStressAndInvariantTests
   ```
   Expectation after fix: All 5 tests pass cleanly (specifically `testUpdateInactiveTabWindowInfo`).

3. Run targeted tab container tests:
   ```bash
   swift test --filter TabContainerTests
   ```
   Expectation: 11 tests pass.

4. Run targeted tab adversarial tests:
   ```bash
   swift test --filter TabContainerAdversarialTests
   ```
   Expectation: 7 tests pass.

5. Verify zero compiler warnings:
   ```bash
   swift build -Xswiftc -warnings-as-errors
   swift build -c release -Xswiftc -warnings-as-errors
   ```
   Expectation: Build completes with 0 warnings and 0 errors.
