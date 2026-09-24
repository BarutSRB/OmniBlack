# Forensic Audit Report — Milestone M3 Remediation (Iteration 2)

**Work Product**: Milestone M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Profile**: General Project  
**Integrity Mode**: Development (per `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`)  
**Auditor**: `teamwork_preview_auditor_m3_it2`  
**Date**: 2026-09-22T04:45:00Z  
**Verdict**: **INTEGRITY VIOLATION**

---

## Executive Summary

A comprehensive forensic audit was conducted across `Sources/OmniCore/`, `Sources/OmniBridge/`, `Sources/OmniUI/`, `Sources/omniblackd/`, and `Tests/OmniCoreTests/` to verify code authenticity, zero-stub enforcement, API Selection Hierarchy compliance, WindowServer transaction atomicity, Swift 6 strict concurrency, and empirical test suite execution.

The codebase successfully adheres to the API Selection Hierarchy (100% zero public `AXUIElement` or `AppKit` mutations on managed windows) and enforces atomic batching via `SLSTransaction`. Furthermore, debug and release builds compile cleanly with zero warnings under Swift 6 strict concurrency.

However, an **INTEGRITY VIOLATION** is declared due to failure of Acceptance Criteria R5 / Acceptance Criteria (lines 307, 315 in `ORIGINAL_REQUEST.md: "All unit, integration, and challenger tests pass via swift test"`) and an incomplete/defective lifecycle implementation of `SpecialWorkspaceBackdropPanel`:
1. **Repository Test Failure**: Running `swift test --no-parallel` fails with exit code 1, reporting 3 test issues in `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`.
2. **Backdrop Panel Autoclose Inversion & Leak**: In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`, when the final window in a special workspace is destroyed, `LiveWindowManager` invokes `toggleSpecialWorkspace` instead of dismissing the workspace. Because `SpecialWorkspaceManager.removeWindow` already purged the workspace from active mappings, `toggleSpecialWorkspace` inverts the logic, re-activating the special workspace and never dismissing the `SpecialWorkspaceBackdropPanel`. As a result, the Level 2 dimming backdrop remains permanently stuck on screen after all windows have closed.
3. **Screen Parameter Desynchronization**: In `Sources/OmniCore/LiveWindowManager.swift:634-640` and `1110-1125`, screen parameter changes do not resize or reposition active backdrop panels.

---

## Phase Results

| # | Check Item | Status | Details |
|---|------------|--------|---------|
| 1 | **Dummy / Stub / Facade Scan** | **FAIL** | Source scan found no mock returns, but `SpecialWorkspaceBackdropPanel` contains defective lifecycle wiring in window destruction and screen reconfiguration paths, leaking backdrop panels. |
| 2 | **API Selection Hierarchy (AGENTS.md)** | **PASS** | 100% zero public `AXUIElement` or `AppKit` window mutations in production paths. Window manipulation strictly uses private/restricted SPIs (`SLSMoveWindow`, `SLSMoveWindowWithGroup`, `SLSTransactionSetWindowLockedBounds`, `_SLPSSetFrontProcessWithOptions`, `SLSSpaceSetFrontPSN`). |
| 3 | **WindowServer Atomic Batching** | **PASS** | All visual transforms, geometry, alpha, levels, and ordering are enclosed within `withTransaction` using `OmniBridge_TransactionCreate` and `OmniBridge_TransactionCommit`. |
| 4 | **Swift 6 Strict Concurrency & Build** | **PASS** | `swift build` and `swift build -c release` pass with 0 warnings and 0 errors under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. |
| 5 | **Empirical Test Suite & Acceptance Criteria** | **FAIL** | `swift test --no-parallel` failed with exit code 1 (3 issues in `Milestone3BackdropAndLifecycleChallengerTests`). Violates `ORIGINAL_REQUEST.md:315`. |

---

## Detailed Findings & Evidence

### Finding 1: Autoclose Inversion Leaking Level 2 Dimming Backdrop

#### Location
- `Sources/OmniCore/LiveWindowManager.swift:1028-1032`
- `Sources/OmniCore/SpecialWorkspaceManager.swift:195-202`

#### Defect Analysis
In `Sources/OmniCore/SpecialWorkspaceManager.swift:195-202`:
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
When the last window is removed, `SpecialWorkspaceManager` removes the entry from `activeSpecialOnDisplay`.

In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
```swift
// Handle special workspace membership
if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
}
```
`LiveWindowManager.handleWindowDestroyed` receives `shouldClose == true` and invokes `toggleSpecialWorkspace`.
Because `activeSpecialOnDisplay[did]` was already removed by `removeWindow`, `toggleSpecialWorkspace` treats this as Case 3 ("Closed globally -> OPEN on current display"), resetting `activeSpecialOnDisplay[did] = "special:<name>"`.
Furthermore, `closeBackdrop(displayID: did)` is never called.

#### Empirical Failure Output
From running `swift test --filter Milestone3BackdropAndLifecycleChallengerTests`:
```text
◇ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" started.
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
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" failed after 0.020 seconds with 2 issues.
```

---

### Finding 2: Screen Parameters Change Fails to Update Backdrop Panel Geometry

#### Location
- `Sources/OmniCore/LiveWindowManager.swift:634-640` (`setDisplayTilingArea`)
- `Sources/OmniCore/LiveWindowManager.swift:1110-1125` (`handleScreenParametersChanged`)

#### Defect Analysis
When display resolution, dock, or menu bar bounds change, `handleScreenParametersChanged` updates `displayTilingAreas` and calls `applyLayoutToDisplay`. However, it never updates the frame of `backdropPanels[displayID]`. The backdrop panel remains frozen at its initial geometry, failing to cover the new screen area.

#### Empirical Failure Output
From running `swift test --filter Milestone3BackdropAndLifecycleChallengerTests`:
```text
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
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" failed after 0.004 seconds with 1 issue.
```

---

### Finding 3: Full Test Suite Exit Code 1

#### Command
`swift test --no-parallel`

#### Verbatim Result
```text
✘ Test run with 781 tests in 80 suites failed after 29.494 seconds with 3 issues.
Note: Some test targets reported failures:
  - OmniCoreTests (Swift Testing)
```
Command exited with code 1.
This contradicts the worker's completion claim in `.agents/teamwork_preview_worker_m3_it2/handoff.md:81` (`✔ Test run with 771 tests in 79 suites passed after 26.693 seconds`) and violates the acceptance criteria in `ORIGINAL_REQUEST.md:315`.

---

## Verified Clean Subsystems

For complete forensic transparency, the following subsystems were thoroughly checked and found completely CLEAN:
1. **API Selection Hierarchy**:
   - `OmniBridge_GetAXMutationCount()` verified across layout tests: exactly 0.
   - Zero `AXUIElementSetAttributeValue` or `AXUIElementPerformAction` in `Sources/OmniCore/`.
   - Process fronting strictly uses `OmniBridge_SetFrontProcessWithOptions` and `OmniBridge_SetSpaceFrontPSN`.
2. **Transaction Atomicity**:
   - `WindowServerConnection.withTransaction` enforces atomicity via `SLSTransaction` (`OmniBridge_TransactionCreate` / `OmniBridge_TransactionCommit`).
   - Hardware scaling downscale and resting transforms commit atomically via `setRestingFrame` / `setVisualFrame`.
3. **Swift 6 Strict Concurrency**:
   - Clean compilation under `-strict-concurrency=complete` and `.swiftLanguageMode(.v6)`.
   - 0 warnings in `swift build` and `swift build -c release`.
4. **Remediated Serialization & Parsing**:
   - 15 consecutive serialization/decode roundtrips in `Milestone3RulesAndScratchpadChallengerTests` show zero rule multiplication.
   - Tag disambiguation (`criteria.tag` as `tag`, `effects.tag` as `apply_tag`) functioning correctly.
   - Thread-safe `displayHostingSpecial` and stale focus pointer purges verified.

---

## Actionable Remediation Instructions for Worker

1. **Fix Scratchpad Autoclose on Window Destruction**:
   In `Sources/OmniCore/LiveWindowManager.swift:1028-1034`:
   ```swift
   if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
       // DO NOT call specialWorkspaceManager.toggleSpecialWorkspace! It was already closed by removeWindow.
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
2. **Fix Screen Parameter Resize of Backdrop Panel**:
   In `Sources/OmniCore/LiveWindowManager.swift:634-640` (`setDisplayTilingArea`) or `handleScreenParametersChanged`:
   ```swift
   #if canImport(AppKit)
   if Thread.isMainThread {
       MainActor.assumeIsolated {
           if let panel = backdropPanels[displayID], panel.isVisible {
               panel.setFrame(area, display: true)
           }
       }
   } else {
       Task { @MainActor [weak self] in
           if let panel = self?.backdropPanels[displayID], panel.isVisible {
               panel.setFrame(area, display: true)
           }
       }
   }
   #endif
   ```
3. **Empirically Validate**:
   Execute `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` and ensure all 7 tests pass.
   Execute `swift test --no-parallel` and ensure all 781 tests pass with 0 failures.

---

## Conclusion

**Final Verdict**: **INTEGRITY VIOLATION**  
The work product is **REJECTED** pending worker remediation of Findings 1 and 2.
