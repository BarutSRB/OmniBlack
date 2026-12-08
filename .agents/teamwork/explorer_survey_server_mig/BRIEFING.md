# BRIEFING — 2026-09-26T06:23:45Z

## Mission
Survey and reverse engineer WindowServer daemon architecture, _SLXServer, MIG dispatch tables (29000-35000), session/bootstrap registration, and identify gaps in headers/defs for clean-room compositor implementation.

## 🔒 My Identity
- Archetype: explorer
- Roles: reverse engineer, system analyst, surveyor
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig
- Original parent: 41747407-21ba-4124-89e8-f6e3e63ef04b
- Milestone: R1 & R6 Survey

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Do NOT edit codebase source files
- Adhere strictly to API Selection Hierarchy (Restricted SPI > Private SPI > Public API)
- Pure read-only inspection of binaries, docs, headers, and scripts

## Current Parent
- Conversation ID: 41747407-21ba-4124-89e8-f6e3e63ef04b
- Updated: 2026-09-26T06:23:45Z

## Investigation State
- **Explored paths**:
  - `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer` (otool, lldb)
  - `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` (dyld shared cache, lldb, python)
  - `/System/Library/LaunchDaemons/com.apple.WindowServer.plist` (service ports)
  - `docs/01_windowserver/`, `docs/02_mach_ipc/`, `docs/COMPONENT_PARITY_MAP.md`
  - `Sources/OmniBridge/include/OmniBridge_MachMIG.h`, `OmniBridge_SkyLightTransactions.h`
  - `scripts/probes/lldb_dump_mig.py`, `ws_probe.py`, `mach_interposer.c`
- **Key findings**:
  - `WindowServer` binary drops privileges to UID/GID 88 (`_windowserver`), configures `TMPDIR`/`DARWIN_CACHE_DIR`, initializes sandbox `com.apple.WindowServer`, and tail-calls `_SLXServer`.
  - `_SLXServer` at `0x18275a134` executes `WSInitialize`, registers bootstrap services `com.apple.windowserver` (`sRootPort`) and `com.apple.windowserver.active` (`sActivePort`), and runs `server_loop` -> `CGXRunOneServicesPass` (infinite loop).
  - All 860 MIG routines (808 WindowServer across 6 subsystems + 52 Dock) verified with addresses, ranges, and demuxers.
  - Security model decompiled: `CGXConnection->flags` (+0x88) Bit 25 (`0x02000000`) is Universal Owner; Bit 26 is Window Manager; Bit 27 is System Gestures; Bit 28 is Screen Capture Direct; Bit 29 is Virtual Display. Secondary `capabilities` at `+0x2e0` holds bits 3-6 (expanse, windowmanager, capturegroupmodifier, statusbar/notificationcenter).
  - MIG 30002 (`_XSetOtherUniversalConnection`) allows Bit-25 holder to delegate Bit 25 to any CID asynchronously without target checks.
  - Critical gaps identified: `OmniBridge_MachMIG.h` only covers 54 request structs (41 Dock, ~13 WindowServer); 795 routines lack structs; ZERO MIG `.defs` exist in the repository; no automated empirical ABI validation test harness in `scripts/probes/`.
- **Unexplored areas**: None within the survey scope of R1 and R6.

## Key Decisions Made
- Fully documented all 6 SkyLight MIG subsystems (29000, 30000, 32000, 33000, 34000, 35000) and Dock (96500).
- Delivered publication-grade survey report at `survey_report.md` (46 KB).
- Delivered 5-component hard handoff at `handoff.md`.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/DISPATCH.md — Recorded dispatch message
- /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/BRIEFING.md — Situational awareness working memory
- /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/progress.md — Progress and heartbeat tracking
- /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/survey_report.md — Comprehensive findings
- /Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/handoff.md — 5-component handoff report
