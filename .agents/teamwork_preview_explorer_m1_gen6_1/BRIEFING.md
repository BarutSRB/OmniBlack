# BRIEFING — 2026-09-19T06:52:00Z

## Mission
Design the implementation specification for BorderGeometry (clearance, resolve, pixel snapping), HardwareBorderView (rimLayer, continuous corner, non-clipping placement), and HardwareBorderWindow (NSPanel subclass, surfaceFrame/windowFrame distinction, zero NSAnimationContext glide, SLSTransactionOrderWindow reordering).

## 🔒 My Identity
- Archetype: explorer
- Roles: investigator, architect, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen6_1
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: m1_gen6_1

## 🔒 Key Constraints
- Read-only investigation — do NOT implement / modify source files
- Adhere strictly to API Selection Hierarchy (Restricted SPI > Private API SkyLight/SLS > Public API last resort)
- Swift 6 strict concurrency compliance
- Zero stub policy
- Atomic transactions (SLSTransaction)

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: 2026-09-19T06:52:00Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniUI/HardwareBorderView.swift`
  - `Sources/OmniUI/HardwareBorderManager.swift`
  - `Sources/OmniCore/WindowTransaction.swift`
  - `Sources/OmniCore/Models.swift`
  - `Sources/OmniBridge/include/OmniBridge.h`
  - `Sources/OmniBridge/include/OmniWMLayerCorners.h`
  - `Tests/OmniCoreTests/Phase4Tests.swift`
  - `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift`
- **Key findings**:
  - Ring clipping root cause: `HardwareBorderWindow` sized to target frame while `layer.rimWidth` draws outer stroke centered/outside.
  - Solution: Expand surface by `clearance = ceil(w * s) / s` and host rim on dedicated `rimLayer` sublayer with `.continuous` corner curve.
  - Gliding root cause: `NSAnimationContext.runAnimationGroup` in `updateFrame`; removed in favor of synchronous geometry updates.
  - Atomic ordering: Query target level via `OmniBridge_GetWindowLevel` and commit `txn.setSystemLevel` + `txn.orderWindow` via `SLSTransactionOrderWindow`.
- **Unexplored areas**: None for M1 BorderGeometry / HardwareBorderView / HardwareBorderWindow design.

## Key Decisions Made
- Formulated exact mathematical equations and code for `BorderGeometry.clearance`, `roundedToPhysicalPixels`, and `resolve`.
- Decoupled `HardwareBorderWindow` into its own file as `NSPanel` subclass.
- Designed `HardwareBorderView` with transparent root layer and dedicated `rimLayer`.
- Authored full specification in `spec.md` and handoff report in `handoff.md`.

## Artifact Index
- DISPATCH.md — Recorded dispatch prompt
- BRIEFING.md — Persistent working memory
- progress.md — Liveness heartbeat
- spec.md — Complete specification and copy-paste ready source implementations
- handoff.md — 5-component handoff report
