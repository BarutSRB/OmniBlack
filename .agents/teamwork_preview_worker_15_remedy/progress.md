# Progress - teamwork_preview_worker_15_remedy

Last visited: 2026-09-23T18:41:31Z

## Status
Starting remedy implementation.

## Steps
- [ ] Read remedy reports 15_1, 15_2, 15_3 and auditor handoff.
- [ ] Task 1: Fix Mach Port Leak in Synchronous RPC Bridge (`OmniBridge_ClientResize.c`).
- [ ] Task 2: Stabilize Concurrent Port Measurement (`ClientResizeBenchmarkAndStressTests.swift`).
- [ ] Task 3: Dual-Mode Fallback in Native Client Resize Challenger Tests (`NativeClientResizeChallengerTests.swift`).
- [ ] Task 4: Parallel Test Scheduling & Timing Jitter Resilience:
  - [ ] `AnimationPipelineEmpiricalChallengerTests.swift`
  - [ ] `LiveWindowManagerConcurrencyTests.swift`
  - [ ] `Milestone3RulesAndScratchpadChallengerTests.swift`
  - [ ] `WatchdogSupervisorBackoffTests.swift`
  - [ ] `ConfigWatcherAdversarialStressTests.swift`
  - [ ] `OverviewLayoutEngineAdversarialTests.swift`
- [ ] Build verification: `swift build` and `swift build -c release` (0 errors, 0 warnings).
- [ ] Test verification: `swift test` (100% pass, 0 failures).
- [ ] Compliance verification: AX grep check.
- [ ] Write handoff report and notify parent.
