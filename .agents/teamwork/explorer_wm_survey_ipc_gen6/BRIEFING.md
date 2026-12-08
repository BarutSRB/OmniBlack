# BRIEFING — 2026-09-27T18:36:30Z

## Mission
Comprehensive reverse engineering investigation of Mach IPC wire protocols, MIG routines (96500-96551), notification center bindings, WindowManager endpoints, and SPI headers in OmniBridge.

## 🔒 My Identity
- Archetype: explorer
- Roles: Mach IPC & SPI Header Reverse Engineering Explorer
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6
- Original parent: fb22fb65-2d16-482b-aeda-25c559016aa8
- Milestone: Stage Manager and Mission Control Mach IPC & SPI Survey

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production code
- Adhere to OmniBlack API Selection Hierarchy (Restricted SPI > Private API > Public API)
- Zero Stub Policy verification
- Write outputs only inside working folder (/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/)

## Current Parent
- Conversation ID: fb22fb65-2d16-482b-aeda-25c559016aa8
- Updated: 2026-09-27T18:27:02Z

## Investigation State
- **Explored paths**:
  - `/Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md`
  - `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
  - `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`
  - `/System/Library/LaunchAgents/com.apple.WindowManager.plist`
  - `/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e*` (`.03`, `.21`, `.25.dylddata`)
  - `WindowManagement.framework` and `WindowManager.framework`
  - `Sources/OmniBridge/include/` (`OmniBridge_WindowManager.h`, `OmniBridge_WindowManagement.h`, `OmniBridge_MachMIG.h`, `OmniBridge_SkyLightTransactions.h`, `OmniBridge.h`)
- **Key findings**:
  - Verified `Dock.app` Subsystem 96500 table (`0x2c2698`): 52 routines (41 active, 11 deprecated). 96551 is a NULL slot returning `MIG_BAD_ID`.
  - Discovered 7 critical wire protocol layout discrepancies in `OmniBridge_MachMIG.h`:
    1. Routine 96546 (`_DSXSetMiniView`) expects 52 bytes with `ProcessSerialNumber` at `0x20` (struct was 48B).
    2. Routines 96526, 96528, 96530, 96533 expect exactly 24 bytes (no NDR) but struct included NDR (32B).
    3. Routine 96516 (`GetSpecialPortReply`) sets 40 bytes; retCode is omitted on success (struct was 44B).
    4. Routine 96505 (`CopyPreferencesReply`) sets 56 bytes; retCode is omitted on success (struct was 60B).
    5. Routine 96530 (`GetWorkspacesAppBindingsReply`) sets 72 bytes; struct had 4-byte pad (76B).
    6. Routine 96519 is a registration handshake (36B reply); geometry is pushed asynchronously via 97008 (76B).
    7. Routine 96551 is deprecated/NULL in macOS 27.2.
  - Verified `WindowManager.app` launchd endpoints: `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`.
  - Identified selector mismatch in `OmniBridge_WindowManager.h`: `xpcGetExpectedFrameForTarget:...` vs `xpcGetExpectedFrameWithTarget:...`.
  - Verified all `SLSTransaction*` exports in `SkyLight.framework` and compiled all headers cleanly under Clang.
- **Unexplored areas**: None within scope. All tasks complete.

## Key Decisions Made
- Fully documented all routine IDs, stubs, offsets, wire structs, and discrepancies in `survey_report.md` and `handoff.md`.
- Maintained read-only status in production targets.

## Artifact Index
- `DISPATCH.md` — Initial dispatch message
- `BRIEFING.md` — Situational awareness and state
- `progress.md` — Liveness heartbeat and step tracking
- `survey_report.md` — Comprehensive survey report
- `handoff.md` — 5-component handoff report
