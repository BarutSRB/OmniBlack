# Dispatch: Explorer M3-1 (Dynamic Animation Styles & Exit Physics Pipeline)

- Milestone: Milestone M3 (Features 12, 13)
- Target: Parameterized `AnimationStyle` (.popin, .slide, .slideFade, .fade, .gnomed), `WindowAnimationGeometry`, closest monitor-edge detection, unmapping exit physics pipeline (`dyingWindows`) in `LiveWindowManager` stepping exit physics to completion before ordering out via `SLSTransaction`.
- User Request: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (under header ## 2026-09-22T03:40:31Z)
- Project Roadmap: /Users/barut/OmniBlack/PROJECT.md
- Priority Docs: /Users/barut/OmniBlack/docs/macosspacesrev/
- Working Directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_1

## 2026-09-22T04:01:28Z
Explore the codebase and design the dynamic animation styles and exit physics pipeline for Milestone M3 (Features 12, 13).

Specific Objectives:
1. Inspect existing animation and compositor code in Sources/OmniCore/ (AnimationCurve.swift, PhysicsEngine.swift, WindowVisualTransform.swift, CompositorAnimationLoop.swift, LiveWindowManager.swift).
2. Design parameterized `AnimationStyle`:
   - Cases: `.popin(minPercent: Double)`, `.slide(direction: SlideDirection)` (with `.auto` closest monitor-edge detection), `.slideFade(direction: SlideDirection)`, `.fade`, `.gnomed`.
   - `WindowAnimationGeometry`: `makeEntrance(...)` and `makeExit(...)` computing initial/target visual frames and alpha.
3. Design unmapping / exit physics pipeline (`dyingWindows`) in `LiveWindowManager`:
   - When a window closes or unmaps, instead of immediately disappearing or snapping, enter `dyingWindows` state.
   - Step exit animation physics to completion (e.g. Popin shrink + fade out, or slide to monitor edge + fade).
   - Once exit animation settles, atomically order window out via `SLSTransactionOrderWindow(..., .out)`.
4. Formulate implementation plan and write your findings to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_1/analysis.md` and handoff report to `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_gen9_1/handoff.md`.
5. Send a brief message back when complete.
