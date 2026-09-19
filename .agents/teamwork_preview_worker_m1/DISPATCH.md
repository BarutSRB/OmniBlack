## 2026-09-18T10:39:08Z
You are teamwork_preview_worker_m1.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1/
The project root is: /Users/barut/OmniBlack

MANDATORY FIRST STEP: Read the authoritative user request at:
/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (specifically the latest request under ## 2026-09-18T10:20:57Z).
Read the project scope and interface contracts at:
/Users/barut/OmniBlack/.agents/teamwork_preview_orchestrator_2/PROJECT.md
Read the exhaustive technical survey and exact C struct layouts in:
/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_1/survey_mach_ipc.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Your Mission — Milestone 1 (Requirement R2: Replace Mach IPC Dummy Stubs with Real Dispatches):
1. Exclusively owned files for modification:
   - Sources/OmniBridge/include/OmniBridge.h
   - Sources/OmniBridge/OmniBridge.c
   - Sources/OmniCore/MachDockServer.swift
   - Tests/OmniCoreTests/ (Mach IPC tests)
2. In Sources/OmniBridge/include/OmniBridge.h and OmniBridge.c:
   - Define exact request and reply C structures for:
     - 96501 (BounceAppTile): parse bundle ID length, string, and bounce operation.
     - 96507 (MinimizeWindowWithTitle): complex message with OOL title descriptor, parse PSN, WID, title length, tx ID.
     - 96508 (MinimizeManyWindowsWithTitle): complex message with OOL WIDs descriptor, parse PSN, WIDs count, tx ID.
     - 96509 (RestoreWindowWithOrder): parse PSN, target WID, order window, operation (above/below/out), tx ID.
     - 96547 (GetDesktopForDisplayAndSpace): parse display ID and space UUID, return complex reply with OOL path or proper NDR status.
     - 96548 (SetDesktopForDisplayAndSpace): parse OOL wallpaper data descriptor, display ID, space UUID.
   - Implement active MIG request logging using os_log (e.g. os_log_with_type / os_log_create("com.omniblack.dock", "mach_ipc")) and lockless atomic request counters for diagnostics and monitoring.
   - Define C-to-Swift callback registration API:
     typedef void (*OmniMIGBounceCallback)(const char *bundleID, int32_t op, void *userData);
     typedef void (*OmniMIGMinimizeCallback)(uint32_t wid, const char *title, int32_t txId, void *userData);
     typedef void (*OmniMIGRestoreCallback)(uint32_t wid, uint32_t orderWid, int32_t op, int32_t txId, void *userData);
     typedef const char* (*OmniMIGGetDesktopCallback)(uint32_t displayId, const char *spaceUUID, void *userData);
     typedef void (*OmniMIGSetDesktopCallback)(uint32_t displayId, const char *spaceUUID, const char *path, void *userData);
     void OmniBridge_SetMIGCallbacks(...);
   - Replace the generic catch-all stub with explicit routing to these routines, executing real callbacks when registered.
3. In Sources/OmniCore/MachDockServer.swift:
   - Expose event streams / callbacks for bounce, minimize, restore, and desktop configuration.
   - Wire Swift handlers using @convention(c) trampolines into OmniBridge_SetMIGCallbacks.
4. Run builds and tests:
   - Build cleanly with zero compiler warnings under Swift 6 strict concurrency (`swift build`).
   - Run test suite (`swift test`). Ensure all existing and new tests pass 100%.
   - Verify release build (`swift build -c release`).

Deliverable:
Write a comprehensive completion report to /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1/handoff.md detailing:
- Observation (what was changed across files)
- Logic Chain (how real dispatches and struct deserialization work)
- Verification Results (exact output of swift build and swift test)
- File changes list
Then send a message back to parent with summary and path.
