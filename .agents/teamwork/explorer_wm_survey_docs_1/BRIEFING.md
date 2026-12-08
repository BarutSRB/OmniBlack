# BRIEFING — 2026-09-26T03:26:30Z

## Mission
Comprehensive audit and delta expansion plan of existing reverse-engineering docs and headers/sources for WindowManager, SkyLight, WindowServer, and Dock Mach IPC.

## 🔒 My Identity
- Archetype: teamwork_preview_explorer
- Roles: explorer, analyst, synthesist
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_docs_1
- Original parent: 4217235b-c413-49fe-898b-edc142c80e14
- Milestone: WindowManager reverse engineering audit and documentation gap analysis

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Adhere strictly to API Selection Hierarchy (Restricted > Private > Public)
- Adhere to External Compositor Boundary (no process injection)
- Only write metadata, reports, and handoffs in own agent directory (.agents/teamwork/explorer_wm_survey_docs_1/)
- Never place source code or tests in .agents/teamwork/
- Swift 6 strict concurrency compliance and zero-stub policy awareness

## Current Parent
- Conversation ID: 4217235b-c413-49fe-898b-edc142c80e14
- Updated: not yet

## Investigation State
- **Explored paths**:
  - `docs/01_windowserver/` (12 files)
  - `docs/02_mach_ipc/` (7 files)
  - `docs/macosspacesrev/` (all decompilations and research)
  - `docs/COMPONENT_PARITY_MAP.md`, `docs/03_mission_control/`, `docs/04_hardware_borders/`
  - `Sources/OmniBridge/include/` (all 5 C headers)
  - `Sources/OmniBridge/OmniBridge.c`
  - `Sources/OmniBlack/` (`WindowTransaction.swift`, `ClientResizeBridge.swift`, `MachDockServer.swift`, `SpaceManager.swift`)
  - Mach-O binaries: `/System/Library/PrivateFrameworks/WindowManager.framework`, `/System/Library/PrivateFrameworks/WindowManagement.framework`, `/System/Library/CoreServices/Dock.app`, `/System/Library/CoreServices/WindowManager.app`
- **Key findings**:
  - Dual framework: Swift-native `WindowManager.framework` (Stage Manager toggles, 21 native tiling positions, space change deltas) vs ObjC/C `WindowManagement.framework` (stage models, transactions, client-side resize requests).
  - Recovered exact 21 tiling positions: top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight, quarters, rightQuarters, leftThreeUp, rightThreeUp, topThreeUp, bottomThreeUp, leftAndRight, rightAndLeft, topAndBottom, bottomAndTop, fill, center, untile.
  - Launchd MachServices: `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`. Entitlements: `com.apple.private.skylight.windowmanager` (bit 26) and `com.apple.private.dock.spaces`.
  - Codebase bugs found: Opcode collision in `OmniBridge_SkyLightTransactions.h` (`kSLSTransactionOpcodeSetWindowLockedBounds` and `kSLSTransactionOpcodeSetWindowBrightness` both 0x04; brightness is 0x19); Zero Stub violation in `OmniBridge.c:1859-1872` (45 of 52 Dock MIG routines returning blanket `KERN_SUCCESS`).
  - Documentation drift resolved: CGS space symbols are NOT removed in macOS 27; dynamically re-exported by CoreGraphics via `LC_REEXPORT_DYLIB` to SkyLight.
- **Unexplored areas**: None. Comprehensive survey is complete.

## Key Decisions Made
- Fully documented the 21 discrete tiling cases and Swift ABI entry points.
- Defined exact delta expansion specifications for existing docs files without duplicates.
- Designed complete specification for new `docs/05_windowmanager/` module (5 docs).
- Identified and detailed exact code fixes for `OmniBridge_SkyLightTransactions.h`, `OmniBridge_MachMIG.h`, and `OmniBridge.c`.

## Artifact Index
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_docs_1/survey_docs_report.md` — Comprehensive Survey & Gap Analysis Report (Complete)
- `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_docs_1/handoff.md` — 5-Component Handoff (In progress)
