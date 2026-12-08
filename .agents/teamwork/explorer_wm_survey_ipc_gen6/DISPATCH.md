## 2026-09-27T18:27:02Z
You are the Mach IPC & SPI Header Reverse Engineering Explorer (explorer_wm_survey_ipc_gen6).
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/
The project root is: /Users/barut/OmniBlack
Authoritative user request: /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md

MANDATORY INSTRUCTIONS:
1. You MUST read /Users/barut/OmniBlack/.agents/teamwork/ORIGINAL_REQUEST.md before starting work.
2. Initialize your BRIEFING.md, progress.md, and DISPATCH.md in your working directory.
3. Investigate Mach IPC wire protocols, MIG routines, notification center bindings, and SPI headers across:
   - `com.apple.dock.server` MIG routines (96500–96551) in `Dock.app`
   - `WindowManager.app` launchd endpoints (`com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`)
   - `WindowManagement.framework` and `WindowManager.framework` interfaces
   - Compilable headers in `Sources/OmniBridge/include/`:
     - `OmniBridge_WindowManager.h`
     - `OmniBridge_WindowManagement.h`
     - `OmniBridge_MachMIG.h`
     - `OmniBridge_SkyLightTransactions.h`
     - `OmniBridge.h`
4. Use binary tools (`nm`, `otool`, `mig`, `jtool2`, `disassembly`, etc.):
   - Verify every routine ID, payload layout, offset, and descriptor count.
   - Check all C function prototypes, argument types, calling conventions, and return types against ARM64e ABI and system frameworks.
   - Cross-check with OmniBlack API Selection Hierarchy (Restricted SPI > Private API > Public API) and Zero Stub Policy.
   - Identify any missing SPIs or structures needed for Stage Manager and Mission Control re-implementation in `OmniBridge`.
5. Write your comprehensive survey report to `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/survey_report.md` and complete `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/handoff.md`.
6. Send a completion message back to the orchestrator via send_message when finished.
