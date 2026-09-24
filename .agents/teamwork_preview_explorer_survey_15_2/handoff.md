# Handoff Report: Technical Survey of R4, R5, R8

**Agent**: `teamwork_preview_explorer_survey_15_2`  
**Date**: 2026-09-23T14:10:00Z  
**Type**: Hard (Task Complete)  
**Primary Deliverable**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_2/survey_report.md`

---

## 1. Observation

1. **R4 Event Tap**:
   - `Sources/OmniCore/SkyLightHotkeyEngine.swift:452`:
     ```swift
     let mask = (1 << CGEventType.keyDown.rawValue)
     ```
   - `Sources/OmniCore/SkyLightHotkeyEngine.swift:545–558`:
     ```swift
     guard type == .keyDown else {
         return Unmanaged.passUnretained(event)
     }
     if engine.handleKeyEvent(keyCode: keyCode, flags: flags) {
         return nil
     }
     return Unmanaged.passUnretained(event)
     ```
   - `Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift:245–251`:
     ```swift
     let keyUpResult = hotkeyTapEventCallback(
         proxy: dummyProxy,
         type: .keyUp,
         event: optSpaceEvent,
         refcon: contextPtr
     )
     #expect(keyUpResult != nil, "keyUp event must pass through untouched")
     ```
   - `Sources/OmniBridge/OmniBridge.c:2264–2376`: `OmniBridge_CreateEventTap` resolves `SLSEventTapCreate` (7 parameters) with fallback to `SLEventTapCreate` (6 parameters) and `CGEventTapCreate`.
2. **R5 Display Management**:
   - `Sources/OmniCore/LiveWindowManager.swift:657–675`: Uses public `CGGetActiveDisplayList` (line 659) and `CGDisplayBounds(did)` (line 664) with ephemeral integer `CGDirectDisplayID`.
   - `Sources/OmniBridge/OmniBridge.c:77`: `typedef CFStringRef (*fn_CopyDisplayUUID)(int32_t, CFStringRef);` (incorrect 1-argument typedef).
   - In `SkyLight.framework`:
     - Disassembly of `SLSCopyDisplayUUID`: Takes 2 arguments: `(CGDirectDisplayID did, CFUUIDRef *outUUID)` and returns `CGError`.
     - Disassembly of `SLSCopyDisplayInfoDictionary`: Takes `(CGDirectDisplayID did)` and returns `CFDictionaryRef`. Live query on active display returned `DisplayVendorID: 1715`, `DisplayProductID: 10018`, `DisplaySerialNumber: 16843009`, `DisplayProductName: { en_US: "VG27A" }`, `kCGDisplayUUID: "30C9C10D-C731-4D38-A348-F0A267FC21E4"`.
     - Disassembly of `SLSBeginDisplayConfiguration`: Takes `(CGSDisplayConfigRef *outConfig) -> CGError`. Allocates 24-byte struct (`0xbeefcafe` magic).
     - Disassembly of `SLSConfigureDisplayOrigin`: Takes `(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y) -> CGError`. Appends opcode 1 with coordinates.
     - Disassembly of `SLSCompleteDisplayConfiguration`: Takes `(CGSDisplayConfigRef config, CGConfigureOption option) -> CGError`. Dispatches MIG 33009 (`_XCompleteDisplayConfiguration`). Option 2 calls `SLSSavePerUserConfigurationData()`.
     - Disassembly of `SLRestorePermanentDisplayConfiguration`: Takes `(void) -> CGError`. Restores persistent display settings saved by macOS.
3. **R8 Focus & Pointer Warp**:
   - `Sources/OmniCore/LiveWindowManager.swift:1299–1362`: Focus is recorded and window alphas applied via `SLSTransaction`, but no cursor warp or mouse focus calls exist.
   - In `SkyLight.framework`:
     - Disassembly of `SLSWarpCursorPosition`: Takes `(int32_t cid, float x, float y) -> CGError` and sends MIG 30224 (`_XWarpCursorPosition`).
     - **Live Execution**: Calling `SLSWarpCursorPosition(cid: 717427, 1791.0, 728.0)` returned `0` (`kCGErrorSuccess`) and immediately warped the hardware cursor from `(1786, 723)` to `(1791, 728)`.
     - Disassembly of `SLSSetMouseFocusWindow`: Takes `(int32_t cid, uint32_t wid) -> CGError` and sends MIG 30088 under entitlement `com.apple.private.skylight.mouse-focus-thief`.
     - Disassembly of `SLSTakeMouseFocusTracking`: Sends MIG 30698 (`_XTakeMouseFocusTracking`) under `mouse-focus-thief`.

---

## 2. Logic Chain

1. From Observation 1: Because `SkyLightHotkeyEngine` only taps `keyDown` and unconditionally passes `keyUp`, any intercepted keystroke suppresses `keyDown` but leaks `keyUp` to the focused application. This causes desynchronization in applications expecting matched pairs. Expanding the tap mask to `(1 << 10) | (1 << 11) | (1 << 12)` and tracking intercepted keys in an active set allows symmetrical suppression of `keyUp`.
2. From Observation 1: Capturing `flagsChanged` (12) allows the hotkey engine to track modifier states, enabling standalone modifier bindings (e.g. tap Control) and disambiguating left/right modifier keys.
3. From Observation 2: `CGDirectDisplayID` is non-persistent across monitor reconnects. Using `SLSCopyDisplayUUID` and `SLSCopyDisplayInfoDictionary` provides a persistent composite identity (`UUID + VendorID + ProductID + SerialNumber`).
4. From Observation 2: Batched monitor arrangement can be driven directly via `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, and `SLSCompleteDisplayConfiguration` (MIG 33009), persisting via option `kCGConfigurePermanently` (2) and `SLSSavePerUserConfigurationData`.
5. From Observation 3: Keyboard-driven focus traversal leaves the cursor on the previous window. Calling `SLSWarpCursorPosition(connectionID, Float(midX), Float(midY))` on focus changes instantly centers the cursor on the focused window. Adding a 50ms anti-ping-pong timestamp check prevents circular focus bounces when focus-follows-mouse is active.

---

## 3. Caveats

- `SLSTakeMouseFocusTracking` has 6 parameters whose full packing in MIG 30698 was partially reversed; however, `SLSSetMouseFocusWindow(cid, wid)` is fully mapped and independently operable for targeted mouse focus.
- The existing test suite in `SkyLightHotkeyEngineTests.swift` contains a test explicitly expecting `keyUp` to pass through untouched. When the implementer updates `SkyLightHotkeyEngine` to suppress `keyUp` for intercepted keys, this test must be realigned to test that intercepted keys suppress `keyUp` while non-intercepted keys pass through.

---

## 4. Conclusion

1. **R4 (Event Tap & Chords)**: Expanding the tap mask to `0x1C00` (`keyDown`, `keyUp`, `flagsChanged`) and adding an `activeInterceptedKeyCodes` set resolves the swallowed key leak. Adding a `ChordState` machine with 1.0s timeout and modal submaps delivers full chord engine parity.
2. **R5 (Display Persistence & Arrangement)**: Composite identity (`UUID + Vendor + Product + Serial`) from `SLSCopyDisplayUUID` and `SLSCopyDisplayInfoDictionary` solves the ephemeral display ID bug. The `SLSBeginDisplayConfiguration` pipeline directly drives multi-monitor arrangements under the held `displaycontrol` entitlement.
3. **R8 (FFM & Cursor Warp)**: `SLSWarpCursorPosition(cid, x, y)` is verified live. Integrating it into `LiveWindowManager` with a 50ms anti-ping-pong guard gives instant pointer warp without feedback loops. `SLSSetMouseFocusWindow(cid, wid)` enables server-side focus-follows-mouse without userspace mouse-move lag.

---

## 5. Verification Method

1. **Verify Report Existence**:
   ```bash
   test -f /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_15_2/survey_report.md
   ```
2. **Verify SkyLight Symbols & Signatures**:
   ```bash
   lldb .build/debug/omniblackd --batch \
     -o "image lookup -s SLSWarpCursorPosition" \
     -o "image lookup -s SLSSetMouseFocusWindow" \
     -o "image lookup -s SLSBeginDisplayConfiguration" \
     -o "image lookup -s SLSConfigureDisplayOrigin" \
     -o "image lookup -s SLSCompleteDisplayConfiguration" \
     -o "image lookup -s SLSCopyDisplayInfoDictionary"
   ```
3. **Verify Warp & Display Info Runtime Probing**:
   Run the Python probe provided in `survey_report.md` Section 3.2 and 4.2 to confirm live hardware values.
4. **Invalidation Conditions**:
   - If macOS 27.2 drops `_SLSWarpCursorPosition` or changes its 3-argument ABI `(int32_t cid, float x, float y)`.
   - If `SLSCopyDisplayUUID` return code is non-zero on an active display ID.
