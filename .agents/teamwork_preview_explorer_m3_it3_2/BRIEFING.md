# BRIEFING — 2026-09-22T04:55:00Z

## Mission
Deep-dive investigation into display geometry and screen parameter update handling for SpecialWorkspaceBackdropPanel in LiveWindowManager.swift to support dynamic geometry updates and display lifecycle cleanup/migration.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_it3_2
- Original parent: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Milestone: Milestone 3 Iteration 3

## 🔒 Key Constraints
- Read-only investigation — do NOT implement directly in production or test files
- Follow API Selection Hierarchy (Restricted > Private > Public)
- Comply with Swift 6 strict concurrency checks
- 5-Component Handoff Report in handoff.md
- All findings backed by verified file paths, lines, and test cases

## Current Parent
- Conversation ID: 9200cf59-708f-4c5d-b05b-8e2687eddf63
- Updated: 2026-09-22T04:55:00Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/LiveWindowManager.swift`: `setDisplayTilingArea`, `handleScreenParametersChanged`, `refreshDisplayGeometries`, `backdropPanels`, `showBackdrop`, `closeBackdrop`, `migrateBackdrop`, `handleWindowDestroyed`.
  - `Sources/OmniCore/SpecialWorkspaceManager.swift`: `SpecialWorkspaceBackdropPanel`, `toggleSpecialWorkspace`, `removeWindow`, `displayHostingSpecial`, `migrateRect`.
  - `Sources/OmniCore/LiveEventCoordinator.swift`: display reconfiguration hooks and screen change notifications.
  - `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`: challenger stress tests.
  - `Tests/OmniCoreTests/LiveWindowManagerConcurrencyTests.swift`: concurrency background callers.
- **Key findings**:
  1. `setDisplayTilingArea` and `handleScreenParametersChanged` never update `backdropPanels[displayID]`, causing `testScreenParametersChangedUpdatesBackdropPanelFrame` to fail.
  2. Because `backdropPanels` is `@MainActor` isolated while `LiveWindowManager` can be called from background threads or synchronous `@MainActor` unit tests, synchronization must branch between `MainActor.assumeIsolated` and `Task { @MainActor }`.
  3. `refreshDisplayGeometries` does not purge disconnected displays from `displayTilingAreas` or dismiss orphaned `backdropPanels`.
  4. Coordinates pass directly in Quartz coordinate space without inversion.
- **Unexplored areas**: None within the scope of this investigation.

## Key Decisions Made
- Provided complete method signatures, synchronization pattern, and line edits for worker implementation.
- Formulated `updateBackdropPanelGeometry` and `cleanupDisconnectedBackdrops` `@MainActor` helpers and `syncBackdropPanelGeometry` dispatch helper.
- Coordinated with Finding 1 (`handleWindowDestroyed` autoclose) to ensure total backdrop lifecycle integrity.

## Artifact Index
- `DISPATCH.md` — Initial incoming dispatch record
- `BRIEFING.md` — Situational awareness and working memory
- `progress.md` — Liveness heartbeat
- `analysis.md` — Comprehensive deep-dive investigation report
- `handoff.md` — 5-component self-contained handoff report
