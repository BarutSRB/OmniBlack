# Dock.app Reverse Engineering Catalog

Generated automatically via Ghidra Headless Analyzer.

## 1. MIG Mach Service Dispatch Table (`com.apple.dock.server`)

- **Subsystem Name**: `com.apple.dock.server`
- **Subsystem Table Address**: `0x1002bc698` (Slice 0 file offset `0x2c2698` in `__DATA_CONST.__const` / unslid `0x10039a880`)
- **Server Demuxer Routine**: `dock_server_routine` at `0x1000af718`
- **Total Routine Slots**: 52 (exactly **41 active implementations**, **11 deprecated slots** returning `MIG_BAD_ID` -303)
- **Geometry Push Notification**: Routine ID `97008` (`0x17af0`), simple 76-byte message dispatched to clients registered via Routine 96519.

| Msg ID | Routine Name | Server Stub | Implementation | Complex Req? | Req Size (Bytes) | Max Reply (Bytes) | Complex Reply? | Argc | Description & Parameters |
|--------|--------------|-------------|----------------|---|---|---|---|---|---|
| **96500** | `SetItemTitle` | `0x1000af75c` | `0x100056664` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 4 | Sets tooltip/hover label badge. `wid: u32`, `title: OOL char*`, `titleCnt: u32`. |
| **96501** | `BounceAppTile` | `0x1000af7f4` | `0x100056340` | No | 44 (or var to 1024) | 36 | No | 11 | Triggers Dock bounce. Dual ABI: PSN (44B) or inline bundle string + `bounce_type: i32`. |
| 96502 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96503 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96504** | `SetDragStatus` | `0x1000af8f8` | `0x100024138` | No | 48 (`0x30`) | 36 | No | 13 | Notifies drag state over Dock tile. `psn: 8B`, `message: i32`, `window_changed: i32`. |
| **96505** | `CopyPreferences` | `0x1000af998` | `0x100059fdc` | **Yes (1 OOL)** | 56 (`0x38`) | 56 | **Yes (1 OOL)** | 5 | Queries persistent preferences XML plist via OOL memory. |
| **96506** | `SetPreferences` | `0x1000afa7c` | `0x10005a388` | **Yes (1 OOL)** | 56 (`0x38`) | 36 | No | 3 | Deserializes XML property list and updates persistent preferences. |
| **96507** | `MinimizeWindowWithTitle` | `0x1000afb10` | `0x1000568d0` | **Yes (1 OOL)** | 72 (`0x48`) | 36 | No | 15 | Single window minimize. `psn: 8B`, `wid: u32`, `titleCnt: u32`, `txId: u32`, `title: OOL char*`. |
| **96508** | `MinimizeManyWindowsWithTitle`| `0x100024774` | `0x1000253b4` | **Yes (1 OOL)** | 68 (`0x44`) | 36 | No | 14 | Batch minimize multiple windows. `psn: 8B`, `widsCnt: u32`, `txId: u32`, `wids: OOL u32*`. |
| **96509** | `RestoreWindowWithOrder` | `0x1000afbe8` | `0x100057290` | No | 56 (`0x38`) | 36 | No | 15 | Unminimizes window and orders relative to peer. `psn: 8B`, `wid: u32`, `orderWid: u32`, `op: i32`, `txId: u32`. |
| 96510 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96511** | `RemoveWindow` | `0x1000afc8c` | `0x100057c4c` | No | 36 (`0x24`) | 36 | No | 10 | Destroys minimized dock proxy item. `wid: u32`. |
| **96512** | `UpdateWindow` | `0x1000afd28` | `0x100057dd0` | No | 36 (`0x24`) | 36 | No | 10 | Requests thumbnail update for minimized window. `wid: u32`. |
| 96513 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96514 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96515** | `RestoreItemAsync` | `0x1000afdc4` | `0x1000a5c64` | **Yes (1 Port)**| 52 (`0x34`) | 36 | No | 3 | Asynchronously unminimizes window without waiting for animation. `wid: u32`. |
| **96516** | `GetSpecialPort` | `0x1000afe50` | `0x100058e54` | No | 36 (`0x24`) | 40 (`0x28`) | **Yes (1 Port)** | 11 | Returns special Mach communication port. Request: `id: i32`. Reply: `port: mach_port_t`. |
| **96517** | `RevealWindowForShowDesktop` | `0x1000aff1c` | `0x100059278` | No | 36 (`0x24`) | 36 | No | 2 | Temporarily reveals window during Show Desktop / Expose mode. `wid: u32`. |
| **96518** | `GetContainerRect` | `0x1000aff80` | `0x100057f20` | No | Variable (>40B) | 72 (`0x48`) | No | 4 | Returns screen bounding box of Dock tile. Request: inline path. Reply: `CGRect` (32B) + flags. |
| **96519** | `GetRectAndOrientation` | `0x10000b0d4` | `0x10000b3c0` | **Yes (1 Port)**| 56 (`0x38`) | 36 | No | 4 | **Client Registration Handshake**. Registers listener Mach port for Dock geometry changes. Triggers push `0x17af0` (97008). |
| **96520** | `GetBooleanPreference` | `0x1000b0044` | `0x100059314` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads boolean preference (autohide=1, magnification=2). Reply: `val: boolean_t`, `aux: u32`. |
| **96521** | `SetBooleanPreference` | `0x1000b00cc` | `0x1000593d4` | No | 40 (`0x28`) | 40 | No | 4 | Writes boolean preference. `key: i32`, `val: boolean_t`. |
| **96522** | `GetFloatPreference` | `0x1000b0150` | `0x100059644` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads float preference (tilesize=1, largesize=2). Reply: `val: float`, `aux: u32`. |
| **96523** | `SetFloatPreference` | `0x1000b01d8` | `0x1000596fc` | No | 44 (`0x2C`) | 40 | No | 5 | Writes float preference. `key: i32`, `val: float`. |
| **96524** | `GetEnumPreference` | `0x1000b0264` | `0x100059bf4` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads enum preference (mineffect: genie=1, scale=2, suck=3). Reply: `val: i32`, `aux: u32`. |
| **96525** | `SetEnumPreference` | `0x1000b02ec` | `0x100059cac` | No | 40 (`0x28`) | 40 | No | 4 | Writes enum preference. `key: i32`, `val: i32`. |
| **96526** | `GetOrientationPreference`| `0x1000b0370` | `0x100059dd8` | No | 24 (`0x18`) | 48 (`0x30`) | No | 4 | Reads edge orientation. Reply: `orientation: i32` (1=bottom, 2=left, 3=right), `pinning: i32`, `aux: u32`. |
| **96527** | `SetOrientationPreference`| `0x1000b03f4` | `0x100059e90` | No | 40 (`0x28`) | 40 | No | 4 | Sets edge orientation and pinning. `orientation: i32`, `pinning: i32`. |
| **96528** | `GetWorkspacesKeyBindings`| `0x1000b0478` | `0x100095100` | No | 24 (`0x18`) | 56 (`0x38`) | No | 6 | Reads Spaces keyboard shortcut configuration. Reply: 5 x uint32 key slots. |
| **96529** | `SetWorkspacesKeyBindings`| `0x1000b0504` | `0x1000951ac` | No | 40 (`0x28`) | 40 | No | 4 | Writes Spaces keyboard shortcuts. |
| **96530** | `GetWorkspacesAppBindings`| `0x1000b0588` | `0x1000951f0` | No | 24 (`0x18`) | 72 (`0x48`) | No | 10 | Reads application-to-Space bindings dictionary. Reply: bindings slots. |
| **96531** | `SetWorkspacesAppBindings`| `0x1000b0630` | `0x1000952d0` | No | 44 (`0x2C`) | 40 | No | 5 | Updates application-to-Space bindings dictionary. |
| 96532 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96533** | `GetWorkspacesCountPreference`| `0x1000b06b8`| `0x1000580cc` | No | 24 (`0x18`) | 44 (`0x2C`) | No | 3 | Reads total count of user desktop spaces. Reply: `count: u32`, `aux: u32`. |
| 96534 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96535 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96536 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| 96537 | `<deprecated/null>` | `0x0` | `null` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303). |
| **96538** | `SendDragWindowMessage` | `0x1000b0738` | `0x10005a634` | No | 40 (`0x28`) | 36 | No | 3 | Forwards window drag location to Dock for drop-zone highlighting. `wid: u32`, `point: CGPoint`. |
| **96539** | `SetProcessBitmap` | `0x1000b0798` | `0x10005817c` | **Yes (1 Port)**| 80 (`0x50`) | 36 | No | 9 | Sets custom CAContext surface for application tile. `psn: 8B`, `contextId: u32`. |
| **96540** | `RemoveProcessBitmap` | `0x1000b0838` | `0x10005826c` | No | 40 (`0x28`) | 36 | No | 3 | Resets custom dock tile back to application icon. `psn: 8B`. |
| **96541** | `SetMinizedWindowBitmap`| `0x1000271a4` | `0x100027dac` | **Yes (1 Port)**| 72 (`0x48`) | 36 | No | 7 | Sets custom CAContext live snapshot for minimized window. `wid: u32`, `contextId: u32`. |
| **96542** | `RemoveMinizedWindowBitmap`|`0x100028524` | `0x100029164` | No | 36 (`0x24`) | 36 | No | 2 | Clears custom live snapshot for minimized window. `wid: u32`. |
| **96543** | `SetTrashWindowBitmap` | `0x1000b089c` | `0x1000589d0` | **Yes (1 Port)**| 68 (`0x44`) | 36 | No | 6 | Sets custom trash tile icon surface. `contextId: u32`. |
| **96544** | `SendNotification` | `0x1000b0938` | `0x100058bc4` | **Yes (1 Port)**| 60 (`0x3C`) | 36 | No | 4 | Dispatches generic system notification event to Dock run loop. `opcode: u32`, `data: u32`. |
| **96545** | `AddFileToDock` | `0x1000b09d0` | `0x100058f68` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 12 | Adds persistent item to Dock bar. `path: OOL char*`, `section: i32`. |
| **96546** | `_DSXSetMiniView` | `0x1000b0aa0` | `0x100059130` | No | 52 (`0x34`) | 36 | No | 14 | Attaches live mini-view overlay window to dock icon. `wid: u32`, `contextId: u32`, `pid: i32`. |
| **96547** | `GetDesktopForDisplayAndSpace`|`0x1000b0b44`| `0x1000a84d8` | No | Variable (>48B) | 56 (`0x38`) | **Yes (1 OOL)** | 14 | Queries wallpaper picture path for display and space UUID. Reply: OOL path string. |
| **96548** | `SetDesktopForDisplayAndSpace`|`0x1000b0c98`| `0x1000a869c` | **Yes (1 OOL)** | Variable (>72B) | 36 | No | 14 | Sets desktop wallpaper picture path for display and space UUID. |
| **96549** | `SetProcessLabel` | `0x1000b0dec` | `0x100058304` | **Yes (1 OOL)** | 116 (`0x74`)| 36 | No | 18 | Sets text badge on app icon. `psn: 8B`, `labelCnt: u32`, 6 x double floats, `label: OOL char*`. |
| **96550** | `SetWindowLabel` | `0x1000b0e94` | `0x1000588b8` | **Yes (1 OOL)** | 120 (`0x78`)| 36 | No | 19 | Sets text badge on minimized window. `psn: 8B`, `wid: u32`, `labelCnt: u32`, 6 x double floats. |
| 96551 | `<deprecated/null>` | `0x0` | `0x10005864c` | — | 0 | 0 | — | 0 | Deprecated recents routine slot in macOS 27.2. Returns `MIG_BAD_ID` (-303). |


## 2. Key SkyLight Functions Imported and Call Sites
| SkyLight API | Referenced In Dock | Functionality |
|--------------|--------------------|---------------|
| `CGSManagedDisplaySetCurrentSpace` | 1 callers | DisplayServer mutation/transaction |
| `CGSManagedDisplaySetIsAnimating` | 1 callers | DisplayServer mutation/transaction |
| `CGSManagedDisplaysCopyRoleWindows` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceAddOwner` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceAddWindowsAndRemoveFromSpaces` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCanCreateTile` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceClientDrivenMoveSpacersToPoint` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCopyManagedShape` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCopyName` | 2 callers | DisplayServer mutation/transaction |
| `CGSSpaceCopyOwners` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCopyShape` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCopyTileSpaces` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCopyValues` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCreate` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceCreateTile` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceDestroy` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceGetAbsoluteLevel` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceGetRect` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceGetSizeForProposedTile` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceGetTransform` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceGetType` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceMoveSpacersToPoint` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpacePreferCurrentDisplay` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceRemoveOwner` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceResetMenuBar` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetAbsoluteLevel` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetFrontPSN` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetName` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetOwners` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetShape` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetTransform` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceSetValues` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceTileMoveToSpaceAtIndex` | 1 callers | DisplayServer mutation/transaction |
| `CGSSpaceWithName` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionAddPostDecodeAction` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionAddWindowToSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionAddWindowToSpaceAndRemoveFromSpaces` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionBatchReassociateWindowsToSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionClearMenuBarSystemOverrideAlphas` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionClearWindowLockedBounds` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionClearWindowSystemLevel` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionCommit` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionCommitUsingMethod` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionCreate` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionDeferWindowMoveEvents` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionDestroySpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionGetFencingContext` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionHideSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionMoveWindowWithGroup` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionMoveWindowsToManagedSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionOrderWindow` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionOrderWindowGroup` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionOverrideAppSleepNotifications` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionPostBroadcastNotification` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionPostNotificationToConnection` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionRemoveWindowFromSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionResetSpaceMenuBar` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetClientAdvisory` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetEventCapture` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetManagedDisplayCurrentSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetManagedDisplayIsAnimating` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetMenuBarSystemOverrideAlpha` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSafeApertureOverride` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSafeApertureSpaceReveal` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSpaceAbsoluteLevel` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSpaceAlpha` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSpaceOrderingWeight` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSpaceShape` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSpaceTransform` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetSurfaceLayerBackingOptions` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowAlpha` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowBrightness` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowGlobalClipShape` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowLevel` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowLockedBounds` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowProperty` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowResolution` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowShape` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowSubLevel` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowSystemAlpha` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowSystemLevel` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowTags` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowTransform` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSetWindowWarp` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionShowSpace` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionSpaceTileMoveToSpaceAtIndex` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionUpdateRegion` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionWait` | 1 callers | DisplayServer mutation/transaction |
| `SLSTransactionWillSwitchSpaces` | 1 callers | DisplayServer mutation/transaction |

## 3. Spaces & Mission Control Classes and Selectors

### Class `DockBar`
- `handleDockEventMinimizeWindow:context:`
- `handleDockEventMinimizeWindows:animate:context:`
- `handleDockEventMaximizeWindow:transactionID:animateWindow:context:`
- `handleDockEventMaximizeWindowWithOrder:orderWindow:op:transactionID:animateWindow:context:`
- `handleDockEventMaximizeWindows:orderList:opList:count:transactionID:animateWindows:context:`
- `handleDockEventUpdateMinimizeWindow:context:`
- `handleDockEventWindowUnregistered:context:`
- `handleDockEventWindowSetTitle:title:context:`
- `handleDockEventDisplayChanged:`
- `handleDockEventOrientationChanged:context:`

### Class `DockNotificationCenterConnection`

### Class `DockSidecarConnection`

### Class `ECCGSSpace`
- `spaceID`
- `displayID`
- `shape`
- `transform`

### Class `ManagedSpace`
- `initWithUUID:spid:`
- `initWithDictionary:spid:`
- `name`
- `setName:`
- `uuid`
- `spid`
- `oldspace`
- `fullscreen`
- `userSpace`
- `suppressesDock`

### Class `Spaces`
- `initWithEnvironment:`
- `activate`
- `currentSpaces`
- `allUserSpaces`
- `displays`
- `anySwitchingOccurring`
- `switchToPreviousSpace:`
- `switchToNextSpace:`
- `switchToUserSpace:`
- `switchToNextSpaceForApplication:`
- `switchToSpaceForApplicationLaunch:psn:orderedFrontWithNoWindows:`
- `spaceWithUUID:`
- `currentSpaceForDisplay:`
- `currentSpaceForDisplayUUID:`
- `firstUserSpaceForDisplay:`
- `displayForSPID:`
- `spacesForDisplay:`
- `currentSpaceOfDisplayThatContainsWindow:`
- `bindingForBundleID:`
- `setBinding:forBundleID:`
- `clearBindingForBundleID:`
- `handleDisplayReconfig`
- `refreshSpacesIfNeeded`
- `containsWindows:options:setTags:clearTags:spaces:`
- `handleWorkspacesWindowDragDidStartWithData:`
- `handleWorkspacesWindowDragDidEndWithData:`
- `handleWorkspacesShowSpaceForProcessWithRecord:`
- `fluidGestureStart:`
- `fluidGestureProgress:`
- `fluidGestureEnd:`

### Class `WALayerKitWindow`

### Class `WAWindow`

### Class `WindowDragController`

---

## 4. Launchd Bootstrap Service Lifecycle & `HideUntilCheckIn: true` (macOS 27.2)

In macOS 27.2, `/System/Library/LaunchAgents/com.apple.dock.plist` retains:

```plist
<key>MachServices</key>
<dict>
    <key>com.apple.dock.server</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.dock.spaces</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.dock.fullscreen</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
</dict>
```

### Implications for OmniBlack
1. **Bootstrap Lookup Gating**: Attempting `bootstrap_look_up` on `com.apple.dock.server` before Dock has completed its `bootstrap_check_in()` yields `BOOTSTRAP_UNKNOWN_SERVICE` (1100). OmniBlack's client layer must treat this as a transient bootstrap delay rather than a fatal configuration failure.
2. **Watchdog Port Reclamation**: When supervising or intercepting Dock restart cycles, `omniblack-watchdog` waits for genuine port check-in confirmation using Mach port death notifications (`MACH_RCV_NOTIFY` / `MACH_NOTIFY_DEAD_NAME`) before attempting reconnection.
3. **No Port Spoofing**: Because launchd owns the rendezvous names until explicit check-in by the designated Dock job, third-party processes cannot register fake endpoints or shadow Dock's MIG handlers.

