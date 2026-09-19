# Task Assignment: teamwork_preview_reviewer_m6_r3_1

## Mission
Perform independent review of the Mach port kernel guard fix and parallel test determinism.

## Authoritative Inputs
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (authoritative request)
2. `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md` (worker handoff)
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.patch`
4. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_2/watchdog_port_coordination.md`
5. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_3/stress_harness_blueprint.md`

## Verification Instructions
1. Inspect code changes:
   - `Sources/OmniBridge/OmniBridge.c`: Check `OmniBridge_DeallocateReceivePort`, `OmniBridge_RecoverMachPort`, `OmniBridge_ProbeMachService`.
   - `Sources/OmniCore/WatchdogSupervisor.swift`: Check `disarmMachPortMonitoring()`, `armMachPortMonitoring()`, `handleTermination(_:)`.
2. Verify Swift 6 Strict Concurrency and Clean Compilation:
   - Run `swift build` (verify 0 warnings, 0 errors).
   - Run `swift build -c release -Xswiftc -warnings-as-errors` (verify 0 warnings, 0 errors).
3. Verify Parallel Test Determinism:
   - Run `swift test --parallel` (verify 245/245 tests pass).
   - Verify requirement coverage across R1–R6.
4. Deliver your independent review verdict (APPROVE or REQUEST_CHANGES) in:
   `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r3_1/handoff.md`.
Then send a message to parent with the verdict and report path.
