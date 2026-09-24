# BRIEFING — 2026-09-23T07:47:35Z

## Mission
Read-only technical investigation of R4: Focus Border Window Anchoring & Natural Gesture Motion.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigator, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_3
- Original parent: 565f5b08-a2b9-4eba-b97b-1ee30c3d883a
- Milestone: survey_14

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Leave sizing (#3) / ClientResizePipeline / OmniBridge_ClientResize untouched!
- Only write within working directory /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_3

## Current Parent
- Conversation ID: 565f5b08-a2b9-4eba-b97b-1ee30c3d883a
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/CompositorAnimationLoop.swift`
  - `Sources/OmniUI/HardwareBorderManager.swift` & `HardwareBorderWindow.swift`
  - `Sources/OmniCore/BorderGeometry.swift` & `WindowVisualTransform.swift`
  - `Sources/OmniCore/RibbonSwipeCoordinator.swift` & `WorkspaceSwipeCoordinator.swift`
  - `Sources/OmniCore/LiveEventCoordinator.swift`, `HardwareTouchListener.swift`, `MultiTouchGestureEngine.swift`
  - `Sources/OmniBridge/OmniBridge.c` & `include/OmniBridge.h`
  - `Sources/omniblackd/main.swift`
  - Relevant test suites: `AnimatedLayoutCommitTests`, `RibbonSwipeCoordinatorTests`, `WindowVisualTransformTests`, `Milestone2EmpiricalChallengerTests`, `HardwareTouchListenerTests`
- **Key findings**:
  1. Focus border flies to (0, 0) because `.absolute` transform semantics sets $tx = -origin.x, ty = -origin.y$, which cancels out the window's physical origin in WindowServer ($X_{screen} = X_{phys} + tx \approx 0$).
  2. Compounding bug: `ActiveBorderTrackInfo.borderRealFrame` is passed in Cocoa coordinates ($Y$ inverted from bottom) rather than CoreGraphics screen coordinates ($Y$ from top).
  3. Gestures were inverted because `.absolute` semantics turned $+offset$ into $-offset$ in WindowServer ($X_{screen} = realX + tx = realX - (realX + offset) = -offset$).
  4. `WorkspaceSwipeCoordinator` lacks an `onSettled` callback to switch spaces in `LiveWindowManager`, causing snap-back to the original space.
- **Unexplored areas**: None for R4 scope.

## Key Decisions Made
- Formulate comprehensive solution using `.relativeToFrame` transform semantics, Cocoa-to-CG coordinate alignment, and `WorkspaceSwipeCoordinator.onSettled` callback hook.
- Author `report.md` and `handoff.md`.

## Artifact Index
- DISPATCH.md — Recorded incoming dispatch instructions
- BRIEFING.md — Working memory and status index
- progress.md — Liveness heartbeat and milestone tracker
- report.md — Detailed technical analysis report
- handoff.md — 5-component handoff report
