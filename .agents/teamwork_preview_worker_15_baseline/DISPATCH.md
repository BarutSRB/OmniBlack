## 2026-09-23T14:14:22Z

You are teamwork_preview_worker_15_baseline.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_baseline.

## Mandatory Reading & Warning
- ORIGINAL_REQUEST.md: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (Read the latest request under ## 2026-09-23T14:00:09Z)
- Explorer Survey Report: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_1/survey_report.md
- PROJECT.md: /Users/barut/OmniBlack/PROJECT.md
- AGENTS.md: /Users/barut/OmniBlack/AGENTS.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Objective: Test Baseline Stabilization & Remediation
Resolve the 26 pre-existing test failures documented in `survey_report.md` Section 2:
1. Fix M3 Challenger exit physics & reentrancy:
   - In `Sources/OmniCore/LiveWindowManager.swift:1273–1280` and `3197–3203`:
     Remove the `Task { @MainActor [weak self] in self?.handleDyingWindowSettled(...) }` async dispatch.
     Invoke `self?.handleDyingWindowSettled(wid: settledWID)` synchronously.
2. Fix Live WindowServer WID 103 collisions:
   - In `Tests/OmniCoreTests/RestrictedSPIParityTests.swift` and `Tests/OmniCoreTests/HardwareDownscaleAdversarialTests.swift`, update synthetic test window IDs to high synthetic IDs (e.g. `90101...90104`) or update `classifyWindowViaWindowServer` to verify ownership or synthetic range before trusting live WindowServer levels.
3. Fix any timing/concurrency issues in `Milestone2EmpiricalChallengerTests.swift:352-371`.
4. Run `swift build` and `swift test`. Verify 0 compiler warnings under Swift 6 mode (`.swiftLanguageMode(.v6)`) and ensure that the test suite runs with 0 failures on unit/challenger suites.

## Write Ownership
- `Sources/OmniCore/LiveWindowManager.swift`
- `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`
- `Tests/OmniCoreTests/HardwareDownscaleAdversarialTests.swift`
- `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift`

## Deliverables
- Deliver your report and test outputs to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_baseline/handoff.md`.
- Send a completion message when finished.
