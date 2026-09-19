# Handoff Report — Milestone M1 Empirical Adversarial Challenge

## Verdict: REQUEST_CHANGES

---

## 1. Observation

### 1.1 Critical Structural Invariant Violation: Inactive Tab Update Erases Active Tab
- **File**: `Sources/OmniCore/DwindleNode.swift`, lines 33–53:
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
- **Trigger**: When a window update occurs for an *inactive* tab belonging to a tabbed container (such as a bounds or title update via `tree.insert(window: updatedInactiveTab)` or `LiveWindowManager.handleWindowCreated`), `DwindleTree.insertInternal` finds the containing leaf (`existing = root?.findNode(for: window.id)`) and executes `existing.windowInfo = window`.
- **Fault Mechanism**: `existing.windowInfo.set` unconditionally writes `tabbedWindows[idx] = val` where `idx = activeTabIndex`. Because `activeTabIndex` points to the *active* tab rather than the tab matching `val.id`, the active tab's metadata is overwritten with the inactive tab's metadata.
- **Empirical Test Failure**: Executing `swift test --filter TabContainerAdversarialTests`:
  ```
  ✘ Test "Challenger Invariant: Updating inactive tab windowInfo preserves active tab and avoids duplicate IDs" recorded an issue at TabContainerAdversarialTests.swift:271:9: Expectation failed: Set(allIDs) == Set([101, 102])
  ↳ Window IDs corrupted: [102, 102]
  ↳ Set(allIDs) == Set([101, 102]) → false
  ↳   Set(allIDs) → [102]
  ↳   Set([101, 102]) → [101, 102]
  ✘ Test "Challenger Invariant: Updating inactive tab windowInfo preserves active tab and avoids duplicate IDs" recorded an issue at TabContainerAdversarialTests.swift:272:9: Expectation failed: tree.node(for: 101) != nil
  ↳ Active window 101 was orphaned/wiped!
  ↳ tree.node(for: 101) != nil → false
  ↳   tree.node(for: 101) → nil
  ```
  Similarly observed in `TabStressAndInvariantTests.swift:94`:
  ```
  ✘ Test "Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan" recorded an issue at TabStressAndInvariantTests.swift:94:9: Expectation failed: Set(allIDs) == Set([101, 102])
  ↳ Window IDs corrupted: [102, 102]
  ```

### 1.2 Swift 6 Compiler Warnings: Missing `@discardableResult` in LiveWindowManager
- **File**: `Sources/OmniCore/LiveWindowManager.swift`, lines 898, 960, 1004:
  - `handleGroupIntoTab(windowID:targetID:animated:) -> Bool`
  - `handleCycleTab(forward:animated:) -> WindowID?`
  - `handleSelectTab(windowID:targetWindowID:animated:) -> Bool`
- **Compiler Diagnostic Output**:
  ```
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:663:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:664:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:709:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:713:17: warning: result of call to 'handleSelectTab(windowID:targetWindowID:animated:)' is unused [#NoUsage]
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:737:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:738:17: warning: result of call to 'handleGroupIntoTab(windowID:targetID:animated:)' is unused [#NoUsage]
  /Users/barut/OmniBlack/Tests/OmniCoreTests/LiveWindowManagerTests.swift:750:17: warning: result of call to 'handleCycleTab(forward:animated:)' is unused [#NoUsage]
  ```
  This violates the strict zero-warning policy (`AGENTS.md`).

### 1.3 Concurrency & Performance Empirical Measurements
- In `Tests/OmniCoreTests/TabContainerAdversarialTests.swift`:
  - 12-thread concurrent contention (1,200 operations) across `groupIntoTab`, `ungroup`, `cycleTab`, `selectTab`, `moveWindowInDirection`, `solve`, and queries completed in 0.017 seconds with zero deadlocks.
  - Concurrently cycling tabs while asynchronously removing windows completed in 0.009 seconds with zero out-of-bounds errors.
  - Full collapse (8 windows -> 1 container) and complete expansion (1 container -> 8 split leaves) validated reversibility and non-overlapping geometries in 0.001 seconds.
  - `swift build -c release` passed cleanly in 9.82 seconds with 0 warnings.

---

## 2. Logic Chain

1. **Step 1 — Inactive Tab Mutation**: `DwindleTree.insertInternal(window:)` checks if `window.id` is already in the tree using `root?.findNode(for: window.id)`. If found, it executes `existing.windowInfo = window`.
2. **Step 2 — Node Array Overwrite**: In `DwindleNode.windowInfo.set`, the setter accesses `tabbedWindows[idx]` where `idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)`. If `val.id` corresponds to an inactive tab (e.g. index 1) while `activeTabIndex` is 0, the active tab at index 0 is overwritten with `val`.
3. **Step 3 — Corruption of Invariants**: As proven by test execution, `tabbedWindows` now contains `[102, 102]` and zero instances of `101`. Window `101` is permanently purged from the tree, and window `102` is duplicated.
4. **Step 4 — Required Remediation**: In `DwindleNode.windowInfo.set`, `tabbedWindows` must first be searched for an element matching `val.id`:
   ```swift
   if let existingIdx = tabbedWindows.firstIndex(where: { $0.id == val.id }) {
       tabbedWindows[existingIdx] = val
   } else {
       let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
       tabbedWindows[idx] = val
   }
   ```
5. **Step 5 — Warning Remediation**: Adding `@discardableResult` to `handleGroupIntoTab`, `handleCycleTab`, and `handleSelectTab(windowID:targetWindowID:animated:)` in `Sources/OmniCore/LiveWindowManager.swift` eliminates all unused-result compiler warnings under Swift 6.

---

## 3. Caveats

- `DwindleTree.lock` correctly synchronizes internal tree mutations and queries across multiple threads without deadlocks.
- Outside of the `windowInfo.set` inactive tab indexing bug, `DwindleTree` maintains structural invariants (acyclicity, bidirectional parent-child links, shared solved geometry across tabs).
- Under heavy machine load running all 23 suites simultaneously, synthetic wall-clock timing tests in `WatchdogSupervisorBackoffTests` may occasionally observe scheduler timing jitter; running the watchdog suite in isolation passes 12/12 tests with 100% success.

---

## 4. Conclusion

**Verdict: REQUEST_CHANGES**

Milestone M1 cannot be approved in its current state due to:
1. **Critical Tree Invariant Bug**: Updating `windowInfo` on an inactive tab destroys the active tab and creates duplicate window IDs in `DwindleNode.tabbedWindows`.
2. **Compiler Warnings**: 7 unused-result compiler warnings in `LiveWindowManagerTests.swift` due to missing `@discardableResult` annotations in `LiveWindowManager.swift`.

The worker must apply the 2-point fix above to restore invariant integrity and clean compilation.

---

## 5. Verification Method

1. **Verify Invariant Regression**:
   ```bash
   swift test --filter TabContainerAdversarialTests/testInactiveTabWindowInfoUpdatePreservesActiveTab
   ```
   *Expected Failure*: Shows `Window IDs corrupted: [102, 102]` and `Active window 101 was orphaned/wiped!`.
   *After Fix*: Must pass cleanly.

2. **Verify Full Tab Container Adversarial Suite**:
   ```bash
   swift test --filter TabContainerAdversarialTests
   ```
   *Expectation*: All 8 tests pass.

3. **Verify Tab Container Stress & Invariant Suite**:
   ```bash
   swift test --filter TabStressAndInvariantTests
   ```
   *Expectation*: All 6 tests pass.

4. **Verify Zero Warnings under Swift 6**:
   ```bash
   swift test --filter LiveWindowManagerTests
   ```
   *Expectation*: 0 compiler warnings, 18/18 tests pass.
