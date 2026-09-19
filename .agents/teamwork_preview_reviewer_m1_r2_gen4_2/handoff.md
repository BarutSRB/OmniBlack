# Handoff Report — Milestone M1 Iteration 2 Review

## 1. Observation

### Exact Commands and Execution Results

1. **Strict Concurrency Build (`swift build --build-tests -Xswiftc -warnings-as-errors`)**:
   ```
   Command: swift build --build-tests -Xswiftc -warnings-as-errors
   Exit Code: 0
   Output: Build complete! (1.14 secs.)
   ```
   Result: Zero compiler warnings, zero errors under Swift 6 strict concurrency checks.

2. **Production Release Build (`swift build -c release`)**:
   ```
   Command: swift build -c release
   Exit Code: 0
   Output: Build complete! (8.95 secs.)
   ```
   Result: Clean release artifact compilation.

3. **Tab Test Suites (`swift test --filter Tab`)**:
   ```
   Command: swift test --filter Tab
   Exit Code: 0
   Output: Test run with 29 tests in 4 suites passed after 0.057 seconds.
   ```
   Result: All tab invariant and adversarial unit tests pass cleanly.

4. **Full Test Suite (`swift test`)**:
   ```
   Command: swift test
   Exit Code: 1
   Verbatim Failure Output:
   [EMPIRICAL BACKOFF CURVE TELEMETRY]
   - Attempt 1 (target 0.040s): 0.0488s
   - Attempt 2 (target 0.080s): 0.1845s (growth ratio: 3.78x)
   - Attempt 3 (target 0.160s, cap): 0.1604s (growth ratio: 0.87x)
   - Attempt 4 (target 0.160s, cap): 0.1615s (plateau ratio: 1.01x)
   - Attempt 5 (target 0.160s, cap): 0.1611s (plateau ratio: 1.00x)
   ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:83:9: Expectation failed: d2 >= 0.075 && d2 <= 0.180
   ↳ Attempt 2 duration (0.18448525000000002s) out of range [0.075, 0.180]
   ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:90:9: Expectation failed: d3 > d2
   ↳ Attempt 3 (0.160434667s) must exceed Attempt 2 (0.18448525000000002s)
   ✘ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" recorded an issue at WatchdogSupervisorAdversarialTests.swift:94:9: Expectation failed: ratio21 >= 1.05 && ratio21 <= 3.5
   ↳ Ratio d2/d1 (3.7800352938047586) should show growth near 2.0x
   ✘ Test run with 290 tests in 23 suites failed after 2.893 seconds with 3 issues.
   ```
   *Note*: When run in isolation (`swift test --filter WatchdogSupervisorAdversarialTests`), all 6 tests pass in 1.132s. The suite lacks `.serialized` trait, causing sleep callback latency to expand from 0.085s to 0.184s under multi-suite parallel CPU thread pool load.

### Code Inspections

1. **`Sources/OmniCore/DwindleNode.swift:48-54`**:
   ```swift
   } else if let existingIndex = tabbedWindows.firstIndex(where: { $0.id == val.id }) {
       tabbedWindows[existingIndex] = val
       if existingIndex == activeTabIndex {
           _primaryWindowInfo = val
           _primaryWindowID = val.id
       }
   }
   ```
   Direct observation: Inactive tabs are updated in-place without clobbering `activeTabIndex` or duplicating IDs.

2. **`Sources/OmniCore/DwindleTree.swift:186-193`**:
   ```swift
   if let existing = root?.findNode(for: window.id) {
       existing.windowInfo = window
       if !existing.isTabbed || existing.windowID == window.id {
           focusedWindowID = window.id
       }
       return existing
   }
   ```
   Direct observation: `DwindleTree.insertInternal` protects `tree.focusedWindowID` from being updated when an inactive tab is updated.

3. **`Sources/OmniCore/LiveWindowManager.swift:735-747`**:
   ```swift
   let managed = ManagedWindow(
       info: window,
       bundleID: bundleID,
       ownerName: app?.localizedName ?? "",
       displayID: did,
       workspaceID: ws,
       decision: decision,
       isFocused: true
   )

   trackedWindows[window.id] = managed
   axDecisionCache[window.id] = decision
   focusedWindowID = window.id

   if decision.isTiled {
       engine.insert(window: window, target: target, workspaceID: ws)
   } else {
       engine.setFloating(windowID: window.id, isFloating: true)
   }

   applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
   onFocusChanged?(window.id, managed.ownerName, window.title)
   ```
   Direct observation: In `LiveWindowManager.handleWindowCreated`, when an inactive tab window receives an update (e.g. title/bounds change via AX event as wired in `LiveEventCoordinator.swift:221` or discrete test updates), `focusedWindowID = window.id` is unconditionally executed, `managed.isFocused` is set to `true`, and `onFocusChanged` is called for the inactive tab.

---

## 2. Logic Chain

1. **Tab Inactive Window Updates & ID Deduplication**:
   - In `DwindleNode.swift:48-54`, setting `node.windowInfo` checks `tabbedWindows.firstIndex(where: { $0.id == val.id })`.
   - If present, it updates `tabbedWindows[existingIndex] = val` in place, avoiding duplicates.
   - `_primaryWindowInfo` and `_primaryWindowID` are only updated when `existingIndex == activeTabIndex`.
   - Verified via `TabStressAndInvariantTests` and `TabContainerAdversarialTests` (29/29 tests pass).

2. **Focus Stealing Inconsistency Across Layers**:
   - In `DwindleTree.swift:189`, `tree.focusedWindowID` is guarded: `if !existing.isTabbed || existing.windowID == window.id`. Therefore, `tree.focusedWindowID` remains untouched on inactive tab updates.
   - However, in `LiveWindowManager.swift:737`, `manager.focusedWindowID = window.id` is performed unconditionally during `handleWindowCreated`.
   - `handleWindowCreated` is the active ingestion path for AX title/bounds changes from `LiveEventCoordinator.swift:221` and for discrete window update events.
   - Because `LiveWindowManager` does not check whether `window.id` is an inactive tab within `engine.tree(for: ws)`, `manager.focusedWindowID` is overwritten with the inactive tab's ID, and `onFocusChanged?(window.id, managed.ownerName, window.title)` is fired.
   - In `omniblackd/main.swift`, `onFocusChanged` triggers `borderManager.updateFocus(wid: wid)`, which moves the hardware focus border to the hidden inactive tab.
   - Furthermore, `manager.focusedWindowID` becomes desynchronized from `tree.focusedWindowID`, breaking subsequent operations like `manager.handleCycleTab()`.

3. **Strict Concurrency Compliance**:
   - `@discardableResult` was successfully added across all 11 action methods in `LiveWindowManager.swift`.
   - `swift build --build-tests -Xswiftc -warnings-as-errors` passes with 0 warnings.

4. **Test Suite Execution Integrity**:
   - The worker's handoff claimed `swift test` passes 289/289 cleanly.
   - Independent verification revealed `swift test` fails with code 1 due to `WatchdogSupervisorAdversarialTests.swift:83`. Under multi-suite parallel execution, Attempt 2 takes 0.184s (exceeding the strict <= 0.180s assertion). Adding `.serialized` to that suite resolves the contention.

---

## 3. Caveats

- In real WindowServer environments, `LiveEventCoordinator` handles discrete AX notifications (`kAXTitleChangedNotification`, `kAXResizedNotification`). Because those route into `LiveWindowManager.handleWindowCreated`, the focus-stealing bug in `handleWindowCreated` will manifest whenever a background tab updates its window title.
- No other caveats.

---

## 4. Conclusion & Verdict

**Verdict**: `REQUEST_CHANGES`

### Required Changes:

1. **Fix Focus Stealing in `LiveWindowManager.handleWindowCreated`**:
   In `Sources/OmniCore/LiveWindowManager.swift:730-747`:
   Detect whether `window.id` is an existing inactive tab in `engine.tree(for: ws)`. If it is an inactive tab:
   - Do NOT overwrite `focusedWindowID = window.id`.
   - Set `isFocused: false` on the `ManagedWindow`.
   - Do NOT fire `onFocusChanged?(window.id, ...)`.
   ```swift
   let isInactiveTab: Bool = {
       if let node = engine.tree(for: ws).node(for: window.id),
          node.isTabbed,
          node.windowID != window.id {
           return true
       }
       return false
   }()

   let managed = ManagedWindow(
       info: window,
       bundleID: bundleID,
       ownerName: app?.localizedName ?? "",
       displayID: did,
       workspaceID: ws,
       decision: decision,
       isFocused: !isInactiveTab
   )

   trackedWindows[window.id] = managed
   axDecisionCache[window.id] = decision
   if !isInactiveTab {
       focusedWindowID = window.id
   }

   if decision.isTiled {
       engine.insert(window: window, target: target, workspaceID: ws)
   } else {
       engine.setFloating(windowID: window.id, isFloating: true)
   }

   applyLayoutToDisplay(displayID: did, workspaceID: ws, animated: animated)
   if !isInactiveTab {
       onFocusChanged?(window.id, managed.ownerName, window.title)
   }
   ```

2. **Stabilize Multi-Suite Parallel Test Execution**:
   In `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift:18`:
   Mark the suite with `.serialized`:
   ```swift
   @Suite("OmniCore Adversarial Challenge: Watchdog Backoff Curves & Cancellation Latency", .serialized)
   ```
   This prevents parallel suite CPU scheduling jitter from delaying asynchronous sleeps beyond wall-clock assertions during `swift test`.

---

## 5. Verification Method

To independently verify these findings:

1. **Verify Focus Stealing Defect**:
   Inspect `Sources/OmniCore/LiveWindowManager.swift` lines 730-747. Note the unconditional `focusedWindowID = window.id` and `onFocusChanged` callback when `handleWindowCreated` receives an inactive tab update.
2. **Reproduce Full Test Failure**:
   ```bash
   swift test
   ```
   Observe the failure in `WatchdogSupervisorAdversarialTests.swift:83:9` when run as part of the full parallel test suite.
3. **Verify Isolated Tab Test Suite**:
   ```bash
   swift test --filter Tab
   ```
   Confirm that all 29 tab unit and adversarial tests pass cleanly.
4. **Verify Strict Concurrency Build**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   Confirm 0 warnings and 0 errors.
5. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   Confirm clean release compilation.
