# BRIEFING — 2026-09-22T19:32:00Z

## Mission
Reverse-engineer and benchmark raw Mach message and MIG IPC communication with macOS Accessibility client ports, bypassing public HIServices/ApplicationServices frameworks.

## 🔒 My Identity
- Archetype: explorer
- Roles: explorer, reverse-engineer, performance analyst
- Working directory: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_2
- Original parent: 5bcbb18d-01b7-448a-aa02-9b8957255059
- Milestone: M13 Survey Channel 2 (Raw AX Mach IPC)

## 🔒 Key Constraints
- Read-only investigation — do NOT commit production code changes.
- Adhere strictly to AGENTS.md API Selection Hierarchy: Restricted SPI > Private SPI > Public API.
- All public AXUIElement APIs are banned in production paths.

## Current Parent
- Conversation ID: 5bcbb18d-01b7-448a-aa02-9b8957255059
- Updated: 2026-09-22T19:24:00Z

## Investigation State
- **Explored paths**:
  - Binary disassembly and memory inspection of `HIServices.framework`, `ApplicationServices.framework`, and `com.apple.hiservices-xpcservice`.
  - Disassembly of `_AXUIElementRegisterServerWithRunLoop`, `getServerPortFromCache`, `getClientPortFromCache`, `AXUIElementSetAttributeValue`, `_AXMIGSetAttributeValue`, `_XSetAttributeValue`, `_AXMIGCopyAttributeValue`, `_AXUIElementValidate`, `_isConnectionAllowedAPIAccess`, `clientSerializeWrapper`, `AXSerializeCFType`, `axValueSerialize`.
  - Empirical verification of `bootstrap_look_up2` for `"com.apple.axserver"` across Finder, Safari, Terminal.
  - Empirical latency benchmarking of public AX queries and WindowServer transaction commits.
- **Key findings**:
  - Service port name is `"com.apple.axserver"`, registered via `bootstrap_register2` and resolved via `bootstrap_look_up2`.
  - MIG Subsystem is `_AXXMIGAccessibilityClientDefs_subsystem` (Base: 860000, 21 routines, IDs 860000–860020).
  - Routine 860005 (`_AXMIGSetAttributeValue` / `_XSetAttributeValue`) handles `AXSize` resizing with reply 860105.
  - Complex Mach message with 2 descriptors (client notification port + OOL payload).
  - Public AX latency on macOS 27.2: Safari ~62µs, Finder ~416µs (spikes to 4ms). WindowServer transactions: ~14µs.
  - Serialization overhead is < 0.1% (~80ns); latency is 99.9% dominated by target process runloop scheduling and AppKit AutoLayout reflow.
  - No atomic multi-window resizing supported (strictly scalar, isolated process ports).
  - Stalled/beachballing target apps freeze synchronous callers; asynchronous dispatch loses synchronization.
- **Unexplored areas**: None for Channel 2.

## Key Decisions Made
- Fully documented wire protocol, C structure declarations, and packet layout in `survey.md`.
- Concluded that Channel 2 is an architectural dead-end for high-performance tiling window managers.
- Recommended Channel 3 (WindowServer CGS/SLS Transaction Geometry) as primary path and Channel 1 (Task Port In-Process Injection) as secondary path in `handoff.md`.

## Artifact Index
- `survey.md` — Exhaustive technical report on Channel 2 (Raw AX Mach IPC).
- `handoff.md` — 5-component hard handoff report with observations, logic chain, caveats, conclusion, and strategy.
- `progress.md` — Liveness heartbeat and milestone progress.
- `DISPATCH.md` — Log of incoming dispatches.
