# Comprehensive Independent Review — Milestone M3 (Iteration 2)

**Reviewer**: `teamwork_preview_reviewer_m3_it2_2`  
**Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:43:00Z  
**Verdict**: **REQUEST_CHANGES**  

---

## 1. Review Summary

Milestone M3 Iteration 2 demonstrates substantial progress. Worker `teamwork_preview_worker_m3_it2` successfully remediated the 7 defects identified in Iteration 1:
- `SpecialWorkspaceBackdropPanel` was integrated into `LiveWindowManager` at WindowServer Level 2 with dim alpha 0.4.
- `OmniConfig.swift` TOML serialization eliminates rule multiplication across roundtrips, correctly serializes `effects.borderColor` and `niri.preset_column_widths`, scopes `windowrulev2` before `[[rules]]`, and disambiguates `criteria.tag` (`tag`) and `effects.tag` (`apply_tag`).
- `SpecialWorkspaceManager` synchronized `displayHostingSpecial` and purges destroyed windows from `previousFocusedNormalWindow`.
- Headless M1 SPI test assertions were relaxed for non-interactive environments.
- The project compiles with **0 warnings and 0 errors** under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

However, an independent adversarial review and empirical test run across the test suite revealed **two failing tests in `Milestone3BackdropAndLifecycleChallengerTests.swift`** caused by logic defects in `LiveWindowManager.swift`, plus a **concurrency/animation race condition during rapid scratchpad toggling**.

Therefore, the verdict is **REQUEST_CHANGES** with concrete, pinpointed remediations below.

---

## 2. Findings

### [Critical] Finding 1: Autoclose Inversion & Stuck Backdrop Panel on Window Destruction
- **What**: When the last window in an active special workspace is destroyed, `LiveWindowManager.handleWindowDestroyed(wid:animated:)` inverts the state machine by toggling the workspace back OPEN with 0 windows, and never orders out the backdrop panel.
- **Where**: `Sources/OmniCore/LiveWindowManager.swift:1029-1031`:
  ```swift
  // Handle special workspace membership
  if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
      _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
  }
  ```
- **Why**: 
  1. In `Sources/OmniCore/SpecialWorkspaceManager.swift:196-200`, `removeWindow(_:)` *already* performs autoclose by removing the workspace from `activeSpecialOnDisplay`.
  2. In `LiveWindowManager.swift:1030`, calling `specialWorkspaceManager.toggleSpecialWorkspace(...)` on an already-removed workspace hits Case 3 (Closed globally -> OPEN on current display), re-inserting it into `activeSpecialOnDisplay` with 0 windows!
  3. Furthermore, line 1030 bypasses `LiveWindowManager.toggleSpecialWorkspace` and calls `specialWorkspaceManager.toggleSpecialWorkspace` directly, so `closeBackdrop(displayID:)` is never invoked!
  4. This causes test failure in `Milestone3BackdropAndLifecycleChallengerTests.swift:179, 181`:
     - `wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil` fails (evaluates to `"special:scratch"`).
     - `panel?.isVisible == false` fails (remains visible).
- **Remediation**:
  In `LiveWindowManager.handleWindowDestroyed`:
  When `specialInfo.shouldClose` is true, do **not** call `specialWorkspaceManager.toggleSpecialWorkspace(...)`. Instead, dismiss the backdrop panel for `did`:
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

### [Critical] Finding 2: Missing Backdrop Geometry Update on Screen Parameters / Resolution Change
- **What**: When screen parameters change (e.g. resolution change, display bounds change, dock toggle), `LiveWindowManager.handleScreenParametersChanged` updates display tiling areas and layout, but fails to update the frame of active `backdropPanels[displayID]`.
- **Where**: `Sources/OmniCore/LiveWindowManager.swift:1110-1125`:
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
- **Why**: 
  Causes test failure in `Milestone3BackdropAndLifecycleChallengerTests.swift:202`:
  - `panel?.frame == newArea` fails (`panel?.frame` remains `(0.0, 32.0, 1920.0, 1048.0)` instead of `(0.0, 0.0, 2560.0, 1440.0)`).
  - In a real desktop environment, changing display resolution while a scratchpad is open leaves the dimming backdrop improperly sized, either clipping content or failing to cover the screen.
- **Remediation**:
  In `handleScreenParametersChanged`, retrieve the updated tiling area for `displayID` and update `backdropPanels[displayID]` on `@MainActor`:
  ```swift
  let updatedArea = displayTilingAreas[displayID] ?? newBounds
  #if canImport(AppKit)
  if let area = updatedArea {
      if Thread.isMainThread {
          MainActor.assumeIsolated {
              if let panel = backdropPanels[displayID] {
                  panel.setFrame(area, display: true)
              }
          }
      } else {
          Task { @MainActor [weak self] in
              self?.backdropPanels[displayID]?.setFrame(area, display: true)
          }
      }
  }
  #endif
  ```

---

### [Major] Finding 3: Stale Exit Settle Callback Causes Newly Reopened Scratchpad Windows to Vanish
- **What**: When a special workspace is closed, `LiveWindowManager.toggleSpecialWorkspace` starts an exit animation and registers an `onSettle` callback:
  ```swift
  physics.onSettle(wid: wid) { [weak self] settledWID in
      if let conn = self?.connection, conn.isActive {
          _ = try? conn.withTransaction(synchronous: false) { txn in
              txn.order(wid: settledWID, mode: .out)
              txn.setAlpha(wid: settledWID, alpha: 0.0)
          }
      }
  }
  ```
  If the user rapidly toggles the special workspace open again before the exit animation completes (~150-250ms), case `.open` executes, sets WindowServer state to `.above` and alpha 1.0, and starts an entrance animation.
  However:
  1. Case `.open` does **not** cancel or clear the pending `onSettle` callback for `wid`.
  2. `PhysicsEngine.animateWindow` does not clear `settleHandlers[wid]`.
  3. The registered `onSettle` closure does not check whether the window is currently supposed to be closed.
  4. When the entrance animation settles, `PhysicsEngine.step` executes the stale closure from `settleHandlers[wid]`, ordering the window out and setting alpha to 0.0!
- **Where**: `Sources/OmniCore/LiveWindowManager.swift:2313-2332, 2346-2370` and `Sources/OmniCore/PhysicsEngine.swift:174-213, 249-260`.
- **Why**: Under rapid toggling (e.g. double-tapping scratchpad toggle hotkey), the scratchpad window pops open, but the instant the spring completes its trajectory, the window abruptly disappears from screen.
- **Remediation**:
  Two-line defense:
  1. In `LiveWindowManager.toggleSpecialWorkspace` case `.open`:
     Before starting entrance animation, cancel any active animation or pending settle callbacks for `wid`:
     ```swift
     physics.cancelAnimation(wid: wid)
     ```
  2. In the `onSettle` closure of case `.close`:
     Verify that the window is still in a closed special workspace before ordering out:
     ```swift
     physics.onSettle(wid: wid) { [weak self] settledWID in
         guard let self = self else { return }
         // Only order out if window is still closed / not actively open in a special workspace
         let isCurrentlyActive: Bool = {
             self.lock.lock()
             defer { self.lock.unlock() }
             if let activeName = self.specialWorkspaceManager.isWindowInSpecialWorkspace(settledWID) {
                 return self.specialWorkspaceManager.displayHostingSpecial(activeName) != nil
             }
             return false
         }()
         guard !isCurrentlyActive else { return }
         if self.connection.isActive {
             _ = try? self.connection.withTransaction(synchronous: false) { txn in
                 txn.order(wid: settledWID, mode: .out)
                 txn.setAlpha(wid: settledWID, alpha: 0.0)
             }
         }
     }
     ```

---

## 3. Verified Claims

| Claim / Contract | Verification Method | Status | Notes |
|---|---|---|---|
| Zero AX Policy (no public AX / AppKit foreign window mutations) | AST & symbol search across `Sources/` | **PASS** | 0 public AXUIElement mutations in production paths. WindowServer transactions batch all geometry/stacking via `SLSTransaction`. `SpecialWorkspaceBackdropPanel` is OmniBlack's own dimming overlay. |
| Swift 6 Strict Concurrency | `swift build` and `swift build -c release` | **PASS** | Builds with 0 warnings, 0 errors under `.swiftLanguageMode(.v6)`. |
| TOML Parser Robustness (missing fields, unexpected types, malformed strings) | Unit & fuzzer suite in `Milestone3RulesAndScratchpadChallengerTests.swift` | **PASS** | 300 fuzzed inputs rejected cleanly; strongly typed `TOMLError` with exact line/column positions; nested tables up to 16 levels. |
| TOML Serialization Idempotency | Round-trip serialization tests | **PASS** | `windowrulev2` string rules preserve bounded counts; `effects.borderColor` and `niri.preset_column_widths` preserved; tag disambiguation eliminates duplicate key errors. |
| SpecialWorkspaceManager Thread Safety | `SpecialWorkspaceManagerTests.swift` & `testConcurrentScratchpadTogglesMultiDisplayStress` | **PASS** | All queries and mutations protected by `NSLock`. 20 concurrent tasks performing 80 toggles across 4 displays verified global exclusivity invariant. |
| Stale Focus Cleanup | `testRemoveWindowClearsPreviousFocusedNormalWindow` | **PASS** | Destroyed windows are purged from `previousFocusedNormalWindow`. |
| Empirical Challenger Suite | `swift test --filter Milestone3RulesAndScratchpadChallengerTests` | **PASS** | All 19 tests pass in 1.5s (throughput > 37,000 window evaluations/sec). |
| Full Test Suite | `swift test` across all targets | **FAIL** | 778/781 tests pass. 3 failures in `Milestone3BackdropAndLifecycleChallengerTests` due to Findings 1 & 2. |

---

## 4. Integrity Violation Check

- Hardcoded test results: None detected.
- Facade or dummy implementations: None detected. `SpecialWorkspaceManager`, `SpecialWorkspaceBackdropPanel`, `WindowRuleV2Engine`, and `OmniConfig` contain real, functional implementations.
- Verification outputs: Genuine execution outputs verified directly via terminal tool runs.
- **Integrity Status**: **CLEAN**.

---

## 5. Required Action Items for Worker Remediation

1. **Fix Autoclose Inversion (`LiveWindowManager.swift:1029-1031`)**:
   Do not call `specialWorkspaceManager.toggleSpecialWorkspace` when `specialInfo.shouldClose` is true. Instead, dispatch `closeBackdrop(displayID: did)` on `@MainActor`.
2. **Update Backdrop Frame on Screen Parameters Change (`LiveWindowManager.swift:1110-1125`)**:
   In `handleScreenParametersChanged`, update `backdropPanels[displayID]?.setFrame(newArea, display: true)` on `@MainActor`.
3. **Guard Against Settle Hook Race Conditions on Rapid Reopen (`LiveWindowManager.swift:2313-2370`)**:
   In `toggleSpecialWorkspace` `.open`, cancel active animations for `windowIDs`. In `.close`'s `onSettle`, verify the window is not currently active before committing `mode: .out` and `alpha: 0.0`.
4. **Verify Full Suite Pass**:
   Ensure `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` and `swift test --no-parallel` pass 100% (781/781 tests).
