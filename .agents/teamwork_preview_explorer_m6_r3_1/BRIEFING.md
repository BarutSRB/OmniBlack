# BRIEFING — 2026-09-18T13:48:00Z

## Mission
Analyze and formulate the exact C fix in Sources/OmniBridge/OmniBridge.c to eliminate kernel EXC_GUARD AST (kGUARD_EXC_INVALID_NAME) SIGKILL during Mach port deallocation.

## 🔒 My Identity
- Archetype: explorer
- Roles: specialist, investigator
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: m6_r3

## 🔒 Key Constraints
- Read-only investigation — do NOT implement directly in source files
- Adhere strictly to API Selection Hierarchy and Swift 6 / C standards
- Write findings and patch to omnibridge_guard_fix.md and handoff.md

## Current Parent
- Conversation ID: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Updated: 2026-09-18T13:48:00Z

## Investigation State
- **Explored paths**: ORIGINAL_REQUEST.md, DISPATCH.md, teamwork_preview_challenger_m6_r2_1/handoff.md, Sources/OmniBridge/OmniBridge.c, Sources/OmniBridge/include/OmniBridge.h, Sources/OmniCore/WatchdogSupervisor.swift, Tests/OmniCoreTests/
- **Key findings**:
  - `mach_port_mod_refs` and `mach_port_deallocate` on invalid names trigger fatal kernel `EXC_GUARD AST` `SIGKILL` (`flavor=0x200`).
  - `mach_port_deallocate` on receive-only port triggers `EXC_GUARD AST` `SIGKILL` (`flavor=0x100`).
  - Informational query `mach_port_type` is non-destructive and safely returns `KERN_INVALID_NAME` (`15`).
  - `OmniBridge_DeallocateReceivePort` had zero type validation.
  - `OmniBridge_RecoverMachPort` used a stale `ptype` snapshot and unsafe `mach_port_deallocate` fallback on invalidated names.
  - Empirical 10-case safety C probe verified 100% pass rate with zero crashes and zero leaks using defensive pre-checks and step-by-step re-validation.
- **Unexplored areas**: None; complete analysis and verified patch produced.

## Key Decisions Made
- Added defensive `mach_port_type` pre-check in `OmniBridge_DeallocateReceivePort` before calling `mach_port_mod_refs`.
- Added re-validation of `mach_port_type` before each individual right step (`RECEIVE`, `SEND`, `SEND_ONCE`, `DEAD_NAME`) in `OmniBridge_RecoverMachPort`.
- Removed all unsafe `else { mach_port_deallocate(...); }` fallbacks.
- Verified patch applicability via `git apply --check` (exit code 0).

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/BRIEFING.md — Working memory index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/progress.md — Liveness heartbeat
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.patch — Machine-applicable git diff patch
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.md — Concrete plan and patch
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/handoff.md — 5-component handoff report
