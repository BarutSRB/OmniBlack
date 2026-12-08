# Mach MIG Dispatch Map: macOS WindowServer, SkyLight, and Dock Subsystems

**Architecture**: Apple Silicon `arm64e` (Darwin Kernel 27.2.0, macOS 27.2 / Sequoia+)  
**Target Libraries**:
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` (Dyld Shared Cache base `0x19587d000`)
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`
- `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`

---

## 1. Executive Architecture Overview

In modern macOS versions (macOS 11 through macOS 27.2), the display server architecture is partitioned between a minimal setuid bootstrap launcher (`WindowServer`) and the CoreGraphics display compositor engine residing inside `SkyLight.framework`.

When launchd spawns `WindowServer` as specified in `/System/Library/LaunchDaemons/com.apple.WindowServer.plist`, `WindowServer` performs early initialization, initializes sandbox profiles, switches user credentials to UID 88 and GID 88 (`_windowserver`), and invokes `_SLXServer` in `SkyLight.framework`.

All core display server operations—client connection negotiation, Mach port allocation, display transactions (`SLSTransaction`), surface composition, layer hierarchy management, spaces management, and event routing—are hosted inside `SkyLight.framework` and exposed over Mach Interface Generator (MIG) IPC endpoints.

### Summary of Discovered MIG Subsystems (860 Total Routines)

Across `SkyLight.framework` and `Dock.app`, seven distinct MIG subsystems govern all display and desktop interactions:

| Subsystem Name | MIG Base ID | Routine Range | Count | Max Reply Size | Primary Responsibility |
|---|---|---|---|---|---|
| **`_CGXCGXRendezvous_subsystem`** | `29000` | 29000–29041 | 42 | 68 bytes | Server versioning, session creation, console switching, and telemetry |
| **`_CGXCGXServices_subsystem`** | `30000` | 30000–30647 | 648 | 73,824 bytes | Universal owner, window lifecycle, transforms, spaces, and transaction commits |
| **`_CGXCGXWindowServer_subsystem`** | `32000` | 32000–32073 | 74 | 4,148 bytes | Connection handshake (`_XNewConnectionPort`), event taps, hotkeys, cursor, queries |
| **`_WSXServicesRelocated_subsystem`** | `33000` | 33000–33028 | 29 | 56 bytes | Hardware display configuration, gamma, HDR, brightness, and visual bell |
| **`_WSXServerRelocated_subsystem`** | `34000` | 34000–34009 | 10 | 72 bytes | Display color transfer tables and GPU display accelerators |
| **`_DDXCGXHMD_subsystem`** | `35000` | 35000–35004 | 5 | 52 bytes | Head-Mounted Display (HMD) / spatial computing presentation pipeline |
| **`com.apple.dock.server`** | `96500` | 96500–96551 | 52 | 72 bytes | Dock tile management, icon bouncing, window minimize/restore, and space bindings |
| **TOTAL** | — | — | **860** | — | **Full WindowServer & SkyLight IPC Surface** |

---

## 2. WindowServer Mach Bootstrap Namespace Topology

WindowServer publishes multiple Mach services registered in the system launchd namespace. In addition, per-session endpoints are dynamically created upon login.

### 2.1 Launchd Job Definition (`com.apple.WindowServer.plist`)

WindowServer declares the following endpoints in its launchd property list:

```plist
<key>MachServices</key>
<dict>
    <key>com.apple.windowserver</key>
    <true/>
    <key>com.apple.windowserver.active</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.windowserver.watchdog</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.CARenderServer</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.CoreDisplay.master</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.CoreDisplay.Notification</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
        <key>ResetAtClose</key>
        <true/>
    </dict>
    <key>com.apple.VirtualDisplay</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.SpatialConnect.host</key>
    <dict>
        <key>HideUntilCheckIn</key>
        <true/>
    </dict>
    <key>com.apple.iohideventsystem</key>
    <dict>
        <key>ResetAtClose</key>
        <true/>
    </dict>
    <key>com.apple.backboard.hid-services.xpc</key>
    <dict>
        <key>_ExperimentalNonLaunching</key>
        <true/>
    </dict>
</dict>
```

### 2.2 Live Mach Ports on macOS 27.2 Host (PID 621)

Inspection of the live system verifies the following port endpoints:

```text
Service Name                             Port Identifier  Type / Status
---------------------------------------------------------------------------------
com.apple.windowserver                   0x13803          Active, Rendezvous
com.apple.windowserver.active            0x11603          Active, Managed CheckIn
com.apple.windowserver.watchdog          0x13b03          Active, Watchdog
com.apple.CARenderServer                 0x11503          Active, CoreAnimation
com.apple.CoreDisplay.master             0x13903          Active, CoreDisplay
com.apple.CoreDisplay.Notification       0x11403          Active, ResetAtClose
com.apple.VirtualDisplay                 0x637            Active, VirtualDisplay
com.apple.SpatialConnect.host            0x13c0b          Active, Spatial/HMD
com.apple.iohideventsystem               0x29733          Active, HID Event Stream
com.apple.backboard.hid-services.xpc     0x13a03          Active, BackBoard XPC
```

Dock Process Endpoints (PID 1387):
```text
com.apple.dock.server                    0xdf103          Active, MIG Responder
com.apple.dock.spaces                    0xdf203          Active, Spaces XPC
com.apple.dock.fullscreen                0xdf303          Active, Fullscreen XPC
com.apple.dock.notificationcenter        0xdef03          Active, NotificationCenter
com.apple.dock.appstore                  0xdf003          Active, AppStore
com.apple.dock.spotlight                 0xded03          Active, Spotlight
```

#### 2.2.1 Launchd `HideUntilCheckIn` Retention (macOS 27.2)
In macOS 27.2 (`/System/Library/LaunchAgents/com.apple.dock.plist`), the core Dock endpoints declare:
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

**Architectural Significance for OmniBlack**:
1. **Pre-Check-In Isolation**: launchd will refuse `bootstrap_look_up` resolution (returning `BOOTSTRAP_UNKNOWN_SERVICE` / error 1100) until the Dock process executes `mach_port_allocate` and checks in via `bootstrap_check_in()`.
2. **Crash Resilience**: When `omniblack-watchdog` supervises or recovers during Dock restarts, client code must poll with exponential backoff rather than assuming instantaneous port availability.
3. **Impersonation Prevention**: Because `HideUntilCheckIn` is preserved across macOS 27.2 updates, non-privileged processes cannot race launchd to claim or shadow Dock endpoints prior to Dock initialization.

---

## 3. MIG Demuxer Binary Mechanics (64-Bit LP64 / arm64e)

Mach Interface Generator subsystems are compiled into static structures matching `mig_subsystem_t`. In 64-bit LP64 architectures (arm64e), the layout is:

```c
typedef kern_return_t (*mig_impl_routine_t)(void);
typedef kern_return_t (*mig_stub_routine_t)(mach_msg_header_t *in, mach_msg_header_t *out);

typedef struct routine_descriptor_64 {
    mig_impl_routine_t      impl_routine;   /* +0x00 (8 bytes): Actual work function pointer */
    mig_stub_routine_t      stub_routine;   /* +0x08 (8 bytes): Unmarshalling stub wrapper   */
    unsigned int            argc;           /* +0x10 (4 bytes): Word argument count          */
    unsigned int            descr_count;    /* +0x14 (4 bytes): Out-of-line/port descriptors */
    void                   *arg_descr;      /* +0x18 (8 bytes): Parameter metadata pointer   */
    unsigned int            max_reply_msg;  /* +0x20 (4 bytes): Reply message buffer limit   */
    unsigned int            padding;        /* +0x24 (4 bytes): Alignment padding            */
} routine_descriptor_64_t;                  /* Size = 40 bytes (0x28)                        */

typedef struct mig_subsystem_64 {
    mig_server_routine_t    server;         /* +0x00 (8 bytes): Demuxer dispatch function    */
    mach_msg_id_t           start;          /* +0x08 (4 bytes): Base message ID              */
    mach_msg_id_t           end;            /* +0x0C (4 bytes): Maximum message ID + 1       */
    mach_msg_size_t         maxsize;        /* +0x10 (4 bytes): Maximum reply payload size   */
    vm_address_t            reserved;       /* +0x14 (8 bytes): Reserved / unused            */
    routine_descriptor_64_t routine[1];     /* +0x20 (Array of 40-byte routine descriptors)  */
} mig_subsystem_64_t;
```

### Demuxer Dispatch Mathematics
When a message with `msgh_id` arrives at a port handler:
1. `index = msgh_id - subsystem->start`
2. If `index < 0` or `msgh_id >= subsystem->end`, return `MIG_BAD_ID` (-303).
3. `descriptor = &subsystem->routine[index]`
4. If `descriptor->stub_routine == NULL`, return `MIG_BAD_ID` (-303).
5. Invoke `descriptor->stub_routine(in_msg, out_msg)`.

---

## 4. Subsystem 1: `_CGXCGXRendezvous_subsystem` (29000–29041)

- **Subsystem Table Virtual Address**: `0x1f540ce38` (Unslid: `0x1e2224e38`)
- **Server Demuxer**: `CGXRendezvous_server_routine` at `0x195d06008` (Unslid: `0x182b218bc`)
- **Routine Range**: 29000 to 29041 (42 routines total)
- **Max Reply Size**: 68 bytes
- **Summary**: Initial rendezvous channel for session lifecycle, console switching, and hardware display token acquisition.

| Msg ID | Routine Stub Symbol | Argc | Descr | Max Reply | Technical Description & Parameters |
|---|---|---|---|---|---|
| **29000** | `_XGetCoreGraphicsServerVersion` | 5 | 0 | 60 | Returns WindowServer build version, protocol version, and server capabilities |
| **29001** | `_XCreateSession` | 7 | 0 | 40 | Creates new GUI login session record |
| **29002** | `_XCreateSessionWithAuditSessionID` | 6 | 0 | 52 | Creates session associated with security audit session ID |
| **29003** | `_XCopySessionList` | 3 | 0 | 56 | Returns array of active login session IDs (OOL descriptor) |
| **29004** | `_XSessionDeathWatchPort` | 2 | 0 | 40 | Registers Mach dead-name notification port for session termination |
| **29005** | `_XSpinControlSetNotificationPort` | 4 | 0 | 36 | Registers notification port for AppKit spinning beachball detector |
| **29006** | `_XReleaseSession` | 4 | 0 | 36 | Tears down managed session |
| **29007** | `_XSwitchConsoleToSession` | 4 | 0 | 36 | Switches physical console hardware display to specified session |
| **29008** | `_XSwitchConsoleToAuditSession` | 3 | 0 | 36 | Fast console switch using audit session ID |
| **29009** | `_XSessionFullScreenAppPid` | 3 | 0 | 40 | Sets/queries PID of session's active fullscreen application |
| **29010** | `_XGetSessionPort` | 2 | 0 | 40 | Returns Mach send right to session bootstrap port |
| **29011** | `_XSetSessionScreenLockWindow` | 3 | 0 | 36 | Designates loginwindow screen lock shield window ID |
| **29012** | `_XSetSessionSleepWindows` | 4 | 0 | 36 | Configures display sleep shield surfaces |
| **29013** | `_XSetSessionSwitchCubeAnimation` | 2 | 0 | 36 | Enables fast-user switching 3D cube transition animation |
| **29014** | `_XGetConsoleDevices` | 4 | 0 | 68 | Returns display device mask attached to console |
| **29015** | `_XSetSessionClientDictionary` | 6 | 0 | 36 | Stores serialized metadata dictionary on session record |
| **29016** | `_XCopySessionClientDictionary` | 6 | 0 | 56 | Reads serialized metadata dictionary from session record |
| **29017** | `_XFindSessionAuditSessionID` | 5 | 0 | 40 | Resolves audit session ID to WindowServer session ID |
| **29018** | `_XEstablishTimelineConnection` | 2 | 0 | 36 | Binds display refresh timeline Mach channel |
| **29019** | `_XEstablishXPCClientConnection` | 2 | 0 | 36 | Handshakes modern libxpc client channel with WindowServer |
| **29020** | `_XEstablishScreenTelemetryConnection` | 2 | 0 | 36 | Establishes display diagnostics channel |
| **29021** | `_XTBAcquire` | 5 | 0 | 40 | Acquires framebuffer surface token for display hardware |
| **29022** | `_XTBRelease` | 2 | 0 | 36 | Releases framebuffer token |
| **29023** | `_XTBSetNotificationPort` | 2 | 0 | 36 | Registers display hardware notification port |
| **29024** | `_XTBCopyByID` | 4 | 0 | 56 | Queries framebuffer details by ID |
| **29025** | `_XTBCopyList` | 3 | 0 | 56 | Enumerates active display framebuffers |
| **29026** | `_XTBGetSurfaceForIndex` | 5 | 0 | 52 | Resolves IOSurface for display surface index |
| **29027** | `_XTBConfigureQueue` | 4 | 0 | 36 | Configures Metal/IOAccelerator present queue |
| **29028** | `_XTBQueryStatus` | 4 | 0 | 40 | Queries hardware vblank and composition status |
| **29029** | `_XTBGetTotalUpdateCount` | 3 | 0 | 52 | Reads cumulative hardware render count |
| **29030** | `_XTBCopyDisplayInfoDictionary` | 4 | 0 | 56 | Serializes display hardware EDID/modes plist |
| **29031** | `_XInitialConfigurationWasDeferred` | 2 | 0 | 40 | Checks if early boot display configuration was deferred |
| **29032** | `_XPerformDeferredConfiguration` | 1 | 0 | 36 | Triggers deferred display configuration |
| **29033** | `_XDisplayCopyPreset` | 5 | 0 | 56 | Queries Pro Display XDR / Liquid Retina preset |
| **29034** | `_XDisplayGetActivePresetIndex` | 3 | 0 | 40 | Queries active display preset index |
| **29035** | `_XGetRealtimeConsoleDisplayDataShmemPort` | 3 | 0 | 40 | Returns shared memory Mach port for display timing |
| **29036** | `_XHMDCopyDisplayInfoDictionary` | 4 | 0 | 56 | Queries spatial/HMD display capabilities |
| **29037** | `_XEstablishBootstrapXPCServiceConnection` | 2 | 0 | 36 | Establishes trusted bootstrap channel |
| **29038** | `_XVerifyEventAuthenticationMessageSignature` | 4 | 0 | 40 | Validates kernel cryptographic signature on input event |
| **29039** | `_XFetchSigningKey` | 3 | 0 | 56 | Retrieves public key for event validation |
| **29040** | `_XDisplayCopyActivePreset` | 4 | 0 | 56 | Reads active display color preset |
| **29041** | `_XGetServerPID` | 2 | 0 | 40 | Returns WindowServer process PID (PID 621 on target host) |

---

## 5. Subsystem 2: `_CGXCGXServices_subsystem` (30000–30647)

- **Subsystem Table Virtual Address**: `0x1f540e7d0` (Unslid: `0x1e22267d0`)
- **Server Demuxer**: `CGXServices_server_routine` at `0x195d19bb4`
- **Routine Range**: 30000 to 30647 (648 routines total)
- **Max Reply Size**: 73,824 bytes (`_XGetWindowSnappingRects2`)
- **Summary**: The core per-connection window management, transformation, spaces, and transaction engine.

### Key Routines in `_CGXCGXServices_subsystem`

| Msg ID | Routine Stub Symbol | Argc | Descr | Max Reply | Technical Description & Parameters |
|---|---|---|---|---|---|
| **30000** | `_XEventPing` | 1 | 0 | 36 | Keepalive ping verifying connection responsiveness |
| **30001** | `_XSetUniversalOwner` | 1 | 0 | 36 | Evaluates audit token for `com.apple.private.skylight.universal-owner`. Sets bit 25 (`0x02000000`) on `CGXConnection->flags` |
| **30002** | `_XSetOtherUniversalConnection` | 2 | 0 | 36 | Universal Owner delegation: caller with bit 25 grants bit 25 to target CID. One-way asynchronous message (`rcv_size = 0`) |
| **30003** | `_XSetLoginwindowConnection` | 12 | 0 | 56 | Binds loginwindow connection authority to console session |
| **30004** | `_XSetLoginNameAndParameters` | 8 | 0 | 36 | Configures console user session name and security flags |
| **30005** | `_XTerminateWindow` | 2 | 0 | 36 | Universal window destruction across process boundaries |
| **30006** | `_XMoveWindow` | 4 | 0 | 36 | Repositions window surface to `(x, y)` |
| **30007** | `_XMoveWindowOnMatchingDisplayChangedSeed` | 5 | 0 | 36 | Conditional move gated on display change seed |
| **30010** | `_XOrderWindow` | 4 | 0 | 36 | Z-Orders Window Surface: `1 = Above`, `-1 = Below`, `0 = Out` relative to `relWid` |
| **30011** | `_XOrderWindowList` | 7 | 0 | 36 | Batch orders multiple window IDs |
| **30012** | `_XSetWindowLevel` | 3 | 0 | 36 | Sets window layer level (e.g. `kCGDesktopWindowLevel`, `kCGFloatingWindowLevel`) |
| **30013** | `_XGetWindowLevel` | 3 | 0 | 40 | Queries current window layer level |
| **30014** | `_XFindWindow` | 11 | 0 | 52 | Window hit-testing at point `(x, y)` returning frontmost window ID |
| **30025** | `_XSetWindowOpaqueShape` | 4 | 0 | 36 | Sets opaque rendering region for hardware compositor culling |
| **30029** | `_XSetWindowClipShape` | 4 | 0 | 36 | Sets clipping geometry region |
| **30031** | `_XSetWindowWarp` | 6 | 0 | 36 | Configures mesh warp / distortion transform |
| **30032** | `_XSetWindowTransformList` | 7 | 0 | 36 | Batch assigns affine transforms |
| **30033** | `_XSetWindowTransform` | 10 | 0 | 36 | Applies affine transform matrix (`CGAffineTransform`: 48 bytes) |
| **30034** | `_XGetWindowTransform` | 5 | 0 | 64 | Queries active 2D affine transform matrix |
| **30040** | `_XSetWindowListSystemAlpha` | 5 | 0 | 36 | Overrides system opacity multiplier (Universal Owner only) |
| **30041** | `_XSetWindowListAlpha` | 4 | 0 | 36 | Sets client-visible opacity |
| **30048** | `_XSetWindowProperty` | 5 | 0 | 36 | Attaches custom CFType property to window dictionary |
| **30064** | `_XGetWindowSnappingRects2` | 15 | 0 | 73824 | Queries snapping boundaries across active desktop layout |
| **30067** | `_XGetWindowList` | 5 | 0 | 4136 | Queries active window IDs on screen |
| **30310** | `_XTransactionCommit` | 6 | 1 | 36 | Direct batch transaction commit with OOL opcode buffer |
| **30324** | `_XCopySpaces` | 4 | 0 | 56 | Enumerates all active Spaces across all displays |
| **30325** | `_XCopySpacesForWindows` | 6 | 0 | 56 | Queries Space IDs containing specified window IDs |
| **30328** | `_XSpaceCreate` | 5 | 0 | 44 | Allocates New Managed Space: returns 64-bit Space ID |
| **30329** | `_XSpaceDestroy` | 3 | 0 | 36 | Tears down managed Space |
| **30333** | `_XSpaceCopyName` | 4 | 0 | 1068 | Reads Space title string |
| **30334** | `_XSpaceSetName` | 4 | 0 | 36 | Renames Space |
| **30341** | `_XSpaceAddOwner` | 4 | 0 | 36 | Adds connection ID to Space owner list |
| **30342** | `_XSpaceRemoveOwner` | 4 | 0 | 36 | Removes connection ID from Space owner list |
| **30344** | `_XSpaceSetShape` | 5 | 0 | 36 | Sets Space boundary region |
| **30346** | `_XSpaceSetTransform` | 10 | 0 | 36 | Applies affine transform to all windows on target Space |
| **30347** | `_XSpaceGetAbsoluteLevel` | 4 | 0 | 40 | Queries Space z-level |
| **30348** | `_XSpaceSetAbsoluteLevel` | 4 | 0 | 36 | Overrides Space z-level |
| **30351** | `_XSpaceSetFrontPSN` | 5 | 0 | 36 | Sets active front application PSN for target Space |
| **30356** | `_XCopyManagedDisplaySpaces` | 3 | 0 | 56 | Queries display-to-Space UUID layout dictionary |
| **30359** | `_XManagedDisplaySetCurrentSpace` | 4 | 0 | 36 | Triggers animated space switch on specified display UUID |
| **30374** | `_XMoveWindowsToManagedSpace` | 5 | 1 | 36 | Migrates array of window IDs (OOL) to target Space ID |
| **30414** | `_XSpaceCreateTile` | 6 | 0 | 44 | Creates Stage Manager / Split View tile space |
| **30418** | `_XSpaceTileMoveToSpaceAtIndex` | 7 | 0 | 36 | Re-indexes tile space position |
| **30421** | `_XSpaceMoveSpacersToPoint` | 14 | 0 | 36 | Adjusts Split View divider position |
| **30426** | `_XOrderWindowListWithGroups` | 7 | 0 | 36 | Orders windows respecting movement and ordering groups |
| **30429** | `_XTransactionCommitAsync` | 8 | 1 | 36 | Asynchronous transaction commit with OOL opcode buffer |
| **30430** | `_XTransactionCommitSync` | 8 | 1 | 44 | Synchronous transaction commit with OOL opcode buffer (Reply ID 30530) |
| **30432** | `_XSpaceAddWindowsAndRemoveFromSpaces` | 6 | 1 | 36 | Atomically moves windows between Spaces |
| **30443** | `_XSpaceSetAlpha` | 4 | 0 | 36 | Modulates Space opacity during cross-fade transitions |
| **30474** | `_XWindowQuery` | 9 | 0 | 16444 | High-performance window property query batch |
| **30568** | `_XSetTransactionCompletion` | 4 | 0 | 36 | Registers transaction completion fencing Mach port |
| **30572** | `_XGetWindowTransform3D` | 3 | 0 | 100 | Queries 4x4 3D transform matrix (CATransform3D) |
| **30621** | `_XGetAvailableDisplayWallGroups` | 4 | 0 | 41000 | Multi-display wall layout enumeration |
| **30645** | `_XWindowRegisterForSystemGestures` | 2 | 0 | 36 | Registers window for raw multi-touch system gestures |

---

## 6. Subsystem 3: `_CGXCGXWindowServer_subsystem` (32000–32073)

- **Subsystem Table Virtual Address**: `0x1f540da70` (Unslid: `0x1e2225a70`)
- **Server Demuxer**: `CGXWindowServer_server_routine` at `0x195d0da1c`
- **Routine Range**: 32000 to 32073 (74 routines total)
- **Max Reply Size**: 4,148 bytes
- **Summary**: Connection initializations, global event taps, symbolic hotkeys, cursor management, and display capture authorizations.

| Msg ID | Routine Stub Symbol | Argc | Descr | Max Reply | Technical Description & Parameters |
|---|---|---|---|---|---|
| **32000** | `_XNewConnectionPort` | 11 | 2 | 64 | Connection Handshake: receives event port and death port rights, returns connection port & CID |
| **32001** | `_XConnectionGetPIDAndVersion` | 4 | 0 | 44 | Queries client PID and SkyLight client version |
| **32002** | `_XGetLoginName` | 2 | 0 | 300 | Returns console username string |
| **32003** | `_XGetDebugOptions` | 2 | 0 | 40 | Queries active server debug flags |
| **32004** | `_XSaveConfiguration` | 1 | 0 | 36 | Persists active display layout to disk |
| **32005** | `_XGLCompositorSettings` | 3 | 0 | 36 | Configures OpenGL / Metal compositor parameters |
| **32006** | `_XGetEventShmem` | 3 | 0 | 52 | Maps input event scoreboard shared memory buffer |
| **32007** | `_XGetRealtimeDisplayInfoShmem` | 2 | 0 | 40 | Maps display timing shared memory |
| **32008** | `_XSavePerUserConfigurationData` | 3 | 0 | 56 | Persists user display preferences |
| **32009** | `_XSetPerUserConfigurationData` | 3 | 0 | 36 | Sets user display preferences |
| **32010** | `_XInitialEnableOfDisplayUpdates` | 1 | 0 | 36 | Releases early boot display freeze |
| **32011** | `_XGetSymbolicHotKeyValue` | 5 | 0 | 48 | Queries key code and modifier mask for symbolic hotkey |
| **32012** | `_XSetSymbolicHotKeyValue` | 5 | 0 | 36 | Registers symbolic hotkey |
| **32013** | `_XIsSymbolicHotKeyEnabled` | 3 | 0 | 40 | Checks if symbolic hotkey is active |
| **32014** | `_XSetSymbolicHotKeyEnabled` | 3 | 0 | 36 | Enables/disables symbolic hotkey |
| **32015** | `_XGetSymbolicHotKeyValuesAndStates` | 11 | 0 | 4148 | Batch enumerates all symbolic hotkeys |
| **32016** | `_XHideCursor` | 2 | 0 | 36 | Decrements cursor visibility counter |
| **32017** | `_XShowCursor` | 3 | 0 | 36 | Increments cursor visibility counter |
| **32018** | `_XObscureCursor` | 2 | 0 | 36 | Hides cursor until next mouse movement |
| **32019** | `_XRevealCursor` | 2 | 0 | 36 | Restores obscured cursor |
| **32022** | `_XGetSymbolicHotKeyRepresentation` | 3 | 0 | 88 | Queries serialized hotkey representation |
| **32023** | `_XSetSymbolicHotKeyRepresentation` | 15 | 0 | 36 | Sets serialized hotkey representation |
| **32024** | `_XGetSessionReadOnceData` | 3 | 0 | 56 | Reads early session bootstrap data |
| **32025** | `_XPostFilteredEventTapData` | 7 | 0 | 36 | Injects filtered event tap packet |
| **32026** | `_XPostFilteredEventTapDataSync` | 7 | 0 | 36 | Synchronous filtered event tap injection |
| **32027** | `_XPostFilteredEventTapDataOOL` | 7 | 1 | 36 | Injects out-of-line event tap data |
| **32028** | `_XPlaceTap` | 9 | 0 | 44 | Allocates System Event Tap: installs global CGEvent tap |
| **32029** | `_XPlaceTapOnConnection` | 9 | 0 | 44 | Installs event tap targeted to specific connection |
| **32030** | `_XReleaseEventTap` | 2 | 0 | 36 | Releases event tap |
| **32031** | `_XEnableEventTap` | 3 | 0 | 36 | Enables/disables event tap |
| **32032** | `_XEventTapIsEnabled` | 3 | 0 | 40 | Checks event tap active state |
| **32033** | `_XEventTapSendDataProcessedAck` | 4 | 0 | 36 | Acknowledges processed event tap buffer |
| **32034** | `_XConnectionsForPSN` | 5 | 0 | 4136 | Returns connection IDs belonging to target PSN |
| **32035** | `_XGetEventTapList` | 3 | 0 | 56 | Enumerates active event taps |
| **32036** | `_XSetEventTapTimeout` | 2 | 0 | 36 | Configures event tap timeout (0 = immune to beachball disablement) |
| **32037** | `_XGetEventTapTimeout` | 2 | 0 | 40 | Queries event tap timeout |
| **32038** | `_XCreateEventSourceState` | 3 | 0 | 52 | Allocates synthetic event source |
| **32039** | `_XGetEventSourceState` | 5 | 0 | 64 | Queries synthetic event source state |
| **32040** | `_XSetEventTapOption` | 4 | 0 | 36 | Configures tap filter flags |
| **32041** | `_XCopyWindowDescriptionList` | 15 | 1 | 56 | Queries window list metadata (`CGWindowListCopyWindowInfo`) |
| **32042** | `_XWindowListCreateDescriptionFromArray` | 13 | 0 | 56 | Deserializes window descriptions |
| **32043** | `_XWindowListCreate` | 5 | 0 | 56 | Creates window list filter |
| **32044** | `_XWindowListCreateImageFromArray` | 32 | 0 | 104 | Captures composite image for array of window IDs |
| **32045** | `_XWindowListCreateImage` | 31 | 0 | 104 | Captures screen image for filtered window list |
| **32046** | `_XGetSymbolicHotKeyRepresentationList` | 4 | 0 | 56 | Enumerates hotkey representations |
| **32047** | `_XSetDebugOptionsPSN` | 6 | 0 | 36 | Configures per-app debug options |
| **32048** | `_XSetDebugOptionsWithDataObtainingResult` | 6 | 0 | 56 | Configures debug data buffer |
| **32049** | `_XSetDebugOptionsWithDataObtainingPort` | 5 | 0 | 40 | Binds debug diagnostic Mach port |
| **32050** | `_XGetDisplayMaxOpenGLSurfaceSize` | 4 | 0 | 44 | Queries maximum hardware surface dimensions |
| **32051** | `_XCreateWindowDebugInfo` | 5 | 0 | 56 | Captures window geometry debug tree |
| **32052** | `_XCreateShadowCacheDebugInfo` | 3 | 0 | 56 | Captures shadow rendering cache tree |
| **32053** | `_XRegisterColorSpace` | 4 | 0 | 40 | Registers custom ICC color space |
| **32054** | `_XCopyColorSpace` | 4 | 0 | 56 | Reads registered color space |
| **32055** | `_XSetUpdateClientPipe` | 2 | 0 | 36 | Binds display refresh pipe |
| **32056** | `_XConnectionsForPid` | 4 | 0 | 4136 | Returns connection IDs belonging to target PID |
| **32057** | `_XGetHIDEventRecord` | 4 | 0 | 60 | Reads raw HID event record |
| **32058** | `_XHIDEventRecordReplay` | 4 | 0 | 36 | Replays raw HID event record |
| **32059** | `_XSessionQueueBarrier` | 1 | 0 | 36 | Synchronizes session run loop queue |
| **32060** | `_XWindowIDArrayIsDefaultScreenCapturable` | 12 | 0 | 40 | Evaluates TCC screen capture authorization |
| **32061** | `_XWindowListIsDefaultScreenCapturable` | 12 | 0 | 40 | Evaluates TCC screen capture authorization |
| **32062** | `_XConsoleSetUpdatesAllowed` | 2 | 0 | 36 | Pauses/resumes console display updates |
| **32063** | `_XGetWindowServerTimebase` | 3 | 0 | 44 | Queries WindowServer Mach timebase (host time and numer/denom scale) |
| **32064** | `_XGetDebugInfo` | 4 | 0 | 56 | Dumps internal server diagnostics |
| **32065** | `_XSetWindowBackingStoreOverrideResolution` | 3 | 0 | 36 | Overrides HiDPI backing store scale |
| **32066** | `_XSetZoomAllowCursorCrossDisplay` | 2 | 0 | 36 | Accessibility zoom cross-display toggle |
| **32067** | `_XSetZoomForceLockCursorInDisplay` | 2 | 0 | 36 | Locks zoom cursor to single display |
| **32068** | `_XSetWindowBackingStorePixelDimensionsHint` | 6 | 0 | 36 | Hardware surface dimension hint |
| **32069** | `_XSetDebugOptionsWithPlistObtainingPlist` | 6 | 0 | 56 | Queries serialized server debug plist |
| **32070** | `_XSetWindowWantsCaptureNotifications` | 5 | 0 | 36 | Registers window for screen capture alerts |
| **32071** | `_XSetGlobalLightOptions` | 3 | 0 | 36 | Configures CoreAnimation global lighting |
| **32072** | `_XCopyGlobalLightOptions` | 3 | 0 | 56 | Reads global lighting settings |
| **32073** | `_XCreateUserAccessibilityReport` | 5 | 0 | 56 | Generates accessibility audit report |

---

## 7. Subsystem 4: `_WSXServicesRelocated_subsystem` (33000–33028)

- **Subsystem Table Virtual Address**: `0x1f540d4e8` (Unslid: `0x1e22254e8`)
- **Server Demuxer**: `ServicesRelocated_server_routine` at `0x195d09ecc`
- **Routine Range**: 33000 to 33028 (29 routines total)
- **Max Reply Size**: 56 bytes
- **Summary**: Hardware display reconfiguration, gamma transfer curves, brightness, visual bell, and AirPlay virtual displays.

| Msg ID | Routine Stub Symbol | Argc | Descr | Max Reply | Technical Description & Parameters |
|---|---|---|---|---|---|
| **33000** | `_XInitializeGamma` | 2 | 0 | 36 | Resets display hardware gamma tables |
| **33001** | `_XSetDisplayRotation` | 3 | 0 | 36 | Sets display orientation (0, 90, 180, 270 degrees) |
| **33002** | `_XSetDisplayOption` | 5 | 0 | 36 | Configures display driver options |
| **33003** | `_XEnableAmbientDisplay` | 2 | 0 | 36 | Enables True Tone ambient light adaptation |
| **33004** | `_XIsAmbientDisplayEnabled` | 2 | 0 | 36 | Checks True Tone active status |
| **33005** | `_XSetDisplayIntention` | 4 | 0 | 36 | Sets display color rendering intention |
| **33006** | `_XSetDisplayIntentionWiper` | 3 | 0 | 36 | Smoothly wipes display color profile transition |
| **33007** | `_XSetDisplayTransferByTable` | 5 | 0 | 36 | Uploads discrete red/green/blue gamma tables |
| **33008** | `_XSetDisplayTransferByFormula` | 12 | 0 | 36 | Uploads mathematical gamma curve formula parameters |
| **33009** | `_XCompleteDisplayConfiguration` | 5 | 0 | 40 | Applies batched display reconfiguration atomically |
| **33010** | `_XDisplayVisualBell` | 8 | 0 | 36 | Triggers system visual flash on target display |
| **33011** | `_XSetDisplayBrightness` | 4 | 0 | 40 | Controls hardware backlight brightness (0.0 to 1.0) |
| **33012** | `_XGetDisplayBrightness` | 4 | 0 | 40 | Queries hardware backlight brightness |
| **33013** | `_XGetDisplayMaximumHDRValue` | 3 | 0 | 40 | Queries maximum peak HDR nit luminance |
| **33014** | `_XEnableHDR` | 2 | 0 | 36 | Enables Extended Dynamic Range (EDR) headroom |
| **33015** | `_XIsHDREnabled` | 2 | 0 | 40 | Queries HDR active state |
| **33016** | `_XIsHDRSupported` | 2 | 0 | 40 | Checks panel HDR hardware capabilities |
| **33017** | `_XAcquireDisplayFadeReservation` | 3 | 0 | 40 | Acquires exclusive token for display fade transitions |
| **33018** | `_XReleaseDisplayFadeReservation` | 2 | 0 | 36 | Releases display fade token |
| **33019** | `_XDisplayFade` | 9 | 0 | 36 | Executes hardware black/white display fade animation |
| **33020** | `_XSetDisplayContrast` | 2 | 0 | 36 | Sets accessibility display contrast multiplier |
| **33021** | `_XSetDisplayColorProfile` | 3 | 0 | 36 | Binds ColorSync ICC display profile |
| **33022** | `_XSetDisplayColorProfileAndTransfer` | 7 | 0 | 36 | Atomically updates color profile and transfer table |
| **33023** | `_XDisplayGetRefreshTiming` | 4 | 0 | 52 | Queries hardware ProMotion refresh rate (e.g. 120Hz) |
| **33024** | `_XAirDisplayOnline` | 4 | 0 | 40 | Attaches virtual AirPlay / Sidecar display |
| **33025** | `_XAirDisplayOffline` | 1 | 0 | 36 | Detaches virtual AirPlay display |
| **33026** | `_XMachineSupportsLowPowerVideo` | 2 | 0 | 40 | Queries hardware media engine power state |
| **33027** | `_XCopyDisplayInfoDictionary` | 4 | 0 | 56 | Serializes display characteristics plist |
| **33028** | `_XMainDisplayBoundsIgnoringCapture` | 5 | 0 | 52 | Returns unclipped primary screen rectangle |

---

## 8. Subsystem 5: `_WSXServerRelocated_subsystem` (34000–34009)

- **Subsystem Table Virtual Address**: `0x1f540e620` (Unslid: `0x1e2226620`)
- **Server Demuxer**: `ServerRelocated_server_routine` at `0x195d15088`
- **Routine Range**: 34000 to 34009 (10 routines total)
- **Max Reply Size**: 72 bytes
- **Summary**: GPU accelerators, shared memory synchronization, and display color transfer queries.

| Msg ID | Routine Stub Symbol | Argc | Descr | Max Reply | Technical Description & Parameters |
|---|---|---|---|---|---|
| **34000** | `_XGetSizeOfDisplayTransfer` | 3 | 0 | 40 | Queries byte size of hardware gamma transfer table |
| **34001** | `_XGetDisplayTransferByTable` | 4 | 0 | 56 | Reads active discrete gamma transfer table |
| **34002** | `_XGetDisplayTransferByFormula` | 3 | 0 | 72 | Reads active gamma formula coefficients |
| **34003** | `_XGetDisplaySystemState` | 5 | 0 | 56 | Queries hardware GPU state dictionary |
| **34004** | `_XServiceForDisplayNumber` | 4 | 0 | 40 | Resolves `io_service_t` for display index |
| **34005** | `_XAcceleratorForDisplayNumber` | 5 | 0 | 52 | Resolves `io_connect_t` to GPU accelerator engine |
| **34006** | `_XGetDisplayShmem` | 4 | 0 | 64 | Maps GPU synchronization shared memory |
| **34007** | `_XInvoke77298158` | 2 | 0 | 36 | Internal display power transition stub |
| **34008** | `_XAcceleratorForHMD` | 3 | 0 | 40 | Resolves GPU accelerator for spatial display |
| **34009** | `_XInvoke74155833` | 3 | 0 | 36 | Internal GPU pipeline fence stub |

---

## 9. Subsystem 6: `_DDXCGXHMD_subsystem` (35000–35004)

- **Subsystem Table Virtual Address**: `0x1f540cce0` (Unslid: `0x1e2224ce0`)
- **Server Demuxer**: `CGXHMD_server_routine` at `0x195d04508`
- **Routine Range**: 35000 to 35004 (5 routines total)
- **Max Reply Size**: 52 bytes
- **Summary**: Head-Mounted Display (HMD) / spatial computing surface presentation and refresh synchronization.

| Msg ID | Routine Stub Symbol | Argc | Descr | Max Reply | Technical Description & Parameters |
|---|---|---|---|---|---|
| **35000** | `_XHMDNextDrawable` | 4 | 0 | 36 | Acquires next CAMetalDrawable for spatial display |
| **35001** | `_XHMDPresent` | 5 | 0 | 36 | Commits spatial frame to display pipeline |
| **35002** | `_XHMDSetWorkInterval` | 3 | 0 | 36 | Configures realtime audio/video work interval |
| **35003** | `_XHMDGetRefreshTiming` | 4 | 0 | 52 | Queries spatial display refresh timestamp and duration |
| **35004** | `_XHMDWakeUp` | 1 | 0 | 36 | Wakes up spatial compositor pipeline |

---

## 10. Subsystem 7: `com.apple.dock.server` (96500–96551)

- **Target Binary**: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- **Table Virtual Address**: `0x1002bc698` (Slice 0 file offset `0x2c2698` in `__DATA_CONST.__const`)
- **Server Demuxer**: `dock_server_routine` at `0x1000af718`
- **Routine Range**: 96500 to 96551 (52 routine slots total: **41 active**, **11 deprecated returning `MIG_BAD_ID` (-303)**)
- **Max Reply Size**: 72 bytes
- **Geometry Push Notification**: Message ID `97008` (`0x17af0`), simple 76 bytes, dispatched by Dock to clients registered via Routine 96519.
- **Summary**: Apple Dock IPC service responsible for dock items, bouncing, genie animations, window minimization/restoration, and desktop wallpapers.

| Msg ID | Routine Name | Server Stub Address | Complex Req? | Req Size (Bytes) | Max Reply | Complex Reply? | Argc | Description & Implementation |
|---|---|---|---|---|---|---|---|---|
| **96500** | `SetItemTitle` | `0x1000af75c` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 4 | Sets hover tooltip title on dock icon or minimized window |
| **96501** | `BounceAppTile` | `0x1000af7f4` | No | 44 (or var to 1024) | 36 | No | 11 | Triggers Dock icon bounce animation (type: 1 = once, 2 = continuous) |
| 96502 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| 96503 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| **96504** | `SetDragStatus` | `0x1000af8f8` | No | 48 (`0x30`) | 36 | No | 13 | Informs Dock of drag-and-drop session over icon |
| **96505** | `CopyPreferences` | `0x1000af998` | **Yes (1 OOL)** | 56 (`0x38`) | 56 | **Yes (1 OOL)** | 5 | Returns serialized Dock preferences XML (OOL reply) |
| **96506** | `SetPreferences` | `0x1000afa7c` | **Yes (1 OOL)** | 56 (`0x38`) | 36 | No | 3 | Deserializes XML and sets persistent Dock preferences |
| **96507** | `MinimizeWindowWithTitle` | `0x1000afb10` | **Yes (1 OOL)** | 72 (`0x48`) | 36 | No | 15 | Single Window Minimize: complex message with OOL title descriptor, wid, PSN, transaction ID |
| **96508** | `MinimizeManyWindowsWithTitle` | `0x100024774` | **Yes (1 OOL)** | 68 (`0x44`) | 36 | No | 14 | Batch Window Minimize: complex message with OOL wids descriptor |
| **96509** | `RestoreWindowWithOrder` | `0x1000afbe8` | No | 56 (`0x38`) | 36 | No | 15 | Restore Minimized Window: unminimizes window and orders relative to peer |
| 96510 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| **96511** | `RemoveWindow` | `0x1000afc8c` | No | 36 (`0x24`) | 36 | No | 10 | Notifies Dock that client destroyed a minimized window |
| **96512** | `UpdateWindow` | `0x1000afd28` | No | 36 (`0x24`) | 36 | No | 10 | Requests live thumbnail refresh for minimized window |
| 96513 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| 96514 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| **96515** | `RestoreItemAsync` | `0x1000afdc4` | **Yes (1 Port)** | 52 (`0x34`) | 36 | No | 3 | Asynchronous window restore without waiting for animation |
| **96516** | `GetSpecialPort` | `0x1000afe50` | No | 36 (`0x24`) | 40 (`0x28`) | **Yes (1 Port)** | 11 | Returns special communication Mach send right |
| **96517** | `RevealWindowForShowDesktop` | `0x1000aff1c` | No | 36 (`0x24`) | 36 | No | 2 | Reveals window during Show Desktop / Expose |
| **96518** | `GetContainerRect` | `0x1000aff80` | No | Variable (>40B) | 72 (`0x48`) | No | 4 | Returns screen bounding box of Dock tile (CGRect reply) |
| **96519** | `GetRectAndOrientation` | `0x10000b0d4` | **Yes (1 Port)** | 56 (`0x38`) | 36 | No | 4 | **Client Registration Handshake**: registers listener Mach port for Dock geometry changes (triggers push `0x17af0` / 97008) |
| **96520** | `GetBooleanPreference` | `0x1000b0044` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads boolean preference (autohide, magnification) |
| **96521** | `SetBooleanPreference` | `0x1000b00cc` | No | 40 (`0x28`) | 40 | No | 4 | Writes boolean preference |
| **96522** | `GetFloatPreference` | `0x1000b0150` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads float preference (tile size, magnification size) |
| **96523** | `SetFloatPreference` | `0x1000b01d8` | No | 44 (`0x2C`) | 40 | No | 5 | Writes float preference |
| **96524** | `GetEnumPreference` | `0x1000b0264` | No | 36 (`0x24`) | 44 (`0x2C`) | No | 4 | Reads enum preference (minimize effect: genie=1, scale=2, suck=3) |
| **96525** | `SetEnumPreference` | `0x1000b02ec` | No | 40 (`0x28`) | 40 | No | 4 | Writes enum preference |
| **96526** | `GetOrientationPreference` | `0x1000b0370` | No | 24 (`0x18`) | 48 (`0x30`) | No | 4 | Reads edge orientation (bottom=1, left=2, right=3) |
| **96527** | `SetOrientationPreference` | `0x1000b03f4` | No | 40 (`0x28`) | 40 | No | 4 | Sets edge orientation |
| **96528** | `GetWorkspacesKeyBindings` | `0x1000b0478` | No | 24 (`0x18`) | 56 (`0x38`) | No | 6 | Reads Spaces keyboard shortcut configuration |
| **96529** | `SetWorkspacesKeyBindings` | `0x1000b0504` | No | 40 (`0x28`) | 40 | No | 4 | Writes Spaces keyboard shortcuts |
| **96530** | `GetWorkspacesAppBindings` | `0x1000b0588` | No | 24 (`0x18`) | 72 (`0x48`) | No | 10 | Reads app-to-Space bindings dictionary |
| **96531** | `SetWorkspacesAppBindings` | `0x1000b0630` | No | 44 (`0x2C`) | 40 | No | 5 | Updates app-to-Space bindings dictionary |
| 96532 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| **96533** | `GetWorkspacesCountPreference` | `0x1000b06b8` | No | 24 (`0x18`) | 44 (`0x2C`) | No | 3 | Returns total count of user desktop spaces |
| 96534 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| 96535 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| 96536 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| 96537 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated legacy slot. Returns `MIG_BAD_ID` (-303) |
| **96538** | `SendDragWindowMessage` | `0x1000b0738` | No | 40 (`0x28`) | 36 | No | 3 | Forwards window drag coordinate to Dock |
| **96539** | `SetProcessBitmap` | `0x1000b0798` | **Yes (1 Port)** | 80 (`0x50`) | 36 | No | 9 | Sets custom CAContext surface for application tile |
| **96540** | `RemoveProcessBitmap` | `0x1000b0838` | No | 40 (`0x28`) | 36 | No | 3 | Resets custom dock tile back to application icon |
| **96541** | `SetMinizedWindowBitmap` | `0x1000271a4` | **Yes (1 Port)** | 72 (`0x48`) | 36 | No | 7 | Sets custom CAContext live snapshot for minimized window |
| **96542** | `RemoveMinizedWindowBitmap` | `0x100028524` | No | 36 (`0x24`) | 36 | No | 2 | Clears custom live snapshot |
| **96543** | `SetTrashWindowBitmap` | `0x1000b089c` | **Yes (1 Port)** | 68 (`0x44`) | 36 | No | 6 | Sets trash icon surface |
| **96544** | `SendNotification` | `0x1000b0938` | **Yes (1 Port)** | 60 (`0x3C`) | 36 | No | 4 | Sends generic system notification to Dock |
| **96545** | `AddFileToDock` | `0x1000b09d0` | **Yes (1 OOL)** | 60 (`0x3C`) | 36 | No | 12 | Adds persistent file or stack to Dock |
| **96546** | `_DSXSetMiniView` | `0x1000b0aa0` | No | 52 (`0x34`) | 36 | No | 14 | Attaches mini-view overlay window to dock icon |
| **96547** | `GetDesktopForDisplayAndSpace` | `0x1000b0b44` | No | Variable (>48B) | 56 (`0x38`) | **Yes (1 OOL)** | 14 | Queries wallpaper picture path for display and space |
| **96548** | `SetDesktopForDisplayAndSpace` | `0x1000b0c98` | **Yes (1 OOL)** | Variable (>72B) | 36 | No | 14 | Sets wallpaper picture path for display and space |
| **96549** | `SetProcessLabel` | `0x1000b0dec` | **Yes (1 OOL)** | 116 (`0x74`)| 36 | No | 18 | Sets text badge on app icon (e.g. unread count) |
| **96550** | `SetWindowLabel` | `0x1000b0e94` | **Yes (1 OOL)** | 120 (`0x78`)| 36 | No | 19 | Sets text badge on minimized window item |
| 96551 | `<deprecated/null>` | `0x0` | — | 0 | 0 | — | 0 | Deprecated recents routine slot in macOS 27.2. Returns `MIG_BAD_ID` (-303) |


---

## 11. OOL Descriptor & Mach Port Memory Lifecycle

In Mach 3.0 / MIG messaging, data exceeding simple registers and Mach port rights are conveyed via **Complex Message Descriptors**:

1. **Out-of-Line Memory Descriptors (`mach_msg_ool_descriptor_t`)**:
   - Spans 16 bytes:
     ```c
     typedef struct {
         void*                         address;       /* 8 bytes: virtual memory pointer */
         boolean_t                     deallocate: 8; /* 1 byte:  deallocate after copy? */
         mach_msg_copy_options_t       copy: 8;       /* 1 byte:  MACH_MSG_VIRTUAL_COPY  */
         unsigned int                  pad1: 8;       /* 1 byte:  0                      */
         mach_msg_descriptor_type_t    type: 8;       /* 1 byte:  MACH_MSG_OOL_DESCRIPTOR*/
         mach_msg_size_t               size;          /* 4 bytes: size in bytes          */
     } mach_msg_ool_descriptor_t;
     ```
   - Used by `_XTransactionCommitAsync` (30429), `_XTransactionCommitSync` (30430), `_XMoveWindowsToManagedSpace` (30374), and Dock minimization (96507/96508).
   - The kernel transfers memory via copy-on-write page table mapping (`vm_map_copy_t`). The receiver must invoke `vm_deallocate(mach_task_self(), (vm_address_t)address, size)` upon consuming the buffer.

2. **Mach Port Descriptors (`mach_msg_port_descriptor_t`)**:
   - Spans 12 bytes:
     ```c
     typedef struct {
         mach_port_t                   name;          /* 4 bytes: local port name        */
         mach_msg_size_t               pad1;          /* 4 bytes: 0                      */
         unsigned int                  pad2: 16;      /* 2 bytes: 0                      */
         mach_msg_type_name_t          disposition: 8;/* 1 byte:  e.g. MAKE_SEND, MOVE_RECEIVE */
         mach_msg_descriptor_type_t    type: 8;       /* 1 byte:  MACH_MSG_PORT_DESCRIPTOR */
     } mach_msg_port_descriptor_t;
     ```
   - Used by `_XNewConnectionPort` (32000) to pass the client's event receive right (`MACH_MSG_TYPE_MAKE_SEND`) and death notification watch port.

---

## 12. Strategic Implications for OmniBlack

1. **Zero dlsym Overhead via Direct MIG Dispatches**:
   By directly formatting Mach messages for `30429` (`_XTransactionCommitAsync`) or `30010` (`_XOrderWindow`), OmniBlack bypasses dynamic symbol resolution and framework caching, executing compositor mutations in under 50 microseconds.
2. **Auxiliary Universal Owner Delegation (30002)**:
   In multi-process configurations, OmniBlack can establish primary ownership on an entitled daemon and delegate bit 25 (`0x02000000`) to unentitled worker subprocesses using a single one-way asynchronous message (`30002`), completely avoiding SIP restrictions on workers.
3. **Comprehensive Dock Mimicry**:
   The full catalog of 52 routines enables OmniBlack's in-process Mach responder (`com.apple.dock.server`) to achieve complete protocol fidelity, preventing client app crashes and beachballs when native Dock is substituted.
