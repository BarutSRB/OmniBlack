# BRIEFING — 2026-09-22T04:52:25Z

## Mission
Investigate rapid scratchpad toggle re-entrancy and animation cancellation in LiveWindowManager.swift and PhysicsEngine.swift, and formulate the exact fix.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigator, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3
- Original parent: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Milestone: milestone 3 iteration 3

## 🔒 Key Constraints
- Read-only investigation — do NOT implement in source code
- Adhere strictly to OmniBlack API Selection Hierarchy (Restricted > Private > Public) and Swift 6 concurrency
- Write all findings to analysis.md and handoff.md in agent working directory
- Communicate via send_message to parent

## Current Parent
- Conversation ID: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/LiveWindowManager.swift` (toggleSpecialWorkspace, currentVisualRect, physicalBounds, switchWorkspace)
  - `Sources/OmniCore/PhysicsEngine.swift` (animateWindow, onSettle, step, cancelAnimation)
  - `Sources/OmniCore/SpecialWorkspaceManager.swift` (toggleSpecialWorkspace, removeWindow, activeSpecialOnDisplay)
  - `Sources/OmniCore/CompositorAnimationLoop.swift` (step physics concurrency)
  - `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`
  - `Tests/OmniCoreTests/AnimationAndPhysicsChallengerTests.swift`
- **Key findings**:
  - In `LiveWindowManager.swift:2313-2332`, case `.open` does not call `cancelAnimation(wid:)` or clear `settleHandlers[wid]`.
  - In `PhysicsEngine.swift:183-210`, `animateWindow` updates frames but leaves `settleHandlers[wid]` intact.
  - When a closing scratchpad is reopened mid-flight, the lingering exit settle closure executes when the entrance spring settles, ordering out (`mode: .out`, `alpha: 0.0`) the newly opened window.
  - Multi-threaded race exists between `CompositorAnimationLoop` popping handlers in `step()` and user thread invoking `.open`.
  - In `.open`, `currentVisualRect(for: wid)` returns in-flight exit rect instead of resting bounds; must use `physicalBounds(for: wid)`.
- **Unexplored areas**: None. Full call chain and concurrency model inspected.

## Key Decisions Made
- Formulated 3-layer defense architecture: (1) `physics.cancelAnimation(wid:)` in `.open`, (2) state validation guard checking `specialWorkspaceManager.displayHostingSpecial(...) != nil` in `.close` settle closure, and (3) `settleHandlers.removeValue(forKey: wid)` in `PhysicsEngine.animateWindow`.
- Formulated deterministic challenger test for rapid scratchpad toggle re-entrancy.
- Documented findings in `analysis.md` and `handoff.md`.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3/DISPATCH.md` — Dispatch log
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3/BRIEFING.md` — Persistent working memory
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3/progress.md` — Heartbeat progress
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3/analysis.md` — Detailed forensic analysis
- `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_3/handoff.md` — 5-component handoff report
