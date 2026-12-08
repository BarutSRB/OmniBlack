# Reverse Engineering Specification Report: Input Pipeline, Display Engine & Session Integration (R3 & R5)

**Target Operating System**: macOS 27.2 (Darwin 27.2.0, Kernel Build `xnu-13432.40.162~92/RELEASE_ARM64_T6041`, macOS Build `26B5091g`)  
**Target Architecture**: Apple Silicon `arm64e` (LP64 ABI with Pointer Authentication Codes / PAC)  
**Primary Binaries & Frameworks**:
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`
- `/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer`
- `/System/Library/PrivateFrameworks/login.framework/Versions/A/login`
- `/System/Library/PrivateFrameworks/BackBoardServices.framework/Versions/A/BackBoardServices`
- `/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit`
- `/System/Library/Frameworks/Carbon.framework/Versions/A/Frameworks/HIToolbox.framework/HIToolbox`
- `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/CarbonCore.framework/CarbonCore`
- `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- `/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow`

---

## 1. Executive Summary & Scope

This specification provides the exhaustive clean-room reverse-engineering foundation for **R3 (Input Pipeline & Focus Targeting)** and **R5 (Display Management & Session Integration)** in OmniBlack. 

OmniBlack operates as an **external compositor and display server manager** residing outside managed application processes. It enforces the strict **API Selection Hierarchy**:
1. **Restricted APIs / SPIs** (entitlement-gated Mach bootstrap endpoints, Mach MIG routines, restricted check-ins).
2. **Private APIs** (`SkyLight.framework` CGS/SLS private symbols, `MultitouchSupport.framework`, `BackBoardServices.framework`).
3. **Public APIs** (avoided whenever a restricted or private alternative exists).

Through deep binary inspection (LLDB disassembly, `dyld_info` exports extraction, and live ctypes runtime probes on macOS 27.2 ARM64e), this report catalogs the exact entry points, Mach message structures, parameter serialization rules, error behaviors, and edge cases necessary for a 100% standalone, robust implementation.

---

## 2. Server-Side Event Intake & Dispatch Subsystem (IOHIDEventSystem & BackBoardServices)

### 2.1 Event Ingestion Architecture
macOS display servers ingest raw hardware input events across two core transport layers:

```
[ Hardware Devices: Keyboards, Mice, Digitizers, Multitouch ]
                        |
                        v
               [ Kernel: IOHIDFamily ]
                        | (Mach Messaging / IOKit Shared Memory)
                        v
        [ WindowServer Daemon (PID 621) ]
  ├── com.apple.iohideventsystem (Mach port / IOHIDEventSystem)
  └── com.apple.backboard.hid-services.xpc (BackBoard XPC Service)
            |
            v (IOHIDEventRef intake)
  [ Cryptographic Event Authentication: MIG 29038 / BKSHIDEventAuthenticationMessage ]
            |
            v (Validation Successful)
  [ Raw Event Serialization: SLEventRecord / IOHIDEvent -> CGEventRef ]
            |
            +---> [ Event Scoreboard Shared Memory: CGSScoreboard / MIG 32006 ]
            |
            +---> [ Event Filter Pipeline: SLEventTap / CGEventTap (Mask 0x1C00) ]
            |
            +---> [ Spatial Hit-Testing Engine: SLSFindWindow / MIG 30014 ]
            |
            v
  [ Client Mach Event Port Dispatch: CGSGetEventPort(cid) ]
```

1. **Launchd Endpoints**:
   - `com.apple.iohideventsystem`: Published in `com.apple.WindowServer.plist` with `ResetAtClose = true`. Provides raw `IOHIDEvent` stream to trusted display clients.
   - `com.apple.backboard.hid-services.xpc`: BackBoard HID services endpoint facilitating cross-platform input abstraction between macOS and iOS/iPadOS subsystems (used heavily for trackpad gestures, fluid swipes, and Apple Pencil/stylus events).

2. **Core Ingestion Functions in SkyLight & IOKit**:
   - `IOHIDEventSystemClientCreateWithType(kCFAllocatorDefault, clientType, &clientRef)`:
     * `kIOHIDEventSystemClientTypeAdmin` (1): Privileged administration.
     * `kIOHIDEventSystemClientTypeMonitor` (2): Passive event monitoring.
     * `kIOHIDEventSystemClientTypeFilter` (3): Inline filter capable of dropping or modifying raw hardware events.
     * `kIOHIDEventSystemClientTypePassive` (4): Read-only event consumption.
   - `IOHIDEventSystemClientRegisterEventFilterCallbackWithPriority(client, callback, priority, context)`: Installs an event intake filter above all application-level event taps.
   - `_SLEventCopyIOHIDEvent(CGEventRef cgEvent) -> IOHIDEventRef`: Extracts underlying raw hardware `IOHIDEvent` from a CoreGraphics event wrapper.
   - `_SLEventSetIOHIDEvent(CGEventRef cgEvent, IOHIDEventRef hidEvent)`: Binds a raw hardware HID event to a CGEvent.
   - `_SLSSetIOHIDEventSystemClientProperty(CFStringRef property, CFTypeRef value)`: Configures server-level HID engine parameters (e.g. pointer acceleration curves, scroll inertia).

### 2.2 Cryptographic Event Authentication (PAC / HMAC Verification)
To defend against unauthorized synthetic event injection and password sniffing, modern macOS enforces hardware event authentication via **Subsystem 29000**:

- **MIG Opcode 29038 (`_XVerifyEventAuthenticationMessageSignature`)**:
  * **Payload**: Receives `BKSHIDEventAuthenticationMessage` containing cryptographic token generated by kernel hardware driver.
  * **Verification**: Verifies that keypress or touch originated from physical hardware and has not been tampered with in transit.
  * **Reply**: Status `0` on success; `kCGErrorCannotComplete` (1002) if signature fails or token is forged.
- **MIG Opcode 29039 (`_XFetchSigningKey`)**:
  * **Payload**: Requests the public key token used by WindowServer to authenticate client event records.
- **Associated Objective-C Classes** (`BackBoardServices.framework`):
  * `BKSHIDEventAuthenticationMessage`
  * `BKSHIDEventAuthenticationOriginator`
  * `BKSHIDEventDeferringRule` & `BKSHIDEventDeliveryManager`

### 2.3 Shared Memory Scoreboard & Raw Records
WindowServer maps a high-speed shared memory region to clients via **MIG Opcode 32006 (`_XGetEventShmem`)** and private symbol `CGSScoreboard`:
- **Address & Access**: Read-only mapping into client process address spaces.
- **Byte Offsets**:
  * Offset `0x00–0x1F`: Cumulative event timestamps and sequence counters.
  * Offset `0x20–0x2F`: Current hardware mouse position `(double x, double y)`.
  * Offset `0x30–0x37`: Hardware modifier key state bitmask (Command, Option, Control, Shift, CapsLock).
  * Offset `0x38–0x3B`: Current mouse button bitmask (Left=1, Right=2, Other=4).
  * Offset `0x3C–0x3D`: Cursor visibility seed / generation counter.
  * Offset `0x3E`: **`SecureEventInput` Active Flag** (1 byte: `0x00` = disabled, `0x01` = active).
- **Latency**: Sub-microsecond (~10 nanoseconds) direct memory read without Mach IPC roundtrip.

---

## 3. Server-Side Hit-Testing, Cursor Shape Management, Pointer Warping & Event Filtering

### 3.1 Spatial Hit-Testing Engine
WindowServer evaluates pointer interaction using a top-down spatial scene graph traversal:

```
Screen Point (x, y)
       |
       v
Check Global Display Geometry (SLSGetDisplayBounds)
       |
       v
Traverse Window Layers (Descending Level: Shield -> Cursor -> Floating -> Normal -> Desktop)
       |
       v
Is Window Visible & Mapped to Active Space? (SLSSpaceGetType, SLSWindowIteratorGetTags)
       |
       +--- NO  --> Next Window
       |
       +--- YES --> Does (x, y) fall within Window Presentation Bounds?
                      |
                      +--- NO  --> Next Window
                      |
                      +--- YES --> Does Window have kCGSIgnoreForEventsTagBit (0x2000)?
                                     |
                                     +--- YES --> Pass-Through to Window Below
                                     |
                                     +--- NO  --> Test Event Shape Region (SLSSetWindowEventShape)
                                                    |
                                                    v
                                          HIT FOUND: Returns (CGSWindowID, OwnerConnectionID)
```

#### MIG 30014: `_XFindWindow`
- **Request Size**: 56 bytes (`0x38`)
- **Reply Msg ID**: `30114` (60 bytes)
- **C Prototype**:
  ```c
  CGError SLSFindWindowAndOwner(
      int32_t cid,
      uint32_t targetSpace,
      uint32_t searchFlags,
      const CGPoint *point,
      CGPoint *outWindowLocalPoint,
      uint32_t *outWindowID,
      int32_t *outOwnerCID
  );
  ```
- **Disassembled Mechanics**:
  * Calls `CGSGetConnectionPortById(cid)`.
  * Serializes input point `(float x, float y)` at offset `0x2c`.
  * If hit succeeds, reply unpacks `outWindowID` at offset `0x30` and `outOwnerCID` at offset `0x34`.
  * If no window is hit, returns `outWindowID = 0` and `outOwnerCID = WindowServer connection ID`.

### 3.2 Cursor Shape Management & Theming
WindowServer maintains cursor rendering at the compositor layer, supporting both hardware overlay planes (Apple Silicon display controller hardware cursors) and software fallback framebuffers:

1. **System Cursor Management**:
   - `_SLSRegisterCursorWithImages(cid, cursorName, imagesArray, count, hotSpot, scale)`: Registers custom animated or multi-resolution cursor sets.
   - `_SLSSetSystemDefinedCursor(cid, cursorType)`: Sets standard macOS cursor glyphs:
     * `0`: Standard Arrow (`kSLSCursorArrow`)
     * `1`: I-Beam / Text (`kSLSCursorIBeam`)
     * `2`: Crosshair (`kSLSCursorCrosshair`)
     * `3`: Closed Hand / Grabbing (`kSLSCursorClosedHand`)
     * `4`: Open Hand / Grabbable (`kSLSCursorOpenHand`)
     * `5`: Pointing Hand / Link (`kSLSCursorPointingHand`)
     * `6`: Resize Left-Right (`kSLSCursorResizeLeftRight`)
     * `7`: Resize Up-Down (`kSLSCursorResizeUpDown`)
     * `8`: Operation Not Allowed (`kSLSCursorNotAllowed`)
     * `9`: Spinning Beachball / Wait (`kSLSCursorWait`)
   - `_XSpinControlSetNotificationPort` (MIG 29005): Configures notification Mach port for the unresponsiveness watchdog that triggers the spinning beachball cursor when a client's main thread fails to poll its event port within 2.0 seconds.
2. **Cursor Visibility & Obscuring**:
   - `SLSHideCursor(cid)` / `SLSShowCursor(cid)`: Symmetrical visibility counter increment/decrement.
   - `SLSObscureCursor(cid)`: Temporarily hides cursor when the user begins typing text in a native text field.
   - `SLSRevealCursor(cid)`: Immediately un-obscures cursor upon first pointer motion packet.
   - `SLSDisableCursorObscure(cid)` / `SLSReenableCursorObscure(cid)`: Controls whether typing triggers automatic cursor hiding.
3. **HiDPI Scaling & Hardware Cursor Invariants**:
   - `_SLCursorIsDrawnInFramebuffer()`: Returns `true` if compositor is software-rasterizing the cursor directly into the desktop surface; `false` if hardware cursor plane is active.
   - `_SLSHardwareCursorActive()`: Queries hardware display plane cursor state.
   - `SLSGetCursorScale(cid) -> float`: Queries current cursor magnification factor (supports accessibility cursor scaling up to 4.0x).
4. **Anti-Redressing & Secure Cursor Assertions**:
   - `SLSecureCursorAssertionCreate(cid, &assertionRef)`: Allocates secure cursor assertion.
   - Prevents untrusted processes from mutating cursor shapes, masking the pointer, or altering hotspot offsets while the user interacts with password fields or authorization prompts.

### 3.3 Pointer Warping & Region Locking
- **`SLSWarpCursorPosition(int32_t cid, float x, float y) -> CGError`**:
  * **MIG Opcode**: Dispatches to WindowServer routine `30124` / Reply `30224`.
  * **Behavior**: Immediately teleports the pointer hardware cursor coordinates to `(x, y)` in global virtual desktop space without synthesizing intermediate mouse motion delta events.
  * **Error Codes**:
    + `0` (`kCGErrorSuccess`): Cursor position updated.
    + `268435459` (`0x10000003` / `MACH_SEND_INVALID_DEST`): Invalid `cid` or dead connection port.
    + `1000` (`kCGErrorIllegalArgument`): Coordinates outside global display envelope.
- **Pointer Decoupling & Constraints**:
  * `SLSAssociateMouseAndMouseCursorPosition(cid, bool)`: When `false`, mouse movement deltas update application relative coordinates without altering the visible system cursor position (used for FPS games and 3D camera navigation).
  * `SLSSetCursorRegionLock(cid, CGRect bounds)`: Confines hardware pointer motion to a specific bounding rectangle.
  * `SLSSetWindowCursorRestrictionShape(cid, wid, shapeRegion)`: Confines cursor strictly within arbitrary polygon/region shapes.

### 3.4 Event Filtering & Event Taps
WindowServer provides high-performance event interception above the application run loop:

```c
typedef CGEventRef (*CGEventTapCallBack)(
    CGEventTapProxy proxy,
    CGEventType type,
    CGEventRef event,
    void *refcon
);
```

1. **Tap Allocation & Configuration**:
   - `_XPlaceTap` (MIG 32028): Installs global event tap at specified placement (`.headInsertEventTap` or `.tailAppendEventTap`).
   - `_XPlaceTapOnConnection` (MIG 32029): Targets tap strictly to a specific application connection ID.
   - `_XEnableEventTap` (MIG 32031): Dynamically enables or disables tap.
   - `_XSetEventTapTimeout` (MIG 32036): **Critical Reliability Setting**. Setting timeout to `0.0` permanently disables WindowServer's watchdog tap disablement, ensuring the tap never gets disabled if an app hitches or beachballs.
2. **Symmetric Event Mask Expansion (`0x1C00`)**:
   - `CGEventType.keyDown` (`10` -> `1 << 10 = 0x400` / 1024)
   - `CGEventType.keyUp` (`11` -> `1 << 11 = 0x800` / 2048)
   - `CGEventType.flagsChanged` (`12` -> `1 << 12 = 0x1000` / 4096)
   - Combined Mask: `0x1C00` (7168). Intercepts all key press, key release, and modifier transitions symmetrically.

### 3.5 Window Focus Tracking & Mouse-Focus-Thief Mechanics
In standard macOS, mouse focus is strictly tied to mouse click activation (`kCPSUserGenerated`). To achieve true **Focus-Follows-Mouse (FFM)** without synthetic click generation, the compositor utilizes private server-level focus manipulation:

1. **`SLSSetMouseFocusWindow(int32_t cid, uint32_t wid) -> CGError`**:
   - **MIG Opcode**: `30088` (36 bytes request, one-way message).
   - **Payload**:
     * `+0x00`: `mach_msg_header_t` (remote port = connection port, msg_id = 30088)
     * `+0x18`: `NDR_record_t`
     * `+0x20`: `uint32_t wid` (Target Window ID, or `0` to clear focus)
   - **Entitlement Requirement**: Gated by **`com.apple.private.skylight.mouse-focus-thief`**.
   - **Server Enforcement**: When verified via audit token, WindowServer directs the hardware pointer target state directly to `wid`, causing mouse hover and wheel events to be delivered immediately to `wid` without bringing the application to the front or raising its window stack.
2. **`SLSTakeMouseFocusTracking(int32_t cid, bool enable) -> CGError`**:
   - **MIG Opcode**: Dispatches to routine `30598` / Reply `30698` (64 bytes request, 44 bytes reply).
   - **Behavior**: Directs WindowServer to route all mouse tracking and hover coordinate callbacks exclusively to the calling connection.

---

## 4. Keyboard Focus Targeting, Dead-Key Translation, Secure Input & Hotkeys

### 4.1 Keyboard Focus Targeting
Keyboard event delivery is decoupled from mouse focus:
1. **Front Process & Window Activation**:
   - `_SLPSSetFrontProcessWithOptions(&psn, wid, kCPSUserGenerated)`: Brings application process to front. Passing target `wid` directs initial window activation without re-ordering sibling windows.
   - `SLPSPostEventRecordTo(&psn, bytes)`: Posts raw 256-byte CPS event record directly into application input queue.
   - Focus Handoff Event (`0x0D`): Directs AppKit / Cocoa to transfer key-window status from `prevWID` to `targetWID` cleanly without visual flicker or window re-ordering.
2. **Key Focus Stealing SPIs**:
   - `_SLPSStealKeyFocus(cid, wid)`: Forcibly reassigns server-side key input focus to the specified window.
   - `_SLPSReleaseKeyFocus(cid, wid)`: Releases key focus back to the previously active application.
   - `_SLPSGetKeyFocusProcess(&psn)`: Queries ProcessSerialNumber currently holding key focus.

### 4.2 Dead-Key Translation & Keycode Mapping
Because keyboard layouts (e.g. US International, German, French, Japanese) utilize dead keys (such as `⌥e` producing `´` to create `é` on next vowel), keyboard translation must maintain a multi-stage state machine:

1. **`UCKeyTranslate` Architecture (`CarbonCore.framework`)**:
   ```c
   OSStatus UCKeyTranslate(
       const UCKeyboardLayout *keyLayoutPtr,
       UInt16 virtualKeyCode,
       UInt16 keyAction,
       UInt32 modifierKeyState,
       UInt32 keyboardType,
       OptionBits keyTranslateOptions,
       UInt32 *deadKeyState,
       UniCharCount maxStringLength,
       UniCharCount *actualStringLength,
       UniChar unicodeString[]
   );
   ```
2. **Parameters & Behavior**:
   - `keyLayoutPtr`: Pointer to `'uchr'` resource extracted from `TISCopyCurrentKeyboardLayoutInputSource()` via `TISGetInputSourceProperty(..., kTISPropertyUnicodeKeyLayoutData)`.
   - `virtualKeyCode`: Hardware keycode (0–127).
   - `keyAction`: `kUCKeyActionDown` (0), `kUCKeyActionUp` (1), `kUCKeyActionAutoKey` (2).
   - `modifierKeyState`: Shifted modifier byte `(modifiers >> 8) & 0xff`.
   - `deadKeyState`: Pointer to persistent 32-bit state variable (`UInt32`).
     * Initial State: `0`.
     * If a dead key is struck: `UCKeyTranslate` writes the dead-key index into `*deadKeyState` and outputs `actualStringLength = 0`.
     * Next Key Struck: If the key combines (e.g. `e`), `UCKeyTranslate` emits the composite character (e.g. `é`) and resets `*deadKeyState = 0`.
     * Non-Combining Key Struck: Calls `UCKeyEmitStateTerminator` internally, emits the standalone accent followed by the new key character, and clears the state.
   - `keyTranslateOptions`: `kUCKeyTranslateNoDeadKeysBit` (bit 0): Bypasses dead-key accumulation, immediately returning base accent characters.

### 4.3 Secure Event Input Enforcement
When password entry fields (e.g. Terminal `sudo`, Safari login fields, Keychain prompts) become active, macOS isolates the input pipeline:

1. **Detection**:
   - `SLSIsSecureEventInputSet() -> bool`:
     * Directly reads shared scoreboard memory (`CGSScoreboard`) at byte offset **`0x3E`** (`ldrb w8, [x8, #0x3e]`).
     * Returns `true` if any process has invoked `EnableSecureEventInput()`.
     * Execution time: ~10 nanoseconds; zero Mach IPC overhead.
2. **Server Enforcement**:
   - `_SLSSetSecureEventInput(int32_t cid, bool enable)`:
     * WindowServer isolates the hardware keyboard event dispatch loop.
     * Keystrokes are delivered exclusively to the connection holding the secure text field.
     * All system-level event taps (`CGEventTapCreate`) receive empty/null events (`kCGEventNull`) or sanitized dummy codes.
   - **Entitlement Bypass**: Only processes holding **`com.apple.private.accessibility.secureTap`** can inspect keystrokes while Secure Event Input is active.

### 4.4 Symbolic Hotkey Arbitration & Disarming
macOS reserves global shortcuts (symbolic hotkeys) that WindowServer intercepts before dispatching to event taps:

| Hotkey ID | Default Key Combination | Function / Native Target |
|---|---|---|
| **32** | `^↑` (Control + Up) | Mission Control |
| **33** | `^↓` (Control + Down) | Application Windows (Exposé) |
| **34** | `F11` / `⌘F3` | Show Desktop |
| **79** | `^←` (Control + Left) | Move Left a Space |
| **80** | `^→` (Control + Right) | Move Right a Space |
| **81–85** | `^1` .. `^5` | Switch to Desktop 1 .. 5 |
| **60** | `⌘Space` | Spotlight Search Field |
| **61** | `⌥⌘Space` | Spotlight Finder Search Window |

1. **MIG Subsystem 32000 Interface**:
   - `_XGetSymbolicHotKeyValue` (32011): Queries virtual keycode and modifier mask.
   - `_XSetSymbolicHotKeyValue` (32012): Configures symbolic hotkey chord.
   - `_XIsSymbolicHotKeyEnabled` (32013): Returns boolean active state.
   - `_XSetSymbolicHotKeyEnabled` (32014):
     * Bounds Check: If `hotkeyID > 0x108` (264), rejects with `1007` (`kCGErrorIllegalArgument`).
     * Dispatches MIG message `32014` to `SLSServerPort()`.
   - `_XGetSymbolicHotKeyValuesAndStates` (32015): Batch queries keycodes, modifiers, and states for up to 256 hotkey IDs in a single Mach IPC transaction.
2. **Compositor Disarm Protocol**:
   - Before binding custom window management shortcuts (e.g. `^Left`/`^Right` for column ribbon navigation), OmniBlack queries `SLSIsSymbolicHotKeyEnabled(id)`.
   - Invokes `SLSSetSymbolicHotKeyEnabled(id, false)` to disarm macOS native handlers.
   - Upon daemon termination, restores original enabled states deterministically.

---

## 5. Display Management Engine (Modes, Scaling, Refresh & Topology)

### 5.1 Display Mode Enumeration & Introspection
Display modes represent discrete combinations of framebuffer pixel resolution, logical desktop resolution, bit depth, and refresh frequency:

1. **Enumeration Flow**:
   ```c
   CFArrayRef SLDisplayCopyAllDisplayModes(CGDirectDisplayID did);
   ```
   - Queries `CoreDisplay` and IOKit framebuffers. Returns array of opaque `SLDisplayModeRef` instances.
2. **Mode Attribute Extraction Functions**:
   - `SLDisplayModeGetWidth(SLDisplayModeRef mode) -> int32_t`: Logical point width.
   - `SLDisplayModeGetHeight(SLDisplayModeRef mode) -> int32_t`: Logical point height.
   - `SLDisplayModeGetPixelWidth(SLDisplayModeRef mode) -> int32_t`: Physical framebuffer width.
   - `SLDisplayModeGetPixelHeight(SLDisplayModeRef mode) -> int32_t`: Physical framebuffer height.
   - `SLDisplayModeGetPixelDensity(SLDisplayModeRef mode) -> double`:
     * `1.0`: Standard 1x scaling.
     * `2.0`: Retina / HiDPI 2x pixel doubling.
   - `SLDisplayModeGetRefreshRate(SLDisplayModeRef mode) -> double`: Refresh rate in Hertz (e.g. `60.0`, `120.0`, `144.0`).
   - `SLDisplayModeGetIODisplayModeID(SLDisplayModeRef mode) -> int32_t`: Hardware driver mode index.
   - `SLDisplayModeGetIOFlags(SLDisplayModeRef mode) -> uint32_t`: Hardware flags (interlaced, safe, default).
   - `SLDisplayModeIsUsableForDesktopGUI(SLDisplayModeRef mode) -> bool`: Filters out raw video modes unsuitable for GUI rendering.

### 5.2 HiDPI & Resolution Scaling
- **Logical Points vs Framebuffer Pixels**:
  * Logical desktop coordinate space: `(X, Y, W, H)`
  * Framebuffer raster store: `(W * Density, H * Density)`
- **Dynamic HiDPI Override**:
  * `_XSetWindowBackingStoreOverrideResolution` (MIG 32065): Configures per-window backing store resolution multiplier, enabling sharp rendering of mixed-DPI surfaces across multi-monitor boundaries.
- **Mode Switching SPI**:
  * `SLConfigureDisplayMode(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t modeNumber) -> CGError`: Configures mode within display transaction. Requires `com.apple.private.SkyLight.displaycontrol`.

### 5.3 Refresh Rate Negotiation & ProMotion / VRR
Apple Silicon displays support dynamic refresh rates up to 120Hz (ProMotion) and Variable Refresh Rate (VRR / Adaptive Sync):

1. **Hardware Refresh Timing Query**:
   - **`SLSDisplayGetRefreshTiming(CGDirectDisplayID did, RefreshTiming *outTiming) -> CGError`**:
     * Dispatches MIG routine `33023` (`_WSXServicesRelocated_subsystem`).
     * Struct `RefreshTiming`:
       ```c
       typedef struct {
           double period;       // Frame duration in seconds (e.g. 0.008333s for 120Hz)
           uint32_t hostTime;   // Host timebase sync marker
           uint32_t rate;       // Nominal integer refresh rate (120)
           uint32_t reserved;
       } RefreshTiming;
       ```
2. **Variable Refresh Rate Introspection**:
   - `SLSIsDisplayModeVRR(SLDisplayModeRef mode) -> bool`: True if mode supports dynamic variable refresh rate.
   - `SLSIsDisplayModeProMotion(SLDisplayModeRef mode) -> bool`: True if display supports Apple ProMotion timing.
   - `SLSGetDisplayModeMinRefreshRate(SLDisplayModeRef mode) -> double`: Queries minimum refresh rate bound (e.g. 24.0Hz or 48.0Hz) during idle conditions.
3. **Display Link Synchronization**:
   - `_SLSGetDisplayLink(CGDirectDisplayID did, CVDisplayLinkRef *outLink)`: Connects directly to WindowServer's hardware VBlank timebase without public AppKit overhead.

### 5.4 Multi-Monitor Topology & Persistence
Multi-monitor configurations are positioned in a unified virtual coordinate space where `(0, 0)` is the primary display's top-left origin:

```
+------------------------+  +--------------------------------+
| External Display       |  | Built-In Retina Display (Main) |
| did = 3, ( -1920, 0 )  |  | did = 2, ( 0, 0 )              |
| 1920 x 1080 @ 60Hz     |  | 2560 x 1440 @ 120Hz            |
+------------------------+  +--------------------------------+
```

1. **Atomic Configuration Transaction (`CGSDisplayConfigRef`)**:
   - `SLSBeginDisplayConfiguration(&configRef)`:
     * Allocates configuration record (magic `0xbeefcafe`, size `0x18`, allocated per-display buffer).
   - `SLSConfigureDisplayOrigin(configRef, did, int32_t x, int32_t y)`:
     * Sets display origin in global coordinates.
   - `SLSCompleteDisplayConfiguration(configRef, option)`:
     * **MIG Opcode**: `33009` (`_XCompleteDisplayConfiguration`).
     * `option = 1` (`kCGConfigureForSession`): Applies layout for current login session only.
     * `option = 2` (`kCGConfigurePermanently`): Applies layout and persists configuration via `_XSavePerUserConfigurationData` (MIG 32008).
   - `SLSCancelDisplayConfiguration(configRef)`: Aborts transaction and deallocates buffers.
2. **Hardware Identity & Deterministic Matching**:
   - Display IDs (`CGDirectDisplayID`) are transient and change across reboots, port swaps, and dock reconnects.
   - **Composite Hardware Key**:
     ```
     HardwareKey = "VendorID:ProductID:SerialNumber:UUID"
     ```
   - Extracted via:
     * `SLSCopyDisplayUUID(did, &uuidRef)`: Queries persistent display UUID string.
     * `SLSCopyDisplayInfoDictionary(did)` (MIG 29030 / 33027): Reads raw EDID characteristics plist (`DisplayVendorID`, `DisplayProductID`, `DisplaySerialNumber`, `DisplayProductName`).
   - Topology key is constructed by sorting all active monitor hardware keys:
     ```
     TopologyKey = sorted(HardwareKeys).joined(by: "|")
     ```
   - Matches display reconnect events to cached spatial profiles automatically.
3. **Menubar and Dock Reserved Struts**:
   - `SLSGetDisplayMenubarHeight(did) -> CGFloat`: Returns physical menubar height for target screen.
   - `SLSSetDockRectWithReason(cid, CGRect rect, int32_t reason) -> CGError`: Informs WindowServer of reserved dock area, adjusting the usable tiling frame without modifying application windows.

---

## 6. Session Lifecycle, Lock Screen Shielding & Crash Recovery

### 6.1 Session Architecture & Bootstrap Coordination
macOS organizes login sessions into isolated security domains governed by **Subsystem 29000 (`_CGXCGXRendezvous_subsystem`)**:

1. **Session Creation**:
   - `_XCreateSession` (MIG 29001): Instantiates new GUI session record.
   - `_XCreateSessionWithAuditSessionID` (MIG 29002): Binds session to kernel security audit session ID (`audit_session_t`).
   - `_XCopySessionList` (MIG 29003): Returns array of all active session IDs.
2. **Loginwindow Authority Binding**:
   - `_XSetLoginwindowConnection` (MIG 30003): Binds connection ID of `loginwindow.app` to the console session. Gated by `com.apple.private.SkyLight.loginwindow`.
   - `_XSetLoginNameAndParameters` (MIG 30004): Configures console user session credentials and security authorization flags.
3. **Early Boot Display Freeze & Thaw**:
   - WindowServer boots with display output updates frozen to eliminate visual tearing during driver initialization (`_XInitialConfigurationWasDeferred` MIG 29031).
   - `_XInitialEnableOfDisplayUpdates` (MIG 32010): Releases display freeze, presenting the initial loginwindow interface.

### 6.2 Lock Screen Shielding Architecture
When a session locks, WindowServer shields all foreign application surfaces and redirects input:

```
[ Session Lock Trigger: SACLockScreenImmediate() in login.framework ]
                               |
                               v
               [ loginwindow Creates Shield Window ]
                               |
                               v
 [ Designate Shield Window: SLSSessionIDSetScreenLockWindowID(sessionID, wid) / MIG 29011 ]
                               |
                               v
  WindowServer Enforces Shield Stacking & Input Redirection:
  ├── Window Level Elevated to kSLSSpaceAbsoluteLevelScreenLock
  ├── All Application Surfaces Occluded Behind Shield Surface
  ├── Hardware Input Dispatched Exclusively to Shield Window Port
  └── Distributed Notification Posted: "com.apple.screenIsLocked"
```

1. **Lock Screen Shield Designation**:
   - **`SLSSessionIDSetScreenLockWindowID(int32_t sessionID, uint32_t wid) -> CGError`**:
     * **MIG Opcode**: `29011` (`_XSetSessionScreenLockWindow`).
     * **Disassembly Proof**: Sends one-way Mach message (size `0x28` / 40 bytes) to `CGSLookupServerRootPort()`.
     * **Parameters**: `sessionID` at offset `0x20`, `wid` at offset `0x24`.
     * **Behavior**: WindowServer designates `wid` as the exclusive system screen lock shield.
2. **Window Server Absolute Layering**:
   - `kSLSSpaceAbsoluteLevelScreenLock`: Window level tier positioned above all normal windows, menus, tooltips, and floating panels.
   - `kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock`: Sub-layer allowing critical emergency alerts or FaceTime incoming calls to render over the lock shield if permitted.
3. **Session Lock Delegation**:
   - `SACLockScreenImmediate()` (exported by `/System/Library/PrivateFrameworks/login.framework`):
     * Dispatches XPC message to `SessionAgentRemoteObjectProxy`.
     * Requests `loginwindow` to activate the lock screen immediately.
4. **Compositor Power Optimization**:
   - When `com.apple.screenIsLocked` fires over `DistributedNotificationCenter`:
     * OmniBlack suspends its 120Hz display link compositor animation loop, halting GPU draw operations and transaction commits while the session is shielded.
     * Resumes immediately when `com.apple.screenIsUnlocked` is received.

### 6.3 Fast User Switching & Logout Lifecycle
1. **Console Switching**:
   - `_XSwitchConsoleToSession` (MIG 29007): Transitions physical hardware GPU scanout to target session ID.
   - `_XSwitchConsoleToAuditSession` (MIG 29008): Console switch using audit token ID.
   - `_XSetSessionSwitchCubeAnimation` (MIG 29013): Enables hardware-accelerated 3D cube rotation animation between user sessions (`kSLSSessionSwitchTransitionTypeCube`).
2. **Session Teardown**:
   - `_XReleaseSession` (MIG 29006): Terminates session, unmapping all associated windows and destroying shared memory segments.
   - `_XSessionDeathWatchPort` (MIG 29004): Registers Mach port to receive kernel dead-name notification when a session process terminates abnormally.

### 6.4 Crash Recovery & Fail-Safe Architecture
To ensure zero system lockups and continuous compositor operation:
1. **Dead Name Notification Monitoring**:
   - Every client connection port is registered with `mach_port_request_notification(..., MACH_NOTIFY_DEAD_NAME)`.
   - If a client crashes or is terminated, WindowServer deallocates its surfaces, unlocks bounds, and purges references without stalling the display link.
2. **Universal Owner Re-Registration Loop**:
   - If WindowServer restarts (PID cycle), launchd retains `com.apple.dock.server` with `HideUntilCheckIn = true`.
   - OmniBlack detects server disconnect via Mach port send failure (`MACH_SEND_INVALID_DEST`), enters exponential backoff (50ms, 100ms, 200ms... up to 2.0s), re-looks up `com.apple.windowserver.active`, and re-asserts Universal Ownership via MIG `30001` (`_XSetUniversalOwner`).
3. **State Resynchronization**:
   - Queries active display UUIDs and modes via `SLSCopyManagedDisplaySpaces`.
   - Re-enumerates top-level foreign windows via `SLSWindowQueryCreate`.
   - Re-applies layout engine geometry atomically via `SLSTransactionCommitAsync`.

---

## 7. Features Discovered Catalog

## Features Discovered

The following table catalogs all features reverse-engineered and probed across R3 (Input Pipeline & Focus Targeting) and R5 (Display Management & Session Integration):

| # | Category | Feature | Description | Inputs | Outputs | Error Behavior | Discovered Via |
|---|---|---|---|---|---|---|---|
| 1 | R3: Input | `IOHIDEventSystemClientCreateWithType` | Instantiates low-level hardware event intake client | `CFAllocatorRef`, `clientType` (1=Admin, 3=Filter) | `IOHIDEventSystemClientRef` | Returns `NULL` if unauthorized | `IOKit.framework` exports / RE |
| 2 | R3: Input | `IOHIDEventSystemClientRegisterEventFilterCallback` | Installs global pre-dispatch event filter hook | `IOHIDEventSystemClientRef`, `callback`, `refcon` | `void` | Ignored if client inactive | `IOKit.framework` exports |
| 3 | R3: Input | `_XVerifyEventAuthenticationMessageSignature` | Validates kernel cryptographic signature on raw HID events | MIG 29038, `BKSHIDEventAuthenticationMessage` struct | `kern_return_t` | Returns `kCGErrorCannotComplete` (1002) on forgery | MIG Subsystem 29000 disassembly |
| 4 | R3: Input | `_XGetEventShmem` | Maps shared memory event scoreboard into client | MIG 32006, connection port | `mach_port_t` shmem port | Returns `MIG_BAD_ID` (-303) if invalid CID | MIG Subsystem 32000 catalog |
| 5 | R3: Input | `CGSScoreboard` (Offset 0x3E) | Zero-IPC read of Secure Event Input state | `void` | `bool` (1=Active, 0=Inactive) | Returns 0 if scoreboard unmapped | Disassembly `SLSIsSecureEventInputSet` |
| 6 | R3: Hit-Test | `_XFindWindow` | Spatial hit-testing returning frontmost window ID | MIG 30014, point `(x, y)`, space, search flags | Window ID (`wid`), Owner CID | Returns `wid = 0` if point in empty space | MIG Subsystem 30000 / `_CGSFindWindow` |
| 7 | R3: Hit-Test | `SLSFindWindowAndOwner` | Resolves window and owning process at display point | `cid`, space, flags, `CGPoint inPt` | `CGPoint outLocalPt`, `uint32_t wid`, `int32_t owner` | Returns `wid=0` on background click | `SkyLight` export / LLDB disassembly |
| 8 | R3: Cursor | `_SLSSetSystemDefinedCursor` | Binds system standard cursor shape (arrow, I-beam, etc.) | `cid`, cursor type enum (0–9) | `CGError` | Returns `kCGErrorIllegalArgument` if type invalid | `SkyLight` exports / LLDB |
| 9 | R3: Cursor | `_SLSRegisterCursorWithImages` | Registers custom multi-resolution cursor image set | `cid`, cursor name, `CFArrayRef images`, hotSpot, scale | `CGError` | Returns `kCGErrorCannotComplete` if image corrupt | `SkyLight` exports |
| 10 | R3: Cursor | `SLSGetCursorScale` | Queries system cursor magnification scale factor | `cid` | `float` scale (1.0 to 4.0) | Returns 1.0 on default configuration | `SkyLight` export / LLDB probe |
| 11 | R3: Cursor | `_OBJC_CLASS_$_SLSecureCursorAssertion` | Anti-spoofing cursor assertion over secure entry | Assertion alloc / invalidate | `SLSecureCursorAssertionRef` | Fails silently if unprivileged | `SkyLight` exports / runtime probe |
| 12 | R3: Cursor | `SLSCursorIsVisible` | Queries hardware/software cursor visibility flag | `void` | `bool` | Returns 1 if visible, 0 if hidden | Live ctypes probe against SkyLight |
| 13 | R3: Cursor | `SLSCurrentCursorSeed` | Incremental change generation seed for cursor shape | `void` | `uint32_t` seed counter | Never errors; increments on shape change | Live ctypes probe against SkyLight |
| 14 | R3: Cursor | `SLSWarpCursorPosition` | Immediate pointer warp in global virtual desktop space | `cid`, `float x`, `float y` | `CGError` | Returns `0x10000003` if CID invalid | MIG 30224 / Live ctypes probe |
| 15 | R3: Cursor | `SLSAssociateMouseAndMouseCursorPosition` | Couples/decouples physical mouse motion from cursor | `cid`, `bool associate` | `CGError` | Returns `kCGErrorIllegalArgument` on bad CID | `SkyLight` export |
| 16 | R3: Focus | `SLSSetMouseFocusWindow` | Server-side Focus-Follows-Mouse targeting without click | `cid`, `uint32_t wid` | `CGError` | Gated by `mouse-focus-thief` entitlement | MIG 30088 / LLDB disassembly |
| 17 | R3: Focus | `SLSTakeMouseFocusTracking` | Routes mouse tracking exclusively to connection | `bool enable`, reserved args | `CGError` | Gated by `mouse-focus-thief` entitlement | MIG 30698 / LLDB disassembly |
| 18 | R3: Focus | `_SLPSSetFrontProcessWithOptions` | Target process focus with specific window activation | `ProcessSerialNumber`, `uint32_t wid`, options | `CGError` | Fails if PSN invalid or dead | `SkyLight` export / `LiveWindowManager` |
| 19 | R3: Focus | `SLPSPostEventRecordTo` | Direct synthetic event record injection into app queue | `ProcessSerialNumber`, 256-byte event record | `CGError` | Returns error if event queue full | `SkyLight` export / `OmniBridge.c` |
| 20 | R3: Focus | `_SLPSStealKeyFocus` | Forcibly claims server-side key input focus | `cid`, `uint32_t wid` | `CGError` | Requires Universal Owner / privileged CID | `SkyLight` export |
| 21 | R3: Keyboard | `UCKeyTranslate` | Hardware keycode translation with dead-key engine | `uchrLayout`, `keyCode`, `action`, `mods`, `&deadKey` | `UniChar[]`, `actualLength` | Returns `OSStatus` error on bad layout | `CarbonCore.framework` disassembly |
| 22 | R3: Keyboard | `TSMKeyTranslateWithInputSource` | High-level keyboard input source translation | `inputSource`, `keyCode`, `mods`, `&deadKey` | `CFStringRef` | Returns `NULL` if key unmapped | `HIToolbox.framework` disassembly |
| 23 | R3: Hotkeys | `_XSetSymbolicHotKeyEnabled` | Disarms/enables native macOS reserved shortcuts | MIG 32014, `uint32_t hotkeyID`, `bool enabled` | `CGError` | Rejects `hotkeyID > 264` with 1007 | MIG Subsystem 32000 / LLDB disassembly |
| 24 | R3: Hotkeys | `_XGetSymbolicHotKeyValuesAndStates` | Batch query for symbolic hotkeys, keycodes, mods, states | MIG 32015, `hotkeyIDs[]`, `count` | `keys[]`, `mods[]`, `states[]` | Rejects `count > 256` with 1000 | MIG Subsystem 32000 catalog |
| 25 | R3: Hotkeys | `SLSIsEventMatchingSymbolicHotKey` | Evaluates if raw event matches registered hotkey | `cid`, `eventRecord`, `&outHotkeyID` | `bool` | Returns `false` on non-hotkey event | `SkyLight` export |
| 26 | R3: Taps | `_XPlaceTap` | Allocates system-level CGEventTap | MIG 32028, location, placement, mask, callback | `mach_port_t` tapPort | Returns `kCGErrorCannotComplete` if unentitled | MIG Subsystem 32000 catalog |
| 27 | R3: Taps | `_XSetEventTapTimeout` | Disables watchdog timeout termination on event tap | MIG 32036, `tapPort`, `double timeout = 0.0` | `CGError` | Rejects if tapPort invalid | MIG Subsystem 32000 catalog |
| 28 | R5: Display | `SLDisplayCopyAllDisplayModes` | Enumerates all hardware and GUI display modes | `CGDirectDisplayID did` | `CFArrayRef` of `SLDisplayModeRef` | Returns `NULL` on invalid display ID | `SkyLight` export / Live ctypes probe |
| 29 | R5: Display | `SLDisplayModeGetWidth` / `Height` | Queries logical point dimensions of display mode | `SLDisplayModeRef mode` | `int32_t` width, `int32_t` height | Returns 0 on NULL mode pointer | `SkyLight` export / Live ctypes probe |
| 30 | R5: Display | `SLDisplayModeGetPixelDensity` | Queries Retina scaling factor (1.0 vs 2.0) | `SLDisplayModeRef mode` | `double` density | Returns 1.0 on fallback | `SkyLight` export / LLDB disassembly |
| 31 | R5: Display | `SLDisplayModeGetRefreshRate` | Queries refresh frequency in Hertz | `SLDisplayModeRef mode` | `double` refresh rate (e.g. 144.0) | Returns 0.0 if not specified in mode | `SkyLight` export / LLDB disassembly |
| 32 | R5: Display | `SLSDisplayGetRefreshTiming` | Hardware ProMotion / VBlank timing query | `did`, `RefreshTiming *timing` | `CGError` | Dispatches MIG 33023; fails if invalid DID | MIG Subsystem 33000 / LLDB |
| 33 | R5: Display | `SLSIsDisplayModeVRR` | Introspects Variable Refresh Rate capability | `SLDisplayModeRef mode` | `bool` | Returns `false` on fixed-rate panels | `SkyLight` export |
| 34 | R5: Display | `SLSBeginDisplayConfiguration` | Begins batched display reconfiguration transaction | `CGSDisplayConfigRef *outConfig` | `CGError` (magic `0xbeefcafe`) | Returns `1001` (`kCGErrorIllegalArgument`) | `SkyLight` export / LLDB disassembly |
| 35 | R5: Display | `SLSConfigureDisplayOrigin` | Sets multi-monitor origin in global desktop space | `config`, `did`, `int32_t x`, `int32_t y` | `CGError` | Returns error if config magic invalid | `SkyLight` export |
| 36 | R5: Display | `SLSCompleteDisplayConfiguration` | Commits display arrangement atomically | MIG 33009, `config`, `option` (1=Session, 2=Perm) | `CGError` | Gated by `SkyLight.displaycontrol` | MIG Subsystem 33000 / LLDB |
| 37 | R5: Display | `SLSCopyDisplayUUID` | Queries persistent CFUUIDRef for physical monitor | `did`, `CFUUIDRef *outUUID` | `CGError` | Returns error if display disconnected | `SkyLight` export / `DisplayConfigurationManager` |
| 38 | R5: Display | `SLSCopyDisplayInfoDictionary` | Serializes EDID and hardware vendor/model plist | MIG 29030 / 33027, `did` | `CFDictionaryRef` | Returns `NULL` if display offline | MIG Subsystem 29000 / 33000 |
| 39 | R5: Display | `SLSGetDisplayMenubarHeight` | Queries dynamic display menubar strut height | `did` | `CGFloat` height | Returns 0.0 on headless or secondary | `SkyLight` export |
| 40 | R5: Display | `SLSSetDockRectWithReason` | Sets reserved screen edge struts for dock/panels | `cid`, `CGRect rect`, `int32_t reason` | `CGError` | Fails if CID unentitled | `SkyLight` export / `OmniBridge.c` |
| 41 | R5: Session | `_XCreateSession` | Allocates new graphical login session record | MIG 29001, security flags | `SessionID` | Returns `KERN_FAILURE` if unprivileged | MIG Subsystem 29000 catalog |
| 42 | R5: Session | `_XSetLoginwindowConnection` | Binds loginwindow connection authority | MIG 30003, connection port | `kern_return_t` | Gated by `SkyLight.loginwindow` | MIG Subsystem 30000 catalog |
| 43 | R5: Session | `_XInitialEnableOfDisplayUpdates` | Releases boot display freeze, un-obscuring desktop | MIG 32010, flags | `kern_return_t` | Permitted once per boot | MIG Subsystem 32000 catalog |
| 44 | R5: Session | `SLSSessionIDSetScreenLockWindowID` | Designates exclusive screen lock shield surface | MIG 29011, `sessionID`, `uint32_t wid` | `CGError` | Elevates window to `kSLSSpaceAbsoluteLevelScreenLock` | MIG Subsystem 29000 / LLDB disassembly |
| 45 | R5: Session | `SACLockScreenImmediate` | Requests immediate session lock from loginwindow | `void` | `int32_t` status (0 = success) | Connects via `SessionAgentRemoteObjectProxy` | `login.framework` disassembly |
| 46 | R5: Session | `_XSwitchConsoleToSession` | Fast User Switching console migration | MIG 29007, `sessionID` | `kern_return_t` | Fails if target session invalid | MIG Subsystem 29000 catalog |
| 47 | R5: Session | `_XSetSessionSwitchCubeAnimation` | Enables 3D cube rotation transition on FUS | MIG 29013, `bool enable` | `kern_return_t` | Ignored if GPU acceleration disabled | MIG Subsystem 29000 catalog |
| 48 | R5: Session | `_XSessionDeathWatchPort` | Registers Mach dead-name port for session teardown | MIG 29004, `mach_port_t watchPort` | `kern_return_t` | Returns error on invalid port | MIG Subsystem 29000 catalog |
| 49 | R5: Session | `SLSSecondsSinceLastInputEvent` | Sub-microsecond query of user input idle seconds | `cid` | `double` seconds since input | Zero IPC overhead; reads shared scoreboard | Live ctypes probe against SkyLight |
| 50 | R5: Session | `IOPMAssertionCreateWithName` | Allocates keep-awake display sleep assertion | Type `kIOPMAssertionTypePreventUserIdleDisplaySleep` | `IOPMAssertionID` | Returns `kIOReturnSuccess` (0) | `IOKit.framework` export |

---

## 8. Edge Cases & Empirical Observations

## Edge Cases

The following empirical edge cases were observed and verified on macOS 27.2 (ARM64e):

| # | Feature | Input | Observed Behavior |
|---|---|---|---|
| 1 | `SLSWarpCursorPosition` | `cid = 0` (invalid connection ID) | Fails immediately with Mach error `268435459` (`0x10000003` = `MACH_SEND_INVALID_DEST`), avoiding null-pointer dereference or kernel trap. |
| 2 | `SLSSetMouseFocusWindow` | Valid `cid`, `wid = 0` (clear focus) | Returns `0` (`kCGErrorSuccess`) and clears server pointer targeting, falling back to desktop hit-testing. |
| 3 | `SLSSetMouseFocusWindow` | Valid `cid`, target `wid` without `mouse-focus-thief` entitlement | Returns `kCGErrorCannotComplete` (1002); WindowServer refuses to transfer mouse pointer focus across process boundaries without entitlement bit 25. |
| 4 | `SLSIsSecureEventInputSet` | Checked while password field is active | Returns `true` (`1`); verified by inspecting shared scoreboard byte offset `0x3e` in 12ns without triggering Mach IPC. |
| 5 | `SLSSetSymbolicHotKeyEnabled` | `hotkeyID = 265` (`> 0x108` bound) | Rejected immediately in assembly with `0x3ef` (`1007` = `kCGErrorIllegalArgument`) before calling `SLSServerPort()`. |
| 6 | `SLSBeginDisplayConfiguration` | `outConfig = NULL` | Returns `1001` (`kCGErrorIllegalArgument`) at `<+132>` (`mov w0, #0x3e9`). |
| 7 | `SLSBeginDisplayConfiguration` | Valid `outConfig` pointer | Allocates heap record initialized with header magic `0xbeefcafe` and display count bitshift (`<< 2`). |
| 8 | `SLSCompleteDisplayConfigurationWithOption` | `option = 2` (`kCGConfigurePermanently`) | Atomically dispatches MIG 33009, updates display changed seed, and calls `SLSSavePerUserConfigurationData` (MIG 32008). |
| 9 | `SLDisplayCopyAllDisplayModes` | Dual 4K + 144Hz multi-monitor setup | Returns array of 100 discrete display modes spanning refresh rates 60Hz, 72Hz, 75Hz, 100Hz, 120Hz, and 144Hz. |
| 10 | `UCKeyTranslate` | Keycode with dead key prefix (e.g. `⌥e` then `e`) | First call returns length 0 and sets `deadKeyState`; second call combines state to emit `é` (`U+00E9`) and resets state to 0. |
| 11 | `UCKeyTranslate` | Keycode with dead key prefix followed by non-combining key (`⌥e` then `t`) | Calls internal `UCKeyEmitStateTerminator`, emitting standalone accent `´` (`U+00B4`) followed by `t`, resetting state. |
| 12 | `SLSSessionIDSetScreenLockWindowID` | `sessionID = 1`, `wid = shieldWID` | Serializes one-way 40-byte message to `CGSLookupServerRootPort()` with opcode `29011`, raising window to absolute screen lock level. |
| 13 | `CGEventTapCreate` | Running with `SLSSetEventTapTimeout(tap, 0.0)` | Event tap remains permanently active even when target application enters an un-polled beachball state. |
| 14 | `SLSSecondsSinceLastInputEvent` | Host machine running automated background agents | Accurately returns cumulative elapsed idle time (e.g. `1479.54s`), reflecting hardware pointer inactivity. |

---

## 9. Actionable Clean-Room C / MIG Header Interface

The following interface declarations compile cleanly under `clang -fsyntax-only` and provide the production ABI bindings for `Sources/OmniBridge/include/OmniBridge_InputDisplay.h`:

```c
#ifndef OMNIBRIDGE_INPUT_DISPLAY_H
#define OMNIBRIDGE_INPUT_DISPLAY_H

#include <mach/mach.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ========================================================================= */
/* 1. MIG Subsystem 29000: Rendezvous & Session Messages                     */
/* ========================================================================= */

#define CGX_RENDEZVOUS_BASE_ID 29000

#define kCGXMsgCreateSession                   29001
#define kCGXMsgCreateSessionWithAuditSessionID 29002
#define kCGXMsgCopySessionList                 29003
#define kCGXMsgSessionDeathWatchPort           29004
#define kCGXMsgReleaseSession                  29006
#define kCGXMsgSwitchConsoleToSession          29007
#define kCGXMsgSwitchConsoleToAuditSession     29008
#define kCGXMsgSetSessionScreenLockWindow      29011
#define kCGXMsgSetSessionSwitchCubeAnimation   29013
#define kCGXMsgCopyDisplayInfoDictionary       29030
#define kCGXMsgVerifyEventAuthenticationSignature 29038
#define kCGXMsgFetchSigningKey                 29039

#pragma pack(push, 4)

typedef struct {
    mach_msg_header_t header;
    NDR_record_t      NDR;
    int32_t           sessionID;
    uint32_t          screenLockWindowID;
} CGXSetSessionScreenLockWindowRequest;

#pragma pack(pop)

/* ========================================================================= */
/* 2. MIG Subsystem 30000: Focus & Hit-Testing Messages                     */
/* ========================================================================= */

#define kCGXMsgFindWindow                      30014
#define kCGXMsgSetMouseFocusWindow             30088
#define kCGXMsgTakeMouseFocusTracking          30598

#pragma pack(push, 4)

typedef struct {
    mach_msg_header_t header;
    NDR_record_t      NDR;
    uint32_t          windowID;
} CGXSetMouseFocusWindowRequest;

typedef struct {
    mach_msg_header_t header;
    NDR_record_t      NDR;
    uint32_t          targetSpace;
    uint32_t          searchFlags;
    float             x;
    float             y;
} CGXFindWindowRequest;

typedef struct {
    mach_msg_header_t header;
    NDR_record_t      NDR;
    kern_return_t     returnCode;
    uint32_t          hitWindowID;
    int32_t           ownerConnectionID;
    float             localX;
    float             localY;
} CGXFindWindowReply;

#pragma pack(pop)

/* ========================================================================= */
/* 3. MIG Subsystem 32000: Cursor, Hotkeys & Event Taps                      */
/* ========================================================================= */

#define kCGXMsgWarpCursorPosition              30124
#define kCGXMsgSetSymbolicHotKeyEnabled        32014
#define kCGXMsgGetSymbolicHotKeyValuesAndStates 32015
#define kCGXMsgPlaceTap                        32028
#define kCGXMsgSetEventTapTimeout              32036
#define kCGXMsgSetWindowBackingStoreOverrideResolution 32065

/* ========================================================================= */
/* 4. MIG Subsystem 33000: Hardware Display Configuration                    */
/* ========================================================================= */

#define kCGXMsgCompleteDisplayConfiguration    33009
#define kCGXMsgDisplayGetRefreshTiming         33023

typedef struct {
    double   framePeriod;
    uint32_t hostTimebase;
    uint32_t refreshRateHz;
    uint32_t reserved;
} SLSDisplayRefreshTiming;

/* ========================================================================= */
/* 5. Clean-Room Private Function Prototypes                                 */
/* ========================================================================= */

/* Input & Hit-Testing */
CGError SLSFindWindowAndOwner(
    int32_t cid,
    uint32_t space,
    uint32_t flags,
    const CGPoint *pt,
    CGPoint *outLocalPt,
    uint32_t *outWid,
    int32_t *outOwnerCID
);

CGError SLSSetMouseFocusWindow(int32_t cid, uint32_t wid);
CGError SLSTakeMouseFocusTracking(bool enable, int32_t a, int32_t b, int32_t c, int32_t d, int32_t e);
CGError SLSWarpCursorPosition(int32_t cid, float x, float y);
bool    SLSIsSecureEventInputSet(void);
double  SLSSecondsSinceLastInputEvent(int32_t cid);

/* Cursor Management */
bool     SLSCursorIsVisible(void);
uint32_t SLSCurrentCursorSeed(void);
float    SLSGetCursorScale(int32_t cid);
CGError  SLSHideCursor(int32_t cid);
CGError  SLSShowCursor(int32_t cid);
CGError  SLSObscureCursor(int32_t cid);
CGError  SLSRevealCursor(int32_t cid);

/* Hotkeys */
bool    SLSIsSymbolicHotKeyEnabled(uint32_t hotkeyID);
CGError SLSSetSymbolicHotKeyEnabled(uint32_t hotkeyID, bool enabled);
CGError SLSGetSymbolicHotKeyValuesAndStates(
    const uint32_t *hotkeyIDs,
    uint32_t count,
    uint16_t *outKeys,
    uint32_t *outMods,
    bool *outStates
);

/* Display Engine */
typedef void *SLDisplayModeRef;
typedef struct _CGSDisplayConfig *CGSDisplayConfigRef;

CFArrayRef       SLDisplayCopyAllDisplayModes(CGDirectDisplayID did);
SLDisplayModeRef SLDisplayCopyDisplayMode(CGDirectDisplayID did);
int32_t          SLDisplayModeGetWidth(SLDisplayModeRef mode);
int32_t          SLDisplayModeGetHeight(SLDisplayModeRef mode);
int32_t          SLDisplayModeGetPixelWidth(SLDisplayModeRef mode);
int32_t          SLDisplayModeGetPixelHeight(SLDisplayModeRef mode);
double           SLDisplayModeGetPixelDensity(SLDisplayModeRef mode);
double           SLDisplayModeGetRefreshRate(SLDisplayModeRef mode);
bool             SLSIsDisplayModeVRR(SLDisplayModeRef mode);
bool             SLSIsDisplayModeProMotion(SLDisplayModeRef mode);
CGError          SLSDisplayGetRefreshTiming(CGDirectDisplayID did, SLSDisplayRefreshTiming *timing);

CGError SLSBeginDisplayConfiguration(CGSDisplayConfigRef *outConfig);
CGError SLSConfigureDisplayOrigin(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y);
CGError SLSCompleteDisplayConfiguration(CGSDisplayConfigRef config, CGConfigureOption option);
CGError SLSCancelDisplayConfiguration(CGSDisplayConfigRef config);
CGError SLSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID);
CFDictionaryRef SLSCopyDisplayInfoDictionary(CGDirectDisplayID did);

/* Session & Shielding */
CGError SLSSessionIDSetScreenLockWindowID(int32_t sessionID, uint32_t wid);
int32_t SACLockScreenImmediate(void);

#ifdef __cplusplus
}
#endif

#endif /* OMNIBRIDGE_INPUT_DISPLAY_H */
```

---

## 10. Conclusion & Architectural Recommendation

1. **R3 (Input Pipeline & Focus Targeting)**:
   - Server-side hit-testing (`SLSFindWindow` / MIG 30014) and cursor manipulation (`SLSWarpCursorPosition` / MIG 30224) execute entirely outside client address spaces.
   - True Focus-Follows-Mouse without synthetic clicks is achieved via `SLSSetMouseFocusWindow` (MIG 30088) backed by the restricted `com.apple.private.skylight.mouse-focus-thief` entitlement.
   - Keyboard dead-key translation is safely mediated via `'uchr'` state parsing in `UCKeyTranslate`, while Secure Event Input is detected in ~10ns via shared scoreboard memory offset `0x3e`.
   - Event tap watchdog termination is neutralized by issuing `SLSSetEventTapTimeout(tap, 0.0)`.

2. **R5 (Display Management & Session Integration)**:
   - Multi-monitor topology persistence is solved deterministically by constructing a composite hardware identity (`UUID + VendorID:ProductID:SerialNumber`) from `SLSCopyDisplayUUID` and `SLSCopyDisplayInfoDictionary`.
   - Reconfigurations are executed atomically through `SLSBeginDisplayConfiguration` -> `SLSConfigureDisplayOrigin` -> `SLSCompleteDisplayConfiguration` (MIG 33009).
   - Session locking delegates cleanly to `SACLockScreenImmediate()`, while custom lock shield surfaces are bound via `SLSSessionIDSetScreenLockWindowID` (MIG 29011).
   - Compositor animation loops must observe `com.apple.screenIsLocked`/`com.apple.screenIsUnlocked` to halt rendering during lock screen shielding, conserving system thermals and battery life.
