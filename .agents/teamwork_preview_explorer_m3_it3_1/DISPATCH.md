## 2026-09-22T04:47:39Z

You are teamwork_preview_explorer_m3_it3_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_1
Authoritative user request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
Authoritative feature roadmap: /Users/barut/OmniBlack/PROJECT.md
Forensic Auditor Full Evidence Report: /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m3_it2/audit_report.md and /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_m3_it2/handoff.md
Challenger 1 Full Report & Test Harness: /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m3_it2_1/handoff.md and Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift
Reviewer 1 Report: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_it2_1/handoff.md
Reviewer 2 Report: /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m3_it2_2/handoff.md
Gate Status: /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_9/GATE_STATUS.md

Task:
Perform a deep-dive investigation into the scratchpad window destruction lifecycle defect in Sources/OmniCore/LiveWindowManager.swift and Sources/OmniCore/SpecialWorkspaceManager.swift:
1. Examine why `handleWindowDestroyed` currently calls `toggleSpecialWorkspace` when `specialInfo.shouldClose` is true, causing `SpecialWorkspaceManager` to treat it as .open (Case 3) because `removeWindow` already cleared the active state.
2. Formulate the exact fix:
   - When `specialInfo.shouldClose` is true, do NOT call `toggleSpecialWorkspace`.
   - Call `closeBackdrop(displayID: did)` on `@MainActor`.
   - Properly restore focus to `specialWorkspaceManager.previousNormalWindow(on: did)`.
3. Verify that `activeSpecialWorkspace(for: did)` returns nil and `backdropPanels[did]?.isVisible` is false after the last window is destroyed.
4. Write your findings to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_1/analysis.md and /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_1/handoff.md.
5. Send a brief message to parent pointing to your handoff report.
