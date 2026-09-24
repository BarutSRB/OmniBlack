# Handoff Report — Scratchpad Window Destruction Lifecycle Investigation

**Agent**: `teamwork_preview_explorer_m3_it3_1`  
**Role**: Explorer / Investigator / Synthesizer  
**Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:53:00Z  
**Handoff Type**: Hard  

---

## 1. Observation

### O1. Empirical Test Failures in Challenger Test Harness
Command executed:
```bash
swift test --filter Milestone3BackdropAndLifecycleChallengerTests
```
Verbatim execution result:
```text
◇ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" started.
◇ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" started.
✔ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" passed after 0.150 seconds.
◇ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" started.
✔ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" passed after 0.021 seconds.
◇ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" started.
✔ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" passed after 0.008 seconds.
◇ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" started.
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
↳ Special workspace must be closed when its last window is destroyed
↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false
↳   wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) → "special:scratch"
↳     some → "special:scratch"
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
↳ panel?.isVisible == false → false
↳   panel?.isVisible → true
↳     some → true
↳     some → false
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" failed after 0.024 seconds with 2 issues.
◇ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" started.
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
↳ panel?.frame == newArea → false
↳   panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
↳     some → (0.0, 32.0, 1920.0, 1048.0)
↳       origin → (0.0, 32.0)
↳         x → 0.0
↳         y → 32.0
↳       size → (1920.0, 1048.0)
↳         width → 1920.0
↳         height → 1048.0
↳   newArea → (0.0, 0.0, 2560.0, 1440.0)
↳     origin → (0.0, 0.0)
↳       x → 0.0
↳       y → 0.0
↳     size → (2560.0, 1440.0)
↳       width → 2560.0
↳       height → 1440.0
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" failed after 0.005 seconds with 1 issue.
◇ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" started.
✔ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" passed after 2.628 seconds.
◇ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" started.
✔ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" passed after 0.004 seconds.
✘ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" failed after 2.844 seconds with 3 issues.
✘ Test run with 7 tests in 1 suite failed after 2.844 seconds with 3 issues.
```

### O2. Full Test Suite Exit Code 1
Running `swift test --no-parallel`:
- 80 suites, 781 tests.
- 79 suites pass (778 tests).
- Exactly 1 suite fails (`Milestone3BackdropAndLifecycleChallengerTests`), with 3 test issues.
- Command exits with code 1, violating acceptance criteria in `ORIGINAL_REQUEST.md:307, 315`.

### O3. Source Code Inspection of Failure Sites
1. In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
```swift
// Handle special workspace membership
if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
}
```
2. In `Sources/OmniCore/SpecialWorkspaceManager.swift:195-202`:
```swift
let shouldClose = set.isEmpty
if shouldClose {
    // Autoclose on empty
    for (displayID, activeName) in activeSpecialOnDisplay where activeName == name {
        activeSpecialOnDisplay.removeValue(forKey: displayID)
    }
}
return (name, shouldClose)
```
3. In `Sources/OmniCore/SpecialWorkspaceManager.swift:258-268`:
```swift
// CASE 3: Closed globally -> OPEN on current display
activeSpecialOnDisplay[displayID] = normalized
if let focused = currentlyFocused {
    previousFocusedNormalWindow[displayID] = focused
}
let wids = Array(specialWindows[normalized] ?? [])
let targetFocus = windowLastFocused[normalized] ?? wids.first
return SpecialWorkspaceTransition(
    action: .open(name: normalized, windowIDs: wids, displayID: displayID),
    windowToFocus: targetFocus
)
```
4. In `Sources/OmniCore/LiveWindowManager.swift:634-640` and `1110-1125`:
`setDisplayTilingArea` and `handleScreenParametersChanged` update `displayTilingAreas[displayID]`, `engine`, and `niriEngine`, but contain zero code referencing `backdropPanels[displayID]`.

---

## 2. Logic Chain

1. **Autoclose Inversion (Referencing O1, O3.1, O3.2, O3.3)**:
   - When the final window in a special workspace is destroyed, `LiveWindowManager.handleWindowDestroyed(wid:)` invokes `specialWorkspaceManager.removeWindow(wid)`.
   - `SpecialWorkspaceManager.removeWindow` detects `set.isEmpty == true`, sets `shouldClose = true`, and directly loops over `activeSpecialOnDisplay`, removing `name` for each display.
   - Therefore, at line 202 of `SpecialWorkspaceManager.swift`, the special workspace is **already inactive** (`activeSpecialOnDisplay[did] == nil`).
   - `LiveWindowManager` checks `if specialInfo.shouldClose`, and then immediately invokes `specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)`.
   - `toggleSpecialWorkspace` checks Case 1 (`activeSpecialOnDisplay[displayID] == normalized`), which evaluates to `false` because `removeWindow` already cleared it.
   - `toggleSpecialWorkspace` checks Case 2 (active on another remote display), which evaluates to `false`.
   - `toggleSpecialWorkspace` falls through to Case 3 ("Closed globally -> OPEN on current display").
   - Case 3 re-inserts `normalized` into `activeSpecialOnDisplay[displayID]`, and returns action `.open` with an empty window list.
   - Consequently, `specialWorkspaceManager.activeSpecialWorkspace(for: 1)` returns `"special:scratch"` instead of `nil`.

2. **Backdrop Panel Leak (Referencing O1, O3.1)**:
   - `handleWindowDestroyed` calls `specialWorkspaceManager.toggleSpecialWorkspace` directly on the model, ignoring its return value and completely bypassing `LiveWindowManager.toggleSpecialWorkspace`.
   - Because of this, `closeBackdrop(displayID: did)` is **never invoked**.
   - `SpecialWorkspaceBackdropPanel` remains visible at WindowServer level 2 (`panel?.isVisible == true`), permanently dimming the display with zero windows open.

3. **Loss of Normal Window Focus (Referencing O3.1)**:
   - Before the scratchpad opened, `previousFocusedNormalWindow[did]` recorded the previously focused normal window ID.
   - On window destruction, `handleWindowDestroyed` sets `focusedWindowID = nil` (line 1022) and never retrieves or restores focus to `specialWorkspaceManager.previousNormalWindow(on: did)`.
   - Focus is left unassigned, violating the window manager's focus contract.

4. **Screen Parameter Frame Desynchronization (Referencing O1, O3.4)**:
   - `handleScreenParametersChanged` and `setDisplayTilingArea` fail to update `backdropPanels[displayID]`.
   - When monitor bounds change (e.g. 1920x1048 -> 2560x1440), the backdrop panel retains its stale initial frame, failing full-screen coverage.

---

## 3. Caveats

- All other 79 repository test suites (778 tests) are fully passing; this defect is isolated strictly to the interaction between `handleWindowDestroyed`, `SpecialWorkspaceManager`, and `SpecialWorkspaceBackdropPanel`.
- No alternative interpretations: the bug is a deterministic state inversion caused by calling `toggleSpecialWorkspace` after `removeWindow` already performed autoclose.

---

## 4. Conclusion

The defect is fully understood, localized, and verified.

### Required Code Fixes:

1. **Fix Autoclose & Dismiss Backdrop in `Sources/OmniCore/LiveWindowManager.swift`**:
   In `handleWindowDestroyed` (lines 1028–1032), replace the call to `toggleSpecialWorkspace` with:
   ```swift
   // Handle special workspace membership
   if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
       #if canImport(AppKit)
       if Thread.isMainThread {
           MainActor.assumeIsolated {
               closeBackdrop(displayID: did)
           }
       } else {
           Task { @MainActor [weak self] in
               self?.closeBackdrop(displayID: did)
           }
       }
       #endif
       if let prevNormal = specialWorkspaceManager.previousNormalWindow(on: did) {
           handleWindowFocused(wid: prevNormal)
           specialWorkspaceManager.clearPreviousNormalWindow(on: did)
       }
   }
   ```

2. **Add `clearPreviousNormalWindow` in `Sources/OmniCore/SpecialWorkspaceManager.swift`**:
   ```swift
   @discardableResult
   public func clearPreviousNormalWindow(on displayID: CGDirectDisplayID) -> WindowID? {
       lock.lock()
       defer { lock.unlock() }
       return previousFocusedNormalWindow.removeValue(forKey: displayID)
   }
   ```

3. **Update Backdrop Frame in `Sources/OmniCore/LiveWindowManager.swift`**:
   In `setDisplayTilingArea(_:for:)` (lines 634–640):
   ```swift
   #if canImport(AppKit)
   if Thread.isMainThread {
       MainActor.assumeIsolated {
           if let panel = backdropPanels[displayID] {
               panel.setFrame(area, display: true)
           }
       }
   } else {
       Task { @MainActor [weak self] in
           if let panel = self?.backdropPanels[displayID] {
               panel.setFrame(area, display: true)
           }
       }
   }
   #endif
   ```

---

## 5. Verification Method

To independently verify the defect reproduction and subsequent fix:

1. **Run Challenger Test Suite**:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   - Current status: 2 tests fail with 3 issues (`testAutocloseOnWindowDestructionCleansUpBackdrop` and `testScreenParametersChangedUpdatesBackdropPanelFrame`).
   - Expected status after fix: All 7 tests pass.

2. **Run Full Repository Test Suite**:
   ```bash
   swift test --no-parallel
   ```
   - Expected status after fix: All 781 tests in 80 suites pass cleanly with exit code 0.

3. **Invalidation Conditions**:
   - If `wm.specialWorkspaceManager.activeSpecialWorkspace(for: did) != nil` after destroying the last window, the fix is invalid.
   - If `panel?.isVisible != false` after destroying the last window, the backdrop is still leaking.
   - If `panel?.frame != newArea` after screen parameter changes, display geometry synchronization is incomplete.
