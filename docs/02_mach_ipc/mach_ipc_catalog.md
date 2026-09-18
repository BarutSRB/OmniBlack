# macOS Dock Mach IPC and Modern XPC Catalog

Extracted via Ghidra 12.1.2 Headless Analyzer from `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (arm64e).

## 1. MIG Subsystem: `com.apple.dock.server`

- **Service Port Name**: `com.apple.dock.server`
- **MIG Subsystem Table Address**: `0x10039a880` (offset `0x39a880` in `__DATA_CONST.__const`)
- **Message Range**: 96500 to 96551 (52 slots total, 42 active, 10 deprecated/null)
- **Dispatcher Entry**: `0x1000ba8fc`

| MsgID | Routine Name | Stub Address | Impl Address | Min Req | Max Reply | Complexity | Description |
|---|---|---|---|---|---|---|---|
| 96500 | `SetItemTitle` | `0x1000ba940` | `0x100056664` | 60B | 36B | simple | Updates the tooltip/hover label badge for an application tile or minimized window in the Dock. |
| 96501 | `BounceAppTile` | `0x1000ba9d8` | `0x100056340` | 40B | 36B | simple | Triggers the macOS Dock bounce animation for an application dock icon. |
| 96502 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. Returns MIG_BAD_ID (-303). |
| 96503 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. Returns MIG_BAD_ID (-303). |
| 96504 | `SetDragStatus` | `0x1000baadc` | `0x100024138` | 48B | 36B | simple | Informs the Dock that a drag-and-drop session over the Dock or an app icon has changed state. |
| 96505 | `CopyPreferences` | `0x1000bab7c` | `0x100059fdc` | 32B | 56B | complex | Serializes and returns current Dock preferences (autohide, magnification, orientation, tile size) via Out-Of-Line Mach memory. |
| 96506 | `SetPreferences` | `0x1000bac60` | `0x10005a388` | 40B | 36B | complex | Deserializes XML property list and updates persistent Dock preferences. |
| 96507 | `MinimizeWindowWithTitle` | `0x1000bacf4` | `0x1000568d0` | 64B | 36B | simple | Initiates minimization animation for a single window with title badge into the right/bottom side of the Dock. |
| 96508 | `MinimizeManyWindowsWithTitle` | `0x1000252e0` | `0x1000253b4` | 56B | 36B | complex | Batch-minimizes multiple windows belonging to the specified PSN with synchronized genie/scale animation. |
| 96509 | `RestoreWindowWithOrder` | `0x1000badcc` | `0x100057290` | 60B | 36B | simple | Restores a minimized window from the Dock and orders it relative to a target window in WindowServer. |
| 96510 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. Returns MIG_BAD_ID (-303). |
| 96511 | `RemoveWindow` | `0x1000bae70` | `0x100057c4c` | 36B | 36B | simple | Removes a minimized or proxy window item from Dock tracking when destroyed by client process. |
| 96512 | `UpdateWindow` | `0x1000baf0c` | `0x100057dd0` | 36B | 36B | simple | Notifies Dock that a minimized window's contents or attributes have changed and thumbnail needs refreshing. |
| 96513 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. Returns MIG_BAD_ID (-303). |
| 96514 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. Returns MIG_BAD_ID (-303). |
| 96515 | `RestoreItemAsync` | `0x1000bafa8` | `0x1000a5c64` | 36B | 36B | simple | Asynchronously unminimizes a window without waiting for animation completion. |
| 96516 | `GetSpecialPort` | `0x1000bb034` | `0x100058e54` | 36B | 44B | complex | Returns special Mach communication ports managed by Dock. |
| 96517 | `RevealWindowForShowDesktop` | `0x1000bb100` | `0x100059278` | 36B | 36B | simple | Temporarily reveals and orders a single window during Show Desktop / Expose mode without exiting expose. |
| 96518 | `GetContainerRect` | `0x1000bb164` | `0x100057f20` | 40B | 72B | simple | Returns the screen coordinate bounding box of the Dock tile corresponding to the given file or bundle path. |
| 96519 | `GetRectAndOrientation` | `0x10000b334` | `0x10000b3c0` | 32B | 72B | simple | Queries Dock window screen frame rectangle, edge orientation, and pinning mode. |
| 96520 | `GetBooleanPreference` | `0x1000bb228` | `0x100059314` | 36B | 44B | simple | Queries a boolean Dock preference key. |
| 96521 | `SetBooleanPreference` | `0x1000bb2b0` | `0x1000593d4` | 40B | 40B | simple | Sets a boolean Dock preference key and triggers immediate UI reconfiguration. |
| 96522 | `GetFloatPreference` | `0x1000bb334` | `0x100059644` | 36B | 44B | simple | Queries float Dock preference (e.g. tile size or magnification large size). |
| 96523 | `SetFloatPreference` | `0x1000bb3bc` | `0x1000596fc` | 40B | 40B | simple | Sets float Dock preference. |
| 96524 | `GetEnumPreference` | `0x1000bb448` | `0x100059bf4` | 36B | 44B | simple | Queries enum Dock preference (e.g. minimize effect: genie=1, scale=2, suck=3). |
| 96525 | `SetEnumPreference` | `0x1000bb4d0` | `0x100059cac` | 40B | 40B | simple | Sets enum Dock preference. |
| 96526 | `GetOrientationPreference` | `0x1000bb554` | `0x100059dd8` | 32B | 44B | simple | Queries current screen edge attachment orientation. |
| 96527 | `SetOrientationPreference` | `0x1000bb5d8` | `0x100059e90` | 40B | 40B | simple | Sets screen edge orientation and pinning position. |
| 96528 | `GetWorkspacesKeyBindings` | `0x1000bb65c` | `0x100095100` | 32B | 56B | complex | Queries serialized keyboard shortcut bindings for Spaces and Mission Control. |
| 96529 | `SetWorkspacesKeyBindings` | `0x1000bb6e8` | `0x1000951ac` | 40B | 40B | complex | Updates Spaces keyboard shortcuts. |
| 96530 | `GetWorkspacesAppBindings` | `0x1000bb76c` | `0x1000951f0` | 32B | 72B | complex | Queries application-to-Space assignment dictionary (bundle identifier -> space UUID). |
| 96531 | `SetWorkspacesAppBindings` | `0x1000bb814` | `0x1000952d0` | 40B | 40B | complex | Updates application-to-Space assignment dictionary. |
| 96532 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. Returns MIG_BAD_ID (-303). |
| 96533 | `GetWorkspacesCountPreference` | `0x1000bb89c` | `0x1000580cc` | 32B | 44B | simple | Returns total count of user desktop spaces configured in Dock. |
| 96534 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. |
| 96535 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. |
| 96536 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. |
| 96537 | `<unused/null>` | `null` | `null` | 0B | 0B | none | Deprecated legacy routine slot in MIG subsystem. |
| 96538 | `SendDragWindowMessage` | `0x1000bb91c` | `0x10005a634` | 48B | 36B | simple | Forwards window drag location to Dock for drop-zone and hot-corner highlighting. |
| 96539 | `SetProcessBitmap` | `0x1000bb97c` | `0x10005817c` | 48B | 36B | simple | Sets a custom CAContext / surface bitmap for an application's Dock tile. |
| 96540 | `RemoveProcessBitmap` | `0x1000bba1c` | `0x10005826c` | 40B | 36B | simple | Resets custom dock tile back to standard application icon. |
| 96541 | `SetMinizedWindowBitmap` | `0x100027d10` | `0x100027dac` | 48B | 36B | simple | Sets custom live preview surface for a minimized window item. |
| 96542 | `RemoveMinizedWindowBitmap` | `0x100029100` | `0x100029164` | 36B | 36B | simple | Clears custom live preview surface for a minimized window item. |
| 96543 | `SetTrashWindowBitmap` | `0x1000bba80` | `0x1000589d0` | 44B | 36B | simple | Sets custom trash tile icon/badge surface. |
| 96544 | `SendNotification` | `0x1000bbb1c` | `0x100058bc4` | 44B | 36B | simple | Dispatches generic system notification event to Dock run loop. |
| 96545 | `AddFileToDock` | `0x1000bbbb4` | `0x100058f68` | 48B | 44B | simple | Adds a persistent file, folder, or application tile to the Dock bar. |
| 96546 | `_DSXSetMiniView` | `0x1000bbc84` | `0x100059130` | 48B | 36B | simple | Attaches a live mini-view overlay window to an application dock tile (e.g. media player controls). |
| 96547 | `GetDesktopForDisplayAndSpace` | `0x1000bbd28` | `0x1000a84d8` | 56B | 72B | simple | Queries the wallpaper picture path configured for the specified display and space ID. |
| 96548 | `SetDesktopForDisplayAndSpace` | `0x1000bbe7c` | `0x1000a869c` | 64B | 36B | simple | Sets the wallpaper picture path for the specified display and space ID. |
| 96549 | `SetProcessLabel` | `0x1000bbfd0` | `0x100058304` | 56B | 36B | simple | Sets a badge string on an application dock tile. |
| 96550 | `SetWindowLabel` | `0x1000bc078` | `0x1000588b8` | 60B | 36B | simple | Sets a badge string on a minimized window tile. |
| 96551 | `SetProcessRecents` | `0x1000bc130` | `0x10005864c` | 40B | 36B | complex | Updates the list of recent document URLs shown in the application tile context menu. |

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
- **Descriptor Type**: `5` | **Min Size**: `40` bytes | **Max Reply**: `36` bytes
- **Description**: Updates the list of recent document URLs shown in the application tile context menu.
- **Parameters**:
  - `dock_port` (`mach_port_t`, direction: `in`): Mach port for com.apple.dock.server
  - `psn` (`ProcessSerialNumber`, direction: `in`): PSN of application
  - `plistCnt` (`mach_msg_type_number_t`, direction: `in`): Length of recents array data
  - `plistData` (`uint8_t *`, direction: `in`): OOL data containing CFArray of recent document URLs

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
