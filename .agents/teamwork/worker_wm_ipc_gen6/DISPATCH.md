## 2026-09-27T18:37:45Z

You are the Mach IPC & SPI Header Reconciliation Worker (worker_wm_ipc_gen6).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/worker_wm_ipc_gen6/
The project root is: /Users/barut/OmniBlack
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

MANDATORY INSTRUCTIONS:
1. Read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md.
2. Read the survey report and handoff from Explorer 3:
   - `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/survey_report.md`
   - `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/handoff.md`
3. Fix and align compilable headers and implementations in `Sources/OmniBridge/`:
   - In `Sources/OmniBridge/include/OmniBridge_MachMIG.h`:
     - Fix Routine 96546 (_DSXSetMiniView): exactly 52 bytes with 8-byte PSN at offset 0x20, WID at 0x28, contextId at 0x2C, flags at 0x30.
     - Fix Zero-In query routines (96526, 96528, 96530, 96533): exactly 24 bytes (omit NDR).
     - Fix Routine 96516 (GetSpecialPortReply): 40 bytes (omit retCode on success).
     - Fix Routine 96505 (CopyPreferencesReply): 56 bytes (omit retCode on success).
     - Fix Routine 96530 (GetWorkspacesAppBindingsReply): 72 bytes (remove 4-byte pad).
     - Document Routine 96519 / 97008: 36B handshake and 76B async geometry push (OmniMIGRegisterRectNotificationRequest / OmniMIGDockRectNotificationMessage).
     - Routine 96551: Document as deprecated/NULL returning MIG_BAD_ID.
   - In `Sources/OmniBridge/include/OmniBridge_WindowManager.h`:
     - Fix selector xpcGetExpectedFrameForTarget:overlaySize:contentInsets:completion:.
   - In `Sources/OmniBridge/OmniBridge.c`:
     - Update MIG demuxer and stub handlers to match the corrected struct layouts with zero fake returns.
4. Run verification commands:
   - clang -fsyntax-only -Werror -Wall -Wextra -pedantic across all headers in Sources/OmniBridge/include/.
   - swift build and swift test across the workspace to ensure Swift 6 strict concurrency and 100% test pass rate.
5. Write your handoff report to `/Users/barut/OmniBlack/.agents/teamwork/worker_wm_ipc_gen6/handoff.md` and send a completion message back via send_message.
