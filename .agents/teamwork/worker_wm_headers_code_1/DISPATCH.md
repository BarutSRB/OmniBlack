# DISPATCH for worker_wm_headers_code_1

You are worker_wm_headers_code_1, an implementation worker (teamwork_preview_worker).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/worker_wm_headers_code_1
Your parent is: teamwork_preview_orchestrator_4 (conversation ID: 4217235b-c413-49fe-898b-edc142c80e14)
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md (under ## 2026-09-26T03:15:59Z)
Authoritative scope document: /Users/barut/OmniBlack/.agents/teamwork/teamwork_preview_orchestrator_4/SCOPE.md

Input Reports:
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/survey_ipc_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_binaries_1/survey_binaries_report.md
- /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_docs_1/survey_docs_report.md

Exclusive Write Ownership:
- Sources/OmniBridge/include/
- Sources/OmniBridge/OmniBridge.c
- Sources/OmniBridge/include/OmniBridge.h
- Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
- Sources/OmniBridge/include/OmniBridge_MachMIG.h
- Sources/OmniBridge/include/OmniBridge_WindowManager.h (new)
- Sources/OmniBridge/include/OmniBridge_WindowManagement.h (new)

Mandatory Integrity Warning:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Tasks:
1. Fix Opcode Collision in Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h:
   - Fix `kSLSTransactionOpcodeSetWindowBrightness`: change from `0x04` to `0x19`.
   - Add missing transaction opcodes (0x0B–0x24, 0x69 SetWindowCornerRadius, 0x86 SetWindowContentBlurRadius, 0x88 SetWindowTransform3D, 0x8C SetWindowTrustedForObscuring, 0x8E SetWindowTouchCornerResizeRegion).
   - Ensure accurate function prototypes for all transaction mutations.
2. Complete MIG Structs in Sources/OmniBridge/include/OmniBridge_MachMIG.h:
   - Add typed C request and reply structures for active com.apple.dock.server MIG routines (96500, 96501, 96504, 96505, 96506, 96507, 96508, 96509, 96511, 96512, 96515, 96516, 96517, 96518, 96519, 96520, 96521, 96522, 96523, 96524, 96525, 96526, 96527, 96528, 96529, 96530, 96531, 96533, 96538, 96539, 96540, 96541, 96542, 96543, 96544, 96545, 96546, 96547, 96548, 96549, 96550) with exact sizes, field offsets, and alignments from Dock.app disassembly.
   - Include routine 96519 registration request & server push notification (ID 97008 / 0x17af0) payload struct.
3. WindowManager & WindowManagement Headers:
   - Create Sources/OmniBridge/include/OmniBridge_WindowManagement.h:
     - 31 `WMWindowTransactionAction` enums.
     - 21 `WMWindowPropertySnapshot._validProperties` bitmask flags.
     - `_WMSpringAnimationSettings` and `_WMWindowShadowProperties` struct definitions.
     - 20 `WMWindowTilingPosition` enums.
   - Create Sources/OmniBridge/include/OmniBridge_WindowManager.h:
     - Swift/C bridging declarations for `AgentXPCProxyServerInterface` (53 methods), `AgentXPCProxyClientInterface` (12 callbacks).
     - Synchronous tiling entry point `WindowManager.synchronouslyTileWindow(request:)`.
   - Update Sources/OmniBridge/include/OmniBridge.h umbrella header to include the new headers.
4. Remediate Zero Stub in Sources/OmniBridge/OmniBridge.c:
   - In `OmniBridge_DockMachDemux` (lines 1859–1872), eliminate the blanket dummy `KERN_SUCCESS` default handler.
   - For all active routines, construct properly formatted and typed replies.
   - For deprecated/unknown routine IDs (96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, 96551), return `MIG_BAD_ID` (-303) per standard MIG semantics.
5. Verification:
   - Run `clang -fsyntax-only` on all headers in Sources/OmniBridge/include/.
   - Run `swift build` and `swift test` to ensure 100% build success with 0 warnings under Swift 6 strict concurrency.
6. Write a completion report to /Users/barut/OmniBlack/.agents/teamwork/worker_wm_headers_code_1/worker_headers_report.md and author a structured handoff.md in your working directory.
7. Send a message to parent when complete.
