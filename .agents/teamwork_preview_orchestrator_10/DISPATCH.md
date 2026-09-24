# Dispatch: teamwork_preview_orchestrator_10

Resume work at /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_10.
Read handoff.md, BRIEFING.md, ORIGINAL_REQUEST.md, DISPATCH.md, and progress.md at /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_9 for current state.
Your parent is ff9ab906-f836-4a57-8a81-6bdcdd53ad02 — use this ID for all escalation and status reporting (send_message).

Authoritative User Request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§## 2026-09-22T03:40:31Z)
Project Roadmap: /Users/barut/OmniBlack/PROJECT.md
Priority Reference Documentation: /Users/barut/OmniBlack/docs/macosspacesrev/
Predecessor Soft Handoff: /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_9/handoff.md

Immediate Mission:
1. Execute Milestone M3 Iteration 2 (addressing Reviewer 2 & Challenger 2 findings):
   - Wire `SpecialWorkspaceBackdropPanel` (level 2 dimming) in `LiveWindowManager.toggleSpecialWorkspace`.
   - Fix `OmniConfig.swift` TOML serialization: prevent string rule duplication into table rules, disambiguate criteria vs effects `tag`, serialize `effects.borderColor` and `niri.presetColumnWidths`, scope `windowrulev2` before `[[rules]]`.
   - Fix `SpecialWorkspaceManager.displayHostingSpecial` locking and stale focus cleanup.
   - Update M1 test assertions in `RestrictedSPIParityTests` and `Milestone1NegativeBoundaryChallengerTests` for headless return codes.
   - Verify M3 gate passes (Reviewer 2, Challenger 2, Auditor).
2. Execute Milestone M4: CLI & IPC Integration (Features 17, 18).
3. Execute Milestone M5: Comprehensive Verification & Acceptance Suite (Feature 19).
4. Send final victory report to parent (Sentinel).
