# BRIEFING — 2026-09-22T07:57:00-04:00

## Mission
Survey and technical investigation for R1: Empirical Verification & Stress Audit of Dock Replacement Subsystem in OmniBlack.

## 🔒 My Identity
- Archetype: explorer
- Roles: survey, empirical analysis, technical investigation
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_11_1
- Original parent: 1fcb312e-e2cb-4148-bf9e-234907d8c640
- Milestone: R1 / M6 (Dock Replacement Subsystem Audit & Roadmap)

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production code changes
- Write only to your own folder (.agents/teamwork_preview_explorer_survey_11_1/)
- Zero Stub Policy awareness
- Swift 6 strict concurrency compliance awareness
- Follow restricted > private > public API hierarchy

## Current Parent
- Conversation ID: 1fcb312e-e2cb-4148-bf9e-234907d8c640
- Updated: 2026-09-22T07:57:00-04:00

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/` (`OmniBridge.h`, `OmniBridge.c`)
  - `Sources/OmniCore/` (`MachDockServer.swift`, `WatchdogSupervisor.swift`, `SkyLightHotkeyEngine.swift`, `SpaceManager.swift`)
  - `Sources/omniblackd/` (`main.swift`)
  - `scripts/` (`dock_unload.sh`, `install.sh`)
  - `docs/02_mach_ipc/` (`dock_analysis.md`, `mach_ipc_catalog.md`, `spaces_architecture.md`, `system_daemons_ipc_audit.md`)
  - `docs/macosspacesrev/` (`SPACES_TRANSITION_APIS.md`, `ARCHITECTURE.md`, decompiled files)
  - `Tests/OmniCoreTests/` (`MachIPCTests.swift`, `MachIPCConcurrencyTests.swift`, `MachIPCAdversarialTests.swift`, `MachPortDeadNameStressTests.swift`, `WatchdogSupervisorBackoffTests.swift`, `WatchdogSupervisorAdversarialTests.swift`)
  - `/System/Library/LaunchAgents/com.apple.Dock.plist` & Dock.app binary strings
- **Key findings**:
  - `com.apple.dock.server`: OmniBlack implements full 52-routine MIG demuxer with real deserializers for 96501, 96507, 96508, 96509, 96519, 96547, 96548. Throughput >10,000 req/sec; test suite 100% passing across all Mach/Watchdog suites (50/50 tests).
  - Unloading `Dock.app` breaks native Cmd+Tab App Switcher (`AppSwitcher` / hotkeys registered by Dock), Spaces XPC switching (`com.apple.dock.spaces`), native Fullscreen transitions (`com.apple.dock.fullscreen` 20 opcodes), and auxiliary services (NotificationCenter, Launchpad, Sidecar).
  - `WatchdogSupervisor` provides exponential backoff ($delay = initial \times multiplier^{attempt-1} \le maxBackoff$), sliding window restart throttling, dead-name kernel notifications, and 3-tier fail-safe Apple Dock restoration.
- **Unexplored areas**: None within R1 scope. Ready for handoff synthesis.

## Key Decisions Made
- Fully cataloged all 52 MIG routines, 2 Spaces XPC opcodes, 20 Fullscreen XPC opcodes, and all 12 launchd MachServices declared by Dock.app.
- Formulated concrete 5-part architecture and implementation roadmap for Milestone M6.

## Artifact Index
- DISPATCH.md — record of orchestrator instructions
- progress.md — liveness and heartbeat log
- handoff.md — final 5-component report
