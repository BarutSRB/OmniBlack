# DISPATCH — 2026-09-18T11:45:00Z

## Target
`teamwork_preview_explorer_m3_2`

## Objective
Technical exploration for Milestone 3 (Requirement R5: Dead-Name Deallocation & Mach Namespace Cleanup):
1. Review `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md` (Section 4.3).
2. Inspect `Sources/OmniBridge/OmniBridge.c:705–773` and `Sources/OmniBridge/include/OmniBridge.h`:
   - Inspect `OmniBridge_RequestDeadNameNotification`, `OmniBridge_ReceiveDeadNameNotification`, `OmniBridge_AllocateReceivePort`, `OmniBridge_LookUpMachPort`.
3. Inspect `Sources/OmniCore/WatchdogSupervisor.swift` (specifically `FailSafeRecovery.recoverMachPort` and daemon termination handling):
   - Wire dead-name notification or deallocation of dead Mach port names using `mach_port_deallocate(mach_task_self(), port)` to prevent kernel port leaks.
   - Clean stale bootstrap registrations before restarting daemon or restoring Apple Dock.
4. Formulate drop-in C/Swift code and memory lifecycle proofs.
Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/dead_name_plan.md` and `handoff.md`.

## 2026-09-18T11:46:21Z
Received user request for Milestone 3 Exploration (Requirement R5: Dead-Name Deallocation & Mach Namespace Cleanup).
Mission:
1. Inspect Sources/OmniBridge/OmniBridge.c:705–773 and Sources/OmniBridge/include/OmniBridge.h
2. In Sources/OmniCore/WatchdogSupervisor.swift (FailSafeRecovery):
   - Wire dead-name notification or deallocation of dead Mach port names using mach_port_deallocate(mach_task_self(), port) or mach_port_mod_refs to prevent kernel port leaks on daemon exit.
   - Clean stale bootstrap registrations before restarting daemon or restoring Apple Dock.
3. Formulate drop-in C/Swift code and memory lifecycle proofs.
Deliverables: dead_name_plan.md, handoff.md, message to parent.
