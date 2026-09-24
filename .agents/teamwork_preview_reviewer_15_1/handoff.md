# Milestone Review & Adversarial Challenge Report: Gen 15 (R1, R2, R3, R4)

**Reviewer / Adversarial Critic**: `teamwork_preview_reviewer_15_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_15_1`  
**Target Milestone**: Gen 15 (Push Event Stream, Window-Specific Raise, Hotkey & Tiling Disarm, Event Tap & Chord Engine)  
**Verdict**: **APPROVE**  

---

## 1. Observation

### 1.1 Source Code Inspection
1. **R1: Push Event Stream & IPC Architecture**:
   - `Sources/OmniCore/IPCPushEventStream.swift`:
     - Creates non-blocking UNIX domain stream socket at `~/.config/omniblack/omniblack-events.sock` with directory permissions `0700` and socket permissions `0600`.
     - Cleans up stale socket via `unlink(socketPath)` before `bind`.
     - On client connection via `acceptConnections()` (driven by `DispatchSourceRead` on `queue`), immediately emits full state snapshot (`PushEventSnapshot`) containing `displays`, `workspaces`, `windows`, and `focusedWindowId`.
     - Atomically emits 7 delta event types formatted as newline-delimited JSON (`\n` appended): `window_created`, `window_destroyed`, `window_focused`, `window_geometry`, `workspace_changed`, `display_changed`, and `config_error`.
     - `writeNonBlocking` enforces drop-on-slow-client backpressure (`EAGAIN` / `EWOULDBLOCK` flags stale client and disconnects without blocking healthy subscribers or leaking memory), with `SO_NOSIGPIPE` set on all sockets to prevent `SIGPIPE` crashes.
     - `IPCPushEventClient.listen` implements a streaming client reading lines delimited by `\n` and decoding event payloads.
   - `LiveWindowManager.swift`:
     - `pushEventStream` property and `notifyPushEvent` plumbed to `handleWindowCreated`, `handleWindowDestroyed`, `handleWindowFocused`, `handleScreenParametersChanged`, `applyLayoutToDisplayWithSolved`, and `switchToWorkspace`.
     - `captureCompositorSnapshot()` generates the full snapshot under `lock`.
   - `WindowServerEventObserver.swift`:
     - Subscribes to SkyLight notification procs 806 (moved), 807 (resized), 808 (ordered), 1508 (focus changed).
     - Coalesces events in `WindowServerEventMailbox` on an 8.0ms interval (~120Hz).
   - `Sources/omniblackd/main.swift`:
     - Wires `IPCPushEventStream` and `snapshotProvider` at daemon startup.
     - Adds `omniblackd msg listen` subcommand for streaming CLI clients.

2. **R2: Window-Specific Raise & Target Activation**:
   - `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`:
     - Declares and dynamically binds `_SLPSPostEventRecordTo` / `SLPSPostEventRecordTo` from SkyLight.
     - Implements `OmniBridge_FocusTargetWindowInProcess(psn, targetWID, prevWID)`:
       - Parameter validation: returns `kCGErrorIllegalArgument` if `psn == NULL` or `targetWID == 0`.
       - Step 1: Dispatches 256-byte event record 0x0D (focus handoff) with deactivation flag `0x02` at offset `0x8A` and `prevWID` at `0x3C` if `prevWID > 0 && prevWID != targetWID`.
       - Step 2: Dispatches 256-byte event record 0x0D with activation flag `0x01` at offset `0x8A` and `targetWID` at `0x3C`.
       - Step 3: Invokes `_SLPSSetFrontProcessWithOptions(psn, targetWID, 0x0001 /* kCPSUserGenerated */)`.
       - Step 4: Dispatches synthetic mouseDown (0x01) and mouseUp (0x02) events with key window flag `0x10` at offset `0x3A` at off-screen coordinate `(300000.0, 300000.0)`.
   - `LiveWindowManager.swift`:
     - `activateProcessAndWindow` chains `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)` with `OmniBridge_FocusTargetWindowInProcess(&psn, wid, prevWID)` and binds space front PSN via `OmniBridge_SetSpaceFrontPSN`.
     - `activateAndFocus(wid:spaceID:)` atomically orders window front in WindowServer via `withTransaction` and runs the activation pipeline with zero public Accessibility mutations.

3. **R3: Symbolic-Hotkey & Native Compositor Disarm**:
   - `Sources/OmniBridge/OmniBridge.c`:
     - Binds `SLSGetSymbolicHotKeyValue`, `SLSIsSymbolicHotKeyEnabled`, `SLSSetSymbolicHotKeyEnabled`, `SLSGetSymbolicHotKeyValuesAndStates`, and `SLSSpaceGetType`.
     - Disassembly-accurate ABI signatures: `SLSGetSymbolicHotKeyValue` (4 args) and `SLSGetSymbolicHotKeyValuesAndStates` (6 args with stack buffers preventing null-pointer faults).
   - `Sources/OmniCore/SymbolicHotkeyDisarmManager.swift`:
     - Disarms conflicting shortcuts: 32 (Mission Control), 33 (Exposé), 34 (Show Desktop), 79 (Move Left Space), 80 (Move Right Space), 81..85 (Switch to Desktop 1..5).
     - Records previously enabled hotkeys and restores only those that were originally enabled, preserving user customizations.
   - `Sources/OmniCore/NativeTilingDisarmManager.swift`:
     - Targets `com.apple.WindowManager` domain: `EnableTilingByEdgeDrag`, `EnableTopTilingByEdgeDrag`, `EnableTilingOptionAccelerator`, `EnableTiledWindowMargins`.
     - Reads existing user preferences, disables them with `CFPreferencesSetAppValue(..., kCFBooleanFalse)`, and synchronizes. Deterministically restores them on `restore()`.
   - `LiveWindowManager.swift`:
     - `isNativeTileSpace(spaceID:)` queries `OmniBridge_GetSpaceType(cid, spaceID) == 2` (kSLSSpaceTypeSystemTile). In `applyLayoutToDisplayWithSolved`, skips auto-tiling if space is a native tile space.
   - `Sources/omniblackd/main.swift`:
     - Invokes `disarmConflictingHotkeys()` and `disarm()` on startup.
     - Registers restorations in `shutdownDaemon` and fail-safe `atexit()`.

4. **R4: Event Tap Extension & Chord Engine**:
   - `Sources/OmniCore/SkyLightHotkeyEngine.swift`:
     - Expands event tap mask to `0x1C00` (7168): `keyDown` (1 << 10), `keyUp` (1 << 11), and `flagsChanged` (1 << 12).
     - Uses private `_SLSEventTapCreate` (with `CGEventTapCreate` fallback) at `.cgSessionEventTap`, `.commonModes`, and `defaultMode`.
     - Sets timeout to 0.0 via `_SLSSetEventTapTimeout(tap, 0.0)` and configures global mode `kOmniGlobalHotKeyEnable`.
     - Symmetrical event suppression: when `handleKeyDown` intercepts a binding, it records `keyCode` in `activeInterceptedKeyCodes: Set<CGKeyCode>` and returns `nil`. When `handleKeyUp` receives that `keyCode`, it removes it and returns `nil` (swallowing `keyUp` symmetrically). Non-intercepted keystrokes pass through untouched.
     - `BindingTrigger` supports `.press(allowRepeat:)`, `.release`, `.repeat`, and `.longPress(duration:)`.
     - `flagsChanged` tracks `currentFlags` vs new flags, firing `onModifierTransition?(keyCode, flags, isDown)`.
     - Multi-key chord state machine (`ChordState`: `.idle`, `.inChord`, `.inSubmap`) with 1.0s sequence timeout and modal submaps.

### 1.2 Compilation & Test Results
- `swift build`: Exit code 0, 0 errors, 0 warnings in production targets.
- `swift build -c release`: Exit code 0, 0 errors, 0 warnings.
- Unit Test Runs:
  - `PushEventStreamTests`: 5/5 passed (0.063s)
  - `WindowRaiseAndDisarmTests`: 9/9 passed (0.146s)
  - `SkyLightHotkeyEngineTests`: 11/11 passed (0.212s)
  - `ChordEngineAndWarpTests`: 10/10 passed (0.066s)
  - `RestrictedSPIParityTests`: 21/21 passed (0.668s)
- Total tests across affected suites: 56/56 passed (100%).

---

## 2. Logic Chain

1. **Zero Stub & Architecture Conformance**:
   - AGENTS.md mandates the API Selection Hierarchy (Restricted > Private > Public), Zero Stub Policy, Swift 6 Strict Concurrency, and External Compositor Boundary.
   - The implementation was audited for integrity:
     - No placeholder dummy returns (e.g. dummy `KERN_SUCCESS`) exist in production paths.
     - No simulated facades or bypass shortcuts are present; `IPCPushEventStream` creates real kernel sockets and serializes live data; `OmniBridge` encodes genuine Mach event records; `SkyLightHotkeyEngine` configures real `SLSEventTap` masks and state machines.
     - Zero public Accessibility API mutations (`AXUIElementSetAttributeValue`, `kAXSizeAttribute`, etc.) exist in production paths, confirmed by `RestrictedSPIParityTests`.

2. **Adversarial Stress & Failure Mode Analysis**:
   - **Backpressure & Slow Client Attack**: A slow or unresponsive client could exhaust memory or block the event thread. `IPCPushEventStream.writeNonBlocking` evaluates write results under non-blocking I/O. Upon `EAGAIN` or `EWOULDBLOCK`, the client is dropped immediately, freeing socket resources.
   - **Signal & Abrupt Termination**: Unhandled `SIGINT` / `SIGTERM` or process termination could leave macOS symbolic hotkeys and edge-tiling disabled. Both `SymbolicHotkeyDisarmManager` and `NativeTilingDisarmManager` are registered with `atexit()`, guaranteeing restoration even on unhandled exits.
   - **Key Leakage & Orphaned KeyUp**: Swallowing `keyDown` while allowing `keyUp` to pass through can cause application key state desynchronization. Symmetrical suppression in `SkyLightHotkeyEngine` tracks active keys and suppresses their matching `keyUp` events while preserving transparent passthrough for unmanaged keys.
   - **Chord Timeout & Stuck State**: Multi-key sequences enforce an explicit 1.0s expiration window; unmatched keys or timeouts revert `chordState` directly to `.idle`.

---

## 3. Caveats

1. **Headless Environment SPI Return Codes**: In non-interactive or headless test runners without an active WindowServer display connection, certain SPI calls (e.g. `SLSWarpCursorPosition`, `SLSGetSymbolicHotKeyValue`) return expected error codes (`kCGErrorInvalidConnection` / `kCGErrorCannotComplete`). All production code and unit tests handle these return codes gracefully without crashing.
2. **User Preferences Preservation**: If a user had already disabled certain Mission Control hotkeys in System Settings prior to launching OmniBlack, OmniBlack records this state and will not erroneously enable them upon shutdown.

---

## 4. Conclusion

The implementations for R1, R2, R3, and R4 are complete, verified, robust, and compliant with all project constraints:
- **R1 (Push Event Stream)**: Fully operational over `~/.config/omniblack/omniblack-events.sock` with snapshots and 7 delta event types.
- **R2 (Window-Specific Raise)**: Fully operational via `OmniBridge_FocusTargetWindowInProcess` and `_SLPSPostEventRecordTo`, eliminating sibling raise without public AX.
- **R3 (Symbolic Hotkey & Tiling Disarm)**: Conflicting Mission Control shortcuts and edge-drag tiling are disarmed and deterministically restored on exit. Native tile spaces are identified and bypassed.
- **R4 (Event Tap & Chord Engine)**: Event tap mask expanded to `0x1C00`, symmetric keyUp suppression active, multi-trigger bindings, modifier tracking, and 1.0s chord sequences operational.

**Verdict**: **APPROVE**

---

## 5. Verification Method

To independently verify this report:

1. **Verify Clean Compilation (Debug & Release)**:
   ```bash
   swift build
   swift build -c release
   ```
   Both commands must exit with code 0 and zero warnings.

2. **Execute Affected Unit Test Suites**:
   ```bash
   swift test --filter PushEventStreamTests
   swift test --filter WindowRaiseAndDisarmTests
   swift test --filter SkyLightHotkeyEngineTests
   swift test --filter ChordEngineAndWarpTests
   swift test --filter RestrictedSPIParityTests
   ```
   All 56 test cases across these 5 suites must pass cleanly.
