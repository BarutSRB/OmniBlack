# Independent Code & Test Review — Milestone M3 (Iteration 2)

**Reviewer**: `teamwork_preview_reviewer_m3_it2_1`  
**Roles**: Reviewer & Adversarial Critic  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_it2_1`  
**Scope**: Milestone M3 Iteration 2 Remediation (Hyprland Dynamic Animations, Special Workspaces, and Window Rules V2)  
**Date**: 2026-09-22T04:45:00Z  

---

## Review Summary

**Verdict**: **REQUEST_CHANGES**  
**Integrity Assessment**: **CLEAN** (Zero shortcuts, zero dummy stubs, zero hardcoded facades; all code contains genuine logic).  
**Strict Concurrency**: Zero warnings and zero errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`, `-warnings-as-errors`).  
**Core Regressions/Blockers**: 2 Major/Critical findings in `Sources/OmniCore/LiveWindowManager.swift` identified by adversarial challenger tests (`Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`):
1. **Special workspace re-opening and orphaned backdrop panel on window destruction**: When the last window in a special workspace is destroyed, `LiveWindowManager.swift:1030` erroneously re-opens the workspace via `toggleSpecialWorkspace` (because `removeWindow` already cleared `activeSpecialOnDisplay`), and fails to dismiss `SpecialWorkspaceBackdropPanel`.
2. **Backdrop panel frame not updated on display resolution/parameter changes**: `handleScreenParametersChanged` and `setDisplayTilingArea` do not resize `backdropPanels[displayID]`, causing the dimming backdrop to retain stale geometry on display resize or display configuration change.

---

## Findings

### [Critical] Finding 1: Autoclose on Window Destruction Erroneously Re-Opens Workspace and Leaves Backdrop Panel Orphaned
- **Location**: `Sources/OmniCore/LiveWindowManager.swift:1028–1032` (`handleWindowDestroyed(wid:animated:)`)
- **What was found**:
  When a scratchpad window is destroyed, `handleWindowDestroyed` handles special workspace membership with:
  ```swift
  // Handle special workspace membership
  if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
      _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
  }
  ```
- **Why this is a problem**:
  1. In `Sources/OmniCore/SpecialWorkspaceManager.swift:195–201`, `removeWindow(_:)` already handles autoclose on empty:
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
     Because `removeWindow` already removed `name` from `activeSpecialOnDisplay`, when `LiveWindowManager.swift:1030` calls `specialWorkspaceManager.toggleSpecialWorkspace(...)`, `toggleSpecialWorkspace` checks:
     - Is it active on this display? No (`activeSpecialOnDisplay[did] == nil`).
     - Is it active on a remote display? No.
     - Therefore it falls into **Case 3 (Closed globally -> OPEN on current display)**:
       `activeSpecialOnDisplay[displayID] = normalized`!
     This re-opens the empty special workspace instead of closing it.
  2. Furthermore, `LiveWindowManager` never calls `closeBackdrop(displayID: did)`. As a result, `SpecialWorkspaceBackdropPanel` remains visible and ordered front at level 2 indefinitely even after its last window was destroyed.
- **Test Evidence**:
  `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift:154-183`:
  ```text
  ✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
  ↳ Special workspace must be closed when its last window is destroyed
  ↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false (got "special:scratch")
  ✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
  ↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
  ↳ panel?.isVisible == false → false (panel remained visible)
  ```
- **Suggested Fix**:
  In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
  When `specialInfo.shouldClose` is true:
  1. Do NOT call `specialWorkspaceManager.toggleSpecialWorkspace(...)`.
  2. Order out the backdrop panel on the main actor:
     ```swift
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
     }
     ```

---

### [Major] Finding 2: Screen Parameters Change Does Not Update Backdrop Panel Frame
- **Location**: `Sources/OmniCore/LiveWindowManager.swift:634–640` (`setDisplayTilingArea`) and lines 1110–1125 (`handleScreenParametersChanged`)
- **What was found**:
  When a display's resolution or tiling area changes (e.g. status bar toggle, display reconfiguration, resolution shift), `handleScreenParametersChanged` and `setDisplayTilingArea` update `displayTilingAreas[displayID]`, `engine.setDisplayArea`, and `niriEngine.setDisplayArea`, but do NOT resize or reposition `backdropPanels[displayID]`.
- **Why this is a problem**:
  If a special workspace is open when screen parameters change, the level 2 backdrop dimming panel retains its old geometry (e.g. 1920x1048 instead of 2560x1440), resulting in visual clipping and un-dimmed screen gaps on the desktop.
- **Test Evidence**:
  `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift:186–205`:
  ```text
  ✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
  ↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
  ↳ panel?.frame == newArea → false
  ↳   panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
  ↳   newArea → (0.0, 0.0, 2560.0, 1440.0)
  ```
- **Suggested Fix**:
  In `Sources/OmniCore/LiveWindowManager.swift`, when `displayTilingAreas[displayID]` is updated in `setDisplayTilingArea`:
  ```swift
  #if canImport(AppKit)
  if Thread.isMainThread {
      MainActor.assumeIsolated {
          backdropPanels[displayID]?.setFrame(area, display: true)
      }
  } else {
      Task { @MainActor [weak self] in
          self?.backdropPanels[displayID]?.setFrame(area, display: true)
      }
  }
  #endif
  ```

---

## Verified Items

| Target Item | Status | Evidence |
|---|---|---|
| SpecialWorkspaceBackdropPanel instantiation & level 2 ordering on .open, .close, .migrate | PASS | Verified in `LiveWindowManager.swift:440-481,2293-2397` and `SpecialWorkspaceManagerTests.testLiveWindowManagerBackdropPanelLifecycle` |
| Backdrop panel prevents key focus theft | PASS | Verified `canBecomeKey = false`, `canBecomeMain = false`, and `.nonactivatingPanel` in `SpecialWorkspaceManager.swift:36-60` |
| OmniConfig TOML roundtrip idempotency | PASS | Verified `testFifteenSuccessiveSerializationDecodeCyclesIdempotency`: 15 cycles maintain exactly 3 string rules, 5 total rules, 100% field preservation |
| OmniConfig does not multiply windowrulev2 string rules into table rules | PASS | Verified `OmniConfig.swift:2085-2089` excludes string rules from `[[rules.v2]]` table emission |
| OmniConfig serializes preset_column_widths & border_color | PASS | Verified `OmniConfig.swift:2048,2113-2119` and roundtrip test assertions |
| Criteria.tag vs effects.tag disambiguation | PASS | Serializes `criteria.tag` as `tag` and `effects.tag` as `apply_tag`; decodes both cleanly without duplicate key collisions or phantom criteria tags |
| SpecialWorkspaceManager.displayHostingSpecial thread safety | PASS | Verified `NSLock` synchronization in `SpecialWorkspaceManager.swift:139-147` and concurrent stress test |
| Stale focus cleanup in SpecialWorkspaceManager.removeWindow | PASS | Verified `previousFocusedNormalWindow` purged on destroyed window in `SpecialWorkspaceManager.swift:184-186` |
| Swift 6 Strict Concurrency | PASS | `swift build -Xswiftc -warnings-as-errors` and `swift build -c release` compile with 0 warnings, 0 errors |

---

## Adversarial Review & Risk Assessment

- **Overall Risk Assessment**: **MEDIUM**
- While the core TOML roundtrip, serialization idempotency, and scratchpad display migration logic are robust and well-designed, the lifecycle cleanup path during window destruction (`handleWindowDestroyed`) contains a state machine inversion bug that re-activates dead scratchpads and leaves ghost backdrop panels on the WindowServer surface.
- Addressing Findings 1 and 2 is required before Milestone M3 can be deemed fully complete and composited.
