# DISPATCH — 2026-09-18T11:45:00Z

## Target
`teamwork_preview_explorer_m3_1`

## Objective
Technical exploration for Milestone 3 (Requirement R5: Watchdog Exponential Backoff):
1. Review `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md` (Section 4).
2. Inspect `Sources/OmniCore/WatchdogSupervisor.swift`:
   - Add configuration fields to `WatchdogConfig`: `initialBackoffSeconds` (default 1.0), `backoffMultiplier` (default 2.0), `maxBackoffSeconds` (default 8.0).
   - In `handleProcessTermination`: implement the exponential backoff formula:
     $$delay = \min(config.maxBackoffSeconds, config.initialBackoffSeconds \times pow(config.backoffMultiplier, Double(attempt - 1)))$$
   - Ensure backoff sleep is interruptible during shutdown/cancellation.
   - Check interaction with `maxRestarts` and restart window budget.
3. Formulate drop-in Swift code.
Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_1/backoff_plan.md` and `handoff.md`.
