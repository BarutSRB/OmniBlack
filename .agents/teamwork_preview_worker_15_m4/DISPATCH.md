## 2026-09-23T17:57:30Z

You are teamwork_preview_worker_15_m4.
Your working directory is /Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m4.

## Mandatory Reading & Warning
- ORIGINAL_REQUEST.md: /Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md (Read the latest request under ## 2026-09-23T14:00:09Z)
- Survey Report 3: /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_3/survey_report.md (R6 Snapshotting, R9 Power/Session, R10 Effects)
- PROJECT.md: /Users/barut/OmniBlack/PROJECT.md
- AGENTS.md: /Users/barut/OmniBlack/AGENTS.md

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Objective: Implement R6 (Hardware Window Snapshotting & Ghosting), R9 (Power, Idle & Session Management), and R10 (Effect Parity & Server-Side Shading)
1. **R6. Hardware Window Snapshotting & Visual Ghosting**:
   - In `Sources/OmniBridge/OmniBridge.c:949–963`, replace public `CGWindowListCreateImageFromArray` with private `_SLSCaptureWindowsContentsToRectWithOptions` / `_SLSHWCaptureWindowListInRect` writing to hardware texture/IOSurface.
   - Bind `SLSCaptureWindowsContentsToRectWithOptions` and `SLSHWCaptureWindowListInRect` in `OmniBridge.h` and `OmniBridge.c`.
   - Create `Sources/OmniCore/HardwareSnapshotManager.swift`:
     - Provide `captureWindow(wid:inRect:) -> CGImage?`.
     - Support `GhostSurfaceWindow` to step exit animations smoothly after client process termination.
     - Live Overview thumbnail generation in `DaemonOverviewController.swift` without public CGWindowList image capture.
2. **R9. Power, Idle, and Session Management**:
   - In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`:
     - Bind `SACLockScreenImmediate(void) -> int` dynamically from `/System/Library/PrivateFrameworks/login.framework/login`.
     - Bind `SLSSecondsSinceLastInputEvent(int32_t cid) -> double` from SkyLight (reads CGSScoreboard at scoreboard+0x8).
     - Bind `IOPMAssertionCreateWithName(...)` from `IOKit.framework`.
     - Bind `DisplayServicesSetPowerMode(...)` from `/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices` and `SLSDisplayManagerRequestDisplaysIdle(...)` from SkyLight.
     - Bind `IOPMSleepSystem(io_connect_t fb) -> IOReturn` from `IOKit.framework`.
   - Create `Sources/OmniCore/PowerAndSessionManager.swift`:
     - `lockSession()` invoking `SACLockScreenImmediate`.
     - Register `DistributedNotificationCenter` observer for `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` to pause/resume compositor animation loops.
     - `secondsSinceLastInput() -> Double` using `OmniBridge_SecondsSinceLastInputEvent`.
     - `createKeepAwakeAssertion(reason: String) -> IOPMAssertionID?` and `releaseKeepAwakeAssertion(...)`.
     - `setDisplayPower(enabled: Bool)` using `DisplayServicesSetPowerMode`.
     - `sleepSystem()` using `IOPMSleepSystem`.
3. **R10. Effect Parity & Server-Side Shading**:
   - In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`:
     - Bind `SLSTransactionSetWindowCornerRadius(CFTypeRef txn, uint32_t wid, float radius) -> CGError` (opcode 0x69).
     - Bind `SLSTransactionSetWindowContentBlurRadius(CFTypeRef txn, uint32_t wid, float radius) -> CGError` (opcode 0x86).
     - Bind `SLSTransactionSetWindowBrightness(CFTypeRef txn, uint32_t wid, float brightness) -> CGError` / `SLSSetWindowListBrightness` (opcode 0x04).
     - Bind `SLSSetWindowShadowAndRimParameters`.
   - Create `Sources/OmniCore/WindowEffectManager.swift`:
     - Manage corner radius, blur-behind, and brightness within atomic `SLSTransaction` batches.
     - Support runtime probe for foreign-window ownership contracts with fallback to overlay rims in `HardwareBorderWindow`.
4. **Tests & Verification**:
   - Write comprehensive tests in `Tests/OmniCoreTests/HardwareSnapshotAndEffectsTests.swift` and `Tests/OmniCoreTests/PowerAndSessionTests.swift`.
   - Verify `swift build`, `swift build -c release`, and `swift test` succeed with 0 warnings and 0 errors under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).

## Write Ownership
- `Sources/OmniBridge/include/OmniBridge.h`
- `Sources/OmniBridge/OmniBridge.c`
- `Sources/OmniCore/HardwareSnapshotManager.swift`
- `Sources/OmniCore/PowerAndSessionManager.swift`
- `Sources/OmniCore/WindowEffectManager.swift`
- `Sources/OmniCore/LiveWindowManager.swift`
- `Sources/OmniCore/DaemonOverviewController.swift`
- `Tests/OmniCoreTests/HardwareSnapshotAndEffectsTests.swift`
- `Tests/OmniCoreTests/PowerAndSessionTests.swift`

## Deliverables
- Deliver your report and test outputs to `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_15_m4/handoff.md`.
- Send a completion message when finished.
