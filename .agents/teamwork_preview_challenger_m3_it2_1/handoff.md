# Handoff Report — Milestone M3 Remediation (Iteration 2) Empirical Challenge

**Challenger**: `teamwork_preview_challenger_m3_it2_1`  
**Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:44:00Z  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Observation

### O1. Empirical Test Suite Execution Results
We created and executed an empirical stress harness in `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift` targeting:
1. Rapid backdrop panel open/close toggles (100 cycles) and multi-display migration churn (50 cycles).
2. Autoclose on window destruction and screen parameters changed.
3. Rapid burst of 200 window closures under unmapping exit physics and re-entrant settle hooks.

Command executed:
```bash
swift test --filter Milestone3BackdropAndLifecycleChallengerTests
```

Verbatim execution result:
```text
◇ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" started.
◇ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" started.
✔ Test "BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants" passed after 0.136 seconds.
◇ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" started.
✔ Test "BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level" passed after 0.021 seconds.
◇ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" started.
✔ Test "BackdropStress: Simultaneous special workspaces on distinct displays operate independently" passed after 0.008 seconds.
◇ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" started.
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
↳ Special workspace must be closed when its last window is destroyed
↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false
↳   wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) → "special:scratch"
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
↳ panel?.isVisible == false → false
↳   panel?.isVisible → true
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" failed after 0.021 seconds with 2 issues.
◇ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" started.
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
↳ panel?.frame == newArea → false
↳   panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
↳   newArea → (0.0, 0.0, 2560.0, 1440.0)
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" failed after 0.002 seconds with 1 issue.
◇ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" started.
✔ Test "ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs" passed after 2.644 seconds.
◇ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" started.
✔ Test "ExitPhysicsStress: Settle hook handles re-entrant destruction safely" passed after 0.005 seconds.
✘ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" failed after 2.840 seconds with 3 issues.
```

### O2. Baseline Suite Execution Results
Command executed:
```bash
swift test --filter Milestone3AnimationChallengerTests
```
Output:
```text
✔ Suite "OmniCore Milestone M3 Challenger: Animation Styles & Unmapping Exit Physics Suite" passed after 0.744 seconds.
✔ Test run with 13 tests in 1 suite passed after 0.744 seconds.
```

### O3. Source Code Inspection of Failure Sites
1. In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
```swift
// Handle special workspace membership
if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
}
```
2. In `Sources/OmniCore/SpecialWorkspaceManager.swift:196-202`:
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
3. In `Sources/OmniCore/LiveWindowManager.swift:1110-1125`:
```swift
public func handleScreenParametersChanged(
    displayID: CGDirectDisplayID,
    newBounds: CGRect? = nil,
    animated: Bool = false
) {
    lock.lock()
    defer { lock.unlock() }

    if let explicit = newBounds {
        setDisplayTilingArea(explicit, for: displayID)
    } else {
        refreshDisplayGeometries()
    }
    let ws = activeWorkspace(for: displayID)
    applyLayoutToDisplay(displayID: displayID, workspaceID: ws, animated: animated)
}
```

---

## 2. Logic Chain

1. **Autoclose Inversion (Referencing O1, O3.1, O3.2)**:
   - When the last window of a special workspace is destroyed, `SpecialWorkspaceManager.removeWindow(wid)` removes `name` from `activeSpecialOnDisplay` and returns `(name, shouldClose: true)`.
   - `LiveWindowManager.handleWindowDestroyed` receives `shouldClose: true` and calls `specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)`.
   - Because `activeSpecialOnDisplay` no longer contains `name`, `toggleSpecialWorkspace` interprets this call as CASE 3 (`.open`), writing `activeSpecialOnDisplay[did] = normalized`.
   - As an empirical fact observed in O1, `activeSpecialWorkspace(for: 1)` returns `"special:scratch"` instead of `nil`.
   - Moreover, `LiveWindowManager` never invokes `closeBackdrop(displayID: did)`.
   - As observed in O1, `panel?.isVisible == false` fails because `panel?.isVisible == true`. The dimming backdrop panel stays on screen indefinitely after the application window has died.

2. **Screen Parameter Desync (Referencing O1, O3.3)**:
   - When display bounds change, `handleScreenParametersChanged` updates `displayTilingAreas` and recomputes tiling layouts.
   - However, it contains zero logic to update the frame of `backdropPanels[displayID]`.
   - As observed in O1, `panel?.frame` remains at `(0.0, 32.0, 1920.0, 1048.0)` rather than resizing to `(0.0, 0.0, 2560.0, 1440.0)`.
   - Furthermore, `refreshDisplayGeometries()` neither updates active backdrop frames nor cleans up panels for disconnected displays.

3. **Robust Systems Verified (Referencing O1, O2)**:
   - The unmapping exit physics pipeline (`dyingWindows`) correctly handles 200 simultaneous closures, re-entrant destructions, mid-flight resurrections, and layout engine transitions without memory leaks or stalled physics springs.
   - Rapid manual open/close toggles (100 cycles) and multi-display migrations (50 cycles) preserve Level 2 stacking and clean visibility transitions.

---

## 3. Caveats

- Tests were run on macOS without a physical external monitor attached; multi-display geometries and parameter changes were verified using simulated `CGDirectDisplayID` coordinate areas.
- No other caveats.

---

## 4. Conclusion

**Verdict**: **REQUEST_CHANGES**

Milestone M3 cannot be certified due to 2 verified defects in `LiveWindowManager.swift`:
1. **Critical**: Scratchpad autoclose on window destruction re-opens the workspace and permanently leaks the Level 2 dimming backdrop panel on screen.
2. **High**: Screen parameter changes do not update the geometry of active backdrop panels or clean up panels on display disconnection.

Actionable remediation requirements:
1. In `LiveWindowManager.swift:handleWindowDestroyed`:
   - When `specialInfo.shouldClose` is true, do **NOT** invoke `specialWorkspaceManager.toggleSpecialWorkspace`.
   - Invoke `closeBackdrop(displayID: did)` on `@MainActor`.
   - Restore focus if `specialWorkspaceManager.previousNormalWindow(on: did)` exists.
2. In `LiveWindowManager.swift:handleScreenParametersChanged` & `refreshDisplayGeometries()`:
   - Update `backdropPanels[displayID]`'s frame to the new usable tiling bounds when active.
   - Clean up backdrop panels for displays that have been removed/disconnected.

---

## 5. Verification Method

To independently verify this empirical challenge:

1. Run the new challenger test suite:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   Observe the 2 failing tests (3 issues) demonstrating Bug 1 and Bug 2.
2. Run the existing animation challenger suite:
   ```bash
   swift test --filter Milestone3AnimationChallengerTests
   ```
   Observe all 13 tests passing.
3. Invalidation condition: If the remediation correctly dismisses the backdrop panel on autoclose, keeps `activeSpecialWorkspace` as `nil`, and updates the backdrop frame on display parameter changes, all 7 tests in `Milestone3BackdropAndLifecycleChallengerTests` will pass cleanly.
