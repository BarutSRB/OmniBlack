## 2026-09-18T10:24:48Z

You are teamwork_preview_explorer_survey_3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Also examine the prior audit reports:
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_1/MASTER_VERIFICATION_REPORT.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_1/forensic_audit_report.md
- /Users/barut/OmniBlack/Sources/OmniCore/DwindleLayoutEngine.swift
- /Users/barut/OmniBlack/Sources/OmniCore/DwindleTree.swift
- /Users/barut/OmniCore/OverviewLayoutEngine.swift (or Sources/OmniCore/OverviewLayoutEngine.swift)
- /Users/barut/OmniBlack/Sources/OmniCore/WatchdogSupervisor.swift
- /Users/barut/OmniBlack/Sources/omniblackd/main.swift

Your Mission:
Conduct an exhaustive technical survey and implementation plan for Requirements R1, R4, and R5:
1. Requirement R1 (Daemon Tiling Loop & Live Window Management):
   - Investigate how omniblackd/main.swift can instantiate and drive DwindleLayoutEngine on real windows.
   - Determine how to discover existing windows on launch via CGWindowListCopyWindowInfo and filter out non-manageable windows (desktop, status bar, docks, system dialogs).
   - Determine the live event mechanism to capture window creation, destruction, focus changes, and display bounds changes (e.g. CGEventTap, NSWorkspace notifications, SkyLight notifications like SLSRegisterWindowNotification or display change notifications).
   - Detail how applyLayout dispatches atomic SLSTransaction batches with PhysicsEngine animation to actual WindowServer windows.
2. Requirement R4 (Production Mission Control Overview Integration):
   - Examine how to eliminate the static 4-fake-window demo and exit(0) in omniblackd/main.swift.
   - Connect OverviewLayoutEngine to live active windows across spaces.
   - Design interactive window selection (via click / key / gesture release) to exit overview and focus the selected window.
3. Requirement R5 (Watchdog Exponential Backoff & Fault Resilience):
   - Inspect WatchdogSupervisor.swift restart loop (lines 334–352).
   - Design exponential backoff: 1s -> 2s -> 4s -> 8s (capped at maxDelay) before triggering Dock.app fallback.
   - Wire dead-name port deallocation logic on unexpected daemon termination.

Deliverable:
Write your comprehensive survey report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md and handoff.md.
Then send a message to parent with the summary and path.
