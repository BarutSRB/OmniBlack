# DISPATCH — 2026-09-18T11:32:00Z

## Target
`teamwork_preview_explorer_m2_2`

## Objective
Technical exploration and Swift integration design for Milestone 2 (Requirement R3):
1. Review `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_2/survey_gestures.md`.
2. Inspect `Sources/OmniCore/MultiTouchGestureEngine.swift`, `Sources/OmniCore/WorkspaceSwipeCoordinator.swift`, and `Sources/OmniCore/OverviewLayoutEngine.swift`.
3. Design `HardwareTouchListener.swift` in `Sources/OmniCore/`:
   - Wrapping `OmniTouchListener` with a `@convention(c)` frame callback trampoline.
   - Contact filtering (`MTTouchStateTouching`, `MTTouchStateMakeTouch`).
   - Centroid calculation $(\bar{x}, \bar{y})$ and velocity $(\bar{v}_x, \bar{v}_y)$.
   - Normalized delta to typographic screen points conversion ($D_{\text{travel}} \times S_{\text{gain}}$).
   - Ingestion into `MultiTouchGestureEngine.touchBegan`, `touchMoved`, `touchEnded`.
4. Guarantee 100% compliance with Swift 6 strict concurrency (`@Sendable`, thread protection, lock isolation).
Write report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_2/swift_integration_plan.md` and `handoff.md`.
