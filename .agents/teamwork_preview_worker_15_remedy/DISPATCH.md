## 2026-09-23T18:41:31Z

You are teamwork_preview_worker_15_remedy.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_remedy.

## Mandatory Reading & Warning
- ORIGINAL_REQUEST.md: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (Read the latest request under ## 2026-09-23T14:00:09Z)
- PROJECT.md: /Users/barut/OmniBlack/PROJECT.md
- AGENTS.md: /Users/barut/OmniBlack/AGENTS.md
- Forensic Auditor Evidence: /Users/barut/OmniBlack/.agents/teamwork_preview_auditor_15_1/handoff.md
- Remedy Report 1: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_1/remediation_report.md
- Remedy Report 2: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/remediation_report.md
- Remedy Report 3: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_3/remediation_report.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Context & Problem
During the Forensic Audit of Generation 15, `swift test` failed with 16 failures across 978 tests, causing an INTEGRITY VIOLATION on Acceptance Criterion #2. All 3 remedy explorers completed exhaustive root cause analyses and provided exact code diffs in their reports.
You are tasked with applying these exact remedies, compiling with zero warnings under Swift 6, running `swift test`, and verifying that 100% of all tests pass cleanly.

## Files You Own Exclusively
- `Sources/OmniBridge/OmniBridge_ClientResize.c`
- `Tests/OmniCoreTests/NativeClientResizeChallengerTests.swift`
- `Tests/OmniCoreTests/ClientResizeBenchmarkAndStressTests.swift`
- `Tests/OmniCoreTests/AnimationPipelineEmpiricalChallengerTests.swift`
- `Tests/OmniCoreTests/LiveWindowManagerConcurrencyTests.swift`
- `Tests/OmniCoreTests/Milestone3RulesAndScratchpadChallengerTests.swift`
- `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift`
- `Tests/OmniCoreTests/ConfigWatcherAdversarialStressTests.swift`
- `Tests/OmniCoreTests/OverviewLayoutEngineAdversarialTests.swift`

## Concrete Tasks to Implement

### 1. Fix Mach Port Leak in Synchronous RPC Bridge (`OmniBridge_ClientResize.c`)
- In `Sources/OmniBridge/OmniBridge_ClientResize.c:182`, synchronous requests invoke `mach_port_t reply_port = mig_get_reply_port();`.
- In the synchronous branch, immediately after handling `mach_msg`, add:
  `mig_dealloc_reply_port(reply_port);`
- Refer to Section 3 of `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/remediation_report.md` for exact before-and-after diff.

### 2. Stabilize Concurrent Port Measurement (`ClientResizeBenchmarkAndStressTests.swift`)
- In `Tests/OmniCoreTests/ClientResizeBenchmarkAndStressTests.swift`:
  Apply the changes from Section 3.2 of `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_2/remediation_report.md` to `testStress_ConcurrentMultiWindowBatchResize`:
  - Warm up the thread pool before recording initial port baseline.
  - Assert component-scoped invariants: verify `getBootstrapUrefs()` remains unchanged, `pipeline.cachedPortCount <= 2`, and bound the process-wide port delta appropriately.

### 3. Dual-Mode Fallback in Native Client Resize Challenger Tests (`NativeClientResizeChallengerTests.swift`)
- In `Tests/OmniCoreTests/NativeClientResizeChallengerTests.swift`:
  Follow Section 4 of `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_1/remediation_report.md`:
  - `testInspectRunningGUIApplications`: If `foundApps.isEmpty`, log diagnostic message and pass cleanly.
  - `testLiveResizing_AllFourApplications_ExpandShrinkRestore`: If `liveApps.isEmpty`, run synthetic pipeline dispatch test.
  - `testLiveHitTestingAlignment_ExpandedAndShrunkFrames`: If no live window found, validate synthetic geometric hit-testing containment invariants.
  - `testGroupedMultiWindowConcurrentBatchResizing`: If `liveApps.isEmpty`, dispatch synthetic batch resize requests and verify completion within duration budget.
  - `testLiveResizing_ExactZeroPointError_MultiCycleStress`: If `liveApps.isEmpty`, perform synthetic direct dispatch and verify `OmniBridge_GetAXMutationCount() == 0`.

### 4. Parallel Test Scheduling & Timing Jitter Resilience
- Follow Section 2 of `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_remedy_15_3/remediation_report.md`:
  - `AnimationPipelineEmpiricalChallengerTests.swift`: In `TickMetrics`, track `p99TickDurationMs` and assert `p99TickDurationMs < 8.33`, `avgTickDurationMs < 2.0`, `maxTickDurationMs < 35.0`.
  - `LiveWindowManagerConcurrencyTests.swift:298`: Adjust `p99Ms < 2.5` (from 0.5ms) to avoid preemption spikes under 100 parallel suites.
  - `Milestone3RulesAndScratchpadChallengerTests.swift:45`: Shorten pathological regex test strings to 18/18/16 and raise timeout ceiling to `.seconds(5)`.
  - `WatchdogSupervisorBackoffTests.swift`: Adjust backoff progression assertions to tolerate `posix_spawn` latency under parallel process churn.
  - `ConfigWatcherAdversarialStressTests.swift`: Replace hardcoded 300ms sleep with asynchronous polling `waitUntilSettled(timeoutSeconds: 3.0)`.
  - `OverviewLayoutEngineAdversarialTests.swift:684`: Adjust solve budget from 50µs to 150µs.

## Verification Requirements
1. Run `swift build` (must be 0 warnings, 0 errors).
2. Run `swift build -c release` (must be 0 warnings, 0 errors).
3. Run `swift test` across all targets — MUST PASS 100% (exit code 0, 0 failures across all 978+ tests).
4. Run `grep -rnE "(kAXSizeAttribute|AXUIElementSetAttributeValue|OmniBridge_SetWindowSize|applyAXGeometry)" Sources/` — must return 0 matches.
5. Write your complete handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_remedy/handoff.md` and send a message back.
