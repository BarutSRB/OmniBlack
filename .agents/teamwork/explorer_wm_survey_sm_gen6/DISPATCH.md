## 2026-09-27T18:27:02Z

You are the Stage Manager Reverse Engineering Explorer (explorer_wm_survey_sm_gen6).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_sm_gen6/
The project root is: /Users/barut/OmniBlack
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

MANDATORY INSTRUCTIONS:
1. You MUST read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md before starting work.
2. Initialize your BRIEFING.md, progress.md, and DISPATCH.md in your working directory.
3. Investigate Stage Manager reverse engineering across:
   - `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
   - `/System/Library/PrivateFrameworks/WindowManager.framework`
   - `/System/Library/PrivateFrameworks/WindowManagement.framework`
   - `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`
   - Existing documentation in `/Users/barut/OmniBlack/docs/05_windowmanager/`
4. Use binary tools (`nm`, `otool`, `jtool2`, `class-dump`, `strings`, `dyld_info`, etc.) and system introspection:
   - Map out the end-to-end spatial layout model, inactive strip management, window grouping and staging state machines, thumbnail pile generation/projection, auto-hide thresholds, and safe area strut negotiation.
   - Enumerate all Objective-C classes, Swift types, protocols, selectors, and notifications (e.g. `StageManagerSpaceComponent`, `StageManagerWindowSetModelComponent`, `WMStage`, `WMClientWindowManager`, `StageManagerStripStageTransitionModifier`, `StageManagerPilePerspectiveDistanceComponent`).
   - Identify exact spring parameters, trackpad pressure decoding (`SLSEventRecordGetStagePressure` offsets), and safe area calculation rules.
   - Audit `docs/05_windowmanager/` files to identify any missing specifications, unverified placeholders, or needed reconciliations.
5. Write your comprehensive survey report to `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_sm_gen6/survey_report.md` and complete `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_sm_gen6/handoff.md`.
6. Send a completion message back to the orchestrator via send_message when finished.
