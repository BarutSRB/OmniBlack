# BRIEFING — 2026-09-19T06:36:45Z

## Mission
Design the implementation specification for `omniblackd --probe-primitives [--target <wid>]` in `Sources/omniblackd/main.swift`.

## 🔒 My Identity
- Archetype: explorer
- Roles: explorer, synthesizer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_2
- Original parent: 8653fecb-0ead-471b-a436-434589bc065e
- Milestone: m0_2

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Strict adherence to API Selection Hierarchy (Restricted > Private > Public)
- Swift 6 strict concurrency compliance
- Write ONLY to /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m0_2

## Current Parent
- Conversation ID: 8653fecb-0ead-471b-a436-434589bc065e
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/omniblackd/main.swift`: CLIConfig, parseArguments, printUsage, daemon execution flow
  - `Sources/OmniBridge/include/OmniBridge.h` & `OmniBridge.c`: SLSSetUniversalOwner, OmniBridge_TransactionSetWindowTransform, OmniBridge_GetWindowBounds, OmniBridge_GetWindowPID
  - `Sources/OmniCore/WindowServerAuthenticator.swift`: UniversalOwnerStatus, claimUniversalOwner
  - `Sources/OmniCore/WindowTransaction.swift`: WindowTransactionContext, withTransaction
  - `Sources/OmniUI/HardwareBorderView.swift` & `HardwareBorderManager.swift`: NSPanel/NSWindow setup and coordinate mapping
  - Peer specs: `teamwork_preview_explorer_m0_1/spec.md` (WindowVisualTransform), `teamwork_preview_explorer_m0_3/spec.md` (WindowVisualTransformTests)
  - Gen6 Survey reports: `survey_gen6_1.md`, `survey_gen6_2.md`, `survey_gen6_3.md`
- **Key findings**:
  - `SLSTransactionSetWindowTransform` maps global screen coordinates to window-local surface coordinates ($p_{\text{surface}} = M \cdot p_{\text{screen}}$).
  - Committing `.identity` for resting windows misaligns surface coordinates to screen origin (the fatal `.identity` bug); resting windows must commit `Translation(-fx, -fy)`.
  - For native test panel, connection has full ownership; for foreign windows, cross-process mutations require Universal Ownership (`com.apple.private.skylight.universal-owner`).
  - The probe cleanly separates native vs foreign window paths, catches foreign window permission denials (`kCGErrorCannotComplete`), and restores baseline resting geometry before exit.
- **Unexplored areas**:
  - Live window mutations under multi-display topologies with negative display coordinates (covered by BorderGeometry and SpaceManager in M1/M2).

## Key Decisions Made
- Designed `CLIConfig` extensions (`probePrimitives: Bool`, `probeTargetWID: UInt32?`, `probeStepDelayMs: UInt32`).
- Defined C SPIs `omniwm_claim_universal_owner` and `omniwm_is_universal_owner` in `OmniBridge` to provide direct C grounding for `SLSSetUniversalOwner`.
- Designed `runProbePrimitives` as a self-contained, `@MainActor` isolated function in `main.swift` with dual output modes (formatted terminal banner and structured JSON).
- Integrated `WindowVisualTransform.concat` and `restingTransform` with `connection.withTransaction(synchronous: true)` for atomic execution.
- Guaranteed cleanup of native test panel via `defer` and restoration of baseline transform for foreign target windows.

## Artifact Index
- DISPATCH.md — incoming dispatch prompt
- BRIEFING.md — persistent working memory
- progress.md — liveness heartbeat
- spec.md — full technical specification for `omniblackd --probe-primitives [--target <wid>]`
- handoff.md — 5-component handoff report
