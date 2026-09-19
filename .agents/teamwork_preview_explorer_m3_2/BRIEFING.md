# BRIEFING — 2026-09-18T12:00:00Z

## Mission
Deep technical exploration, memory lifecycle proofs, and drop-in C/Swift code formulation for Requirement R5: Dead-Name Deallocation & Mach Namespace Cleanup.

## 🔒 My Identity
- Archetype: explorer
- Roles: read-only investigation, code analysis, synthesis
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2
- Original parent: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Milestone: Milestone 3 (Requirement R5: Dead-Name Deallocation & Mach Namespace Cleanup)

## 🔒 Key Constraints
- Read-only investigation — do NOT modify project source code
- Only write within /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/
- Maintain zero warnings under Swift 6 strict concurrency
- Ground all findings with exact file paths and line numbers
- Provide drop-in C/Swift code and memory lifecycle proofs

## Current Parent
- Conversation ID: 42de128c-5478-4b64-beea-a1026b5d2e6e
- Updated: 2026-09-18T12:00:00Z

## Investigation State
- **Explored paths**:
  - `Sources/OmniBridge/OmniBridge.c:1046–1115`
  - `Sources/OmniBridge/include/OmniBridge.h:308–333`
  - `Sources/OmniCore/WatchdogSupervisor.swift:80–197`, `315–361`
  - `Tests/OmniCoreTests/Phase5IntegrationTests.swift:520–774`
  - Darwin XNU SDK headers: `<mach/notify.h>`, `<mach/message.h>`, `<servers/bootstrap.h>`
- **Key findings**:
  - Discovered 4-byte offset displacement bug in `DeadNameNotificationMsg` (`mach_msg_body_t` vs `NDR_record_t`) placing `not_port` at offset 28 instead of 32, corrupting dead port receipt.
  - Discovered trailer truncation bug where `mach_msg` buffer $< 104$ bytes risks `MACH_RCV_TOO_LARGE`.
  - Discovered Darwin kernel increments dead name user reference count ($u_{DN} = 2$) upon delivering `MACH_NOTIFY_DEAD_NAME`. Single deallocation leaves $u_{DN} = 1$, leaking kernel port table entries.
  - Proved that `mach_port_mod_refs(task, target, MACH_PORT_RIGHT_DEAD_NAME, -urefs)` completely unmaps port (`KERN_INVALID_NAME = 15`), achieving 0 kernel leaks.
  - Formulated drop-in C code for `OmniBridge.c` and Swift code for `WatchdogSupervisor.swift` / `FailSafeRecovery`.
- **Unexplored areas**:
  - None within Milestone 3 / Requirement R5 dead-name deallocation scope.

## Key Decisions Made
- Use `NDR_record_t` and `mach_msg_max_trailer_t` for `DeadNameNotificationMsg`.
- Exhaust all urefs via `mach_port_mod_refs(..., -urefs)` for all port rights.
- Wire `deadNameNotifyPort` and `monitoredServicePort` directly into `WatchdogSupervisor` actor with automatic draining upon termination.

## Artifact Index
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/DISPATCH.md — Dispatch orders
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/BRIEFING.md — Situational awareness
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/progress.md — Liveness heartbeat
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/dead_name_plan.md — Detailed technical report
- /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m3_2/handoff.md — 5-component handoff report
