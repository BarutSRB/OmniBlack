# Dispatch Assignment: teamwork_preview_explorer_m6_r3_1

**Assigned Role**: Mach Port Kernel Guard Specialist
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/`
**Project Root**: `/Users/barut/OmniBlack`

## Mission
Analyze and formulate the exact C-level fix in `Sources/OmniBridge/OmniBridge.c` to eliminate the Darwin kernel `EXC_GUARD AST` (`kGUARD_EXC_INVALID_NAME`) `SIGKILL`:
1. Read the authoritative user request at `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`.
2. Read Challenger 1's handoff report at `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_1/handoff.md`.
3. Inspect `Sources/OmniBridge/OmniBridge.c`:
   - `OmniBridge_DeallocateReceivePort` (lines 1135–1145):
     Examine unchecked `mach_port_mod_refs`. Design the pre-check via `mach_port_type` to guarantee that `mach_port_mod_refs` is ONLY called if the port exists and has `MACH_PORT_TYPE_RECEIVE`.
   - `OmniBridge_RecoverMachPort` (lines 1070–1130):
     Examine the multi-right teardown sequence (`RECEIVE`, `SEND`, `SEND_ONCE`, `DEAD_NAME`). Design the re-validation of `mach_port_type` before each individual right deallocation step so that deallocating one right does not lead to a guard fault on a subsequent right.
4. Formulate the concrete diff patch for `OmniBridge.c`.
5. Write your findings and patch to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.md`
   and handoff report to:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/handoff.md`.
6. Send a message to parent with the summary and report path.

## 2026-09-18T13:44:07Z

You are teamwork_preview_explorer_m6_r3_1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read your dispatch instructions at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/DISPATCH.md
Read Challenger 1's report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_1/handoff.md

Your Mission:
1. Inspect Sources/OmniBridge/OmniBridge.c (OmniBridge_DeallocateReceivePort and OmniBridge_RecoverMachPort).
2. Formulate the exact C fix to prevent kernel EXC_GUARD AST SIGKILL (kGUARD_EXC_INVALID_NAME) by checking mach_port_type before calling mach_port_mod_refs, and re-validating the type before each individual right deallocation step.
3. Write your concrete plan and patch to:
   /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.md
   and handoff report to:
   /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/handoff.md.
Then send a message to parent with the summary and path.

