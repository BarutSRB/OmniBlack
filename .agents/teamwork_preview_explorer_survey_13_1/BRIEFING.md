# BRIEFING — 2026-09-22T19:35:00Z

## Mission
Investigate and benchmark Channel 1: In-process injection & native client hooks for third-party macOS window layout resizing in a SIP-disabled arm64e environment.

## 🔒 My Identity
- Archetype: explorer
- Roles: reverse-engineer, benchmark, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_1
- Original parent: 5bcbb18d-01b7-448a-aa02-9b8957255059 (teamwork_preview_orchestrator_13)
- Milestone: M1_survey_channel_1

## 🔒 Key Constraints
- Read-only investigation — do NOT commit production code changes
- Restricted API > Private API > Public API (public AX APIs strictly banned)
- All analyses backed by empirical observations, exact file paths, line numbers, and tool results

## Current Parent
- Conversation ID: 5bcbb18d-01b7-448a-aa02-9b8957255059
- Updated: 2026-09-22T19:25:00Z

## Investigation State
- **Explored paths**:
  - `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md`
  - `/Users/barut/OmniBlack/AGENTS.md`
  - `/Users/barut/OmniWM/Refrences/yabai/src/osax/` (`loader.m`, `payload.m`)
  - Live target processes: Google Chrome, Safari, Calendar, Commander One, Dock, Finder
  - `scripts/probes/test_tfp.c`, `scripts/probes/appkit_resize_benchmark.m`, `scripts/probes/ipc_main_dispatch_benchmark.m`
- **Key findings**:
  - `task_for_pid` requires EUID 0 even with SIP disabled; ad-hoc entitlements fail.
  - Chrome enforces Hardened Runtime and Library Validation (`0x12a00`), Safari enforces Library Validation (`0x2000`), Calendar/Commander One enforce App Sandbox.
  - `dyld` strips `DYLD_INSERT_LIBRARIES` on restricted/sandboxed binaries.
  - AppKit sizing requires main-thread dispatch; Mach IPC transit is ~84 µs but loaded main-thread dispatch latency is 1.75–6.25 ms.
  - Chrome/Safari use multi-process rendering (Renderer/WebProcess) taking 15–40 ms per DOM reflow, rendering 120Hz continuous native view reflow impossible.
  - Grouped multi-window sizing cannot be visually synchronized across independent runloops.
  - Recommended hybrid architecture: 120Hz WindowServer affine transforms during motion, followed by asynchronous 1:1 physical bounds settle and transform reset.
- **Unexplored areas**: None for Channel 1.

## Key Decisions Made
- Concluded investigation of Channel 1.
- Documented findings in `survey.md` and `handoff.md`.

## Artifact Index
- DISPATCH.md — Recorded dispatch instructions
- BRIEFING.md — Situational awareness
- progress.md — Liveness heartbeat
- survey.md — Exhaustive technical survey report
- handoff.md — 5-component handoff report
- scripts/probes/test_tfp.c — Task for PID probe
- scripts/probes/appkit_resize_benchmark.m — AppKit sizing latency benchmark
- scripts/probes/ipc_main_dispatch_benchmark.m — Mach IPC to main thread dispatch benchmark
- scripts/probes/ipc_loaded_main_dispatch_10ms.m — Loaded runloop 120Hz stress benchmark
