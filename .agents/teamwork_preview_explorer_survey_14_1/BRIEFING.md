# BRIEFING — 2026-09-23T07:47:00Z

## Mission
Read-only technical investigation of R1 (WindowVisualTransform Semantics & Test Realignment) and R2 (Layout Transition Pipeline Refactoring / Zero Snap-and-Reverse).

## 🔒 My Identity
- Archetype: explorer
- Roles: survey, technical investigation (R1, R2)
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_14_1
- Original parent: 565f5b08-a2b9-4eba-b97b-1ee30c3d883a
- Milestone: M0 (Survey & Technical Reconnaissance)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Leave sizing (#3) / ClientResizePipeline / OmniBridge_ClientResize untouched!
- Swift 6 Strict Concurrency compliance considerations

## Current Parent
- Conversation ID: 565f5b08-a2b9-4eba-b97b-1ee30c3d883a
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/WindowVisualTransform.swift`
  - `Sources/OmniCore/CompositorAnimationLoop.swift`
  - `Sources/OmniCore/LiveWindowManager.swift`
  - `Sources/OmniCore/WindowTransaction.swift`
  - `Sources/OmniCore/PhysicsEngine.swift`
  - `Tests/OmniCoreTests/WindowVisualTransformTests.swift`
  - `Tests/OmniCoreTests/WindowVisualTransformChallengerTests.swift`
  - `Tests/OmniCoreTests/AnimatedLayoutCommitTests.swift`
  - `Tests/OmniCoreTests/Milestone2EmpiricalChallengerTests.swift`
- **Key findings**:
  - Root cause of (0, 0) flying: `.absolute` computed $tx = -safePresented.origin.x$, which cancelled out the window's physical frame in WindowServer ($X_w + tx = X_w - X_w = 0$).
  - Root cause of snap-and-reverse: `LiveWindowManager` Stage 2 prematurely moved physical window via unbatched `OmniBridge_MoveWindowWithGroup`, while Stage 1 applied a negative transform that grew more negative as the spring stepped forward, causing backwards motion.
  - Resting transforms must be strictly `CGAffineTransform.identity` to ensure input hit-testing, shadow attachment, and pixel-crisp vector typography alignment.
  - Solution: Default to `.relativeToFrame`, eliminate Stage 1 and Stage 2 from `applyLayoutToDisplayWithSolved`, keep physical frames steady during animation, drive visual transforms via `CompositorAnimationLoop`, and atomically commit `setLockedBounds` + `.identity` upon spring settling.
- **Unexplored areas**: None for R1 and R2.

## Key Decisions Made
- Focused specifically on R1 (WindowVisualTransform Semantics & Test Realignment) and R2 (Layout Transition Pipeline Refactoring)
- Kept Sizing (#3) / `ClientResizePipeline` untouched per instructions
- Prepared comprehensive analysis report and handoff report with exact line citations and code replacement blueprints

## Artifact Index
- DISPATCH.md — Dispatch log
- BRIEFING.md — Working memory
- progress.md — Liveness heartbeat
- report.md — Detailed analysis report on R1 and R2
- handoff.md — 5-component handoff report
