# Handoff Report — Milestone M3 Remediation Review (Iteration 2)

**Agent**: `teamwork_preview_reviewer_m3_it2_1`  
**Roles**: Reviewer & Adversarial Critic  
**Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:45:00Z  
**Verdict**: **REQUEST_CHANGES**  

---

## 1. Observation

### O1. Builds and Concurrency
- `swift build`: Passed in 0.51s with 0 warnings and 0 errors.
- `swift build -c release`: Passed in 16.55s with 0 warnings and 0 errors.
- `swift build -Xswiftc -warnings-as-errors`: Passed in 2.98s with 0 warnings and 0 errors.
- Both production and test targets enforce `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.

### O2. Targeted Test Suites Pass Cleanly
- `swift test --filter SpecialWorkspaceManagerTests`: 10/10 tests passed (0.061s).
- `swift test --filter Milestone3RulesAndScratchpadChallengerTests`: 22/22 tests passed (1.563s).
- `swift test --filter Milestone3AnimationChallengerTests`: 13/13 tests passed (0.742s).
- `swift test --filter RestrictedSPIParityTests --filter Milestone1NegativeBoundaryChallengerTests`: 35/35 tests passed (0.434s).

### O3. Failing Test Suite Discovered During Full Test Run
- Full test suite run (`swift test`) revealed 3 failing issues in `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`:
  ```text
  ✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
  ↳ Special workspace must be closed when its last window is destroyed
  ↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false ("special:scratch")
  ✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
  ↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
  ↳ panel?.isVisible == false → false
  ✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
  ↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
  ↳ panel?.frame == newArea → false ((0.0, 32.0, 1920.0, 1048.0) vs (0.0, 0.0, 2560.0, 1440.0))
  ```

### O4. Code Analysis of the Root Causes in `LiveWindowManager.swift`
1. In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
   ```swift
   // Handle special workspace membership
   if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
       _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
   }
   ```
   `specialWorkspaceManager.removeWindow` (lines 195–201) already deletes `name` from `activeSpecialOnDisplay`. Therefore, calling `toggleSpecialWorkspace` executes Case 3 ("Closed globally -> OPEN on current display"), re-opening the special workspace. Additionally, `closeBackdrop(displayID: did)` is never called, leaving the backdrop panel visible.
2. In `Sources/OmniCore/LiveWindowManager.swift:634–640` (`setDisplayTilingArea`) & lines 1110–1125 (`handleScreenParametersChanged`):
   When display tiling area bounds change, `backdropPanels[displayID]` frame is not updated to match the new area.

---

## 2. Logic Chain

1. **Successful Remediations Verified (Referencing O1, O2)**:
   - `OmniConfig.swift` TOML serialization roundtrip idempotency is fixed: string rules in `rules.windowRuleV2Strings` are excluded from `[[rules.v2]]` tables (line 2087), preventing rule multiplication.
   - `preset_column_widths` and `border_color` are properly serialized and decoded.
   - Tag disambiguation (`criteria.tag` as `tag`, `effects.tag` as `apply_tag`) eliminates duplicate key collisions and prevents phantom criteria tags.
   - `SpecialWorkspaceManager.displayHostingSpecial` is synchronized with `lock`.
   - `SpecialWorkspaceManager.removeWindow` purges destroyed window IDs from `previousFocusedNormalWindow`.
   - `SpecialWorkspaceBackdropPanel` has `canBecomeKey = false`, `canBecomeMain = false`, and `.nonactivatingPanel`, preventing key focus theft.
2. **Defects Invalidate Completion (Referencing O3, O4)**:
   - In accordance with our reviewer & critic role, work cannot be approved when test suites fail and genuine architectural defects exist.
   - When a user closes the last window of a scratchpad, the scratchpad must close and the backdrop must disappear. Under the current implementation, destroying the window re-activates the workspace and leaves the backdrop dimming panel permanently stuck on screen.
   - Resizing or changing display resolution leaves backdrop panels at stale dimensions.
3. **Conclusion Supported**:
   - Because 3 tests fail in `Milestone3BackdropAndLifecycleChallengerTests.swift` due to verifiable logic bugs in `LiveWindowManager.swift`, the verdict must be `REQUEST_CHANGES`.

---

## 3. Caveats

- All other 778 tests across 79 suites pass cleanly.
- The required remediations from Iteration 1 (TOML idempotency, tag disambiguation, lock synchronization, M1 headless test returns) were implemented correctly; only the window destruction autoclose wiring and backdrop resize in `LiveWindowManager` remain defective.

---

## 4. Conclusion

**Verdict**: **REQUEST_CHANGES**

Required fixes for the worker:
1. In `Sources/OmniCore/LiveWindowManager.swift:1028-1032` (`handleWindowDestroyed`):
   When `let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose`:
   - Remove the call to `_ = specialWorkspaceManager.toggleSpecialWorkspace(...)`.
   - Call `closeBackdrop(displayID: did)` on `@MainActor`.
2. In `Sources/OmniCore/LiveWindowManager.swift:634–640` (`setDisplayTilingArea`):
   - Update `backdropPanels[displayID]?.setFrame(area, display: true)` on `@MainActor`.
3. Verify that `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` passes with 0 failures.

---

## 5. Verification Method

To independently reproduce the findings and verify the fixes:

1. **Run Failing Challenger Suite**:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   Current Result: 2 tests fail with 3 issues (`testAutocloseOnWindowDestructionCleansUpBackdrop` and `testScreenParametersChangedUpdatesBackdropPanelFrame`).
   Expected Result after fix: All 7 tests pass.

2. **Verify Targeted M3 Suites**:
   ```bash
   swift test --filter SpecialWorkspaceManagerTests
   swift test --filter Milestone3RulesAndScratchpadChallengerTests
   swift test --filter Milestone3AnimationChallengerTests
   ```

3. **Verify Full Build and Strict Concurrency**:
   ```bash
   swift build -Xswiftc -warnings-as-errors
   swift build -c release
   ```
