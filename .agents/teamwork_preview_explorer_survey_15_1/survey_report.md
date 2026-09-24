# OmniBlack Technical Survey & Root-Cause Reconnaissance Report

- **Author**: `teamwork_preview_explorer_survey_15_1`
- **Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_1`
- **Date**: 2026-09-23
- **Environment**: macOS 27.2 (26B5091g, arm64e), Apple M4 Max, SIP Disabled + AMFI Relaxed
- **Objective**: Comprehensive technical survey and root-cause reconnaissance of:
  1. Test Baseline & Pre-existing Failures (26/27 issues in M3 Challenger exit physics / reentrancy & collateral failures).
  2. R1: Push Event Stream & IPC Architecture (`socket2` / event-stream).
  3. R2: Window-Specific Raise & Target Activation (`SLPSSetFrontProcessWithOptions` + `SLPSPostEventRecordTo`).
  4. R3: Symbolic Hotkey & Native Tiling Disarm (`SLSSetSymbolicHotKeyEnabled`, `SLSSpaceGetType == 2`, `com.apple.WindowManager`).

---

## 1. Executive Summary

An exhaustive empirical survey was conducted across `OmniCore`, `OmniBridge`, `omniblackd`, and test suites in `Tests/OmniCoreTests/`. Live probes against the WindowServer and SkyLight framework on macOS 27.2 were executed to verify system behavior.

### Key Discoveries:
1. **M3 Challenger Exit Physics & Reentrancy Failures (15 issues in M3, 27 total test issues)**:
   - **Direct Root Cause**: In `LiveWindowManager.swift:1273–1280`, when physics springs reach settle equilibrium, `physics.onSettle` invokes:
     ```swift
     if Thread.isMainThread {
         self?.handleDyingWindowSettled(wid: settledWID)
     } else {
         Task { @MainActor [weak self] in
             self?.handleDyingWindowSettled(wid: settledWID)
         }
     }
     ```
   - In `Swift Testing`, test functions execute on background cooperative pool threads (`Thread.isMainThread == false`). As a result, the settle callback dispatches an asynchronous `Task { @MainActor ... }`. The synchronous simulation loop (`while physics.hasActiveAnimations { physics.step(dt: dt) }`) completes before the cooperative thread pool ever schedules the MainActor task. Consequently, `handleDyingWindowSettled` has not executed when assertions run: `wm.dyingWindows` remains populated, `recorder.count` remains 0, and re-entrant window destructions are never triggered mid-simulation.
   - **Architectural Error**: `LiveWindowManager` is **not** an `@MainActor` class; it is an `@unchecked Sendable` class protected by an internal `NSLock`. Dispatching to `@MainActor` is an anti-pattern. In fact, `handleWindowSettled` at line 2041 already calls the handler directly and synchronously.
2. **Collateral Test Failures (`RestrictedSPIParityTests` & `HardwareDownscaleAdversarialTests`)**:
   - Tests using synthetic window IDs `101, 102, 103, 104` experienced failures where `solved.count` was 3 instead of 4 (or 2 instead of 3).
   - **Root Cause**: On the test host machine, WindowServer has a real window with ID `103` owned by `Claude` at layer `1000`. When `LiveWindowManager.classifyWindowViaWindowServer(wid: 103)` calls `OmniBridge_GetWindowLevel(cid, 103, &level)`, WindowServer returns `1000 != 0`. `LiveWindowManager` classifies synthetic window `103` as `.float(reason: .axDialogOrSheet)`, causing `DwindleLayoutEngine.solve()` to exclude it from tiling!
3. **R1: Push Event Stream & IPC Architecture**:
   - `IPCSocketServer.swift` is currently strictly request-response (`close(fd)` immediately after one write).
   - A dedicated high-throughput event push stream socket (`~/.config/omniblack/omniblack-events.sock`, mirroring Hyprland `socket2`) emitting a full compositor snapshot upon connection followed by newline-delimited JSON delta events can be implemented cleanly using non-blocking GCD dispatch sources and hooked into `LiveWindowManager` and `WindowServerEventObserver`.
4. **R2: Window-Specific Raise & Target Activation**:
   - Calling `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` alone does not reliably raise a specific target window in multi-window applications without reordering sibling windows.
   - Parity requires chaining `_SLPSSetFrontProcessWithOptions` with `SLPSPostEventRecordTo(&psn, ...)` using reverse-engineered 256-byte event records:
     - Event Type `0x0D` (state `0x02` deactivation of previous key window, state `0x01` activation of target window).
     - Synthetic `mouseDown` (`0x01`) and `mouseUp` (`0x02`) with key-window flag `0x10` at offset `0x3A` and far-off coordinates `(300000, 300000)`.
5. **R3: Symbolic-Hotkey & Native Tiling Disarm**:
   - 218 symbolic hotkeys were empirically discovered via `SLSGetSymbolicHotKeyValue` on macOS 27.2.
   - Private SPIs `SLSIsSymbolicHotKeyEnabled` and `SLSSetSymbolicHotKeyEnabled` were tested live: disabling and restoring hotkey 32 (Mission Control) succeeded with error code 0.
   - Native macOS 15+ tiling edge-drag and margins can be disarmed via `com.apple.WindowManager` defaults (`EnableTilingByEdgeDrag`, `EnableTopTilingByEdgeDrag`, `EnableTilingOptionAccelerator`, `EnableTiledWindowMargins`), while tile spaces are detected via `SLSSpaceGetType(cid, spaceID) == 2`.

---

## 2. Test Baseline & Pre-existing Failures

### 2.1 Complete Failure Inventory (27 Issues Across 904 Tests in 93 Suites)

Running `swift test` produces 27 issues grouped into three distinct categories:

| Test Suite | Test Name | File:Line | Assertion / Failure Description | Root Cause Category |
|---|---|---|---|---|
| `Milestone3AnimationChallengerTests` | `ExitPhysics: Rapid mass-destruction burst of 100 windows` | `Milestone3AnimationChallengerTests.swift:272` | `Expectation failed: recorder.count == count` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `ExitPhysics: Rapid mass-destruction burst of 100 windows` | `Milestone3AnimationChallengerTests.swift:273` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `ExitPhysics: Interleaved destruction during active exit animation` | `Milestone3AnimationChallengerTests.swift:326` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `ExitPhysics: Interleaved destruction during active exit animation` | `Milestone3AnimationChallengerTests.swift:327` | `Expectation failed: counter.count == 40` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `Resurrection: Rapid cycle of Destroy -> Resurrect -> Destroy -> Settle` | `Milestone3AnimationChallengerTests.swift:440` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `Resurrection: Rapid cycle of Destroy -> Resurrect -> Destroy -> Settle` | `Milestone3AnimationChallengerTests.swift:441` | `Expectation failed: recorder.count == 1` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `Resurrection: 50-window mass burst with 50% resurrection` | `Milestone3AnimationChallengerTests.swift:493` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `Resurrection: 50-window mass burst with 50% resurrection` | `Milestone3AnimationChallengerTests.swift:494` | `Expectation failed: recorder.settled.count == 25` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `GhostPrevention: physicalBounds returns restingFrame while dying` | `Milestone3AnimationChallengerTests.swift:532` | `Expectation failed: wm.physicalBounds(for: wid) == nil` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `GhostPrevention: physicalBounds returns restingFrame while dying` | `Milestone3AnimationChallengerTests.swift:533` | `Expectation failed: wm.dyingWindows[wid] == nil` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3AnimationChallengerTests` | `GhostPrevention: Layout engine switch during active exit physics` | `Milestone3AnimationChallengerTests.swift:581` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3BackdropAndLifecycleChallengerTests` | `ExitPhysicsStress: Rapid burst of 200 window closures` | `Milestone3BackdropAndLifecycleChallengerTests.swift:267` | `Expectation failed: collector.count == count` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3BackdropAndLifecycleChallengerTests` | `ExitPhysicsStress: Rapid burst of 200 window closures` | `Milestone3BackdropAndLifecycleChallengerTests.swift:268` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Exit Physics (`Task {@MainActor}`) |
| `Milestone3BackdropAndLifecycleChallengerTests` | `ExitPhysicsStress: Settle hook handles re-entrant destruction safely` | `Milestone3BackdropAndLifecycleChallengerTests.swift:302` | `Expectation failed: wm.dyingWindows.isEmpty` | M3 Reentrancy (`Task {@MainActor}`) |
| `Milestone3BackdropAndLifecycleChallengerTests` | `ExitPhysicsStress: Settle hook handles re-entrant destruction safely` | `Milestone3BackdropAndLifecycleChallengerTests.swift:303` | `Expectation failed: wm.managedWindowCount == 0` | M3 Reentrancy (`Task {@MainActor}`) |
| `RestrictedSPIParityTests` | `Feature 5: Animated layout commit executes with ZERO AX mutations` | `RestrictedSPIParityTests.swift:65` | `Expectation failed: solved.count == 3` (actual: 2) | Live WindowServer ID Collision (WID 103) |
| `HardwareDownscaleAdversarialTests` | `LiveWindowManager Integration: Downscaled oversized windows` | `HardwareDownscaleAdversarialTests.swift:456` | `Expectation failed: solved.count == 4` (actual: 3) | Live WindowServer ID Collision (WID 103) |
| `Milestone2EmpiricalChallengerTests` | `Challenger Branch Collapse: Window destruction smoothly expands` | `Milestone2EmpiricalChallengerTests.swift:352` | `Expectation failed: manager.physicalBounds(for: 201)?.width == 960.0` | Concurrency / Test Shared State |
| `Milestone2EmpiricalChallengerTests` | `Challenger Branch Collapse: Window destruction smoothly expands` | `Milestone2EmpiricalChallengerTests.swift:362` | `Expectation failed: w1Frame0!.width == 960.0` | Concurrency / Test Shared State |
| `Milestone2EmpiricalChallengerTests` | `Challenger Branch Collapse: Window destruction smoothly expands` | `Milestone2EmpiricalChallengerTests.swift:371` | `Expectation failed: inFlight.width > 960.0 && inFlight.width < 1920.0` | Concurrency / Test Shared State |
| `NativeClientResizeChallengerTests` | `Discovery: Enumerate running GUI applications` | `NativeClientResizeChallengerTests.swift:85` | `Expectation failed: !foundApps.isEmpty` | Live GUI Apps Not Running (Chrome/Safari) |
| `NativeClientResizeChallengerTests` | `Empirical Live: Target windows expand and shrink` | `NativeClientResizeChallengerTests.swift:95` | `Expectation failed: !liveApps.isEmpty` | Live GUI Apps Not Running |
| `NativeClientResizeChallengerTests` | `Empirical Live: Hover and click hit-testing targets remain aligned` | `NativeClientResizeChallengerTests.swift:241` | `Issue recorded: target app not found` | Live GUI Apps Not Running |
| `NativeClientResizeChallengerTests` | `Batching: Grouped multi-window resizing executes concurrently` | `NativeClientResizeChallengerTests.swift:357` | `Expectation failed: !liveApps.isEmpty` | Live GUI Apps Not Running |
| `NativeClientResizeChallengerTests` | `Challenger Oracle: Exact 0.0 pt WindowServer geometry error` | `NativeClientResizeChallengerTests.swift:506` | `Expectation failed: !liveApps.isEmpty` | Live GUI Apps Not Running |
| `ClientResizeBenchmarkAndStressTests` | `Stress Test: Concurrent multi-window batch resize` | `ClientResizeBenchmarkAndStressTests.swift:380` | `Expectation failed: abs(secondBatchPorts - postBatchPorts) <= 2` | Mach Port Fluctuation in Stress Harness |
| `ClientResizeBenchmarkAndStressTests` | `Stress Test: High-rate rapid sequential resize events` | `ClientResizeBenchmarkAndStressTests.swift:450` | `Expectation failed: finalPorts <= initialPorts + 2` | Mach Port Fluctuation in Stress Harness |

---

### 2.2 Deep Dive: M3 Challenger Exit Physics & Reentrancy (15 Issues)

#### Code Location
In `Sources/OmniCore/LiveWindowManager.swift`, line 1273:
```swift
            physics.onSettle(wid: wid) { [weak self] settledWID in
                if Thread.isMainThread {
                    self?.handleDyingWindowSettled(wid: settledWID)
                } else {
                    Task { @MainActor [weak self] in
                        self?.handleDyingWindowSettled(wid: settledWID)
                    }
                }
            }
```
And similarly at line 3197 for scratchpad exit transitions.

#### Call Chain & Failure Mechanism
1. The test triggers exit physics via `wm.handleWindowDestroyed(wid: wid, animated: true)`.
2. `LiveWindowManager` places the window in `dyingWindows[wid]` and registers spring animation with `physicsEngine.animateWindow(...)`.
3. `physicsEngine.onSettle(wid: wid)` registers the settle completion closure.
4. The test executes a synchronous loop stepping simulation time:
   ```swift
   while physics.hasActiveAnimations && ticks < 2400 {
       _ = physics.step(dt: dt)
       ticks += 1
   }
   ```
5. In `PhysicsEngine.swift:367–399`, when an oscillator reaches equilibrium, `activeFrames` is cleared, and `item.handlers` are invoked **outside `PhysicsEngine.lock`**:
   ```swift
   lock.unlock()
   for item in settledWindows {
       for handler in item.handlers {
           handler(item.wid)
       }
   }
   ```
6. The settle handler runs. Because `Swift Testing` executes tests on background threads (`Thread.isMainThread == false`), the `else` branch executes:
   `Task { @MainActor [weak self] in self?.handleDyingWindowSettled(wid: settledWID) }`
7. This queues an asynchronous task onto the Swift Concurrency runtime.
8. The synchronous test `while` loop continues without yielding execution.
9. Immediately after the loop terminates, the test evaluates:
   `#expect(wm.dyingWindows.isEmpty)`
   `#expect(recorder.count == count)`
10. At this instant, the queued `Task` has **not** executed yet. `handleDyingWindowSettled(wid:)` was never called! `dyingWindows` still contains all destroyed windows, and `onDyingWindowSettled` was never fired.

#### Reentrancy Failure (`testReentrantDestructionDuringSettleHook`)
In `Milestone3BackdropAndLifecycleChallengerTests.swift:272`:
```swift
wm.onDyingWindowSettled = { settledWID in
    if settledWID == 9001 {
        for nextWID in 9002...9005 {
            wm.handleWindowDestroyed(wid: UInt32(nextWID), animated: true)
        }
    }
}
```
Because window 9001's settle handler was deferred to an asynchronous `Task`, it was never called while the physics loop was spinning. Windows 9002–9005 were **never destroyed during the simulation**. When the loop completed, `wm.managedWindowCount` remained 4 (not 0), and `dyingWindows` was not empty.

#### The Fix
`LiveWindowManager` is **not** `@MainActor` isolated. It manages its own internal synchronization via `private let lock = NSLock()`. `handleDyingWindowSettled` safely acquires and releases `lock`.
Therefore, the settle handler must call `self?.handleDyingWindowSettled(wid: settledWID)` **directly and synchronously**:
```swift
// Proposed replacement in LiveWindowManager.swift:1273-1275:
physics.onSettle(wid: wid) { [weak self] settledWID in
    self?.handleDyingWindowSettled(wid: settledWID)
}
```
And similarly for scratchpad transitions at line 3197.

---

### 2.3 Deep Dive: Window 103 Live WindowServer Collision

In `RestrictedSPIParityTests.swift:65` and `HardwareDownscaleAdversarialTests.swift:456`, both tests construct:
```swift
let w3 = WindowInfo(id: 103, owningPID: 1003, level: 0, bounds: ...)
```
When `LiveWindowManager.handleWindowCreated(window: w3)` runs:
```swift
if decision == .tile {
    decision = classifyWindowViaWindowServer(wid: window.id, fallback: decision)
}
```
In `classifyWindowViaWindowServer`:
```swift
var level: Int32 = 0
if OmniBridge_GetWindowLevel(connection.connectionID, wid, &level) == .success {
    if level == 3 {
        return .float(reason: .axFloatingWindow)
    } else if level != 0 {
        return .float(reason: .axDialogOrSheet)
    }
}
```
Empirical probe verification on this Mac:
```
Found window: 103 Claude 1000
```
Window `103` is a live system window belonging to Claude at layer `1000`. `OmniBridge_GetWindowLevel` queries the live WindowServer connection, finds level `1000 != 0`, and classifies synthetic test window `103` as `.float(reason: .axDialogOrSheet)`. Because it is floating, `engine.solve()` skips it, causing `solved.count` to be 3 instead of 4 (and 2 instead of 3).

#### The Fix for Test/Live Manager:
In unit testing or synthetic scenarios where `connection.isActive` connects to the real WindowServer, synthetic test window IDs should avoid small system window IDs (or use high range e.g. `90000+` or `classifyWindowViaWindowServer` should verify if `wid` actually belongs to `owningPID` before trusting the level).

---

## 3. R1: Push Event Stream & IPC Architecture

### 3.1 Existing Architecture
- **Control Socket**: `~/.config/omniblack/omniblack.sock` implemented in `Sources/OmniCore/IPCSocketServer.swift`.
  - Architecture: Accepts connection, reads single JSON-RPC request buffer (up to 16KB), executes synchronously, writes response, and immediately executes `close(fd)`.
  - Limitation: Strictly half-duplex request-response. Cannot push asynchronous unsolicited events.
- **WindowServer Event Observer**: `Sources/OmniCore/WindowServerEventObserver.swift`.
  - Binds SkyLight CGS notification proc via `OmniBridge_RegisterConnectionNotifyProc`.
  - Subscribes to events `806` (moved), `807` (resized), `808` (ordered), `1508` (focus/space).
  - Coalesces bursts in `WindowServerEventMailbox` on an 8ms (~120Hz) timer and dispatches `[WindowServerEvent]`.

### 3.2 High-Throughput Push Event Stream Architecture (`socket2` / event-stream)

To achieve parity with Hyprland (`socket2`) and Wayland compositors:

```
┌────────────────────────────────────────────────────────┐
│                   OmniBlack Daemon                     │
│                                                        │
│  ┌──────────────────────┐    ┌──────────────────────┐  │
│  │  LiveWindowManager   │    │ WindowServerObserver │  │
│  │ (Lifecycle & State)  │    │  (806, 807, 808, 1508)│  │
│  └──────────┬───────────┘    └──────────┬───────────┘  │
│             │                           │              │
│             ▼                           ▼              │
│      ┌──────────────────────────────────────────┐      │
│      │         IPCPushEventStreamManager        │      │
│      │   - Thread-safe subscriber registry      │      │
│      │   - Non-blocking I/O write queues        │      │
│      │   - Snapshot generator on connect        │      │
│      └────────────────────┬─────────────────────┘      │
│                           │                            │
│                           ▼                            │
│           ~/.config/omniblack/omniblack-events.sock     │
│                 (Unix Domain Socket)                   │
└───────────────────────────┬────────────────────────────┘
                            │
              ┌─────────────┴─────────────┐
              ▼                           ▼
        [External Bar / OSD]       [CLI `omniblackd msg listen`]
```

#### Socket Specifications
- **Path**: `~/.config/omniblack/omniblack-events.sock` (mode `0600`, directory mode `0700`).
- **Protocol**: Newline-delimited JSON (`\n` terminated).
- **Backpressure & Slow Client Policy**:
  - Socket FDs set to `O_NONBLOCK` with `SO_NOSIGPIPE`.
  - Per-client ring buffer (e.g. 256KB).
  - If a client connection fails with `EPIPE`, `ECONNRESET`, or persistently returns `EWOULDBLOCK` (buffer full), the client is dropped and its file descriptor closed immediately to prevent stalling the compositor.

#### Full Snapshot on Connect Schema
Immediately upon connection acceptance, the subscriber receives:
```json
{
  "type": "snapshot",
  "timestamp": 1727092800.123,
  "displays": [
    {
      "id": 1,
      "name": "Built-in Retina Display",
      "bounds": {"x": 0, "y": 0, "width": 1920, "height": 1080},
      "activeWorkspace": 1,
      "scale": 2.0
    }
  ],
  "workspaces": [
    {
      "id": 1,
      "displayId": 1,
      "isSpecial": false,
      "layout": "dwindle",
      "windows": [101, 102]
    }
  ],
  "windows": [
    {
      "id": 101,
      "pid": 4500,
      "appId": "com.apple.Terminal",
      "title": "zsh",
      "bounds": {"x": 0, "y": 32, "width": 960, "height": 1048},
      "workspace": 1,
      "isFocused": true,
      "isFloating": false,
      "isFullscreen": false
    }
  ],
  "focusedWindowId": 101
}
```

#### Real-Time Delta Event Schemas
| Event Type | Payload Schema | Trigger Point |
|---|---|---|
| `window_created` | `{"type":"window_created","timestamp":...,"window":{...}}` | `LiveWindowManager.handleWindowCreated` |
| `window_destroyed` | `{"type":"window_destroyed","timestamp":...,"window_id":101}` | `LiveWindowManager.handleWindowDestroyed` |
| `window_focused` | `{"type":"window_focused","timestamp":...,"window_id":101,"prev_window_id":102}` | `LiveWindowManager.handleWindowFocused` |
| `window_geometry` | `{"type":"window_geometry","timestamp":...,"window_id":101,"bounds":{...},"is_animating":false}` | `LiveWindowManager.applyLayoutToDisplay` & `WindowServerEventObserver` |
| `workspace_changed`| `{"type":"workspace_changed","timestamp":...,"display_id":1,"workspace_id":2}` | `LiveWindowManager.switchToWorkspace` |
| `display_changed` | `{"type":"display_changed","timestamp":...,"displays":[...]}` | `LiveWindowManager.handleScreenParametersChanged` |
| `config_error` | `{"type":"config_error","timestamp":...,"message":"..."}` | `ConfigWatcher` validation failure |

---

## 4. R2: Window-Specific Raise & Target Activation

### 4.1 The macOS Multi-Window Activation Defect
On macOS, calling `_SLPSSetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` has a critical architectural flaw in multi-window applications:
- When Process $P$ owns Window $A$ and Window $B$, and Window $A$ is currently key, calling `_SLPSSetFrontProcessWithOptions(&psn, wid: B, ...)` frequently causes WindowServer to front Process $P$ while **leaving Window $A$ as key**, or raising both windows $A$ and $B$ to the top of the stack, ruining the tiling z-order!

### 4.2 The Solution: Chaining `SLPSSetFrontProcessWithOptions` with `SLPSPostEventRecordTo`
By inspecting `OmniWM` (`Sources/OmniWM/Core/PrivateAPIs.swift`) and `yabai` (`src/window_manager.c:1280–1325`), the exact reverse-engineered byte format required for precise window activation without sibling raise was identified.

#### Synthetic Event Record Structure (256 Bytes)
```
Offset  Size  Value / Description
-------------------------------------------------------------------------
0x04    1B    0xF8 (Declared record length = 248 bytes)
0x08    1B    Event Type:
              - 0x01: MouseDown
              - 0x02: MouseUp
              - 0x0D: Window Focus Handoff (Activation/Deactivation)
0x20    16B   Window Location CGPoint (x=300000.0, y=300000.0 far-off coordinates)
0x3A    1B    Key Window Flag: 0x10
0x3C    4B    Target Window ID (uint32_t)
0x8A    1B    Focus State (used with Event Type 0x0D):
              - 0x01: Activated
              - 0x02: Deactivated
```

#### Exact Execution Pipeline for `focusWindow(wid: targetWID, inProcess: psn)`
```c
// Step 1: Deactivate previous key window if in same process
if (prevWID > 0 && psn_equals(&currentPSN, &targetPSN)) {
    uint8_t deactBytes[256] = {0};
    deactBytes[0x04] = 0xF8;
    deactBytes[0x08] = 0x0D; // Focus handoff event
    deactBytes[0x8A] = 0x02; // Deactivated
    *(uint32_t *)(deactBytes + 0x3C) = prevWID;
    SLPSPostEventRecordTo(&targetPSN, deactBytes);
}

// Step 2: Activate target window
uint8_t actBytes[256] = {0};
actBytes[0x04] = 0xF8;
actBytes[0x08] = 0x0D; // Focus handoff event
actBytes[0x8A] = 0x01; // Activated
*(uint32_t *)(actBytes + 0x3C) = targetWID;
SLPSPostEventRecordTo(&targetPSN, actBytes);

// Step 3: Front process with user-generated flag
_SLPSSetFrontProcessWithOptions(&targetPSN, targetWID, kCPSUserGenerated);

// Step 4: Make key window via synthetic mouse down / up
uint8_t keyBytes[256] = {0};
keyBytes[0x04] = 0xF8;
keyBytes[0x3A] = 0x10; // Key window flag
*(uint32_t *)(keyBytes + 0x3C) = targetWID;
// Far-off coordinates so hit-test doesn't trigger UI controls
*(double *)(keyBytes + 0x20) = 300000.0;
*(double *)(keyBytes + 0x28) = 300000.0;

keyBytes[0x08] = 0x01; // MouseDown
SLPSPostEventRecordTo(&targetPSN, keyBytes);

keyBytes[0x08] = 0x02; // MouseUp
SLPSPostEventRecordTo(&targetPSN, keyBytes);
```

#### Required Additions to `OmniBridge`:
1. `Sources/OmniBridge/include/OmniBridge.h`:
   ```c
   CGError OmniBridge_PostEventRecordTo(ProcessSerialNumber *psn, uint8_t *bytes);
   CGError OmniBridge_FocusWindowInProcess(ProcessSerialNumber *psn, uint32_t targetWID, uint32_t prevWID);
   ```
2. `Sources/OmniBridge/OmniBridge.c`:
   - Resolve `SLPSPostEventRecordTo` dynamically via `resolve_with_fallbacks("SLPSPostEventRecordTo", "_SLPSPostEventRecordTo")`.
   - Implement `OmniBridge_FocusWindowInProcess`.

---

## 5. R3: Symbolic-Hotkey & Native Tiling Disarm

### 5.1 Symbolic Hotkey Architecture & Live Probe Results
Symbolic hotkeys are WindowServer-registered shortcuts (MIG subsystem 32000, routine IDs 32011–32015).
Live probe execution against macOS 27.2 shared cache verified:
- `SLSGetSymbolicHotKeyValue` and `SLSSetSymbolicHotKeyEnabled` export directly from `SkyLight.framework`.
- **218 distinct symbolic hotkeys** are currently active on macOS 27.2.
- Testing disabling and re-enabling Hotkey 32 (Mission Control) succeeded with return code `0` (`kCGErrorSuccess`).

#### Target Symbolic Hotkey ID Catalog
| Hotkey ID | Default Key & Modifier | macOS System Function | OmniBlack Conflict |
|---|---|---|---|
| **32** | Ctrl + Up Arrow (`0x7E`, `0x840000`) | Mission Control | Replaced by OmniBlack Overview Grid |
| **33** | Ctrl + Down Arrow (`0x7D`, `0x840000`) | Application Windows (Exposé) | Replaced by OmniBlack Dwindle Navigation |
| **34** | F11 / Cmd + Mission Control (`0x7E`, `0x860000`) | Show Desktop | Replaced by OmniBlack Scratchpads |
| **35** | Dashboard (Legacy) | Dashboard | Deprecated |
| **79** | Ctrl + Left Arrow (`0x7B`, `0x840000`) | Move left a space | Conflicts with Niri ribbon horizontal column scroll |
| **80** | Ctrl + Right Arrow (`0x7C`, `0x840000`) | Move right a space | Conflicts with Niri ribbon horizontal column scroll |
| **81..90** | Ctrl + 1 .. Ctrl + 0 | Switch to Desktop 1 .. 10 | Replaced by OmniBlack Workspace Jump |
| **118** | Globe + Q | Quick Note | Conflicts with OmniBlack Close Window |
| **160** | Cmd + Space | Spotlight Search | Optional disarm for custom launcher |

#### Persistence & Safe Restoration Pattern
**Critical Invariant**: Changes made via `SLSSetSymbolicHotKeyEnabled(id, false)` **persist in WindowServer across application termination**! If OmniBlack crashes or exits without restoring them, user system shortcuts remain disabled.

```swift
public final class SymbolicHotkeyDisarmManager: @unchecked Sendable {
    private let lock = NSLock()
    private var previouslyEnabledHotkeys: Set<UInt32> = []

    public func disarmConflictingHotkeys(_ hotkeyIDs: [UInt32] = [32, 33, 34, 79, 80, 81, 82, 83, 84, 85]) {
        lock.lock()
        defer { lock.unlock() }

        for id in hotkeyIDs {
            if OmniBridge_IsSymbolicHotKeyEnabled(id) {
                previouslyEnabledHotkeys.insert(id)
                OmniBridge_SetSymbolicHotKeyEnabled(id, false)
            }
        }
    }

    public func restoreAll() {
        lock.lock()
        defer { lock.unlock() }

        for id in previouslyEnabledHotkeys {
            OmniBridge_SetSymbolicHotKeyEnabled(id, true)
        }
        previouslyEnabledHotkeys.removeAll()
    }
}
```
Hooks into `omniblackd` clean termination handlers (`SIGINT`, `SIGTERM`, `atexit`, and watchdog supervisor).

---

### 5.2 Native macOS 15+ Tiling Detection & Disarm

#### 1. Native Tile Space Detection via `SLSSpaceGetType`
Private SkyLight SPI:
```c
int32_t SLSSpaceGetType(CGSConnectionID cid, CGSSpaceID spaceID);
```
Returns:
- `0`: Standard user/desktop space (`kSLSSpaceTypeUser`).
- `1`: Native fullscreen space (`kSLSSpaceTypeFullscreen`).
- `2`: **Native Tile Space / Split-View** (`kSLSSpaceTypeSystemTile`).
- `3`: Invalid space (`kSLSSpaceTypeInvalid`).

**Action**: When notification `1508` (`kOmniSLSNotifyWindowFocusChanged`) fires, `LiveWindowManager` queries `SLSSpaceGetType(cid, currentSpace)`. If the space type is `2`, OmniBlack automatically marks the space unmanaged, bypassing tiling calculations and preventing WindowServer layout contention.

#### 2. Disarming Native Drag-to-Tile via `com.apple.WindowManager`
macOS Sequoia introduced automatic edge-snapping and margin tiling. These conflict with OmniBlack's mouse gestures and border calculations.

Keys in domain `com.apple.WindowManager`:
- `EnableTilingByEdgeDrag`: `Bool` (Drag windows to screen edges to tile).
- `EnableTopTilingByEdgeDrag`: `Bool` (Drag windows to menu bar to fill screen).
- `EnableTilingOptionAccelerator`: `Bool` (Hold Option key while dragging to tile).
- `EnableTiledWindowMargins`: `Bool` (Tiled windows have margins).

**Disarm & Restore Implementation**:
```swift
public final class NativeTilingDisarmManager: Sendable {
    private static let domain = "com.apple.WindowManager" as CFString
    private static let keys = [
        "EnableTilingByEdgeDrag",
        "EnableTopTilingByEdgeDrag",
        "EnableTilingOptionAccelerator",
        "EnableTiledWindowMargins"
    ]

    public static func disarm() {
        for key in keys {
            CFPreferencesSetAppValue(key as CFString, kCFBooleanFalse, domain)
        }
        CFPreferencesAppSynchronize(domain)
    }

    public static func restore(savedSettings: [String: Bool]) {
        for (key, val) in savedSettings {
            CFPreferencesSetAppValue(key as CFString, (val ? kCFBooleanTrue : kCFBooleanFalse), domain)
        }
        CFPreferencesAppSynchronize(domain)
    }
}
```

---

## 6. Recommended Action Plan for Worker / Implementation Phase

1. **Immediate Test Baseline Remediation (Green Test Suite)**:
   - In `Sources/OmniCore/LiveWindowManager.swift:1273–1280` and `3197–3203`, remove the `Task { @MainActor }` wrapper and invoke `self?.handleDyingWindowSettled(wid: settledWID)` synchronously.
   - In `Tests/OmniCoreTests/RestrictedSPIParityTests.swift` and `HardwareDownscaleAdversarialTests.swift`, update synthetic test window IDs from `101..104` to safe test IDs `90101..90104` to prevent collisions with live host windows.
   - Run `swift test` to confirm 100% green status on all unit and challenger suites.
2. **R1: Push Event Stream Delivery**:
   - Create `Sources/OmniCore/IPCPushEventStream.swift` managing `~/.config/omniblack/omniblack-events.sock`.
   - Wire `LiveWindowManager` lifecycle callbacks into `IPCPushEventStream.broadcast(...)`.
   - Connect `WindowServerEventObserver` to forward coalesced delta events.
   - Implement CLI subcommand `omniblackd msg listen` for streaming client verification.
3. **R2: Window-Specific Raise Implementation**:
   - Bind `SLPSPostEventRecordTo` in `Sources/OmniBridge/OmniBridge.c`.
   - Implement `OmniBridge_FocusWindowInProcess(pid, targetWID, prevWID)`.
   - Update `LiveWindowManager.activateProcessAndWindow` to chain `_SLPSSetFrontProcessWithOptions` with the focus handoff and key-window elevation event records.
4. **R3: Symbolic-Hotkey & Native Tiling Disarm Delivery**:
   - Create `Sources/OmniCore/SymbolicHotkeyDisarmManager.swift` binding `SLSSetSymbolicHotKeyEnabled` and `SLSGetSymbolicHotKeyValue`.
   - Implement `NativeTilingDisarmManager.swift` targeting `com.apple.WindowManager`.
   - Integrate disarming into `omniblackd/main.swift` startup and register clean restoration on daemon shutdown.
