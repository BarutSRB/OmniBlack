## 2026-09-18T10:24:48Z

You are teamwork_preview_explorer_survey_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_1/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Also examine the prior audit reports:
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_1/MASTER_VERIFICATION_REPORT.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_1/forensic_audit_report.md
- /Users/barut/OmniBlack/docs/02_mach_ipc/
- /Users/barut/OmniBlack/Sources/OmniBridge/OmniBridge.c
- /Users/barut/OmniBridge/include/OmniBridge.h
- /Users/barut/OmniBlack/Sources/OmniCore/MachDockServer.swift

Your Mission:
Conduct an exhaustive technical survey and implementation plan for Requirement R2 (Replace Mach IPC Dummy Stubs with Real Dispatches):
1. In Sources/OmniBridge/OmniBridge.c, inspect the current OmniBridge_DockMachDemux and the 51 dummy-stubbed routines.
2. Determine exact MIG request and reply C struct layouts for:
   - 96501 (BounceAppTile)
   - 96507 / 96508 (MinimizeWindowWithTitle): inspect how window ID is encoded, determine payload size and fields, and how to invoke OmniBlack's tiling minimize callback.
   - 96509 (RestoreWindowWithOrder): inspect how window ID and order are encoded, and how to restore minimized window into active workspace tree.
   - 96547 / 96548 (Get/SetDesktopForDisplayAndSpace): inspect expected request/reply format, how DesktopShellManager can provide/store desktop info.
3. Determine how to implement active MIG request logging (e.g. os_log / telemetry / console) without breaking real-time performance.
4. Detail the C-to-Swift callback bridge signatures in OmniBridge.h / OmniBridge.c and how MachDockServer or DwindleLayoutEngine will receive these events.

Deliverable:
Write your comprehensive survey report to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_1/survey_mach_ipc.md and handoff.md.
Then send a message to parent with the summary and path.
