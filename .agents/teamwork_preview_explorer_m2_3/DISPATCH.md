# DISPATCH — 2026-09-18T11:32:00Z

## Target
`teamwork_preview_explorer_m2_3`

## Objective
Technical exploration for daemon integration and test suite design for Milestone 2 (Requirement R3):
1. Review `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_2/survey_gestures.md`.
2. Inspect `Sources/omniblackd/main.swift` (gesture mode handling, lines 174–215).
3. Design daemon loop integration:
   - Remove CLI-only requirement for `--simulate-gesture`. In standard daemon startup, initialize and start `HardwareTouchListener`.
   - Preserve `--simulate-gesture` as an optional flag for synthetic testing.
   - Graceful fallback when no multi-touch trackpad hardware is attached (e.g. desktop Mac / external mouse only) without crashing or hanging the daemon.
4. Design comprehensive unit and integration test suite:
   - Touch listener lifecycle (create, start, stop, destroy).
   - Frame ingestion and centroid math.
   - 3-finger horizontal gesture trigger -> `WorkspaceSwipeCoordinator`.
   - 3/4-finger vertical gesture trigger -> `OverviewLayoutEngine`.
   - AddressSanitizer and concurrency stress verification.
Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_3/daemon_and_test_plan.md` and `handoff.md`.
