# BRIEFING — 2026-09-18T10:25:00Z

## Mission
Conduct an exhaustive technical survey and implementation plan for Requirement R2 (Replace Mach IPC Dummy Stubs with Real Dispatches)

## 🔒 My Identity
- Archetype: explorer
- Roles: survey, analysis, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_1
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: Requirement R2 Technical Survey

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Produce structured survey report at .agents/teamwork_preview_explorer_survey_1/survey_mach_ipc.md and handoff.md
- Send message to parent (42de128c-5478-4b64-beea-a1026b5d2e6e) with summary and path

## Current Parent
- Conversation ID: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Updated: 2026-09-18T10:25:00Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/OmniBridge.c:421-466` (OmniBridge_DockMachDemux and dummy stubs)
  - `Sources/OmniBridge/include/OmniBridge.h` (MIG definitions and headers)
  - `Sources/OmniCore/MachDockServer.swift` (Mach dock actor)
  - `Sources/OmniCore/DwindleLayoutEngine.swift` (BSP tree and tiling mutations)
  - `Sources/OmniUI/DesktopShellWindow.swift` (DesktopShellManager and multi-display wallpaper)
  - `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (native ARM64e disassembly of MIG subsystem table and stubs)
- **Key findings**:
  - Routine 96501 (`BounceAppTile`): Simple message, min size 44B, bundleId at offset 40, bounce_type at 40 + round_up(len, 4).
  - Routine 96507 (`MinimizeWindowWithTitle`): Complex message, size 72B, 1 OOL descriptor for title, `wid` at offset 60 (0x3C), `transaction_id` at offset 68.
  - Routine 96508 (`MinimizeManyWindowsWithTitle`): Complex message, size 68B, 1 OOL descriptor for window ID array, `widsCnt` at offset 60.
  - Routine 96509 (`RestoreWindowWithOrder`): Simple message, size 56B, `wid` at offset 40 (0x28), `order_window` at offset 44 (0x2C), `operation` at offset 48 (0x30).
  - Routine 96547 (`GetDesktopForDisplayAndSpace`): Simple request, returns 56B complex reply with 1 OOL descriptor for wallpaper path.
  - Routine 96548 (`SetDesktopForDisplayAndSpace`): Complex request with 1 OOL descriptor.
  - Logging strategy: Asynchronous Apple `os_log` with high-frequency debug gating on 96519 + lockless atomic counters for telemetry.
  - C-to-Swift callbacks: `OmniBridgeDockCallbacks` with `@convention(c)` function pointers wired to `MachDockServer.events()` and `DwindleLayoutEngine`.
- **Unexplored areas**: None for R2 survey scope.

## Key Decisions Made
- Reverse-engineered actual host `Dock.app` binary to obtain exact ARM64e struct layouts, argument offsets, and reply sizes.
- Formulated non-blocking logging using Apple `os_log` and atomic counters to preserve >100k req/s throughput.
- Designed `@convention(c)` callback table bridging C Mach responder thread directly into Swift 6 `MachDockServer.events()`.
- Authored comprehensive technical report in `survey_mach_ipc.md` and hard handoff in `handoff.md`.

## Artifact Index
- DISPATCH.md — Dispatch log
- BRIEFING.md — Situational awareness
- progress.md — Liveness heartbeat
- survey_mach_ipc.md — Detailed technical survey
- handoff.md — 5-component handoff report
