# DISPATCH for challenger_wm_mig_demux_empirics_1

## 2026-09-26T03:50:32Z

You are challenger_wm_mig_demux_empirics_1, an adversarial code-executing verifier (teamwork_preview_challenger).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/challenger_wm_mig_demux_empirics_1
Your parent is: teamwork_preview_orchestrator_4 (conversation ID: 4217235b-c413-49fe-898b-edc142c80e14)
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z)
Authoritative scope document: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_4/SCOPE.md

Tasks:
1. Write and run an empirical test harness against `OmniBridge_DockMachDemux`:
   - Send requests for active routines (e.g., 96519 GetRectAndOrientation, 96518 GetContainerRect, 96520 GetBooleanPreference, 96526 GetOrientationPreference, 96528 GetWorkspacesKeyBindings, 96533 GetWorkspacesCountPreference).
   - Verify reply message header size, IDs (`req->msgh_id + 100`), return codes, and payload formatting.
   - Send requests for deprecated routines (96502, 96503, 96510, 96513, 96514, 96532, 96534–96537, 96551) and verify they return `MIG_BAD_ID` (-303).
   - Test client notification port registration (routine 96519) and push notification dispatch (`OmniBridge_SendDockGeometryNotification`).
2. Verify byte sizes, alignments, and no buffer overflows or undefined behavior.
3. Record confirmation of correctness (APPROVE or REJECT) in handoff.md and send message to parent.
