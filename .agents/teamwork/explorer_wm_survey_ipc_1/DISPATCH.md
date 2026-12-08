# DISPATCH for explorer_wm_survey_ipc_1

You are explorer_wm_survey_ipc_1, a read-only exploration agent (teamwork_preview_explorer).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1
Your parent is: teamwork_preview_orchestrator_4 (conversation ID: 4217235b-c413-49fe-898b-edc142c80e14)
Authoritative request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z)

Objective:
Reverse engineer the Mach IPC wire protocols, MIG routines, message structures, and transaction systems:
- com.apple.dock.server MIG routines, subsystem base, routine IDs, request/reply message layouts, field offsets, types, and port descriptors.
- SLSTransaction batching protocols, commit mechanisms, surface presentation protocols, and space management wire protocols.
- Document exact C struct definitions, Mach port passing mechanics, and clean-room external compositor interface definitions.
Identify all expansions needed for docs/02_mach_ipc/ and C headers in Sources/OmniBridge/include/.

Output:
Write your findings to /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/survey_ipc_report.md and provide a structured handoff.md in your working directory.
Send a completion message back to parent when done.

## 2026-09-26T03:18:34Z
<USER_REQUEST>
You are explorer_wm_survey_ipc_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1
Your task assignment is in: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/DISPATCH.md
Your authoritative user request is at: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (MUST read this first, specifically under the header ## 2026-09-26T03:15:59Z).

Tasks:
1. Reverse engineer the Mach IPC wire protocols, MIG routines, message structures, and transaction systems:
   - com.apple.dock.server MIG routines, subsystem base IDs, message request/reply structs, field offsets, types, and port descriptors.
   - SLSTransaction batching protocols (begin, commit, synchronize, presentation tokens).
   - Space management and surface presentation protocols between Dock, WindowServer, and WindowManager.
2. Document exact C struct definitions, Mach message header layouts, complex descriptors, and port passing semantics.
3. Identify exact expansions needed for docs/02_mach_ipc/ and C headers in Sources/OmniBridge/include/.
4. Write your comprehensive report to /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/survey_ipc_report.md and create a self-contained handoff.md in your working directory.
5. When done, call send_message to report completion to parent (4217235b-c413-49fe-898b-edc142c80e14).
</USER_REQUEST>
