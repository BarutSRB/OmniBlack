# Empirical Challenge Analysis: Milestone M3 Remediation (Iteration 2)

**Challenger**: `teamwork_preview_challenger_m3_it2_1`  
**Target Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:43:00Z  
**Verdict**: **REQUEST_CHANGES**

---

## 1. Executive Summary

We formulated and executed an empirical stress harness in `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift` and ran existing challenger suites (`Milestone3AnimationChallengerTests.swift`, `Milestone3RulesAndScratchpadChallengerTests.swift`).

While the unmapping exit physics pipeline (`dyingWindows`, 200-window bursts, re-entrant destruction, resurrection) and rapid manual open/close toggles are rock-solid, **two critical/high failure modes were empirically reproduced in `Sources/OmniCore/LiveWindowManager.swift`**:

1. **CRITICAL: Autoclose Inversion & Permanent Backdrop Dimming Leak on Window Destruction**  
   When the last window of an active special workspace is closed/destroyed via `handleWindowDestroyed`, `LiveWindowManager` invokes `specialWorkspaceManager.toggleSpecialWorkspace` which inadvertently **re-opens** the empty special workspace (CASE 3 `.open`), while completely failing to order out the Level 2 backdrop panel. The special workspace remains active (`"special:scratch"`), and the black 40% dimming backdrop panel remains permanently visible on screen (`panel.isVisible == true`), corrupting the desktop and dimming user windows forever.
2. **HIGH: Stale Backdrop Geometry and Desync on Screen Parameter Changes**  
   When display bounds or usable tiling areas change (via `handleScreenParametersChanged`), `LiveWindowManager` updates tiling areas and window layouts, but **never resizes or updates the frame of active `SpecialWorkspaceBackdropPanel`s**. As a result, the backdrop retains its stale initial frame, leaving un-dimmed bars on expanded displays or clipping on shrunk displays. Furthermore, backdrop panels on disconnected displays are never cleaned up.

Because of these two reproducible defects, Milestone M3 cannot be certified.

---

## 2. Empirical Test Harness & Methodology

We introduced `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift` containing 7 adversarial stress tests:

| Test Case | System Under Test | Stress Dimension | Result |
| :--- | :--- | :--- | :--- |
| `testRapidBackdropOpenClose100Cycles` | `LiveWindowManager` + Backdrop | 100 rapid open/close toggle cycles | **PASS** (0.136s) |
| `testRapidMultiDisplayMigrationChurn` | `LiveWindowManager` + Backdrop | 50 rapid display 1 <-> display 2 migrations | **PASS** (0.021s) |
| `testSimultaneousSpecialWorkspacesIndependentBackdrops` | Multi-display backdrops | Independent special workspaces on displays 1 & 2 | **PASS** (0.008s) |
| `testAutocloseOnWindowDestructionCleansUpBackdrop` | `handleWindowDestroyed` + Autoclose | Window death triggers autoclose & backdrop teardown | **FAIL** (2 issues) |
| `testScreenParametersChangedUpdatesBackdropPanelFrame` | `handleScreenParametersChanged` | Display resolution change updates backdrop frame | **FAIL** (1 issue) |
| `testRapidBurst200WindowClosures` | Unmapping exit physics | 200 simultaneous window destruction burst | **PASS** (2.644s) |
| `testReentrantDestructionDuringSettleHook` | Unmapping exit physics | Settle hook triggering nested destructions | **PASS** (0.005s) |

Execution Command:
```bash
swift test --filter Milestone3BackdropAndLifecycleChallengerTests
```

---

## 3. Empirical Bug Proofs & Root Cause Analysis

### Bug 1 (CRITICAL): Autoclose Inversion & Permanent Backdrop Dimming Leak on Window Destruction

#### Empirical Failure Output
```text
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
↳ Special workspace must be closed when its last window is destroyed
↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false
↳   wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) → "special:scratch"

✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
↳ panel?.isVisible == false → false
↳   panel?.isVisible → true
```

#### Code Location
- `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
```swift
// Handle special workspace membership
if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
}
```

#### Root Cause Mechanics
1. In `Sources/OmniCore/SpecialWorkspaceManager.swift:196-201`, `removeWindow(wid)` executes:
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
   Notice that `removeWindow` **already removed** `name` from `activeSpecialOnDisplay`!
2. In `LiveWindowManager.swift:1030`, the code calls:
   `_ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)`
   Because `activeSpecialOnDisplay[did]` is now `nil`, `toggleSpecialWorkspace` treats this as **CASE 3: Closed globally -> OPEN on current display**:
   ```swift
   // CASE 3: Closed globally -> OPEN on current display
   activeSpecialOnDisplay[displayID] = normalized
   ...
   return SpecialWorkspaceTransition(
       action: .open(name: normalized, windowIDs: wids, displayID: displayID),
       windowToFocus: targetFocus
   )
   ```
   **It re-opens the empty special workspace!**
3. Furthermore, `LiveWindowManager` never invoked `closeBackdrop(displayID: did)`.
4. As an empirical consequence:
   - `wm.specialWorkspaceManager.activeSpecialWorkspace(for: did)` is `"special:scratch"`.
   - `wm.backdropPanel(for: did)?.isVisible` remains `true`.
   - The dark dimming panel stays up permanently, obscuring all normal windows even though the scratchpad application has quit.

---

### Bug 2 (HIGH): Stale Backdrop Geometry and Desync on Screen Parameter Changes

#### Empirical Failure Output
```text
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
↳ panel?.frame == newArea → false
↳   panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
↳   newArea → (0.0, 0.0, 2560.0, 1440.0)
```

#### Code Location
- `Sources/OmniCore/LiveWindowManager.swift:1110-1125`:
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

#### Root Cause Mechanics
1. When display geometry changes (external monitor resolution shift, display scaling change, or menu bar/dock changes), `handleScreenParametersChanged` updates `displayTilingAreas` and window layout, but does not touch `backdropPanels[displayID]`.
2. Similarly, `refreshDisplayGeometries()` (lines 560-610) loops through active displays but never updates active `SpecialWorkspaceBackdropPanel` frames to match `usable`.
3. If a display is disconnected, `backdropPanels` retains the orphaned panel, leaving ghost NSPanels in memory.

---

## 4. Systems Verified Robust and Passing

The following M3 subsystems passed all rigorous empirical challenge tests:

1. **Unmapping Exit Physics Pipeline (`dyingWindows`)**:
   - `testRapidBurst200WindowClosures`: 200 windows simultaneously destroyed under 120Hz spring physics step smoothly to completion with zero stalled springs, exactly 200 settle callbacks, and zero lingering records in `dyingWindows`.
   - `testReentrantDestructionDuringSettleHook`: Settle callbacks that immediately trigger nested window destructions step to completion safely without deadlock or re-entrancy issues.
   - `testDyingWindowResurrectionMidFlight`: Windows recreated during active unmapping exit physics cancel exit springs immediately, clear `dyingWindows`, and abort order-out transactions.
   - `testMassDestructionBurst100Windows` and `testInterleavedDestructionDuringInFlightExit`: 100-window mass bursts and interleaved destruction waves settle cleanly.
2. **Backdrop Panel Rapid Toggles**:
   - `testRapidBackdropOpenClose100Cycles`: 100 sequential open/close toggles maintain Level 2 (`NSWindow.Level(2)`) and alternate visibility (`true` on open, `false` on close) without leaking memory or extra panels.
   - `testRapidMultiDisplayMigrationChurn`: 50 round-trip migrations between Display 1 (1920x1048) and Display 2 (2560x1440) correctly transfer the backdrop panel, update its frame to the destination display's usable tiling bounds, and preserve Level 2.
   - `testSimultaneousSpecialWorkspacesIndependentBackdrops`: Independent special workspaces across distinct displays manage their backdrops in complete isolation without cross-display interference.

---

## 5. Required Remediation for Worker

To achieve full approval, the worker must implement the following fixes:

1. **Fix Autoclose Cleanup in `LiveWindowManager.swift:handleWindowDestroyed`**:
   - In `handleWindowDestroyed`, when `specialInfo.shouldClose` is true:
     - Do **NOT** call `specialWorkspaceManager.toggleSpecialWorkspace` (it was already closed by `removeWindow`).
     - Dismiss the backdrop panel on `did` via `closeBackdrop(displayID: did)` on `@MainActor`.
     - If `specialWorkspaceManager.previousNormalWindow(on: did)` exists, restore focus to that window.
2. **Fix Backdrop Geometry Synchronization on Display Changes**:
   - In `handleScreenParametersChanged(displayID:newBounds:animated:)`:
     - If an active backdrop exists for `displayID` and `specialWorkspaceManager.activeSpecialWorkspace(for: displayID) != nil`:
       - Update the panel frame to match the new usable area on `@MainActor`: `panel.setFrame(area, display: true)`.
   - In `refreshDisplayGeometries()`:
     - For active displays with active special workspaces, update the backdrop panel frames.
     - For displays no longer present in `displayIDs`, dismiss and remove their backdrop panels from `backdropPanels`.
3. **Run Full Verification**:
   - `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` must pass 7/7 tests cleanly.
   - `swift test --filter Milestone3AnimationChallengerTests` must pass 13/13 tests cleanly.
   - All tests across the repository must pass.
