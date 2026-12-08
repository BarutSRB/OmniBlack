# BRIEFING — 2026-09-26T03:18:34Z

## Mission
Reverse engineer Mach IPC wire protocols, MIG routines, message structures, and transaction systems (com.apple.dock.server, SLSTransaction, Space management).

## 🔒 My Identity
- Archetype: explorer
- Roles: teamwork_preview_explorer, Mach IPC analysis, MIG wire protocol reverse engineering
- Working directory: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1
- Original parent: 4217235b-c413-49fe-898b-edc142c80e14
- Milestone: WindowManager Reverse Engineering & Mach IPC Wire Protocols

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Do NOT modify production code or existing project files directly
- Output comprehensive report to survey_ipc_report.md and self-contained handoff.md
- Adhere strictly to OmniBlack API hierarchy (Restricted > Private > Public)
- Respect external compositor boundary (no in-process injection)

## Current Parent
- Conversation ID: 4217235b-c413-49fe-898b-edc142c80e14
- Updated: 2026-09-26T03:18:34Z

## Investigation State
- **Explored paths**:
  - `Dock.app` (`/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`): Disassembled all 52 MIG routines (41 active, 11 deprecated) of `com.apple.dock.server` (base 96500..96551). Extracted exact request sizes, complexity flags, OOL memory descriptors, port descriptors, and reply formats.
  - `WindowManager.app` (`/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`) & `WindowManager.framework`: Disassembled `AdminXPCConnection`, `AdminXPCListener`, `AgentXPCProxy`. Extracted `AgentXPCProxyServerInterface` (53 XPC methods) and `AgentXPCProxyClientInterface` (12 callbacks).
  - Launchd endpoints: `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`, `com.apple.dock.server`, `com.apple.dock.spaces`, `com.apple.dock.fullscreen`.
  - `SkyLight.framework`: Verified `SLSTransaction` wire protocol, LEB128 packed64 encoding, opcodes 0x01..0x8E, resting transform invariant, CAFenceHandle presentation tokens.
  - `Sources/OmniBridge/include/` & `Sources/OmniBridge/OmniBridge.c`: Audited existing headers and identified gaps in reply struct definitions and `OmniBridge_DockMachDemux`.
- **Key findings**:
  - `com.apple.dock.server` has 41 active stubs and 11 deprecated slots. Detailed exact layouts for OOL requests/replies (96500, 96505, 96506, 96507, 96508, 96545, 96547, 96548, 96549, 96550) and port descriptors (96515, 96516, 96519, 96539, 96541, 96543, 96544).
  - Routine 96519 (`GetRectAndOrientation`) is a dual-function mechanism: registers client notification port, and Dock pushes updates via message ID `0x17af0` (97008, 76 bytes).
  - Returning a blanket 36-byte `OmniMIGSimpleReply` for all Dock routines in `OmniBridge.c` risks client memory deserialization traps for routines expecting larger replies (e.g. 96518: 72B, 96526: 48B, 96528: 56B, 96530: 72B, 96505: 56B with OOL descriptor).
  - Identified complete XPC protocols for `WindowManager.framework` Stage Manager coordination.
- **Unexplored areas**: None for this milestone. Full IPC protocol reverse engineering completed.

## Key Decisions Made
- Reverse engineered all 52 `com.apple.dock.server` MIG routines directly against arm64e disassembly in `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`.
- Formulated exact C struct definitions adhering to `#pragma pack(push, 4)` and Mach 3.0 LP64 rules.
- Documented full `AgentXPCProxyServerInterface` and `AgentXPCProxyClientInterface` Objective-C protocol signatures for Stage Manager external integration.
- Authored comprehensive report in `survey_ipc_report.md`.

## Artifact Index
- DISPATCH.md — Task assignment and instructions
- BRIEFING.md — Working memory and identity
- progress.md — Liveness heartbeat
- survey_ipc_report.md — Comprehensive survey report
- handoff.md — 5-component handoff report
