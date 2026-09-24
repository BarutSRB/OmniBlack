## 2026-09-19T07:15:54Z
You are teamwork_preview_explorer_m2_gen6_2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2
Your parent orchestrator is: 8653fecb-0ead-471b-a436-434589bc065e

MANDATORY INPUT:
Read /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically section ## 2026-09-19T06:25:36Z), /Users/barut/OmniBlack/PROJECT.md, and /Users/barut/OmniBlack/AGENTS.md.
Also refer to the Phase 0 survey report at:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen6_2/survey_report.md

OBJECTIVE:
Design the implementation for:
1. Sources/OmniCore/PhysicsEngine.swift:
   - Add alpha spring track alongside frame tracks (for popin animations: 0.0 -> 1.0).
   - Add presented rect tracking: presentedRect(wid:), presentedAlpha(wid:).
   - Add settle hooks: onSettle(wid: @Sendable (wid) -> Void).
   - Add animation cancellation: cancelAnimation(wid:).
2. Sources/OmniCore/WindowTransaction.swift / WindowTransactionContext:
   - setVisualFrame(wid:visual:real:physicalSize:semantics:): commits visual transform during animation without locking bounds.
   - setRestingFrame(wid:frame:physicalSize:semantics:): commits resting transform Translation(-origin.x, -origin.y) and locks bounds to frame.
   - moveWindowWithGroup(wid:delta:): updates window movement group.
   - clearLockedBounds(wid:): clears bounds locking.
3. Sources/OmniCore/LiveWindowManager.swift (around line 1272 & applyLayoutToDisplay):
   - Eliminate snapping in applyLayoutToDisplay:
     Stage 1: Pre-commit visual frame matching current position.
     Stage 2: Single non-blocking AX write for target physical frame.
     Stage 3: Register physics spring goal WITHOUT committing setTile(final).
     Stage 4: Settle hook commits setRestingFrame.
   - Add commitRestingGeometry() on startup and shutdown to ensure clean resting baseline.

SCOPE BOUNDARIES:
Read-only exploration and design. Do NOT modify source files. Write ONLY to your working directory.

OUTPUT REQUIREMENTS:
Write your full specification to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2/spec.md and summary to handoff.md.
When finished, send a message to 8653fecb-0ead-471b-a436-434589bc065e.
