# Dock.app Reverse Engineering Catalog

Generated automatically via Ghidra Headless Analyzer.

## 1. MIG Mach Service Dispatch Table (`com.apple.dock.server`)
| Msg ID | Routine Name | Server Stub | Implementation | Desc Type | Min Size |
|--------|--------------|-------------|----------------|-----------|----------|
| 96500 | SetItemTitle | `0x1000ba940` | `0x100056664` | 4 | 0 |
| 96501 | BounceAppTile | `0x1000ba9d8` | `0x100056340` | 11 | 0 |
| 96502 | <unused/null> | `null` | `null` | 0 | 0 |
| 96503 | <unused/null> | `null` | `null` | 0 | 0 |
| 96504 | SetDragStatus | `0x1000baadc` | `0x100024138` | 13 | 0 |
| 96505 | CopyPreferences | `0x1000bab7c` | `0x100059fdc` | 5 | 0 |
| 96506 | SetPreferences | `0x1000bac60` | `0x10005a388` | 3 | 0 |
| 96507 | MinimizeWindowWithTitle | `0x1000bacf4` | `0x1000568d0` | 15 | 0 |
| 96508 | MinimizeManyWindowsWithTitle | `0x1000252e0` | `0x1000253b4` | 14 | 0 |
| 96509 | RestoreWindowWithOrder | `0x1000badcc` | `0x100057290` | 15 | 0 |
| 96510 | <unused/null> | `null` | `null` | 0 | 0 |
| 96511 | RemoveWindow | `0x1000bae70` | `0x100057c4c` | 10 | 0 |
| 96512 | UpdateWindow | `0x1000baf0c` | `0x100057dd0` | 10 | 0 |
| 96513 | <unused/null> | `null` | `null` | 0 | 0 |
| 96514 | <unused/null> | `null` | `null` | 0 | 0 |
| 96515 | RestoreItemAsync | `0x1000bafa8` | `0x1000a5c64` | 3 | 0 |
| 96516 | GetSpecialPort | `0x1000bb034` | `0x100058e54` | 11 | 0 |
| 96517 | RevealWindowForShowDesktop | `0x1000bb100` | `0x100059278` | 2 | 0 |
| 96518 | GetContainerRect | `0x1000bb164` | `0x100057f20` | 4 | 0 |
| 96519 | GetRectAndOrientation | `0x10000b334` | `0x10000b3c0` | 4 | 0 |
| 96520 | GetBooleanPreference | `0x1000bb228` | `0x100059314` | 4 | 0 |
| 96521 | SetBooleanPreference | `0x1000bb2b0` | `0x1000593d4` | 4 | 0 |
| 96522 | GetFloatPreference | `0x1000bb334` | `0x100059644` | 4 | 0 |
| 96523 | SetFloatPreference | `0x1000bb3bc` | `0x1000596fc` | 5 | 0 |
| 96524 | GetEnumPreference | `0x1000bb448` | `0x100059bf4` | 4 | 0 |
| 96525 | SetEnumPreference | `0x1000bb4d0` | `0x100059cac` | 4 | 0 |
| 96526 | GetOrientationPreference | `0x1000bb554` | `0x100059dd8` | 4 | 0 |
| 96527 | SetOrientationPreference | `0x1000bb5d8` | `0x100059e90` | 4 | 0 |
| 96528 | GetWorkspacesKeyBindings | `0x1000bb65c` | `0x100095100` | 6 | 0 |
| 96529 | SetWorkspacesKeyBindings | `0x1000bb6e8` | `0x1000951ac` | 4 | 0 |
| 96530 | GetWorkspacesAppBindings | `0x1000bb76c` | `0x1000951f0` | 10 | 0 |
| 96531 | SetWorkspacesAppBindings | `0x1000bb814` | `0x1000952d0` | 5 | 0 |
| 96532 | <unused/null> | `null` | `null` | 0 | 0 |
| 96533 | GetWorkspacesCountPreference | `0x1000bb89c` | `0x1000580cc` | 3 | 0 |
| 96534 | <unused/null> | `null` | `null` | 0 | 0 |
| 96535 | <unused/null> | `null` | `null` | 0 | 0 |
| 96536 | <unused/null> | `null` | `null` | 0 | 0 |
| 96537 | <unused/null> | `null` | `null` | 0 | 0 |
| 96538 | SendDragWindowMessage | `0x1000bb91c` | `0x10005a634` | 3 | 0 |
| 96539 | SetProcessBitmap | `0x1000bb97c` | `0x10005817c` | 9 | 0 |
| 96540 | RemoveProcessBitmap | `0x1000bba1c` | `0x10005826c` | 3 | 0 |
| 96541 | SetMinizedWindowBitmap | `0x100027d10` | `0x100027dac` | 7 | 0 |
| 96542 | RemoveMinizedWindowBitmap | `0x100029100` | `0x100029164` | 2 | 0 |
| 96543 | SetTrashWindowBitmap | `0x1000bba80` | `0x1000589d0` | 6 | 0 |
| 96544 | SendNotification | `0x1000bbb1c` | `0x100058bc4` | 4 | 0 |
| 96545 | AddFileToDock | `0x1000bbbb4` | `0x100058f68` | 12 | 0 |
| 96546 | _DSXSetMiniView | `0x1000bbc84` | `0x100059130` | 14 | 0 |
| 96547 | GetDesktopForDisplayAndSpace | `0x1000bbd28` | `0x1000a84d8` | 14 | 0 |
| 96548 | SetDesktopForDisplayAndSpace | `0x1000bbe7c` | `0x1000a869c` | 14 | 0 |
| 96549 | SetProcessLabel | `0x1000bbfd0` | `0x100058304` | 18 | 0 |
| 96550 | SetWindowLabel | `0x1000bc078` | `0x1000588b8` | 19 | 0 |
| 96551 | SetProcessRecents | `0x1000bc130` | `0x10005864c` | 5 | 0 |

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

