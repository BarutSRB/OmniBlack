# DISPATCH — Worker for Milestone M1 Iteration 4 (Test Timing Resilience)

## Identity
- Role: Implementation Worker (Milestone M1 Iteration 4 Test Resilience)
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r4_gen4
- Parent Conversation ID: 6616cef2-7460-4c15-b7ab-c3558ea04b5d

## Authoritative Documentation & Guidelines
- /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (entry timestamp 2026-09-19T01:19:40Z)
- /Users/barut/OmniBlack/AGENTS.md
- /Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_4/PROJECT.md

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Assigned Scope & Ownership
You exclusively own:
- `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift`
- `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift`

## Tasks:
1. In `Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift`:
   In `testEmpiricalWallClockTimingProgressionCurve`:
   Update the trial breakout condition:
   Currently line 60 has:
   `if observedDelays[0] <= 0.120 && observedDelays[1] > observedDelays[0]`
   Change to:
   `if observedDelays[0] <= 0.140 && observedDelays[1] <= 0.220 && observedDelays[1] > observedDelays[0] && observedDelays[2] > observedDelays[1]`
   and allow up to 4 trials. Also ensure the upper bound assertions reflect realistic scheduler tolerances under parallel multi-suite load (e.g. `d2 <= 0.220`, `d3 <= 0.350`, `ratio21 <= 4.0`).
2. In `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift`:
   In `testWatchdogWallClockScaledBackoffProgression` (lines 70-104):
   Add a warm-up / multi-trial loop (up to 3 trials) so that thread pool cold start scheduling jitter does not cause transient `s1 > s2` flakiness during parallel test runs.
3. Verification:
   Run `swift test` 3 consecutive times in parallel to guarantee 100% test pass rate with 0 flakiness across all 290 tests.
   Run `swift build --build-tests -Xswiftc -warnings-as-errors` for 0 warnings.
   Run `swift build -c release` for clean release build.

Write your report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r4_gen4/handoff.md`.
Report back via send_message.

## 2026-09-18T21:58:59Z
You are teamwork_preview_worker_m1_r4_gen4. Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r4_gen4.
Read your DISPATCH.md at /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1_r4_gen4/DISPATCH.md and /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md.

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Tasks:
1. In Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift: adjust the trial breakout condition and bounds in testEmpiricalWallClockTimingProgressionCurve so scheduler preemption under parallel load does not cause flakiness.
2. In Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift: add warm-up/multi-trial resilience to testWatchdogWallClockScaledBackoffProgression.
3. Verify by running swift test 3 consecutive times, verifying 100% pass across all 290 tests with 0 flakiness.
4. Run swift build --build-tests -Xswiftc -warnings-as-errors and swift build -c release.
Write handoff.md and report back via send_message.

