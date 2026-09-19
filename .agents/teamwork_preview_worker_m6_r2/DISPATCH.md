# Dispatch Assignment: teamwork_preview_worker_m6_r2

**Assigned Role**: Parallel Test Determinism & Shell Polish Worker
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2/`
**Project Root**: `/Users/barut/OmniBlack`

## MANDATORY INTEGRITY WARNING
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Context & Inputs
Read the following authoritative documents:
- Authoritative User Request: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (specifically ## 2026-09-18T10:20:57Z)
- Reviewer 1 Handoff Report: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_1/handoff.md`
- Explorer M6 R2.1 Report & Patch:
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/handoff.md`
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/mach_port_race_remediation.patch`
- Explorer M6 R2.2 Report:
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_2/handoff.md`
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_2/cross_suite_port_audit.md`
- Explorer M6 R2.3 Report & Patch:
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/handoff.md`
  - `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/scripts_build_and_sign_bash32.patch`

## Your Mission
1. **Apply the Mach Port Race Remediation**:
   - In `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift`:
     - Remove the racy `else` branches in lines 128–132 and lines 137–141 (as demonstrated in `mach_port_race_remediation.patch` and lines 296–301 of the same file).
     - In lines 107, 112, 117, 198, 203, 242, 274, 280, 320: allow recycled active ports using `#expect(kr == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype))` per Explorer M6 R2.2.
   - In `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift:371`:
     - Update strict assertion to `#expect(krType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype))` per Explorer M6 R2.2.
2. **Apply the Shell Script Compatibility Patch**:
   - In `scripts/build_and_sign.sh`:
     - Apply the bash 3.2 array fix from `scripts_build_and_sign_bash32.patch`.
     - Verify both `/bin/bash ./scripts/build_and_sign.sh --debug` and `/bin/bash ./scripts/build_and_sign.sh --release` succeed with exit code 0 under stock macOS `/bin/bash`.
3. **Execute Comprehensive Verification**:
   - Run `swift build` (0 warnings, 0 errors).
   - Run `swift build -c release -Xswiftc -warnings-as-errors` (0 warnings, 0 errors).
   - Run a 5-iteration stress loop of `swift test`: verify all 5 runs achieve 100% pass rate (245/245 passed per run, 0 failures).
   - Run `swift test --sanitize=address` (verify 245/245 pass with 0 memory errors).
4. **Produce Handoff Report**:
   - Document all changes, test commands, and 5-run deterministic results in:
     `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2/handoff.md`.
5. Send a message to parent with the summary and report path.

## 2026-09-18T13:26:57Z
You are teamwork_preview_worker_m6_r2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read your dispatch instructions at:
/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2/DISPATCH.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Your Mission:
1. Review reports from:
   - /Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_1/handoff.md
   - /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/handoff.md and mach_port_race_remediation.patch
   - /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_2/handoff.md and cross_suite_port_audit.md
   - /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_3/handoff.md and scripts_build_and_sign_bash32.patch
2. Apply the race condition fix to Tests/OmniCoreTests/MachPortDeadNameStressTests.swift and Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift.
3. Apply the shell script compatibility fix to scripts/build_and_sign.sh.
4. Execute verification:
   - swift build (0 warnings, 0 errors).
   - swift build -c release -Xswiftc -warnings-as-errors (0 warnings, 0 errors).
   - Run 5 consecutive iterations of parallel swift test (verify 5/5 pass with 100% pass rate, 245/245 tests each).
   - Run swift test --sanitize=address (verify 245/245 pass with 0 memory errors).
   - Run /bin/bash ./scripts/build_and_sign.sh --debug and /bin/bash ./scripts/build_and_sign.sh --release under stock macOS bash.
5. Deliver handoff report in:
   /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r2/handoff.md.
Then send a message to parent with the summary and path.
