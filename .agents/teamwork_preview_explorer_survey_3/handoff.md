# Handoff Report: Requirements R1, R4, and R5 Technical Survey & Implementation Plan

**Agent**: `teamwork_preview_explorer_survey_3` (Teamwork Explorer / Systems Architect)  
**Date**: September 18, 2026  
**Workspace**: `/Users/barut/OmniBlack`  
**Primary Deliverable**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md`  
**Target Requirements**: R1 (Daemon Tiling Loop & Live Window Management), R4 (Production Mission Control Overview Integration), R5 (Watchdog Exponential Backoff & Fault Resilience)

---

## 1. Observation

1. **Disconnected Tiling Engine in Daemon Entrypoint**:
   - In `Sources/omniblackd/main.swift` (lines 1–450), `DwindleLayoutEngine`, `DwindleTree`, and `LayoutEvent` are never imported, instantiated, or referenced. A search across `Sources/omniblackd/` for `DwindleLayoutEngine` returns zero matches.
   - In `Sources/OmniCore/DwindleLayoutEngine.swift` (lines 8–403), `DwindleLayoutEngine` contains fully implemented methods for `insert(window:target:workspaceID:)`, `remove(windowID:workspaceID:)`, `solve(workspaceID:tilingArea:)`, and `applyLayout(workspaceID:displayID:tilingArea:transaction:physicsEngine:animated:)`.

2. **CoreGraphics Window Enumeration**:
   - `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` is already successfully utilized in `HardwareBorderManager.swift:368` and `StatusBarWindow.swift:240` to retrieve window metadata dictionaries with keys `kCGWindowNumber`, `kCGWindowOwnerPID`, `kCGWindowLayer`, `kCGWindowBounds`, `kCGWindowOwnerName`, and `kCGWindowName`.
   - `OmniBridge.c:779-850` provides `OmniBridge_CopyWindowAXElement(pid, wid)` and `OmniBridge_GetWindowPID(cid, wid, &pid)` using the Accessibility API (`AXUIElementCopyAttributeValue`).

3. **CGS Notifications and Event Streams**:
   - In `docs/01_windowserver/skylight_unentitled_apis.md:216-295`, `SLSRegisterNotifyProc` is cataloged as a client notification callback for notification types `100` (space/display change), `902`, and `1500`, requiring no private entitlements.
   - `NSWorkspace.shared.notificationCenter` notifications (`didActivateApplicationNotification`, `didLaunchApplicationNotification`, `didTerminateApplicationNotification`) and `AXObserver` (`kAXWindowCreatedNotification`, `kAXUIElementDestroyedNotification`, `kAXFocusedWindowChangedNotification`) are standard Darwin mechanisms for window tracking.

4. **Hardcoded Overview Demo Trap**:
   - In `Sources/omniblackd/main.swift:298-328`:
     ```swift
     if let testMode = config.testOverview {
         print("[*] Running Mission Control overview demonstration (mode: \(testMode))...")
         overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 500), title: "Terminal", appName: "com.apple.Terminal")
         overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 900, y: 50, width: 950, height: 500), title: "Editor", appName: "com.microsoft.VSCode")
         overviewEngine.registerWindow(windowID: 3, closedFrame: CGRect(x: 50, y: 600, width: 900, height: 420), title: "Browser", appName: "com.google.Chrome")
         overviewEngine.registerWindow(windowID: 4, closedFrame: CGRect(x: 1000, y: 600, width: 850, height: 420), title: "Music", appName: "com.apple.Music")
         ...
         exit(0)
     }
     ```
     This block uses 4 simulated mock windows and calls `exit(0)`. In normal daemon operation, `overviewEngine` is registered with zero real windows.

5. **Watchdog Tight Restart Loop and Dead-Code Mach Port Functions**:
   - In `Sources/OmniCore/WatchdogSupervisor.swift:334-352`:
     ```swift
     if restartTimestamps.count < config.maxRestarts {
         restartTimestamps.append(now)
         let attempt = restartTimestamps.count
         do {
             let newProc = try spawnDaemon()
             recoveryHistory.append(.restarted(pid: newProc.processIdentifier, attempt: attempt))
             return true
         } catch { ... }
     }
     ```
     `spawnDaemon()` is invoked immediately with 0s backoff delay.
   - In `Sources/OmniBridge/OmniBridge.c:705-773`, C functions `OmniBridge_RecoverMachPort`, `OmniBridge_RequestDeadNameNotification`, and `OmniBridge_ReceiveDeadNameNotification` are compiled into `OmniBridge` but never invoked from Swift.

6. **Baseline Build & Test Status**:
   - Executed `swift test`: 94 tests across 5 suites passed in 0.184s with 0 errors and 0 compiler warnings.

---

## 2. Logic Chain

1. **Tiling Loop Disconnect & Remediation (R1)**:
   - From Observation 1, `DwindleLayoutEngine` is complete in `OmniCore` but never instantiated in `omniblackd/main.swift`.
   - From Observation 2, `CGWindowListCopyWindowInfo` provides the exact metadata needed to discover on-screen application windows on startup.
   - By applying the 6-layer filter (level == 0, PID != self, non-system agent, min dimensions >= 100pt, non-dialog AX subrole), non-manageable windows (desktop, status bar, docks, system dialogs) are cleanly filtered out.
   - From Observation 3, combining `NSWorkspace` notifications, `AXObserver`, and display change notifications creates a complete reactive event loop dispatching `LayoutEvent`s (`.windowCreated`, `.windowDestroyed`, `.windowFocused`, `.screenParametersChanged`).
   - Calling `dwindleEngine.applyLayout(..., physicsEngine: physicsEngine, animated: true)` retargets spring oscillators. Because `CompositorAnimationLoop` ticks at 120Hz via `CVDisplayLink` and atomically commits `txn.setLockedBounds(wid: wid, bounds: rect)` via `SLSTransactionCommit`, windows animate smoothly without visual tearing.

2. **Overview Real Integration (R4)**:
   - From Observation 4, the current overview execution is an isolated demo with hardcoded mock windows terminating the process.
   - By eliminating `exit(0)` and wiring `overviewEngine` to the live list of managed windows tracked by `DwindleLayoutEngine`, the overview mode operates on genuine desktop windows.
   - Hit-testing mouse clicks against `overviewEngine.currentFrame(for: wid)` inside a `CGEventTap` enables interactive window selection: closing overview, reordering the selected window with `SLSOrderWindow`, and activating its application via `NSRunningApplication.activate()`.

3. **Watchdog Exponential Backoff & Port Recovery (R5)**:
   - From Observation 5, abnormal daemon crashes restart instantaneously, exhausting the 3-restart budget in milliseconds.
   - Implementing exponential backoff $t_{\text{backoff}}(n) = \min(t_{\text{max}}, t_{\text{base}} \cdot 2^{n-1})$ ($1\text{s} \to 2\text{s} \to 4\text{s} \to 8\text{s}$) via asynchronous `Task.sleep` prevents CPU starvation and allows transient system faults to settle before escalating to Apple Dock restoration.
   - Connecting `OmniBridge_RequestDeadNameNotification`, `OmniBridge_ReceiveDeadNameNotification`, and `OmniBridge_RecoverMachPort` deallocates dead-name port rights and cleans the Mach bootstrap namespace on abnormal daemon exit.

---

## 3. Caveats

1. **SIP and Entitlements**:
   - Direct mutation via `SLSTransactionSetWindowLockedBounds` requires Universal Owner privileges (`com.apple.private.sky-light.universal-owner`). On standard SIP-enabled macOS, `OmniBlack` must either rely on the Accessibility fallback (`OmniBridge_SetWindowPosition` / `OmniBridge_SetWindowSize`) or run with AMFI relaxed (`amfi_get_out_of_my_way=1`).
2. **Space Switching Interception**:
   - SkyLight space switching is handled asynchronously by WindowServer. Live window queries across inactive spaces require `OmniBridge_CopySpacesForWindows` to associate windows with their respective space IDs.

---

## 4. Conclusion

Requirements R1, R4, and R5 have been exhaustively investigated with an evidence-backed survey report and concrete implementation plans:
1. **R1**: Complete blueprint for instantiating `DwindleLayoutEngine` in `omniblackd`, discovering initial windows via `CGWindowListCopyWindowInfo`, filtering through a 6-layer matrix, capturing live events via `NSWorkspace` and `AXObserver`, and committing atomic 120Hz `SLSTransaction` batches.
2. **R4**: Blueprint for eliminating the static 4-fake-window demo, registering real managed windows, preserving native aspect ratios in the unoccluded grid with dual-rate spring dynamics, and implementing interactive mouse/keyboard window selection.
3. **R5**: Blueprint for implementing exponential backoff ($1\text{s} \to 2\text{s} \to 4\text{s} \to 8\text{s}$ capped) in `WatchdogSupervisor.swift` and wiring native dead-name port deallocation before Dock restoration.

All technical specifications are detailed in `survey_tiling_overview_watchdog.md`.

---

## 5. Verification Method

To independently verify the survey observations and subsequent implementation:
1. **Compilation Check**:
   ```bash
   swift build
   swift build -c release
   ```
   Must compile cleanly with 0 warnings under `-strict-concurrency=complete`.
2. **Test Suite Execution**:
   ```bash
   swift test
   ```
   Must execute all 94 existing unit and integration tests with a 100% pass rate.
3. **Backoff Timing Verification**:
   Execute a test checking that consecutive crash restarts observe the delay progression:
   $$\Delta t_1 \approx 1.0\text{s}, \quad \Delta t_2 \approx 2.0\text{s}, \quad \Delta t_3 \approx 4.0\text{s}$$
4. **Inspect Generated Survey Report**:
   ```bash
   cat /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_3/survey_tiling_overview_watchdog.md
   ```
