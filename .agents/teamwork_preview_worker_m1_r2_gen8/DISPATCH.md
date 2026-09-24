# DISPATCH — Worker M1 Iteration 2 (Restricted SPI Parity Hardening)

## Identity
- Role: Restricted SPI Parity Remediation Worker
- Archetype: teamwork_preview_worker
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen8
- Parent Conversation ID: 578a6287-beca-423b-9d20-9f08bc6c74e5

## Milestone Assignment
Milestone M1 Iteration 2: Restricted & Private SPI Parity Hardening.

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Input Patches & Blueprints
1. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_1/omnibridge_m1_r2_hardening.patch`
   (Adds `s_psn_mutex` around `s_fn_GetProcessForPID` and `isnan`/`isinf` checks in `OmniBridge_CreateRegionWithRect` in `Sources/OmniBridge/OmniBridge.c`)
2. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_2/m1_r2_tests_hardening.patch`
   (Updates `Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift` and `RestrictedSPIParityTests.swift` for 50-task concurrency, PID 1 expectations, and NaN/Inf tests)
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_gen8_3/report.md`
   (Deadlock safety and regression verification report)

## Exclusive File Ownership
Worker M1 r2 exclusively owns:
- `Sources/OmniBridge/OmniBridge.c`
- `Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift`
- `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`

## Execution Tasks
1. Apply the two patches or make the exact modifications:
   - In `Sources/OmniBridge/OmniBridge.c`:
     - Define `static pthread_mutex_t s_psn_mutex = PTHREAD_MUTEX_INITIALIZER;`
     - In `OmniBridge_GetProcessSerialNumber`, lock `pthread_mutex_lock(&s_psn_mutex)` before `s_fn_GetProcessForPID(pid, outPSN)` and unlock `pthread_mutex_unlock(&s_psn_mutex)` immediately after.
     - In `OmniBridge_CreateRegionWithRect`, add `isnan` and `isinf` validation returning `NULL`.
   - In `Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift`:
     - Set `expectSuccess = false` for PID 1 (`launchd`).
     - Assert 0 race failures across 50 concurrent tasks querying `OmniBridge_GetProcessSerialNumber(getpid(), &psn)`.
   - In `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`:
     - Add tests for NaN and Inf rects returning `nil`.
     - Add 50-task parallel test for `OmniBridge_GetProcessSerialNumber`.
2. Build and verify:
   - `swift build` (0 warnings under Swift 6 mode)
   - `swift build -c release`
   - `swift test --filter RestrictedSPIParityTests`
   - `swift test --filter Milestone1EmpiricalChallengerTests`
   - `swift test --filter Milestone1NegativeBoundaryChallengerTests`
3. Write handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen8/handoff.md` and notify parent.

## 2026-09-21T07:19:35Z
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (§2026-09-21T06:31:06Z & §2026-09-21T07:14:41Z), /Users/barut/OmniBlack/PROJECT.md, /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_8/GATE_STATUS.md, and /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen8/DISPATCH.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Implement Milestone M1 Iteration 2 hardening:
1. Apply the patches or implement the exact changes:
   - Sources/OmniBridge/OmniBridge.c: static pthread_mutex_t s_psn_mutex = PTHREAD_MUTEX_INITIALIZER; around s_fn_GetProcessForPID in OmniBridge_GetProcessSerialNumber, and isnan/isinf checks in OmniBridge_CreateRegionWithRect.
   - Tests/OmniCoreTests/Milestone1EmpiricalChallengerTests.swift: fix PID 1 expectations, add 50-task concurrency test asserting 100% success on getpid().
   - Tests/OmniCoreTests/RestrictedSPIParityTests.swift: add NaN/Inf region tests and parallel PSN tests.
2. Verify:
   - swift build (0 warnings under Swift 6 strict concurrency)
   - swift build -c release
   - swift test --filter RestrictedSPIParityTests
   - swift test --filter Milestone1EmpiricalChallengerTests
   - swift test --filter Milestone1NegativeBoundaryChallengerTests
3. Write handoff report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r2_gen8/handoff.md and send completion message.
