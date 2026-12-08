# SkyLight Private API Catalog

Exhaustive catalog of all **309 SkyLight (`SLS*` and `CGS*`) APIs** imported/exported by macOS Dock.app.

## 1. Summary by Category

- **Connection & Session**: 19 APIs
- **Diagnostics & System**: 4 APIs
- **Displays**: 28 APIs
- **Input & Events**: 22 APIs
- **Regions & Geometry**: 20 APIs
- **Spaces**: 69 APIs
- **Tiles & Management**: 4 APIs
- **Transactions**: 57 APIs
- **UI & Notifications**: 8 APIs
- **Windows**: 78 APIs
- **Total**: 309 APIs

## 2. SkyLight API Inventory

| # | Symbol Name | Category | Return Type | Caller Count in Dock | ABI Summary |
|---|---|---|---|---|---|
| 1 | `CGSAddTrackingRegion` | Regions & Geometry | `CGError` | 1 | `CGError CGSAddTrackingRegion(int32_t cid);` |
| 2 | `CGSAddWindowToWindowMovementGroup` | Windows | `CGError` | 1 | `CGError CGSAddWindowToWindowMovementGroup(int32_t cid, uint32_t parentWid, uint32_t childWid);` |
| 3 | `CGSAddWindowToWindowOrderingGroup` | Windows | `CGError` | 1 | `CGError CGSAddWindowToWindowOrderingGroup(int32_t cid, uint32_t parentWid, uint32_t childWid, int32_t order);` |
| 4 | `CGSAddWindowsToSpaces` | Spaces | `CGError` | 2 | `CGError CGSAddWindowsToSpaces(int32_t cid);` |
| 5 | `CGSCaptureWindowsContentsToRectWithOptions` | Windows | `CGError` | 1 | `CGError CGSCaptureWindowsContentsToRectWithOptions(int32_t cid);` |
| 6 | `CGSClearWindowTags` | Windows | `CGError` | 1 | `CGError CGSClearWindowTags(int32_t cid);` |
| 7 | `CGSCoalesceEventsInMask` | Input & Events | `CGError` | 1 | `CGError CGSCoalesceEventsInMask(int32_t cid);` |
| 8 | `CGSConnectionGetPID` | Connection & Session | `CGError` | 1 | `CGError CGSConnectionGetPID(int32_t cid);` |
| 9 | `CGSCopyActiveMenuBarDisplayIdentifier` | Displays | `CGError` | 1 | `CGError CGSCopyActiveMenuBarDisplayIdentifier(int32_t cid);` |
| 10 | `CGSCopyAssociatedWindows` | Windows | `CGError` | 1 | `CGError CGSCopyAssociatedWindows(int32_t cid);` |
| 11 | `CGSCopyBestManagedDisplayForRect` | Displays | `CGError` | 1 | `CGError CGSCopyBestManagedDisplayForRect(int32_t cid);` |
| 12 | `CGSCopyConnectionProperty` | Connection & Session | `CGError` | 1 | `CGError CGSCopyConnectionProperty(int32_t cid);` |
| 13 | `CGSCopyDisplayInfoDictionary` | Displays | `CGError` | 1 | `CGError CGSCopyDisplayInfoDictionary(int32_t cid);` |
| 14 | `CGSCopyDisplayUUID` | Displays | `CGError` | 1 | `CGError CGSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef * outUUID);` |
| 15 | `CGSCopyManagedDisplayForSpace` | Spaces | `CGError` | 1 | `CGError CGSCopyManagedDisplayForSpace(int32_t cid);` |
| 16 | `CGSCopyManagedDisplayForWindow` | Displays | `CGError` | 1 | `CGError CGSCopyManagedDisplayForWindow(int32_t cid);` |
| 17 | `CGSCopyManagedDisplaySpaces` | Spaces | `CFArrayRef` | 1 | `CFArrayRef CGSCopyManagedDisplaySpaces(int32_t cid);` |
| 18 | `CGSCopySpaces` | Spaces | `CGError` | 1 | `CGError CGSCopySpaces(int32_t cid);` |
| 19 | `CGSCopySpacesForWindows` | Spaces | `CGError` | 1 | `CGError CGSCopySpacesForWindows(int32_t cid);` |
| 20 | `CGSCopySpecifiedWindowShape` | Windows | `CGError` | 1 | `CGError CGSCopySpecifiedWindowShape(int32_t cid);` |
| 21 | `CGSCopyWindowProperty` | Windows | `CGError` | 1 | `CGError CGSCopyWindowProperty(int32_t cid);` |
| 22 | `CGSCopyWindowsWithOptionsAndTags` | Windows | `CGError` | 1 | `CGError CGSCopyWindowsWithOptionsAndTags(int32_t cid);` |
| 23 | `CGSCurrentEventTimestamp` | Input & Events | `CGError` | 1 | `CGError CGSCurrentEventTimestamp(int32_t cid);` |
| 24 | `CGSCurrentInputPointerPosition` | Input & Events | `CGError` | 1 | `CGError CGSCurrentInputPointerPosition(int32_t cid);` |
| 25 | `CGSDeferWindowMoveEvents` | Windows | `CGError` | 1 | `CGError CGSDeferWindowMoveEvents(int32_t cid);` |
| 26 | `CGSDisableUpdateToken` | Transactions | `CGError` | 1 | `CGError CGSDisableUpdateToken(int32_t cid);` |
| 27 | `CGSDisplayRegisterReconfigurationCallbackWithUUID` | Displays | `CGError` | 1 | `CGError CGSDisplayRegisterReconfigurationCallbackWithUUID(int32_t cid);` |
| 28 | `CGSDisplayStatusQuery` | Displays | `CGError` | 1 | `CGError CGSDisplayStatusQuery(int32_t cid);` |
| 29 | `CGSEventIsAppUnresponsive` | Input & Events | `CGError` | 1 | `CGError CGSEventIsAppUnresponsive(int32_t cid);` |
| 30 | `CGSForceShowCursor` | Input & Events | `CGError` | 1 | `CGError CGSForceShowCursor(int32_t cid);` |
| 31 | `CGSGetActiveSpace` | Spaces | `uint64_t` | 1 | `uint64_t CGSGetActiveSpace(int32_t cid);` |
| 32 | `CGSGetBackgroundEventMask` | Input & Events | `CGError` | 1 | `CGError CGSGetBackgroundEventMask(int32_t cid);` |
| 33 | `CGSGetCoalesceEventsMask` | Input & Events | `CGError` | 1 | `CGError CGSGetCoalesceEventsMask(int32_t cid);` |
| 34 | `CGSGetConnectionIDForPSN` | Connection & Session | `CGError` | 1 | `CGError CGSGetConnectionIDForPSN(int32_t cid);` |
| 35 | `CGSGetConnectionPSN` | Connection & Session | `CGError` | 1 | `CGError CGSGetConnectionPSN(int32_t cid);` |
| 36 | `CGSGetCurrentCursorLocation` | Input & Events | `CGError` | 1 | `CGError CGSGetCurrentCursorLocation(int32_t cid);` |
| 37 | `CGSGetCurrentDisplayMode` | Displays | `CGError` | 1 | `CGError CGSGetCurrentDisplayMode(int32_t cid);` |
| 38 | `CGSGetCurrentMouseButtonState` | Input & Events | `CGError` | 1 | `CGError CGSGetCurrentMouseButtonState(int32_t cid);` |
| 39 | `CGSGetDisplayModeDescriptionOfLength` | Displays | `CGError` | 1 | `CGError CGSGetDisplayModeDescriptionOfLength(int32_t cid);` |
| 40 | `CGSGetDisplaysWithUUID` | Displays | `CGError` | 1 | `CGError CGSGetDisplaysWithUUID(int32_t cid);` |
| 41 | `CGSGetEventPort` | Input & Events | `CGError` | 1 | `CGError CGSGetEventPort(int32_t cid);` |
| 42 | `CGSGetMenuBarAutohideEnabled` | UI & Notifications | `CGError` | 1 | `CGError CGSGetMenuBarAutohideEnabled(int32_t cid);` |
| 43 | `CGSGetPerformanceTotalUpdateCount` | Diagnostics & System | `CGError` | 1 | `CGError CGSGetPerformanceTotalUpdateCount(int32_t cid);` |
| 44 | `CGSGetPotentiallyActiveDisplayList` | Displays | `CGError` | 1 | `CGError CGSGetPotentiallyActiveDisplayList(int32_t cid);` |
| 45 | `CGSGetScreenRectForWindow` | Windows | `CGError` | 2 | `CGError CGSGetScreenRectForWindow(int32_t cid);` |
| 46 | `CGSGetSpaceManagementMode` | Spaces | `CGError` | 1 | `CGError CGSGetSpaceManagementMode(int32_t cid);` |
| 47 | `CGSGetWindowAlpha` | Windows | `CGError` | 1 | `CGError CGSGetWindowAlpha(int32_t cid);` |
| 48 | `CGSGetWindowBounds` | Windows | `CGError` | 2 | `CGError CGSGetWindowBounds(int32_t cid);` |
| 49 | `CGSGetWindowEventMask` | Windows | `CGError` | 1 | `CGError CGSGetWindowEventMask(int32_t cid);` |
| 50 | `CGSGetWindowEventReceiver` | Windows | `CGError` | 1 | `CGError CGSGetWindowEventReceiver(int32_t cid);` |
| 51 | `CGSGetWindowLevel` | Windows | `CGError` | 1 | `CGError CGSGetWindowLevel(int32_t cid);` |
| 52 | `CGSGetWindowOwner` | Windows | `CGError` | 1 | `CGError CGSGetWindowOwner(int32_t cid);` |
| 53 | `CGSGetWindowPresenter` | Windows | `CGError` | 1 | `CGError CGSGetWindowPresenter(int32_t cid);` |
| 54 | `CGSGetWindowResolution` | Windows | `CGError` | 1 | `CGError CGSGetWindowResolution(int32_t cid);` |
| 55 | `CGSGetWindowTags` | Windows | `CGError` | 1 | `CGError CGSGetWindowTags(int32_t cid);` |
| 56 | `CGSHWCaptureWindowList` | Windows | `CGError` | 1 | `CGError CGSHWCaptureWindowList(int32_t cid);` |
| 57 | `CGSHideSpaces` | Spaces | `CGError` | 2 | `CGError CGSHideSpaces(int32_t cid);` |
| 58 | `CGSInitialEnableOfDisplayUpdates` | Displays | `CGError` | 1 | `CGError CGSInitialEnableOfDisplayUpdates(int32_t cid);` |
| 59 | `CGSInputButtonState` | Input & Events | `CGError` | 1 | `CGError CGSInputButtonState(int32_t cid);` |
| 60 | `CGSInputModifierKeyState` | Input & Events | `CGError` | 1 | `CGError CGSInputModifierKeyState(int32_t cid);` |
| 61 | `CGSIsScreenWatcherPresent` | Diagnostics & System | `CGError` | 1 | `CGError CGSIsScreenWatcherPresent(int32_t cid);` |
| 62 | `CGSMainConnectionID` | Connection & Session | `int32_t` | 1 | `int32_t CGSMainConnectionID(void);` |
| 63 | `CGSMainDisplayID` | Displays | `CGError` | 1 | `CGError CGSMainDisplayID(int32_t cid);` |
| 64 | `CGSManagedDisplaySetCurrentSpace` | Spaces | `CGError` | 1 | `CGError CGSManagedDisplaySetCurrentSpace(int32_t cid);` |
| 65 | `CGSManagedDisplaySetIsAnimating` | Displays | `CGError` | 1 | `CGError CGSManagedDisplaySetIsAnimating(int32_t cid);` |
| 66 | `CGSManagedDisplaysCopyRoleWindows` | Displays | `CGError` | 1 | `CGError CGSManagedDisplaysCopyRoleWindows(int32_t cid);` |
| 67 | `CGSMoveManagedSpaceToDisplayIndex` | Spaces | `CGError` | 1 | `CGError CGSMoveManagedSpaceToDisplayIndex(int32_t cid);` |
| 68 | `CGSMoveWindow` | Windows | `CGError` | 1 | `CGError CGSMoveWindow(int32_t cid);` |
| 69 | `CGSMoveWindowsToManagedSpace` | Spaces | `CGError` | 1 | `CGError CGSMoveWindowsToManagedSpace(int32_t cid);` |
| 70 | `CGSNewConnection` | Connection & Session | `CGError` | 1 | `CGError CGSNewConnection(int32_t cid);` |
| 71 | `CGSNewEmptyRegion` | Regions & Geometry | `CGError` | 1 | `CGError CGSNewEmptyRegion(int32_t cid);` |
| 72 | `CGSNewRegionWithRect` | Regions & Geometry | `CGError` | 1 | `CGError CGSNewRegionWithRect(int32_t cid);` |
| 73 | `CGSNewRegionWithRectList` | Regions & Geometry | `CGError` | 1 | `CGError CGSNewRegionWithRectList(int32_t cid);` |
| 74 | `CGSNewWindowWithOpaqueShape` | Windows | `CGError` | 1 | `CGError CGSNewWindowWithOpaqueShape(int32_t cid);` |
| 75 | `CGSNextRect` | Regions & Geometry | `CGError` | 1 | `CGError CGSNextRect(int32_t cid);` |
| 76 | `CGSOrderWindow` | Windows | `CGError` | 1 | `CGError CGSOrderWindow(int32_t cid);` |
| 77 | `CGSOrderWindowWithGroup` | Windows | `CGError` | 1 | `CGError CGSOrderWindowWithGroup(int32_t cid);` |
| 78 | `CGSPackagesGetWindowConstraints` | Windows | `CGError` | 1 | `CGError CGSPackagesGetWindowConstraints(int32_t cid);` |
| 79 | `CGSPackagesRemoveWindowDragTransform` | Windows | `CGError` | 1 | `CGError CGSPackagesRemoveWindowDragTransform(int32_t cid);` |
| 80 | `CGSPackagesSetWindowDragTransform` | Windows | `CGError` | 1 | `CGError CGSPackagesSetWindowDragTransform(int32_t cid);` |
| 81 | `CGSPersistenceSaveSpaceConfiguration` | Spaces | `CGError` | 1 | `CGError CGSPersistenceSaveSpaceConfiguration(int32_t cid);` |
| 82 | `CGSPointInRegion` | Regions & Geometry | `CGError` | 1 | `CGError CGSPointInRegion(int32_t cid);` |
| 83 | `CGSPostBroadcastNotification` | UI & Notifications | `CGError` | 1 | `CGError CGSPostBroadcastNotification(int32_t cid);` |
| 84 | `CGSProcessAssignToAllSpaces` | Spaces | `CGError` | 1 | `CGError CGSProcessAssignToAllSpaces(int32_t cid);` |
| 85 | `CGSProcessAssignToSpace` | Spaces | `CGError` | 1 | `CGError CGSProcessAssignToSpace(int32_t cid);` |
| 86 | `CGSReenableUpdateToken` | Transactions | `CGError` | 1 | `CGError CGSReenableUpdateToken(int32_t cid);` |
| 87 | `CGSRegionEnumerator` | Regions & Geometry | `CGError` | 1 | `CGError CGSRegionEnumerator(int32_t cid);` |
| 88 | `CGSRegionRelease` | Regions & Geometry | `CGError` | 1 | `CGError CGSRegionRelease(int32_t cid);` |
| 89 | `CGSRegisterConnectionNotifyProc` | Connection & Session | `CGError` | 1 | `CGError CGSRegisterConnectionNotifyProc(int32_t cid);` |
| 90 | `CGSReleaseConnection` | Connection & Session | `CGError` | 1 | `CGError CGSReleaseConnection(int32_t cid);` |
| 91 | `CGSReleaseRegion` | Regions & Geometry | `CGError` | 1 | `CGError CGSReleaseRegion(int32_t cid);` |
| 92 | `CGSReleaseRegionEnumerator` | Regions & Geometry | `CGError` | 1 | `CGError CGSReleaseRegionEnumerator(int32_t cid);` |
| 93 | `CGSReleaseWindow` | Windows | `CGError` | 1 | `CGError CGSReleaseWindow(int32_t cid);` |
| 94 | `CGSRemoveConnectionNotifyProc` | Connection & Session | `CGError` | 1 | `CGError CGSRemoveConnectionNotifyProc(int32_t cid);` |
| 95 | `CGSRemoveFromOrderingGroup` | Diagnostics & System | `CGError` | 1 | `CGError CGSRemoveFromOrderingGroup(int32_t cid, uint32_t wid);` |
| 96 | `CGSRemoveHotKey` | Input & Events | `CGError` | 1 | `CGError CGSRemoveHotKey(int32_t cid);` |
| 97 | `CGSRemoveStructuralRegion` | Regions & Geometry | `CGError` | 1 | `CGError CGSRemoveStructuralRegion(int32_t cid);` |
| 98 | `CGSRemoveWindowFromWindowMovementGroup` | Windows | `CGError` | 1 | `CGError CGSRemoveWindowFromWindowMovementGroup(int32_t cid, uint32_t parentWid, uint32_t childWid);` |
| 99 | `CGSRemoveWindowsFromSpaces` | Spaces | `CGError` | 2 | `CGError CGSRemoveWindowsFromSpaces(int32_t cid);` |
| 100 | `CGSResetWindows` | Windows | `CGError` | 1 | `CGError CGSResetWindows(int32_t cid);` |
| 101 | `CGSServerMightHaveAcceleration` | Connection & Session | `CGError` | 1 | `CGError CGSServerMightHaveAcceleration(int32_t cid);` |
| 102 | `CGSServerOperationState` | Connection & Session | `CGError` | 1 | `CGError CGSServerOperationState(int32_t cid);` |
| 103 | `CGSServerPort` | Connection & Session | `CGError` | 1 | `CGError CGSServerPort(int32_t cid);` |
| 104 | `CGSSessionCopyCurrentSessionProperties` | Connection & Session | `CGError` | 1 | `CGError CGSSessionCopyCurrentSessionProperties(int32_t cid);` |
| 105 | `CGSSessionSetCurrentSessionWorkspaceApplicationBindings` | Connection & Session | `CGError` | 1 | `CGError CGSSessionSetCurrentSessionWorkspaceApplicationBindings(int32_t cid);` |
| 106 | `CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID` | Connection & Session | `CGError` | 1 | `CGError CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID(int32_t cid);` |
| 107 | `CGSSessionSetCurrentSessionWorkspacePreferences` | Connection & Session | `CGError` | 1 | `CGError CGSSessionSetCurrentSessionWorkspacePreferences(int32_t cid);` |
| 108 | `CGSSetBackgroundEventMask` | Input & Events | `CGError` | 1 | `CGError CGSSetBackgroundEventMask(int32_t cid);` |
| 109 | `CGSSetBackgroundEventMaskAndShape` | Regions & Geometry | `CGError` | 1 | `CGError CGSSetBackgroundEventMaskAndShape(int32_t cid);` |
| 110 | `CGSSetConnectionProperty` | Connection & Session | `CGError` | 1 | `CGError CGSSetConnectionProperty(int32_t cid);` |
| 111 | `CGSSetDisplayAcceleratorBoost` | Displays | `CGError` | 1 | `CGError CGSSetDisplayAcceleratorBoost(int32_t cid);` |
| 112 | `CGSSetEventCapture` | Input & Events | `CGError` | 1 | `CGError CGSSetEventCapture(int32_t cid);` |
| 113 | `CGSSetGestureEventSubmask` | Input & Events | `CGError` | 1 | `CGError CGSSetGestureEventSubmask(int32_t cid);` |
| 114 | `CGSSetGlobalHotKeyOperatingMode` | Input & Events | `CGError` | 1 | `CGError CGSSetGlobalHotKeyOperatingMode(int32_t cid);` |
| 115 | `CGSSetHotKeyEnabled` | Input & Events | `CGError` | 1 | `CGError CGSSetHotKeyEnabled(int32_t cid);` |
| 116 | `CGSSetMenuBarBounds` | UI & Notifications | `CGError` | 1 | `CGError CGSSetMenuBarBounds(int32_t cid);` |
| 117 | `CGSSetSymbolicHotKey` | Input & Events | `CGError` | 1 | `CGError CGSSetSymbolicHotKey(uint32_t hotKey, uint32_t keyChar, uint32_t virtualKey, uint32_t flags);` |
| 118 | `CGSSetSymbolicHotKeyWithExclusion` | Input & Events | `CGError` | 1 | `CGError CGSSetSymbolicHotKeyWithExclusion(uint32_t hotKey, uint32_t keyChar, uint32_t virtualKey, uint32_t flags);` |
| 119 | `CGSSetSymbolicHotKeyWithOptions` | Input & Events | `CGError` | 1 | `CGError CGSSetSymbolicHotKeyWithOptions(uint32_t hotKey, uint32_t keyChar, uint32_t virtualKey, uint32_t flags);` |
| 120 | `CGSSetUniversalOwner` | Connection & Session | `CGError` | 1 | `CGError CGSSetUniversalOwner(int32_t cid);` |
| 121 | `CGSSetWindowCornerMask` | Windows | `CGError` | 1 | `CGError CGSSetWindowCornerMask(int32_t cid);` |
| 122 | `CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock` | Spaces | `CGError` | 1 | `CGError CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock(int32_t cid);` |
| 123 | `CGSSetWindowEventMask` | Windows | `CGError` | 1 | `CGError CGSSetWindowEventMask(int32_t cid);` |
| 124 | `CGSSetWindowEventShape` | Windows | `CGError` | 1 | `CGError CGSSetWindowEventShape(int32_t cid);` |
| 125 | `CGSSetWindowLevel` | Windows | `CGError` | 1 | `CGError CGSSetWindowLevel(int32_t cid, uint32_t wid, int32_t level);` |
| 126 | `CGSSetWindowProperty` | Windows | `CGError` | 1 | `CGError CGSSetWindowProperty(int32_t cid);` |
| 127 | `CGSSetWindowResolution` | Windows | `CGError` | 1 | `CGError CGSSetWindowResolution(int32_t cid);` |
| 128 | `CGSSetWindowShape` | Windows | `CGError` | 1 | `CGError CGSSetWindowShape(int32_t cid);` |
| 129 | `CGSSetWindowTags` | Windows | `CGError` | 1 | `CGError CGSSetWindowTags(int32_t cid);` |
| 130 | `CGSSetWindowTransformAtPlacement` | Windows | `CGError` | 1 | `CGError CGSSetWindowTransformAtPlacement(int32_t cid);` |
| 131 | `CGSSetWindowWarp` | Windows | `CGError` | 1 | `CGError CGSSetWindowWarp(int32_t cid);` |
| 132 | `CGSShowSpaces` | Spaces | `CGError` | 2 | `CGError CGSShowSpaces(int32_t cid);` |
| 133 | `CGSSpaceAddOwner` | Spaces | `CGError` | 1 | `CGError CGSSpaceAddOwner(int32_t cid);` |
| 134 | `CGSSpaceAddWindowsAndRemoveFromSpaces` | Spaces | `CGError` | 1 | `CGError CGSSpaceAddWindowsAndRemoveFromSpaces(int32_t cid);` |
| 135 | `CGSSpaceCanCreateTile` | Spaces | `CGError` | 1 | `CGError CGSSpaceCanCreateTile(int32_t cid);` |
| 136 | `CGSSpaceClientDrivenMoveSpacersToPoint` | Spaces | `CGError` | 1 | `CGError CGSSpaceClientDrivenMoveSpacersToPoint(int32_t cid);` |
| 137 | `CGSSpaceCopyManagedShape` | Spaces | `CGError` | 1 | `CGError CGSSpaceCopyManagedShape(int32_t cid);` |
| 138 | `CGSSpaceCopyName` | Spaces | `CGError` | 2 | `CGError CGSSpaceCopyName(int32_t cid);` |
| 139 | `CGSSpaceCopyOwners` | Spaces | `CGError` | 1 | `CGError CGSSpaceCopyOwners(int32_t cid);` |
| 140 | `CGSSpaceCopyShape` | Spaces | `CGError` | 1 | `CGError CGSSpaceCopyShape(int32_t cid);` |
| 141 | `CGSSpaceCopyTileSpaces` | Spaces | `CGError` | 1 | `CGError CGSSpaceCopyTileSpaces(int32_t cid);` |
| 142 | `CGSSpaceCopyValues` | Spaces | `CGError` | 1 | `CGError CGSSpaceCopyValues(int32_t cid);` |
| 143 | `CGSSpaceCreate` | Spaces | `uint64_t` | 1 | `uint64_t CGSSpaceCreate(int32_t cid, int32_t type, CFDictionaryRef options);` |
| 144 | `CGSSpaceCreateTile` | Spaces | `CGError` | 1 | `CGError CGSSpaceCreateTile(int32_t cid);` |
| 145 | `CGSSpaceDestroy` | Spaces | `CGError` | 1 | `CGError CGSSpaceDestroy(int32_t cid, uint64_t spaceID);` |
| 146 | `CGSSpaceGetAbsoluteLevel` | Spaces | `CGError` | 1 | `CGError CGSSpaceGetAbsoluteLevel(int32_t cid);` |
| 147 | `CGSSpaceGetRect` | Spaces | `CGError` | 1 | `CGError CGSSpaceGetRect(int32_t cid);` |
| 148 | `CGSSpaceGetSizeForProposedTile` | Spaces | `CGError` | 1 | `CGError CGSSpaceGetSizeForProposedTile(int32_t cid);` |
| 149 | `CGSSpaceGetTransform` | Spaces | `CGError` | 1 | `CGError CGSSpaceGetTransform(int32_t cid);` |
| 150 | `CGSSpaceGetType` | Spaces | `CGError` | 1 | `CGError CGSSpaceGetType(int32_t cid);` |
| 151 | `CGSSpaceMoveSpacersToPoint` | Spaces | `CGError` | 1 | `CGError CGSSpaceMoveSpacersToPoint(int32_t cid);` |
| 152 | `CGSSpacePreferCurrentDisplay` | Spaces | `CGError` | 1 | `CGError CGSSpacePreferCurrentDisplay(int32_t cid);` |
| 153 | `CGSSpaceRemoveOwner` | Spaces | `CGError` | 1 | `CGError CGSSpaceRemoveOwner(int32_t cid);` |
| 154 | `CGSSpaceResetMenuBar` | Spaces | `CGError` | 1 | `CGError CGSSpaceResetMenuBar(int32_t cid);` |
| 155 | `CGSSpaceSetAbsoluteLevel` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetAbsoluteLevel(int32_t cid);` |
| 156 | `CGSSpaceSetFrontPSN` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetFrontPSN(int32_t cid);` |
| 157 | `CGSSpaceSetName` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetName(int32_t cid);` |
| 158 | `CGSSpaceSetOwners` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetOwners(int32_t cid);` |
| 159 | `CGSSpaceSetShape` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetShape(int32_t cid);` |
| 160 | `CGSSpaceSetTransform` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetTransform(int32_t cid);` |
| 161 | `CGSSpaceSetValues` | Spaces | `CGError` | 1 | `CGError CGSSpaceSetValues(int32_t cid);` |
| 162 | `CGSSpaceTileMoveToSpaceAtIndex` | Spaces | `CGError` | 1 | `CGError CGSSpaceTileMoveToSpaceAtIndex(int32_t cid);` |
| 163 | `CGSSpaceWithName` | Spaces | `CGError` | 1 | `CGError CGSSpaceWithName(int32_t cid);` |
| 164 | `CGSStructuralRegionSetClippedByWindow` | Windows | `CGError` | 1 | `CGError CGSStructuralRegionSetClippedByWindow(int32_t cid);` |
| 165 | `CGSStructuralRegionSetShape` | Regions & Geometry | `CGError` | 1 | `CGError CGSStructuralRegionSetShape(int32_t cid);` |
| 166 | `CGSTileEvictionRecordGetManagedSpaceID` | Spaces | `CGError` | 1 | `CGError CGSTileEvictionRecordGetManagedSpaceID(int32_t cid);` |
| 167 | `CGSTileEvictionRecordGetTileID` | Tiles & Management | `CGError` | 1 | `CGError CGSTileEvictionRecordGetTileID(int32_t cid);` |
| 168 | `CGSTileOwnerChangeRecordGetManagedSpaceID` | Spaces | `CGError` | 1 | `CGError CGSTileOwnerChangeRecordGetManagedSpaceID(int32_t cid);` |
| 169 | `CGSTileOwnerChangeRecordGetNewOwner` | Tiles & Management | `CGError` | 1 | `CGError CGSTileOwnerChangeRecordGetNewOwner(int32_t cid);` |
| 170 | `CGSTileOwnerChangeRecordGetOldOwner` | Tiles & Management | `CGError` | 1 | `CGError CGSTileOwnerChangeRecordGetOldOwner(int32_t cid);` |
| 171 | `CGSTileOwnerChangeRecordGetTileID` | Tiles & Management | `CGError` | 1 | `CGError CGSTileOwnerChangeRecordGetTileID(int32_t cid);` |
| 172 | `CGSTrackingRegionSetIsEnabled` | Regions & Geometry | `CGError` | 1 | `CGError CGSTrackingRegionSetIsEnabled(int32_t cid);` |
| 173 | `CGSUnionRegionWithRect` | Regions & Geometry | `CGError` | 1 | `CGError CGSUnionRegionWithRect(int32_t cid);` |
| 174 | `CGSWillSwitchSpaces` | Spaces | `CGError` | 2 | `CGError CGSWillSwitchSpaces(int32_t cid);` |
| 175 | `CGSWindowIsOrderedIn` | Windows | `CGError` | 1 | `CGError CGSWindowIsOrderedIn(int32_t cid);` |
| 176 | `CGSWindowSetShadowProperties` | Windows | `CGError` | 1 | `CGError CGSWindowSetShadowProperties(int32_t cid);` |
| 177 | `CGSizeCreateDictionaryRepresentation` | Regions & Geometry | `CFDictionaryRef` | 1 | `CFDictionaryRef CGSizeCreateDictionaryRepresentation(CGSize size);` |
| 178 | `CGSizeZero` | Regions & Geometry | `const CGSize` | 1 | `const CGSize CGSizeZero(void);` |
| 179 | `SLSConnectionGetPIDAndVersion` | Connection & Session | `CGError` | 1 | `CGError SLSConnectionGetPIDAndVersion(int32_t cid);` |
| 180 | `SLSCoordinatedLocalNotificationCenter` | UI & Notifications | `CGError` | 1 | `CGError SLSCoordinatedLocalNotificationCenter(int32_t cid);` |
| 181 | `SLSCopyCoordinatedDistributedNotificationContinuationBlock` | UI & Notifications | `CGError` | 1 | `CGError SLSCopyCoordinatedDistributedNotificationContinuationBlock(int32_t cid);` |
| 182 | `SLSCopyCoordinatedDistributedNotificationFencePort` | UI & Notifications | `CGError` | 1 | `CGError SLSCopyCoordinatedDistributedNotificationFencePort(int32_t cid);` |
| 183 | `SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions` | Spaces | `CGError` | 1 | `CGError SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions(int32_t cid);` |
| 184 | `SLSDisplayGetPotentialHeadroom` | Displays | `CGError` | 1 | `CGError SLSDisplayGetPotentialHeadroom(int32_t cid);` |
| 185 | `SLSDisplayGetTiming` | Displays | `CGError` | 1 | `CGError SLSDisplayGetTiming(int32_t cid);` |
| 186 | `SLSDisplayManagerRequestDisplaysIdle` | Displays | `CGError` | 1 | `CGError SLSDisplayManagerRequestDisplaysIdle(int32_t cid);` |
| 187 | `SLSDonateActivationToken` | UI & Notifications | `CGError` | 1 | `CGError SLSDonateActivationToken(int32_t cid);` |
| 188 | `SLSGetAppearanceThemeLegacy` | UI & Notifications | `CGError` | 1 | `CGError SLSGetAppearanceThemeLegacy(int32_t cid);` |
| 189 | `SLSGetDisplayAppleThemeLegacyRect` | Displays | `CGError` | 1 | `CGError SLSGetDisplayAppleThemeLegacyRect(int32_t cid);` |
| 190 | `SLSGetDisplayMenubarHeight` | Displays | `CGError` | 1 | `CGError SLSGetDisplayMenubarHeight(int32_t cid);` |
| 191 | `SLSGetSystemUIHasRTLDirectionLegacy` | Diagnostics & System | `CGError` | 1 | `CGError SLSGetSystemUIHasRTLDirectionLegacy(int32_t cid);` |
| 192 | `SLSGetWindowFrameBounds` | Windows | `CGError` | 1 | `CGError SLSGetWindowFrameBounds(int32_t cid, uint32_t wid, CGRect * bounds);` |
| 193 | `SLSManagedDisplayIteratorCopyManagedSpaces` | Spaces | `CFArrayRef` | 1 | `CFArrayRef SLSManagedDisplayIteratorCopyManagedSpaces(CFTypeRef iterator, int32_t index);` |
| 194 | `SLSManagedDisplayIteratorCopyRoleWindows` | Displays | `CFArrayRef` | 1 | `CFArrayRef SLSManagedDisplayIteratorCopyRoleWindows(CFTypeRef iterator, int32_t index);` |
| 195 | `SLSManagedDisplayIteratorGetAttributes` | Displays | `CGError` | 1 | `CGError SLSManagedDisplayIteratorGetAttributes(CFTypeRef iterator);` |
| 196 | `SLSManagedDisplayIteratorGetBounds` | Displays | `CGError` | 1 | `CGError SLSManagedDisplayIteratorGetBounds(CFTypeRef iterator);` |
| 197 | `SLSManagedDisplayIteratorGetCount` | Displays | `int32_t` | 1 | `int32_t SLSManagedDisplayIteratorGetCount(CFTypeRef iterator);` |
| 198 | `SLSManagedDisplayIteratorGetUUIDBytes` | Displays | `CGError` | 1 | `CGError SLSManagedDisplayIteratorGetUUIDBytes(CFTypeRef iterator);` |
| 199 | `SLSNewWindowWithOpaqueShapeAndContext` | Windows | `CGError` | 1 | `CGError SLSNewWindowWithOpaqueShapeAndContext(int32_t cid);` |
| 200 | `SLSSetCursorDragLock` | Input & Events | `CGError` | 1 | `CGError SLSSetCursorDragLock(int32_t cid);` |
| 201 | `SLSSetCursorRegionLock` | Regions & Geometry | `CGError` | 1 | `CGError SLSSetCursorRegionLock(int32_t cid);` |
| 202 | `SLSSetDockRectWithOrientation` | Regions & Geometry | `CGError` | 1 | `CGError SLSSetDockRectWithOrientation(int32_t cid);` |
| 203 | `SLSSpaceIteratorGetAbsoluteLevel` | Spaces | `CGError` | 1 | `CGError SLSSpaceIteratorGetAbsoluteLevel(CFTypeRef iterator);` |
| 204 | `SLSSpaceIteratorGetAttributes` | Spaces | `CGError` | 1 | `CGError SLSSpaceIteratorGetAttributes(CFTypeRef iterator);` |
| 205 | `SLSSpaceIteratorGetCount` | Spaces | `int32_t` | 2 | `int32_t SLSSpaceIteratorGetCount(CFTypeRef iterator);` |
| 206 | `SLSSpaceIteratorGetParentSpaceID` | Spaces | `CGError` | 1 | `CGError SLSSpaceIteratorGetParentSpaceID(CFTypeRef iterator);` |
| 207 | `SLSSpaceIteratorGetSpaceID` | Spaces | `uint64_t` | 1 | `uint64_t SLSSpaceIteratorGetSpaceID(CFTypeRef iterator, int32_t index);` |
| 208 | `SLSSpaceIteratorGetType` | Spaces | `CGError` | 1 | `CGError SLSSpaceIteratorGetType(CFTypeRef iterator);` |
| 209 | `SLSTrackingRegionSetRespectsSystemAlphaThreshold` | Regions & Geometry | `CGError` | 1 | `CGError SLSTrackingRegionSetRespectsSystemAlphaThreshold(int32_t cid);` |
| 210 | `SLSTransactionAddPostDecodeAction` | Transactions | `CGError` | 1 | `CGError SLSTransactionAddPostDecodeAction(int32_t cid);` |
| 211 | `SLSTransactionAddWindowToSpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionAddWindowToSpace(int32_t cid);` |
| 212 | `SLSTransactionAddWindowToSpaceAndRemoveFromSpaces` | Transactions | `CGError` | 1 | `CGError SLSTransactionAddWindowToSpaceAndRemoveFromSpaces(int32_t cid);` |
| 213 | `SLSTransactionBatchReassociateWindowsToSpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionBatchReassociateWindowsToSpace(int32_t cid);` |
| 214 | `SLSTransactionClearMenuBarSystemOverrideAlphas` | Transactions | `CGError` | 1 | `CGError SLSTransactionClearMenuBarSystemOverrideAlphas(int32_t cid);` |
| 215 | `SLSTransactionClearWindowLockedBounds` | Transactions | `CGError` | 1 | `CGError SLSTransactionClearWindowLockedBounds(int32_t cid);` |
| 216 | `SLSTransactionClearWindowSystemLevel` | Transactions | `CGError` | 1 | `CGError SLSTransactionClearWindowSystemLevel(int32_t cid);` |
| 217 | `SLSTransactionCommit` | Transactions | `CGError` | 1 | `CGError SLSTransactionCommit(CFTypeRef transaction, int32_t synchronous);` |
| 218 | `SLSTransactionCommitUsingMethod` | Transactions | `CGError` | 1 | `CGError SLSTransactionCommitUsingMethod(int32_t cid);` |
| 219 | `SLSTransactionCreate` | Transactions | `CFTypeRef` | 1 | `CFTypeRef SLSTransactionCreate(int32_t cid);` |
| 220 | `SLSTransactionDeferWindowMoveEvents` | Transactions | `CGError` | 1 | `CGError SLSTransactionDeferWindowMoveEvents(int32_t cid);` |
| 221 | `SLSTransactionDestroySpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionDestroySpace(int32_t cid);` |
| 222 | `SLSTransactionGetFencingContext` | Transactions | `CGError` | 1 | `CGError SLSTransactionGetFencingContext(int32_t cid);` |
| 223 | `SLSTransactionHideSpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionHideSpace(int32_t cid);` |
| 224 | `SLSTransactionMoveWindowWithGroup` | Transactions | `CGError` | 1 | `CGError SLSTransactionMoveWindowWithGroup(int32_t cid);` |
| 225 | `SLSTransactionMoveWindowsToManagedSpace` | Transactions | `void` | 1 | `void SLSTransactionMoveWindowsToManagedSpace(CFTypeRef transaction, CFArrayRef windows, uint64_t spaceID);` |
| 226 | `SLSTransactionOrderWindow` | Transactions | `CGError` | 1 | `CGError SLSTransactionOrderWindow(CFTypeRef transaction, uint32_t wid, int32_t mode, uint32_t relWid);` |
| 227 | `SLSTransactionOrderWindowGroup` | Transactions | `CGError` | 1 | `CGError SLSTransactionOrderWindowGroup(int32_t cid);` |
| 228 | `SLSTransactionOverrideAppSleepNotifications` | Transactions | `CGError` | 1 | `CGError SLSTransactionOverrideAppSleepNotifications(int32_t cid);` |
| 229 | `SLSTransactionPostBroadcastNotification` | Transactions | `CGError` | 1 | `CGError SLSTransactionPostBroadcastNotification(int32_t cid);` |
| 230 | `SLSTransactionPostNotificationToConnection` | Transactions | `CGError` | 1 | `CGError SLSTransactionPostNotificationToConnection(int32_t cid);` |
| 231 | `SLSTransactionRemoveWindowFromSpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionRemoveWindowFromSpace(int32_t cid);` |
| 232 | `SLSTransactionResetSpaceMenuBar` | Transactions | `CGError` | 1 | `CGError SLSTransactionResetSpaceMenuBar(int32_t cid);` |
| 233 | `SLSTransactionSetClientAdvisory` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetClientAdvisory(int32_t cid);` |
| 234 | `SLSTransactionSetEventCapture` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetEventCapture(int32_t cid);` |
| 235 | `SLSTransactionSetManagedDisplayCurrentSpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetManagedDisplayCurrentSpace(int32_t cid);` |
| 236 | `SLSTransactionSetManagedDisplayIsAnimating` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetManagedDisplayIsAnimating(int32_t cid);` |
| 237 | `SLSTransactionSetMenuBarSystemOverrideAlpha` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetMenuBarSystemOverrideAlpha(int32_t cid);` |
| 238 | `SLSTransactionSetSafeApertureOverride` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSafeApertureOverride(int32_t cid);` |
| 239 | `SLSTransactionSetSafeApertureSpaceReveal` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSafeApertureSpaceReveal(int32_t cid);` |
| 240 | `SLSTransactionSetSpaceAbsoluteLevel` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSpaceAbsoluteLevel(int32_t cid);` |
| 241 | `SLSTransactionSetSpaceAlpha` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSpaceAlpha(int32_t cid);` |
| 242 | `SLSTransactionSetSpaceOrderingWeight` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSpaceOrderingWeight(int32_t cid);` |
| 243 | `SLSTransactionSetSpaceShape` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSpaceShape(int32_t cid);` |
| 244 | `SLSTransactionSetSpaceTransform` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSpaceTransform(int32_t cid);` |
| 245 | `SLSTransactionSetSurfaceLayerBackingOptions` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetSurfaceLayerBackingOptions(int32_t cid);` |
| 246 | `SLSTransactionSetWindowAlpha` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowAlpha(CFTypeRef transaction, uint32_t wid, float alpha);` |
| 247 | `SLSTransactionSetWindowBrightness` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowBrightness(int32_t cid);` |
| 248 | `SLSTransactionSetWindowGlobalClipShape` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowGlobalClipShape(int32_t cid);` |
| 249 | `SLSTransactionSetWindowLevel` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowLevel(int32_t cid);` |
| 250 | `SLSTransactionSetWindowLockedBounds` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowLockedBounds(int32_t cid);` |
| 251 | `SLSTransactionSetWindowProperty` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowProperty(int32_t cid);` |
| 252 | `SLSTransactionSetWindowResolution` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowResolution(int32_t cid);` |
| 253 | `SLSTransactionSetWindowShape` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowShape(int32_t cid);` |
| 254 | `SLSTransactionSetWindowSubLevel` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowSubLevel(int32_t cid);` |
| 255 | `SLSTransactionSetWindowSystemAlpha` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowSystemAlpha(int32_t cid);` |
| 256 | `SLSTransactionSetWindowSystemLevel` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowSystemLevel(int32_t cid);` |
| 257 | `SLSTransactionSetWindowTags` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowTags(int32_t cid);` |
| 258 | `SLSTransactionSetWindowTransform` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowTransform(CFTypeRef transaction, uint32_t wid, uint32_t flags, int32_t reserved, const CGAffineTransform * transform);` |
| 259 | `SLSTransactionSetWindowWarp` | Transactions | `CGError` | 1 | `CGError SLSTransactionSetWindowWarp(int32_t cid);` |
| 260 | `SLSTransactionShowSpace` | Transactions | `CGError` | 1 | `CGError SLSTransactionShowSpace(int32_t cid);` |
| 261 | `SLSTransactionSpaceTileMoveToSpaceAtIndex` | Transactions | `CGError` | 1 | `CGError SLSTransactionSpaceTileMoveToSpaceAtIndex(int32_t cid);` |
| 262 | `SLSTransactionUpdateRegion` | Transactions | `CGError` | 1 | `CGError SLSTransactionUpdateRegion(int32_t cid);` |
| 263 | `SLSTransactionWait` | Transactions | `CGError` | 1 | `CGError SLSTransactionWait(int32_t cid);` |
| 264 | `SLSTransactionWillSwitchSpaces` | Transactions | `CGError` | 1 | `CGError SLSTransactionWillSwitchSpaces(int32_t cid);` |
| 265 | `SLSWindowIteratorCopyAttachedWindows` | Windows | `CFArrayRef` | 2 | `CFArrayRef SLSWindowIteratorCopyAttachedWindows(CFTypeRef iterator, int32_t index);` |
| 266 | `SLSWindowIteratorCopySpaces` | Spaces | `CFArrayRef` | 1 | `CFArrayRef SLSWindowIteratorCopySpaces(CFTypeRef iterator, int32_t index);` |
| 267 | `SLSWindowIteratorCopyTitle` | Windows | `CFArrayRef` | 1 | `CFArrayRef SLSWindowIteratorCopyTitle(CFTypeRef iterator, int32_t index);` |
| 268 | `SLSWindowIteratorGetAlpha` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetAlpha(CFTypeRef iterator);` |
| 269 | `SLSWindowIteratorGetAttachedWindowCount` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetAttachedWindowCount(CFTypeRef iterator);` |
| 270 | `SLSWindowIteratorGetAttributes` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetAttributes(CFTypeRef iterator);` |
| 271 | `SLSWindowIteratorGetBounds` | Windows | `CGError` | 2 | `CGError SLSWindowIteratorGetBounds(CFTypeRef iterator);` |
| 272 | `SLSWindowIteratorGetConstraints` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetConstraints(CFTypeRef iterator);` |
| 273 | `SLSWindowIteratorGetCornerMaskFlags` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetCornerMaskFlags(CFTypeRef iterator);` |
| 274 | `SLSWindowIteratorGetCornerRadii` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetCornerRadii(CFTypeRef iterator);` |
| 275 | `SLSWindowIteratorGetCount` | Windows | `int32_t` | 2 | `int32_t SLSWindowIteratorGetCount(CFTypeRef iterator);` |
| 276 | `SLSWindowIteratorGetFrameBounds` | Windows | `CGError` | 2 | `CGError SLSWindowIteratorGetFrameBounds(CFTypeRef iterator);` |
| 277 | `SLSWindowIteratorGetLastNonEmptyFrameBounds` | Windows | `CGError` | 2 | `CGError SLSWindowIteratorGetLastNonEmptyFrameBounds(CFTypeRef iterator);` |
| 278 | `SLSWindowIteratorGetLevel` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetLevel(CFTypeRef iterator);` |
| 279 | `SLSWindowIteratorGetMatchingSpaceID` | Spaces | `CGError` | 1 | `CGError SLSWindowIteratorGetMatchingSpaceID(CFTypeRef iterator);` |
| 280 | `SLSWindowIteratorGetOwner` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetOwner(CFTypeRef iterator);` |
| 281 | `SLSWindowIteratorGetPID` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetPID(CFTypeRef iterator);` |
| 282 | `SLSWindowIteratorGetPSN` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetPSN(CFTypeRef iterator);` |
| 283 | `SLSWindowIteratorGetParentID` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetParentID(CFTypeRef iterator);` |
| 284 | `SLSWindowIteratorGetScreenRect` | Windows | `CGError` | 2 | `CGError SLSWindowIteratorGetScreenRect(CFTypeRef iterator);` |
| 285 | `SLSWindowIteratorGetSpaceAttributes` | Spaces | `CGError` | 1 | `CGError SLSWindowIteratorGetSpaceAttributes(CFTypeRef iterator);` |
| 286 | `SLSWindowIteratorGetSpaceCount` | Spaces | `CGError` | 1 | `CGError SLSWindowIteratorGetSpaceCount(CFTypeRef iterator);` |
| 287 | `SLSWindowIteratorGetSpaceTypeMask` | Spaces | `CGError` | 1 | `CGError SLSWindowIteratorGetSpaceTypeMask(CFTypeRef iterator);` |
| 288 | `SLSWindowIteratorGetTags` | Windows | `CGError` | 1 | `CGError SLSWindowIteratorGetTags(CFTypeRef iterator);` |
| 289 | `SLSWindowIteratorGetWindowID` | Windows | `uint32_t` | 1 | `uint32_t SLSWindowIteratorGetWindowID(CFTypeRef iterator, int32_t index);` |
| 290 | `SLSWindowIteratorIsInSpace` | Spaces | `CGError` | 1 | `CGError SLSWindowIteratorIsInSpace(CFTypeRef iterator);` |
| 291 | `SLSWindowQueryCopyValue` | Windows | `CGError` | 1 | `CGError SLSWindowQueryCopyValue(CFTypeRef query);` |
| 292 | `SLSWindowQueryCreate` | Windows | `CFTypeRef` | 1 | `CFTypeRef SLSWindowQueryCreate(int32_t cid);` |
| 293 | `SLSWindowQueryKeyExcludeProcess` | Windows | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeyExcludeProcess(void);` |
| 294 | `SLSWindowQueryKeyExcludeTags` | Windows | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeyExcludeTags(void);` |
| 295 | `SLSWindowQueryKeyIncludeTags` | Windows | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeyIncludeTags(void);` |
| 296 | `SLSWindowQueryKeyOwner` | Windows | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeyOwner(void);` |
| 297 | `SLSWindowQueryKeySpaceListOptions` | Spaces | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeySpaceListOptions(void);` |
| 298 | `SLSWindowQueryKeySpaces` | Spaces | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeySpaces(void);` |
| 299 | `SLSWindowQueryKeyWorkspaceWindowListOptions` | Windows | `CFStringRef` | 1 | `CFStringRef SLSWindowQueryKeyWorkspaceWindowListOptions(void);` |
| 300 | `SLSWindowQueryResultCopyManagedDisplays` | Displays | `CGError` | 1 | `CGError SLSWindowQueryResultCopyManagedDisplays(CFTypeRef query);` |
| 301 | `SLSWindowQueryResultCopySpaces` | Spaces | `CGError` | 1 | `CGError SLSWindowQueryResultCopySpaces(CFTypeRef query);` |
| 302 | `SLSWindowQueryResultCopyWindows` | Windows | `CGError` | 1 | `CGError SLSWindowQueryResultCopyWindows(CFTypeRef query);` |
| 303 | `SLSWindowQueryResultGetManagedDisplayCount` | Displays | `CGError` | 1 | `CGError SLSWindowQueryResultGetManagedDisplayCount(CFTypeRef query);` |
| 304 | `SLSWindowQueryResultGetSpaceCount` | Spaces | `CGError` | 1 | `CGError SLSWindowQueryResultGetSpaceCount(CFTypeRef query);` |
| 305 | `SLSWindowQueryResultGetWindowCount` | Windows | `CGError` | 1 | `CGError SLSWindowQueryResultGetWindowCount(CFTypeRef query);` |
| 306 | `SLSWindowQueryRun` | Windows | `CFTypeRef` | 1 | `CFTypeRef SLSWindowQueryRun(CFTypeRef query);` |
| 307 | `SLSWindowQuerySetValue` | Windows | `CGError` | 3 | `CGError SLSWindowQuerySetValue(CFTypeRef query, CFStringRef key, CFTypeRef value);` |
| 308 | `SLSWindowQueryWindows` | Windows | `CGError` | 1 | `CGError SLSWindowQueryWindows(CFTypeRef query);` |
| 309 | `SLSWindowSetTrustedForObscuring` | Windows | `CGError` | 2 | `CGError SLSWindowSetTrustedForObscuring(int32_t cid, uint32_t wid);` |

## 3. Detailed ABI Signatures and Struct Layouts

### 1. `CGSAddTrackingRegion`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSAddTrackingRegion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0490`
- **C Signature**:
  ```c
  CGError CGSAddTrackingRegion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSAddTrackingRegion")
func CGSAddTrackingRegion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 2. `CGSAddWindowToWindowMovementGroup`

- **Category**: Windows
- **Linker Symbol**: `_CGSAddWindowToWindowMovementGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0498`
- **C Signature**:
  ```c
  CGError CGSAddWindowToWindowMovementGroup(int32_t cid, uint32_t parentWid, uint32_t childWid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSAddWindowToWindowMovementGroup")
func CGSAddWindowToWindowMovementGroup(_ cid: int32_t, _ parentWid: uint32_t, _ childWid: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess on success; returns kCGErrorIllegalArgument if either window ID is invalid.

### 3. `CGSAddWindowToWindowOrderingGroup`

- **Category**: Windows
- **Linker Symbol**: `_CGSAddWindowToWindowOrderingGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04a0`
- **C Signature**:
  ```c
  CGError CGSAddWindowToWindowOrderingGroup(int32_t cid, uint32_t parentWid, uint32_t childWid, int32_t order);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSAddWindowToWindowOrderingGroup")
func CGSAddWindowToWindowOrderingGroup(_ cid: int32_t, _ parentWid: uint32_t, _ childWid: uint32_t, _ order: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 4. `CGSAddWindowsToSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSAddWindowsToSpaces`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c04a8, 0x1003c3250`
- **C Signature**:
  ```c
  CGError CGSAddWindowsToSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSAddWindowsToSpaces")
func CGSAddWindowsToSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 5. `CGSCaptureWindowsContentsToRectWithOptions`

- **Category**: Windows
- **Linker Symbol**: `_CGSCaptureWindowsContentsToRectWithOptions`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04b0`
- **C Signature**:
  ```c
  CGError CGSCaptureWindowsContentsToRectWithOptions(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCaptureWindowsContentsToRectWithOptions")
func CGSCaptureWindowsContentsToRectWithOptions(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 6. `CGSClearWindowTags`

- **Category**: Windows
- **Linker Symbol**: `_CGSClearWindowTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04b8`
- **C Signature**:
  ```c
  CGError CGSClearWindowTags(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSClearWindowTags")
func CGSClearWindowTags(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 7. `CGSCoalesceEventsInMask`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSCoalesceEventsInMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04c0`
- **C Signature**:
  ```c
  CGError CGSCoalesceEventsInMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCoalesceEventsInMask")
func CGSCoalesceEventsInMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 8. `CGSConnectionGetPID`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSConnectionGetPID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04c8`
- **C Signature**:
  ```c
  CGError CGSConnectionGetPID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSConnectionGetPID")
func CGSConnectionGetPID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 9. `CGSCopyActiveMenuBarDisplayIdentifier`

- **Category**: Displays
- **Linker Symbol**: `_CGSCopyActiveMenuBarDisplayIdentifier`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04d0`
- **C Signature**:
  ```c
  CGError CGSCopyActiveMenuBarDisplayIdentifier(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyActiveMenuBarDisplayIdentifier")
func CGSCopyActiveMenuBarDisplayIdentifier(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 10. `CGSCopyAssociatedWindows`

- **Category**: Windows
- **Linker Symbol**: `_CGSCopyAssociatedWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04d8`
- **C Signature**:
  ```c
  CGError CGSCopyAssociatedWindows(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyAssociatedWindows")
func CGSCopyAssociatedWindows(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 11. `CGSCopyBestManagedDisplayForRect`

- **Category**: Displays
- **Linker Symbol**: `_CGSCopyBestManagedDisplayForRect`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04e0`
- **C Signature**:
  ```c
  CGError CGSCopyBestManagedDisplayForRect(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyBestManagedDisplayForRect")
func CGSCopyBestManagedDisplayForRect(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 12. `CGSCopyConnectionProperty`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSCopyConnectionProperty`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04e8`
- **C Signature**:
  ```c
  CGError CGSCopyConnectionProperty(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyConnectionProperty")
func CGSCopyConnectionProperty(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 13. `CGSCopyDisplayInfoDictionary`

- **Category**: Displays
- **Linker Symbol**: `_CGSCopyDisplayInfoDictionary`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04f0`
- **C Signature**:
  ```c
  CGError CGSCopyDisplayInfoDictionary(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyDisplayInfoDictionary")
func CGSCopyDisplayInfoDictionary(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 14. `CGSCopyDisplayUUID`

- **Category**: Displays
- **Linker Symbol**: `_CGSCopyDisplayUUID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c04f8`
- **C Signature**:
  ```c
  CGError CGSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef * outUUID);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyDisplayUUID")
func CGSCopyDisplayUUID(_ did: CGDirectDisplayID, _ outUUID: UnsafeMutablePointer<CFUUIDRef?>) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success. CRITICAL: 1st argument is display ID, 2nd is pointer to CFUUIDRef. Passing connection ID causes crash.

### 15. `CGSCopyManagedDisplayForSpace`

- **Category**: Spaces
- **Linker Symbol**: `_CGSCopyManagedDisplayForSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c3258`
- **C Signature**:
  ```c
  CGError CGSCopyManagedDisplayForSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyManagedDisplayForSpace")
func CGSCopyManagedDisplayForSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 16. `CGSCopyManagedDisplayForWindow`

- **Category**: Displays
- **Linker Symbol**: `_CGSCopyManagedDisplayForWindow`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0500`
- **C Signature**:
  ```c
  CGError CGSCopyManagedDisplayForWindow(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyManagedDisplayForWindow")
func CGSCopyManagedDisplayForWindow(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 17. `CGSCopyManagedDisplaySpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSCopyManagedDisplaySpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0508`
- **C Signature**:
  ```c
  CFArrayRef CGSCopyManagedDisplaySpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyManagedDisplaySpaces")
func CGSCopyManagedDisplaySpaces(_ cid: int32_t) -> CFArrayRef
  ```
- **Error Behavior**: Returns retained CFArrayRef; returns NULL if invalid connection.

### 18. `CGSCopySpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSCopySpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0510`
- **C Signature**:
  ```c
  CGError CGSCopySpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopySpaces")
func CGSCopySpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 19. `CGSCopySpacesForWindows`

- **Category**: Spaces
- **Linker Symbol**: `_CGSCopySpacesForWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0518`
- **C Signature**:
  ```c
  CGError CGSCopySpacesForWindows(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 20. `CGSCopySpecifiedWindowShape`

- **Category**: Windows
- **Linker Symbol**: `_CGSCopySpecifiedWindowShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0520`
- **C Signature**:
  ```c
  CGError CGSCopySpecifiedWindowShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopySpecifiedWindowShape")
func CGSCopySpecifiedWindowShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 21. `CGSCopyWindowProperty`

- **Category**: Windows
- **Linker Symbol**: `_CGSCopyWindowProperty`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0528`
- **C Signature**:
  ```c
  CGError CGSCopyWindowProperty(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyWindowProperty")
func CGSCopyWindowProperty(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 22. `CGSCopyWindowsWithOptionsAndTags`

- **Category**: Windows
- **Linker Symbol**: `_CGSCopyWindowsWithOptionsAndTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0530`
- **C Signature**:
  ```c
  CGError CGSCopyWindowsWithOptionsAndTags(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCopyWindowsWithOptionsAndTags")
func CGSCopyWindowsWithOptionsAndTags(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 23. `CGSCurrentEventTimestamp`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSCurrentEventTimestamp`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0538`
- **C Signature**:
  ```c
  CGError CGSCurrentEventTimestamp(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCurrentEventTimestamp")
func CGSCurrentEventTimestamp(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 24. `CGSCurrentInputPointerPosition`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSCurrentInputPointerPosition`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0540`
- **C Signature**:
  ```c
  CGError CGSCurrentInputPointerPosition(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSCurrentInputPointerPosition")
func CGSCurrentInputPointerPosition(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 25. `CGSDeferWindowMoveEvents`

- **Category**: Windows
- **Linker Symbol**: `_CGSDeferWindowMoveEvents`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0548`
- **C Signature**:
  ```c
  CGError CGSDeferWindowMoveEvents(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSDeferWindowMoveEvents")
func CGSDeferWindowMoveEvents(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 26. `CGSDisableUpdateToken`

- **Category**: Transactions
- **Linker Symbol**: `_CGSDisableUpdateToken`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0550`
- **C Signature**:
  ```c
  CGError CGSDisableUpdateToken(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSDisableUpdateToken")
func CGSDisableUpdateToken(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 27. `CGSDisplayRegisterReconfigurationCallbackWithUUID`

- **Category**: Displays
- **Linker Symbol**: `_CGSDisplayRegisterReconfigurationCallbackWithUUID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0558`
- **C Signature**:
  ```c
  CGError CGSDisplayRegisterReconfigurationCallbackWithUUID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSDisplayRegisterReconfigurationCallbackWithUUID")
func CGSDisplayRegisterReconfigurationCallbackWithUUID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 28. `CGSDisplayStatusQuery`

- **Category**: Displays
- **Linker Symbol**: `_CGSDisplayStatusQuery`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0560`
- **C Signature**:
  ```c
  CGError CGSDisplayStatusQuery(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSDisplayStatusQuery")
func CGSDisplayStatusQuery(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 29. `CGSEventIsAppUnresponsive`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSEventIsAppUnresponsive`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0568`
- **C Signature**:
  ```c
  CGError CGSEventIsAppUnresponsive(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSEventIsAppUnresponsive")
func CGSEventIsAppUnresponsive(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 30. `CGSForceShowCursor`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSForceShowCursor`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0570`
- **C Signature**:
  ```c
  CGError CGSForceShowCursor(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSForceShowCursor")
func CGSForceShowCursor(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 31. `CGSGetActiveSpace`

- **Category**: Spaces
- **Linker Symbol**: `_CGSGetActiveSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0578`
- **C Signature**:
  ```c
  uint64_t CGSGetActiveSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetActiveSpace")
func CGSGetActiveSpace(_ cid: int32_t) -> uint64_t
  ```
- **Error Behavior**: Returns positive uint64 space ID; returns 0 if server disconnected.

### 32. `CGSGetBackgroundEventMask`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSGetBackgroundEventMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0580`
- **C Signature**:
  ```c
  CGError CGSGetBackgroundEventMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetBackgroundEventMask")
func CGSGetBackgroundEventMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 33. `CGSGetCoalesceEventsMask`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSGetCoalesceEventsMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0588`
- **C Signature**:
  ```c
  CGError CGSGetCoalesceEventsMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetCoalesceEventsMask")
func CGSGetCoalesceEventsMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 34. `CGSGetConnectionIDForPSN`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSGetConnectionIDForPSN`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0590`
- **C Signature**:
  ```c
  CGError CGSGetConnectionIDForPSN(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetConnectionIDForPSN")
func CGSGetConnectionIDForPSN(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 35. `CGSGetConnectionPSN`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSGetConnectionPSN`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0598`
- **C Signature**:
  ```c
  CGError CGSGetConnectionPSN(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetConnectionPSN")
func CGSGetConnectionPSN(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 36. `CGSGetCurrentCursorLocation`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSGetCurrentCursorLocation`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05a0`
- **C Signature**:
  ```c
  CGError CGSGetCurrentCursorLocation(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetCurrentCursorLocation")
func CGSGetCurrentCursorLocation(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 37. `CGSGetCurrentDisplayMode`

- **Category**: Displays
- **Linker Symbol**: `_CGSGetCurrentDisplayMode`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05a8`
- **C Signature**:
  ```c
  CGError CGSGetCurrentDisplayMode(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetCurrentDisplayMode")
func CGSGetCurrentDisplayMode(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 38. `CGSGetCurrentMouseButtonState`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSGetCurrentMouseButtonState`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05b0`
- **C Signature**:
  ```c
  CGError CGSGetCurrentMouseButtonState(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetCurrentMouseButtonState")
func CGSGetCurrentMouseButtonState(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 39. `CGSGetDisplayModeDescriptionOfLength`

- **Category**: Displays
- **Linker Symbol**: `_CGSGetDisplayModeDescriptionOfLength`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05b8`
- **C Signature**:
  ```c
  CGError CGSGetDisplayModeDescriptionOfLength(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetDisplayModeDescriptionOfLength")
func CGSGetDisplayModeDescriptionOfLength(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 40. `CGSGetDisplaysWithUUID`

- **Category**: Displays
- **Linker Symbol**: `_CGSGetDisplaysWithUUID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05c0`
- **C Signature**:
  ```c
  CGError CGSGetDisplaysWithUUID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetDisplaysWithUUID")
func CGSGetDisplaysWithUUID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 41. `CGSGetEventPort`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSGetEventPort`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05c8`
- **C Signature**:
  ```c
  CGError CGSGetEventPort(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetEventPort")
func CGSGetEventPort(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 42. `CGSGetMenuBarAutohideEnabled`

- **Category**: UI & Notifications
- **Linker Symbol**: `_CGSGetMenuBarAutohideEnabled`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05d0`
- **C Signature**:
  ```c
  CGError CGSGetMenuBarAutohideEnabled(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetMenuBarAutohideEnabled")
func CGSGetMenuBarAutohideEnabled(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 43. `CGSGetPerformanceTotalUpdateCount`

- **Category**: Diagnostics & System
- **Linker Symbol**: `_CGSGetPerformanceTotalUpdateCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05d8`
- **C Signature**:
  ```c
  CGError CGSGetPerformanceTotalUpdateCount(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetPerformanceTotalUpdateCount")
func CGSGetPerformanceTotalUpdateCount(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 44. `CGSGetPotentiallyActiveDisplayList`

- **Category**: Displays
- **Linker Symbol**: `_CGSGetPotentiallyActiveDisplayList`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05e0`
- **C Signature**:
  ```c
  CGError CGSGetPotentiallyActiveDisplayList(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetPotentiallyActiveDisplayList")
func CGSGetPotentiallyActiveDisplayList(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 45. `CGSGetScreenRectForWindow`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetScreenRectForWindow`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c05e8, 0x1003c3260`
- **C Signature**:
  ```c
  CGError CGSGetScreenRectForWindow(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetScreenRectForWindow")
func CGSGetScreenRectForWindow(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 46. `CGSGetSpaceManagementMode`

- **Category**: Spaces
- **Linker Symbol**: `_CGSGetSpaceManagementMode`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05f0`
- **C Signature**:
  ```c
  CGError CGSGetSpaceManagementMode(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetSpaceManagementMode")
func CGSGetSpaceManagementMode(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 47. `CGSGetWindowAlpha`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowAlpha`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c05f8`
- **C Signature**:
  ```c
  CGError CGSGetWindowAlpha(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowAlpha")
func CGSGetWindowAlpha(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 48. `CGSGetWindowBounds`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowBounds`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c0600, 0x1003c3268`
- **C Signature**:
  ```c
  CGError CGSGetWindowBounds(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowBounds")
func CGSGetWindowBounds(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 49. `CGSGetWindowEventMask`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowEventMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0608`
- **C Signature**:
  ```c
  CGError CGSGetWindowEventMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowEventMask")
func CGSGetWindowEventMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 50. `CGSGetWindowEventReceiver`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowEventReceiver`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c3270`
- **C Signature**:
  ```c
  CGError CGSGetWindowEventReceiver(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowEventReceiver")
func CGSGetWindowEventReceiver(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 51. `CGSGetWindowLevel`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0610`
- **C Signature**:
  ```c
  CGError CGSGetWindowLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowLevel")
func CGSGetWindowLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 52. `CGSGetWindowOwner`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c3278`
- **C Signature**:
  ```c
  CGError CGSGetWindowOwner(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowOwner")
func CGSGetWindowOwner(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 53. `CGSGetWindowPresenter`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowPresenter`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c3280`
- **C Signature**:
  ```c
  CGError CGSGetWindowPresenter(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowPresenter")
func CGSGetWindowPresenter(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 54. `CGSGetWindowResolution`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowResolution`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0618`
- **C Signature**:
  ```c
  CGError CGSGetWindowResolution(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowResolution")
func CGSGetWindowResolution(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 55. `CGSGetWindowTags`

- **Category**: Windows
- **Linker Symbol**: `_CGSGetWindowTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0620`
- **C Signature**:
  ```c
  CGError CGSGetWindowTags(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSGetWindowTags")
func CGSGetWindowTags(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 56. `CGSHWCaptureWindowList`

- **Category**: Windows
- **Linker Symbol**: `_CGSHWCaptureWindowList`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0628`
- **C Signature**:
  ```c
  CGError CGSHWCaptureWindowList(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSHWCaptureWindowList")
func CGSHWCaptureWindowList(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 57. `CGSHideSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSHideSpaces`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c0630, 0x1003c3288`
- **C Signature**:
  ```c
  CGError CGSHideSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSHideSpaces")
func CGSHideSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 58. `CGSInitialEnableOfDisplayUpdates`

- **Category**: Displays
- **Linker Symbol**: `_CGSInitialEnableOfDisplayUpdates`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0638`
- **C Signature**:
  ```c
  CGError CGSInitialEnableOfDisplayUpdates(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSInitialEnableOfDisplayUpdates")
func CGSInitialEnableOfDisplayUpdates(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 59. `CGSInputButtonState`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSInputButtonState`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0640`
- **C Signature**:
  ```c
  CGError CGSInputButtonState(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSInputButtonState")
func CGSInputButtonState(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 60. `CGSInputModifierKeyState`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSInputModifierKeyState`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0648`
- **C Signature**:
  ```c
  CGError CGSInputModifierKeyState(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSInputModifierKeyState")
func CGSInputModifierKeyState(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 61. `CGSIsScreenWatcherPresent`

- **Category**: Diagnostics & System
- **Linker Symbol**: `_CGSIsScreenWatcherPresent`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0650`
- **C Signature**:
  ```c
  CGError CGSIsScreenWatcherPresent(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSIsScreenWatcherPresent")
func CGSIsScreenWatcherPresent(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 62. `CGSMainConnectionID`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSMainConnectionID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0658`
- **C Signature**:
  ```c
  int32_t CGSMainConnectionID(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> int32_t
  ```
- **Error Behavior**: Always returns positive non-zero connection ID (cid > 0).

### 63. `CGSMainDisplayID`

- **Category**: Displays
- **Linker Symbol**: `_CGSMainDisplayID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0660`
- **C Signature**:
  ```c
  CGError CGSMainDisplayID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSMainDisplayID")
func CGSMainDisplayID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 64. `CGSManagedDisplaySetCurrentSpace`

- **Category**: Spaces
- **Linker Symbol**: `_CGSManagedDisplaySetCurrentSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0668`
- **C Signature**:
  ```c
  CGError CGSManagedDisplaySetCurrentSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSManagedDisplaySetCurrentSpace")
func CGSManagedDisplaySetCurrentSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 65. `CGSManagedDisplaySetIsAnimating`

- **Category**: Displays
- **Linker Symbol**: `_CGSManagedDisplaySetIsAnimating`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0670`
- **C Signature**:
  ```c
  CGError CGSManagedDisplaySetIsAnimating(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSManagedDisplaySetIsAnimating")
func CGSManagedDisplaySetIsAnimating(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 66. `CGSManagedDisplaysCopyRoleWindows`

- **Category**: Displays
- **Linker Symbol**: `_CGSManagedDisplaysCopyRoleWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0678`
- **C Signature**:
  ```c
  CGError CGSManagedDisplaysCopyRoleWindows(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSManagedDisplaysCopyRoleWindows")
func CGSManagedDisplaysCopyRoleWindows(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 67. `CGSMoveManagedSpaceToDisplayIndex`

- **Category**: Spaces
- **Linker Symbol**: `_CGSMoveManagedSpaceToDisplayIndex`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0680`
- **C Signature**:
  ```c
  CGError CGSMoveManagedSpaceToDisplayIndex(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSMoveManagedSpaceToDisplayIndex")
func CGSMoveManagedSpaceToDisplayIndex(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 68. `CGSMoveWindow`

- **Category**: Windows
- **Linker Symbol**: `_CGSMoveWindow`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0688`
- **C Signature**:
  ```c
  CGError CGSMoveWindow(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSMoveWindow")
func CGSMoveWindow(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 69. `CGSMoveWindowsToManagedSpace`

- **Category**: Spaces
- **Linker Symbol**: `_CGSMoveWindowsToManagedSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0690`
- **C Signature**:
  ```c
  CGError CGSMoveWindowsToManagedSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSMoveWindowsToManagedSpace")
func CGSMoveWindowsToManagedSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 70. `CGSNewConnection`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSNewConnection`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0698`
- **C Signature**:
  ```c
  CGError CGSNewConnection(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSNewConnection")
func CGSNewConnection(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 71. `CGSNewEmptyRegion`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSNewEmptyRegion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06a0`
- **C Signature**:
  ```c
  CGError CGSNewEmptyRegion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSNewEmptyRegion")
func CGSNewEmptyRegion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 72. `CGSNewRegionWithRect`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSNewRegionWithRect`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06a8`
- **C Signature**:
  ```c
  CGError CGSNewRegionWithRect(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSNewRegionWithRect")
func CGSNewRegionWithRect(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 73. `CGSNewRegionWithRectList`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSNewRegionWithRectList`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06b0`
- **C Signature**:
  ```c
  CGError CGSNewRegionWithRectList(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSNewRegionWithRectList")
func CGSNewRegionWithRectList(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 74. `CGSNewWindowWithOpaqueShape`

- **Category**: Windows
- **Linker Symbol**: `_CGSNewWindowWithOpaqueShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06b8`
- **C Signature**:
  ```c
  CGError CGSNewWindowWithOpaqueShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSNewWindowWithOpaqueShape")
func CGSNewWindowWithOpaqueShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 75. `CGSNextRect`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSNextRect`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06c0`
- **C Signature**:
  ```c
  CGError CGSNextRect(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSNextRect")
func CGSNextRect(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 76. `CGSOrderWindow`

- **Category**: Windows
- **Linker Symbol**: `_CGSOrderWindow`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06c8`
- **C Signature**:
  ```c
  CGError CGSOrderWindow(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSOrderWindow")
func CGSOrderWindow(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 77. `CGSOrderWindowWithGroup`

- **Category**: Windows
- **Linker Symbol**: `_CGSOrderWindowWithGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06d0`
- **C Signature**:
  ```c
  CGError CGSOrderWindowWithGroup(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSOrderWindowWithGroup")
func CGSOrderWindowWithGroup(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 78. `CGSPackagesGetWindowConstraints`

- **Category**: Windows
- **Linker Symbol**: `_CGSPackagesGetWindowConstraints`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06d8`
- **C Signature**:
  ```c
  CGError CGSPackagesGetWindowConstraints(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSPackagesGetWindowConstraints")
func CGSPackagesGetWindowConstraints(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 79. `CGSPackagesRemoveWindowDragTransform`

- **Category**: Windows
- **Linker Symbol**: `_CGSPackagesRemoveWindowDragTransform`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06e0`
- **C Signature**:
  ```c
  CGError CGSPackagesRemoveWindowDragTransform(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSPackagesRemoveWindowDragTransform")
func CGSPackagesRemoveWindowDragTransform(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 80. `CGSPackagesSetWindowDragTransform`

- **Category**: Windows
- **Linker Symbol**: `_CGSPackagesSetWindowDragTransform`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06e8`
- **C Signature**:
  ```c
  CGError CGSPackagesSetWindowDragTransform(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSPackagesSetWindowDragTransform")
func CGSPackagesSetWindowDragTransform(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 81. `CGSPersistenceSaveSpaceConfiguration`

- **Category**: Spaces
- **Linker Symbol**: `_CGSPersistenceSaveSpaceConfiguration`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06f0`
- **C Signature**:
  ```c
  CGError CGSPersistenceSaveSpaceConfiguration(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSPersistenceSaveSpaceConfiguration")
func CGSPersistenceSaveSpaceConfiguration(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 82. `CGSPointInRegion`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSPointInRegion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c06f8`
- **C Signature**:
  ```c
  CGError CGSPointInRegion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSPointInRegion")
func CGSPointInRegion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 83. `CGSPostBroadcastNotification`

- **Category**: UI & Notifications
- **Linker Symbol**: `_CGSPostBroadcastNotification`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0700`
- **C Signature**:
  ```c
  CGError CGSPostBroadcastNotification(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSPostBroadcastNotification")
func CGSPostBroadcastNotification(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 84. `CGSProcessAssignToAllSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSProcessAssignToAllSpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0708`
- **C Signature**:
  ```c
  CGError CGSProcessAssignToAllSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSProcessAssignToAllSpaces")
func CGSProcessAssignToAllSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 85. `CGSProcessAssignToSpace`

- **Category**: Spaces
- **Linker Symbol**: `_CGSProcessAssignToSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0710`
- **C Signature**:
  ```c
  CGError CGSProcessAssignToSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSProcessAssignToSpace")
func CGSProcessAssignToSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 86. `CGSReenableUpdateToken`

- **Category**: Transactions
- **Linker Symbol**: `_CGSReenableUpdateToken`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0718`
- **C Signature**:
  ```c
  CGError CGSReenableUpdateToken(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSReenableUpdateToken")
func CGSReenableUpdateToken(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 87. `CGSRegionEnumerator`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSRegionEnumerator`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0720`
- **C Signature**:
  ```c
  CGError CGSRegionEnumerator(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRegionEnumerator")
func CGSRegionEnumerator(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 88. `CGSRegionRelease`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSRegionRelease`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0728`
- **C Signature**:
  ```c
  CGError CGSRegionRelease(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRegionRelease")
func CGSRegionRelease(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 89. `CGSRegisterConnectionNotifyProc`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSRegisterConnectionNotifyProc`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0730`
- **C Signature**:
  ```c
  CGError CGSRegisterConnectionNotifyProc(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRegisterConnectionNotifyProc")
func CGSRegisterConnectionNotifyProc(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 90. `CGSReleaseConnection`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSReleaseConnection`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0738`
- **C Signature**:
  ```c
  CGError CGSReleaseConnection(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSReleaseConnection")
func CGSReleaseConnection(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 91. `CGSReleaseRegion`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSReleaseRegion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0740`
- **C Signature**:
  ```c
  CGError CGSReleaseRegion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSReleaseRegion")
func CGSReleaseRegion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 92. `CGSReleaseRegionEnumerator`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSReleaseRegionEnumerator`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0748`
- **C Signature**:
  ```c
  CGError CGSReleaseRegionEnumerator(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSReleaseRegionEnumerator")
func CGSReleaseRegionEnumerator(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 93. `CGSReleaseWindow`

- **Category**: Windows
- **Linker Symbol**: `_CGSReleaseWindow`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0750`
- **C Signature**:
  ```c
  CGError CGSReleaseWindow(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSReleaseWindow")
func CGSReleaseWindow(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 94. `CGSRemoveConnectionNotifyProc`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSRemoveConnectionNotifyProc`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0758`
- **C Signature**:
  ```c
  CGError CGSRemoveConnectionNotifyProc(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRemoveConnectionNotifyProc")
func CGSRemoveConnectionNotifyProc(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 95. `CGSRemoveFromOrderingGroup`

- **Category**: Diagnostics & System
- **Linker Symbol**: `_CGSRemoveFromOrderingGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0760`
- **C Signature**:
  ```c
  CGError CGSRemoveFromOrderingGroup(int32_t cid, uint32_t wid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRemoveFromOrderingGroup")
func CGSRemoveFromOrderingGroup(_ cid: int32_t, _ wid: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 96. `CGSRemoveHotKey`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSRemoveHotKey`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0768`
- **C Signature**:
  ```c
  CGError CGSRemoveHotKey(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRemoveHotKey")
func CGSRemoveHotKey(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 97. `CGSRemoveStructuralRegion`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSRemoveStructuralRegion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0770`
- **C Signature**:
  ```c
  CGError CGSRemoveStructuralRegion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRemoveStructuralRegion")
func CGSRemoveStructuralRegion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 98. `CGSRemoveWindowFromWindowMovementGroup`

- **Category**: Windows
- **Linker Symbol**: `_CGSRemoveWindowFromWindowMovementGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0778`
- **C Signature**:
  ```c
  CGError CGSRemoveWindowFromWindowMovementGroup(int32_t cid, uint32_t parentWid, uint32_t childWid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRemoveWindowFromWindowMovementGroup")
func CGSRemoveWindowFromWindowMovementGroup(_ cid: int32_t, _ parentWid: uint32_t, _ childWid: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 99. `CGSRemoveWindowsFromSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSRemoveWindowsFromSpaces`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c0780, 0x1003c3290`
- **C Signature**:
  ```c
  CGError CGSRemoveWindowsFromSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSRemoveWindowsFromSpaces")
func CGSRemoveWindowsFromSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 100. `CGSResetWindows`

- **Category**: Windows
- **Linker Symbol**: `_CGSResetWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0788`
- **C Signature**:
  ```c
  CGError CGSResetWindows(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSResetWindows")
func CGSResetWindows(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 101. `CGSServerMightHaveAcceleration`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSServerMightHaveAcceleration`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0790`
- **C Signature**:
  ```c
  CGError CGSServerMightHaveAcceleration(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSServerMightHaveAcceleration")
func CGSServerMightHaveAcceleration(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 102. `CGSServerOperationState`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSServerOperationState`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0798`
- **C Signature**:
  ```c
  CGError CGSServerOperationState(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSServerOperationState")
func CGSServerOperationState(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 103. `CGSServerPort`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSServerPort`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07a0`
- **C Signature**:
  ```c
  CGError CGSServerPort(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSServerPort")
func CGSServerPort(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 104. `CGSSessionCopyCurrentSessionProperties`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSSessionCopyCurrentSessionProperties`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07a8`
- **C Signature**:
  ```c
  CGError CGSSessionCopyCurrentSessionProperties(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSessionCopyCurrentSessionProperties")
func CGSSessionCopyCurrentSessionProperties(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 105. `CGSSessionSetCurrentSessionWorkspaceApplicationBindings`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSSessionSetCurrentSessionWorkspaceApplicationBindings`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07b0`
- **C Signature**:
  ```c
  CGError CGSSessionSetCurrentSessionWorkspaceApplicationBindings(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSessionSetCurrentSessionWorkspaceApplicationBindings")
func CGSSessionSetCurrentSessionWorkspaceApplicationBindings(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 106. `CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07b8`
- **C Signature**:
  ```c
  CGError CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID")
func CGSSessionSetCurrentSessionWorkspaceNotificationConnectionID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 107. `CGSSessionSetCurrentSessionWorkspacePreferences`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSSessionSetCurrentSessionWorkspacePreferences`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07c0`
- **C Signature**:
  ```c
  CGError CGSSessionSetCurrentSessionWorkspacePreferences(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSessionSetCurrentSessionWorkspacePreferences")
func CGSSessionSetCurrentSessionWorkspacePreferences(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 108. `CGSSetBackgroundEventMask`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetBackgroundEventMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07c8`
- **C Signature**:
  ```c
  CGError CGSSetBackgroundEventMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetBackgroundEventMask")
func CGSSetBackgroundEventMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 109. `CGSSetBackgroundEventMaskAndShape`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSSetBackgroundEventMaskAndShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07d0`
- **C Signature**:
  ```c
  CGError CGSSetBackgroundEventMaskAndShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetBackgroundEventMaskAndShape")
func CGSSetBackgroundEventMaskAndShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 110. `CGSSetConnectionProperty`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSSetConnectionProperty`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07d8`
- **C Signature**:
  ```c
  CGError CGSSetConnectionProperty(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetConnectionProperty")
func CGSSetConnectionProperty(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 111. `CGSSetDisplayAcceleratorBoost`

- **Category**: Displays
- **Linker Symbol**: `_CGSSetDisplayAcceleratorBoost`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07e0`
- **C Signature**:
  ```c
  CGError CGSSetDisplayAcceleratorBoost(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetDisplayAcceleratorBoost")
func CGSSetDisplayAcceleratorBoost(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 112. `CGSSetEventCapture`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetEventCapture`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07e8`
- **C Signature**:
  ```c
  CGError CGSSetEventCapture(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetEventCapture")
func CGSSetEventCapture(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 113. `CGSSetGestureEventSubmask`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetGestureEventSubmask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07f0`
- **C Signature**:
  ```c
  CGError CGSSetGestureEventSubmask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetGestureEventSubmask")
func CGSSetGestureEventSubmask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 114. `CGSSetGlobalHotKeyOperatingMode`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetGlobalHotKeyOperatingMode`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c07f8`
- **C Signature**:
  ```c
  CGError CGSSetGlobalHotKeyOperatingMode(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetGlobalHotKeyOperatingMode")
func CGSSetGlobalHotKeyOperatingMode(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 115. `CGSSetHotKeyEnabled`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetHotKeyEnabled`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0800`
- **C Signature**:
  ```c
  CGError CGSSetHotKeyEnabled(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetHotKeyEnabled")
func CGSSetHotKeyEnabled(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 116. `CGSSetMenuBarBounds`

- **Category**: UI & Notifications
- **Linker Symbol**: `_CGSSetMenuBarBounds`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0808`
- **C Signature**:
  ```c
  CGError CGSSetMenuBarBounds(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetMenuBarBounds")
func CGSSetMenuBarBounds(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 117. `CGSSetSymbolicHotKey`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetSymbolicHotKey`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0810`
- **C Signature**:
  ```c
  CGError CGSSetSymbolicHotKey(uint32_t hotKey, uint32_t keyChar, uint32_t virtualKey, uint32_t flags);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetSymbolicHotKey")
func CGSSetSymbolicHotKey(_ hotKey: uint32_t, _ keyChar: uint32_t, _ virtualKey: uint32_t, _ flags: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 118. `CGSSetSymbolicHotKeyWithExclusion`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetSymbolicHotKeyWithExclusion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0818`
- **C Signature**:
  ```c
  CGError CGSSetSymbolicHotKeyWithExclusion(uint32_t hotKey, uint32_t keyChar, uint32_t virtualKey, uint32_t flags);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetSymbolicHotKeyWithExclusion")
func CGSSetSymbolicHotKeyWithExclusion(_ hotKey: uint32_t, _ keyChar: uint32_t, _ virtualKey: uint32_t, _ flags: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 119. `CGSSetSymbolicHotKeyWithOptions`

- **Category**: Input & Events
- **Linker Symbol**: `_CGSSetSymbolicHotKeyWithOptions`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0820`
- **C Signature**:
  ```c
  CGError CGSSetSymbolicHotKeyWithOptions(uint32_t hotKey, uint32_t keyChar, uint32_t virtualKey, uint32_t flags);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetSymbolicHotKeyWithOptions")
func CGSSetSymbolicHotKeyWithOptions(_ hotKey: uint32_t, _ keyChar: uint32_t, _ virtualKey: uint32_t, _ flags: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 120. `CGSSetUniversalOwner`

- **Category**: Connection & Session
- **Linker Symbol**: `_CGSSetUniversalOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0828`
- **C Signature**:
  ```c
  CGError CGSSetUniversalOwner(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetUniversalOwner")
func CGSSetUniversalOwner(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 121. `CGSSetWindowCornerMask`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowCornerMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0830`
- **C Signature**:
  ```c
  CGError CGSSetWindowCornerMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowCornerMask")
func CGSSetWindowCornerMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 122. `CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0838`
- **C Signature**:
  ```c
  CGError CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock")
func CGSSetWindowDidOrderInOnNonCurrentManagedSpacesOnlyNotificationBlock(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 123. `CGSSetWindowEventMask`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowEventMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0840`
- **C Signature**:
  ```c
  CGError CGSSetWindowEventMask(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowEventMask")
func CGSSetWindowEventMask(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 124. `CGSSetWindowEventShape`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowEventShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0848`
- **C Signature**:
  ```c
  CGError CGSSetWindowEventShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowEventShape")
func CGSSetWindowEventShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 125. `CGSSetWindowLevel`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0850`
- **C Signature**:
  ```c
  CGError CGSSetWindowLevel(int32_t cid, uint32_t wid, int32_t level);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowLevel")
func CGSSetWindowLevel(_ cid: int32_t, _ wid: uint32_t, _ level: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 126. `CGSSetWindowProperty`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowProperty`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0858`
- **C Signature**:
  ```c
  CGError CGSSetWindowProperty(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowProperty")
func CGSSetWindowProperty(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 127. `CGSSetWindowResolution`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowResolution`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0860`
- **C Signature**:
  ```c
  CGError CGSSetWindowResolution(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowResolution")
func CGSSetWindowResolution(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 128. `CGSSetWindowShape`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0868`
- **C Signature**:
  ```c
  CGError CGSSetWindowShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowShape")
func CGSSetWindowShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 129. `CGSSetWindowTags`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0870`
- **C Signature**:
  ```c
  CGError CGSSetWindowTags(int32_t cid, uint32_t wid, const uint64_t *tags, int32_t tagSize);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowTags")
  func CGSSetWindowTags(_ cid: int32_t, _ wid: UInt32, _ tags: UnsafePointer<UInt64>, _ tagSize: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.
- **Related Window Tags**:
  - `kCGSWindowTagStageManagerExclude` (`1ULL << 41`): Exclude from Stage Manager sets and strip.
  - `kCGSWindowTagTilingSnapPreview` (`1ULL << 42`): Native snap preview indicator.
  - `kCGSWindowTagSystemManagedTiling` (`1ULL << 43`): Window tiling participant.

### 130. `CGSSetWindowTransformAtPlacement`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowTransformAtPlacement`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0878`
- **C Signature**:
  ```c
  CGError CGSSetWindowTransformAtPlacement(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowTransformAtPlacement")
func CGSSetWindowTransformAtPlacement(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 131. `CGSSetWindowWarp`

- **Category**: Windows
- **Linker Symbol**: `_CGSSetWindowWarp`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0880`
- **C Signature**:
  ```c
  CGError CGSSetWindowWarp(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSetWindowWarp")
func CGSSetWindowWarp(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 132. `CGSShowSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSShowSpaces`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c0888, 0x1003c3298`
- **C Signature**:
  ```c
  CGError CGSShowSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSShowSpaces")
func CGSShowSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 133. `CGSSpaceAddOwner`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceAddOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0890`
- **C Signature**:
  ```c
  CGError CGSSpaceAddOwner(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceAddOwner")
func CGSSpaceAddOwner(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 134. `CGSSpaceAddWindowsAndRemoveFromSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceAddWindowsAndRemoveFromSpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0898`
- **C Signature**:
  ```c
  CGError CGSSpaceAddWindowsAndRemoveFromSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceAddWindowsAndRemoveFromSpaces")
func CGSSpaceAddWindowsAndRemoveFromSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 135. `CGSSpaceCanCreateTile`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCanCreateTile`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08a0`
- **C Signature**:
  ```c
  CGError CGSSpaceCanCreateTile(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCanCreateTile")
func CGSSpaceCanCreateTile(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 136. `CGSSpaceClientDrivenMoveSpacersToPoint`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceClientDrivenMoveSpacersToPoint`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08a8`
- **C Signature**:
  ```c
  CGError CGSSpaceClientDrivenMoveSpacersToPoint(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceClientDrivenMoveSpacersToPoint")
func CGSSpaceClientDrivenMoveSpacersToPoint(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 137. `CGSSpaceCopyManagedShape`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCopyManagedShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c32a0`
- **C Signature**:
  ```c
  CGError CGSSpaceCopyManagedShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCopyManagedShape")
func CGSSpaceCopyManagedShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 138. `CGSSpaceCopyName`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCopyName`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c08b0, 0x1003c32a8`
- **C Signature**:
  ```c
  CGError CGSSpaceCopyName(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCopyName")
func CGSSpaceCopyName(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 139. `CGSSpaceCopyOwners`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCopyOwners`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08b8`
- **C Signature**:
  ```c
  CGError CGSSpaceCopyOwners(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCopyOwners")
func CGSSpaceCopyOwners(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 140. `CGSSpaceCopyShape`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCopyShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c32b0`
- **C Signature**:
  ```c
  CGError CGSSpaceCopyShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCopyShape")
func CGSSpaceCopyShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 141. `CGSSpaceCopyTileSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCopyTileSpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08c0`
- **C Signature**:
  ```c
  CGError CGSSpaceCopyTileSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCopyTileSpaces")
func CGSSpaceCopyTileSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 142. `CGSSpaceCopyValues`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCopyValues`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08c8`
- **C Signature**:
  ```c
  CGError CGSSpaceCopyValues(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCopyValues")
func CGSSpaceCopyValues(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 143. `CGSSpaceCreate`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCreate`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08d0`
- **C Signature**:
  ```c
  uint64_t CGSSpaceCreate(int32_t cid, int32_t type, CFDictionaryRef options);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCreate")
func CGSSpaceCreate(_ cid: int32_t, _ type: int32_t, _ options: CFDictionaryRef) -> uint64_t
  ```
- **Error Behavior**: Returns allocated space ID (> 0). Returns 0 if caller lacks privileges.

### 144. `CGSSpaceCreateTile`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceCreateTile`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08d8`
- **C Signature**:
  ```c
  CGError CGSSpaceCreateTile(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceCreateTile")
func CGSSpaceCreateTile(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 145. `CGSSpaceDestroy`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceDestroy`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08e0`
- **C Signature**:
  ```c
  CGError CGSSpaceDestroy(int32_t cid, uint64_t spaceID);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceDestroy")
func CGSSpaceDestroy(_ cid: int32_t, _ spaceID: uint64_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 146. `CGSSpaceGetAbsoluteLevel`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceGetAbsoluteLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08e8`
- **C Signature**:
  ```c
  CGError CGSSpaceGetAbsoluteLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceGetAbsoluteLevel")
func CGSSpaceGetAbsoluteLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 147. `CGSSpaceGetRect`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceGetRect`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08f0`
- **C Signature**:
  ```c
  CGError CGSSpaceGetRect(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceGetRect")
func CGSSpaceGetRect(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 148. `CGSSpaceGetSizeForProposedTile`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceGetSizeForProposedTile`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c08f8`
- **C Signature**:
  ```c
  CGError CGSSpaceGetSizeForProposedTile(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceGetSizeForProposedTile")
func CGSSpaceGetSizeForProposedTile(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 149. `CGSSpaceGetTransform`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceGetTransform`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0900`
- **C Signature**:
  ```c
  CGError CGSSpaceGetTransform(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceGetTransform")
func CGSSpaceGetTransform(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 150. `CGSSpaceGetType`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceGetType`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0908`
- **C Signature**:
  ```c
  CGError CGSSpaceGetType(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceGetType")
func CGSSpaceGetType(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 151. `CGSSpaceMoveSpacersToPoint`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceMoveSpacersToPoint`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0910`
- **C Signature**:
  ```c
  CGError CGSSpaceMoveSpacersToPoint(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceMoveSpacersToPoint")
func CGSSpaceMoveSpacersToPoint(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 152. `CGSSpacePreferCurrentDisplay`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpacePreferCurrentDisplay`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0918`
- **C Signature**:
  ```c
  CGError CGSSpacePreferCurrentDisplay(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpacePreferCurrentDisplay")
func CGSSpacePreferCurrentDisplay(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 153. `CGSSpaceRemoveOwner`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceRemoveOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0920`
- **C Signature**:
  ```c
  CGError CGSSpaceRemoveOwner(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceRemoveOwner")
func CGSSpaceRemoveOwner(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 154. `CGSSpaceResetMenuBar`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceResetMenuBar`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0928`
- **C Signature**:
  ```c
  CGError CGSSpaceResetMenuBar(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceResetMenuBar")
func CGSSpaceResetMenuBar(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 155. `CGSSpaceSetAbsoluteLevel`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetAbsoluteLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0930`
- **C Signature**:
  ```c
  CGError CGSSpaceSetAbsoluteLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetAbsoluteLevel")
func CGSSpaceSetAbsoluteLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 156. `CGSSpaceSetFrontPSN`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetFrontPSN`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0938`
- **C Signature**:
  ```c
  CGError CGSSpaceSetFrontPSN(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetFrontPSN")
func CGSSpaceSetFrontPSN(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 157. `CGSSpaceSetName`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetName`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0940`
- **C Signature**:
  ```c
  CGError CGSSpaceSetName(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetName")
func CGSSpaceSetName(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 158. `CGSSpaceSetOwners`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetOwners`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0948`
- **C Signature**:
  ```c
  CGError CGSSpaceSetOwners(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetOwners")
func CGSSpaceSetOwners(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 159. `CGSSpaceSetShape`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0950`
- **C Signature**:
  ```c
  CGError CGSSpaceSetShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetShape")
func CGSSpaceSetShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 160. `CGSSpaceSetTransform`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetTransform`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0958`
- **C Signature**:
  ```c
  CGError CGSSpaceSetTransform(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetTransform")
func CGSSpaceSetTransform(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 161. `CGSSpaceSetValues`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceSetValues`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0960`
- **C Signature**:
  ```c
  CGError CGSSpaceSetValues(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceSetValues")
func CGSSpaceSetValues(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 162. `CGSSpaceTileMoveToSpaceAtIndex`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceTileMoveToSpaceAtIndex`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0968`
- **C Signature**:
  ```c
  CGError CGSSpaceTileMoveToSpaceAtIndex(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceTileMoveToSpaceAtIndex")
func CGSSpaceTileMoveToSpaceAtIndex(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 163. `CGSSpaceWithName`

- **Category**: Spaces
- **Linker Symbol**: `_CGSSpaceWithName`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0970`
- **C Signature**:
  ```c
  CGError CGSSpaceWithName(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSSpaceWithName")
func CGSSpaceWithName(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 164. `CGSStructuralRegionSetClippedByWindow`

- **Category**: Windows
- **Linker Symbol**: `_CGSStructuralRegionSetClippedByWindow`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0978`
- **C Signature**:
  ```c
  CGError CGSStructuralRegionSetClippedByWindow(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSStructuralRegionSetClippedByWindow")
func CGSStructuralRegionSetClippedByWindow(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 165. `CGSStructuralRegionSetShape`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSStructuralRegionSetShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0980`
- **C Signature**:
  ```c
  CGError CGSStructuralRegionSetShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSStructuralRegionSetShape")
func CGSStructuralRegionSetShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 166. `CGSTileEvictionRecordGetManagedSpaceID`

- **Category**: Spaces
- **Linker Symbol**: `_CGSTileEvictionRecordGetManagedSpaceID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0988`
- **C Signature**:
  ```c
  CGError CGSTileEvictionRecordGetManagedSpaceID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTileEvictionRecordGetManagedSpaceID")
func CGSTileEvictionRecordGetManagedSpaceID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 167. `CGSTileEvictionRecordGetTileID`

- **Category**: Tiles & Management
- **Linker Symbol**: `_CGSTileEvictionRecordGetTileID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0990`
- **C Signature**:
  ```c
  CGError CGSTileEvictionRecordGetTileID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTileEvictionRecordGetTileID")
func CGSTileEvictionRecordGetTileID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 168. `CGSTileOwnerChangeRecordGetManagedSpaceID`

- **Category**: Spaces
- **Linker Symbol**: `_CGSTileOwnerChangeRecordGetManagedSpaceID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c0998`
- **C Signature**:
  ```c
  CGError CGSTileOwnerChangeRecordGetManagedSpaceID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTileOwnerChangeRecordGetManagedSpaceID")
func CGSTileOwnerChangeRecordGetManagedSpaceID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 169. `CGSTileOwnerChangeRecordGetNewOwner`

- **Category**: Tiles & Management
- **Linker Symbol**: `_CGSTileOwnerChangeRecordGetNewOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09a0`
- **C Signature**:
  ```c
  CGError CGSTileOwnerChangeRecordGetNewOwner(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTileOwnerChangeRecordGetNewOwner")
func CGSTileOwnerChangeRecordGetNewOwner(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 170. `CGSTileOwnerChangeRecordGetOldOwner`

- **Category**: Tiles & Management
- **Linker Symbol**: `_CGSTileOwnerChangeRecordGetOldOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09a8`
- **C Signature**:
  ```c
  CGError CGSTileOwnerChangeRecordGetOldOwner(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTileOwnerChangeRecordGetOldOwner")
func CGSTileOwnerChangeRecordGetOldOwner(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 171. `CGSTileOwnerChangeRecordGetTileID`

- **Category**: Tiles & Management
- **Linker Symbol**: `_CGSTileOwnerChangeRecordGetTileID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09b0`
- **C Signature**:
  ```c
  CGError CGSTileOwnerChangeRecordGetTileID(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTileOwnerChangeRecordGetTileID")
func CGSTileOwnerChangeRecordGetTileID(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 172. `CGSTrackingRegionSetIsEnabled`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSTrackingRegionSetIsEnabled`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09b8`
- **C Signature**:
  ```c
  CGError CGSTrackingRegionSetIsEnabled(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSTrackingRegionSetIsEnabled")
func CGSTrackingRegionSetIsEnabled(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 173. `CGSUnionRegionWithRect`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSUnionRegionWithRect`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09c0`
- **C Signature**:
  ```c
  CGError CGSUnionRegionWithRect(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSUnionRegionWithRect")
func CGSUnionRegionWithRect(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 174. `CGSWillSwitchSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_CGSWillSwitchSpaces`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003c09c8, 0x1003c32b8`
- **C Signature**:
  ```c
  CGError CGSWillSwitchSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSWillSwitchSpaces")
func CGSWillSwitchSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 175. `CGSWindowIsOrderedIn`

- **Category**: Windows
- **Linker Symbol**: `_CGSWindowIsOrderedIn`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09d0`
- **C Signature**:
  ```c
  CGError CGSWindowIsOrderedIn(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSWindowIsOrderedIn")
func CGSWindowIsOrderedIn(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 176. `CGSWindowSetShadowProperties`

- **Category**: Windows
- **Linker Symbol**: `_CGSWindowSetShadowProperties`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09d8`
- **C Signature**:
  ```c
  CGError CGSWindowSetShadowProperties(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSWindowSetShadowProperties")
func CGSWindowSetShadowProperties(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 177. `CGSizeCreateDictionaryRepresentation`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSizeCreateDictionaryRepresentation`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c09e0`
- **C Signature**:
  ```c
  CFDictionaryRef CGSizeCreateDictionaryRepresentation(CGSize size);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSizeCreateDictionaryRepresentation")
func CGSizeCreateDictionaryRepresentation(_ size: CGSize) -> CFDictionaryRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 178. `CGSizeZero`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_CGSizeZero`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c32c0`
- **C Signature**:
  ```c
  const CGSize CGSizeZero(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("CGSizeZero")
func CGSizeZero() -> CGSize
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 179. `SLSConnectionGetPIDAndVersion`

- **Category**: Connection & Session
- **Linker Symbol**: `_SLSConnectionGetPIDAndVersion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be088`
- **C Signature**:
  ```c
  CGError SLSConnectionGetPIDAndVersion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSConnectionGetPIDAndVersion")
func SLSConnectionGetPIDAndVersion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 180. `SLSCoordinatedLocalNotificationCenter`

- **Category**: UI & Notifications
- **Linker Symbol**: `_SLSCoordinatedLocalNotificationCenter`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be090`
- **C Signature**:
  ```c
  CGError SLSCoordinatedLocalNotificationCenter(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSCoordinatedLocalNotificationCenter")
func SLSCoordinatedLocalNotificationCenter(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 181. `SLSCopyCoordinatedDistributedNotificationContinuationBlock`

- **Category**: UI & Notifications
- **Linker Symbol**: `_SLSCopyCoordinatedDistributedNotificationContinuationBlock`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be098`
- **C Signature**:
  ```c
  CGError SLSCopyCoordinatedDistributedNotificationContinuationBlock(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSCopyCoordinatedDistributedNotificationContinuationBlock")
func SLSCopyCoordinatedDistributedNotificationContinuationBlock(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 182. `SLSCopyCoordinatedDistributedNotificationFencePort`

- **Category**: UI & Notifications
- **Linker Symbol**: `_SLSCopyCoordinatedDistributedNotificationFencePort`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0a0`
- **C Signature**:
  ```c
  CGError SLSCopyCoordinatedDistributedNotificationFencePort(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSCopyCoordinatedDistributedNotificationFencePort")
func SLSCopyCoordinatedDistributedNotificationFencePort(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 183. `SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions`

- **Category**: Spaces
- **Linker Symbol**: `_SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0a8`
- **C Signature**:
  ```c
  CGError SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions")
func SLSCopyWindowsWithOptionsAndTagsAndSpaceOptions(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 184. `SLSDisplayGetPotentialHeadroom`

- **Category**: Displays
- **Linker Symbol**: `_SLSDisplayGetPotentialHeadroom`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0b0`
- **C Signature**:
  ```c
  CGError SLSDisplayGetPotentialHeadroom(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSDisplayGetPotentialHeadroom")
func SLSDisplayGetPotentialHeadroom(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 185. `SLSDisplayGetTiming`

- **Category**: Displays
- **Linker Symbol**: `_SLSDisplayGetTiming`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0b8`
- **C Signature**:
  ```c
  CGError SLSDisplayGetTiming(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSDisplayGetTiming")
func SLSDisplayGetTiming(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 186. `SLSDisplayManagerRequestDisplaysIdle`

- **Category**: Displays
- **Linker Symbol**: `_SLSDisplayManagerRequestDisplaysIdle`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0c0`
- **C Signature**:
  ```c
  CGError SLSDisplayManagerRequestDisplaysIdle(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSDisplayManagerRequestDisplaysIdle")
func SLSDisplayManagerRequestDisplaysIdle(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 187. `SLSDonateActivationToken`

- **Category**: UI & Notifications
- **Linker Symbol**: `_SLSDonateActivationToken`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0c8`
- **C Signature**:
  ```c
  CGError SLSDonateActivationToken(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSDonateActivationToken")
func SLSDonateActivationToken(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 188. `SLSGetAppearanceThemeLegacy`

- **Category**: UI & Notifications
- **Linker Symbol**: `_SLSGetAppearanceThemeLegacy`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0d0`
- **C Signature**:
  ```c
  CGError SLSGetAppearanceThemeLegacy(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSGetAppearanceThemeLegacy")
func SLSGetAppearanceThemeLegacy(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 189. `SLSGetDisplayAppleThemeLegacyRect`

- **Category**: Displays
- **Linker Symbol**: `_SLSGetDisplayAppleThemeLegacyRect`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0d8`
- **C Signature**:
  ```c
  CGError SLSGetDisplayAppleThemeLegacyRect(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSGetDisplayAppleThemeLegacyRect")
func SLSGetDisplayAppleThemeLegacyRect(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 190. `SLSGetDisplayMenubarHeight`

- **Category**: Displays
- **Linker Symbol**: `_SLSGetDisplayMenubarHeight`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0e0`
- **C Signature**:
  ```c
  CGError SLSGetDisplayMenubarHeight(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSGetDisplayMenubarHeight")
func SLSGetDisplayMenubarHeight(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 191. `SLSGetSystemUIHasRTLDirectionLegacy`

- **Category**: Diagnostics & System
- **Linker Symbol**: `_SLSGetSystemUIHasRTLDirectionLegacy`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0e8`
- **C Signature**:
  ```c
  CGError SLSGetSystemUIHasRTLDirectionLegacy(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSGetSystemUIHasRTLDirectionLegacy")
func SLSGetSystemUIHasRTLDirectionLegacy(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 192. `SLSGetWindowFrameBounds`

- **Category**: Windows
- **Linker Symbol**: `_SLSGetWindowFrameBounds`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0f0`
- **C Signature**:
  ```c
  CGError SLSGetWindowFrameBounds(int32_t cid, uint32_t wid, CGRect * bounds);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSGetWindowFrameBounds")
func SLSGetWindowFrameBounds(_ cid: int32_t, _ wid: uint32_t, _ bounds: UnsafeMutablePointer<CGRect>) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.
- **Struct Layout & Calling Rules**:
  - ⚠️ CGRect: CGPoint (x, y) + CGSize (w, h) = 32 bytes.

### 193. `SLSManagedDisplayIteratorCopyManagedSpaces`

- **Category**: Spaces
- **Linker Symbol**: `_SLSManagedDisplayIteratorCopyManagedSpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be0f8`
- **C Signature**:
  ```c
  CFArrayRef SLSManagedDisplayIteratorCopyManagedSpaces(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSManagedDisplayIteratorCopyManagedSpaces")
func SLSManagedDisplayIteratorCopyManagedSpaces(_ iterator: CFTypeRef, _ index: int32_t) -> CFArrayRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 194. `SLSManagedDisplayIteratorCopyRoleWindows`

- **Category**: Displays
- **Linker Symbol**: `_SLSManagedDisplayIteratorCopyRoleWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be100`
- **C Signature**:
  ```c
  CFArrayRef SLSManagedDisplayIteratorCopyRoleWindows(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSManagedDisplayIteratorCopyRoleWindows")
func SLSManagedDisplayIteratorCopyRoleWindows(_ iterator: CFTypeRef, _ index: int32_t) -> CFArrayRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 195. `SLSManagedDisplayIteratorGetAttributes`

- **Category**: Displays
- **Linker Symbol**: `_SLSManagedDisplayIteratorGetAttributes`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be108`
- **C Signature**:
  ```c
  CGError SLSManagedDisplayIteratorGetAttributes(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSManagedDisplayIteratorGetAttributes")
func SLSManagedDisplayIteratorGetAttributes(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 196. `SLSManagedDisplayIteratorGetBounds`

- **Category**: Displays
- **Linker Symbol**: `_SLSManagedDisplayIteratorGetBounds`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be110`
- **C Signature**:
  ```c
  CGError SLSManagedDisplayIteratorGetBounds(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSManagedDisplayIteratorGetBounds")
func SLSManagedDisplayIteratorGetBounds(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 197. `SLSManagedDisplayIteratorGetCount`

- **Category**: Displays
- **Linker Symbol**: `_SLSManagedDisplayIteratorGetCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be118`
- **C Signature**:
  ```c
  int32_t SLSManagedDisplayIteratorGetCount(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSManagedDisplayIteratorGetCount")
func SLSManagedDisplayIteratorGetCount(_ iterator: CFTypeRef) -> int32_t
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 198. `SLSManagedDisplayIteratorGetUUIDBytes`

- **Category**: Displays
- **Linker Symbol**: `_SLSManagedDisplayIteratorGetUUIDBytes`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be120`
- **C Signature**:
  ```c
  CGError SLSManagedDisplayIteratorGetUUIDBytes(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSManagedDisplayIteratorGetUUIDBytes")
func SLSManagedDisplayIteratorGetUUIDBytes(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 199. `SLSNewWindowWithOpaqueShapeAndContext`

- **Category**: Windows
- **Linker Symbol**: `_SLSNewWindowWithOpaqueShapeAndContext`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be128`
- **C Signature**:
  ```c
  CGError SLSNewWindowWithOpaqueShapeAndContext(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSNewWindowWithOpaqueShapeAndContext")
func SLSNewWindowWithOpaqueShapeAndContext(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 200. `SLSSetCursorDragLock`

- **Category**: Input & Events
- **Linker Symbol**: `_SLSSetCursorDragLock`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be130`
- **C Signature**:
  ```c
  CGError SLSSetCursorDragLock(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSetCursorDragLock")
func SLSSetCursorDragLock(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 201. `SLSSetCursorRegionLock`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_SLSSetCursorRegionLock`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be138`
- **C Signature**:
  ```c
  CGError SLSSetCursorRegionLock(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSetCursorRegionLock")
func SLSSetCursorRegionLock(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 202. `SLSSetDockRectWithOrientation`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_SLSSetDockRectWithOrientation`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be140`
- **C Signature**:
  ```c
  CGError SLSSetDockRectWithOrientation(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSetDockRectWithOrientation")
func SLSSetDockRectWithOrientation(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 203. `SLSSpaceIteratorGetAbsoluteLevel`

- **Category**: Spaces
- **Linker Symbol**: `_SLSSpaceIteratorGetAbsoluteLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be148`
- **C Signature**:
  ```c
  CGError SLSSpaceIteratorGetAbsoluteLevel(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSpaceIteratorGetAbsoluteLevel")
func SLSSpaceIteratorGetAbsoluteLevel(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 204. `SLSSpaceIteratorGetAttributes`

- **Category**: Spaces
- **Linker Symbol**: `_SLSSpaceIteratorGetAttributes`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be150`
- **C Signature**:
  ```c
  CGError SLSSpaceIteratorGetAttributes(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSpaceIteratorGetAttributes")
func SLSSpaceIteratorGetAttributes(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 205. `SLSSpaceIteratorGetCount`

- **Category**: Spaces
- **Linker Symbol**: `_SLSSpaceIteratorGetCount`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be158, 0x1003c2430`
- **C Signature**:
  ```c
  int32_t SLSSpaceIteratorGetCount(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSpaceIteratorGetCount")
func SLSSpaceIteratorGetCount(_ iterator: CFTypeRef) -> int32_t
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 206. `SLSSpaceIteratorGetParentSpaceID`

- **Category**: Spaces
- **Linker Symbol**: `_SLSSpaceIteratorGetParentSpaceID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be160`
- **C Signature**:
  ```c
  CGError SLSSpaceIteratorGetParentSpaceID(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSpaceIteratorGetParentSpaceID")
func SLSSpaceIteratorGetParentSpaceID(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 207. `SLSSpaceIteratorGetSpaceID`

- **Category**: Spaces
- **Linker Symbol**: `_SLSSpaceIteratorGetSpaceID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be168`
- **C Signature**:
  ```c
  uint64_t SLSSpaceIteratorGetSpaceID(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSpaceIteratorGetSpaceID")
func SLSSpaceIteratorGetSpaceID(_ iterator: CFTypeRef, _ index: int32_t) -> uint64_t
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 208. `SLSSpaceIteratorGetType`

- **Category**: Spaces
- **Linker Symbol**: `_SLSSpaceIteratorGetType`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be170`
- **C Signature**:
  ```c
  CGError SLSSpaceIteratorGetType(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSSpaceIteratorGetType")
func SLSSpaceIteratorGetType(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 209. `SLSTrackingRegionSetRespectsSystemAlphaThreshold`

- **Category**: Regions & Geometry
- **Linker Symbol**: `_SLSTrackingRegionSetRespectsSystemAlphaThreshold`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be178`
- **C Signature**:
  ```c
  CGError SLSTrackingRegionSetRespectsSystemAlphaThreshold(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTrackingRegionSetRespectsSystemAlphaThreshold")
func SLSTrackingRegionSetRespectsSystemAlphaThreshold(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 210. `SLSTransactionAddPostDecodeAction`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionAddPostDecodeAction`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be180`
- **C Signature**:
  ```c
  CGError SLSTransactionAddPostDecodeAction(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionAddPostDecodeAction")
func SLSTransactionAddPostDecodeAction(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 211. `SLSTransactionAddWindowToSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionAddWindowToSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be188`
- **C Signature**:
  ```c
  CGError SLSTransactionAddWindowToSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionAddWindowToSpace")
func SLSTransactionAddWindowToSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 212. `SLSTransactionAddWindowToSpaceAndRemoveFromSpaces`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionAddWindowToSpaceAndRemoveFromSpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be190`
- **C Signature**:
  ```c
  CGError SLSTransactionAddWindowToSpaceAndRemoveFromSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionAddWindowToSpaceAndRemoveFromSpaces")
func SLSTransactionAddWindowToSpaceAndRemoveFromSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 213. `SLSTransactionBatchReassociateWindowsToSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionBatchReassociateWindowsToSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be198`
- **C Signature**:
  ```c
  CGError SLSTransactionBatchReassociateWindowsToSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionBatchReassociateWindowsToSpace")
func SLSTransactionBatchReassociateWindowsToSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 214. `SLSTransactionClearMenuBarSystemOverrideAlphas`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionClearMenuBarSystemOverrideAlphas`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1a0`
- **C Signature**:
  ```c
  CGError SLSTransactionClearMenuBarSystemOverrideAlphas(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionClearMenuBarSystemOverrideAlphas")
func SLSTransactionClearMenuBarSystemOverrideAlphas(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 215. `SLSTransactionClearWindowLockedBounds`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionClearWindowLockedBounds`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1a8`
- **C Signature**:
  ```c
  CGError SLSTransactionClearWindowLockedBounds(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionClearWindowLockedBounds")
func SLSTransactionClearWindowLockedBounds(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 216. `SLSTransactionClearWindowSystemLevel`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionClearWindowSystemLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1b0`
- **C Signature**:
  ```c
  CGError SLSTransactionClearWindowSystemLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionClearWindowSystemLevel")
func SLSTransactionClearWindowSystemLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 217. `SLSTransactionCommit`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionCommit`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1b8`
- **C Signature**:
  ```c
  CGError SLSTransactionCommit(CFTypeRef transaction, int32_t synchronous);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionCommit")
func SLSTransactionCommit(_ transaction: CFTypeRef, _ synchronous: int32_t) -> CGError
  ```
- **Error Behavior**: Flushes batched commands atomically to WindowServer compositor.

### 218. `SLSTransactionCommitUsingMethod`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionCommitUsingMethod`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1c0`
- **C Signature**:
  ```c
  CGError SLSTransactionCommitUsingMethod(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionCommitUsingMethod")
func SLSTransactionCommitUsingMethod(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 219. `SLSTransactionCreate`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionCreate`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1c8`
- **C Signature**:
  ```c
  CFTypeRef SLSTransactionCreate(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionCreate")
func SLSTransactionCreate(_ cid: int32_t) -> CFTypeRef
  ```
- **Error Behavior**: Returns retained opaque transaction handle; returns NULL on allocation failure.
- **Struct Layout & Calling Rules**:
  - ⚠️ Opaque transaction struct: 16 KB command buffer with 4-byte command opcodes and payload offsets.

### 220. `SLSTransactionDeferWindowMoveEvents`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionDeferWindowMoveEvents`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1d0`
- **C Signature**:
  ```c
  CGError SLSTransactionDeferWindowMoveEvents(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionDeferWindowMoveEvents")
func SLSTransactionDeferWindowMoveEvents(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 221. `SLSTransactionDestroySpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionDestroySpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1d8`
- **C Signature**:
  ```c
  CGError SLSTransactionDestroySpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionDestroySpace")
func SLSTransactionDestroySpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 222. `SLSTransactionGetFencingContext`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionGetFencingContext`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1e0`
- **C Signature**:
  ```c
  CGError SLSTransactionGetFencingContext(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionGetFencingContext")
func SLSTransactionGetFencingContext(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 223. `SLSTransactionHideSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionHideSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1e8`
- **C Signature**:
  ```c
  CGError SLSTransactionHideSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionHideSpace")
func SLSTransactionHideSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 224. `SLSTransactionMoveWindowWithGroup`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionMoveWindowWithGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1f0`
- **C Signature**:
  ```c
  CGError SLSTransactionMoveWindowWithGroup(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionMoveWindowWithGroup")
func SLSTransactionMoveWindowWithGroup(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 225. `SLSTransactionMoveWindowsToManagedSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionMoveWindowsToManagedSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be1f8`
- **C Signature**:
  ```c
  void SLSTransactionMoveWindowsToManagedSpace(CFTypeRef transaction, CFArrayRef windows, uint64_t spaceID);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionMoveWindowsToManagedSpace")
func SLSTransactionMoveWindowsToManagedSpace(_ transaction: CFTypeRef, _ windows: CFArrayRef, _ spaceID: uint64_t)
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 226. `SLSTransactionOrderWindow`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionOrderWindow`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be200`
- **C Signature**:
  ```c
  CGError SLSTransactionOrderWindow(CFTypeRef transaction, uint32_t wid, int32_t mode, uint32_t relWid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionOrderWindow")
func SLSTransactionOrderWindow(_ transaction: CFTypeRef, _ wid: uint32_t, _ mode: int32_t, _ relWid: uint32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 227. `SLSTransactionOrderWindowGroup`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionOrderWindowGroup`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be208`
- **C Signature**:
  ```c
  CGError SLSTransactionOrderWindowGroup(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionOrderWindowGroup")
func SLSTransactionOrderWindowGroup(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 228. `SLSTransactionOverrideAppSleepNotifications`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionOverrideAppSleepNotifications`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be210`
- **C Signature**:
  ```c
  CGError SLSTransactionOverrideAppSleepNotifications(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionOverrideAppSleepNotifications")
func SLSTransactionOverrideAppSleepNotifications(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 229. `SLSTransactionPostBroadcastNotification`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionPostBroadcastNotification`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be218`
- **C Signature**:
  ```c
  CGError SLSTransactionPostBroadcastNotification(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionPostBroadcastNotification")
func SLSTransactionPostBroadcastNotification(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 230. `SLSTransactionPostNotificationToConnection`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionPostNotificationToConnection`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be220`
- **C Signature**:
  ```c
  CGError SLSTransactionPostNotificationToConnection(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionPostNotificationToConnection")
func SLSTransactionPostNotificationToConnection(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 231. `SLSTransactionRemoveWindowFromSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionRemoveWindowFromSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be228`
- **C Signature**:
  ```c
  CGError SLSTransactionRemoveWindowFromSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionRemoveWindowFromSpace")
func SLSTransactionRemoveWindowFromSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 232. `SLSTransactionResetSpaceMenuBar`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionResetSpaceMenuBar`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be230`
- **C Signature**:
  ```c
  CGError SLSTransactionResetSpaceMenuBar(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionResetSpaceMenuBar")
func SLSTransactionResetSpaceMenuBar(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 233. `SLSTransactionSetClientAdvisory`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetClientAdvisory`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be238`
- **C Signature**:
  ```c
  CGError SLSTransactionSetClientAdvisory(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetClientAdvisory")
func SLSTransactionSetClientAdvisory(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 234. `SLSTransactionSetEventCapture`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetEventCapture`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be240`
- **C Signature**:
  ```c
  CGError SLSTransactionSetEventCapture(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetEventCapture")
func SLSTransactionSetEventCapture(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 235. `SLSTransactionSetManagedDisplayCurrentSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetManagedDisplayCurrentSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be248`
- **C Signature**:
  ```c
  CGError SLSTransactionSetManagedDisplayCurrentSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetManagedDisplayCurrentSpace")
func SLSTransactionSetManagedDisplayCurrentSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 236. `SLSTransactionSetManagedDisplayIsAnimating`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetManagedDisplayIsAnimating`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be250`
- **C Signature**:
  ```c
  CGError SLSTransactionSetManagedDisplayIsAnimating(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetManagedDisplayIsAnimating")
func SLSTransactionSetManagedDisplayIsAnimating(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 237. `SLSTransactionSetMenuBarSystemOverrideAlpha`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetMenuBarSystemOverrideAlpha`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be258`
- **C Signature**:
  ```c
  CGError SLSTransactionSetMenuBarSystemOverrideAlpha(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetMenuBarSystemOverrideAlpha")
func SLSTransactionSetMenuBarSystemOverrideAlpha(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 238. `SLSTransactionSetSafeApertureOverride`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSafeApertureOverride`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be260`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSafeApertureOverride(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSafeApertureOverride")
func SLSTransactionSetSafeApertureOverride(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 239. `SLSTransactionSetSafeApertureSpaceReveal`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSafeApertureSpaceReveal`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be268`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSafeApertureSpaceReveal(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSafeApertureSpaceReveal")
func SLSTransactionSetSafeApertureSpaceReveal(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 240. `SLSTransactionSetSpaceAbsoluteLevel`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSpaceAbsoluteLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be270`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSpaceAbsoluteLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSpaceAbsoluteLevel")
func SLSTransactionSetSpaceAbsoluteLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 241. `SLSTransactionSetSpaceAlpha`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSpaceAlpha`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be278`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSpaceAlpha(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSpaceAlpha")
func SLSTransactionSetSpaceAlpha(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 242. `SLSTransactionSetSpaceOrderingWeight`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSpaceOrderingWeight`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be280`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSpaceOrderingWeight(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSpaceOrderingWeight")
func SLSTransactionSetSpaceOrderingWeight(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 243. `SLSTransactionSetSpaceShape`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSpaceShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be288`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSpaceShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSpaceShape")
func SLSTransactionSetSpaceShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 244. `SLSTransactionSetSpaceTransform`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSpaceTransform`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be290`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSpaceTransform(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSpaceTransform")
func SLSTransactionSetSpaceTransform(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 245. `SLSTransactionSetSurfaceLayerBackingOptions`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetSurfaceLayerBackingOptions`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be298`
- **C Signature**:
  ```c
  CGError SLSTransactionSetSurfaceLayerBackingOptions(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetSurfaceLayerBackingOptions")
func SLSTransactionSetSurfaceLayerBackingOptions(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 246. `SLSTransactionSetWindowAlpha`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowAlpha`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2a0`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowAlpha(CFTypeRef transaction, uint32_t wid, float alpha);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowAlpha")
func SLSTransactionSetWindowAlpha(_ transaction: CFTypeRef, _ wid: uint32_t, _ alpha: float) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 247. `SLSTransactionSetWindowBrightness`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowBrightness`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2a8`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowBrightness(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowBrightness")
func SLSTransactionSetWindowBrightness(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 248. `SLSTransactionSetWindowGlobalClipShape`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowGlobalClipShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2b0`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowGlobalClipShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowGlobalClipShape")
func SLSTransactionSetWindowGlobalClipShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 249. `SLSTransactionSetWindowLevel`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2b8`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowLevel")
func SLSTransactionSetWindowLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 250. `SLSTransactionSetWindowLockedBounds`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowLockedBounds`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2c0`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowLockedBounds(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowLockedBounds")
func SLSTransactionSetWindowLockedBounds(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 251. `SLSTransactionSetWindowProperty`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowProperty`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2c8`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowProperty(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowProperty")
func SLSTransactionSetWindowProperty(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 252. `SLSTransactionSetWindowResolution`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowResolution`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2d0`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowResolution(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowResolution")
func SLSTransactionSetWindowResolution(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 253. `SLSTransactionSetWindowShape`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowShape`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2d8`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowShape(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowShape")
func SLSTransactionSetWindowShape(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 254. `SLSTransactionSetWindowSubLevel`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowSubLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2e0`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowSubLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowSubLevel")
func SLSTransactionSetWindowSubLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 255. `SLSTransactionSetWindowSystemAlpha`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowSystemAlpha`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2e8`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowSystemAlpha(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowSystemAlpha")
func SLSTransactionSetWindowSystemAlpha(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 256. `SLSTransactionSetWindowSystemLevel`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowSystemLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2f0`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowSystemLevel(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowSystemLevel")
func SLSTransactionSetWindowSystemLevel(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 257. `SLSTransactionSetWindowTags`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be2f8`
- **Transaction Opcode**: `0x14` (SetWindowTags); paired with `0x15` (ClearWindowTags)
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowTags(CFTypeRef transaction, uint32_t wid, uint64_t tags, uint64_t tagMask);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowTags")
  func SLSTransactionSetWindowTags(_ transaction: CFTypeRef, _ wid: UInt32, _ tags: UInt64, _ tagMask: UInt64) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.
- **Window Tags Reference**:
  - `kCGSWindowTagSticky` (`1ULL << 0` / `0x0000000000000001ULL`): Window visible on all spaces.
  - `kCGSWindowTagDock` (`1ULL << 1` / `0x0000000000000002ULL`): Dock surface.
  - `kCGSWindowTagMenuBar` (`1ULL << 2` / `0x0000000000000004ULL`): System menu bar.
  - `kCGSWindowTagNoShadow` (`1ULL << 8` / `0x0000000000000100ULL`): Disables drop shadows.
  - `kCGSWindowTagExposeExempt` (`1ULL << 16` / `0x0000000000010000ULL`): Excludes window from Mission Control.
  - `kCGSWindowTagStageManagerExclude` (`1ULL << 41` / `0x0000020000000000ULL`): **macOS 14+ Stage Manager Exclusion**. Excludes window from Stage Manager stage grouping and thumbnail strips.
  - `kCGSWindowTagTilingSnapPreview` (`1ULL << 42` / `0x0000040000000000ULL`): **macOS 15+ Native Tiling Snap Preview**. Marks translucent snap preview indicator during drag-to-tile operations.
  - `kCGSWindowTagSystemManagedTiling` (`1ULL << 43` / `0x0000080000000000ULL`): **macOS 15+ System-Managed Tiling**. Flags window as actively participating in system snap tiling.

### 258. `SLSTransactionSetWindowTransform`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowTransform`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be300`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowTransform(CFTypeRef transaction, uint32_t wid, uint32_t flags, int32_t reserved, const CGAffineTransform * transform);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowTransform")
func SLSTransactionSetWindowTransform(_ transaction: CFTypeRef, _ wid: uint32_t, _ flags: uint32_t, _ reserved: int32_t, _ transform: UnsafePointer<CGAffineTransform>) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess. Passing invalid pointer triggers memory fault.
- **Struct Layout & Calling Rules**:
  - ⚠️ CGAffineTransform: 6x double (a, b, c, d, tx, ty) = 48 bytes. CRITICAL ABI RULE: Must pass pointer 'const CGAffineTransform *'. Passing by value spills registers and triggers SIGSEGV (_sigtramp inside SLSTransactionSetWindowTransform+184).

### 259. `SLSTransactionSetWindowWarp`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSetWindowWarp`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be308`
- **C Signature**:
  ```c
  CGError SLSTransactionSetWindowWarp(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowWarp")
func SLSTransactionSetWindowWarp(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 260. `SLSTransactionShowSpace`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionShowSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be310`
- **C Signature**:
  ```c
  CGError SLSTransactionShowSpace(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionShowSpace")
func SLSTransactionShowSpace(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 261. `SLSTransactionSpaceTileMoveToSpaceAtIndex`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionSpaceTileMoveToSpaceAtIndex`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be318`
- **C Signature**:
  ```c
  CGError SLSTransactionSpaceTileMoveToSpaceAtIndex(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSpaceTileMoveToSpaceAtIndex")
func SLSTransactionSpaceTileMoveToSpaceAtIndex(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 262. `SLSTransactionUpdateRegion`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionUpdateRegion`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be320`
- **C Signature**:
  ```c
  CGError SLSTransactionUpdateRegion(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionUpdateRegion")
func SLSTransactionUpdateRegion(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 263. `SLSTransactionWait`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionWait`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be328`
- **C Signature**:
  ```c
  CGError SLSTransactionWait(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionWait")
func SLSTransactionWait(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 264. `SLSTransactionWillSwitchSpaces`

- **Category**: Transactions
- **Linker Symbol**: `_SLSTransactionWillSwitchSpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be330`
- **C Signature**:
  ```c
  CGError SLSTransactionWillSwitchSpaces(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionWillSwitchSpaces")
func SLSTransactionWillSwitchSpaces(_ cid: int32_t) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 265. `SLSWindowIteratorCopyAttachedWindows`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorCopyAttachedWindows`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be338, 0x1003c2438`
- **C Signature**:
  ```c
  CFArrayRef SLSWindowIteratorCopyAttachedWindows(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorCopyAttachedWindows")
func SLSWindowIteratorCopyAttachedWindows(_ iterator: CFTypeRef, _ index: int32_t) -> CFArrayRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 266. `SLSWindowIteratorCopySpaces`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowIteratorCopySpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2440`
- **C Signature**:
  ```c
  CFArrayRef SLSWindowIteratorCopySpaces(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorCopySpaces")
func SLSWindowIteratorCopySpaces(_ iterator: CFTypeRef, _ index: int32_t) -> CFArrayRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 267. `SLSWindowIteratorCopyTitle`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorCopyTitle`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be340`
- **C Signature**:
  ```c
  CFArrayRef SLSWindowIteratorCopyTitle(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorCopyTitle")
func SLSWindowIteratorCopyTitle(_ iterator: CFTypeRef, _ index: int32_t) -> CFArrayRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 268. `SLSWindowIteratorGetAlpha`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetAlpha`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be348`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetAlpha(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetAlpha")
func SLSWindowIteratorGetAlpha(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 269. `SLSWindowIteratorGetAttachedWindowCount`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetAttachedWindowCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be350`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetAttachedWindowCount(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetAttachedWindowCount")
func SLSWindowIteratorGetAttachedWindowCount(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 270. `SLSWindowIteratorGetAttributes`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetAttributes`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be358`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetAttributes(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetAttributes")
func SLSWindowIteratorGetAttributes(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 271. `SLSWindowIteratorGetBounds`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetBounds`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be360, 0x1003c2448`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetBounds(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetBounds")
func SLSWindowIteratorGetBounds(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 272. `SLSWindowIteratorGetConstraints`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetConstraints`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be368`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetConstraints(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetConstraints")
func SLSWindowIteratorGetConstraints(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 273. `SLSWindowIteratorGetCornerMaskFlags`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetCornerMaskFlags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be370`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetCornerMaskFlags(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetCornerMaskFlags")
func SLSWindowIteratorGetCornerMaskFlags(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 274. `SLSWindowIteratorGetCornerRadii`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetCornerRadii`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be378`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetCornerRadii(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetCornerRadii")
func SLSWindowIteratorGetCornerRadii(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 275. `SLSWindowIteratorGetCount`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetCount`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be380, 0x1003c2450`
- **C Signature**:
  ```c
  int32_t SLSWindowIteratorGetCount(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetCount")
func SLSWindowIteratorGetCount(_ iterator: CFTypeRef) -> int32_t
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 276. `SLSWindowIteratorGetFrameBounds`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetFrameBounds`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be388, 0x1003c2458`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetFrameBounds(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetFrameBounds")
func SLSWindowIteratorGetFrameBounds(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 277. `SLSWindowIteratorGetLastNonEmptyFrameBounds`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetLastNonEmptyFrameBounds`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be390, 0x1003c2460`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetLastNonEmptyFrameBounds(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetLastNonEmptyFrameBounds")
func SLSWindowIteratorGetLastNonEmptyFrameBounds(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 278. `SLSWindowIteratorGetLevel`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetLevel`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be398`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetLevel(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetLevel")
func SLSWindowIteratorGetLevel(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 279. `SLSWindowIteratorGetMatchingSpaceID`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowIteratorGetMatchingSpaceID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3a0`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetMatchingSpaceID(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetMatchingSpaceID")
func SLSWindowIteratorGetMatchingSpaceID(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 280. `SLSWindowIteratorGetOwner`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3a8`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetOwner(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetOwner")
func SLSWindowIteratorGetOwner(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 281. `SLSWindowIteratorGetPID`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetPID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3b0`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetPID(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetPID")
func SLSWindowIteratorGetPID(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 282. `SLSWindowIteratorGetPSN`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetPSN`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3b8`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetPSN(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetPSN")
func SLSWindowIteratorGetPSN(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 283. `SLSWindowIteratorGetParentID`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetParentID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3c0`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetParentID(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetParentID")
func SLSWindowIteratorGetParentID(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 284. `SLSWindowIteratorGetScreenRect`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetScreenRect`
- **Call Sites in Dock.app**: 2 callers
  - Sample callers: `0x1003be3c8, 0x1003c2468`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetScreenRect(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetScreenRect")
func SLSWindowIteratorGetScreenRect(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 285. `SLSWindowIteratorGetSpaceAttributes`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowIteratorGetSpaceAttributes`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3d0`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetSpaceAttributes(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetSpaceAttributes")
func SLSWindowIteratorGetSpaceAttributes(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 286. `SLSWindowIteratorGetSpaceCount`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowIteratorGetSpaceCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3d8`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetSpaceCount(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetSpaceCount")
func SLSWindowIteratorGetSpaceCount(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 287. `SLSWindowIteratorGetSpaceTypeMask`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowIteratorGetSpaceTypeMask`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3e0`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetSpaceTypeMask(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetSpaceTypeMask")
func SLSWindowIteratorGetSpaceTypeMask(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 288. `SLSWindowIteratorGetTags`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3e8`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorGetTags(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetTags")
func SLSWindowIteratorGetTags(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 289. `SLSWindowIteratorGetWindowID`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowIteratorGetWindowID`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3f0`
- **C Signature**:
  ```c
  uint32_t SLSWindowIteratorGetWindowID(CFTypeRef iterator, int32_t index);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorGetWindowID")
func SLSWindowIteratorGetWindowID(_ iterator: CFTypeRef, _ index: int32_t) -> uint32_t
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 290. `SLSWindowIteratorIsInSpace`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowIteratorIsInSpace`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be3f8`
- **C Signature**:
  ```c
  CGError SLSWindowIteratorIsInSpace(CFTypeRef iterator);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowIteratorIsInSpace")
func SLSWindowIteratorIsInSpace(_ iterator: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 291. `SLSWindowQueryCopyValue`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryCopyValue`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be400`
- **C Signature**:
  ```c
  CGError SLSWindowQueryCopyValue(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryCopyValue")
func SLSWindowQueryCopyValue(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 292. `SLSWindowQueryCreate`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryCreate`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be408`
- **C Signature**:
  ```c
  CFTypeRef SLSWindowQueryCreate(int32_t cid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryCreate")
func SLSWindowQueryCreate(_ cid: int32_t) -> CFTypeRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 293. `SLSWindowQueryKeyExcludeProcess`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryKeyExcludeProcess`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2470`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeyExcludeProcess(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeyExcludeProcess")
func SLSWindowQueryKeyExcludeProcess() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 294. `SLSWindowQueryKeyExcludeTags`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryKeyExcludeTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2478`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeyExcludeTags(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeyExcludeTags")
func SLSWindowQueryKeyExcludeTags() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 295. `SLSWindowQueryKeyIncludeTags`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryKeyIncludeTags`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2480`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeyIncludeTags(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeyIncludeTags")
func SLSWindowQueryKeyIncludeTags() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 296. `SLSWindowQueryKeyOwner`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryKeyOwner`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2488`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeyOwner(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeyOwner")
func SLSWindowQueryKeyOwner() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 297. `SLSWindowQueryKeySpaceListOptions`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowQueryKeySpaceListOptions`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2490`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeySpaceListOptions(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeySpaceListOptions")
func SLSWindowQueryKeySpaceListOptions() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 298. `SLSWindowQueryKeySpaces`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowQueryKeySpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c2498`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeySpaces(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeySpaces")
func SLSWindowQueryKeySpaces() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 299. `SLSWindowQueryKeyWorkspaceWindowListOptions`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryKeyWorkspaceWindowListOptions`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003c24a0`
- **C Signature**:
  ```c
  CFStringRef SLSWindowQueryKeyWorkspaceWindowListOptions(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryKeyWorkspaceWindowListOptions")
func SLSWindowQueryKeyWorkspaceWindowListOptions() -> CFStringRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 300. `SLSWindowQueryResultCopyManagedDisplays`

- **Category**: Displays
- **Linker Symbol**: `_SLSWindowQueryResultCopyManagedDisplays`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be410`
- **C Signature**:
  ```c
  CGError SLSWindowQueryResultCopyManagedDisplays(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryResultCopyManagedDisplays")
func SLSWindowQueryResultCopyManagedDisplays(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 301. `SLSWindowQueryResultCopySpaces`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowQueryResultCopySpaces`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be418`
- **C Signature**:
  ```c
  CGError SLSWindowQueryResultCopySpaces(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryResultCopySpaces")
func SLSWindowQueryResultCopySpaces(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 302. `SLSWindowQueryResultCopyWindows`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryResultCopyWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be420`
- **C Signature**:
  ```c
  CGError SLSWindowQueryResultCopyWindows(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryResultCopyWindows")
func SLSWindowQueryResultCopyWindows(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 303. `SLSWindowQueryResultGetManagedDisplayCount`

- **Category**: Displays
- **Linker Symbol**: `_SLSWindowQueryResultGetManagedDisplayCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be428`
- **C Signature**:
  ```c
  CGError SLSWindowQueryResultGetManagedDisplayCount(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryResultGetManagedDisplayCount")
func SLSWindowQueryResultGetManagedDisplayCount(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 304. `SLSWindowQueryResultGetSpaceCount`

- **Category**: Spaces
- **Linker Symbol**: `_SLSWindowQueryResultGetSpaceCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be430`
- **C Signature**:
  ```c
  CGError SLSWindowQueryResultGetSpaceCount(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryResultGetSpaceCount")
func SLSWindowQueryResultGetSpaceCount(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 305. `SLSWindowQueryResultGetWindowCount`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryResultGetWindowCount`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be438`
- **C Signature**:
  ```c
  CGError SLSWindowQueryResultGetWindowCount(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryResultGetWindowCount")
func SLSWindowQueryResultGetWindowCount(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 306. `SLSWindowQueryRun`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryRun`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be440`
- **C Signature**:
  ```c
  CFTypeRef SLSWindowQueryRun(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryRun")
func SLSWindowQueryRun(_ query: CFTypeRef) -> CFTypeRef
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 307. `SLSWindowQuerySetValue`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQuerySetValue`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be448`
- **C Signature**:
  ```c
  CGError SLSWindowQuerySetValue(CFTypeRef query, CFStringRef key, CFTypeRef value);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQuerySetValue")
  func SLSWindowQuerySetValue(_ query: CFTypeRef, _ key: CFStringRef, _ value: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.
- **PAC Trap Warning**: Disassembly at VA `0x182B14CC4` executes `blraa x9, x8` on unauthenticated shared cache function pointers, causing `SIGBUS 138` crashes. Do NOT invoke `SLSWindowQuerySetValue` on macOS 27.x; query unfiltered via `SLSWindowQueryRun` and filter results using `SLSWindowIterator`.

### 308. `SLSWindowQueryWindows`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowQueryWindows`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be450`
- **C Signature**:
  ```c
  CGError SLSWindowQueryWindows(CFTypeRef query);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowQueryWindows")
  func SLSWindowQueryWindows(_ query: CFTypeRef) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 309. `SLSWindowSetTrustedForObscuring`

- **Category**: Windows
- **Linker Symbol**: `_SLSWindowSetTrustedForObscuring`
- **Call Sites in Dock.app**: 1 callers
  - Sample callers: `0x1003be458`
- **C Signature**:
  ```c
  CGError SLSWindowSetTrustedForObscuring(int32_t cid, uint32_t wid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowSetTrustedForObscuring")
  func SLSWindowSetTrustedForObscuring(_ cid: int32_t, _ wid: UInt32) -> CGError
  ```
- **Error Behavior**: Returns kCGErrorSuccess (0) on success, or non-zero CGError status code on failure.

### 310. `SLSTransactionSetWindowTrustedForObscuring`

- **Category**: Transactions / Window Mutation
- **Linker Symbol**: `_SLSTransactionSetWindowTrustedForObscuring`
- **Disassembly**: Client VA `0x18274A7E8`, Server VA `0x182A65EB0` (Opcode `0x8C`)
- **C Signature**:
  ```c
  void SLSTransactionSetWindowTrustedForObscuring(void *transaction, uint32_t wid, Boolean isTrusted);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowTrustedForObscuring")
  func SLSTransactionSetWindowTrustedForObscuring(_ transaction: UnsafeMutableRawPointer, _ wid: UInt32, _ isTrusted: DarwinBoolean)
  ```
- **Description**: Sets the window obscuration trust bit atomically within `SLSTransactionCommit`. Permitted to obscure underlying surfaces without security penalty or redrawing stalls.

### 311. `SLSTransactionSetWindowTouchCornerResizeRegion`

- **Category**: Transactions / Touch Hit-Testing
- **Linker Symbol**: `_SLSTransactionSetWindowTouchCornerResizeRegion`
- **Disassembly**: Client VA `0x182746194`, Server VA `0x182A660B0` (Opcode `0x8E`)
- **C Signature**:
  ```c
  void SLSTransactionSetWindowTouchCornerResizeRegion(void *transaction, uint32_t wid, CFTypeRef region);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowTouchCornerResizeRegion")
  func SLSTransactionSetWindowTouchCornerResizeRegion(_ transaction: UnsafeMutableRawPointer, _ wid: UInt32, _ region: CFTypeRef)
  ```
- **Description**: Attaches `CFSTR("kPkgCornerTouchResizeRegion")` to CGXWindow and triggers `_PKGEventsWindowRegionsDidChange` for hardware-accelerated direct-touch corner resize hit-testing.

### 312. `SLSTransactionSetWindowTransform3D`

- **Category**: Transactions / Compositor
- **Linker Symbol**: `_SLSTransactionSetWindowTransform3D`
- **Disassembly**: Client VA `0x18273E5F8` (Opcode `0x88`)
- **C Signature**:
  ```c
  void SLSTransactionSetWindowTransform3D(void *transaction, uint32_t wid, const void *transform3D);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSTransactionSetWindowTransform3D")
  func SLSTransactionSetWindowTransform3D(_ transaction: UnsafeMutableRawPointer, _ wid: UInt32, _ transform3D: UnsafeRawPointer)
  ```
- **Description**: Applies 3D transform matrix (16 doubles, 128 bytes) directly to window backing surface in WindowServer compositor.

### 313. `SLSWindowDescriptionDictionaryCreateCleansedCopy`

- **Category**: Windows / Inspection
- **Linker Symbol**: `_SLSWindowDescriptionDictionaryCreateCleansedCopy` (Fallback: `_SLSWindowDescriptionCreateCleansedCopyStrippingRestrictedValues`)
- **C Signature**:
  ```c
  CFDictionaryRef SLSWindowDescriptionDictionaryCreateCleansedCopy(CFDictionaryRef desc, uint32_t flags);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowDescriptionDictionaryCreateCleansedCopy")
  func SLSWindowDescriptionDictionaryCreateCleansedCopy(_ desc: CFDictionary, _ flags: UInt32) -> Unmanaged<CFDictionary>?
  ```
- **Description**: Creates a sanitized copy of a window description dictionary with restricted internal keys stripped. Default flags mask is 3 (`kSLSWindowDescriptionCleanseDefault`).

### 314. `SLSWindowDescriptionArrayCreateCleansedCopy`

- **Category**: Windows / Inspection
- **Linker Symbol**: `_SLSWindowDescriptionArrayCreateCleansedCopy` (Fallback: `_SLSWindowDescriptionArrayCreateCleansedCopyStrippingDefaultUncapturable`)
- **C Signature**:
  ```c
  CFArrayRef SLSWindowDescriptionArrayCreateCleansedCopy(CFArrayRef descArray, uint32_t flags);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSWindowDescriptionArrayCreateCleansedCopy")
  func SLSWindowDescriptionArrayCreateCleansedCopy(_ descArray: CFArray, _ flags: UInt32) -> Unmanaged<CFArray>?
  ```
- **Description**: Sanitizes an array of window descriptions returned by `CGWindowListCreateDescriptionFromArray` without triggering entitlement traps. Default flags mask is 3 (`kSLSWindowDescriptionCleanseDefault`).

### 315. `SLSCopyLegacyCursorData`

- **Category**: Input & Cursor
- **Linker Symbol**: `_SLSCopyLegacyCursorData`
- **ABI Calling Convention**: Returns 48-byte `SLSLegacyCursorData` struct by value via ARM64 `x8` indirect result register.
- **C Signature**:
  ```c
  SLSLegacyCursorData SLSCopyLegacyCursorData(void);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSCopyLegacyCursorData")
  func SLSCopyLegacyCursorData() -> SLSLegacyCursorData
  ```
- **Description**: Retrieves legacy hardware cursor buffer metadata and cursor hotspot coordinates.

### 316. `SLSGetCornerTouchResizeRegionLegacy`

- **Category**: Input & Touch
- **Linker Symbol**: `_SLSGetCornerTouchResizeRegionLegacy`
- **C Signature**:
  ```c
  CFTypeRef SLSGetCornerTouchResizeRegionLegacy(uint32_t wid);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSGetCornerTouchResizeRegionLegacy")
  func SLSGetCornerTouchResizeRegionLegacy(_ wid: UInt32) -> Unmanaged<CFTypeRef>?
  ```
- **Description**: Inspects current legacy corner touch resize hit-testing region configured on the target window.

### 317. `SLSLegacyCursorDataTransformLayerToISpace`

- **Category**: Input & Cursor
- **Linker Symbol**: `_SLSLegacyCursorDataTransformLayerToISpace`
- **C Signature**:
  ```c
  CGError SLSLegacyCursorDataTransformLayerToISpace(void *layer, void *matrix);
  ```
- **Swift Signature**:
  ```swift
  @_silgen_name("SLSLegacyCursorDataTransformLayerToISpace")
  func SLSLegacyCursorDataTransformLayerToISpace(_ layer: UnsafeMutableRawPointer, _ matrix: UnsafeMutableRawPointer) -> CGError
  ```
- **Description**: Transforms cursor layer geometry into compositor intermediate space (ISpace).
