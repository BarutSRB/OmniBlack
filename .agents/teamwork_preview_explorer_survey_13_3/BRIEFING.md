# BRIEFING — 2026-09-22T19:33:00Z

## Mission
Investigate and benchmark WindowServer CGS / SkyLight private window resizing and geometry reflow notification mechanisms (Channel 3).

## 🔒 My Identity
- Archetype: Explorer
- Roles: Investigation, Reverse-Engineering, Benchmarking, Evidence Synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3
- Original parent: 5bcbb18d-01b7-448a-aa02-9b8957255059 (teamwork_preview_orchestrator_13)
- Milestone: Channel 3 Investigation (WindowServer CGS Connection Event Injection & SkyLight Private Geometry)

## 🔒 Key Constraints
- Read-only investigation — do NOT commit production code changes.
- Restricted SPI > Private SPI > Public API (public AX APIs are strictly banned).
- Evidence-backed findings with file paths, line numbers, tool outputs, and benchmarks.

## Current Parent
- Conversation ID: 5bcbb18d-01b7-448a-aa02-9b8957255059
- Updated: 2026-09-22T19:25:00Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniCore/WindowTransaction.swift:175-209` (`setTile`, `setLockedBounds`, affine downscale fallback)
  - `Sources/OmniBridge/OmniBridge.c`, `OmniBridge.h`, `OmniBridge_MachMIG.h`, `OmniBridge_SkyLightTransactions.h`
  - `docs/01_windowserver/` & `docs/02_mach_ipc/` (MIG catalogs, SkyLight exports, WindowServer architecture)
  - Disassembled `SLSPostNotificationToConnection` (MIG 30123) and `SLSTransactionPostNotificationToConnection`
  - Deployed dynamic DYLD interposer on AppKit runtime tracing CGS notification registrations
  - Live empirical tests against Chrome (PID 24881), Safari (PID 24825), Calendar (PID 25044), and Commander One (PID 9068)
- **Key findings**:
  - Setting window bounds/shape in WindowServer (`SLSSetWindowShape`, `SLSTransactionSetWindowLockedBounds`) is strictly compositor-side; WindowServer does NOT notify or command the client app to reallocate its backing surface or reflow subviews.
  - WindowServer broadcasts 806 (`WindowMoved`) and 807 (`WindowResized`) to external observers, but AppKit/WebKit/Chromium do NOT register for 807 and have no incoming resize event handler.
  - MIG routine 30123 (`_XPostNotificationToConnection`) enables injecting notifications into a client's CGS connection, but live client apps ignore 807 completely (sub-10-microsecond execution, zero crash, zero geometry change).
  - No private MIG routine in 30000+, 32000+, or 33000+ commands client-side layout reflow.
  - Channel 3 is architecturally unviable for client view reflow; client view reflow MUST be commanded in-process (Channel 1) or via raw target accessibility Mach IPC (Channel 2).
- **Unexplored areas**: None; all 5 prompt objectives investigated and empirically verified.

## Key Decisions Made
- Channel 3 decisively analyzed and benchmarked with live process data; producing exhaustive technical report in `survey.md` and 5-component handoff in `handoff.md`.

## Artifact Index
- DISPATCH.md — Initial dispatch instructions
- BRIEFING.md — Working memory and identity
- progress.md — Liveness heartbeat and task progress
- survey.md — Exhaustive technical report
- handoff.md — 5-component handoff report
