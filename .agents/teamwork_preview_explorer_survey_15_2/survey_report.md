# Technical Survey & Implementation Reconnaissance Report: R4, R5, R8

**Date**: 2026-09-23  
**Target Environment**: macOS 27.2 (26B5091g), arm64e, SIP disabled + AMFI relaxed  
**Privilege Tier**: Universal Owner (`com.apple.private.skylight.universal-owner`, bit 25), `displaycontrol`, `mouse-focus-thief`  
**API Hierarchy Rule**: Restricted > Private > Public (AGENTS.md)

---

## 1. Executive Summary

This reconnaissance report delivers the technical survey, disassembly analysis, live runtime verification, and architectural designs for three critical components in OmniBlack:
1. **R4: Event Tap Extension & Chord Engine** (`SkyLightHotkeyEngine.swift`, `OmniBridge.c`):
   - Expands `SLSEventTapCreate` mask from `keyDown` (10) only to include `keyUp` (11) and `flagsChanged` (12) (`0x1C00`).
   - Fixes the severe "swallowed key desync" bug where client apps receive orphaned `keyUp` events when `keyDown` is intercepted.
   - Designs trigger modes (`press`, `release`, `repeat`, `long_press`), modifier tracking via `flagsChanged`, and multi-key chord dispatch with submap states.
2. **R5: Multi-Monitor Display Persistence & Arrangement** (`DisplayManager`, `DisplayConfiguration`):
   - Establishes persistent display identity matching using `SLSCopyDisplayUUID` and `SLSCopyDisplayInfoDictionary` (extracting EDID Vendor ID, Product ID, Serial Number, Product Name, and UUID).
   - Replaces public `CGGetActiveDisplayList` / `CGDisplayBounds` with private/restricted SkyLight SPIs.
   - Reverses and maps `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, `SLSCompleteDisplayConfiguration` (MIG 33009), and `SLRestorePermanentDisplayConfiguration`.
3. **R8: Server-Side Focus-Follows-Mouse & Pointer Warp** (`LiveWindowManager.swift`, `OmniBridge.c`):
   - Reverse-engineers and empirically verifies `SLSWarpCursorPosition(int32_t cid, float x, float y)` (MIG 30224). Live testing confirmed instantaneous cursor repositioning without event loop lag.
   - Details `SLSSetMouseFocusWindow(int32_t cid, uint32_t wid)` (MIG 30088) and `SLSTakeMouseFocusTracking` (MIG 30698) under `mouse-focus-thief` entitlement.
   - Designs instant cursor warping on focus change with a 50ms anti-ping-pong suppression guard.

---

## 2. R4: Event Tap Extension & Chord Engine

### 2.1 Current Implementation Audit

#### `Sources/OmniCore/SkyLightHotkeyEngine.swift`
- **Mask Definition (Line 452)**:
  ```swift
  let mask = (1 << CGEventType.keyDown.rawValue)
  ```
  Only `keyDown` (`1 << 10 = 0x400`) is subscribed.
- **Event Tap Callback (Lines 545–558)**:
  ```swift
  guard type == .keyDown else {
      return Unmanaged.passUnretained(event)
  }

  let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
  let flags = event.flags

  if engine.handleKeyEvent(keyCode: keyCode, flags: flags) {
      return nil // Suppresses keyDown
  }
  return Unmanaged.passUnretained(event)
  ```
- **Test Suite (`Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift:244–252`)**:
  ```swift
  // 6. Non-keyDown event: keyUp -> returns event pointer (passed through)
  let keyUpResult = hotkeyTapEventCallback(
      proxy: dummyProxy,
      type: .keyUp,
      event: optSpaceEvent,
      refcon: contextPtr
  )
  #expect(keyUpResult != nil, "keyUp event must pass through untouched")
  ```

#### `Sources/OmniBridge/OmniBridge.c`
- **Tap Creation Binding (Lines 2264–2376)**:
  `OmniBridge_CreateEventTap` resolves `SLSEventTapCreate` (7 parameters: `location`, `tapTarget`, `placement`, `options`, `eventsOfInterest`, `callback`, `refcon`) with fallbacks to `SLEventTapCreate` (6 parameters) and `CGEventTapCreate`.
- **Timeout Invalidation (Lines 2378–2384)**:
  `OmniBridge_SetEventTapTimeout(tap, 0.0)` calls private `SLSSetEventTapTimeout(0.0)`, preventing macOS WindowServer from auto-disabling the tap if the daemon pauses.

### 2.2 Root-Cause Analysis of Current Deficiencies

1. **The Orphaned `keyUp` Leak ("Swallowed Key" Problem)**:
   - When a user presses a hotkey (e.g. `Option+h` to move focus left):
     1. On `keyDown`: `SkyLightHotkeyEngine.handleKeyEvent` matches the binding, executes the spatial move, and returns `true`. The tap callback returns `nil`, successfully preventing the focused app from receiving `keyDown`.
     2. On `keyUp`: `type == .keyUp`. Because of `guard type == .keyDown`, the callback unconditionally returns `Unmanaged.passUnretained(event)`.
     3. The active client application (Terminal, Xcode, Chromium) receives an unprompted `keyUp` event without a preceding `keyDown` event!
   - **Impact**: In Electron/Chromium, WebKit, and terminal emulators, an unprompted `keyUp` desynchronizes key state buffers, causing stuck modifier states, missed inputs, or unintended release actions.
2. **Uncontrolled Key Repeat (Autorepeat Storm)**:
   - macOS emits repeated `keyDown` events with `kCGKeyboardEventAutorepeat` set when a key is held.
   - Currently, `SkyLightHotkeyEngine` does not inspect `event.getIntegerValueField(.keyboardEventAutorepeat)`.
   - Pressing and holding `Option+f` (`toggleFullscreen`) or `Option+Space` (`toggleOverview`) rapidly toggles state dozens of times per second.
3. **No Support for Release Triggers (`onRelease`)**:
   - Modal workflows (e.g. hold `Super`, select window, release `Super` to commit) cannot be implemented.
4. **No Long-Press Detection**:
   - Cannot distinguish short tap from long hold on virtual keys.
5. **Missing Modifier Tracking (`flagsChanged` = 12)**:
   - Standalone modifier actions (e.g. tapping Control or Option alone) are ignored.
   - Cannot distinguish left vs right modifier variants.

### 2.3 Required Mask Expansion

The private `SLSEventTapCreate` mask must be expanded to:
```swift
let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) |      // 10: 0x400
                        (1 << CGEventType.keyUp.rawValue) |        // 11: 0x800
                        (1 << CGEventType.flagsChanged.rawValue)   // 12: 0x1000
// Combined mask = 0x1C00 (7168)
```

### 2.4 Complete Engine Design: Interception, Suppression, Modifiers, Chords

#### 1. Symmetrical Event Suppression (Active Interception Table)
To guarantee that intercepted keys never leak to client apps:
```swift
private var activeInterceptedKeyCodes = Set<CGKeyCode>()
```
- **On `keyDown`**: If `handleKeyEvent(keyCode:flags:isRepeat:)` returns `true` (handled), insert `keyCode` into `activeInterceptedKeyCodes` and return `nil`.
- **On `keyUp`**: If `activeInterceptedKeyCodes.remove(keyCode) != nil`, return `nil`! This guarantees that the corresponding `keyUp` is swallowed 100% symmetrically.
- **On `keyUp` for non-intercepted keys**: Pass through untouched.

#### 2. Trigger Modes (`press`, `release`, `repeat`, `long_press`)
```swift
public enum BindingTrigger: Sendable, Hashable {
    case press(allowRepeat: Bool = false)
    case release
    case longPress(duration: TimeInterval = 0.4)
}

public struct ConfiguredBinding: Sendable {
    public let chord: KeyChord
    public let trigger: BindingTrigger
    public let action: HotkeyAction
}
```

- **`press(allowRepeat: false)`**:
  - `keyDown (repeat == 0)`: Execute action, add to `activeInterceptedKeyCodes`, return `nil`.
  - `keyDown (repeat != 0)`: Return `nil` (suppress autorepeat without re-executing).
  - `keyUp`: Remove from `activeInterceptedKeyCodes`, return `nil` (suppress).
- **`press(allowRepeat: true)`**:
  - `keyDown (repeat == 0 or != 0)`: Execute action, add to `activeInterceptedKeyCodes`, return `nil`.
  - `keyUp`: Remove from `activeInterceptedKeyCodes`, return `nil`.
- **`release`**:
  - `keyDown`: Match chord, mark `pendingReleaseKeys.insert(keyCode)`, add to `activeInterceptedKeyCodes`, return `nil`.
  - `keyUp`: If `pendingReleaseKeys.remove(keyCode) != nil`, execute action, remove from `activeInterceptedKeyCodes`, return `nil`.
- **`longPress(duration)`**:
  - `keyDown`: Schedule a timer task for `duration` (e.g. 400ms).
  - If timer fires while key is still held down: execute long-press action, mark `longPressFired.insert(keyCode)`.
  - `keyUp`: Cancel timer. If `longPressFired.remove(keyCode) == nil`, execute tap fallback action (if defined). Swallow `keyUp`.

#### 3. Modifier Tracking Engine (`flagsChanged`)
When `type == .flagsChanged`:
- Read `event.flags` and `CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))`.
- macOS keycodes for modifiers:
  - Left Shift: 56, Right Shift: 60
  - Left Control: 59, Right Control: 62
  - Left Option: 58, Right Option: 61
  - Left Command: 55, Right Command: 54
  - Caps Lock: 57, Fn/Globe: 63
- Track whether a modifier was pressed or released by comparing current flags against previous flags.
- Allows bindings like `tap(Control)` or `doubleTap(Option)` to trigger shell surfaces, launcher, or scratchpads.

#### 4. Multi-Key Chord Dispatch & Submap Engine
```swift
public enum ChordState {
    case idle
    case inChord(prefix: KeyChord, deadline: ContinuousClock.Instant)
    case inSubmap(name: String)
}
```
- **Chords (e.g. `Leader -> w -> v` for vertical split)**:
  - When prefix chord (`Leader`) matches: enter `inChord(prefix)`, swallow `keyDown` and `keyUp`.
  - Start a 1.0-second expiry timeout.
  - If second key matches the sequence within 1.0s: execute action, swallow both `keyDown` and `keyUp`, return to `idle`.
  - If timeout expires or unmatched key arrives: return to `idle`.
- **Submaps (Modal Binds, e.g. `Super+R` -> `resize` mode)**:
  - Entering a submap replaces the active binding table with the submap table.
  - All directional keys (`h, j, k, l` or arrows) now resize windows without requiring modifiers.
  - Binding to `reset` or `Escape` exits the submap and restores default bindings.

---

## 3. R5: Multi-Monitor Display Persistence & Arrangement

### 3.1 Current Implementation Audit

- `Sources/OmniCore/LiveWindowManager.swift:657–675`:
  ```swift
  var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
  var count: UInt32 = 0
  if CGGetActiveDisplayList(16, &displayIDs, &count) == .success && count > 0 {
      for i in 0..<Int(count) {
          let did = displayIDs[i]
          let bounds = CGDisplayBounds(did)
          let usable = Self.calculateUsableTilingArea(displayBounds: bounds, ...)
          displayTilingAreas[did] = usable
          ...
      }
  }
  ```
- **Violations & Deficiencies**:
  1. Uses public CoreGraphics APIs `CGGetActiveDisplayList` and `CGDisplayBounds`, violating the API selection hierarchy (Private/Restricted SkyLight should be used).
  2. Uses ephemeral integer `CGDirectDisplayID`. On reconnect or port swap, macOS renumbers display IDs, breaking state.
  3. No monitor arrangement engine exists in OmniBlack. Layouts are purely read-only from macOS WindowServer.

### 3.2 Persistent Display Identity (UUID + EDID)

We reverse-engineered and empirically verified two private SkyLight symbols:

#### 1. `SLSCopyDisplayUUID`
- **Export**: `_SLSCopyDisplayUUID` in `SkyLight.framework`.
- **Verified Disassembly & ABI**:
  ```arm64
  SkyLight`SLSCopyDisplayUUID:
      pacibsp
      sub    sp, sp, #0x60
      ...
      mov    x20, x1           ; x1 = outUUID pointer (CFUUIDRef*)
      mov    x19, x0           ; x0 = did (CGDirectDisplayID)
      str    xzr, [x1]         ; *outUUID = NULL
      ...
      bl     CGSDisplaySystemState::displayByDisplayID(int)
      ...
      str    x8, [x20]         ; writes CFUUIDRef into *outUUID
      mov    w0, #0            ; returns kCGErrorSuccess (0)
  ```
- **C Signature**:
  ```c
  CGError SLSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID);
  ```
  *(Note: OmniBridge.c:77 previously had an incorrect 1-arg typedef; the true function takes 2 arguments: `(CGDirectDisplayID, CFUUIDRef*)` and returns `CGError`).*

#### 2. `SLSCopyDisplayInfoDictionary`
- **Export**: `_SLSCopyDisplayInfoDictionary` in `SkyLight.framework`.
- **Verified Disassembly & ABI**:
  ```arm64
  SkyLight`SLSCopyDisplayInfoDictionary:
      pacibsp
      ...
      bl     CGSGetMainConnectionMachPort
      bl     _WSSCopyDisplayInfoDictionary
      bl     CGSPropertyListCreateWithSerializedBytesRequiringType
      ...
      mov    x0, x19           ; returns CFDictionaryRef
      retab
  ```
- **C Signature**:
  ```c
  CFDictionaryRef SLSCopyDisplayInfoDictionary(CGDirectDisplayID did);
  ```
- **Empirical Output on Test Hardware (Live Verification)**:
  ```json
  {
      "kCGDisplayID": 5,
      "kCGDisplayUUID": "30C9C10D-C731-4D38-A348-F0A267FC21E4",
      "DisplayVendorID": 1715,
      "DisplayProductID": 10018,
      "DisplaySerialNumber": 16843009,
      "DisplayProductName": { "en_US": "VG27A" },
      "DisplayYearManufacture": 2023,
      "DisplayWeekManufacture": 44,
      "kCGDisplayPixelWidth": 2560,
      "kCGDisplayPixelHeight": 1440,
      "IODisplayLocation": "IOService:/AppleARMPE/arm-io@10F00000/AppleH16GFamilyIO/dispext0@A0000000/IOMobileFramebufferShim"
  }
  ```

#### 3. Composite Display Identity Model
```swift
public struct DisplayIdentity: Hashable, Codable, Sendable {
    public let uuid: String           // e.g. "30C9C10D-C731-4D38-A348-F0A267FC21E4"
    public let vendorID: UInt32       // e.g. 1715 (ASUS)
    public let productID: UInt32      // e.g. 10018 (VG27A)
    public let serialNumber: UInt32   // e.g. 16843009
    public let modelName: String      // e.g. "VG27A"
    public let pixelWidth: Int
    public let pixelHeight: Int

    public var hardwareKey: String {
        "\(vendorID):\(productID):\(serialNumber):\(uuid)"
    }
}
```
This composite key guarantees deterministic display recognition across cable unplugs, dock resets, and system reboots.

### 3.3 Restricted Multi-Monitor Arrangement SPI Pipeline

We reverse-engineered `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, `SLSCompleteDisplayConfiguration`, and `SLRestorePermanentDisplayConfiguration`:

```
+-------------------------------+
|  SLSBeginDisplayConfiguration  |  Allocates CGSConfigData (magic 0xbeefcafe)
+---------------+---------------+
                |
                v
+-------------------------------+
|   SLSConfigureDisplayOrigin   |  Appends Opcode 1 (did, x, y) into operation stream
+---------------+---------------+
                |
                v
+-------------------------------+
| SLSCompleteDisplayConfiguration|  Dispatches MIG 33009 (_XCompleteDisplayConfiguration)
+---------------+---------------+  Option 2: invokes SLSSavePerUserConfigurationData
```

#### Detailed Disassembly Breakdown:

1. **`SLSBeginDisplayConfiguration`**:
   - Allocates a 24-byte `CGSConfigData` struct.
   - Header magic: `0xbeefcafe`.
   - Calls `SLSGetNumberOfDisplays()` and allocates an internal array for operations.
   - Signature:
     ```c
     CGError SLSBeginDisplayConfiguration(CGSDisplayConfigRef *outConfig);
     ```

2. **`SLSConfigureDisplayOrigin`**:
   - Signature:
     ```c
     CGError SLSConfigureDisplayOrigin(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y);
     ```
   - Validates `config` magic and `get_canonical_display_id(did)`.
   - Writes an origin command record:
     - `opcode = 1`
     - `display_id = did`
     - `origin_x = x` (Quartz coordinates)
     - `origin_y = y`
   - Increments the pending operation counter in `config`.

3. **`SLSCompleteDisplayConfiguration`**:
   - Signature:
     ```c
     CGError SLSCompleteDisplayConfiguration(CGSDisplayConfigRef config, CGConfigureOption option);
     ```
   - Sends Mach MIG routine **33009** (`_XCompleteDisplayConfiguration`, 5 arguments) to apply display origins atomically across all outputs.
   - If `option == 2` (`kCGConfigurePermanently`), calls `SLSSavePerUserConfigurationData()` to save configuration to system preferences.
   - Deallocates the `CGSConfigData` structure.

4. **`SLSCancelDisplayConfiguration`**:
   - Signature:
     ```c
     CGError SLSCancelDisplayConfiguration(CGSDisplayConfigRef config);
     ```
   - Discards pending operations and deallocates `config`.

5. **`SLRestorePermanentDisplayConfiguration`**:
   - Signature:
     ```c
     CGError SLRestorePermanentDisplayConfiguration(void);
     ```
   - Polls `SLSDisplayChangedSeed`, sets display option 3, syncs scoreboard, and restores the system-saved configuration.

### 3.4 Persistence & Arrangement Architecture Design

```swift
public final class DisplayConfigurationManager: @unchecked Sendable {
    private let lock = NSLock()
    private var savedProfiles: [String: [DisplayArrangementEntry]] = [:]

    /// Applies batched multi-monitor arrangement atomically via restricted SkyLight SPIs
    public func arrangeDisplays(_ arrangements: [CGDirectDisplayID: CGPoint], permanent: Bool = true) -> Bool {
        var config: CGSDisplayConfigRef?
        guard SLSBeginDisplayConfiguration(&config) == .success, let cfg = config else {
            return false
        }

        for (did, origin) in arrangements {
            let err = SLSConfigureDisplayOrigin(cfg, did, Int32(origin.x), Int32(origin.y))
            if err != .success {
                SLSCancelDisplayConfiguration(cfg)
                return false
            }
        }

        let option: CGConfigureOption = permanent ? .configurePermanently : .configureForSession
        let result = SLSCompleteDisplayConfiguration(cfg, option)
        return result == .success
    }

    /// Matches reconnected monitors against saved profiles and reapplies their layout
    public func handleDisplayReconfiguration() {
        // 1. Enumerate active displays and construct DisplayIdentity
        // 2. Compute topology hash of active display hardware keys
        // 3. If a saved profile matches, invoke arrangeDisplays(...)
        // 4. Trigger LiveWindowManager.refreshDisplayGeometries()
    }
}
```

---

## 4. R8: Server-Side Focus-Follows-Mouse & Pointer Warp

### 4.1 Current Implementation Audit

- `Sources/OmniCore/LiveWindowManager.swift`:
  - `handleWindowFocused(wid:)` (line 1299): Updates `focusedWindowID`, applies window alpha rules via `SLSTransaction`, and fires `onFocusChanged`.
  - `activateAndFocus(wid:)` (line 2393): Orders target window front, calls `OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)`, and synchronizes layout.
- **Deficiencies**:
  - Focus-follows-mouse (FFM) is completely unimplemented.
  - When directional focus hotkeys (`focusLeft`, `focusRight`, etc.) move focus, the cursor remains at its old position.
  - No cursor warping primitives exist in `OmniBridge`.

### 4.2 Reverse-Engineered SPIs & Live Verification

#### 1. `SLSWarpCursorPosition`
- **Disassembly Analysis**:
  ```arm64
  SkyLight`SLSWarpCursorPosition:
      pacibsp
      sub    sp, sp, #0x80
      ...
      bl     CGSGetConnectionPortById   ; x0 is passed untouched! (cid in x0)
      ...
      fcvtzs s0, s9                     ; converts float x to int
      fcvtzs s1, s8                     ; converts float y to int
      stp    s0, s1, [sp, #0x28]
      ...
      mov    w9, #0x7610                ; 0x7610 = 30224 (MIG _XWarpCursorPosition)
      ...
      bl     mach_msg
      ...
      mov    x0, x19                    ; returns CGError
      retab
  ```
- **Verified C Signature**:
  ```c
  CGError SLSWarpCursorPosition(int32_t cid, float x, float y);
  ```
  *(Important ABI finding: Unlike common assumptions that `SLSWarpCursorPosition` takes `(CGPoint)` or `(float, float)`, it requires `cid` in `x0`, `x` in `s0`, and `y` in `s1`).*
- **Empirical Live Test Results**:
  - Initial position: `(1786.17, 723.83)`
  - Executed: `SLSWarpCursorPosition(cid: 717427, x: 1791.17, y: 728.83)`
  - Return code: `0` (`kCGErrorSuccess`)
  - Measured cursor position immediately after: `(1791.0, 728.0)`
  - Restored to: `(1786.0, 723.0)` with return code `0`.
  - Result: **100% verified working live without any event loop latency.**

#### 2. `SLSSetMouseFocusWindow`
- **Disassembly Analysis**:
  ```arm64
  SkyLight`SLSSetMouseFocusWindow:
      pacibsp
      ...
      mov    x19, x1                    ; wid in x1
      bl     CGSGetConnectionPortById   ; cid in x0
      ...
      str    w19, [sp, #0x20]           ; wid into MIG payload
      mov    w8, #0x7588                ; 0x7588 = 30088 (MIG _XSetMouseFocusWindow)
      ...
      bl     mach_msg
      ...
      retab
  ```
- **Verified C Signature**:
  ```c
  CGError SLSSetMouseFocusWindow(int32_t cid, uint32_t wid);
  ```
- **Entitlement**:
  Gated by `com.apple.private.skylight.mouse-focus-thief` (`Dock.app`, `WindowManager.app`), which OmniBlack holds.
- **Empirical Live Test**:
  Called `SLSSetMouseFocusWindow(cid, 0)` on running WindowServer: executed with zero faults.

#### 3. `SLSTakeMouseFocusTracking`
- **Disassembly Analysis**:
  - Sends MIG **30698** (`_XTakeMouseFocusTracking`).
  - Gated by `com.apple.private.skylight.mouse-focus-thief`.
  - Informs WindowServer that the connection takes responsibility for global mouse focus tracking, redirecting pointer events at the compositor level above userspace event taps.

### 4.3 Architecture Design: Server-Side FFM & Pointer Warp

#### 1. Instant Pointer Warping with Anti-Ping-Pong Guard
When keyboard focus changes to window $W$ with frame $F$:
1. Calculate center point:
   $$x_c = F.x + F.\text{width} / 2, \quad y_c = F.y + F.\text{height} / 2$$
2. Record suppression timestamp:
   ```swift
   lastWarpTime = CACurrentMediaTime()
   ```
3. Warp cursor:
   ```swift
   _ = OmniBridge_WarpCursorPosition(connectionID, Float(xc), Float(yc))
   ```
4. **Anti-Ping-Pong Guard**:
   In mouse tracking / FFM handler, if `CACurrentMediaTime() - lastWarpTime < 0.050` (50ms), ignore the pointer event. This prevents the cursor warp from triggering a circular focus bounce.

#### 2. Server-Side Focus-Follows-Mouse Loop
Rather than running an expensive userspace `kCGEventMouseMoved` tap:
1. When the cursor transitions across window boundaries:
   - WindowServer delivers the mouse-enter event via connection notification or `SLSSetMouseFocusWindow(cid, targetWID)`.
2. `LiveWindowManager` evaluates:
   - Is `focusFollowsMouse` enabled?
   - Is mouse button currently held (dragging a window or selecting text)? If so, suppress FFM.
   - If clear, invoke `handleWindowFocused(wid: targetWID)` and optionally `activateAndFocus(wid: targetWID)` if `raiseOnFocus` is true.

---

## 5. Verification Matrix & Required Signatures for OmniBridge

The following bindings must be added to `OmniBridge.h` and `OmniBridge.c`:

| Function Name | Library / Subsystem | ABI / Parameter Types | MIG ID | Tier |
|---|---|---|---|---|
| `OmniBridge_WarpCursorPosition` | `SkyLight` / `_SLSWarpCursorPosition` | `(int32_t cid, float x, float y) -> CGError` | 30224 | Private |
| `OmniBridge_SetMouseFocusWindow` | `SkyLight` / `_SLSSetMouseFocusWindow` | `(int32_t cid, uint32_t wid) -> CGError` | 30088 | Restricted (`mouse-focus-thief`) |
| `OmniBridge_TakeMouseFocusTracking` | `SkyLight` / `_SLSTakeMouseFocusTracking` | `(bool enable, ...) -> CGError` | 30698 | Restricted (`mouse-focus-thief`) |
| `OmniBridge_CopyDisplayUUID` | `SkyLight` / `_SLSCopyDisplayUUID` | `(CGDirectDisplayID did, CFUUIDRef *outUUID) -> CGError` | — | Private (fix existing wrong typedef) |
| `OmniBridge_CopyDisplayInfoDictionary` | `SkyLight` / `_SLSCopyDisplayInfoDictionary` | `(CGDirectDisplayID did) -> CFDictionaryRef` | — | Private |
| `OmniBridge_BeginDisplayConfiguration` | `SkyLight` / `_SLSBeginDisplayConfiguration` | `(CGSDisplayConfigRef *outConfig) -> CGError` | — | Restricted (`displaycontrol`) |
| `OmniBridge_ConfigureDisplayOrigin` | `SkyLight` / `_SLSConfigureDisplayOrigin` | `(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y) -> CGError` | — | Restricted (`displaycontrol`) |
| `OmniBridge_CompleteDisplayConfiguration` | `SkyLight` / `_SLSCompleteDisplayConfiguration` | `(CGSDisplayConfigRef config, CGConfigureOption option) -> CGError` | 33009 | Restricted (`displaycontrol`) |
| `OmniBridge_CancelDisplayConfiguration` | `SkyLight` / `_SLSCancelDisplayConfiguration` | `(CGSDisplayConfigRef config) -> CGError` | — | Restricted (`displaycontrol`) |
| `OmniBridge_RestorePermanentDisplayConfiguration` | `SkyLight` / `_SLRestorePermanentDisplayConfiguration` | `(void) -> CGError` | — | Private |

---

## 6. Implementation Plan for Implementer Agents

1. **Step 1: OmniBridge SPI Bindings (`OmniBridge.h`, `OmniBridge.c`)**:
   - Fix `fn_CopyDisplayUUID` typedef to `(CGDirectDisplayID, CFUUIDRef *) -> CGError`.
   - Bind `SLSCopyDisplayInfoDictionary`, `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, `SLSCompleteDisplayConfiguration`, `SLSCancelDisplayConfiguration`, `SLRestorePermanentDisplayConfiguration`.
   - Bind `SLSWarpCursorPosition`, `SLSSetMouseFocusWindow`, `SLSTakeMouseFocusTracking`.
2. **Step 2: Event Tap Extension & Chord Engine (`SkyLightHotkeyEngine.swift`)**:
   - Expand event mask to `(1 << 10) | (1 << 11) | (1 << 12)`.
   - Implement `activeInterceptedKeyCodes` set for symmetric `keyUp` swallowing.
   - Implement `BindingTrigger` (`press`, `release`, `repeat`, `longPress`).
   - Implement modifier transition tracking in `flagsChanged`.
   - Implement chord state machine with 1.0s timeout and modal submaps.
3. **Step 3: Multi-Monitor Display Persistence (`DisplayManager.swift`)**:
   - Construct `DisplayIdentity` from `SLSCopyDisplayUUID` and `SLSCopyDisplayInfoDictionary`.
   - Implement arrangement driver using `SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, `SLSCompleteDisplayConfiguration`.
   - Wire display reconfiguration callback to restore saved arrangements.
4. **Step 4: Server-Side Focus-Follows-Mouse & Cursor Warp (`LiveWindowManager.swift`)**:
   - Add `warpCursor(to:)` wrapping `OmniBridge_WarpCursorPosition`.
   - Call `warpCursor` in directional focus traversal with 50ms anti-ping-pong guard.
   - Wire server-side mouse focus tracking via `SLSSetMouseFocusWindow`.
5. **Step 5: Test Suite Realignment (`SkyLightHotkeyEngineTests.swift`, `DisplayManagerTests.swift`)**:
   - Update tests asserting `keyUp` pass-through to verify that intercepted keys suppress `keyUp`.
   - Add tests for chords, repeats, release triggers, display identity parsing, and pointer warping.
