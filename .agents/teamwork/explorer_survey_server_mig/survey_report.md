# Comprehensive Survey Report: WindowServer Daemon Architecture, Mach MIG IPC Subsystems, and Clean-Room Compositor Gap Analysis

**Author**: Explorer 1 (WindowServer & MIG Subsystem Survey Explorer)  
**Target Environment**: macOS 27.2 (Build 26B5091g), Darwin Kernel 27.2.0 (arm64e, Apple Silicon)  
**Target Binaries**:
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` (Dyld Shared Cache)
- `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- `/System/Library/LaunchDaemons/com.apple.WindowServer.plist`  
**Repository Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig`  
**Date**: September 26, 2026  

---

## 1. Executive Summary & Scope

This report delivers an exhaustive reverse-engineering survey of the core macOS display server (**WindowServer**), the underlying **SkyLight.framework** runtime engine (`_SLXServer`), and the **Mach Interface Generator (MIG)** inter-process communication subsystems governing macOS graphics, window management, and session lifecycle.

Conducted to satisfy **Requirement R1 (Server Architecture & MIG Subsystem Disassembly)** and **Requirement R6 (C/MIG Headers & Probes)** of the authoritative specification, this study establishes:
1. **The exact daemon execution pipeline**: From setuid launcher privilege dropping, sandbox profiles, and directory initialization to `_SLXServer`, `WSInitialize`, and the infinite `CGXRunOneServicesPass` compositor loop.
2. **The complete Mach MIG dispatch map**: Decompilation and classification of all 808 routines across the 6 SkyLight subsystems (29000, 30000, 32000, 33000, 34000, 35000), plus the 52 routines of `com.apple.dock.server` (96500–96551), totaling 860 routines.
3. **The kernel audit-token and security gating architecture**: Authoritative arm64e disassembly of `_caller_has_entitlement`, `_ConnectionCheckUniversalOwnerAccess`, `_XSetUniversalOwner` (MIG 30001), and `_XSetOtherUniversalConnection` (MIG 30002), recovering the exact 32-bit `flags` (offset `+0x88`) and 16-bit `capabilities` (offset `+0x2e0`) bitfields in `CGXConnection`.
4. **Connection registration and session topology**: The 10 launchd service endpoints published by `com.apple.WindowServer.plist`, the `bootstrap_check_in` mechanics of `com.apple.windowserver` vs `com.apple.windowserver.active`, and the two-phase handshake via `_XNewConnectionPort` (MIG 32000).
5. **Repository gap analysis and standalone compositor replacement blueprint**: An audit of existing reverse-engineering documentation (`docs/01_windowserver/`, `docs/02_mach_ipc/`), C interface headers (`Sources/OmniBridge/include/`), and runtime probes (`scripts/probes/`), providing concrete blueprints for generating clean-room MIG `.defs` and compilable C headers.

---

## 2. Reverse Engineering the Core WindowServer Daemon

### 2.1 Privilege-Dropping Launcher Architecture

The binary executed directly by launchd (`/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`, Mach-O universal arm64e/arm64e.x1, 208,512 bytes) is a minimal, setuid-root privilege dropper and sandbox launcher.

#### Disassembly Analysis of `main` (`0x100000718`):
```assembly
WindowServer`main:
0x100000718: pacibsp 
0x10000071c: stp    x20, x19, [sp, #-0x20]!
0x100000720: stp    x29, x30, [sp, #0x10]
0x100000724: add    x29, sp, #0x10
0x100000728: mov    x19, x1                   ; x19 = argv
0x10000072c: mov    x20, x0                   ; x20 = argc

; Phase 1: Drop Effective Group ID to _windowserver (GID 88 / 0x58)
0x100000730: mov    w0, #0x58
0x100000734: bl     0x100000d2c               ; _setegid
0x100000738: cbnz   w0, 0x100000758           ; Assert: "setegid(WINDOWSERVER_GID) == 0"

; Phase 2: Drop Effective User ID to _windowserver (UID 88 / 0x58)
0x10000073c: mov    w0, #0x58
0x100000740: bl     0x100000d3c               ; _seteuid
0x100000744: cbnz   w0, 0x100000778           ; Assert: "seteuid(WINDOWSERVER_UID) == 0"

; Phase 3: Setup Directory Trees and Initialize Sandbox
0x100000748: bl     0x100000798               ; initialize_sandbox_and_directories()

; Phase 4: Transfer Execution to SkyLight Core
0x10000074c: mov    x0, x20                   ; argc
0x100000750: mov    x1, x19                   ; argv
0x100000754: bl     0x100000c0c               ; _SLXServer in SkyLight.framework
```

#### Directory Setup and Sandbox Initialization (`0x100000798`):
Before entering the compositor, WindowServer configures its sandbox jail:
1. Inspects `$HOME`. If unset, invokes `getpwuid(getuid())` and resolves home directory via `realpath$DARWIN_EXTSN`.
2. Registers Darwin user directory suffix: `_set_user_dir_suffix("WindowServer")`.
3. Resolves `TMPDIR` via `confstr(_CS_DARWIN_USER_TEMP_DIR, ...)` and creates directory with permissions `0700` (`_mkdir(..., 0x1c0)`).
4. Resolves `DARWIN_CACHE_DIR` via `confstr(_CS_DARWIN_USER_CACHE_DIR, ...)` and creates directory with `0700`.
5. Compiles and activates the macOS sandbox profile:
   ```c
   const char *params[] = {
       "HOME", resolved_home,
       "TMPDIR", resolved_tmpdir,
       "DARWIN_CACHE_DIR", resolved_cachedir,
       NULL
   };
   sandbox_init_with_parameters("com.apple.WindowServer", SANDBOX_NAMED, params, &error_msg);
   ```

---

### 2.2 `_SLXServer` Execution Lifecycle in `SkyLight.framework`

The true display server logic resides inside `SkyLight.framework` at `_SLXServer` (Virtual Address `0x18275a134` in the dyld shared cache).

#### 1. Command-Line Argument Processing
Disassembly from `0x18275a1a4` to `0x18275a284` reveals parsing for the following switches:
- `-debug`: Disables background daemonic behavior and forces verbose logging.
- `console`: Binds display session directly to the physical console.
- `-daemon`: Directs server to run as an independent background daemon.
- `-exit`: Exits immediately after `WSInitialize` (used by installer validation scripts).
- `-x`: Activates minimal X11/compatibility window server mode.
- `-virtual`: Directs WindowServer to initialize with virtual/headless display drivers.
- `-virtualonly`: Suppresses physical GPU framebuffer scanning; operates exclusively on virtual framebuffers.

#### 2. Self-Respawning Architecture (`posix_spawn`)
If invoked without `-daemon` or `console`, WindowServer constructs a modified argument vector appending `-daemon` and executes `posix_spawn` (`0x18275a5c0`–`0x18275a66c`) to daemonize cleanly before starting server services.

#### 3. Initialization Pipeline (`WSInitialize` at `0x182a6a8b4`):
1. **Thread Registration**: Names calling thread via `pthread_setname_np("ws_main_thread")`.
2. **Binary Logging**: Emits `SLSBinaryLogMarker("WindowServer starting (pid=%d)")`.
3. **Watchdog Activation**: Evaluates `WSWatchdogCheckRunning()`. If launchd watchdog is active, logs `"watchdog monitoring enabled, early initializing watchdog endpoint"` and calls `WSWatchdogActivate()`.
4. **Bootstrap Service Registration**:
   - Calls `CGXRootWindowServerPort()`: executes `bootstrap_check_in(bootstrap_port, "com.apple.windowserver", &sRootPort)`.
   - Calls `CGXActiveWindowServerPort()`: executes `bootstrap_check_in(bootstrap_port, "com.apple.windowserver.active", &sActivePort)`.
   - Registers port data handlers via `register_for_port_data_in_session()`.

#### 4. The Compositor Run Loop (`server_loop` at `0x18275a7d4`):
```assembly
SkyLight`server_loop:
0x18275a7e8: bl   get_notify_port
0x18275a804: bl   register_for_port_data_in_session
0x18275a808: bl   schedule_idle_timeout
0x18275a824: bl   SLSCurrentRealTime
0x18275a828: fmov d1, #30.00000000             ; 30-second initial update safety timeout
0x18275a82c: fadd d0, d0, d1
0x18275a848: bl   WSScheduleCallbackOnSession  ; Schedules startupEnableUpdateTimeout

; --- THE CORE COMPOSITOR LOOP ---
0x18275a854: mov.16b v0, v8                    ; Timeout float
0x18275a858: mov     w0, #0x0                  ; Flags
0x18275a85c: bl      0x182759964               ; CGXRunOneServicesPass
0x18275a860: b       0x18275a854               ; Infinite loop back to +128
```

#### 5. Structure of `CGXRunOneServicesPass` (`0x182759964`):
Inside `CGXRunOneServicesPass`, WindowServer executes a non-blocking or timed-waiting pass over its event and IPC channels:
1. **Timer Evaluation**: Calls `run_timer_pass(gIdleQueue)` to process expired animation and deferred layout timers.
2. **Main Queue Drainage**: Calls `run_timer_pass(gMainThreadQueue)` to dispatch queued server blocks.
3. **Event Ingestion**: Calls `CGXRunOneEventPass(0x18286baec)` to ingest raw HID events from `iohideventsystem`.
4. **Mach IPC Wait**: Calls `mach_msg_overwrite` on the global port set containing `sRootPort`, `sActivePort`, notify ports, and all active `CGXConnection` connection ports.
5. **Demuxer Dispatch**: Demuxes incoming messages to the appropriate subsystem routine.

#### 6. Clean Shutdown Architecture (`CGXPerformServerShutdown` at `0x18275a864`):
When the console user logs out or loginwindow closes:
1. `close_public_server_port()`: Invokes `WSRemoveAllPortDataHandlersForPort()` and `mach_port_mod_refs(..., MACH_PORT_RIGHT_RECEIVE, -1)` on `sActivePort` and `sRootPort`.
2. `post_notification(kCGSShutdownNotification /* 302 */)`: Broadcasts display server termination to registered observers.
3. `WSDisplayStreamCleanupSpatialConnectServer()`: Cleans up spatial/HMD pipelines.
4. `WSRequestPrebootUpdate()`: Syncs display arrangement NVRAM.
5. `WSSemaphoreFinishAll()`: Releases pending client fencing semaphores.
6. `WSDisplayManagerShutdown()`: Puts hardware display controllers into low-power reset.
7. `CGXCloseEventDriver()`: Closes `IOHIDEventSystemClient` handles.

---

## 3. Exhaustive Mach MIG Dispatch Table Catalog

Across `SkyLight.framework` and `Dock.app`, display management is divided into **7 Mach MIG Subsystems totaling 860 routines**.

### 3.1 MIG Demuxer Mechanics on LP64 / arm64e

In 64-bit Darwin environments, every MIG subsystem descriptor is laid out as:
```c
typedef struct routine_descriptor_64 {
    mig_impl_routine_t impl_routine;   /* +0x00 (8 bytes): C work function */
    mig_stub_routine_t stub_routine;   /* +0x08 (8 bytes): MIG unmarshalling wrapper */
    unsigned int       argc;           /* +0x10 (4 bytes): Word argument count */
    unsigned int       descr_count;    /* +0x14 (4 bytes): OOL / Port descriptor count */
    void              *arg_descr;      /* +0x18 (8 bytes): Metadata pointer */
    unsigned int       max_reply_msg;  /* +0x20 (4 bytes): Maximum reply payload size */
    unsigned int       padding;        /* +0x24 (4 bytes): 8-byte alignment padding */
} routine_descriptor_64_t;             /* Size = 40 bytes (0x28) */

typedef struct mig_subsystem_64 {
    mig_server_routine_t    server;    /* +0x00 (8 bytes): Demuxer function pointer */
    mach_msg_id_t           start;     /* +0x08 (4 bytes): Base message ID */
    mach_msg_id_t           end;       /* +0x0C (4 bytes): Maximum message ID + 1 */
    mach_msg_size_t         maxsize;   /* +0x10 (4 bytes): Maximum reply message size */
    vm_address_t            reserved;  /* +0x14 (8 bytes): Reserved / unused */
    routine_descriptor_64_t routine[1];/* +0x20 (40 bytes * routine_count) */
} mig_subsystem_64_t;
```

### 3.2 Master Subsystem Directory

| Subsystem Name | MIG Base ID | Routine Range | Count | Server Demuxer Symbol | Table Virtual Address | Primary Architectural Responsibility |
|---|---|---|---|---|---|---|
| **`_CGXCGXRendezvous_subsystem`** | `29000` | 29000–29041 | 42 | `CGXRendezvous_server_routine` (`0x182b1e008`) | `0x1e2224e38` | Server versioning, login sessions, console switching, and hardware display tokens |
| **`_CGXCGXServices_subsystem`** | `30000` | 30000–30647 | 648 | `CGXServices_server_routine` (`0x182b31bb4`) | `0x1e22267d0` | Universal Owner, window manipulation, transforms, spaces, and transaction commits |
| **`_CGXCGXWindowServer_subsystem`**| `32000` | 32000–32073 | 74 | `CGXWindowServer_server_routine` (`0x182b25a1c`) | `0x1e2225a70` | Connection handshake (`_XNewConnectionPort`), event taps, symbolic hotkeys, cursor |
| **`_WSXServicesRelocated_subsystem`**|`33000` | 33000–33028 | 29 | `ServicesRelocated_server_routine` (`0x182b21ecc`) | `0x1e22254e8` | Display reconfiguration, gamma curves, brightness, HDR, visual bell, and AirPlay |
| **`_WSXServerRelocated_subsystem`** | `34000` | 34000–34009 | 10 | `ServerRelocated_server_routine` (`0x182b2d088`) | `0x1e2226620` | GPU display accelerators, shared memory synchronization, and color transfer tables |
| **`_DDXCGXHMD_subsystem`** | `35000` | 35000–35004 | 5 | `CGXHMD_server_routine` (`0x182b1c508`) | `0x1e2224ce0` | Head-Mounted Display (HMD) / spatial computing presentation and refresh timing |
| **`com.apple.dock.server`** | `96500` | 96500–96551 | 52 | `dock_server_routine` (`0x1000af718`) | `0x1002bc698` | Dock tile management, icon bounce, window minimize/restore, and space bindings |
| **TOTAL** | — | — | **860** | — | — | **Complete WindowServer & Desktop Compositor IPC Surface** |

---

### 3.3 Detailed Breakdown of Core Subsystems

#### 1. Subsystem 29000: `_CGXCGXRendezvous_subsystem` (42 Routines)
- **Base ID**: 29000 | **End ID**: 29042 | **Max Reply Size**: 68 bytes
- **Key Routines**:
  - `29000 (_XGetCoreGraphicsServerVersion)`: Request size 32B, reply 60B. Returns protocol version (`kCGSVersion`), build string.
  - `29001 (_XCreateSession)`: Request size 48B, reply 40B. Allocates server-side login session structure.
  - `29002 (_XCreateSessionWithAuditSessionID)`: Request size 44B, reply 52B. Binds security audit session ID (ASID).
  - `29003 (_XCopySessionList)`: Request size 32B, reply 56B (Complex, 1 OOL descriptor). Returns array of active session IDs.
  - `29004 (_XSessionDeathWatchPort)`: Request size 36B, reply 40B. Registers dead-name notification port for session crash recovery.
  - `29007 (_XSwitchConsoleToSession)`: Request size 36B, reply 36B. Directs physical GPU display scanout to target session ID.
  - `29011 (_XSetSessionScreenLockWindow)`: Request size 36B, reply 36B. Designates loginwindow screen lock shield window ID (`SLSSessionIDSetScreenLockWindowID`).
  - `29021 (_XTBAcquire)`: Request size 40B, reply 40B. Framebuffer token acquisition for display hardware present queue.
  - `29026 (_XTBGetSurfaceForIndex)`: Request size 40B, reply 52B. Resolves IOSurface for display surface scanout.
  - `29035 (_XGetRealtimeConsoleDisplayDataShmemPort)`: Request size 32B, reply 40B (Complex, 1 Port descriptor). Returns Mach port for mapped display timing shared memory.
  - `29041 (_XGetServerPID)`: Request size 32B, reply 40B. Returns WindowServer daemon PID.

#### 2. Subsystem 30000: `_CGXCGXServices_subsystem` (648 Routines)
- **Base ID**: 30000 | **End ID**: 30648 | **Max Reply Size**: 73,824 bytes
- **Key Routines**:
  - `30000 (_XEventPing)`: Request 32B, reply 36B. Client-server keepalive ping.
  - `30001 (_XSetUniversalOwner)`: Request 32B, reply 36B. Evaluates `com.apple.private.skylight.universal-owner` and grants Bit 25 (`0x02000000`).
  - `30002 (_XSetOtherUniversalConnection)`: Request 36B, reply 36B (Asynchronous one-way message). Caller with Bit 25 delegates Bit 25 to target connection ID (`cid`). Zero security checks on target.
  - `30005 (_XTerminateWindow)`: Request 36B, reply 36B. Destroys window across process boundaries.
  - `30006 (_XMoveWindow)`: Request 52B, reply 36B. Repositions window surface to `(x, y)` (`CGPoint` 16B).
  - `30010 (_XOrderWindow)`: Request 44B, reply 36B. Orders window: `1 = Above`, `-1 = Below`, `0 = Out` relative to `relWid`.
  - `30012 (_XSetWindowLevel)`: Request 40B, reply 36B. Sets window layer level.
  - `30013 (_XGetWindowLevel)`: Request 36B, reply 40B. Queries window layer level.
  - `30014 (_XFindWindow)`: Request 64B, reply 52B. Server-side hit-testing at point `(x, y)` returning frontmost window ID.
  - `30033 (_XSetWindowTransform)`: Request 92B, reply 36B. Applies 2D affine transform matrix (`CGAffineTransform` 48B).
  - `30034 (_XGetWindowTransform)`: Request 36B, reply 64B. Queries active affine transform.
  - `30040 (_XSetWindowListSystemAlpha)`: Request 44B, reply 36B. Overrides system-level opacity multiplier (Universal Owner only).
  - `30041 (_XSetWindowListAlpha)`: Request 40B, reply 36B. Sets client-visible opacity.
  - `30064 (_XGetWindowSnappingRects2)`: Request 48B, reply 73,824B. Massive batch layout snapshot for desktop window snapping.
  - `30067 (_XGetWindowList)`: Request 44B, reply 4,136B. Batch query of all active on-screen window IDs.
  - `30310 (_XTransactionCommit)`: Request 56B (Complex, 1 OOL descriptor), reply 36B. Batch transaction commit.
  - `30324 (_XCopySpaces)`: Request 40B, reply 56B (Complex, 1 OOL descriptor). Enumerates all managed Spaces.
  - `30328 (_XSpaceCreate)`: Request 44B, reply 44B. Allocates new managed Space ID (64-bit uint64).
  - `30329 (_XSpaceDestroy)`: Request 40B, reply 36B. Destroys managed Space.
  - `30346 (_XSpaceSetTransform)`: Request 92B, reply 36B. Applies affine transform to all windows on target Space.
  - `30351 (_XSpaceSetFrontPSN)`: Request 44B, reply 36B. Sets active front application PSN for Space.
  - `30356 (_XCopyManagedDisplaySpaces)`: Request 36B, reply 56B (Complex, 1 OOL descriptor). Reads display-to-Space UUID mappings.
  - `30359 (_XManagedDisplaySetCurrentSpace)`: Request 48B, reply 36B. Triggers animated Space switch on display UUID.
  - `30374 (_XMoveWindowsToManagedSpace)`: Request 56B (Complex, 1 OOL descriptor), reply 36B. Migrates array of window IDs to target Space.
  - `30414 (_XSpaceCreateTile)`: Request 48B, reply 44B. Creates Stage Manager tile space.
  - `30429 (_XTransactionCommitAsync)`: Request 56B (Complex, 1 OOL descriptor), reply 36B. Asynchronous transaction commit buffer.
  - `30430 (_XTransactionCommitSync)`: Request 56B (Complex, 1 OOL descriptor), reply 44B (Reply ID 30530). Synchronous transaction commit waiting for VBlank commit seed.
  - `30443 (_XSpaceSetAlpha)`: Request 40B, reply 36B. Modulates Space cross-fade opacity.
  - `30474 (_XWindowQuery)`: Request 56B, reply 16,444B. High-performance window property query batch.
  - `30572 (_XGetWindowTransform3D)`: Request 36B, reply 100B. Queries 4x4 3D transform matrix (`CATransform3D` 128B).
  - `30645 (_XWindowRegisterForSystemGestures)`: Request 36B, reply 36B. Binds window for multi-touch gestures (Bit 27).

#### 3. Subsystem 32000: `_CGXCGXWindowServer_subsystem` (74 Routines)
- **Base ID**: 32000 | **End ID**: 32074 | **Max Reply Size**: 4,148 bytes
- **Key Routines**:
  - `32000 (_XNewConnectionPort)`: Request 1,068B (Complex, 2 Port descriptors), reply 48B (Complex, 1 Port descriptor). The foundational client handshake.
  - `32001 (_XConnectionGetPIDAndVersion)`: Request 36B, reply 44B. Queries client PID and SkyLight client version.
  - `32002 (_XGetLoginName)`: Request 32B, reply 300B. Returns console username string.
  - `32006 (_XGetEventShmem)`: Request 36B, reply 52B. Returns Mach shared memory port for input event scoreboard.
  - `32007 (_XGetRealtimeDisplayInfoShmem)`: Request 32B, reply 40B. Maps display timing shared memory.
  - `32011 (_XGetSymbolicHotKeyValue)`: Request 36B, reply 48B. Queries symbolic hotkey keycode and modifier mask.
  - `32012 (_XSetSymbolicHotKeyValue)`: Request 44B, reply 36B. Registers symbolic hotkey.
  - `32013 (_XIsSymbolicHotKeyEnabled)`: Request 36B, reply 40B. Checks if symbolic hotkey is active.
  - `32014 (_XSetSymbolicHotKeyEnabled)`: Request 40B, reply 36B. Enables/disables symbolic hotkey (e.g. disarming Mission Control).
  - `32015 (_XGetSymbolicHotKeyValuesAndStates)`: Request 32B, reply 4,148B. Batch enumerates all symbolic hotkeys.
  - `32016 (_XHideCursor)` / `32017 (_XShowCursor)`: Request 36B, reply 36B. Controls hardware cursor visibility.
  - `32028 (_XPlaceTap)`: Request 56B, reply 44B. Installs global system CGEvent tap (`SLSEventTapCreate`).
  - `32030 (_XReleaseEventTap)`: Request 36B, reply 36B. Removes event tap.
  - `32031 (_XEnableEventTap)`: Request 40B, reply 36B. Activates/deactivates tap.
  - `32036 (_XSetEventTapTimeout)`: Request 36B, reply 36B. Sets tap timeout (0 = immune to beachball disablement).
  - `32041 (_XCopyWindowDescriptionList)`: Request 76B (Complex, 1 OOL descriptor), reply 56B. Queries window metadata dictionary (`CGWindowListCopyWindowInfo`).
  - `32044 (_XWindowListCreateImageFromArray)`: Request 112B, reply 104B. Captures composite image for array of window IDs.
  - `32056 (_XConnectionsForPid)`: Request 36B, reply 4,136B. Returns connection IDs belonging to target PID.
  - `32063 (_XGetWindowServerTimebase)`: Request 32B, reply 44B. Queries WindowServer Mach timebase (host time and scale).

#### 4. Subsystem 33000: `_WSXServicesRelocated_subsystem` (29 Routines)
- **Base ID**: 33000 | **End ID**: 33029 | **Max Reply Size**: 56 bytes
- **Key Routines**:
  - `33000 (_XInitializeGamma)`: Resets display hardware gamma tables.
  - `33001 (_XSetDisplayRotation)`: Sets display orientation (0, 90, 180, 270 degrees).
  - `33003 (_XEnableAmbientDisplay)`: Enables True Tone ambient light adaptation.
  - `33007 (_XSetDisplayTransferByTable)`: Uploads discrete red/green/blue gamma tables.
  - `33008 (_XSetDisplayTransferByFormula)`: Uploads mathematical gamma curve formula parameters.
  - `33009 (_XCompleteDisplayConfiguration)`: Applies batched display reconfiguration atomically.
  - `33010 (_XDisplayVisualBell)`: Triggers system visual flash on display.
  - `33011 (_XSetDisplayBrightness)`: Controls hardware backlight brightness (`0.0` to `1.0`).
  - `33012 (_XGetDisplayBrightness)`: Queries hardware backlight brightness.
  - `33014 (_XEnableHDR)`: Enables Extended Dynamic Range (EDR) headroom.
  - `33019 (_XDisplayFade)`: Executes hardware black/white display fade animation.
  - `33021 (_XSetDisplayColorProfile)`: Binds ColorSync ICC display profile.
  - `33023 (_XDisplayGetRefreshTiming)`: Queries hardware ProMotion refresh rate (e.g. 120Hz).
  - `33024 (_XAirDisplayOnline)` / `33025 (_XAirDisplayOffline)`: Manages virtual AirPlay / Sidecar displays.

#### 5. Subsystem 34000: `_WSXServerRelocated_subsystem` (10 Routines)
- **Base ID**: 34000 | **End ID**: 34010 | **Max Reply Size**: 72 bytes
- **Key Routines**:
  - `34000 (_XGetSizeOfDisplayTransfer)`: Queries byte size of hardware gamma transfer table.
  - `34001 (_XGetDisplayTransferByTable)`: Reads active discrete gamma transfer table.
  - `34002 (_XGetDisplayTransferByFormula)`: Reads active gamma formula coefficients.
  - `34004 (_XServiceForDisplayNumber)`: Resolves `io_service_t` for display index.
  - `34005 (_XAcceleratorForDisplayNumber)`: Resolves `io_connect_t` to GPU accelerator engine.
  - `34006 (_XGetDisplayShmem)`: Maps GPU synchronization shared memory.
  - `34008 (_XAcceleratorForHMD)`: Resolves GPU accelerator for spatial display.

#### 6. Subsystem 35000: `_DDXCGXHMD_subsystem` (5 Routines)
- **Base ID**: 35000 | **End ID**: 35005 | **Max Reply Size**: 52 bytes
- **Key Routines**:
  - `35000 (_XHMDNextDrawable)`: Acquires next CAMetalDrawable for spatial display.
  - `35001 (_XHMDPresent)`: Commits spatial frame to display pipeline.
  - `35002 (_XHMDSetWorkInterval)`: Configures realtime audio/video work interval.
  - `35003 (_XHMDGetRefreshTiming)`: Queries spatial display refresh timestamp and duration.
  - `35004 (_XHMDWakeUp)`: Wakes up spatial compositor pipeline.

---

## 4. Security Architecture, Audit-Token Verification & `CGXConnection` Bitchecks

### 4.1 Kernel Audit-Trailer Mechanism

WindowServer enforces cross-process isolation through kernel-stamped audit trailers.
When receiving Mach messages on connection ports, WindowServer configures:
```c
mach_msg_option_t options = MACH_RCV_MSG |
    MACH_RCV_TRAILER_TYPE(MACH_MSG_TRAILER_FORMAT_0) |
    MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT);
```
The XNU kernel automatically appends a 52-byte `mach_msg_audit_trailer_t` containing `audit_token_t`:
```c
typedef struct {
    unsigned int val[8];
    // val[0] = auid       (Audit User ID)
    // val[1] = euid       (Effective User ID)
    // val[2] = egid       (Effective Group ID)
    // val[3] = ruid       (Real User ID)
    // val[4] = rgid       (Real Group ID)
    // val[5] = pid        (Process ID)
    // val[6] = asid       (Audit Session ID)
    // val[7] = pidversion (Process Generation Number)
} audit_token_t;
```
The pointer to the active message trailer is maintained in global `_sCurrentTrailer`. In `caller_holds_entitlement` (`0x1828d5080`), WindowServer verifies `trailer->msgh_trailer_size >= 0x34` (52 bytes), copies `audit_token_t`, and evaluates:
```c
SecTaskRef task = SecTaskCreateWithAuditToken(kCFAllocatorDefault, token);
CFTypeRef val = SecTaskCopyValueForEntitlement(task, CFSTR(entitlement_string), NULL);
bool granted = (val == kCFBooleanTrue);
```

---

### 4.2 Decompiled `CGXConnection` Capability Bitfields

Reverse engineering of `_CGXNewConnectionPort` (`0x1828d3c30`), `_ConnectionCheckUniversalOwnerAccess` (`0x182866934`), and `_XSetUniversalOwner` (`0x182b31c2c`) uncovers the two distinct capability bitfields stored on each `CGXConnection` record:

```
+-----------------------------------------------------------------------------------------------+
|                                  CGXConnection Memory Layout                                  |
+-----------------------------------------------------------------------------------------------+
| Offset +0x00: mach_port_t connection_port;                                                    |
| Offset +0x04: int32_t     connection_id; (cid)                                                |
| Offset +0x50: pid_t       client_pid;                                                         |
| ...                                                                                           |
| Offset +0x88: uint32_t    flags;         <--- Primary Security & Ownership Bitmask            |
| ...                                                                                           |
| Offset +0x258: uint16_t   subsystem_mask;                                                     |
| Offset +0x2e0: uint16_t   capabilities;  <--- Fine-Grained Delegated Rights                   |
+-----------------------------------------------------------------------------------------------+
```

#### 1. Authoritative Bitmask for `CGXConnection->flags` (Offset `+0x88`):
- **Bit 21 (`0x00200000`)**: Standard trusted client connection right.
- **Bit 25 (`0x02000000`)**: **Universal Owner**. Conferred by `com.apple.private.skylight.universal-owner`. Bypasses `connection_holds_rights_on_window`. Authorizes arbitrary cross-process geometry mutation, system layer leveling, and workspace reassociation.
- **Bit 26 (`0x04000000`)**: **Window Manager**. Conferred by `com.apple.private.skylight.windowmanager`. Authorizes Stage Manager tile allocation (`SLSSpaceCreateTile`).
- **Bit 27 (`0x08000000`)**: **System Gestures**. Conferred by `com.apple.private.SkyLight.systemgestures`. Authorizes high-priority trackpad gesture capture (`SLSWindowRegisterForSystemGestures`).
- **Bit 28 (`0x10000000`)**: **Direct Screen Capture**. Conferred by `com.apple.private.SkyLight.screencapturedirect`. Authorizes silent `IOSurface` window capture without TCC prompts.
- **Bit 29 (`0x20000000`)**: **Virtual Display**. Conferred by `com.apple.private.SkyLight.virtualdisplay`. Authorizes software display instantiation.

#### 2. Authoritative Bitmask for `CGXConnection->capabilities` (Offset `+0x2e0`):
Disassembly of `_CGXNewConnectionPort` (`0x1828d3c50`–`0x1828d3d20`) reveals that during connection initialization, WindowServer evaluates 5 specific entitlements and persists them in `capabilities` at `+0x2e0`:
- **Bit 3 (`0x0008`)**: Set if caller holds `com.apple.private.skylight.expanse`.
- **Bit 4 (`0x0010`)**: Set if caller holds `com.apple.private.skylight.windowmanager`.
- **Bit 5 (`0x0020`)**: Set if caller holds `com.apple.private.skylight.capturegroupmodifier`.
- **Bit 6 (`0x0040`)**: Set if caller holds `com.apple.private.skylight.statusbar` OR `com.apple.private.notificationcenter`.

---

### 4.3 Disassembly of `connection_holds_rights_on_window` (`0x182865c08`)

```assembly
SkyLight`connection_holds_rights_on_window:
; Args: x0 = CGXConnection *caller_conn, x1 = action_flags, x2 = CGXWindow *target_window, x4 = options
0x182865c28: cbz    x22, 0x182865c64          ; Return 0 if conn == NULL
0x182865c30: cbz    x2, 0x182865c64           ; Return 0 if window == NULL
0x182865c34: ldrb   w8, [x20, #0x966]
0x182865c38: tbnz   w8, #0x2, 0x182865c60     ; If window marked immutable, reject

; Fast-Path 1: Check Universal Ownership
0x182865c48: mov    x0, x22                   ; caller_conn
0x182865c4c: mov    x1, x4                    ; options
0x182865c50: bl     0x182866934               ; _ConnectionCheckUniversalOwnerAccess
0x182865c54: tbz    w0, #0x0, 0x182865c78     ; If bit 25 asserted ->
0x182865c58: mov    w0, #0x1                  ; RETURN 1 (Access Granted)
0x182865c5c: b      0x182865c64
```

#### Disassembly of `_ConnectionCheckUniversalOwnerAccess` (`0x182866934`):
```assembly
SkyLight`_ConnectionCheckUniversalOwnerAccess:
0x182866934: tbz    w1, #0x0, 0x182866948     ; If options & 1 == 0, check secondary capabilities
0x182866938: ldr    w8, [x0, #0x88]           ; Load CGXConnection->flags (+0x88)
0x18286693c: tbz    w8, #0x19, 0x182866948    ; 0x19 = 25! Test bit 25 (0x02000000)
0x182866940: mov    w0, #0x1                  ; RETURN 1 (Universal Owner Verified)
0x182866944: ret    

; Secondary Capability Evaluation
0x182866948: ldrh   w8, [x0, #0x2e0]          ; Load CGXConnection->capabilities (+0x2e0)
0x18286694c: and    w9, w8, #0x20             ; Bit 5 (capturegroupmodifier)
0x182866950: and    w8, w8, w1
0x182866954: lsr    w10, w1, #6
0x182866958: ubfx   w11, w8, #3, #1           ; Bit 3 (expanse)
0x18286695c: and    w8, w8, #0x10             ; Bit 4 (windowmanager)
0x182866960: orr    w8, w11, w8, lsr #4
0x182866964: and    w9, w10, w9, lsr #5
0x182866968: orr    w0, w8, w9
0x18286696c: ret    
```

---

### 4.4 Primary Registration (MIG 30001) vs Auxiliary Delegation (MIG 30002)

Disassembly of `_XSetUniversalOwner` (`0x182b31c2c`) and `_XSetOtherUniversalConnection` (`0x182b31f68`) establishes the dual-barrier claim vs delegation mechanism:

```
+------------------------------------------------------------------------------------------------+
|                                    MIG 30001 vs MIG 30002                                      |
+------------------------------------------------------------------------------------------------+
| Feature              | MIG 30001 (_XSetUniversalOwner)    | MIG 30002 (_XSetOtherUniversalConn)|
+----------------------+------------------------------------+------------------------------------+
| Direction            | Client -> Server (Synchronous RPC) | Client -> Server (One-Way Async)   |
| Remote Port          | Connection Port                    | Connection Port                    |
| Entitlement Checked  | com.apple.private.skylight.        | NONE on caller or target!          |
|                      | universal-owner                    | Caller must already hold Bit 25    |
| Target CID           | Self (Caller CID)                  | Any arbitrary 32-bit CID           |
| Exclusivity Gating   | YES: _sUniversalOwnerConnID == 0   | NO: Unlimited delegated connections|
| Internal Mutation    | flags |= 0x02000000 on caller      | flags |= 0x02000000 on target      |
| Return Status        | 0 (Success), 1002 (Unentitled),    | Asynchronous; no reply message     |
|                      | 1000 (Already claimed)             |                                    |
+------------------------------------------------------------------------------------------------+
```

#### Disassembly Proof of Delegation (`_XSetOtherUniversalConnection` at `0x182b31f68`):
```assembly
; Extract caller connection and target CID
0x182b31fa0: mov    x0, x8
0x182b31fa4: bl     CGXConnectionForPort      ; x21 = caller_conn
0x182b31fac: mov    x0, x20                   ; target_cid
0x182b31fb0: bl     CGXConnectionForConnectionID ; x0 = target_conn

; Verify caller holds Bit 25 (checks bit 1 of byte 0x8b)
0x182b31fb4: ldrb   w8, [x21, #0x8b]          ; 0x88 + 3 = 0x8b (Bit 25 is bit 1 of byte 3)
0x182b31fb8: tbz    w8, #0x1, 0x182b3207c     ; If caller lacks bit 25 -> bail silently

; Unconditional Bit 25 Assert on Target Connection
0x182b31fc4: ldr    w8, [x22, #0x88]          ; Load target_conn->flags
0x182b31fc8: orr    w8, w8, #0x2000000        ; Assert Bit 25 (0x02000000)
0x182b31fcc: str    w8, [x22, #0x88]          ; Persist on target_conn!
```

---

## 5. Connection Registration, Session Management & Bootstrap Topology

### 5.1 Launchd Job Topology (`com.apple.WindowServer.plist`)

WindowServer registers **10 distinct Mach services** in the system bootstrap namespace:
1. `com.apple.windowserver`: Public rendezvous endpoint available during early system boot.
2. `com.apple.windowserver.active`: Session-bound active endpoint (`HideUntilCheckIn = true`).
3. `com.apple.windowserver.watchdog`: Watchdog monitoring channel.
4. `com.apple.CARenderServer`: CoreAnimation render server IPC endpoint.
5. `com.apple.CoreDisplay.master`: Display controller master arbitration channel.
6. `com.apple.CoreDisplay.Notification`: Asynchronous display reconfiguration events (`ResetAtClose = true`).
7. `com.apple.VirtualDisplay`: Virtual/headless display creation channel.
8. `com.apple.SpatialConnect.host`: HMD / Apple Vision Pro spatial connection host.
9. `com.apple.iohideventsystem`: Low-level HID event ingestion stream (`ResetAtClose = true`).
10. `com.apple.backboard.hid-services.xpc`: BackBoard HID integration endpoint (`_ExperimentalNonLaunching = true`).

---

### 5.2 The Two-Phase Client Connection Handshake (`_XNewConnectionPort`, MIG 32000)

```
Client Process                                                    WindowServer
      |                                                                 |
      | 1. bootstrap_look_up("com.apple.windowserver.active")           |
      |---------------------------------------------------------------->|
      |    Returns server_port (send right)                             |
      |                                                                 |
      | 2. mach_port_allocate(receive_port, &event_port)                |
      |    mach_port_allocate(receive_port, &death_port)                |
      |                                                                 |
      | 3. MIG 32000: CGXNewConnectionRequest                           |
      |    - event_port (MACH_MSG_TYPE_MAKE_SEND)                       |
      |    - death_port (MACH_MSG_TYPE_MAKE_SEND)                       |
      |    - client_pid, bundle_id                                      |
      |---------------------------------------------------------------->|
      |                                                                 |
      |                             4. Server allocates CGXConnection   |
      |                                Generates 32-bit CID             |
      |                                Allocates connection_port pair   |
      |                                Binds dead-name notification     |
      |                                Maps CGSScoreboard shared memory |
      |                                Evaluates 5 connection bitmasks  |
      |                                                                 |
      | 5. MIG 32000: CGXNewConnectionReply                             |
      |    - connection_port (MACH_MSG_TYPE_MOVE_SEND)                  |
      |    - allocated CID (uint32_t)                                   |
      |    - status = KERN_SUCCESS (0)                                  |
      |<----------------------------------------------------------------|
      |                                                                 |
      | 6. Client maps Scoreboard & begins issuing MIG 30000 / 30429    |
```

---

## 6. Repository Gap Analysis & Standalone Replacement Blueprint

### 6.1 Audit of Existing Repository State

| Domain | Current Repository Artifacts | Discovered Deficits / Gaps | Impact on Standalone Replacement |
|---|---|---|---|
| **Reverse Engineering Documentation** | `docs/01_windowserver/` (12 files), `docs/02_mach_ipc/` (7 files), `docs/COMPONENT_PARITY_MAP.md` | Complete tables exist for routine IDs, but lack field-by-field byte offset and type definitions for ~750 routines. | High: Developers must consult disassembly to serialize non-standard messages. |
| **C Interface Headers** | `Sources/OmniBridge/include/OmniBridge_MachMIG.h` (938 lines), `OmniBridge_SkyLightTransactions.h` (215 lines) | Contains 54 request structs and 15 reply structs. 41 are for Dock 96500. Only ~13 are for WindowServer routines. 795 routines lack compilable C structures. | Critical: OmniBlack cannot natively serialize raw MIG messages without C struct declarations. |
| **MIG `.defs` Files** | ZERO `.defs` files anywhere in repository (`find_by_name` returned 0 matches). | No MIG interface definition files exist to compile client/server stubs with `/usr/bin/mig`. | Critical: Cannot generate clean-room C demuxers or stubs using Apple's official tooling. |
| **Runtime Probes** | `scripts/probes/` (19 files: `trace_mach_ipc.d`, `ws_probe.py`, `lldb_dump_mig.py`, `mach_interposer.c`) | Probes exist for transactions and tracing, but NO automated probe exists to empirically validate message structures and ABI layouts across all 6 subsystems against live WindowServer. | Moderate: Manual verification required for untested message IDs. |

---

### 6.2 The Minimal MIG Subsystem Requirements for a Standalone Compositor Replacement

To replace Apple's WindowServer with a 100% standalone compositor in OmniBlack capable of hosting native AppKit, SwiftUI, WebKit, and Electron applications without code injection, OmniBlack must implement a Mach message responder satisfying the following **core operational subset**:

```
+----------------------------------------------------------------------------------------------------+
|                      Minimal Standalone Compositor MIG Implementation Subset                       |
+----------------------------------------------------------------------------------------------------+
| MsgID | Routine Name                    | Role in Standalone Compositor Replacement                |
+-------+---------------------------------+----------------------------------------------------------+
| 32000 | _XNewConnectionPort             | Handshakes client, assigns CID, returns connection port. |
| 32001 | _XConnectionGetPIDAndVersion    | Returns server protocol version to client.               |
| 32006 | _XGetEventShmem                 | Maps input event scoreboard buffer to client.            |
| 32007 | _XGetRealtimeDisplayInfoShmem   | Maps display timing information shared memory.           |
| 32063 | _XGetWindowServerTimebase       | Returns Mach absolute timebase scale factors.            |
| 30000 | _XEventPing                     | Responds to client connection keepalive pings.           |
| 30001 | _XSetUniversalOwner             | Acknowledges universal owner claim from system agents.   |
| 30006 | _XMoveWindow                    | Repositions window geometry in compositor scene graph.   |
| 30010 | _XOrderWindow                   | Updates z-order hierarchy of window surfaces.            |
| 30012 | _XSetWindowLevel                | Assigns layer level tier to window.                      |
| 30013 | _XGetWindowLevel                | Returns layer level tier.                                |
| 30014 | _XFindWindow                    | Returns frontmost window ID under cursor coordinates.    |
| 30033 | _XSetWindowTransform            | Stores 2D affine transform matrix for window.            |
| 30034 | _XGetWindowTransform            | Returns active 2D affine transform matrix.               |
| 30040 | _XSetWindowListSystemAlpha      | Applies global opacity multiplier.                       |
| 30041 | _XSetWindowListAlpha            | Applies client-requested opacity.                        |
| 30048 | _XSetWindowProperty             | Associates arbitrary property dictionary with window.    |
| 30067 | _XGetWindowList                 | Enumerates active window IDs to client queries.          |
| 30310 | _XTransactionCommit             | Synchronous batch transaction commit stream handler.     |
| 30324 | _XCopySpaces                    | Returns active virtual spaces list.                      |
| 30328 | _XSpaceCreate                   | Creates virtual space ID.                                |
| 30356 | _XCopyManagedDisplaySpaces      | Returns display-to-space configuration dictionary.       |
| 30374 | _XMoveWindowsToManagedSpace     | Reassociates windows with target virtual space.          |
| 30429 | _XTransactionCommitAsync        | The master compositor transaction pipeline: unmarshals   |
|       |                                 | opcodes 0x01–0x8E, applies scene mutations atomically.   |
| 30430 | _XTransactionCommitSync         | Synchronous transaction commit with VBlank seed ack.     |
| 30474 | _XWindowQuery                   | Answers bulk property queries from AppKit.               |
| 32028 | _XPlaceTap                      | Registers CGEvent tap for hotkey/event interceptors.     |
| 32041 | _XCopyWindowDescriptionList     | Answers CGWindowListCopyWindowInfo queries.              |
+-------+---------------------------------+----------------------------------------------------------+
```

---

### 6.3 Actionable Engineering Roadmap for R1 & R6 Completion

1. **Header Expansion (`Sources/OmniBridge/include/OmniBridge_MachMIG.h`)**:
   - Expand C message structs from the current 54 structs to cover the 30 core WindowServer routines specified above.
   - Add exact struct definitions for `CGXGetCoreGraphicsServerVersionRequest/Reply` (29000), `CGXGetServerPIDRequest/Reply` (29041), `CGXEventPingRequest/Reply` (30000), `CGXGetWindowTransformRequest/Reply` (30034), `CGXGetWindowServerTimebaseRequest/Reply` (32063), and `CGXTransactionCommitRequest` (30310).
2. **Authoritative Clean-Room MIG Definitions (`MIG/*.defs`)**:
   - Establish a dedicated `MIG/` directory containing formal `.defs` files:
     * `CGXRendezvous.defs`
     * `CGXServices.defs`
     * `CGXWindowServer.defs`
     * `WSXServicesRelocated.defs`
     * `WSXServerRelocated.defs`
     * `DDXCGXHMD.defs`
     * `DockServer.defs`
   - These files can be compiled with `/usr/bin/mig` to generate standard Mach C client/server stubs.
3. **Automated ABI Layout and Non-Destructive Live Probing Suite (`scripts/probes/test_mig_abi.swift`)**:
   - Implement a Swift 6 / C test harness that uses `assert(sizeof(...) == expected)` and sends non-destructive Mach messages (MsgIDs 29000, 29041, 30000, 32001, 32063, 33023) against live WindowServer (PID 621), empirically proving 100% binary wire fidelity without risk of session destabilization.

---

## 7. Master Disassembly Cross-Reference Index

| Symbol Name | Binary / Target | Virtual Address | Slide / File Offset | Role & Significance |
|---|---|---|---|---|
| `main` | `WindowServer` | `0x100000718` | `0x718` | Privilege dropping (`setegid(88)/seteuid(88)`), sandbox init, `_SLXServer` invocation |
| `initialize_sandbox_and_dirs` | `WindowServer` | `0x100000798` | `0x798` | `confstr` user directory setup and `sandbox_init_with_parameters` |
| `_SLXServer` | `SkyLight` | `0x18275a134` | Offset `0x75a134` | Core display server daemon entrypoint in SkyLight framework |
| `WSInitialize` | `SkyLight` | `0x182a6a8b4` | Offset `0xa6a8b4` | Thread setup, watchdog activation, and bootstrap check-in |
| `CGXRootWindowServerPort` | `SkyLight` | `0x1828d27f0` | Offset `0x8d27f0` | `bootstrap_check_in("com.apple.windowserver", &sRootPort)` |
| `CGXActiveWindowServerPort`| `SkyLight` | `0x1828d2a14` | Offset `0x8d2a14` | `bootstrap_check_in("com.apple.windowserver.active", &sActivePort)` |
| `server_loop` | `SkyLight` | `0x18275a7d4` | Offset `0x75a7d4` | Main display server loop executing `CGXRunOneServicesPass` |
| `CGXRunOneServicesPass` | `SkyLight` | `0x182759964` | Offset `0x759964` | Ingests events, processes timers, and waits on Mach message port sets |
| `CGXPerformServerShutdown` | `SkyLight` | `0x18275a864` | Offset `0x75a864` | Clean display server termination and port deregistration |
| `_CGXNewConnectionPort` | `SkyLight` | `0x1828d3c30` | Offset `0x8d3c30` | Handshake routine; evaluates 5 connection capabilities at `+0x2e0` |
| `_ConnectionCheckUniversalOwnerAccess` | `SkyLight` | `0x182866934` | Offset `0x866934` | Evaluates Bit 25 (`0x02000000`) of `CGXConnection->flags` at offset `+0x88` |
| `connection_holds_rights_on_window` | `SkyLight` | `0x182865c08` | Offset `0x865c08` | Universal Owner fast-path gating before permitting window mutations |
| `_XSetUniversalOwner` | `SkyLight` | `0x182b31c2c` | Offset `0xb31c2c` | MIG 30001: Verifies audit token entitlement and sets Bit 25 |
| `_XSetOtherUniversalConnection` | `SkyLight` | `0x182b31f68` | Offset `0xb31f68` | MIG 30002: Caller with Bit 25 delegates Bit 25 to target CID |
| `CGXRendezvous_server_routine` | `SkyLight` | `0x182b1e008` | Offset `0xb1e008` | Demuxer for Subsystem 29000 (42 routines) |
| `CGXServices_server_routine` | `SkyLight` | `0x182b31bb4` | Offset `0xb31bb4` | Demuxer for Subsystem 30000 (648 routines) |
| `CGXWindowServer_server_routine`| `SkyLight` | `0x182b25a1c` | Offset `0xb25a1c` | Demuxer for Subsystem 32000 (74 routines) |
| `ServicesRelocated_server_routine`| `SkyLight` | `0x182b21ecc` | Offset `0xb21ecc` | Demuxer for Subsystem 33000 (29 routines) |
| `ServerRelocated_server_routine` | `SkyLight` | `0x182b2d088` | Offset `0xb2d088` | Demuxer for Subsystem 34000 (10 routines) |
| `CGXHMD_server_routine` | `SkyLight` | `0x182b1c508` | Offset `0xb1c508` | Demuxer for Subsystem 35000 (5 routines) |
| `dock_server_routine` | `Dock.app` | `0x1000af718` | Offset `0xaf718` | Demuxer for Subsystem 96500 (52 routines) |
