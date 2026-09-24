# BRIEFING — 2026-09-22T13:33:30Z

## Mission
Investigate and design dynamic introspection and runtime probing toolchain (DTrace, LLDB, Mach message monitor) against live WindowServer on SIP-disabled arm64e host.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_12_3/
- Original parent: 58d22b54-4539-42cc-8774-3e7afe862f57
- Milestone: survey_12

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Do NOT modify source code or tests outside working directory
- Adhere to API hierarchy: Restricted API > Private SPI > Public API
- Non-disruptive, crash-free, panic-free live probing against WindowServer

## Current Parent
- Conversation ID: 58d22b54-4539-42cc-8774-3e7afe862f57
- Updated: 2026-09-22T13:33:30Z

## Investigation State
- **Explored paths**:
  - Host execution environment: macOS 27.2 (26B5091g), Darwin 27.2.0, arm64e PAC, SIP disabled, NVRAM boot-args `amfi_get_out_of_my_way=1 ipc_control_port_options=0`, WindowServer PID 621 (`_windowserver`).
  - SkyLight shared cache (`0x19587D000`), symbol addresses and disassembly traces of `SLSTransactionCommit`, `_CGSTransactionCommitSync`, `_CGSTransactionCommitAsync`, `_XSetUniversalOwner`.
  - SkyLight MIG subsystems: `_CGXCGXServices_subsystem` (30000-30648, 648 routines), `_CGXCGXWindowServer_subsystem` (32000-32074, 74 routines), `_WSXServicesRelocated_subsystem` (33000-33029, 29 routines), `_CGXCGXRendezvous_subsystem` (29000-29042, 42 routines).
  - In-process primitives probe (`omniblackd --probe-primitives`), Apple Unified Logging (`log stream`), and dynamic Mach interposition.
- **Key findings**:
  - WindowServer interactive debugging halts risk 5–10s watchdog terminations; non-stopping DTrace/LLDB auto-continue/interposition required.
  - Transaction commits use MIG MsgIDs `30429` (Async), `30430` (Sync), and `30310` (Batch linear opcode stream).
  - `windowserver_mig_catalog.json` successfully extracted all 648 routines via LLDB python script.
  - `libmach_interposer.dylib` successfully intercepted live Mach messages between client and WindowServer.
- **Unexplored areas**: None within survey scope; toolchain fully designed, verified, and cataloged.

## Key Decisions Made
- Prioritized zero-root toolchains (in-process probe + `libmach_interposer.dylib` + offline LLDB extraction) alongside kernel DTrace scripts.
- Provided concrete test commands and safety rules to prevent WindowServer crashes.

## Artifact Index
- DISPATCH.md — Incoming task dispatch record
- BRIEFING.md — Persistent working memory
- progress.md — Liveness heartbeat
- analysis.md — Complete investigation report
- handoff.md — 5-component handoff report
- trace_mach_ipc.d — DTrace Mach IPC syscall tracing script
- trace_transactions.d — DTrace transaction latency tracing script
- lldb_dump_mig.py — LLDB standalone Python script for MIG extraction
- ws_probe.py — LLDB non-stopping breakpoint Python script
- mach_interposer.c — Source code for dynamic Mach trap interposer
- libmach_interposer.dylib — Compiled arm64e Mach trap interposer dylib
- windowserver_mig_catalog.json — Extracted catalog of all 648 MIG routines in _CGXCGXServices_subsystem
