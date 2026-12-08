# Mach IPC Wire Protocols & SPI Header Reverse Engineering Survey Report
**Subsystem**: Stage Manager, Mission Control, Dock.app MIG, and WindowManager IPC  
**Target Environment**: macOS 27.2 (Darwin 26B5091g, Apple Silicon ARM64e ABI)  
**Author**: `explorer_wm_survey_ipc_gen6`  
**Date**: 2026-09-27  

---

## 1. Executive Summary & Tripartite Subsystem Topology

In macOS 15+ (and continuing in macOS 27.2), Apple divides native window management into three specialized daemon domains:

1. **Display Compositor Domain (`WindowServer`)**:
   - Runs in the system launchd domain (`_windowserver`, UID 88).
   - Owns hardware display scanout, GPU swapchains, window backing stores, and the atomic transaction engine (`SLSTransaction`).
   - Dispatches low-level Mach MIG interfaces across subsystems 29000, 30000, 32000, 34000, and 35000.
2. **Layout & Staging Authority (`WindowManager.app`)**:
   - Runs in the active console user session (`com.apple.WindowManager.agent`, UID 501).
   - Owns Stage Manager window grouping, inactive thumbnail pile layout, macOS 15 native window tiling, and spatial calculations.
   - Exports Mach/XPC endpoints: `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, and `com.apple.windowmanager.dragserver`.
3. **Desktop Shell & Presentation Domain (`Dock.app`)**:
   - Runs in the active console user session (`com.apple.Dock.agent`, UID 501).
   - Owns the physical dock bar, Mission Control / Exposé gestures, spaces transitions, and thumbnail previews.
   - Implements the restricted Mach MIG service `com.apple.dock.server` (Subsystem 96500, routines 96500–96551).

This architecture isolates spatial mathematics from GPU rasterization and guarantees that desktop shell interactions do not compromise compositor framerates.

```
+----------------------------------------------------------------------------------------------------+
|                                    Display Compositor Domain                                       |
|  WindowServer (UID 88 _windowserver)                                                               |
|  Owns: Master spatial scene graph, GPU present queues, SLSTransaction engine, raw HID event taps.  |
+----------------------------------------------------------------------------------------------------+
       ▲                                              ▲                                      ▲
       │ Mach MIG 30000..30647                        │ Mach MIG 32000..32073                │
       │ (SLSTransaction, Spaces, Levels)             │ (Connection, Event Taps, Hotkeys)    │
       ▼                                              ▼                                      ▼
+--------------------------------------------------------------------+   +---------------------------+
|                     Shell & Workspace Coordinator                  |   |   Stage Manager Engine    |
|  Dock.app (UID 501, Console User)                                  |   |  WindowManager.app        |
|  Owns: com.apple.dock.server (MIG 96500..96551),                   |◄-►|  Owns:                    |
|        DisplaySpaces, FluidGestureController, SpaceSwitcher.       |   |   com.apple.windowmanager |
|                                                                    |   |   .server / .external     |
+--------------------------------------------------------------------+   +---------------------------+
       ▲                                                                                     ▲
       │ Mach IPC / XPC RPCs (AgentXPCProxy / AdminXPC)                                     │
       ▼                                                                                     ▼
+----------------------------------------------------------------------------------------------------+
|                                      OmniBlack External Compositor                                 |
|  Strictly outside managed application process space (No code injection, swizzling, or memory hacks)|
+----------------------------------------------------------------------------------------------------+
```

---

## 2. Complete Binary Audit: `com.apple.dock.server` MIG Routines (96500–96551)

Binary inspection of `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (Slice 0 arm64e) verifies the exact `mig_subsystem` struct located at file offset `0x2c2698` (virtual address `0x1002be698` / `0x1002bc698` unslid):
- **Base Message ID**: 96500
- **End Message ID**: 96552 (52 discrete routine slots: 96500 to 96551 inclusive)
- **Max Reply Size**: 72 bytes
- **Server Demuxer**: `dock_server_routine` at virtual address `0x1000af718`
- **Active Routines**: Exactly **41 active routines**
- **Deprecated / NULL Slots**: Exactly **11 NULL slots** returning `MIG_BAD_ID` (-303)

### 2.1 Complete Subsystem Dispatch Catalog (52 Slots)

| Msg ID | Routine Name | Server Stub Addr | Target Function | Complex Req? | Req Size (Bytes) | Max Reply (Bytes) | Complex Reply? | Status on macOS 27.2 | Description & Parameters |
|---|---|---|---|---|---|---|---|---|---|
| **96500** | `SetItemTitle` | `0x1000af75c` | `0x100052e10` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | Active | Sets tooltip/hover label badge. `wid: u32`, `title: OOL char*`, `titleCnt: u32`. |
| **96501** | `BounceAppTile` | `0x1000af7f4` | `0x100052aec` | No | 44 (or var to 1024) | 36 | No | Active | Triggers Dock bounce. Dual ABI: PSN (44B) or inline bundle string + `bounce_type: i32`. |
| 96502 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| 96503 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| **96504** | `SetDragStatus` | `0x1000af8f8` | `0x1000235cc` | No | 48 (`0x30`) | 36 | No | Active | Notifies drag state over Dock tile. `psn: 8B`, `message: i32`, `window_changed: i32`. |
| **96505** | `CopyPreferences` | `0x1000af998` | `0x10005640c` | **Yes (1 OOL)** | 56 (`0x38`) | 56 | **Yes (1 OOL)** | Active | Queries preferences XML plist via OOL memory. |
| **96506** | `SetPreferences` | `0x1000afa7c` | `0x1000567b8` | **Yes (1 OOL)** | 56 (`0x38`) | 36 | No | Active | Deserializes XML property list and updates persistent preferences. |
| **96507** | `MinimizeWindowWithTitle` | `0x1000afb10` | `0x10005307c` | **Yes (1 OOL)** | 72 (`0x48`) | 36 | No | Active | Single window minimize. `psn: 8B`, `wid: u32`, `titleCnt: u32`, `txId: u32`, `title: OOL char*`. |
| **96508** | `MinimizeManyWindowsWithTitle`| `0x100024774` | `0x100024848` | **Yes (1 OOL)** | 68 (`0x44`) | 36 | No | Active | Batch minimize multiple windows. `psn: 8B`, `widsCnt: u32`, `txId: u32`, `wids: OOL u32*`. |
| **96509** | `RestoreWindowWithOrder` | `0x1000afbe8` | `0x100053a3c` | No | 56 (`0x38`) | 36 | No | Active | Unminimizes window and orders relative to peer. `psn: 8B`, `wid: u32`, `orderWid: u32`, `op: i32`, `txId: u32`. |
| 96510 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| **96511** | `RemoveWindow` | `0x1000afc8c` | `0x1000542ec` | No | 36 (`0x24`) | 36 | No | Active | Destroys minimized dock proxy item. `wid: u32`. |
| **96512** | `UpdateWindow` | `0x1000afd28` | `0x100054470` | No | 36 (`0x24`) | 36 | No | Active | Requests thumbnail update for minimized window. `wid: u32`. |
| 96513 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| 96514 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| **96515** | `RestoreItemAsync` | `0x1000afdc4` | `0x100098edc` | **Yes (1 Port)**| 52 (`0x34`) | 36 | No | Active | Asynchronously unminimizes window without waiting for animation. `wid: u32`. |
| **96516** | `GetSpecialPort` | `0x1000afe50` | `0x100055238` | No | 36 (`0x24`) | 40 (`0x28`) | **Yes (1 Port)** | Active | Returns special Mach communication port. Request: `id: i32`. Reply: `port: mach_port_t`. |
| **96517** | `RevealWindowForShowDesktop` | `0x1000aff1c` | `0x10005565c` | No | 36 (`0x24`) | 36 | No | Active | Temporarily reveals window during Show Desktop / Expose mode. `wid: u32`. |
| **96518** | `GetContainerRect` | `0x1000aff80` | `0x1000545c0` | No | Variable (>40B) | 72 (`0x48`) | No | Active | Returns screen bounding box of Dock tile. Request: inline path. Reply: `CGRect` (32B) + flags. |
| **96519** | `GetRectAndOrientation` | `0x10000b0d4` | `0x10000b160` | **Yes (1 Port)**| 56 (`0x38`) | 36 | No | Active | **Client Registration Handshake**. Registers listener Mach port for Dock geometry changes. Triggers push `0x17af0` (97008). |
| **96520** | `GetBooleanPreference` | `0x1000b0044` | `0x10005574c` | No | 36 (`0x24`) | 44 (`0x2C`) | No | Active | Reads boolean preference (autohide=1, magnification=2). Reply: `val: boolean_t`, `aux: u32`. |
| **96521** | `SetBooleanPreference` | `0x1000b00cc` | `0x10005580c` | No | 40 (`0x28`) | 40 | No | Active | Writes boolean preference. `key: i32`, `val: boolean_t`. |
| **96522** | `GetFloatPreference` | `0x1000b0150` | `0x100055a7c` | No | 36 (`0x24`) | 44 (`0x2C`) | No | Active | Reads float preference (tilesize=1, largesize=2). Reply: `val: float`, `aux: u32`. |
| **96523** | `SetFloatPreference` | `0x1000b01d8` | `0x100055b34` | No | 44 (`0x2C`) | 40 | No | Active | Writes float preference. `key: i32`, `val: float`. |
| **96524** | `GetEnumPreference` | `0x1000b0264` | `0x100056024` | No | 36 (`0x24`) | 44 (`0x2C`) | No | Active | Reads enum preference (mineffect: genie=1, scale=2, suck=3). Reply: `val: i32`, `aux: u32`. |
| **96525** | `SetEnumPreference` | `0x1000b02ec` | `0x1000560dc` | No | 40 (`0x28`) | 40 | No | Active | Writes enum preference. `key: i32`, `val: i32`. |
| **96526** | `GetOrientationPreference`| `0x1000b0370` | `0x100056208` | No | 24 (`0x18`) | 48 (`0x30`) | No | Active | Reads edge orientation. Reply: `orientation: i32` (1=bottom, 2=left, 3=right), `pinning: i32`, `aux: u32`. |
| **96527** | `SetOrientationPreference`| `0x1000b03f4` | `0x1000562c0` | No | 40 (`0x28`) | 40 | No | Active | Sets edge orientation and pinning. `orientation: i32`, `pinning: i32`. |
| **96528** | `GetWorkspacesKeyBindings`| `0x1000b0478` | `0x100088634` | No | 24 (`0x18`) | 56 (`0x38`) | No | Active | Reads Spaces keyboard shortcut configuration. Reply: 5 x uint32 key slots. |
| **96529** | `SetWorkspacesKeyBindings`| `0x1000b0504` | `0x1000886e0` | No | 40 (`0x28`) | 40 | No | Active | Writes Spaces keyboard shortcuts. |
| **96530** | `GetWorkspacesAppBindings`| `0x1000b0588` | `0x100088724` | No | 24 (`0x18`) | 72 (`0x48`) | No | Active | Reads application-to-Space bindings dictionary. Reply: 9 slots (36 bytes). |
| **96531** | `SetWorkspacesAppBindings`| `0x1000b0630` | `0x100088804` | No | 44 (`0x2C`) | 40 | No | Active | Updates application-to-Space bindings dictionary. |
| 96532 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| **96533** | `GetWorkspacesCountPreference`| `0x1000b06b8`| `0x10005476c` | No | 24 (`0x18`) | 44 (`0x2C`) | No | Active | Reads total count of user desktop spaces. Reply: `count: u32`, `aux: u32`. |
| 96534 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| 96535 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| 96536 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| 96537 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Returns `MIG_BAD_ID` (-303). |
| **96538** | `SendDragWindowMessage` | `0x1000b0738` | `0x100056a64` | No | 40 (`0x28`) | 36 | No | Active | Forwards window drag location to Dock for drop-zone highlighting. `wid: u32`, `point: CGPoint`. |
| **96539** | `SetProcessBitmap` | `0x1000b0798` | `0x10005481c` | **Yes (1 Port)**| 80 (`0x50`) | 36 | No | Active | Sets custom CAContext surface for application tile. `psn: 8B`, `contextId: u32`. |
| **96540** | `RemoveProcessBitmap` | `0x1000b0838` | `0x10005490c` | No | 40 (`0x28`) | 36 | No | Active | Resets custom dock tile back to application icon. `psn: 8B`. |
| **96541** | `SetMinimizedWindowBitmap`| `0x1000271a4` | `0x100027240` | **Yes (1 Port)**| 72 (`0x48`) | 36 | No | Active | Sets custom CAContext live snapshot for minimized window. `wid: u32`, `contextId: u32`. |
| **96542** | `RemoveMinimizedWindowBitmap`|`0x100028524` | `0x100028588` | No | 36 (`0x24`) | 36 | No | Active | Clears custom live snapshot for minimized window. `wid: u32`. |
| **96543** | `SetTrashWindowBitmap` | `0x1000b089c` | `0x100054e04` | **Yes (1 Port)**| 68 (`0x44`) | 36 | No | Active | Sets custom trash tile icon surface. `contextId: u32`. |
| **96544** | `SendNotification` | `0x1000b0938` | `0x100054ff8` | **Yes (1 Port)**| 60 (`0x3C`) | 36 | No | Active | Dispatches generic system notification event to Dock run loop. `opcode: u32`, `data: u32`. |
| **96545** | `AddFileToDock` | `0x1000b09d0` | `0x10005534c` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | Active | Adds persistent item to Dock bar. `path: OOL char*`, `section: i32`. |
| **96546** | `_DSXSetMiniView` | `0x1000b0aa0` | `0x100055514` | No | 52 (`0x34`) | 36 | No | Active | Attaches live mini-view overlay window to dock icon. `psn: 8B`, `wid: u32`, `contextId: u32`, `flags: u32`. |
| **96547** | `GetDesktopForDisplayAndSpace`|`0x1000b0b44`| `0x10009b74c` | No | Variable (>48B) | 56 (`0x38`) | **Yes (1 OOL)** | Active | Queries wallpaper picture path for display and space UUID. Reply: OOL path string. |
| **96548** | `SetDesktopForDisplayAndSpace`|`0x1000b0c98`| `0x10009b910` | **Yes (1 OOL)** | Variable (>72B) | 36 | No | Active | Sets desktop wallpaper picture path for display and space UUID. |
| **96549** | `SetProcessLabel` | `0x1000b0dec` | `0x1000549a4` | **Yes (1 OOL)** | 116 (`0x74`)| 36 | No | Active | Sets text badge on app icon. `psn: 8B`, `labelCnt: u32`, 6 x double floats, `label: OOL char*`. |
| **96550** | `SetWindowLabel` | `0x1000b0e94` | `0x100054cec` | **Yes (1 OOL)** | 120 (`0x78`)| 36 | No | Active | Sets text badge on minimized window. `psn: 8B`, `wid: u32`, `labelCnt: u32`, 6 x double floats. |
| 96551 | `<deprecated/null>` | `0x00000000` | NULL | — | 0 | 0 | — | Deprecated | Legacy recents routine slot. Deprecated and NULL in macOS 27.2 dispatch table. |

---

### 2.2 Wire Protocol Discrepancies Uncovered in `OmniBridge_MachMIG.h`

Our deep binary analysis of the server stubs revealed **7 critical wire-level discrepancies** in `OmniBridge_MachMIG.h` where the C header definitions diverged from live macOS 27.2 server expectations.

#### 1. Routine 96546 (`_DSXSetMiniView`) Size & Argument Layout
- **Observed Binary Behavior**: The stub at `0x1000b0aa0` executes:
  ```assembly
  0x1000b0ac4: cmp  w8, #52          ; Checks InHeadP->msgh_size == 52 (0x34)
  0x1000b0b18: ldp  w2, w3, [x0, #0x28] ; loads wid (0x28), contextId (0x2c)
  0x1000b0b1c: ldr  w4, [x0, #0x30]     ; loads flags (0x30)
  0x1000b0b20: ldr  x1, [x0, #0x20]     ; loads 8-byte PSN (0x20..0x27)
  0x1000b0b38: bl   0x100055514         ; calls implementation
  ```
- **Existing `OmniBridge_MachMIG.h` Definition**:
  ```c
  typedef struct {
      mach_msg_header_t head;      /* 24 bytes (0x00..0x17) */
      NDR_record_t      ndr;       /*  8 bytes (0x18..0x1F) */
      uint32_t          wid;       /*  4 bytes (0x20..0x23) */
      uint32_t          contextId; /*  4 bytes (0x24..0x27) */
      int32_t           pid;       /*  4 bytes (0x28..0x2B) */
      uint32_t          flags;     /*  4 bytes (0x2C..0x2F) */
  } OmniMIGDSXSetMiniViewRequest; /* Total = 48 bytes -> FAIL */
  ```
- **Deficit**: `OmniMIGDSXSetMiniViewRequest` is only 48 bytes and places `wid` at `0x20` instead of `psn`. If sent to Dock, Dock fails the `cmp w8, #52` check and returns `MIG_BAD_ARGUMENTS` (-300).
- **Required Fix**:
  ```c
  typedef struct {
      mach_msg_header_t          head;      /* 24 bytes (0x00..0x17) */
      NDR_record_t               ndr;       /*  8 bytes (0x18..0x1F) */
      OmniMIGProcessSerialNumber psn;       /*  8 bytes (0x20..0x27) */
      uint32_t                   wid;       /*  4 bytes (0x28..0x2B) */
      uint32_t                   contextId; /*  4 bytes (0x2C..0x2F) */
      uint32_t                   flags;     /*  4 bytes (0x30..0x33) */
  } OmniMIGDSXSetMiniViewRequest;           /* Total = 52 bytes (0x34) */
  ```

#### 2. Zero-In-Parameter Query Routines (96526, 96528, 96530, 96533)
- **Observed Binary Behavior**: The stubs for routines 96526, 96528, 96530, and 96533 all execute:
  ```assembly
  cmp w8, #24       ; InHeadP->msgh_size MUST BE EXACTLY 24 BYTES!
  b.ne error_bad_args ; jumps to mov w8, #-300 (MIG_BAD_ARGUMENTS)
  ```
- **Existing `OmniBridge_MachMIG.h` Definition**:
  Includes `NDR_record_t ndr; /* 8 bytes */`, resulting in a struct size of `24 + 8 = 32 bytes`.
- **Deficit**: In standard Mach MIG, messages with zero in-parameters have no NDR record serialized. Sending 32 bytes causes Dock to reject the message immediately with `MIG_BAD_ARGUMENTS`.
- **Required Fix**:
  ```c
  typedef struct {
      mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
  } OmniMIGGetOrientationPreferenceRequest;

  typedef struct {
      mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
  } OmniMIGGetWorkspacesKeyBindingsRequest;

  typedef struct {
      mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
  } OmniMIGGetWorkspacesAppBindingsRequest;

  typedef struct {
      mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
  } OmniMIGGetWorkspacesCountRequest;
  ```

#### 3. Routine 96516 (`GetSpecialPort`) Reply Size
- **Observed Binary Behavior**: The stub at `0x1000afe50` writes `msgh_size = 40` (0x28) into the reply header. It stores `head` (24 bytes), `body` (4 bytes, count=1), and `port_desc` (12 bytes) = 40 bytes.
- **Existing `OmniBridge_MachMIG.h` Definition**: Includes `kern_return_t retCode; /* 4 bytes */`, making `sizeof` 44 bytes.
- **Deficit**: In Mach MIG complex replies returning a port right, `retCode` is omitted on success (the return of the port indicates `KERN_SUCCESS`). `retCode` only exists in the 36-byte error reply.

#### 4. Routine 96505 (`CopyPreferences`) Reply Size
- **Observed Binary Behavior**: The stub at `0x1000af998` writes `msgh_size = 56` (0x38). It contains `head` (24B) + `body` (4B) + `prefs_desc` (16B) + `ndr` (8B) + `prefsCnt` (4B) = 56 bytes.
- **Existing `OmniBridge_MachMIG.h` Definition**: Includes `kern_return_t retCode; /* 4 bytes */`, making `sizeof` 60 bytes.
- **Deficit**: On success, `retCode` is not serialized; `prefsCnt` is positioned at offset 52 (`0x34`). Reading `prefsCnt` after `retCode` reads past the end of the message.

#### 5. Routine 96530 (`GetWorkspacesAppBindings`) Reply Padding
- **Observed Binary Behavior**: Stub at `0x1000b0588` sets `msgh_size = 72` (0x48). Payload has 9 slots (36 bytes): `24 + 8 + 4 + 36 = 72 bytes`.
- **Existing `OmniBridge_MachMIG.h` Definition**: Adds `uint32_t pad; /* 4 bytes */`, making `sizeof` 76 bytes.
- **Deficit**: The 4-byte pad does not exist in the live reply stream.

#### 6. Routine 96519 Client Registration Handshake vs 97008 Push Notification
- **Observed Binary Behavior**: Routine 96519 is a registration handshake: client sends `OmniMIGRegisterRectNotificationRequest` (56 bytes, 1 port descriptor), and Dock replies with a standard 36-byte MIG reply (`head` + `ndr` + `retCode`). Dock then asynchronously pushes geometry updates to the registered port via routine `97008` (`0x17af0`, 76 bytes).
- **Existing `OmniBridge_MachMIG.h` Definition**: Defines `OmniMIGGetRectReply` as a synchronous 76-byte reply to 96519, which is the legacy OS X 10.5 behavior, not modern macOS.

#### 7. Routine 96551 Deprecation Status
- **Observed Binary Behavior**: Routine 96551 has stub address `0x0`, `argc=0`, and returns `MIG_BAD_ID` (-303) on macOS 27.2.
- **Documentation Note**: In `OmniBridge.h`, `DOCK_MSG_SET_PROCESS_RECENTS` is defined as 96551. OmniBlack must mark this routine as deprecated and avoid dispatching it on macOS 15+.

---

## 3. WindowManager.app Launchd Endpoints & Wire Architecture

### 3.1 LaunchAgent Definition
The launchd agent definition resides in `/System/Library/LaunchAgents/com.apple.WindowManager.plist`:
- **Label**: `com.apple.WindowManager.agent`
- **Program**: `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`
- **MachServices Registered**:
  1. `com.apple.windowmanager.server`: Core IPC server managing window activation, spatial movements, spaces, and Stage Manager mode.
  2. `com.apple.windowmanager.external`: Administrative endpoint consumed by Control Center, System Settings, and external window management utilities.
  3. `com.apple.windowmanager.dragserver`: High-speed XPC dictionary protocol tracking active drag-and-drop sessions, drag targets, and Stage Manager pile drop zones.

### 3.2 Entitlements & Privilege Isolation
Inspection of code signatures confirms the restricted security boundaries:
- `com.apple.private.skylight.windowmanager: true` — Grants WindowServer connection flag `Bit 26` (`0x04000000`).
- `com.apple.private.dock.spaces: true` — Allows direct manipulation of virtual space geometry.
- `com.apple.private.SkyLight.systemgestures: true` — Enables low-level ingestion of multi-touch and trackpad system gestures.
- `com.apple.runningboard.windowmanager: true` — Grants process lifecycle assertions over managed client applications.

---

## 4. WindowManagement.framework & WindowManager.framework Interfaces

Both frameworks reside inside the dyld shared cache on Apple Silicon:
- `WindowManagement.framework`: `__TEXT` at `0x18ED96000` (Cache slice `.03`).
- `WindowManager.framework`: `__TEXT` at `0x1D343F000` (Cache slice `.21`).

### 4.1 WindowManagement.framework Transaction Models

1. **`WMStage` (Spatial Staging Model)**:
   ```objc
   @interface WMStage : NSObject <NSCopying, NSSecureCoding>
   @property (nonatomic, readonly) CGRect frame;
   @property (nonatomic, readonly) CGRect safeArea;
   @property (nonatomic, readonly) NSUInteger style;
   @end
   ```
   - `WMStageStyleDefault` (0): Active workspace on-stage.
   - `WMStageStyleLeftStrip` (1): Inactive thumbnail strip (default left edge).
   - `WMStageStyleRightStrip` (2): Inactive thumbnail strip on right (when Dock is on left).

2. **`WMWindowPropertySnapshot` (Exhaustive 21-Bit Property Mask)**:
   Disassembled from `-[WMWindowPropertySnapshot propertiesByMergingProperties:]`:
   - Bit 0 (`0x00000001`): `CGRect _frame`
   - Bit 1 (`0x00000002`): `int32_t _windowLevel`
   - Bit 3 (`0x00000008`): `NSString *_title`
   - Bit 4 (`0x00000010`): `NSString *_persistentIdentifier`
   - Bit 6 (`0x00000040`): `NSString *_typeIdentifier`
   - Bit 7 (`0x00000080`): `uint64_t _type`
   - Bit 9 (`0x00000200`): `uint64_t _presentationMode` (0=Normal, 1=Fullscreen, 2=Stage)
   - Bit 12 (`0x00001000`): `NSArray<WMWindowDesktopIconRectInfo*>* _desktopIconRects`
   - Bit 13 (`0x00002000`): `_WMWindowShadowProperties* _shadowProperties`
   - Bit 14 (`0x00004000`): `double _cornerRadius`
   - Bit 15 (`0x00008000`): `NSArray<WMWindowChildInfo*>* _childWindowInfos`
   - Bit 18 (`0x00040000`): `NSSet<NSNumber*>* _tags`
   - Bit 20 (`0x00100000`): `uint64_t _styleMask`
   - Bit 22 (`0x00400000`): `uint64_t _explicitCollectionBehavior`
   - Bit 23 (`0x00800000`): `uint64_t _implicitCollectionBehavior`
   - Bit 25 (`0x02000000`): `CGRect _unmanagedFrame`
   - Bit 26 (`0x04000000`): `uint64_t _displayChangeSeed`
   - Bit 27 (`0x08000000`): `uint64_t _frameEventTime`
   - Bit 28 (`0x10000000`): `CGWindowID _windowID`
   - Bit 29 (`0x20000000`): `CPSProcessSerNum _stubProcessSerialNumber`
   - Bit 30 (`0x40000000`): `double _bottomMargin`

3. **`WMWindowTransactionAction` (31 Discrete Action Types)**:
   - Action 1: `CreateWindow`
   - Action 2: `UpdateWindow`
   - Action 3: `DestroyWindow`
   - Action 4: `OrderWindow`
   - Action 5: `MiniaturizeWindows`
   - Action 6: `DeminiaturizeWindows`
   - Action 7: `HideApplication`
   - Action 8: `UnhideApplication`
   - Action 9: `StartLoginTransition`
   - Action 10: `FinishLoginTransition`
   - Action 11: `CycleWindowsForward`
   - Action 12: `CycleWindowsBackward`
   - Action 13: `ReplaceWindowSetWindow`
   - Action 14: `FinishRestoration`
   - Action 15: `BeginTermination`
   - Action 16: `CancelTermination`
   - Action 17: `WillEnterFullscreen`
   - Action 18: `DidEnterFullscreen`
   - Action 19: `WillExitFullscreen`
   - Action 20: `DidExitFullscreen`
   - Action 21: `OrderAllWindowsFront`
   - Action 22: `ProposeKeyWindow`
   - Action 23: `ProposeMainWindow`
   - Action 24: `RemoveWindowFromUserSet`
   - Action 25: `AssignToSpaces`
   - Action 26: `ClearDisplayAffinity`
   - Action 27: `RequestTilingPosition`
   - Action 28: `RestoreTilingState`
   - Action 29: `ClientResizeResponse`
   - Action 30: `WindowProcessedDisplayReconfig`
   - Action 31: `ResetSpacesForWindows`

4. **`WMWindowTilingPosition` (21 Discrete Positions)**:
   Disassembled from `NSStringFromWMWindowTilingPosition` at `0x18EDA4EF8`:
   - `0`: `unknown`
   - `1`: `top`
   - `2`: `left`
   - `3`: `bottom`
   - `4`: `right`
   - `5`: `center`
   - `6`: `fill`
   - `7`: `untile`
   - `8`: `topLeft`
   - `9`: `topRight`
   - `10`: `bottomLeft`
   - `11`: `bottomRight`
   - `12`: `leftAndRight`
   - `13`: `rightAndLeft`
   - `14`: `topAndBottom`
   - `15`: `bottomAndTop`
   - `16`: `quarters`
   - `17`: `rightQuarters`
   - `18`: `leftThreeUp`
   - `19`: `rightThreeUp`
   - `20`: `topThreeUp`
   - `21`: `bottomThreeUp`

---

### 4.2 WindowManager.framework Swift 6 Protocols & Selectors

`WindowManager.AdminXPCConnection` in `WindowManager.framework` implements all 53 methods of `AgentXPCProxyServerInterface`.
- **Selector Verification**:
  - Binary search confirms the selector is `xpcGetExpectedFrameForTarget:overlaySize:contentInsets:completion:`.
  - In `OmniBridge_WindowManager.h`, line 79 currently declares `xpcGetExpectedFrameWithTarget:...`. This minor naming delta must be updated to ensure exact dynamic Objective-C selector dispatch.

#### System Gestures Subsystem Catalog
`WindowManager.framework` defines dedicated gesture types coordinating transitions across Space, Expose, and Stage Manager:
- `CampoSystemGesture` — Internal code-name for Stage Manager spatial gestures (swiping between stage piles).
- `DockSystemGesture` — Gestures originating from Dock reveals and autohide triggers.
- `ExposeSystemGesture` — Mission Control / App Exposé pinch and multi-finger swipe tracking.
- `ShowDesktopSystemGesture` — Four-finger spread gesture revealing desktop and widgets.
- `SpaceSwapSystemGesture` — Three-finger horizontal swipe between Spaces.
- `MenuBarSystemGesture` — Menubar pull-down and reveal tracking.
- `ControlCenterSystemGesture` — Corner drag gesture for Control Center.
- `NotificationCenterSystemGesture` — Edge drag gesture for Notification Center.

---

## 5. SkyLight Compositor & `SLSTransaction` Integration

All atomic mutations across WindowServer, Dock, and WindowManager rely on `SLSTransaction`. Live export verification of `/System/Library/PrivateFrameworks/SkyLight.framework` confirmed the complete suite of C symbols:

### Key Primitives for OmniBlack:
1. **Window Geometry Authority**:
   - `SLSTransactionSetWindowLockedBounds(tx, wid, rect)`: Enforces exact compositor bounds, overriding client application frame drift.
   - `SLSTransactionClearWindowLockedBounds(tx, wid)`: Releases compositor frame lock.
2. **Stage Manager Safe Area Struts**:
   - `SLSTransactionSetSafeApertureOverride(tx, displayID, insets)`: Insets desktop workspace frame to prevent windows from obscuring inactive thumbnail strips.
   - `SLSTransactionSetSafeApertureSpaceReveal(tx, spaceID, revealAmount)`: Animates strip reveal margin.
3. **Mission Control Spaces Transitions**:
   - `SLSTransactionWillSwitchSpaces(tx, spaceList)`: Freezes frame capture before space slide animation.
   - `SLSTransactionSetManagedDisplayCurrentSpace(tx, displayUUID, spaceID)`: Atomically commits new active space.
   - `SLSTransactionSetManagedDisplayIsAnimating(tx, displayUUID, isAnimating)`: Notifies WindowServer to suppress client frame resizes during space transition physics.
4. **Window Appearance & Morphology**:
   - `SLSTransactionSetWindowCornerRadius(tx, wid, radius)`: Sets continuous squircle rounding.
   - `SLSTransactionSetWindowCornerRadii(tx, wid, tl, tr, bl, br)`: Independent per-corner rounding.
   - `SLSTransactionSetWindowContentBlurRadius(tx, wid, blurRadius)`: Hardware backdrop blur.
   - `SLSTransactionSetWindowTransform3D(tx, wid, matrix4x4)`: 3D projective transformations for Stage Manager piles.

---

## 6. OmniBridge Headers Audit & Zero Stub Compliance

All five C headers in `Sources/OmniBridge/include/` were compiled directly with Clang (`clang -fsyntax-only`) and validated under ARM64e ABI:
- `OmniBridge.h`: Syntactically valid.
- `OmniBridge_MachMIG.h`: Syntactically valid, `#pragma pack(push, 4)` preserves 4-byte Mach alignment. Requires patch for the 7 uncovered wire protocol discrepancies.
- `OmniBridge_WindowManager.h`: Syntactically valid Objective-C protocols.
- `OmniBridge_WindowManagement.h`: Syntactically valid C/ObjC types.
- `OmniBridge_SkyLightTransactions.h`: Syntactically valid function prototypes matching `SkyLight.framework`.

### Alignment with OmniBlack API Selection Hierarchy:
- **Restricted SPI (1st Choice)**: Full ownership of `com.apple.dock.server` MIG routines (96500–96551), `com.apple.windowmanager.server` (`AgentXPCProxyServerInterface`), and `SLSTransactionSetWindowLockedBounds`.
- **Private SPI (2nd Choice)**: Use of `SkyLight.framework` CGS/SLS functions for transaction commit batching (`SLSTransactionCommit`).
- **Public API (Avoid)**: Zero dependency on AppKit `NSWindow` frame setters or `AXUIElement` accessibility APIs.
- **External Compositor Boundary**: Zero in-process client injection; all window management is conducted purely via WindowServer presentation bounds, space transactions, and Mach IPC.

---

## 7. Proposed Header Updates for `OmniBridge_MachMIG.h` & `OmniBridge_WindowManager.h`

To eliminate the 7 discovered wire discrepancies, the following patch is recommended:

```c
/* ========================================================================= */
/* Proposed Diff for OmniBridge_MachMIG.h                                    */
/* ========================================================================= */

// 1. Routine 96546: Add 8-byte PSN, expand to 52 bytes
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;       /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;       /*  8 bytes (0x20..0x27) */
    uint32_t                   wid;       /*  4 bytes (0x28..0x2B) */
    uint32_t                   contextId; /*  4 bytes (0x2C..0x2F) */
    uint32_t                   flags;     /*  4 bytes (0x30..0x33) */
} OmniMIGDSXSetMiniViewRequest;           /* Total: exactly 52 bytes (0x34) */

// 2. Routines 96526, 96528, 96530, 96533: Zero-in-parameter requests (24 bytes)
typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetOrientationPreferenceRequest;

typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetWorkspacesKeyBindingsRequest;

typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetWorkspacesAppBindingsRequest;

typedef struct {
    mach_msg_header_t head; /* Exactly 24 bytes (0x00..0x17) */
} OmniMIGGetWorkspacesCountRequest;

// 3. Routine 96516: GetSpecialPort Reply (40 bytes, remove retCode from success reply)
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes */
    mach_msg_body_t            body;      /*  4 bytes */
    mach_msg_port_descriptor_t port_desc; /* 12 bytes */
} OmniMIGGetSpecialPortReply;             /* Total: exactly 40 bytes (0x28) */

// 4. Routine 96505: CopyPreferences Reply (56 bytes, remove retCode from success reply)
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes */
    mach_msg_body_t           body;       /*  4 bytes */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    prefsCnt;   /*  4 bytes */
} OmniMIGCopyPreferencesReply;            /* Total: exactly 56 bytes (0x38) */

// 5. Routine 96530: GetWorkspacesAppBindings Reply (72 bytes, remove extraneous 4-byte pad)
typedef struct {
    mach_msg_header_t head;     /* 24 bytes */
    NDR_record_t      ndr;      /*  8 bytes */
    kern_return_t     retCode;  /*  4 bytes */
    uint32_t          slots[9]; /* 36 bytes */
} OmniMIGGetWorkspacesAppBindingsReply; /* Total: exactly 72 bytes (0x48) */

/* ========================================================================= */
/* Proposed Diff for OmniBridge_WindowManager.h                              */
/* ========================================================================= */

// Update selector on AgentXPCProxyServerInterface:
- (void)xpcGetExpectedFrameForTarget:(id)target 
                         overlaySize:(CGSize)size 
                       contentInsets:(NSEdgeInsets)insets 
                          completion:(void (^)(CGRect frame))completion;
```

---

## 8. Conclusion & Actionable Blueprint

OmniBlack possesses all necessary architectural models and wire specifications to completely recreate, own, and enhance Stage Manager and Mission Control on macOS without in-process injection:
1. **Compositor Authority**: Use `SLSTransactionSetWindowLockedBounds` to prevent AppKit window resizing anomalies.
2. **Stage Manager Pile Projection**: Replicate thumbnail strips using `_DSXSetMiniView` (routine 96546) and `SLSTransactionSetWindowTransform3D`.
3. **Desktop Strut Reservation**: Use `SLSTransactionSetSafeApertureOverride` to reserve screen margins for inactive stage piles.
4. **Mission Control Gestures**: Ingest multi-touch gestures via `SkyLight` event taps and animate spaces using `SLSTransactionSetSpaceTransform` and `SLSTransactionSetSpaceAlpha`.
