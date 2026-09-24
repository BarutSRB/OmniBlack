# Handoff Report: Gen 15 Milestone M2 (R4 Event Tap & Chord Engine, R8 Server-Side FFM & Pointer Warp)

## 1. Observation

1. **API Signatures & MIG Routines**:
   - `SLSWarpCursorPosition`: SkyLight MIG subsystem routine 30224 converts float x/y coordinates via `fcvtzs` and accepts `(int32_t cid, float x, float y)`.
   - `SLSSetMouseFocusWindow`: SkyLight MIG subsystem routine 30088 passes `cid` in `x0` and `wid` in `x1`, gated by `com.apple.private.skyLight.mouse-focus-thief` or Universal Owner context.
   - `SLSTakeMouseFocusTracking`: SkyLight MIG subsystem routine 30698 takes `(bool enable, ...)` and obtains the connection mach port internally via `CGSGetMainConnectionMachPort`.
   - In `Sources/OmniBridge/include/OmniBridge.h` and `Sources/OmniBridge/OmniBridge.c`, these SPIs were declared, dynamically resolved via `resolve_with_fallbacks` with CGS aliases, and exposed as `OmniBridge_WarpCursorPosition`, `OmniBridge_SetMouseFocusWindow`, and `OmniBridge_TakeMouseFocusTracking` (along with backward compatibility aliases `DockBridge_*`).

2. **Event Tap Mask & Symmetric Suppression**:
   - In `Sources/OmniCore/SkyLightHotkeyEngine.swift`:
     - Original mask only intercepted `(1 << CGEventType.keyDown.rawValue)`.
     - Expanded to `(1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)` (mask value `0x1C00` / `7168`).
     - Added `activeInterceptedKeyCodes: Set<CGKeyCode>` under `lock: NSRecursiveLock`. When `keyDown` triggers a hotkey action, the `keyCode` is stored in `activeInterceptedKeyCodes` and the event is swallowed (`nil`). When a `keyUp` event arrives for that `keyCode`, it is removed and swallowed (`nil`), preventing orphaned `keyUp` events from leaking to client applications.
     - Non-intercepted `keyUp` events pass through untouched (`Unmanaged.passUnretained(event)`).

3. **Trigger Types & Chord State Machine**:
   - Implemented `BindingTrigger` enum:
     - `.press(allowRepeat: Bool)`: Triggers on `keyDown`. If `isRepeat` is true and `allowRepeat` is false, event is suppressed without triggering the action.
     - `.release`: Queues the binding in `pendingReleaseBindings` on `keyDown`, executes on matching `keyUp`, and swallows the `keyUp`.
     - `.repeat`: Triggers exclusively on autorepeat (`isRepeat == true`).
     - `.longPress(duration: TimeInterval)`: Schedules a `DispatchSourceTimer` (default 0.4s). If held until deadline, action fires and subsequent `keyUp` is swallowed without double-firing.
   - Implemented `flagsChanged` modifier transition tracking comparing `currentFlags` vs new flags, triggering `onModifierTransition?(keyCode, flags, isDown)` and executing chord bindings mapped to modifier transitions.
   - Implemented `ChordState` enum (`.idle`, `.inChord(prefix: KeyChord, timestamp: TimeInterval)`, `.inSubmap(name: String)`) with 1.0s timeout and modal submaps (`registerSubmap`, `enterSubmap`, `exitSubmap`).

4. **LiveWindowManager Pointer Warp & FFM**:
   - In `Sources/OmniCore/LiveWindowManager.swift`:
     - Added `warpCursorOnFocus: Bool`, `focusFollowsMouse: Bool`, `mouseFocusTrackingEnabled: Bool`, `lastWarpTimestamp: TimeInterval`, and `antiPingPongThreshold: TimeInterval = 0.050` (50ms).
     - Added `warpCursorTo(point: CGPoint) -> Bool` and `warpCursorTo(windowID: WindowID) -> Bool` (calculating window center as `midX`, `midY`).
     - Added `setMouseFocusWindow(windowID: WindowID) -> Bool` and `handleMouseFocus(windowID: WindowID) -> Bool` with a 50ms guard against `lastWarpTimestamp` to prevent circular focus bounce when FFM is active.
     - Added `setMouseFocusTracking(enabled: Bool) -> Bool` calling `OmniBridge_TakeMouseFocusTracking`.
     - Updated `activateSelectedWindow(wid: CGWindowID, warpCursor: Bool? = nil)` to automatically warp the cursor to window center when `warpCursor ?? warpCursorOnFocus` is true.

5. **Test Execution Results**:
   - `swift build`: Completed with 0 errors, 0 warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
   - `swift build -c release`: Completed with 0 errors, 0 warnings.
   - `swift test --filter SkyLightHotkeyEngineTests`: 11 of 11 tests passed in 0.190s.
   - `swift test --filter ChordEngineAndWarpTests`: 10 of 10 tests passed in 0.055s.
   - `swift test --filter LiveWindowManager`: 37 of 37 tests passed in 0.420s.

---

## 2. Logic Chain

1. **Problem Statement**:
   - Under Universal Ownership on macOS 27.2 (arm64e), keyboard input interception without symmetric keyUp suppression causes orphaned `keyUp` events to reach frontmost applications, disrupting application-level key state tracking.
   - Hotkey handling was previously limited to basic single-stroke `keyDown` without chord sequences, autorepeat filtering, release triggers, or modifier tracking.
   - Focus changes driven by keyboard shortcuts in tiling environments left the cursor stranded in old window coordinates; simultaneous Focus-Follows-Mouse (FFM) caused ping-pong focus fights between programmatic focus changes and hardware mouse coordinates.

2. **Resolution & Invariants**:
   - By capturing `0x1C00` (keyDown, keyUp, flagsChanged) at the `_SLSEventTapCreate` level, all physical keyboard transitions flow into the engine.
   - By recording intercepted keycodes in `activeInterceptedKeyCodes: Set<CGKeyCode>`, any key consumed on press has its release event swallowed deterministically. Keys not handled by OmniBlack return `Unmanaged.passUnretained(event)`, preserving transparent passthrough for system and application inputs.
   - By isolating autorepeats via `CGEvent.getIntegerValueField(.keyboardEventAutorepeat)`, bindings configured with `allowRepeat: false` or trigger type `.press` do not spam commands on held keys.
   - By wrapping cursor warp coordinates via `SLSWarpCursorPosition(cid, float x, float y)` and asserting an `antiPingPongThreshold` of 50ms in `handleMouseFocus`, cursor warping cleanly updates pointer location without triggering recursive focus churn.

---

## 3. Caveats

- In headless test execution environments lacking an active WindowServer GUI session, SPI calls `SLSWarpCursorPosition` and `SLSSetMouseFocusWindow` return `kCGErrorInvalidConnection` (-1) or `kCGErrorIllegalArgument` (1001) because no live display connection is active. All implementations in `OmniBridge` and `LiveWindowManager` gracefully guard against invalid connection IDs and non-zero return codes, as verified by `ChordEngineAndWarpTests`.
- No `AXUIElement` or AppKit public mutation APIs were introduced; external compositor boundary invariants are strictly preserved.

---

## 4. Conclusion

Milestone M2 (R4: Event Tap Extension & Chord Engine; R8: Server-Side FFM & Pointer Warp) is fully implemented, verified, and passing all tests under Swift 6 strict concurrency with zero compiler warnings and zero stubs.

---

## 5. Verification Method

To independently verify the implementation:

1. **Verify Build**:
   ```bash
   swift build
   swift build -c release
   ```
   Both commands must complete with exit code `0` and 0 compiler warnings.

2. **Verify Test Suites**:
   ```bash
   swift test --filter SkyLightHotkeyEngineTests
   swift test --filter ChordEngineAndWarpTests
   swift test --filter LiveWindowManager
   ```
   All test cases in each suite must pass cleanly.

3. **Inspect Implementation Files**:
   - `Sources/OmniBridge/include/OmniBridge.h`: lines declaring `OmniBridge_WarpCursorPosition`, `OmniBridge_SetMouseFocusWindow`, `OmniBridge_TakeMouseFocusTracking`.
   - `Sources/OmniBridge/OmniBridge.c`: dynamic symbol resolution and MIG wrappers.
   - `Sources/OmniCore/SkyLightHotkeyEngine.swift`: event tap mask `0x1C00`, `activeInterceptedKeyCodes`, `BindingTrigger`, chord state machine, modifier transition tracking.
   - `Sources/OmniCore/LiveWindowManager.swift`: `warpCursorTo`, 50ms anti-ping-pong guard, mouse focus tracking.
   - `Tests/OmniCoreTests/ChordEngineAndWarpTests.swift`: 10 comprehensive tests.
