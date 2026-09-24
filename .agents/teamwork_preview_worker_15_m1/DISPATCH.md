## 2026-09-23T14:28:36Z

You are teamwork_preview_worker_15_m1.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m1.

## Mandatory Reading & Warning
- ORIGINAL_REQUEST.md: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (Read the latest request under ## 2026-09-23T14:00:09Z)
- Survey Report 1: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_1/survey_report.md
- PROJECT.md: /Users/barut/OmniBlack/PROJECT.md
- AGENTS.md: /Users/barut/OmniBlack/AGENTS.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Objective: Implement R1, R2, and R3
1. **R1. Push Event Stream & IPC Architecture**:
   - Create `Sources/OmniCore/IPCPushEventStream.swift` managing non-blocking unix domain socket at `~/.config/omniblack/omniblack-events.sock`.
   - On subscriber connect, emit a full compositor state snapshot JSON (`displays`, `workspaces`, `windows`, `focusedWindowId`).
   - Emit atomic newline-delimited JSON delta events (`window_created`, `window_destroyed`, `window_focused`, `window_geometry`, `workspace_changed`, `display_changed`, `config_error`).
   - Wire event emission into `LiveWindowManager` and `WindowServerEventObserver`.
   - Add CLI command support for `omniblackd msg listen` in `omniblackd/main.swift` to stream events.
2. **R2. Window-Specific Raise & Target Activation**:
   - In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`, bind `_SLPSPostEventRecordTo` / `SLPSPostEventRecordTo`.
   - Implement `OmniBridge_FocusWindowInProcess(ProcessSerialNumber *psn, uint32_t targetWID, uint32_t prevWID)` using the 256-byte event records detailed in `survey_report.md` Section 4.2 (type 0x0D focus handoff, followed by synthetic mouseDown/mouseUp with key flag 0x10 at coordinates 300000.0, 300000.0).
   - In `LiveWindowManager.swift`, update `activateAndFocus` to chain `_SLPSSetFrontProcessWithOptions` with `OmniBridge_FocusWindowInProcess`.
3. **R3. Symbolic-Hotkey & Native Compositor Disarm**:
   - Create `Sources/OmniCore/SymbolicHotkeyDisarmManager.swift` binding `SLSGetSymbolicHotKeyValuesAndStates` / `SLSGetSymbolicHotKeyValue` and `SLSSetSymbolicHotKeyEnabled` in `OmniBridge`. Disarm conflicting shortcuts (32, 33, 34, 79, 80, 81-85) with deterministic restoration on shutdown.
   - Create `Sources/OmniCore/NativeTilingDisarmManager.swift` disarming native macOS 15+ edge-drag tiling through `com.apple.WindowManager` defaults (`EnableTilingByEdgeDrag`, `EnableTopTilingByEdgeDrag`, `EnableTilingOptionAccelerator`, `EnableTiledWindowMargins`).
   - Detect native tile spaces via `SLSSpaceGetType(cid, spaceID) == 2` in `LiveWindowManager` and bypass tiling.
   - Wire disarm on startup and restore on termination in `omniblackd/main.swift`.
4. **Testing & Verification**:
   - Write comprehensive unit tests in `Tests/OmniCoreTests/PushEventStreamTests.swift` and `Tests/OmniCoreTests/WindowRaiseAndDisarmTests.swift`.
   - Verify `swift build`, `swift build -c release`, and `swift test` succeed with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

## Write Ownership
- `Sources/OmniBridge/include/OmniBridge.h`
- `Sources/OmniBridge/OmniBridge.c`
- `Sources/OmniCore/IPCPushEventStream.swift`
- `Sources/OmniCore/SymbolicHotkeyDisarmManager.swift`
- `Sources/OmniCore/NativeTilingDisarmManager.swift`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/omniblackd/main.swift`
- `Tests/OmniCoreTests/PushEventStreamTests.swift`
- `Tests/OmniCoreTests/WindowRaiseAndDisarmTests.swift`

## Deliverables
- Deliver your report and test outputs to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m1/handoff.md`.
- Send a completion message when finished.
