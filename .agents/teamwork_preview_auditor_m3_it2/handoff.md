# Handoff Report — Milestone M3 Forensic Integrity Audit (Iteration 2)

**Auditor**: `teamwork_preview_auditor_m3_it2`  
**Milestone**: M3 (Hyprland Dynamic Animations, Special Workspaces & Window Rules V2)  
**Date**: 2026-09-22T04:45:00Z  
**Verdict**: **INTEGRITY VIOLATION** (Work Product Rejected)  

---

## 1. Observation

### O1. Build and Static Concurrency Verification
- `swift build`: Passed in 0.51s with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).
- `swift build -c release`: Passed in 16.85s with 0 warnings and 0 errors.

### O2. API Selection Hierarchy & SLSTransaction Atomicity
- Grep across `Sources/` for public AX mutation calls (`AXUIElementSetAttributeValue`, `AXUIElementPerformAction`) returned zero matches in `Sources/OmniCore`. Public AX is utilized exclusively for event observation and read-only attribute queries (`kAXPositionAttribute`, `kAXSizeAttribute`).
- In `Sources/OmniBridge/OmniBridge.c`, `s_ax_mutation_count` tracks any calls to legacy AX mutation functions. Empirical execution of `RestrictedSPIParityTests` confirms `OmniBridge_GetAXMutationCount() == 0`.
- All window coordinate, scaling transform, alpha, level, and order modifications in `LiveWindowManager.swift` and `CompositorAnimationLoop.swift` execute within `WindowServerConnection.withTransaction` via `OmniBridge_TransactionCreate` and `OmniBridge_TransactionCommit`.

### O3. Test Suite Failures (Violating Acceptance Criteria)
Running `swift test --no-parallel` exited with **code 1**:
```text
✘ Test run with 781 tests in 80 suites failed after 29.494 seconds with 3 issues.
Note: Some test targets reported failures:
  - OmniCoreTests (Swift Testing)
```
Targeted run of `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` revealed 3 failing issues:
```text
◇ Suite "OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics" started.
◇ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" started.
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:179:9: Expectation failed: wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil
↳ Special workspace must be closed when its last window is destroyed
↳ wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil → false
↳   wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) → "special:scratch"
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:181:9: Expectation failed: panel?.isVisible == false
↳ Backdrop panel MUST be ordered out when special workspace autocloses on window destruction
↳ panel?.isVisible == false → false
↳   panel?.isVisible → true
✘ Test "BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state" failed after 0.020 seconds with 2 issues.
◇ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" started.
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" recorded an issue at Milestone3BackdropAndLifecycleChallengerTests.swift:202:9: Expectation failed: panel?.frame == newArea
↳ Backdrop panel frame must be updated when screen parameters / display tiling area changes
↳ panel?.frame == newArea → false
↳   panel?.frame → (0.0, 32.0, 1920.0, 1048.0)
↳   newArea → (0.0, 0.0, 2560.0, 1440.0)
✘ Test "BackdropCleanup: Screen parameters change updates backdrop panel geometry" failed after 0.004 seconds with 1 issue.
```

### O4. Code Analysis of Root Defect in `LiveWindowManager.swift`
In `Sources/OmniCore/LiveWindowManager.swift:1028-1032`:
```swift
// Handle special workspace membership
if let specialInfo = specialWorkspaceManager.removeWindow(wid), specialInfo.shouldClose {
    _ = specialWorkspaceManager.toggleSpecialWorkspace(name: specialInfo.specialName, on: did, currentlyFocused: nil)
}
```
In `Sources/OmniCore/SpecialWorkspaceManager.swift:195-202`:
`removeWindow` already deletes `name` from `activeSpecialOnDisplay` when `set.isEmpty`.
Calling `toggleSpecialWorkspace` when `activeSpecialOnDisplay` is already empty causes `SpecialWorkspaceManager` to treat it as Case 3 (open), re-activating `"special:scratch"`. `closeBackdrop(displayID: did)` is never called, leaving the Level 2 dimming backdrop permanently stuck on screen.

---

## 2. Logic Chain

1. **Acceptance Criteria Violation (Referencing O1, O3)**:
   - `ORIGINAL_REQUEST.md:315` explicitly mandates: `"All unit, integration, and challenger tests pass via swift test."`
   - The worker remediation handoff (`teamwork_preview_worker_m3_it2/handoff.md:81`) claimed: `"✔ Test run with 771 tests in 79 suites passed after 26.693 seconds."`
   - Empirical test execution of the actual repository test suite demonstrates that `swift test --no-parallel` exits with status code 1 and fails 3 issues in `Milestone3BackdropAndLifecycleChallengerTests`.
   - By definition of forensic auditing rules, failing repository test suites constitute a hard integrity violation requiring rejection.
2. **Defective Backdrop Panel Integration (Referencing O3, O4)**:
   - The user request specified that `SpecialWorkspaceBackdropPanel` must be genuinely utilized and not a facade.
   - While manual `.open`, `.close`, and `.migrate` methods wire the backdrop, the window lifecycle path for window destruction inverts the autoclose logic, re-activating the special workspace and permanently orphaning the Level 2 backdrop on screen.
   - Screen parameter changes (`handleScreenParametersChanged`) fail to update active backdrop panel frames.
   - Therefore, `SpecialWorkspaceBackdropPanel` is not fully or correctly integrated into the desktop lifecycle.
3. **Verdict Deduction**:
   - Because the test suite fails and the backdrop lifecycle is broken, the required verdict is **INTEGRITY VIOLATION**.

---

## 3. Caveats

- **API Selection Hierarchy and Atomic Batching**: Verified to be 100% compliant. No AX mutations exist in production paths, and all window transformations are atomically batched.
- **TOML Serialization Fixes from Iteration 1**: The worker's remediation of TOML tag disambiguation (`tag` vs `apply_tag`), `border_color` serialization, and rule multiplication prevention was verified to be robust and clean (22/22 tests passing in `Milestone3RulesAndScratchpadChallengerTests`).
- The violation is strictly isolated to the 2 backdrop lifecycle defects in `LiveWindowManager.swift`.

---

## 4. Conclusion

**Verdict**: **INTEGRITY VIOLATION** (Work product is REJECTED).

Actionable items for the worker:
1. In `Sources/OmniCore/LiveWindowManager.swift:1028-1034`, when `specialInfo.shouldClose` is true, remove the call to `toggleSpecialWorkspace` and call `closeBackdrop(displayID: did)` on `@MainActor`.
2. In `Sources/OmniCore/LiveWindowManager.swift:634-640` and/or `handleScreenParametersChanged`, update `backdropPanels[displayID]?.setFrame(area, display: true)` on `@MainActor`.
3. Verify that `swift test --filter Milestone3BackdropAndLifecycleChallengerTests` passes with 0 failures and full test suite passes with 0 failures.

---

## 5. Verification Method

To independently verify this verdict:

1. Run the failing challenger test suite:
   ```bash
   swift test --filter Milestone3BackdropAndLifecycleChallengerTests
   ```
   Confirm that 2 tests fail with 3 issues.

2. Run the repository test suite:
   ```bash
   swift test --no-parallel
   ```
   Confirm that the test run fails with exit code 1.

3. Inspect `audit_report.md`:
   ```bash
   cat /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m3_it2/audit_report.md
   ```

4. Invalidation condition: If the worker removes `toggleSpecialWorkspace` on autoclose, calls `closeBackdrop`, updates backdrop frames on screen parameter changes, and `swift test --no-parallel` passes with 0 failures across all 781 tests, the verdict will become CLEAN.
