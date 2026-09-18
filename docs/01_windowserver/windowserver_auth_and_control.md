# Reverse-Engineering Specification: WindowServer Authentication & Control Mechanics in macOS Dock

This document details the reverse-engineered mechanisms by which macOS `Dock.app` (`/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`) and the private `SkyLight.framework` interact with, authenticate against, and exercise control over the macOS display server (**WindowServer**).

---

## 1. Connection Bootstrap & Handshake Architecture

### 1.1 Bootstrap Discovery
When `Dock.app` initializes its GUI runtime:
1. It queries `launchd` via `bootstrap_look_up(bootstrap_port, "com.apple.windowserver.active", &server_port)`.
2. The service `com.apple.windowserver.active` is published by `WindowServer` in `/System/Library/LaunchDaemons/com.apple.WindowServer.plist` with `<key>HideUntilCheckIn</key><true/>`.
3. If connecting during early boot before the active login session is established, it falls back to `com.apple.windowserver`.

### 1.2 MIG Connection Handshake (`NewConnectionPort`)
1. Dock allocates a Mach receive port for asynchronous event notifications:
   ```c
   mach_port_t event_port;
   mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &event_port);
   ```
2. Dock constructs a Mach MIG request message directed to `server_port` using routine `NewConnectionPort`:
   - Routine ID: `0x1500` (Subsystem `CGXWindowServer`).
   - Dispatched in WindowServer via `_CGXWindowServer_server_routine` -> `__XNewConnectionPort` -> `__CGXNewConnectionPort`.
3. WindowServer creates a server-side `CGXConnection` object:
   - Assigns a unique 32-bit Connection ID (`cid`, e.g., `0x00203873`).
   - Creates a dedicated bidirectional Mach port pair (`connection_port`).
   - Maps shared memory buffers (`CGSScoreboard`, timing shmem).
4. WindowServer sets up dead-name monitoring on Dock's port (`mach_port_request_notification` for `MACH_NOTIFY_DEAD_NAME`). When Dock exits or crashes, WindowServer automatically tears down its windows and releases resources via `_CGXRemoveConnectionDeathNotification`.

---

## 2. Authentication & Entitlement Validation Internals

### 2.1 Kernel-Stamped Audit Token Extraction
WindowServer does NOT trust any credentials passed in the message body. Instead, it extracts the caller's identity directly from the XNU kernel Mach message trailer:
1. When receiving Mach messages on the connection port, WindowServer specifies:
   `MACH_RCV_TRAILER_TYPE(MACH_MSG_TRAILER_FORMAT_0) | MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT)`.
2. The XNU kernel appends a 32-byte `mach_msg_audit_trailer_t` containing `audit_token_t`:
   ```c
   typedef struct {
       unsigned int val[8]; // [0]=auid, [1]=euid, [2]=egid, [3]=ruid, [4]=rgid, [5]=pid, [6]=asid, [7]=pidversion
   } audit_token_t;
   ```
3. Inside `SkyLight` server handlers:
   - The active message trailer pointer is stored in global `_sCurrentTrailer`.
   - Function `_CGXGetLastMessageCredentials()` returns the pointer to `_sCurrentTrailer->msgh_audit`.
   - The token is also cached on the `CGXConnection` record via `_WSConnectionGetMostRecentAuditToken(conn)`.

### 2.2 Entitlement Evaluation Routine (`_audit_token_has_entitlement`)
Disassembly of `_caller_has_entitlement` at `0x1872B368C` reveals the exact validation pipeline:
```assembly
0x1872B36B4   ldr      x8, [x8, #0x2a0]     ; _sCurrentTrailer
0x1872B36BC   ldr      w9, [x8, #0x4]       ; trailer size
0x1872B36C0   cmp      w9, #0x34            ; verify trailer has audit token
0x1872B36D4   ldur     q0, [x8, #0x14]      ; audit_token_t bytes 0..15
0x1872B36D8   ldur     q1, [x8, #0x24]      ; audit_token_t bytes 16..31
0x1872B36DC   stp      q0, q1, [sp]         ; copy audit token to stack
0x1872B36E4   mov      x0, #0x0             ; allocator = NULL
0x1872B36E8   bl       SecTaskCreateWithAuditToken ; query Security framework
0x1872B36F4   mov      x1, x19              ; x19 = CFStringRef entitlement
0x1872B36FC   bl       SecTaskCopyValueForEntitlement
0x1872B3708   ldr      x8, [x8]             ; _kCFBooleanTrue
0x1872B370C   cmp      x0, x8               ; value == kCFBooleanTrue?
0x1872B3710   cset     w19, eq              ; w19 = 1 if granted, 0 if denied
```

### 2.3 Fast-Path Credential Caching
To avoid expensive `SecTask` queries on every frame:
- WindowServer caches verified rights in `ProcessRecord` via `_WSAuditTokenHoldsCachedProcessRight`.
- The connection flags record bitmask properties:
  - `is_universal_owner` (from `com.apple.private.skylight.universal-owner`)
  - `is_window_manager` (from `com.apple.private.windowmanager`)
  - `direct_screen_capture_allowed` (from `com.apple.private.SkyLight.screencapturedirect`)
  - `system_gestures_allowed` (from `com.apple.private.SkyLight.systemgestures`)

---

## 3. Universal Owner Registration & Control Capabilities

### 3.1 Claiming Universal Ownership (`_SLSSetUniversalOwner`)
After establishing the connection, Dock calls `_SLSSetUniversalOwner(cid)`:
- MIG Routine ID: `0x1513` (5395).
- WindowServer verifies that the caller's audit token holds `com.apple.private.skylight.universal-owner`.
- If granted, WindowServer updates its global state:
  ```c
  _sUniversalOwnerConnectionID = cid;
  _sUniversalOwnerPID = pid;
  ```
- If an unentitled process attempts to call `_SLSSetUniversalOwner`, WindowServer rejects the request with `kCGErrorCannotComplete` (error `1003`) or `kCGErrorIllegalArgument` (error `1001`).

### 3.2 Universal Owner Capabilities
Once registered as Universal Owner:
1. **Global Window Manipulation**: Bypasses `CGSCurrentProcessOwnsConnectionID`. Can move, order, show, hide, and modify properties of *any* window across *all* applications.
2. **System Window Leveling**: Can assign windows to system levels (`SLSTransactionSetWindowSystemLevel`) above normal applications:
   - `kCGDesktopWindowLevel` (-2147483624)
   - `kCGDockWindowLevel` (20)
   - `kCGMainMenuWindowLevel` (24)
   - `kCGStatusWindowLevel` (25)
   - `kCGModalPanelWindowLevel` (8)
   - `kCGScreenSaverWindowLevel` (1000)
3. **Window Movement & Ordering Groups**:
   - `CGSAddWindowToWindowMovementGroup(cid, parentWID, childWID)`
   - `CGSAddWindowToWindowOrderingGroup(cid, parentWID, childWID)`
4. **Spaces & Managed Displays**:
   - Assigning windows to specific Spaces across other apps (`SLSTransactionAddWindowToSpaceAndRemoveFromSpaces`).
   - Triggering animated Space transitions (`SLSTransactionSetManagedDisplayCurrentSpace`).

---

## 4. System Gestures & Direct Screen Capture

### 4.1 System Gestures Interception
- **Entitlement**: `com.apple.private.SkyLight.systemgestures`.
- **API**: `SLSWindowRegisterForSystemGestures(cid, wid, gestureMask)`.
- Authorizes Dock's windows to receive trackpad gestures (edge swipes, pinch-to-Mission-Control, fluid app switching) before they reach user applications.

### 4.2 Direct Screen Capture Without TCC Prompts
- **Entitlement**: `com.apple.private.SkyLight.screencapturedirect`.
- **APIs**:
  - `CGSCaptureWindowsContentsToRectWithOptions(cid, windowList, rect, options, ...)`
  - `_WSCallerHasDirectScreenCaptureAllowed` (`0x187118858`)
- Bypasses `tccd` prompts (`kTCCServiceScreenCapture`) completely. Allows Mission Control and Dock to capture live window thumbnails silently in real time.
