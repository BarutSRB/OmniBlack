# BRIEFING — 2026-09-23T14:12:40Z

## Mission
Technical survey and root-cause reconnaissance of test baseline/M3 challenger failures, R1 push event stream/IPC, and R2/R3 window raise & symbolic hotkeys/native tiling disarm.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_1
- Original parent: f674c174-2d29-4a10-bbff-c21e2aec6079
- Milestone: Survey & Reconnaissance for Phase 15

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Swift 6 Strict Concurrency compliance context
- AGENTS.md API Selection Hierarchy (Restricted > Private > Public)
- No code modification in Sources/ or Tests/

## Current Parent
- Conversation ID: f674c174-2d29-4a10-bbff-c21e2aec6079
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Tests/OmniCoreTests/Milestone3AnimationChallengerTests.swift`
  - `Tests/OmniCoreTests/Milestone3BackdropAndLifecycleChallengerTests.swift`
  - `Tests/OmniCoreTests/HardwareDownscaleAdversarialTests.swift`
  - `Tests/OmniCoreTests/RestrictedSPIParityTests.swift`
  - `Sources/OmniCore/LiveWindowManager.swift` (lines 840-880, 1017-1070, 1200-1280, 1865-1940, 2360-2440)
  - `Sources/OmniCore/PhysicsEngine.swift` (lines 365-401)
  - `Sources/OmniCore/IPCSocketServer.swift` (lines 870-1150)
  - `Sources/OmniCore/WindowServerEventObserver.swift` (lines 1-256)
  - `Sources/OmniBridge/OmniBridge.c` (lines 220-260, 870-910, 2470-2520)
  - Reference implementations: `/Users/barut/OmniWM/OmniWM/Sources/OmniWM/Core/PrivateAPIs.swift`, `/Users/barut/OmniWM/Refrences/yabai/src/window_manager.c`, `/Users/barut/OmniWM/Refrences/alt-tab-macos/`
- **Key findings**:
  1. M3 Challenger Exit Physics failures (15 issues across 2 suites) are caused by `Task { @MainActor [weak self] in self?.handleDyingWindowSettled(wid: settledWID) }` at `LiveWindowManager.swift:1277`. Test threads run in background cooperative pool; synchronous stepping finishes before asynchronous MainActor task executes.
  2. Collateral test failures in `RestrictedSPIParityTests` and `HardwareDownscaleAdversarialTests` are caused by hardcoded window ID `103` colliding with a real WindowServer window on the host Mac (owned by Claude, layer 1000), causing `classifyWindowViaWindowServer` to classify it as floating dialog.
  3. Window-specific raise requires chaining `_SLPSSetFrontProcessWithOptions` with `SLPSPostEventRecordTo(&psn, ...)` (256-byte event record: event type 0x0D with 0x01/0x02 for focus handoff, plus synthetic mouseDown 0x01 and mouseUp 0x02 for key window elevation).
  4. Symbolic hotkey enumeration and disarming verified live: 218 hotkeys exist; `SLSSetSymbolicHotKeyEnabled(hk, false)` disarms Mission Control (32), Spaces switches (79, 80, 81-90). Disarming persists across exits, requiring deterministic restoration.
  5. Native tiling disarm requires setting `EnableTilingByEdgeDrag`, `EnableTopTilingByEdgeDrag`, `EnableTilingOptionAccelerator`, and `EnableTiledWindowMargins` to false in `com.apple.WindowManager`, and detecting tile spaces via `SLSSpaceGetType(cid, spaceID) == 2`.
- **Unexplored areas**: None for survey scope.

## Key Decisions Made
- Fully documented root causes and concrete architectural blueprints for R1, R2, and R3. Delivering detailed survey_report.md and handoff.md.

## Artifact Index
- survey_report.md — Comprehensive technical survey report
- handoff.md — 5-component handoff report
- progress.md — Liveness heartbeat
