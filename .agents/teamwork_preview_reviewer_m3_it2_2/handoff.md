# Handoff Report — Milestone M3 Iteration 2 Review

**Agent**: `teamwork_preview_reviewer_m3_it2_2`  
**Role**: Reviewer / Adversarial Critic  
**Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:43:30Z  
**Verdict**: **REQUEST_CHANGES**  

---

## 1. Observation

### O1. Compilation & Strict Concurrency Checks
- `swift build`:
  ```text
  Building for debugging...
  Build complete! (0.36 secs.)
  ```
  Result: 0 warnings, 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)` / `-strict-concurrency=complete`).
- `swift build -c release`:
  ```text
  Build complete!
  ```
  Result: 0 warnings, 0 errors.

### O2. Targeted Unit & Challenger Test Execution
- `swift test --filter SpecialWorkspaceManagerTests`:
  ```text
  ✔ Suite "OmniCore M3: SpecialWorkspaceManager Suite" passed after 0.065 seconds.
  ✔ Test run with 10 tests in 1 suite passed after 0.065 seconds.
  ```
- `swift test --filter Milestone3RulesAndScratchpadChallengerTests`:
  ```text
  ✔ Suite "Milestone M3 Challenger: Rules, Scratchpad & TOML Deep Stress" passed after 1.528 seconds.
  ✔ Test run with 19 tests in 1 suite passed after 1.528 seconds.
  ```

### O3. Test Failures in Challenger Test Suite
- `swift test --filter Milestone3BackdropAndLifecycleChallengerTests`:
  ```text
  ✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
  ↳ Special workspace must be closed when its last window is destroyed
  ↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false
  ↳   wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) → "special:scratch"

  ✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
  ↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
  ↳ panel?.isVisible == false → false

  ✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
  ↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
  ↳ panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
  ↳ newArea → (0.0, 0.0, 2560.0, 1440.0)

  ✘ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" failed after 2.855 seconds with 3 issues.
  ```

### O4. Code-Level Inspection of Defect Call Sites
- In `Sources/OmniCore/LiveWindowManager.swift:1028-1031`:
  ```swift
  // Handle special workspace membership
  if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
      _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
  }
  ```
- In `Sources/OmniCore/SpecialWorkspaceManager.swift:196-201`:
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
- In `Sources/OmniCore/LiveWindowManager.swift:1110-1125`:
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
- In `Sources/OmniCore/LiveWindowManager.swift:2313-2332, 2362-2370` and `Sources/OmniCore/PhysicsEngine.swift:183-210`:
  Case `.open` starts an entrance animation without clearing pending settle callbacks for `wid`. An in-flight exit callback registered in `.close` lingers in `settleHandlers[wid]` and orders the newly opened window out (`mode: .out`, `alpha: 0.0`) when the entrance spring settles.

---

## 2. Logic Chain

1. **Autoclose Inversion (Referencing O3, O4)**:
   - When a window is destroyed, `LiveWindowManager.handleWindowDestroyed` invokes `specialWorkspaceManager.removeWindow(wid)`.
   - `SpecialWorkspaceManager.removeWindow` detects `set.isEmpty`, removes the special workspace name from `activeSpecialOnDisplay`, and returns `shouldClose: true`.
   - `LiveWindowManager` then immediately calls `specialWorkspaceManager.toggleSpecialWorkspace(...)`. Because the workspace is already absent from `activeSpecialOnDisplay`, `toggleSpecialWorkspace` interprets this as a request to OPEN the workspace on display `did`.
   - `toggleSpecialWorkspace` re-inserts the workspace into `activeSpecialOnDisplay` with 0 windows and returns `.open`.
   - Because `LiveWindowManager` directly called `specialWorkspaceManager.toggleSpecialWorkspace` rather than its own coordinator method, `closeBackdrop` is never called.
   - Consequently, `activeSpecialWorkspace(for: 1)` remains `"special:scratch"`, and `panel?.isVisible` remains `true`.
2. **Missing Backdrop Frame Update on Screen Parameters Change (Referencing O3, O4)**:
   - When screen resolution or usable bounds change, `handleScreenParametersChanged` updates `displayTilingAreas[displayID]` and retiles managed windows.
   - However, it never references `backdropPanels[displayID]`. The backdrop panel continues to hold its initial frame, violating full-screen dimming coverage.
3. **Rapid Scratchpad Toggle Race Condition (Referencing O4)**:
   - Closing a scratchpad attaches an `onSettle` callback to `physicsEngine` for `wid`.
   - Re-opening before equilibrium begins entrance trajectory via `animateWindow`.
   - Because `animateWindow` does not clear `settleHandlers[wid]` and `case .open` does not cancel prior animations, the old exit closure fires upon entrance settlement, committing `txn.order(wid: wid, mode: .out)` and causing the window to disappear.

---

## 3. Caveats

- In headless CI environments, `CGDirectDisplayID` displays are virtual/software-driven, so WindowServer hardware composition tests rely on `WindowServerConnection.current` and mock display tiling bounds.
- All other 78 repository test suites pass without regression.

---

## 4. Conclusion

Milestone M3 Iteration 2 has achieved major architectural milestones (zero AX violations, Swift 6 strict concurrency, TOML idempotency, Level 2 backdrop integration). However, due to 2 concrete test failures in `Milestone3BackdropAndLifecycleChallengerTests.swift` and the rapid scratchpad re-entrancy race condition, the verdict is:

**REQUEST_CHANGES**

### Actionable Remediation Steps for Worker:
1. In `Sources/OmniCore/LiveWindowManager.swift:1029-1031`, replace the call to `toggleSpecialWorkspace` with a direct call to `closeBackdrop(displayID: did)` on `@MainActor`.
2. In `Sources/OmniCore/LiveWindowManager.swift:1110-1125`, add frame synchronization for `backdropPanels[displayID]` matching the updated display tiling area.
3. In `Sources/OmniCore/LiveWindowManager.swift:2313-2332`, invoke `physics.cancelAnimation(wid: wid)` in `.open`, and add a state check in the `.close` settle closure before committing `mode: .out`.
4. Run `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` and verify all tests pass.

---

## 5. Verification Method

To verify these findings and subsequent remediation:

1. **Targeted Failure Verification**:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   Current state: Fails with 3 issues (autoclose state, backdrop visibility, screen parameter frame).
   Expected after remediation: All 7 tests pass.

2. **Milestone M3 Unit & Challenger Suites**:
   ```bash
   swift test --filter SpecialWorkspaceManagerTests
   swift test --filter Milestone3RulesAndScratchpadChallengerTests
   ```
   Expected: All 29 tests pass.

3. **Full Suite Execution**:
   ```bash
   swift test --no-parallel
   ```
   Expected: 781/781 tests pass across 80 suites.
