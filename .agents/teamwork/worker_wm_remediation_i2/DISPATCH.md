# DISPATCH for worker_wm_remediation_i2

You are worker_wm_remediation_i2, an implementation worker (teamwork_preview_worker).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/worker_wm_remediation_i2
Your parent is: teamwork_preview_orchestrator_4 (conversation ID: 4217235b-c413-49fe-898b-edc142c80e14)
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z)
Authoritative scope document: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_4/SCOPE.md

Input Remediation Plans:
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_code_i2/remediation_code_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_headers_i2/remediation_headers_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_docs_i2/remediation_docs_report.md
- /Users/barut/OmniBlack/.agents/teamwork/auditor_wm_integrity_1/handoff.md
- /Users/barut/OmniBlack/.agents/teamwork/reviewer_wm_headers_code_1/handoff.md

Exclusive Write Ownership:
- docs/05_windowmanager/
- Sources/OmniBridge/include/
- Sources/OmniBridge/OmniBridge.c
- Tests/OmniCoreTests/

Mandatory Integrity Warning:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Remediation Tasks to Execute:
1. Sources/OmniBridge/OmniBridge.c:
   - Remove the dummy facade stub `WindowManagerSynchronouslyTileWindow` (lines 2361–2377). OmniBlack's native window tiling is fully implemented in Swift via `OmniTilingEngine` / `WindowTransactionContext` using restricted SkyLight `SLSTransactionSetWindowLockedBounds` (0x04) and `SLSTransactionSetWindowTransform` (0x01).
   - In `OmniBridge_DockMachDemux`:
     a) Relocate the `switch (msg_id)` for deprecated routines (96502, 96503, 96510, 96513, 96514, 96532, 96534–96537, 96551) to the very top (before any size checks) so they always return `MIG_BAD_ID` (-303).
     b) Remove the line 1904 bare-header bypass (`if (request->msgh_size == sizeof(mach_msg_header_t)) return KERN_SUCCESS;`).
     c) Add proper descriptor cleanup: deallocate incoming Mach port rights via `mach_port_deallocate` for routines 96539, 96541, 96543, 96544; deallocate incoming OOL memory pages via `vm_deallocate` for routines 96545, 96548, 96549, 96550.
   - In `WMWindowTilingPositionName`, add `case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";`.
2. Sources/OmniBridge/include/OmniBridge_WindowManager.h:
   - Remove the declaration of `WindowManagerSynchronouslyTileWindow`.
   - Remove fabricated `@interface WindowManager` and `@interface WindowManagerTilingPositionRequest` (and `@class WindowManagerTilingPositionRequest;`).
   - Retain authentic protocols `@protocol AgentXPCProxyServerInterface` and `@protocol AgentXPCProxyClientInterface`, with documentation of the real runtime class `WindowManager.WindowManagerXPCTilingPositionRequest`.
3. Sources/OmniBridge/include/OmniBridge_WindowManagement.h:
   - Add `WMWindowTilingPositionBottomThreeUp = 21` to `WMWindowTilingPosition`.
4. Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h:
   - Clean up draft opcode duplicate aliases (lines 26–41) to match the authoritative 1-to-1 table in `docs/01_windowserver/skylight_transaction_architecture.md`.
5. docs/05_windowmanager/05_NATIVE_TILING_ENGINE.md:
   - Apply the verified drop-in replacement from `explorer_wm_remediation_docs_i2/remediation_docs_report.md`: remove fabricated Swift mangled symbol strings, document `-[AgentXPCProxyServerInterface xpcTileWindow:completion:]` and `WindowManager.WindowManagerXPCTilingPositionRequest`, and align all 21 tiling cases.
   - Synchronize minor references in `README.md`, `07_ENTITLEMENTS_AND_SECURITY.md`, and `08_CLEAN_ROOM_BLUEPRINT.md`.
6. Tests/OmniCoreTests/Phase5IntegrationTests.swift:
   - In `testMachBurstGenericRoutines` (line 95), remove `96551` from the active routine sweep (since 96551 is verified deprecated returning `MIG_BAD_ID`).
7. Verification:
   - Verify `clang -fsyntax-only` across all headers and `OmniBridge.c`.
   - Verify `swift build` passes with 0 warnings under `-strict-concurrency=complete`.
   - Verify `swift test` passes cleanly (including `DockMachDemuxEmpiricalChallengerTests` and Mach suites).

Write report to /Users/barut/OmniBlack/.agents/teamwork/worker_wm_remediation_i2/worker_remediation_report.md and author a structured handoff.md in your working directory.
Send a message to parent when complete.

## 2026-09-26T04:09:45Z
You are worker_wm_remediation_i2.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/worker_wm_remediation_i2
Your task assignment is in: /Users/barut/OmniBlack/.agents/teamwork/worker_wm_remediation_i2/DISPATCH.md
Your authoritative user request is at: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z).

Input Remediation Plans:
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_code_i2/remediation_code_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_headers_i2/remediation_headers_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_docs_i2/remediation_docs_report.md
- /Users/barut/OmniBlack/.agents/teamwork/auditor_wm_integrity_1/handoff.md
- /Users/barut/OmniBlack/.agents/teamwork/reviewer_wm_headers_code_1/handoff.md

Exclusive Write Ownership:
- docs/05_windowmanager/
- Sources/OmniBridge/include/
- Sources/OmniBridge/OmniBridge.c
- Tests/OmniCoreTests/

Mandatory Integrity Warning:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Execute the 7 remediation tasks specified in DISPATCH.md with extreme precision, verify with clang -fsyntax-only, swift build, and swift test, and write your report to /Users/barut/OmniBlack/.agents/teamwork/worker_wm_remediation_i2/worker_remediation_report.md and handoff.md.
Send a completion message back to parent (4217235b-c413-49fe-898b-edc142c80e14).

