# BRIEFING — 2026-09-19T07:20:00Z

## Mission
Design smooth window transition architecture across PhysicsEngine, WindowTransaction, and LiveWindowManager to eliminate snapping and support alpha popin animations.

## 🔒 My Identity
- Archetype: explorer
- Roles: explorer, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m2_gen6_2
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: M2

## 🔒 Key Constraints
- Read-only investigation — do NOT implement in production source code.
- Swift 6 strict concurrency compliance (Sendable closures, actors, zero warnings/errors).
- API selection hierarchy: Restricted > Private (CGS/SLS) > Public (AXUIElement).
- Batch operations atomically via SLSTransaction / WindowTransactionContext.
- Output full specification to spec.md and summary to handoff.md in working directory.

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: 2026-09-19T07:20:00Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/PhysicsEngine.swift` (analyzed 4D spring oscillator and settling threshold constraints)
  - `Sources/OmniCore/WindowTransaction.swift` (analyzed WindowTransactionContext, setLockedBounds, setTransform, setTile)
  - `Sources/OmniCore/WindowVisualTransform.swift` (verified absolute vs relative semantics, resting translation mapping)
  - `Sources/OmniCore/LiveWindowManager.swift` (analyzed applyLayoutToDisplay, lines 1171-1215 applyPhysicalFrame, lines 1250-1302 snapping bug)
  - `Sources/OmniCore/CompositorAnimationLoop.swift` (analyzed step loop and display link batching)
  - `Sources/OmniBridge` (runtime probing of SLSTransactionMoveWindowWithGroup, SLSTransactionClearWindowLockedBounds via dlsym/ARM64 ABI disassembly)
- **Key findings**:
  - `LiveWindowManager.swift:1272` snaps because `applyPhysicalFrame` and `applyLayoutToDisplay` both commit `txn.setTile`, immediately erasing any visual transforms and forcing windows to final bounds on frame 0.
  - In `PhysicsEngine.swift`, alpha requires a specialized threshold (displacement < 0.005, velocity < 0.01) rather than the standard 0.1 spatial threshold, otherwise fades stop at 90% opacity.
  - Settle hooks in `PhysicsEngine` must fire outside the critical lock to prevent deadlock under Swift concurrency.
  - `SLSTransactionMoveWindowWithGroup` exists in SkyLight and accepts `(void *txn, uint32_t wid, CGPoint delta)`.
  - `SLSTransactionClearWindowLockedBounds` exists in SkyLight and accepts `(void *txn, uint32_t wid)`.
- **Unexplored areas**: None within M2 scope.

## Key Decisions Made
- Designed 4-Stage Zero-Snap Pipeline for `applyLayoutToDisplay`:
  1. Pre-commit visual frame matching current position via `txn.setVisualFrame`.
  2. Single non-blocking AX write for target physical frame (`applyAXGeometry`) without committing any transaction.
  3. Register spring goal in `physicsEngine` without committing `setTile(final)`.
  4. Settle hook commits `setRestingFrame(wid:frame:physicalSize:)`.
- Designed `commitRestingGeometry(clearBounds:)` on startup and shutdown to guarantee clean resting baselines.
- Authored full design specification in `spec.md`.

## Artifact Index
- DISPATCH.md — Received dispatch records
- BRIEFING.md — Working memory index
- progress.md — Liveness heartbeat and task tracker
- spec.md — Complete architectural design specification (finished)
- handoff.md — 5-component handoff report (pending)
