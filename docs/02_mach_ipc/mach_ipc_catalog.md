# macOS Dock Mach IPC and Modern XPC Catalog

Extracted via Ghidra 12.1.2 Headless Analyzer from `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (arm64e).

## 1. MIG Subsystem: `com.apple.dock.server`

- **Service Port Name**: `com.apple.dock.server`
- **MIG Subsystem Table Address**: `0x10039a880` (offset `0x39a880` in `__DATA_CONST.__const` / `0x1002bc698`)
- **Message Range**: 96500 to 96551 (**52 slots total: exactly 41 active, 11 deprecated returning `MIG_BAD_ID` (-303)**)
- **Server Demuxer Entry**: `dock_server_routine` at `0x1000af718` (`0x1000ba8fc`)
- **Server Push Notification**: Message ID `97008` (`0x17af0`), simple 76 bytes (dispatched to clients registered via Routine 96519)

| MsgID | Routine Name | Server Stub Address | Complex Req? | Req Size (Bytes) | Max Reply (Bytes) | Reply Complex? | Argc | Complexity Flags | Description & Parameters |
|---|---|---|---|---|---|---|---|---|---|
| **96500** | `SetItemTitle` | `0x1000af75c` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 4 | `MACH_MSGH_BITS_COMPLEX` | Sets tooltip/hover label badge. `wid: u32`, `title: OOL char*`, `titleCnt: u32`. |
| **96501** | `BounceAppTile` | `0x1000af7f4` | No | 44 (or var to 1024) | 36 | No | 11 | Simple | Triggers Dock bounce. Dual ABI: PSN (44B) or inline bundle string + `bounce_type: i32`. |
| 96502 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96503 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96504** | `SetDragStatus` | `0x1000af8f8` | No | 48 (`0x30`) | 36 | No | 13 | Simple | Notifies drag state over Dock tile. `psn: 8B`, `message: i32`, `window_changed: i32`. |
| **96505** | `CopyPreferences` | `0x1000af998` | **Yes (1 OOL)** | 56 (`0x38`) | 56 | **Yes (1 OOL)** | 5 | `MACH_MSGH_BITS_COMPLEX` | Queries persistent preferences XML plist via OOL memory. |
| **96506** | `SetPreferences` | `0x1000afa7c` | **Yes (1 OOL)** | 56 (`0x38`) | 36 | No | 3 | `MACH_MSGH_BITS_COMPLEX` | Deserializes XML property list and updates persistent preferences. |
| **96507** | `MinimizeWindowWithTitle` | `0x1000afb10` | **Yes (1 OOL)** | 72 (`0x48`) | 36 | No | 15 | `MACH_MSGH_BITS_COMPLEX` | Single window minimize. `psn: 8B`, `wid: u32`, `titleCnt: u32`, `txId: u32`, `title: OOL char*`. |
| **96508** | `MinimizeManyWindowsWithTitle`| `0x100024774` | **Yes (1 OOL)** | 68 (`0x44`) | 36 | No | 14 | `MACH_MSGH_BITS_COMPLEX` | Batch minimize multiple windows. `psn: 8B`, `widsCnt: u32`, `txId: u32`, `wids: OOL u32*`. |
| **96509** | `RestoreWindowWithOrder` | `0x1000afbe8` | No | 56 (`0x38`) | 36 | No | 15 | Simple | Unminimizes window and orders relative to peer. `psn: 8B`, `wid: u32`, `orderWid: u32`, `op: i32`, `txId: u32`. |
| 96510 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96511** | `RemoveWindow` | `0x1000afc8c` | No | 36 (`0x24`) | 36 | No | 10 | Simple | Destroys minimized dock proxy item. `wid: u32`. |
| **96512** | `UpdateWindow` | `0x1000afd28` | No | 36 (`0x24`) | 36 | No | 10 | Simple | Requests thumbnail update for minimized window. `wid: u32`. |
| 96513 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96514 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96515** | `RestoreItemAsync` | `0x1000afdc4` | **Yes (1 Port)**| 52 (`0x34`) | 36 | No | 3 | `MACH_MSGH_BITS_COMPLEX` | Asynchronously unminimizes window without waiting for animation. `wid: u32`. |
| **96516** | `GetSpecialPort` | `0x1000afe50` | No | 36 (`0x24`) | 40 (`0x28`) | **Yes (1 Port)** | 11 | `MACH_MSGH_BITS_COMPLEX` (rep) | Returns special Mach communication port. Request: `id: i32`. Reply: `port: mach_port_t`. |
| **96517** | `RevealWindowForShowDesktop` | `0x1000aff1c` | No | 36 (`0x24`) | 36 | No | 2 | Simple | Temporarily reveals window during Show Desktop / Expose mode. `wid: u32`. |
| **96518** | `GetContainerRect` | `0x1000aff80` | No | Variable (>40B) | 72 (`0x48`) | No | 4 | Simple | Returns screen bounding box of Dock tile. Request: inline path. Reply: `CGRect` (32B) + flags. |
| **96519** | `GetRectAndOrientation` | `0x10000b0d4` | **Yes (1 Port)**| 56 (`0x38`) | 36 | No | 4 | `MACH_MSGH_BITS_COMPLEX` | **Client Registration Handshake**. Registers listener Mach port for Dock geometry changes. Triggers push `0x17af0` (97008). |
| **96520** | `GetBooleanPreference` | `0x1000b0044` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Simple | Reads boolean preference (autohide=1, magnification=2). Reply: `val: boolean_t`, `aux: u32`. |
| **96521** | `SetBooleanPreference` | `0x1000b00cc` | No | 40 (`0x28`) | 40 | No | 4 | Simple | Writes boolean preference. `key: i32`, `val: boolean_t`. |
| **96522** | `GetFloatPreference` | `0x1000b0150` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Simple | Reads float preference (tilesize=1, largesize=2). Reply: `val: float`, `aux: u32`. |
| **96523** | `SetFloatPreference` | `0x1000b01d8` | No | 44 (`0x2C`) | 40 | No | 5 | Simple | Writes float preference. `key: i32`, `val: float`. |
| **96524** | `GetEnumPreference` | `0x1000b0264` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Simple | Reads enum preference (mineffect: genie=1, scale=2, suck=3). Reply: `val: i32`, `aux: u32`. |
| **96525** | `SetEnumPreference` | `0x1000b02ec` | No | 40 (`0x28`) | 40 | No | 4 | Simple | Writes enum preference. `key: i32`, `val: i32`. |
| **96526** | `GetOrientationPreference`| `0x1000b0370` | No | 24 (`0x18`) | 48 (`0x30`) | No | 4 | Simple | Reads edge orientation. Reply: `orientation: i32` (1=bottom, 2=left, 3=right), `pinning: i32`, `aux: u32`. |
| **96527** | `SetOrientationPreference`| `0x1000b03f4` | No | 40 (`0x28`) | 40 | No | 4 | Simple | Sets edge orientation and pinning. `orientation: i32`, `pinning: i32`. |
| **96528** | `GetWorkspacesKeyBindings`| `0x1000b0478` | No | 24 (`0x18`) | 56 (`0x38`) | No | 6 | Simple | Reads Spaces keyboard shortcut configuration. Reply: 5 x uint32 key slots. |
| **96529** | `SetWorkspacesKeyBindings`| `0x1000b0504` | No | 40 (`0x28`) | 40 | No | 4 | Simple | Writes Spaces keyboard shortcuts. |
| **96530** | `GetWorkspacesAppBindings`| `0x1000b0588` | No | 24 (`0x18`) | 72 (`0x48`) | No | 10 | Simple | Reads application-to-Space bindings dictionary. Reply: bindings slots. |
| **96531** | `SetWorkspacesAppBindings`| `0x1000b0630` | No | 44 (`0x2C`) | 40 | No | 5 | Simple | Updates application-to-Space bindings dictionary. |
| 96532 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96533** | `GetWorkspacesCountPreference`| `0x1000b06b8`| No | 24 (`0x18`) | 44 (`0x2C`) | No | 3 | Simple | Reads total count of user desktop spaces. Reply: `count: u32`, `aux: u32`. |
| 96534 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96535 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96536 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96537 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96538** | `SendDragWindowMessage` | `0x1000b0738` | No | 40 (`0x28`) | 36 | No | 3 | Simple | Forwards window drag location to Dock for drop-zone highlighting. `wid: u32`, `point: CGPoint`. |
| **96539** | `SetProcessBitmap` | `0x1000b0798` | **Yes (1 Port)**| 80 (`0x50`) | 36 | No | 9 | `MACH_MSGH_BITS_COMPLEX` | Sets custom CAContext surface for application tile. `psn: 8B`, `contextId: u32`. |
| **96540** | `RemoveProcessBitmap` | `0x1000b0838` | No | 40 (`0x28`) | 36 | No | 3 | Simple | Resets custom dock tile back to application icon. `psn: 8B`. |
| **96541** | `SetMinizedWindowBitmap`| `0x1000271a4` | **Yes (1 Port)**| 72 (`0x48`) | 36 | No | 7 | `MACH_MSGH_BITS_COMPLEX` | Sets custom CAContext live snapshot for minimized window. `wid: u32`, `contextId: u32`. |
| **96542** | `RemoveMinizedWindowBitmap`|`0x100028524` | No | 36 (`0x24`) | 36 | No | 2 | Simple | Clears custom live snapshot for minimized window. `wid: u32`. |
| **96543** | `SetTrashWindowBitmap` | `0x1000b089c` | **Yes (1 Port)**| 68 (`0x44`) | 36 | No | 6 | `MACH_MSGH_BITS_COMPLEX` | Sets custom trash tile icon surface. `contextId: u32`. |
| **96544** | `SendNotification` | `0x1000b0938` | **Yes (1 Port)**| 60 (`0x3C`) | 36 | No | 4 | `MACH_MSGH_BITS_COMPLEX` | Dispatches generic system notification event to Dock run loop. `opcode: u32`, `data: u32`. |
| **96545** | `AddFileToDock` | `0x1000b09d0` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 12 | `MACH_MSGH_BITS_COMPLEX` | Adds persistent item to Dock bar. `path: OOL char*`, `section: i32`. |
| **96546** | `_DSXSetMiniView` | `0x1000b0aa0` | No | 52 (`0x34`) | 36 | No | 14 | Simple | Attaches live mini-view overlay window to dock icon. `wid: u32`, `contextId: u32`, `pid: i32`. |
| **96547** | `GetDesktopForDisplayAndSpace`|`0x1000b0b44`| No | Variable (>48B) | 56 (`0x38`) | **Yes (1 OOL)** | 14 | `MACH_MSGH_BITS_COMPLEX` (rep) | Queries wallpaper picture path for display and space UUID. Reply: OOL path string. |
| **96548** | `SetDesktopForDisplayAndSpace`|`0x1000b0c98`| **Yes (1 OOL)** | Variable (>72B) | 36 | No | 14 | `MACH_MSGH_BITS_COMPLEX` | Sets desktop wallpaper picture path for display and space UUID. |
| **96549** | `SetProcessLabel` | `0x1000b0dec` | **Yes (1 OOL)** | 116 (`0x74`)| 36 | No | 18 | `MACH_MSGH_BITS_COMPLEX` | Sets text badge on app icon. `psn: 8B`, `labelCnt: u32`, 6 x double floats, `label: OOL char*`. |
| **96550** | `SetWindowLabel` | `0x1000b0e94` | **Yes (1 OOL)** | 120 (`0x78`)| 36 | No | 19 | `MACH_MSGH_BITS_COMPLEX` | Sets text badge on minimized window. `psn: 8B`, `wid: u32`, `labelCnt: u32`, 6 x double floats. |
| 96551 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | None | Deprecated recents routine slot in macOS 27.2. Returns `MIG_BAD_ID` (-303). |


### 1.1 Detailed MIG Routine Signatures

#### `kern_return_t SetItemTitle` (MsgID: 96500)

- **Server Stub**: `0x1000ba940` (offset `0xba940`)
- **Implementation Function**: `0x100056664` (offset `0x56664`)
- **Descriptor Type**: `4` | **Min Size**: `60` bytes | **Max Reply**: `36` bytes
- **Description**: Updates the tooltip/hover label badge for an application tile or minimized window in the Dock.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID of target dock item
  - `titleCnt` (`mach_msg_type_number_t`, direction: `in`): Length of title byte buffer
  - `title` (`char *`, direction: `in`): UTF-8 title string for hover label

#### `kern_return_t BounceAppTile` (MsgID: 96501)

- **Server Stub**: `0x1000ba9d8` (offset `0xba9d8`)
- **Implementation Function**: `0x100056340` (offset `0x56340`)
- **Descriptor Type**: `11` | **Min Size**: `40` bytes | **Max Reply**: `36` bytes
- **Description**: Triggers the macOS Dock bounce animation for an application dock icon.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of target application
  - `bounce_type` (`int32_t`, direction: `in`): Bounce animation mode: 1 = once (informational), 2 = continuous (critical attention)

#### `kern_return_t SetDragStatus` (MsgID: 96504)

- **Server Stub**: `0x1000baadc` (offset `0xbaadc`)
- **Implementation Function**: `0x100024138` (offset `0x24138`)
- **Descriptor Type**: `13` | **Min Size**: `48` bytes | **Max Reply**: `36` bytes
- **Description**: Informs the Dock that a drag-and-drop session over the Dock or an app icon has changed state.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of dragging process
  - `message` (`int32_t`, direction: `in`): Drag status code: 1 = enter, 2 = move, 3 = exit, 4 = drop
  - `window_changed` (`int32_t`, direction: `in`): Boolean flag indicating if dragged item changed target window

#### `kern_return_t CopyPreferences` (MsgID: 96505)

- **Server Stub**: `0x1000bab7c` (offset `0xbab7c`)
- **Implementation Function**: `0x100059fdc` (offset `0x59fdc`)
- **Descriptor Type**: `5` | **Min Size**: `32` bytes | **Max Reply**: `56` bytes
- **Description**: Serializes and returns current Dock preferences (autohide, magnification, orientation, tile size) via Out-Of-Line Mach memory.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `prefsCnt` (`mach_msg_type_number_t *`, direction: `out`): Byte count of serialized property list data
  - `prefsData` (`uint8_t **`, direction: `out`): OOL data containing CFPropertyList XML preferences

#### `kern_return_t SetPreferences` (MsgID: 96506)

- **Server Stub**: `0x1000bac60` (offset `0xbac60`)
- **Implementation Function**: `0x10005a388` (offset `0x5a388`)
- **Descriptor Type**: `3` | **Min Size**: `40` bytes | **Max Reply**: `36` bytes
- **Description**: Deserializes XML property list and updates persistent Dock preferences.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `prefsCnt` (`mach_msg_type_number_t`, direction: `in`): Byte count of serialized preferences data
  - `prefsData` (`uint8_t *`, direction: `in`): OOL buffer containing CFPropertyList XML preferences

#### `kern_return_t MinimizeWindowWithTitle` (MsgID: 96507)

- **Server Stub**: `0x1000bacf4` (offset `0xbacf4`)
- **Implementation Function**: `0x1000568d0` (offset `0x568d0`)
- **Descriptor Type**: `15` | **Min Size**: `64` bytes | **Max Reply**: `36` bytes
- **Description**: Initiates minimization animation for a single window with title badge into the right/bottom side of the Dock.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of window owning process
  - `wid` (`uint32_t`, direction: `in`): Window ID to minimize
  - `transaction_id` (`uint32_t`, direction: `in`): WindowServer animation transaction ID
  - `titleCnt` (`mach_msg_type_number_t`, direction: `in`): Title length
  - `title` (`char *`, direction: `in`): Title string for dock thumbnail

#### `kern_return_t MinimizeManyWindowsWithTitle` (MsgID: 96508)

- **Server Stub**: `0x1000252e0` (offset `0x252e0`)
- **Implementation Function**: `0x1000253b4` (offset `0x253b4`)
- **Descriptor Type**: `14` | **Min Size**: `56` bytes | **Max Reply**: `36` bytes
- **Description**: Batch-minimizes multiple windows belonging to the specified PSN with synchronized genie/scale animation.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of owning process
  - `transaction_id` (`uint32_t`, direction: `in`): WindowServer transaction ID
  - `widsCnt` (`mach_msg_type_number_t`, direction: `in`): Count of window IDs
  - `wids` (`uint32_t *`, direction: `in`): Array of window IDs to batch minimize

#### `kern_return_t RestoreWindowWithOrder` (MsgID: 96509)

- **Server Stub**: `0x1000badcc` (offset `0xbadcc`)
- **Implementation Function**: `0x100057290` (offset `0x57290`)
- **Descriptor Type**: `15` | **Min Size**: `60` bytes | **Max Reply**: `36` bytes
- **Description**: Restores a minimized window from the Dock and orders it relative to a target window in WindowServer.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of owning process
  - `wid` (`uint32_t`, direction: `in`): Window ID to restore
  - `order_window` (`uint32_t`, direction: `in`): Relative window ID for ordering
  - `operation` (`int32_t`, direction: `in`): Order operation: 1 = above, -1 = below, 0 = out
  - `transaction_id` (`uint32_t`, direction: `in`): WindowServer transaction ID

#### `kern_return_t RemoveWindow` (MsgID: 96511)

- **Server Stub**: `0x1000bae70` (offset `0xbae70`)
- **Implementation Function**: `0x100057c4c` (offset `0x57c4c`)
- **Descriptor Type**: `10` | **Min Size**: `36` bytes | **Max Reply**: `36` bytes
- **Description**: Removes a minimized or proxy window item from Dock tracking when destroyed by client process.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID removed by client process

#### `kern_return_t UpdateWindow` (MsgID: 96512)

- **Server Stub**: `0x1000baf0c` (offset `0xbaf0c`)
- **Implementation Function**: `0x100057dd0` (offset `0x57dd0`)
- **Descriptor Type**: `10` | **Min Size**: `36` bytes | **Max Reply**: `36` bytes
- **Description**: Notifies Dock that a minimized window's contents or attributes have changed and thumbnail needs refreshing.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID whose content updated

#### `kern_return_t RestoreItemAsync` (MsgID: 96515)

- **Server Stub**: `0x1000bafa8` (offset `0xbafa8`)
- **Implementation Function**: `0x1000a5c64` (offset `0xa5c64`)
- **Descriptor Type**: `3` | **Min Size**: `36` bytes | **Max Reply**: `36` bytes
- **Description**: Asynchronously unminimizes a window without waiting for animation completion.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID to restore asynchronously

#### `kern_return_t GetSpecialPort` (MsgID: 96516)

- **Server Stub**: `0x1000bb034` (offset `0xbb034`)
- **Implementation Function**: `0x100058e54` (offset `0x58e54`)
- **Descriptor Type**: `11` | **Min Size**: `36` bytes | **Max Reply**: `44` bytes
- **Description**: Returns special Mach communication ports managed by Dock.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `identifier` (`int32_t`, direction: `in`): Special port type identifier: 1 = notifications, 2 = status, 3 = spaces
  - `special_port` (`mach_port_t *`, direction: `out`): Output Mach send right

#### `kern_return_t RevealWindowForShowDesktop` (MsgID: 96517)

- **Server Stub**: `0x1000bb100` (offset `0xbb100`)
- **Implementation Function**: `0x100059278` (offset `0x59278`)
- **Descriptor Type**: `2` | **Min Size**: `36` bytes | **Max Reply**: `36` bytes
- **Description**: Temporarily reveals and orders a single window during Show Desktop / Expose mode without exiting expose.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID to reveal

#### `kern_return_t GetContainerRect` (MsgID: 96518)

- **Server Stub**: `0x1000bb164` (offset `0xbb164`)
- **Implementation Function**: `0x100057f20` (offset `0x57f20`)
- **Descriptor Type**: `4` | **Min Size**: `40` bytes | **Max Reply**: `72` bytes
- **Description**: Returns the screen coordinate bounding box of the Dock tile corresponding to the given file or bundle path.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pathCnt` (`mach_msg_type_number_t`, direction: `in`): Length of item path string
  - `path` (`char *`, direction: `in`): File or bundle path of dock tile
  - `outRect` (`CGRect *`, direction: `out`): Screen coordinate bounding box of dock item

#### `kern_return_t GetRectAndOrientation` (MsgID: 96519)

- **Server Stub**: `0x10000b334` (offset `0xb334`)
- **Implementation Function**: `0x10000b3c0` (offset `0xb3c0`)
- **Descriptor Type**: `4` | **Min Size**: `32` bytes | **Max Reply**: `72` bytes
- **Description**: Queries Dock window screen frame rectangle, edge orientation, and pinning mode.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `rect` (`CGRect *`, direction: `out`): Dock window frame rectangle
  - `orientation` (`int32_t *`, direction: `out`): Screen edge orientation: 1 = bottom, 2 = left, 3 = right
  - `pinning` (`int32_t *`, direction: `out`): Pinning mode: 1 = start, 2 = middle, 3 = end

#### `kern_return_t GetBooleanPreference` (MsgID: 96520)

- **Server Stub**: `0x1000bb228` (offset `0xbb228`)
- **Implementation Function**: `0x100059314` (offset `0x59314`)
- **Descriptor Type**: `4` | **Min Size**: `36` bytes | **Max Reply**: `44` bytes
- **Description**: Queries a boolean Dock preference key.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pref_key` (`int32_t`, direction: `in`): Preference key enum: 1 = autohide, 2 = magnification, 3 = show-recents
  - `val` (`boolean_t *`, direction: `out`): Boolean value

#### `kern_return_t SetBooleanPreference` (MsgID: 96521)

- **Server Stub**: `0x1000bb2b0` (offset `0xbb2b0`)
- **Implementation Function**: `0x1000593d4` (offset `0x593d4`)
- **Descriptor Type**: `4` | **Min Size**: `40` bytes | **Max Reply**: `40` bytes
- **Description**: Sets a boolean Dock preference key and triggers immediate UI reconfiguration.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pref_key` (`int32_t`, direction: `in`): Preference key enum
  - `val` (`boolean_t`, direction: `in`): New boolean value

#### `kern_return_t GetFloatPreference` (MsgID: 96522)

- **Server Stub**: `0x1000bb334` (offset `0xbb334`)
- **Implementation Function**: `0x100059644` (offset `0x59644`)
- **Descriptor Type**: `4` | **Min Size**: `36` bytes | **Max Reply**: `44` bytes
- **Description**: Queries float Dock preference (e.g. tile size or magnification large size).
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pref_key` (`int32_t`, direction: `in`): Preference key enum: 1 = tilesize, 2 = largesize
  - `val` (`float *`, direction: `out`): Float value

#### `kern_return_t SetFloatPreference` (MsgID: 96523)

- **Server Stub**: `0x1000bb3bc` (offset `0xbb3bc`)
- **Implementation Function**: `0x1000596fc` (offset `0x596fc`)
- **Descriptor Type**: `5` | **Min Size**: `40` bytes | **Max Reply**: `40` bytes
- **Description**: Sets float Dock preference.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pref_key` (`int32_t`, direction: `in`): Preference key enum
  - `val` (`float`, direction: `in`): New float value

#### `kern_return_t GetEnumPreference` (MsgID: 96524)

- **Server Stub**: `0x1000bb448` (offset `0xbb448`)
- **Implementation Function**: `0x100059bf4` (offset `0x59bf4`)
- **Descriptor Type**: `4` | **Min Size**: `36` bytes | **Max Reply**: `44` bytes
- **Description**: Queries enum Dock preference (e.g. minimize effect: genie=1, scale=2, suck=3).
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pref_key` (`int32_t`, direction: `in`): Preference key enum: 1 = mineffect
  - `val` (`int32_t *`, direction: `out`): Enum integer value

#### `kern_return_t SetEnumPreference` (MsgID: 96525)

- **Server Stub**: `0x1000bb4d0` (offset `0xbb4d0`)
- **Implementation Function**: `0x100059cac` (offset `0x59cac`)
- **Descriptor Type**: `4` | **Min Size**: `40` bytes | **Max Reply**: `40` bytes
- **Description**: Sets enum Dock preference.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pref_key` (`int32_t`, direction: `in`): Preference key enum
  - `val` (`int32_t`, direction: `in`): New enum value

#### `kern_return_t GetOrientationPreference` (MsgID: 96526)

- **Server Stub**: `0x1000bb554` (offset `0xbb554`)
- **Implementation Function**: `0x100059dd8` (offset `0x59dd8`)
- **Descriptor Type**: `4` | **Min Size**: `32` bytes | **Max Reply**: `44` bytes
- **Description**: Queries current screen edge attachment orientation.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `orientation` (`int32_t *`, direction: `out`): Orientation: 1 = bottom, 2 = left, 3 = right

#### `kern_return_t SetOrientationPreference` (MsgID: 96527)

- **Server Stub**: `0x1000bb5d8` (offset `0xbb5d8`)
- **Implementation Function**: `0x100059e90` (offset `0x59e90`)
- **Descriptor Type**: `4` | **Min Size**: `40` bytes | **Max Reply**: `40` bytes
- **Description**: Sets screen edge orientation and pinning position.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `orientation` (`int32_t`, direction: `in`): New orientation: 1 = bottom, 2 = left, 3 = right
  - `pinning` (`int32_t`, direction: `in`): New pinning: 1 = start, 2 = middle, 3 = end

#### `kern_return_t GetWorkspacesKeyBindings` (MsgID: 96528)

- **Server Stub**: `0x1000bb65c` (offset `0xbb65c`)
- **Implementation Function**: `0x100095100` (offset `0x95100`)
- **Descriptor Type**: `6` | **Min Size**: `32` bytes | **Max Reply**: `56` bytes
- **Description**: Queries serialized keyboard shortcut bindings for Spaces and Mission Control.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `dataCnt` (`mach_msg_type_number_t *`, direction: `out`): Byte count of keybindings data
  - `data` (`uint8_t **`, direction: `out`): OOL data containing Spaces keyboard shortcuts

#### `kern_return_t SetWorkspacesKeyBindings` (MsgID: 96529)

- **Server Stub**: `0x1000bb6e8` (offset `0xbb6e8`)
- **Implementation Function**: `0x1000951ac` (offset `0x951ac`)
- **Descriptor Type**: `4` | **Min Size**: `40` bytes | **Max Reply**: `40` bytes
- **Description**: Updates Spaces keyboard shortcuts.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `dataCnt` (`mach_msg_type_number_t`, direction: `in`): Byte count of keybindings data
  - `data` (`uint8_t *`, direction: `in`): OOL data containing Spaces shortcuts

#### `kern_return_t GetWorkspacesAppBindings` (MsgID: 96530)

- **Server Stub**: `0x1000bb76c` (offset `0xbb76c`)
- **Implementation Function**: `0x1000951f0` (offset `0x951f0`)
- **Descriptor Type**: `10` | **Min Size**: `32` bytes | **Max Reply**: `72` bytes
- **Description**: Queries application-to-Space assignment dictionary (bundle identifier -> space UUID).
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `plistCnt` (`mach_msg_type_number_t *`, direction: `out`): Byte count of bindings dictionary
  - `plistData` (`uint8_t **`, direction: `out`): OOL data containing application-to-Space bindings plist

#### `kern_return_t SetWorkspacesAppBindings` (MsgID: 96531)

- **Server Stub**: `0x1000bb814` (offset `0xbb814`)
- **Implementation Function**: `0x1000952d0` (offset `0x952d0`)
- **Descriptor Type**: `5` | **Min Size**: `40` bytes | **Max Reply**: `40` bytes
- **Description**: Updates application-to-Space assignment dictionary.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `plistCnt` (`mach_msg_type_number_t`, direction: `in`): Byte count of bindings dictionary
  - `plistData` (`uint8_t *`, direction: `in`): OOL data containing bindings plist

#### `kern_return_t GetWorkspacesCountPreference` (MsgID: 96533)

- **Server Stub**: `0x1000bb89c` (offset `0xbb89c`)
- **Implementation Function**: `0x1000580cc` (offset `0x580cc`)
- **Descriptor Type**: `3` | **Min Size**: `32` bytes | **Max Reply**: `44` bytes
- **Description**: Returns total count of user desktop spaces configured in Dock.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `count` (`uint32_t *`, direction: `out`): Count of user spaces

#### `kern_return_t SendDragWindowMessage` (MsgID: 96538)

- **Server Stub**: `0x1000bb91c` (offset `0xbb91c`)
- **Implementation Function**: `0x10005a634` (offset `0x5a634`)
- **Descriptor Type**: `3` | **Min Size**: `48` bytes | **Max Reply**: `36` bytes
- **Description**: Forwards window drag location to Dock for drop-zone and hot-corner highlighting.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID of dragged window
  - `point` (`CGPoint`, direction: `in`): Current screen coordinate pointer location

#### `kern_return_t SetProcessBitmap` (MsgID: 96539)

- **Server Stub**: `0x1000bb97c` (offset `0xbb97c`)
- **Implementation Function**: `0x10005817c` (offset `0x5817c`)
- **Descriptor Type**: `9` | **Min Size**: `48` bytes | **Max Reply**: `36` bytes
- **Description**: Sets a custom CAContext / surface bitmap for an application's Dock tile.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of target application
  - `context_id` (`uint32_t`, direction: `in`): CoreAnimation context ID of exported tile surface

#### `kern_return_t RemoveProcessBitmap` (MsgID: 96540)

- **Server Stub**: `0x1000bba1c` (offset `0xbba1c`)
- **Implementation Function**: `0x10005826c` (offset `0x5826c`)
- **Descriptor Type**: `3` | **Min Size**: `40` bytes | **Max Reply**: `36` bytes
- **Description**: Resets custom dock tile back to standard application icon.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of target application

#### `kern_return_t SetMinizedWindowBitmap` (MsgID: 96541)

- **Server Stub**: `0x100027d10` (offset `0x27d10`)
- **Implementation Function**: `0x100027dac` (offset `0x27dac`)
- **Descriptor Type**: `7` | **Min Size**: `48` bytes | **Max Reply**: `36` bytes
- **Description**: Sets custom live preview surface for a minimized window item.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID
  - `context_id` (`uint32_t`, direction: `in`): CAContext ID containing rendered window snapshot

#### `kern_return_t RemoveMinizedWindowBitmap` (MsgID: 96542)

- **Server Stub**: `0x100029100` (offset `0x29100`)
- **Implementation Function**: `0x100029164` (offset `0x29164`)
- **Descriptor Type**: `2` | **Min Size**: `36` bytes | **Max Reply**: `36` bytes
- **Description**: Clears custom live preview surface for a minimized window item.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID

#### `kern_return_t SetTrashWindowBitmap` (MsgID: 96543)

- **Server Stub**: `0x1000bba80` (offset `0xbba80`)
- **Implementation Function**: `0x1000589d0` (offset `0x589d0`)
- **Descriptor Type**: `6` | **Min Size**: `44` bytes | **Max Reply**: `36` bytes
- **Description**: Sets custom trash tile icon/badge surface.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `context_id` (`uint32_t`, direction: `in`): CAContext ID for trash tile

#### `kern_return_t SendNotification` (MsgID: 96544)

- **Server Stub**: `0x1000bbb1c` (offset `0xbbb1c`)
- **Implementation Function**: `0x100058bc4` (offset `0x58bc4`)
- **Descriptor Type**: `4` | **Min Size**: `44` bytes | **Max Reply**: `36` bytes
- **Description**: Dispatches generic system notification event to Dock run loop.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `note_type` (`uint32_t`, direction: `in`): Notification opcode
  - `data` (`uint32_t`, direction: `in`): Notification auxiliary payload

#### `kern_return_t AddFileToDock` (MsgID: 96545)

- **Server Stub**: `0x1000bbbb4` (offset `0xbbbb4`)
- **Implementation Function**: `0x100058f68` (offset `0x58f68`)
- **Descriptor Type**: `12` | **Min Size**: `48` bytes | **Max Reply**: `44` bytes
- **Description**: Adds a persistent file, folder, or application tile to the Dock bar.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `pathCnt` (`mach_msg_type_number_t`, direction: `in`): Length of path string
  - `path` (`char *`, direction: `in`): File or folder path
  - `section` (`int32_t`, direction: `in`): Dock section: 1 = apps, 2 = documents/stacks
  - `item_id` (`uint32_t *`, direction: `out`): Allocated dock item ID

#### `kern_return_t _DSXSetMiniView` (MsgID: 96546)

- **Server Stub**: `0x1000bbc84` (offset `0xbbc84`)
- **Implementation Function**: `0x100059130` (offset `0x59130`)
- **Descriptor Type**: `14` | **Min Size**: `48` bytes | **Max Reply**: `36` bytes
- **Description**: Attaches a live mini-view overlay window to an application dock tile (e.g. media player controls).
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `wid` (`uint32_t`, direction: `in`): Window ID of target item
  - `contextid` (`uint32_t`, direction: `in`): CAContext ID for overlay
  - `pid` (`int32_t`, direction: `in`): Process ID hosting overlay view

#### `kern_return_t GetDesktopForDisplayAndSpace` (MsgID: 96547)

- **Server Stub**: `0x1000bbd28` (offset `0xbbd28`)
- **Implementation Function**: `0x1000a84d8` (offset `0xa84d8`)
- **Descriptor Type**: `14` | **Min Size**: `56` bytes | **Max Reply**: `72` bytes
- **Description**: Queries the wallpaper picture path configured for the specified display and space ID.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `display_id` (`uint32_t`, direction: `in`): Hardware display ID
  - `space_id` (`uint64_t`, direction: `in`): Managed space ID
  - `pathCnt` (`mach_msg_type_number_t *`, direction: `out`): Length of output path
  - `wallpaperPath` (`char *`, direction: `out`): File path to desktop wallpaper image

#### `kern_return_t SetDesktopForDisplayAndSpace` (MsgID: 96548)

- **Server Stub**: `0x1000bbe7c` (offset `0xbbe7c`)
- **Implementation Function**: `0x1000a869c` (offset `0xa869c`)
- **Descriptor Type**: `14` | **Min Size**: `64` bytes | **Max Reply**: `36` bytes
- **Description**: Sets the wallpaper picture path for the specified display and space ID.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `display_id` (`uint32_t`, direction: `in`): Hardware display ID
  - `space_id` (`uint64_t`, direction: `in`): Managed space ID
  - `pathCnt` (`mach_msg_type_number_t`, direction: `in`): Length of path
  - `wallpaperPath` (`char *`, direction: `in`): File path to new desktop wallpaper

#### `kern_return_t SetProcessLabel` (MsgID: 96549)

- **Server Stub**: `0x1000bbfd0` (offset `0xbbfd0`)
- **Implementation Function**: `0x100058304` (offset `0x58304`)
- **Descriptor Type**: `18` | **Min Size**: `56` bytes | **Max Reply**: `36` bytes
- **Description**: Sets a badge string on an application dock tile.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of target application
  - `labelCnt` (`mach_msg_type_number_t`, direction: `in`): Length of badge string
  - `label` (`char *`, direction: `in`): Text badge string (e.g. unread count '3')

#### `kern_return_t SetWindowLabel` (MsgID: 96550)

- **Server Stub**: `0x1000bc078` (offset `0xbc078`)
- **Implementation Function**: `0x1000588b8` (offset `0x588b8`)
- **Descriptor Type**: `19` | **Min Size**: `60` bytes | **Max Reply**: `36` bytes
- **Description**: Sets a badge string on a minimized window tile.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of application
  - `wid` (`uint32_t`, direction: `in`): Window ID
  - `labelCnt` (`mach_msg_type_number_t`, direction: `in`): Length of badge string
  - `label` (`char *`, direction: `in`): Text badge string

#### `kern_return_t SetProcessRecents` (MsgID: 96551)

- **Server Stub**: `0x1000bc130` (offset `0xbc130`)
- **Implementation Function**: `0x10005864c` (offset `0x5864c`)
- **Status in macOS 27.2**: **Deprecated slot**. Returns `MIG_BAD_ID` (-303).
- **Description**: Historically updated recent document URLs in application tile context menus. Deprecated in modern macOS; now handled by LaunchServices/Spotlight.

---

### 1.2 Routine 96519 Registration Handshake & Server Push Notification (ID 97008 / `0x17af0`)

Routine 96519 (`GetRectAndOrientation`) is fundamentally distinct from standard MIG getters. Rather than executing a synchronous, one-shot rectangle query, it acts as an **asynchronous registration handshake**:

```
Client Process (AppKit / WindowManager / OmniBlack)
   │
   ├─► Allocates Mach Receive Right (clientNotificationPort)
   ├─► Sends Mach Message 96519 (OmniMIGRegisterRectNotificationRequest, 56 Bytes, Complex)
   │   Embedding mach_msg_port_descriptor_t (MACH_MSG_TYPE_MAKE_SEND) + clientID
   │
   ▼
Dock Server (com.apple.dock.server)
   │
   ├─► Receives clientNotificationPort send right
   ├─► Registers client in active geometry subscriber list: [clientID -> mach_port_t]
   ├─► Replies with OmniMIGSimpleReplyHeader (36 Bytes, retCode = KERN_SUCCESS)
   │
   ▼ [Dock Geometry Changes: Display reconfiguration, Autohide trigger, Tile resize]
Dock Server (Asynchronous Push Pipeline)
   │
   ├─► Formats Mach Message 97008 (0x17af0) (OmniMIGDockGeometryNotificationMsg, 76 Bytes, Simple)
   ├─► Transmits message to all registered subscriber clientNotificationPorts
   ▼
Client Process
   │
   └─► Mach message arrives on clientNotificationPort run loop source:
       Directly unpacks CGRect dockRect, orientation, pinning, and flags with zero IPC polling!
```

#### Detailed Push Message Schema (`0x17af0` / 97008):
- **Message Type**: Simple (76 bytes contiguous, `MACH_MSGH_BITS_COMPLEX` NOT set).
- **Message ID**: `97008` (hex: `0x17af0`).
- **Wire Fields**:
  1. `mach_msg_header_t head` (24 bytes): `msgh_id = 97008`, `msgh_size = 76`, `msgh_remote_port = clientNotificationPort`.
  2. `NDR_record_t ndr` (8 bytes): Standard NDR record (`0x00000000`).
  3. `CGRect dockRect` (32 bytes): Four contiguous IEEE-754 64-bit doubles: `origin.x`, `origin.y`, `size.width`, `size.height`.
  4. `int32_t orientation` (4 bytes):
     - `1`: Attached to Bottom screen edge (`kDockOrientationBottom`)
     - `2`: Attached to Left screen edge (`kDockOrientationLeft`)
     - `3`: Attached to Right screen edge (`kDockOrientationRight`)
  5. `int32_t pinning` (4 bytes):
     - `1`: Pinned to Start (left or top)
     - `2`: Pinned to Center/Middle
     - `3`: Pinned to End (right or bottom)
  6. `uint32_t flags` (4 bytes):
     - Bit 0 (`0x01`): Autohide is enabled in user preferences
     - Bit 1 (`0x02`): Dock surface is currently retracted/hidden off-screen
     - Bit 2 (`0x04`): Screen edge strut reservation active

---

### 1.3 Complete C Wire Message Structures for `com.apple.dock.server`

Below are the exact, compilable C structure definitions for all active request and reply packets under LP64 / arm64e ABI (`#pragma pack(push, 4)`):

```c
#pragma pack(push, 4)

/* ========================================================================= */
/* Process Serial Number (8 Bytes)                                           */
/* ========================================================================= */
typedef struct {
    uint32_t highLongOfPSN;
    uint32_t lowLongOfPSN;
} OmniMIGProcessSerialNumber;

/* ========================================================================= */
/* Standard MIG Simple Reply Header (36 Bytes)                               */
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
    mach_msg_header_t         head;       /* 24 bytes */
    mach_msg_body_t           body;       /*  4 bytes: msgh_descriptor_count = 1 */
    mach_msg_ool_descriptor_t title_desc; /* 16 bytes: OOL UTF-8 title string */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  wid;        /*  4 bytes: window ID */
    mach_msg_type_number_t    titleCnt;   /*  4 bytes: title byte count */
} OmniMIGSetItemTitleRequest;

/* ========================================================================= */
/* 96501: BounceAppTile Request (Simple, 44 Bytes or Variable)               */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes */
    NDR_record_t               ndr;         /*  8 bytes */
    OmniMIGProcessSerialNumber psn;         /*  8 bytes: target application PSN */
    int32_t                    bounce_type; /*  4 bytes: 1=once, 2=continuous */
} OmniMIGBounceAppTileRequest;

/* ========================================================================= */
/* 96504: SetDragStatus Request (Simple, 48 Bytes)                           */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;           /* 24 bytes */
    NDR_record_t               ndr;            /*  8 bytes */
    OmniMIGProcessSerialNumber psn;            /*  8 bytes */
    int32_t                    message;        /*  4 bytes: 1=enter, 2=move, 3=exit, 4=drop */
    int32_t                    window_changed; /*  4 bytes */
} OmniMIGSetDragStatusRequest;

/* ========================================================================= */
/* 96505: CopyPreferences Request (Complex, 56 Bytes) & Reply (56 Bytes)     */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes: client buffer */
    NDR_record_t              ndr;        /*  8 bytes */
    uint32_t                  flags;      /*  4 bytes */
} OmniMIGCopyPreferencesRequest;

typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes: OOL XML plist memory */
    NDR_record_t              ndr;        /*  8 bytes */
    kern_return_t             retCode;    /*  4 bytes: KERN_SUCCESS */
    mach_msg_type_number_t    prefsCnt;   /*  4 bytes: byte length of XML */
} OmniMIGCopyPreferencesReply;

/* ========================================================================= */
/* 96506: SetPreferences Request (Complex, 1 OOL Descriptor, 56 Bytes)       */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t prefs_desc; /* 16 bytes: OOL XML plist buffer */
    NDR_record_t              ndr;        /*  8 bytes */
    mach_msg_type_number_t    prefsCnt;   /*  4 bytes */
} OmniMIGSetPreferencesRequest;

/* ========================================================================= */
/* 96507: MinimizeWindowWithTitle Request (Complex, 72 Bytes)                */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes */
    mach_msg_body_t            body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t  title_desc; /* 16 bytes: OOL window title */
    NDR_record_t               ndr;        /*  8 bytes */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes */
    uint32_t                   wid;        /*  4 bytes */
    uint32_t                   txId;       /*  4 bytes: transaction ID */
    mach_msg_type_number_t     titleCnt;   /*  4 bytes */
} OmniMIGMinimizeWindowWithTitleRequest;

/* ========================================================================= */
/* 96508: MinimizeManyWindowsWithTitle Request (Complex, 68 Bytes)           */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes */
    mach_msg_body_t            body;      /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t  wids_desc; /* 16 bytes: OOL array of uint32_t window IDs */
    NDR_record_t               ndr;       /*  8 bytes */
    OmniMIGProcessSerialNumber psn;       /*  8 bytes */
    uint32_t                   txId;      /*  4 bytes */
    mach_msg_type_number_t     widsCnt;   /*  4 bytes: window ID count */
} OmniMIGMinimizeManyWindowsWithTitleRequest;

/* ========================================================================= */
/* 96509: RestoreWindowWithOrder Request (Simple, 56 Bytes)                  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes */
    NDR_record_t               ndr;       /*  8 bytes */
    OmniMIGProcessSerialNumber psn;       /*  8 bytes */
    uint32_t                   wid;       /*  4 bytes */
    uint32_t                   orderWid;  /*  4 bytes: relative window ID */
    int32_t                    op;        /*  4 bytes: order operation */
    uint32_t                   txId;      /*  4 bytes */
} OmniMIGRestoreWindowWithOrderRequest;

/* ========================================================================= */
/* 96511: RemoveWindow Request (Simple, 36 Bytes)                            */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} OmniMIGRemoveWindowRequest;

/* ========================================================================= */
/* 96512: UpdateWindow Request (Simple, 36 Bytes)                            */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} OmniMIGUpdateWindowRequest;

/* ========================================================================= */
/* 96515: RestoreItemAsync Request (Complex, 1 Port Descriptor, 52 Bytes)    */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;      /* 24 bytes */
    mach_msg_body_t            body;      /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t ack_port;  /* 12 bytes: client notification port */
    NDR_record_t               ndr;       /*  8 bytes */
    uint32_t                   wid;       /*  4 bytes */
} OmniMIGRestoreItemAsyncRequest;

/* ========================================================================= */
/* 96516: GetSpecialPort Request (36 Bytes) & Reply (Complex, 40 Bytes)      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           portID;     /*  4 bytes: requested port identifier */
} OmniMIGGetSpecialPortRequest;

typedef struct {
    mach_msg_header_t          head;      /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t            body;      /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t port_desc; /* 12 bytes: Mach send right */
    kern_return_t              retCode;   /*  4 bytes */
} OmniMIGGetSpecialPortReply;

/* ========================================================================= */
/* 96517: RevealWindowForShowDesktop Request (Simple, 36 Bytes)              */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} OmniMIGRevealWindowForShowDesktopRequest;

/* ========================================================================= */
/* 96518: GetContainerRect Reply (Simple, 72 Bytes)                          */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    CGRect            rect;       /* 32 bytes: on-screen tile bounding box */
    uint32_t          flags;      /*  4 bytes */
} OmniMIGGetContainerRectReply;

/* ========================================================================= */
/* 96519: Registration Request (Complex, 56 Bytes)                           */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes */
    mach_msg_body_t            body;        /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t client_port; /* 12 bytes: listener Mach receive/send right */
    NDR_record_t               ndr;         /*  8 bytes */
    uint64_t                   clientID;    /*  8 bytes: unique client token */
} OmniMIGRegisterRectNotificationRequest;

/* ========================================================================= */
/* 97008 (0x17af0): Server Geometry Push Notification (Simple, 76 Bytes)     */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes: msgh_id = 97008 */
    NDR_record_t      ndr;         /*  8 bytes */
    CGRect            dockRect;    /* 32 bytes: on-screen frame */
    int32_t           orientation; /*  4 bytes: 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes: 1=start, 2=middle, 3=end */
    uint32_t          flags;       /*  4 bytes */
} OmniMIGDockGeometryNotificationMsg;

/* ========================================================================= */
/* 96520: GetBooleanPreference Reply (Simple, 44 Bytes)                      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    boolean_t         val;        /*  4 bytes */
    uint32_t          aux;        /*  4 bytes */
} OmniMIGGetBooleanPreferenceReply;

/* ========================================================================= */
/* 96521: SetBooleanPreference Request (Simple, 40 Bytes)                    */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           key;        /*  4 bytes */
    boolean_t         val;        /*  4 bytes */
} OmniMIGSetBooleanPreferenceRequest;

/* ========================================================================= */
/* 96522: GetFloatPreference Reply (Simple, 44 Bytes)                        */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    float             val;        /*  4 bytes */
    uint32_t          aux;        /*  4 bytes */
} OmniMIGGetFloatPreferenceReply;

/* ========================================================================= */
/* 96523: SetFloatPreference Request (Simple, 44 Bytes)                      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           key;        /*  4 bytes */
    float             val;        /*  4 bytes */
} OmniMIGSetFloatPreferenceRequest;

/* ========================================================================= */
/* 96524: GetEnumPreference Reply (Simple, 44 Bytes)                         */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    int32_t           val;        /*  4 bytes */
    uint32_t          aux;        /*  4 bytes */
} OmniMIGGetEnumPreferenceReply;

/* ========================================================================= */
/* 96525: SetEnumPreference Request (Simple, 40 Bytes)                       */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    int32_t           key;        /*  4 bytes */
    int32_t           val;        /*  4 bytes */
} OmniMIGSetEnumPreferenceRequest;

/* ========================================================================= */
/* 96526: GetOrientationPreference Reply (Simple, 48 Bytes)                  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    kern_return_t     retCode;     /*  4 bytes */
    int32_t           orientation; /*  4 bytes: 1=bottom, 2=left, 3=right */
    int32_t           pinning;     /*  4 bytes: 1=start, 2=middle, 3=end */
    uint32_t          aux;         /*  4 bytes */
} OmniMIGGetOrientationPreferenceReply;

/* ========================================================================= */
/* 96527: SetOrientationPreference Request (Simple, 40 Bytes)                */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;        /* 24 bytes */
    NDR_record_t      ndr;         /*  8 bytes */
    int32_t           orientation; /*  4 bytes */
    int32_t           pinning;     /*  4 bytes */
} OmniMIGSetOrientationPreferenceRequest;

/* ========================================================================= */
/* 96528: GetWorkspacesKeyBindings Reply (Simple, 56 Bytes)                  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          slots[5];   /* 20 bytes: 5 keyboard shortcut values */
} OmniMIGGetWorkspacesKeyBindingsReply;

/* ========================================================================= */
/* 96529: SetWorkspacesKeyBindings Request (Simple, 40 Bytes)                */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          slot;       /*  4 bytes */
    uint32_t          shortcut;   /*  4 bytes */
} OmniMIGSetWorkspacesKeyBindingsRequest;

/* ========================================================================= */
/* 96530: GetWorkspacesAppBindings Reply (Simple, 72 Bytes)                  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          bindings[9];/* 36 bytes */
} OmniMIGGetWorkspacesAppBindingsReply;

/* ========================================================================= */
/* 96531: SetWorkspacesAppBindings Request (Simple, 44 Bytes)                */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          appIndex;   /*  4 bytes */
    uint64_t          spaceID;    /*  8 bytes */
} OmniMIGSetWorkspacesAppBindingsRequest;

/* ========================================================================= */
/* 96533: GetWorkspacesCountPreference Reply (Simple, 44 Bytes)              */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    kern_return_t     retCode;    /*  4 bytes */
    uint32_t          count;      /*  4 bytes */
    uint32_t          aux;        /*  4 bytes */
} OmniMIGGetWorkspacesCountReply;

/* ========================================================================= */
/* 96538: SendDragWindowMessage Request (Simple, 40 Bytes)                   */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
    CGPoint           location;   /* 16 bytes: drag point (x, y) */
} OmniMIGSendDragWindowMessageRequest;

/* ========================================================================= */
/* 96539: SetProcessBitmap Request (Complex, 1 Port Descriptor, 80 Bytes)    */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;         /* 24 bytes */
    mach_msg_body_t            body;         /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t context_port; /* 12 bytes: CAContext Mach port */
    NDR_record_t               ndr;          /*  8 bytes */
    OmniMIGProcessSerialNumber psn;          /*  8 bytes */
    uint32_t                   contextId;    /*  4 bytes */
    uint32_t                   flags;        /*  4 bytes */
    uint64_t                   reserved;     /*  8 bytes */
} OmniMIGSetProcessBitmapRequest;

/* ========================================================================= */
/* 96540: RemoveProcessBitmap Request (Simple, 40 Bytes)                     */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes */
    NDR_record_t               ndr;        /*  8 bytes */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes */
} OmniMIGRemoveProcessBitmapRequest;

/* ========================================================================= */
/* 96541: SetMinizedWindowBitmap Request (Complex, 1 Port Desc, 72 Bytes)    */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;         /* 24 bytes */
    mach_msg_body_t            body;         /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t context_port; /* 12 bytes: CAContext port */
    NDR_record_t               ndr;          /*  8 bytes */
    uint32_t                   wid;          /*  4 bytes */
    uint32_t                   contextId;    /*  4 bytes */
    uint64_t                   reserved;     /*  8 bytes */
} OmniMIGSetMinizedWindowBitmapRequest;

/* ========================================================================= */
/* 96542: RemoveMinizedWindowBitmap Request (Simple, 36 Bytes)               */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
} OmniMIGRemoveMinizedWindowBitmapRequest;

/* ========================================================================= */
/* 96543: SetTrashWindowBitmap Request (Complex, 1 Port Desc, 68 Bytes)      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;         /* 24 bytes */
    mach_msg_body_t            body;         /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t context_port; /* 12 bytes: CAContext port */
    NDR_record_t               ndr;          /*  8 bytes */
    uint32_t                   contextId;    /*  4 bytes */
    uint64_t                   reserved;     /*  8 bytes */
} OmniMIGSetTrashWindowBitmapRequest;

/* ========================================================================= */
/* 96544: SendNotification Request (Complex, 1 Port Desc, 60 Bytes)          */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;         /* 24 bytes */
    mach_msg_body_t            body;         /*  4 bytes: count = 1 */
    mach_msg_port_descriptor_t notify_port;  /* 12 bytes */
    NDR_record_t               ndr;          /*  8 bytes */
    uint32_t                   opcode;       /*  4 bytes */
    uint32_t                   data;         /*  4 bytes */
} OmniMIGSendNotificationRequest;

/* ========================================================================= */
/* 96545: AddFileToDock Request (Complex, 1 OOL Descriptor, 60 Bytes)        */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes */
    mach_msg_body_t           body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t path_desc;  /* 16 bytes: OOL UTF-8 file path */
    NDR_record_t              ndr;        /*  8 bytes */
    int32_t                   section;    /*  4 bytes */
    mach_msg_type_number_t    pathCnt;    /*  4 bytes */
} OmniMIGAddFileToDockRequest;

/* ========================================================================= */
/* 96546: _DSXSetMiniView Request (Simple, 52 Bytes)                         */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t head;       /* 24 bytes */
    NDR_record_t      ndr;        /*  8 bytes */
    uint32_t          wid;        /*  4 bytes */
    uint32_t          contextId;  /*  4 bytes */
    int32_t           pid;        /*  4 bytes */
    uint32_t          flags;      /*  4 bytes */
} OmniMIGSetMiniViewRequest;

/* ========================================================================= */
/* 96547: GetDesktopForDisplayAndSpace Reply (Complex, 1 OOL Desc, 56 Bytes) */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes: msgh_bits | MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t path_desc;  /* 16 bytes: OOL wallpaper path */
    NDR_record_t              ndr;        /*  8 bytes */
    kern_return_t             retCode;    /*  4 bytes */
    mach_msg_type_number_t    pathCnt;    /*  4 bytes */
} OmniMIGGetDesktopForDisplayAndSpaceReply;

/* ========================================================================= */
/* 96548: SetDesktopForDisplayAndSpace Request (Complex, 1 OOL Desc, >72 B)  */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t         head;       /* 24 bytes */
    mach_msg_body_t           body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t path_desc;  /* 16 bytes: OOL wallpaper path */
    NDR_record_t              ndr;        /*  8 bytes */
    uint64_t                  spaceID;    /*  8 bytes */
    uuid_t                    displayUUID;/* 16 bytes */
    mach_msg_type_number_t    pathCnt;    /*  4 bytes */
} OmniMIGSetDesktopForDisplayAndSpaceRequest;

/* ========================================================================= */
/* 96549: SetProcessLabel Request (Complex, 1 OOL Descriptor, 116 Bytes)     */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes */
    mach_msg_body_t            body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t  label_desc; /* 16 bytes: OOL UTF-8 label string */
    NDR_record_t               ndr;        /*  8 bytes */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes */
    mach_msg_type_number_t     labelCnt;   /*  4 bytes */
    double                     coords[6];  /* 48 bytes: 6 x double layout anchors */
    uint32_t                   badgeStyle; /*  4 bytes */
} OmniMIGSetProcessLabelRequest;

/* ========================================================================= */
/* 96550: SetWindowLabel Request (Complex, 1 OOL Descriptor, 120 Bytes)      */
/* ========================================================================= */
typedef struct {
    mach_msg_header_t          head;       /* 24 bytes */
    mach_msg_body_t            body;       /*  4 bytes: count = 1 */
    mach_msg_ool_descriptor_t  label_desc; /* 16 bytes: OOL UTF-8 label string */
    NDR_record_t               ndr;        /*  8 bytes */
    OmniMIGProcessSerialNumber psn;        /*  8 bytes */
    uint32_t                   wid;        /*  4 bytes */
    mach_msg_type_number_t     labelCnt;   /*  4 bytes */
    double                     coords[6];  /* 48 bytes: 6 x double layout anchors */
    uint32_t                   badgeStyle; /*  4 bytes */
} OmniMIGSetWindowLabelRequest;

#pragma pack(pop)
```

---

### 1.4 Zero Stub Remediation & Calling Hazard Analysis

OmniBlack strictly enforces a **Zero Stub Policy**. Previous naive Mach responder stubs implemented blanket fallbacks:
```c
// DANGEROUS ZERO-STUB ANTI-PATTERN:
default: {
    mig_reply_error_t *simpleReply = (mig_reply_error_t *)reply;
    simpleReply->Head.msgh_size = sizeof(mig_reply_error_t); // 36 bytes
    simpleReply->Head.msgh_id = req->msgh_id + 100;
    simpleReply->retCode = KERN_SUCCESS;
    return KERN_SUCCESS;
}
```

#### Why This Crashes and Freezes the macOS GUI:
1. **Unmarshaling Memory Corruption**: When an AppKit client calls `GetContainerRect` (96518), the caller's MIG stub allocates a 72-byte stack frame. If the server replies with a 36-byte message declaring `retCode = KERN_SUCCESS`, the client reads uninitialized memory for `CGRect`, resulting in `NaN` or wildly distorted window geometries.
2. **Mach Port Right Invalidation**: When a client calls `GetSpecialPort` (96516), it expects a complex message with a valid `mach_msg_port_descriptor_t`. If the server returns a simple 36-byte reply with `KERN_SUCCESS`, the client's MIG deserializer attempts to unmarshal a non-existent descriptor and aborts with `MIG_TYPE_ERROR` (-300), crashing the client application.
3. **Out-of-Line Memory Leaks and Traps**: When calling `CopyPreferences` (96505) or `GetDesktopForDisplayAndSpace` (96547), the client expects an OOL memory descriptor. Missing descriptors trigger `vm_deallocate` panics.
4. **The 11 Deprecated Slots Must Return `MIG_BAD_ID` (-303)**:
   For routines 96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, and 96551, the server MUST return `MIG_BAD_ID` (-303) in `simpleReply->retCode`. Emulators that return `KERN_SUCCESS` on these slots confuse caller state machines into expecting modern responses from dead legacy codepaths.

---

## 2. Modern XPC Mach Services


### 2.1 Service `com.apple.dock.spaces`

- **Mach Bootstrap Name**: `com.apple.dock.spaces`
- **Handler Function**: `0x1001805ac`
- **Required Entitlement**: `com.apple.private.dock.spaces`
- **Description**: Modern XPC Mach service handling high-level space transitions, display space queries, and animation synchronization.

| Opcode | Name | Request Keys | Reply Keys | Description |
|---|---|---|---|---|
| 1 | `StateNotificationOrAsyncWorker` | `add, switching, spid, subspid, duration, animating, reduced` | `success, duration, spid` | Dispatches asynchronous workspace notifications (e.g. space addition, active switch animation progress). |
| 2 | `SwitchDisplaySpace` | `displayUUID, spid` | `success, spid` | Executes space switch on the physical or virtual display specified by displayUUID. |

### 2.2 Service `com.apple.dock.fullscreen`

- **Mach Bootstrap Name**: `com.apple.dock.fullscreen`
- **Handler Function**: `0x10017e160`
- **Jump Table Base**: `0x10002a76c`
- **Required Entitlement**: `com.apple.private.dock.spaces`
- **Description**: Modern XPC Mach service implementing a 20-opcode dispatch jump table governing fullscreen spaces, split view tiles, and Stage Manager window association.

| Opcode | Handler | Name | Message Keys | Description |
|---|---|---|---|---|
| 1 | `0x10017e28c` | `QueryDisplayFullscreenState` | `displayUUID` | Queries fullscreen space active status on target display. |
| 2 | `0x10017e304` | `EnterFullscreen` | `spid, wid, displayUUID` | Transitions single window into dedicated fullscreen space. |
| 3 | `0x10017e3a8` | `ExitFullscreen` | `spid, exitForClose` | Restores window from fullscreen space back to standard desktop. |
| 4 | `0x10017e460` | `RenameSpace` | `spid, subspid, name` | Updates title label of fullscreen or split-tile space. |
| 5 | `0x10017ea4c` | `CreateFullscreenSpace` | `displayUUID, uuid, subspid` | Allocates managed fullscreen space structure. |
| 6 | `0x10017ea90` | `MoveSpace` | `spid, targetIndex` | Reorders space within Mission Control space bar. |
| 7 | `0x10017eacc` | `DestroySpace` | `uuid, subspid` | Tears down managed fullscreen space and migrates child windows. |
| 8 | `0x10017eb20` | `SetSpaceTransform` | `spid, transform` | Applies affine transformation to all windows on space during transition. |
| 9 | `0x10017eb7c` | `SetSpaceAlpha` | `spid, alpha` | Sets space-wide opacity during cross-fade. |
| 10 | `0x10017ebd8` | `SetWindowLevel` | `wid, level` | Overrides window layer level for fullscreen presentation. |
| 11 | `0x10017ec0c` | `SetSpaceShape` | `spid, shape` | Sets clipping region for space container. |
| 12 | `0x10017ec44` | `AssociateWindows` | `spid, subspid, dawindows, backgroundWindows` | Associates Stage Manager window sets with active space. |
| 13 | `0x10017ecd0` | `RemoveWindowFromSpace` | `spid, wid` | Detaches window from managed fullscreen space. |
| 14 | `0x10017ed24` | `AddWindowToSpace` | `spid, subspid, dawindows, wid` | Appends window to fullscreen space window list. |
| 15 | `0x10017edb8` | `ReorderSpaceWindows` | `spid, dawindows` | Re-indexes z-order of windows inside fullscreen space. |
| 16 | `0x10017ee34` | `MoveWindowToSpace` | `wid, spid` | Migrates window to target fullscreen or desktop space. |
| 17 | `0x10017eeec` | `TileWindowSide` | `wid, spid, left` | Tiles window to left or right half of split space. |
| 18 | `0x10017efdc` | `EnterSplitView` | `wid, left` | Initializes two-window side-by-side split screen view. |
| 19 | `0x10017f084` | `SwitchToSpace` | `spid, subspid` | Switches focus and display viewport to fullscreen space. |
| 20 | `0x10017f39c` | `CreateChildTileSpace` | `wid, parentspid, subspid` | Creates secondary child tile within existing split space. |
