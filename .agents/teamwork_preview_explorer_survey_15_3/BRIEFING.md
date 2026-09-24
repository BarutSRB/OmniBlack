# BRIEFING — 2026-09-23T14:12:35Z

## Mission
Technical survey and implementation reconnaissance of R6, R7, R9, and R10 (hardware snapshotting, shell surfaces/exclusive struts, power/idle/session management, and server-side shading effects).

## 🔒 My Identity
- Archetype: explorer
- Roles: technical survey, implementation reconnaissance, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_3
- Original parent: f674c174-2d29-4a10-bbff-c21e2aec6079
- Milestone: survey_15_3

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Swift 6 strict concurrency compliance
- Zero stub policy in analysis / recommendations
- Hierarchy of APIs: Restricted > Private > Public
- External Compositor boundary: no injection, no client patching
- Write only to your agent directory

## Current Parent
- Conversation ID: f674c174-2d29-4a10-bbff-c21e2aec6079
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/OmniBridge.c` (window capture via CGWindowListCreateImageFromArray)
  - `Sources/OmniUI/HardwareBorderWindow.swift` (single border window, movement group, levels)
  - `Sources/OmniCore/LiveWindowManager.swift` (usable tiling area, dyingWindows unmapping, syncToOverview)
  - `Sources/OmniCore/DwindleLayoutEngine.swift`, `NiriLayoutEngine.swift` (display areas, menubar height)
  - `Sources/OmniCore/MotionPolicy.swift`, `CompositorAnimationLoop.swift`, `WindowTransaction.swift`
  - macOS 27.2 system binaries in dyld cache: `SkyLight.framework`, `login.framework`, `DisplayServices.framework`, `IOKit.framework`
- **Key findings**:
  - R6: `SLSCaptureWindowsContentsToRectWithOptions` and `SLSHWCaptureWindowListInRect` provide direct display-pipeline hardware capture returning `(DP)` CGImages backed by `IOSurfaceRef`, eliminating public `CGWindowListCreateImageFromArray` and TCC prompts. Solves exit physics unmapping races via `GhostSurfaceWindow`.
  - R7: `SLSGetDisplayMenubarHeight` dynamically returns 30pt (or notch height on MacBooks), fixing the hardcoded 25.0pt bug. `ExclusiveStruts` generalized to 4 edges. `SLSSetDockRectWithReason` (MIG 30246 `_XSetDockRectWithReason`) publishes reserved space to WindowServer, updating `NSScreen.visibleFrame` OS-wide.
  - R9: `login.framework`'s `SACLockScreenImmediate()` delegates session locking cleanly. `SLSSecondsSinceLastInputEvent` reads the shared-memory `CGSScoreboard` in ~10ns. `IOPMAssertionCreateWithName` handles keep-awake assertions. `DisplayServicesSetPowerMode` and `SLSDisplayManagerRequestDisplaysIdle` handle DPMS. `IOPMSleepSystem` handles bindable sleep.
  - R10: `SLSTransaction` private opcodes cataloged: `0x69` (SetWindowCornerRadius), `0x86` (SetWindowContentBlurRadius), `0x04` (SetWindowBrightness). Bypasses `connection_holds_rights_on_window` Barrier B via Universal Owner (bit 25). Runtime capability probe with fallback to `HardwareBorderWindow` overlay rims.
- **Unexplored areas**: None. All 4 target domains thoroughly surveyed and verified empirically.

## Key Decisions Made
- Confirmed zero-stub, fully verified SPI signatures for all 4 domains.
- Authored publication-grade survey report in `survey_report.md`.
- Authored 5-component handoff report in `handoff.md`.

## Artifact Index
- DISPATCH.md — dispatch log
- progress.md — liveness heartbeat
- survey_report.md — detailed technical survey report (R6, R7, R9, R10)
- handoff.md — 5-component handoff report
