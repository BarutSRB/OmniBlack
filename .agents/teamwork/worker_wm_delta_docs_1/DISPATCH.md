# DISPATCH for worker_wm_delta_docs_1

## 2026-09-26T03:30:00Z

You are worker_wm_delta_docs_1, an implementation worker (teamwork_preview_worker).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/worker_wm_delta_docs_1
Your parent is: teamwork_preview_orchestrator_4 (conversation ID: 4217235b-c413-49fe-898b-edc142c80e14)
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z)
Authoritative scope document: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_4/SCOPE.md

Input Reports:
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_docs_1/survey_docs_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/survey_ipc_report.md

Exclusive Write Ownership:
- docs/01_windowserver/
- docs/02_mach_ipc/
- docs/macosspacesrev/
- docs/COMPONENT_PARITY_MAP.md

Mandatory Integrity Warning:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Tasks:
1. Audit and directly expand existing documentation files without duplicating files:
   a. In docs/01_windowserver/: Expand with newly recovered SLSTransaction opcodes (0x0B–0x24, 0x69 corner radius, 0x86 blur radius, 0x88 3D transform, 0x8C trusted for obscuring, 0x8E touch corner resize region), window tags (kCGSWindowTagStageManagerExclude, kCGSWindowTagTilingSnapPreview), and transaction serialization/commit lifecycles.
   b. In docs/02_mach_ipc/: Fully document all 52 com.apple.dock.server MIG routines (routine IDs 96500–96551, 41 active, 11 deprecated), exact byte sizes, complexity flags, OOL memory descriptors, port passing semantics, routine 96519 registration handshake, and server push notification (ID 97008 / 0x17af0).
   c. In docs/macosspacesrev/ & docs/COMPONENT_PARITY_MAP.md: Correct the misconception that CGS space symbols were removed in macOS 13+. Document that CoreGraphics re-exports 911 CGS/SLS symbols via LC_REEXPORT_DYLIB and that the restriction is entitlement gating (com.apple.private.dock.spaces / bit 25), not symbol removal.
2. Ensure all markdown documents are structurally pristine, highly technical, and accurately reference reverse-engineered disassembly.
3. Write a completion report to /Users/barut/OmniBlack/.agents/teamwork/worker_wm_delta_docs_1/worker_delta_docs_report.md and author a structured handoff.md in your working directory.
4. Send a message to parent when complete.
