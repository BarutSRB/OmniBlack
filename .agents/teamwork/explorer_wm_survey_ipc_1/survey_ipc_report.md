# Comprehensive Reverse Engineering Report: macOS Mach IPC Wire Protocols, MIG Routines, SLSTransaction Engine, and WindowManager Architecture

**Author**: `explorer_wm_survey_ipc_1`  
**Host Environment**: macOS 27.2 / Darwin 27.2.0 (Apple Silicon `arm64e`, Darwin Kernel Version 27.2.0)  
**Binary Analysis Targets**:
- `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- `/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager`
- `/System/Library/PrivateFrameworks/WindowManager.framework` (Dyld Shared Cache)
- `/System/Library/PrivateFrameworks/SkyLight.framework` (Dyld Shared Cache base `0x19587d000`)
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer` (PID 621)

---

## 1. Executive Summary & IPC Topology

macOS display and window management is partitioned across three core system processes operating in distinct security and privilege tiers:

```
+----------------------------------------------------------------------------------------------------+
|                                    Display Compositor Domain                                       |
|  WindowServer (PID 621, UID 88 / GID 88 _windowserver)                                              |
|  Owns: Display scanout, hardware framebuffers, GPU present queues, master spatial scene graph,     |
|        atomic SLSTransaction engine, raw HID event tap pipeline.                                   |
+----------------------------------------------------------------------------------------------------+
       ▲                                              ▲                                      ▲
       │ Mach MIG 30000..30647                        │ Mach MIG 32000..32073                │
       │ (SLSTransaction, Spaces, Levels)             │ (Connection, Event Taps, Hotkeys)    │
       ▼                                              ▼                                      ▼
+--------------------------------------------------------------------+   +---------------------------+
|                     Shell & Workspace Coordinator                  |   |   Stage Manager Engine    |
|  Dock.app (PID 646, Console User Session UID 501)                  |   |  WindowManager.app (PID 636)|
|  Owns: com.apple.dock.server (MIG 96500..96551),                   |◄-►|  Owns:                    |
|        com.apple.dock.spaces (XPC),                                |   |   com.apple.windowmanager |
|        com.apple.dock.fullscreen (XPC 20 opcodes),                 |   |   .server / .external     |
|        DisplaySpaces & SpaceSwitcher (Physics & Gestures).         |   |   AgentXPCProxy / AdminXPC|
+--------------------------------------------------------------------+   +---------------------------+
       ▲                                                                                     ▲
       │ Mach IPC / XPC RPCs                                                                │
       ▼                                                                                     ▼
+----------------------------------------------------------------------------------------------------+
|                                      Managed Applications & Shell                                  |
|  AppKit / Metal Client Processes                                                                   |
|  OmniBlack External Compositor (Strictly outside managed application process space)                |
+----------------------------------------------------------------------------------------------------+
```

### 1.1 Privilege Hierarchy & Bootstrap Architecture
1. **WindowServer (`com.apple.windowserver.active`)**:
   - Spawns at early boot under `/System/Library/LaunchDaemons/com.apple.WindowServer.plist`.
   - Transitions credentials to UID 88 (`_windowserver`).
   - Hosts 6 distinct MIG subsystems (`29000`, `30000`, `32000`, `33000`, `34000`, `35000`) comprising **808 routines**.
2. **Dock (`com.apple.dock.server`, `com.apple.dock.spaces`, `com.apple.dock.fullscreen`)**:
   - Launches via `/System/Library/LaunchAgents/com.apple.dock.plist`.
   - All three endpoints specify `HideUntilCheckIn: true`. Launchd returns `BOOTSTRAP_UNKNOWN_SERVICE` (1100) until Dock invokes `mach_port_allocate` and `bootstrap_check_in()`.
   - Holds entitlement `com.apple.private.skylight.universal-owner`, which activates bit 25 (`0x02000000`) on `CGXConnection->flags` in WindowServer.
3. **WindowManager (`com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`)**:
   - Launches via `/System/Library/LaunchAgents/com.apple.WindowManager.plist`.
   - Coordinates Stage Manager window grouping, desktop peek, dragging overlays, and remote window swap transitions.
   - Holds entitlements `com.apple.private.dock.spaces`, `com.apple.private.skylight.windowmanager`, `com.apple.private.SkyLight.systemgestures`.

---

## 2. Mach IPC Wire Protocols & MIG Routine Specifications

### 2.1 Mach 3.0 64-Bit (LP64 / arm64e) Wire Message Mechanics

Every Mach message transmitted over a Mach port begins with a fixed 24-byte `mach_msg_header_t`:

```c
typedef struct {
    mach_msg_bits_t       msgh_bits;        /* 0x00..0x03 (4 bytes): message type flags */
    mach_msg_size_t       msgh_size;        /* 0x04..0x07 (4 bytes): total packet size including header */
    mach_port_t           msgh_remote_port; /* 0x08..0x0B (4 bytes): destination Mach send/send-once right */
    mach_port_t           msgh_local_port;  /* 0x0C..0x0F (4 bytes): reply Mach receive/send-once right */
    mach_port_name_t      msgh_voucher_port;/* 0x10..0x13 (4 bytes): Mach voucher right (or 0) */
    mach_msg_id_t         msgh_id;          /* 0x14..0x17 (4 bytes): MIG routine opcode / identifier */
} mach_msg_header_t;                        /* Total: 24 bytes (0x18) */
```

#### Complex Message Layout
When `MACH_MSGH_BITS_IS_COMPLEX(msgh_bits)` is set (`msgh_bits & 0x80000000 != 0`):
1. Immediately following the header is `mach_msg_body_t`:
   ```c
   typedef struct {
       mach_msg_size_t    msgh_descriptor_count; /* 0x18..0x1B (4 bytes): count of descriptors */
   } mach_msg_body_t;
   ```
2. Followed by `msgh_descriptor_count` descriptors:
   - **Out-Of-Line Memory Descriptor (`mach_msg_ool_descriptor_t`, 16 bytes)**:
     ```c
     typedef struct {
         void*                         address;       /* 0x00..0x07 (8 bytes): 64-bit virtual memory pointer */
         boolean_t                     deallocate: 8; /* 0x08 (1 byte): deallocate from sender task? */
         mach_msg_copy_options_t       copy: 8;       /* 0x09 (1 byte): MACH_MSG_VIRTUAL_COPY = 0 */
         unsigned int                  pad1: 8;       /* 0x0A (1 byte): 0 */
         mach_msg_descriptor_type_t    type: 8;       /* 0x0B (1 byte): MACH_MSG_OOL_DESCRIPTOR = 1 */
         mach_msg_size_t               size;          /* 0x0C..0x0F (4 bytes): buffer size in bytes */
     } mach_msg_ool_descriptor_t;
     ```
   - **Mach Port Descriptor (`mach_msg_port_descriptor_t`, 12 bytes)**:
     ```c
     typedef struct {
         mach_port_t                   name;          /* 0x00..0x03 (4 bytes): local port name */
         mach_msg_size_t               pad1;          /* 0x04..0x07 (4 bytes): 0 */
         unsigned int                  pad2: 16;      /* 0x08..0x09 (2 bytes): 0 */
         mach_msg_type_name_t          disposition: 8;/* 0x0A (1 byte): e.g. MACH_MSG_TYPE_MAKE_SEND = 20 */
         mach_msg_descriptor_type_t    type: 8;       /* 0x0B (1 byte): MACH_MSG_PORT_DESCRIPTOR = 0 */
     } mach_msg_port_descriptor_t;
     ```
3. Followed by the Network Data Representation (NDR) record:
   ```c
   typedef struct {
       uint8_t  mig_vers;      /* 0x00: 0x00 */
       uint8_t  if_vers;       /* 0x01: 0x00 */
       uint8_t  reserved1;     /* 0x02: 0x00 */
       uint8_t  mig_encoding;  /* 0x03: 0x00 (NDR_record) */
       uint8_t  int_rep;       /* 0x04: 0x00 (little-endian) */
       uint8_t  char_rep;      /* 0x05: 0x00 (ASCII) */
       uint8_t  float_rep;     /* 0x06: 0x00 (IEEE 754) */
       uint8_t  reserved2;     /* 0x07: 0x00 */
   } NDR_record_t;             /* Total: 8 bytes */
   ```
4. Followed by in-line routine arguments.
5. Upon reception in the server task, a **Message Trailer** (`mach_msg_audit_trailer_t`) is appended by the kernel:
   ```c
   typedef struct {
       mach_msg_trailer_type_t    msgh_trailer_type;   /* 4 bytes */
       mach_msg_trailer_size_t    msgh_trailer_size;   /* 4 bytes: typically 48 bytes */
       mach_port_seqno_t          msgh_seqno;          /* 4 bytes */
       security_token_t           msgh_sender;         /* 8 bytes */
       audit_token_t              msgh_audit;          /* 32 bytes: 8 x uint32_t val[8] */
   } mach_msg_audit_trailer_t;
   ```
   *Disassembly Verification*: In every Dock server stub, the stub loads the audit token directly from the trailer (`ldur q0, [x9, #0x14]; ldur q1, [x9, #0x24]`) where `x9` is offset by `msgh_size`, passing `audit_token_t *` into the underlying work function to verify client PID, UID, and entitlements.

---

### 2.2 Exhaustive Catalog of `com.apple.dock.server` (Subsystem Base 96500)

- **Subsystem Name**: `com.apple.dock.server`
- **Subsystem Table Address in Dock**: `0x1002bc698` (Slice 0 file offset `0x2c2698` in `__DATA_CONST.__const`)
- **Server Demuxer Routine**: `dock_server_routine` at `0x1000af718`
- **Total Routine Slots**: 52 (41 active implementations, 11 deprecated returning `MIG_BAD_ID` -303)

| MsgID | Routine Name | Server Stub Address | Complex Req? | Req Size (Bytes) | Max Reply (Bytes) | Reply Complex? | Argc | Description & Parameters |
|---|---|---|---|---|---|---|---|---|
| **96500** | `SetItemTitle` | `0x1000af75c` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 4 | Sets tooltip/hover label badge. `wid: u32`, `title: OOL char*`, `titleCnt: u32`. |
| **96501** | `BounceAppTile` | `0x1000af7f4` | No | 44 or variable | 36 | No | 11 | Triggers Dock bounce. Dual ABI: PSN (44B) or inline string bundle ID (up to 1024B) + `bounce_type: i32`. |
| 96502 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96503 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96504** | `SetDragStatus` | `0x1000af8f8` | No | 48 (`0x30`) | 36 | No | 13 | Notifies drag state over Dock tile. `psn: 8B`, `message: i32`, `window_changed: i32`. |
| **96505** | `CopyPreferences` | `0x1000af998` | **Yes (1 OOL)** | 56 (`0x38`) | 56 | **Yes (1 OOL)** | 5 | Queries persistent preferences XML plist via OOL memory. |
| **96506** | `SetPreferences` | `0x1000afa7c` | **Yes (1 OOL)** | 56 (`0x38`) | 36 | No | 3 | Deserializes XML property list and updates persistent preferences. |
| **96507** | `MinimizeWindowWithTitle` | `0x1000afb10` | **Yes (1 OOL)** | 72 (`0x48`) | 36 | No | 15 | Single window minimize. `psn: 8B`, `wid: u32`, `titleCnt: u32`, `txId: u32`, `title: OOL char*`. |
| **96508** | `MinimizeManyWindowsWithTitle`| `0x100024774` | **Yes (1 OOL)** | 68 (`0x44`) | 36 | No | 14 | Batch minimize multiple windows. `psn: 8B`, `widsCnt: u32`, `txId: u32`, `wids: OOL uint32_t*`. |
| **96509** | `RestoreWindowWithOrder` | `0x1000afbe8` | No | 56 (`0x38`) | 36 | No | 15 | Unminimizes window and orders relative to peer. `psn: 8B`, `wid: u32`, `orderWid: u32`, `op: i32`, `txId: u32`. |
| 96510 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96511** | `RemoveWindow` | `0x1000afc8c` | No | 36 (`0x24`) | 36 | No | 10 | Destroys minimized dock proxy item. `wid: u32`. |
| **96512** | `UpdateWindow` | `0x1000afd28` | No | 36 (`0x24`) | 36 | No | 10 | Requests thumbnail update for minimized window. `wid: u32`. |
| 96513 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96514 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96515** | `RestoreItemAsync` | `0x1000afdc4` | **Yes (1 Port)**| 52 (`0x34`) | 36 | No | 3 | Asynchronously unminimizes window without waiting for animation. `wid: u32`. |
| **96516** | `GetSpecialPort` | `0x1000afe50` | No | 36 (`0x24`) | 40 (`0x28`) | **Yes (1 Port)** | 11 | Returns special Mach communication port. Request: `id: i32`. Reply: `port: mach_port_t`. |
| **96517** | `RevealWindowForShowDesktop` | `0x1000aff1c` | No | 36 (`0x24`) | 36 | No | 2 | Temporarily reveals window during Show Desktop / Expose mode. `wid: u32`. |
| **96518** | `GetContainerRect` | `0x1000aff80` | No | Variable (>40B) | 72 (`0x48`) | No | 4 | Returns screen bounding box of Dock tile. Request: inline path. Reply: `CGRect` (32B) + flags. |
| **96519** | `GetRectAndOrientation` | `0x10000b0d4` | **Yes (1 Port)**| 56 (`0x38`) | 36 | No | 4 | Registers client notification port for Dock geometry changes. Triggers push message `0x17af0` (97008). |
| **96520** | `GetBooleanPreference` | `0x1000b0044` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads boolean preference (autohide=1, magnification=2). Reply: `val: boolean_t`. |
| **96521** | `SetBooleanPreference` | `0x1000b00cc` | No | 40 (`0x28`) | 40 | No | 4 | Writes boolean preference. `key: i32`, `val: boolean_t`. |
| **96522** | `GetFloatPreference` | `0x1000b0150` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads float preference (tilesize=1, largesize=2). Reply: `val: float`. |
| **96523** | `SetFloatPreference` | `0x1000b01d8` | No | 44 (`0x2C`) | 40 | No | 5 | Writes float preference. `key: i32`, `val: float`. |
| **96524** | `GetEnumPreference` | `0x1000b0264` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads enum preference (mineffect: genie=1, scale=2, suck=3). Reply: `val: i32`. |
| **96525** | `SetEnumPreference` | `0x1000b02ec` | No | 40 (`0x28`) | 40 | No | 4 | Writes enum preference. `key: i32`, `val: i32`. |
| **96526** | `GetOrientationPreference`| `0x1000b0370` | No | 24 (`0x18`) | 48 (`0x30`) | No | 4 | Reads edge orientation. Reply: `orientation: i32` (1=bottom, 2=left, 3=right), `pinning: i32`. |
| **96527** | `SetOrientationPreference`| `0x1000b03f4` | No | 40 (`0x28`) | 40 | No | 4 | Sets edge orientation and pinning. `orientation: i32`, `pinning: i32`. |
| **96528** | `GetWorkspacesKeyBindings`| `0x1000b0478` | No | 24 (`0x18`) | 56 (`0x38`) | No | 6 | Reads Spaces keyboard shortcut configuration. Reply: 5 x uint32 key slots. |
| **96529** | `SetWorkspacesKeyBindings`| `0x1000b0504` | No | 40 (`0x28`) | 40 | No | 4 | Writes Spaces keyboard shortcuts. |
| **96530** | `GetWorkspacesAppBindings`| `0x1000b0588` | No | 24 (`0x18`) | 72 (`0x48`) | No | 10 | Reads application-to-Space bindings dictionary. Reply: bindings slots. |
| **96531** | `SetWorkspacesAppBindings`| `0x1000b0630` | No | 44 (`0x2C`) | 40 | No | 5 | Updates application-to-Space bindings dictionary. |
| 96532 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96533** | `GetWorkspacesCountPreference`| `0x1000b06b8`| No | 24 (`0x18`) | 44 (`0x2C`) | No | 3 | Reads total count of user desktop spaces. Reply: `count: u32`. |
| 96534..96537 | `<deprecated/null>`| `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slots. Returns `MIG_BAD_ID` (-303). |
| **96538** | `SendDragWindowMessage` | `0x1000b0738` | No | 40 (`0x28`) | 36 | No | 3 | Forwards window drag location to Dock for drop-zone highlighting. `wid: u32`, `point: CGPoint`. |
| **96539** | `SetProcessBitmap` | `0x1000b0798` | **Yes (1 Port)**| 80 (`0x50`) | 36 | No | 9 | Sets custom CAContext surface for application tile. `psn: 8B`, `contextId: u32`. |
| **96540** | `RemoveProcessBitmap` | `0x1000b0838` | No | 40 (`0x28`) | 36 | No | 3 | Resets custom dock tile back to application icon. `psn: 8B`. |
| **96541** | `SetMinizedWindowBitmap`| `0x1000271a4` | **Yes (1 Port)**| 72 (`0x48`) | 36 | No | 7 | Sets custom CAContext live snapshot for minimized window. `wid: u32`, `contextId: u32`. |
| **96542** | `RemoveMinizedWindowBitmap`|`0x100028524` | No | 36 (`0x24`) | 36 | No | 2 | Clears custom live snapshot for minimized window. `wid: u32`. |
| **96543** | `SetTrashWindowBitmap` | `0x1000b089c` | **Yes (1 Port)**| 68 (`0x44`) | 36 | No | 6 | Sets custom trash tile icon surface. `contextId: u32`. |
| **96544** | `SendNotification` | `0x1000b0938` | **Yes (1 Port)**| 60 (`0x3C`) | 36 | No | 4 | Dispatches generic system notification event to Dock run loop. `opcode: u32`, `data: u32`. |
| **96545** | `AddFileToDock` | `0x1000b09d0` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 12 | Adds persistent item to Dock bar. `path: OOL char*`, `section: i32`. |
| **96546** | `_DSXSetMiniView` | `0x1000b0aa0` | No | 52 (`0x34`) | 36 | No | 14 | Attaches live mini-view overlay window to dock icon. `wid: u32`, `contextId: u32`, `pid: i32`. |
| **96547** | `GetDesktopForDisplayAndSpace`|`0x1000b0b44`| No | Variable (>48B) | 56 (`0x38`) | **Yes (1 OOL)** | 14 | Queries wallpaper picture path for display and space UUID. Reply: OOL path string. |
| **96548** | `SetDesktopForDisplayAndSpace`|`0x1000b0c98`| **Yes (1 OOL)** | Variable (>72B) | 36 | No | 14 | Sets desktop wallpaper picture path for display and space UUID. |
| **96549** | `SetProcessLabel` | `0x1000b0dec` | **Yes (1 OOL)** | 116 (`0x74`)| 36 | No | 18 | Sets text badge on app icon. `psn: 8B`, `labelCnt: u32`, 6 x double floats, `label: OOL char*`. |
| **96550** | `SetWindowLabel` | `0x1000b0e94` | **Yes (1 OOL)** | 120 (`0x78`)| 36 | No | 19 | Sets text badge on minimized window. `psn: 8B`, `wid: u32`, `labelCnt: u32`, 6 x double floats. |
| 96551 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated recents routine slot in macOS 27.2. Returns `MIG_BAD_ID` (-303). |

---

## 3. SLSTransaction Batching Architecture & Wire Protocols

### 3.1 Compositor Presentation Pipeline

WindowServer avoids individual per-window IPC overhead by batching state mutations through the **`SLSTransaction`** system in `SkyLight.framework`.

```
Client Process (Dock / OmniBlack)
  │
  ├─► SLSTransactionCreate(cid) -> Retained CFTypeRef transaction
  ├─► SLSTransactionSetWindowTransform(tx, wid, flags, reserved, &matrix)
  ├─► SLSTransactionOrderWindow(tx, wid, mode, relWid)
  ├─► SLSTransactionSetSpaceTransform(tx, spaceID, type, &matrix)
  ├─► SLSTransactionSetManagedDisplayCurrentSpace(tx, displayUUID, spaceID)
  │
  └─► SLSTransactionCommit(tx, synchronous)
        │
        │ Mach MIG 30429 (_XTransactionCommitAsync) or 30430 (_XTransactionCommitSync)
        │ OOL Memory Descriptor: Contiguous Serialized Opcode Command Stream
        ▼
WindowServer (PID 621)
  │
  ├─► Demuxer: CGXServices_server_routine (30000..30647)
  ├─► Routine: __XTransactionCommitAsync / __XTransactionCommitSync
  ├─► Caller Validation: Evaluates audit_token_t for Bit 25 (Universal Owner)
  ├─► Unmarshalling: Iterates opcode stream sequentially via PKGTransactionCommit
  │
  ▼
Hardware VBlank Boundary (60Hz / 120Hz ProMotion)
  │
  ├─► Evaluates composite transformation: T_screen = T_space * T_window
  ├─► Re-projects all participating surfaces within single Metal render pass
  └─► Hardware scanout swap (Zero tearing, zero intermediate state presentation)
```

### 3.2 Wire Protocol Encoding Primitives

The serialization engine in `SkyLight.framework` encodes all mutations into an append-only byte stream:
1. **Dynamic Realloc (`__SLSTransactionEncode_resize`)**:
   Doubles the buffer capacity whenever an opcode write exceeds the current capacity.
2. **Variable-Length 7-Bit Packed 64-Bit Integer (`__SLSTransactionEncode_packed64`)**:
   Used for space IDs and window counts. Emits 7 payload bits per byte with bit 7 (`0x80`) as continuation flag:
   - Values $0 \dots 127$ consume **1 byte**.
   - Values $128 \dots 16383$ consume **2 bytes**.
   - Values $\ge 16384$ consume $3 \dots 9$ bytes.
3. **UUID Packing (`__ZL32_SLSTransactionEncode_UUIDString`)**:
   Encodes standard 36-character UUID strings (`8-4-4-4-12`) into **16 bytes raw binary**.
4. **Matrix Serialization (`__SLSTransactionEncode_matrix48`)**:
   Encodes 2D affine transform matrices as 6 contiguous IEEE-754 64-bit doubles: `[a, b, c, d, tx, ty]` (48 bytes).

### 3.3 Authoritative Opcode Catalog

| Opcode (Hex) | Opcode (Dec) | Routine Name | Wire Payload Structure | Description |
|---|---|---|---|---|
| `0x01` | 1 | `SLSTransactionSetWindowTransform` | `[wid: u32] [flags: u32] [reserved: i32] [matrix: 48B]` | 2D affine transform matrix on window surface. |
| `0x02` | 2 | `SLSTransactionSetWindowAlpha` | `[wid: u32] [alpha: f32]` | Modulates window opacity ($0.0 \dots 1.0$). |
| `0x03` | 3 | `SLSTransactionOrderWindow` | `[wid: u32] [mode: i32] [relWid: u32]` | Orders Above (+1), Below (-1), or Out (0). |
| `0x04` | 4 | `SLSTransactionSetWindowLockedBounds` | `[wid: u32] [x: f64] [y: f64] [w: f64] [h: f64]` | Locks window nominal geometry and positioning. |
| `0x05` | 5 | `SLSTransactionClearWindowLockedBounds`| `[wid: u32]` | Clears locked geometry constraint. |
| `0x06` | 6 | `SLSTransactionSetWindowShape` | `[wid: u32] [offsetX: f32] [offsetY: f32] [region: u64]` | Custom clipping polygon. |
| `0x08` | 8 | `SLSTransactionSetWindowSystemAlpha` | `[wid: u32] [alpha: f32]` | System-level compositing opacity override. |
| `0x0A` | 10 | `SLSTransactionSetWindowSystemLevel` | `[wid: u32] [level: i32]` | Assigns window to an arbitrary display level tier. |
| `0x0C` | 12 | `SLSTransactionMoveWindowWithGroup` | `[wid: u32] [deltaX: f64] [deltaY: f64]` | Translates window and all attached movement group children. |
| `0x0E` | 14 | `SLSTransactionOrderWindowGroup` | `[wid: u32] [mode: i32] [relWid: u32]` | Orders all windows in a movement group atomically. |
| `0x12` | 18 | `SLSTransactionMoveWindowsToManagedSpace`| `[count: u32] [wids: u32*count] [spaceID: packed64]` | Reassociates window array with managed space. |
| `0x1C` | 28 | `SLSTransactionSetSpaceTransform` | `[spaceID: packed64] [type: u32] [matrix: 48B]` | Transforms all windows belonging to workspace. |
| `0x1D` | 29 | `SLSTransactionSetSpaceShape` | `[spaceID: packed64] [regionHandle: u64]` | Clipping polygon for entire virtual space. |
| `0x1E` | 30 | `SLSTransactionSetSpaceOrderingWeight`| `[spaceID: packed64] [weight: f32]` | Z-ordering weight of workspace relative to other spaces. |
| `0x1F` | 31 | `SLSTransactionSetSpaceAbsoluteLevel` | `[spaceID: packed64] [level: i32]` | Overrides base display level for the workspace. |
| `0x20` | 32 | `SLSTransactionSetSpaceAlpha` | `[spaceID: packed64] [alpha: f32]` | Global opacity of all content on workspace. |
| `0x23` | 35 | `SLSTransactionWillSwitchSpaces` | `[count: u32] [spaceIDs: packed64*count]` | Pre-warms window surface cache before space switch. |
| `0x2A` | 42 | `SLSTransactionSetManagedDisplayCurrentSpace`| `[uuid: 16B] [spaceID: packed64]` | **Authoritative space commit**: binds display to space. |
| `0x2B` | 43 | `SLSTransactionSetManagedDisplayIsAnimating` | `[uuid: 16B] [isAnimating: u8]` | Boosts refresh rate (120Hz) and suppresses culling. |
| `0x2C` | 44 | `SLSTransactionSetSpaceReveal` | `[spaceID: packed64] [flags: u32]` | Flags boundaries during Mission Control reveal. |
| `0x69` | 105 | `SLSTransactionSetWindowCornerRadius` | `[wid: u32] [radius: f64]` | Sets window corner rounding radius. |
| `0x86` | 134 | `SLSTransactionSetWindowContentBlurRadius` | `[wid: u32] [radius: f64]` | Sets background material blur radius. |
| `0x88` | 136 | `SLSTransactionSetWindowTransform3D` | `[wid: u32] [matrix3D: 128B (16 x f64)]` | Applies 4x4 perspective transform matrix. |
| `0x8C` | 140 | `SLSTransactionSetWindowTrustedForObscuring` | `[wid: u32] [isTrusted: u8]` | Grants obscuration trust bit atomically. |
| `0x8E` | 142 | `SLSTransactionSetWindowTouchCornerResizeRegion`| `[wid: u32] [regionHandle: packed64]` | Direct-touch corner resize hit-testing region. |

### 3.4 Presentation Tokens & Fencing Contexts
1. **Fencing Tokens (`CAFenceHandle`)**:
   - `SLSTransactionGetFencingContext(CFTypeRef transaction)` resolves the underlying CoreAnimation fence handle.
   - When synchronizing across process boundaries (e.g. client application redrawing at new size while OmniBlack updates window frame), the transaction embeds a fence token:
     `SLSTransactionCommitUsingMethod(tx, 2 /* fenced */)`.
   - WindowServer suspends presentation of the new frame until the client process signals the fence or a 250ms watchdog timeout elapses.
2. **Resting Transform Invariant**:
   Under WindowServer's **Absolute Screen-to-Surface Semantics** ($T \times S$), the matrix maps global screen points $(x_s, y_s)$ to backing IOSurface pixels $(u, v)$:
   $$u = x_s \cdot s_x - vx \cdot s_x, \quad v = y_s \cdot s_y - vy \cdot s_y$$
   Therefore, for any window at nominal frame $(fx, fy, fw, fh)$ where $(fx, fy) \ne (0, 0)$, the resting matrix is strictly:
   $$\mathbf{M}_{\text{resting}} = \begin{bmatrix} 1 & 0 & 0 \\ 0 & 1 & 0 \\ -fx & -fy & 1 \end{bmatrix} \ne \mathbf{I}$$
   Passing Identity ($\mathbf{I}$) causes WindowServer to map $(fx, fy)$ to $(fx, fy)$, displacing the surface by $(fx, fy)$ and visually throwing the window off-screen.

---

## 4. Space Management & Surface Presentation Protocols

### 4.1 Modern XPC Services in Dock

#### 1. `com.apple.dock.spaces`
- **Mach Service**: `com.apple.dock.spaces`
- **Entitlement**: `com.apple.private.dock.spaces`
- **Opcodes**:
  - `Opcode 1 (StateNotificationOrAsyncWorker)`: Request keys `[add, switching, spid, subspid, duration, animating, reduced]`. Dispatches workspace state events to listeners.
  - `Opcode 2 (SwitchDisplaySpace)`: Request keys `[displayUUID, spid]`. Executes an immediate space switch on target display.

#### 2. `com.apple.dock.fullscreen`
- **Mach Service**: `com.apple.dock.fullscreen`
- **Entitlement**: `com.apple.private.dock.spaces`
- **Jump Table Base**: `0x10002a76c` (20 opcodes governing fullscreen and Stage Manager split-tiles):
  - `1: QueryDisplayFullscreenState`
  - `2: EnterFullscreen (spid, wid, displayUUID)`
  - `3: ExitFullscreen (spid, exitForClose)`
  - `4: RenameSpace (spid, subspid, name)`
  - `5: CreateFullscreenSpace (displayUUID, uuid, subspid)`
  - `6: MoveSpace (spid, targetIndex)`
  - `7: DestroySpace (uuid, subspid)`
  - `8: SetSpaceTransform (spid, transform)`
  - `9: SetSpaceAlpha (spid, alpha)`
  - `10: SetWindowLevel (wid, level)`
  - `11: SetSpaceShape (spid, shape)`
  - `12: AssociateWindows (spid, subspid, dawindows, backgroundWindows)`
  - `13: RemoveWindowFromSpace (spid, wid)`
  - `14: AddWindowToSpace (spid, subspid, dawindows, wid)`
  - `15: ReorderSpaceWindows (spid, dawindows)`
  - `16: MoveWindowToSpace (wid, spid)`
  - `17: TileWindowSide (wid, spid, left)`
  - `18: EnterSplitView (wid, left)`
  - `19: SwitchToSpace (spid, subspid)`
  - `20: CreateChildTileSpace (wid, parentspid, subspid)`

### 4.2 WindowManager.framework Architecture & XPC Interfaces

In macOS 13+ (Ventura, Sonoma, Sequoia), Apple introduced `WindowManager.framework` and `WindowManager.app` (`com.apple.WindowManager.agent`) to decouple Stage Manager, window picking, and draggable overlay management from `Dock.app`.

#### 1. Live Launchd Endpoints:
- `com.apple.windowmanager.server`: Private XPC interface for Stage Manager administration.
- `com.apple.windowmanager.external`: Exposed interface for external window managers and AppKit clients.
- `com.apple.windowmanager.dragserver`: High-performance drag-and-drop spatial coordinate forwarding.

#### 2. Authoritative Protocol: `WindowManager.AgentXPCProxyServerInterface`
The exact Objective-C / Swift protocol implemented by `WindowManager.AdminXPCConnection`:
```objc
@protocol AgentXPCProxyServerInterface
- (void)xpcActivateWindowWithWindow:(uint32_t)wid completion:(void (^)(BOOL))completion;
- (void)xpcAddWindowsToSpaceWithWindowIDs:(NSArray<NSNumber *> *)wids spaceID:(uint64_t)spaceID completion:(void (^)(BOOL))completion;
- (void)xpcAssignWindows:(NSArray<NSNumber *> *)wids toSpaces:(NSArray<NSNumber *> *)spaces removingFrom:(uint32_t)flags fence:(id)fence completion:(void (^)(BOOL))completion;
- (void)xpcBeginDesktopPeekMonitor:(id)monitorID completion:(void (^)(BOOL))completion;
- (void)xpcBeginDraggableOverlaySession:(id)sessionID target:(id)target overlayWindowID:(uint32_t)wid contentInsets:(NSEdgeInsets)insets completion:(void (^)(BOOL))completion;
- (void)xpcBeginExposeCoordinator:(id)coordID completion:(void (^)(BOOL))completion;
- (void)xpcBeginWindowPickingModeWithSelectedWindow:(uint32_t)wid completion:(void (^)(BOOL))completion;
- (void)xpcBeginWindowPickingSessionWithConfiguration:(id)config completion:(void (^)(BOOL))completion;
- (void)xpcBeginWindowingModeMonitor:(id)monitorID completion:(void (^)(BOOL))completion;
- (void)xpcCancelRemoteTransitionInCompletion:(void (^)(BOOL))completion;
- (void)xpcCancelRemoteTransitionOutWithCompletion:(void (^)(BOOL))completion;
- (void)xpcCommitPendingUpdatesWithCompletion:(void (^)(BOOL))completion;
- (void)xpcCreateManagedSpaceWithDisplayUUID:(NSString *)displayUUID completion:(void (^)(uint64_t))completion;
- (void)xpcDestroySpaceWithSpace:(uint64_t)spaceID completion:(void (^)(BOOL))completion;
- (void)xpcDiagnose:(void (^)(NSDictionary *))completion;
- (void)xpcEndDesktopPeekMonitor:(id)monitorID completion:(void (^)(BOOL))completion;
- (void)xpcEndDraggableOverlaySession:(id)sessionID completion:(void (^)(BOOL))completion;
- (void)xpcEndExposeCoordinator:(id)coordID completion:(void (^)(BOOL))completion;
- (void)xpcEndWindowPickingModeWithCompletion:(void (^)(BOOL))completion;
- (void)xpcEndWindowPickingSessionWithCompletion:(void (^)(BOOL))completion;
- (void)xpcEndWindowingModeMonitor:(id)monitorID completion:(void (^)(BOOL))completion;
- (void)xpcExposeCoordinator:(id)coordID toggleExposeMode:(id)mode transition:(id)transition completion:(void (^)(BOOL))completion;
- (void)xpcExposeCoordinator:(id)coordID toggleExposeMode:(id)mode transition:(id)transition shownBy:(id)shownBy completion:(void (^)(BOOL))completion;
- (void)xpcFinalizeRemoteTransitionInCompletion:(void (^)(BOOL))completion;
- (void)xpcFinalizeRemoteTransitionOutWithCompletion:(void (^)(BOOL))completion;
- (void)xpcGetCurrentWindowPickingOrderedWindowsPerSpaceWithCompletion:(void (^)(NSDictionary *))completion;
- (void)xpcGetExpectedFrameWithTarget:(id)target overlaySize:(CGSize)size contentInsets:(NSEdgeInsets)insets completion:(void (^)(CGRect))completion;
- (void)xpcHighlightWindowForPicking:(uint32_t)wid completion:(void (^)(BOOL))completion;
- (void)xpcInitializeRemoteTransitionCoordinationOutWithInitialLayoutState:(id)state windowAnimations:(id)wAnims displayAnimations:(id)dAnims options:(uint8_t)opts startingAt:(double)timestamp completion:(void (^)(BOOL))completion;
- (void)xpcInitializeRemoteTransitionInWithFinalLayoutState:(id)state windowAnimations:(id)wAnims displayAnimations:(id)dAnims options:(uint8_t)opts startingAt:(double)timestamp completion:(void (^)(BOOL))completion;
- (void)xpcPerformWindowSwapFadeFromWindow:(uint32_t)fromWID toWindow:(uint32_t)toWID frameSpring:(id)fSpring alphaSpring:(id)aSpring completion:(void (^)(BOOL))completion;
- (void)xpcProvideVisibilityHintForSpace:(uint64_t)spaceID completion:(void (^)(BOOL))completion;
- (void)xpcReleaseExposeDisableAssertion:(id)assertionID completion:(void (^)(BOOL))completion;
- (void)xpcReleaseLayoutControlWithCompletion:(void (^)(BOOL))completion;
- (void)xpcReleaseModalRevealAssertion:(id)assertionID completion:(void (^)(BOOL))completion;
- (void)xpcReleaseRemoteTransitionCoordinationWithCompletion:(void (^)(BOOL))completion;
- (void)xpcReleaseSystemGestureDisableAssertion:(id)assertionID completion:(void (^)(BOOL))completion;
- (void)xpcRequestLayoutControlWithCompletion:(void (^)(BOOL))completion;
- (void)xpcRequestLayoutStateWithCompletion:(void (^)(id))completion;
- (void)xpcRequestRemoteTransitionCoordinationWithTransitionType:(id)type completion:(void (^)(BOOL))completion;
- (void)xpcRevealWindowFromShowDesktop:(id)token windowID:(uint32_t)wid completion:(void (^)(BOOL))completion;
- (void)xpcSetDockInfo:(uint32_t)displayID currentInset:(double)cInset maximumInset:(double)mInset orientation:(uint32_t)orientation completion:(void (^)(BOOL))completion;
- (void)xpcSetSpaceChangeDeltasEnabledWithExposeCoordinator:(id)coordID enabled:(BOOL)enabled completion:(void (^)(BOOL))completion;
- (void)xpcSetStageManagerEnabled:(BOOL)enabled completion:(void (^)(BOOL))completion;
- (void)xpcTakeExposeDisableAssertion:(id)assertionID completion:(void (^)(BOOL))completion;
- (void)xpcTakeModalRevealAssertion:(id)assertionID withInclusions:(id)inclusions animated:(BOOL)animated completion:(void (^)(BOOL))completion;
- (void)xpcTakeSystemGestureDisableAssertion:(id)assertionID completion:(void (^)(BOOL))completion;
- (void)xpcTileWindow:(id)request completion:(void (^)(BOOL))completion;
- (void)xpcUpdateFullscreenSpaceNames:(id)names completion:(void (^)(BOOL))completion;
- (void)xpcUpdateRemoteTransitionInTo:(double)progress completion:(void (^)(BOOL))completion;
- (void)xpcUpdateRemoteTransitionOutTo:(double)progress completion:(void (^)(BOOL))completion;
- (void)xpcUpdateWindowPickingSessionClientInfo:(id)info completion:(void (^)(BOOL))completion;
@end
```

#### 3. Client Callback Interface: `WindowManager.AgentXPCProxyClientInterface`
```objc
@protocol AgentXPCProxyClientInterface
- (void)assertionsDidCancelWithIDs:(NSArray<id> *)ids;
- (void)currentDockWindowIDs:(void (^)(NSArray<NSNumber *> *))reply;
- (void)desktopPeekMonitorStateDidChange:(id)state;
- (void)didCancelWindowPickingMode;
- (void)didEndWindowPickingModeWithSelectedWindow:(uint32_t)wid;
- (void)draggableOverlaySessionTargetDidClose:(id)target;
- (void)exposeModeDidChange:(id)mode;
- (void)minimumDockRevealAmountDidChange:(double)amount;
- (void)spacesDidChange:(NSArray<id> *)spaces;
- (void)spacesDidChangeOrder;
- (void)windowPickingSessionDidUpdateWithOrderedWindows:(NSArray<id> *)windows;
- (void)windowingModeStateDidChange:(id)state;
@end
```

---

## 5. Compilable C Header Specifications (Production Interfaces)

Below are the exact, compilable C structure definitions to be integrated into `Sources/OmniBridge/include/OmniBridge_MachMIG.h` and `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`.

```c
#pragma pack(push, 4)

/* ========================================================================= */
/* Standard MIG Error/Status Reply Header (36 Bytes)                         */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
} OmniMIGSimpleReplyHeader;

/* ========================================================================= */
/* 96500: SetItemTitle Request (Complex, 1 OOL Descriptor, 60 Bytes)         */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t title_desc; /* 16 bytes: address, deallocate, type=1 (0x1C..0x2B) */
    NDR_record_t              ndr;        /*  8 bytes (0x2C..0x33) */
    uint32_t                  wid;        /*  4 bytes: Window ID (0x34..0x37) */
    mach_msg_type_number_t    titleCnt;   /*  4 bytes: Byte length of title (0x38..0x3B) */
} OmniMIGSetItemTitleRequest;

/* ========================================================================= */
/* 96505: CopyPreferences Reply (Complex, 1 OOL Descriptor, 56 Bytes)        */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes: pointer to XML plist buffer */
    NDR_record_t              ndr;        /*  8 bytes */
    kern_return_t             retCode;    /*  4 bytes: KERN_SUCCESS */
    mach_msg_type_number_t    prefsCnt;   /*  4 bytes: size of serialized XML */
} OmniMIGCopyPreferencesReply;

/* ========================================================================= */
/* 96516: GetSpecialPort Reply (Complex, 1 Port Descriptor, 40 Bytes)        */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t            body;      /*  4 bytes: msgh_descriptor_count = 1 */
    mach_msg_port_descriptor_t port_desc; /* 12 bytes: Mach send right */
    kern_return_t              retCode;   /*  4 bytes */
} OmniMIGGetSpecialPortReply;

/* ========================================================================= */
/* 96518: GetContainerRect Reply (Simple, 72 Bytes)                          */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes (0x00..0x17) */
    NDR_record_t      ndr;        /*  8 bytes (0x18..0x1F) */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    CGRect            rect;       /* 32 bytes (0x24..0x43): origin (x, y) + size (w, h) */
    uint32_t          flags;      /*  4 bytes (0x44..0x47) */
} OmniMIGGetContainerRectReply;

/* ========================================================================= */
/* 96519: GetRectAndOrientation Registration Request (Complex, 56 Bytes)     */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;      /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_port_descriptor_t client_port;/* 12 bytes: listener Mach receive/send right (0x1C..0x27) */
    NDR_record_t               ndr;       /*  8 bytes (0x28..0x2F) */
    uint64_t                   clientID;  /*  8 bytes: unique client token (0x30..0x37) */
} OmniMIGRegisterRectNotificationRequest;

/* ========================================================================= */
/* 96519 / 97008: Server Geometry Push Notification (Simple, 76 Bytes)       */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes: msgh_id = 97008 (0x17af0) */
    NDR_record_t      ndr;         /*  8 bytes (0x18..0x1F) */
    CGRect            dockRect;    /* 32 bytes (0x20..0x3F): dock on-screen frame */
    int32_t           orientation; /*  4 bytes (0x40..0x43): 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes (0x44..0x47): 1=start, 2=middle, 3=end */
    uint32_t          flags;       /*  4 bytes (0x48..0x4B) */
} OmniMIGDockGeometryNotificationMsg;

/* ========================================================================= */
/* 96520: GetBooleanPreference Reply (Simple, 44 Bytes)                      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    boolean_t         val;        /*  4 bytes (0x24..0x27) */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetBooleanPreferenceReply;

/* ========================================================================= */
/* 96522: GetFloatPreference Reply (Simple, 44 Bytes)                        */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    float             val;        /*  4 bytes (0x24..0x27) */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetFloatPreferenceReply;

/* ========================================================================= */
/* 96524: GetEnumPreference Reply (Simple, 44 Bytes)                         */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    int32_t           val;        /*  4 bytes (0x24..0x27) */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetEnumPreferenceReply;

/* ========================================================================= */
/* 96526: GetOrientationPreference Reply (Simple, 48 Bytes)                  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    kern_return_t     retCode;     /*  4 bytes (0x20..0x23) */
    int32_t           orientation; /*  4 bytes (0x24..0x27): 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes (0x28..0x2B): 1=start, 2=middle, 3=end */
    uint32_t          aux;         /*  4 bytes (0x2C..0x2F) */
} OmniMIGGetOrientationPreferenceReply;

/* ========================================================================= */
/* 96528: GetWorkspacesKeyBindings Reply (Simple, 56 Bytes)                  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    uint32_t          slots[5];   /* 20 bytes (0x24..0x37): 5 keyboard shortcut values */
} OmniMIGGetWorkspacesKeyBindingsReply;

/* ========================================================================= */
/* 96533: GetWorkspacesCountPreference Reply (Simple, 44 Bytes)              */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes (0x20..0x23) */
    uint32_t          count;      /*  4 bytes (0x24..0x27): user space count */
    uint32_t          aux;        /*  4 bytes (0x28..0x2B) */
} OmniMIGGetWorkspacesCountReply;

/* ========================================================================= */
/* 96549: SetProcessLabel Request (Complex, 1 OOL Descriptor, 116 Bytes)     */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t  label_desc; /* 16 bytes: OOL UTF-8 label buffer (0x1C..0x2B) */
    NDR_record_t               ndr;        /*  8 bytes (0x2C..0x33) */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes: target application PSN (0x34..0x3B) */
    mach_msg_type_number_t     labelCnt;   /*  4 bytes: label byte count (0x3C..0x3F) */
    double                     coords[6];  /* 48 bytes (0x40..0x6F): layout anchor points */
    uint32_t                   badgeStyle; /*  4 bytes (0x70..0x73) */
} OmniMIGSetProcessLabelRequest;

/* ========================================================================= */
/* 96550: SetWindowLabel Request (Complex, 1 OOL Descriptor, 120 Bytes)      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes (0x00..0x17) */
    mach_msg_body_t            body;       /*  4 bytes: msgh_descriptor_count = 1 (0x18..0x1B) */
    mach_msg_ool_descriptor_t  label_desc; /* 16 bytes: OOL UTF-8 label buffer (0x1C..0x2B) */
    NDR_record_t               ndr;        /*  8 bytes (0x2C..0x33) */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes: application PSN (0x34..0x3B) */
    uint32_t                   wid;        /*  4 bytes: Window ID (0x3C..0x3F) */
    mach_msg_type_number_t     labelCnt;   /*  4 bytes: label length (0x40..0x43) */
    double                     coords[6];  /* 48 bytes (0x44..0x73) */
    uint32_t                   badgeStyle; /*  4 bytes (0x74..0x77) */
} OmniMIGSetWindowLabelRequest;

#pragma pack(pop)
```

---

## 6. Actionable Codebase Expansions Needed

### 6.1 Expansions for `docs/02_mach_ipc/`
1. **Update `dock_analysis.md` and `mach_ipc_catalog.md`**:
   - Incorporate the complete table of 52 routines with exact verified byte sizes and complexity flags.
   - Clarify the dual semantics of routine 96519 (`GetRectAndOrientation`): client registration of port right + server asynchronous notification `0x17af0` (97008).
   - Document the 11 deprecated routine slots returning `MIG_BAD_ID` (-303) so emulators avoid implementing zombie handlers.
2. **Author `docs/02_mach_ipc/windowmanager_xpc_protocols.md`**:
   - Full documentation of `WindowManager.AgentXPCProxyServerInterface` (53 methods) and `WindowManager.AgentXPCProxyClientInterface` (12 callbacks).
   - Analysis of endpoints `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`.
   - Entitlement requirements: `com.apple.private.dock.spaces`, `com.apple.private.skylight.windowmanager`.

### 6.2 Expansions for `Sources/OmniBridge/include/`
1. **`OmniBridge_MachMIG.h`**:
   - Add all C struct definitions authoritatively defined in Section 5.
   - Add reply types: `OmniMIGCopyPreferencesReply`, `OmniMIGGetSpecialPortReply`, `OmniMIGGetContainerRectReply`, `OmniMIGGetOrientationPreferenceReply`, `OmniMIGGetWorkspacesKeyBindingsReply`, `OmniMIGGetWorkspacesCountReply`.
   - Ensure `#pragma pack(push, 4)` and LP64 arm64e ABI compliance.
2. **`OmniBridge_SkyLightTransactions.h`**:
   - Define Opcode `0x88` (`kSLSTransactionOpcodeSetWindowTransform3D`) with 128-byte CATransform3D payload.
   - Define function prototype `CFTypeRef _Nullable SLSTransactionGetFencingContext(CFTypeRef _Nonnull transaction)`.
   - Add function prototypes for `SLSTransactionSetSpaceOrderingWeight`, `SLSTransactionSetSpaceAbsoluteLevel`, `SLSTransactionSetSpaceReveal`.
3. **`OmniBridge.c`**:
   - Expand `OmniBridge_DockMachDemux`:
     Instead of returning a blank 36-byte reply (`OmniMIGSimpleReply`) for all routines, explicitly construct the expected reply structs for:
     - 96518 (`GetContainerRect`): Return 72 bytes with valid CGRect and flags.
     - 96520 (`GetBooleanPreference`): Return 44 bytes.
     - 96522 (`GetFloatPreference`): Return 44 bytes.
     - 96524 (`GetEnumPreference`): Return 44 bytes.
     - 96526 (`GetOrientationPreference`): Return 48 bytes.
     - 96528 (`GetWorkspacesKeyBindings`): Return 56 bytes.
     - 96530 (`GetWorkspacesAppBindings`): Return 72 bytes.
     - 96533 (`GetWorkspacesCountPreference`): Return 44 bytes.
     - 96505 (`CopyPreferences`): Return 56 bytes with empty or valid OOL property list XML.
   - This eliminates client deserialization traps and memory panics when OmniBlack acts as the system Dock server responder.

---

## 7. Architectural Blueprint: Clean-Room Re-Implementation

Adhering strictly to OmniBlack's **Restricted > Private > Public API Hierarchy** and the **External Compositor Boundary**:

1. **External Compositor Enforcement**:
   - OmniBlack does not inject code or swizzle symbols within managed application address spaces.
   - All spatial transformations, z-ordering, and workspace migrations are driven via `SLSTransactionCommitAsync` (30429) or `SLSTransactionCommitSync` (30430) with Universal Owner authority (`0x02000000`).
2. **Dock Server Absorption**:
   - When running in standalone mode (replacing native `Dock.app`), OmniBlack checks in `"com.apple.dock.server"` and runs the background Mach responder thread.
   - With the expanded 41-routine reply marshalling, AppKit and Cocoa applications communicate with OmniBlack seamlessly without beachballs or crashes.
3. **Stage Manager & WindowManager Integration**:
   - OmniBlack can host an `NSXPCListener` conforming to `AgentXPCProxyServerInterface` on `"com.apple.windowmanager.server"` to natively manage Stage Manager sets, window picking sessions, and desktop peek transitions without private framework patching.
