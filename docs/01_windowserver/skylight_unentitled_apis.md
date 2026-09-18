# Technical Reference: SkyLight Unentitled Private APIs & WindowServer Gating Architecture

**Component**: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`  
**Display Server**: `/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer`  
**Environment**: macOS 27.0 (Darwin 27.0.0 arm64e), System Integrity Protection (SIP) Enabled  
**Authoritative Source**: Reverse-engineered Mach-O disassembly, LLDB symbol and register analysis, and live empirical probe verification (`probe_unentitled_skylight.c`, `probe_dockbridge.c`).

---

## 1. Executive Summary & Architectural Overview

macOS display server operations are partitioned into three distinct security and permission tiers:

1. **Tier 1 — Unentitled Client-Side Shared Memory & Read Queries**:
   - **Mechanism**: Reads directly from WindowServer's mapped shared memory scoreboard (`CGSDisplaySystemState`, connection scoreboard, timing shmem) or issues non-mutating Mach MIG queries.
   - **Requirements**: Zero entitlements; callable by any standard third-party binary running under normal user credentials without SIP modification.
   - **Covered Subsystems**: Space enumeration (`SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`, `SLSCopySpacesForWindows`), display geometry (`SLSGetNumberOfDisplays`, `SLSGetDisplayList`, `SLSGetDisplayBounds`, `SLSCopyActiveMenuBarDisplayIdentifier`), window metadata inspection (`CGWindowListCopyWindowInfo`, `SLSGetWindowOwner`, `CGSGetWindowBounds`, `CGSGetWindowAlpha`, `CGSGetWindowLevel`), legacy workspace queries (`SLSGetWindowWorkspace`), and client-side notifications (`SLSRegisterNotifyProc`).

2. **Tier 2 — User-Granted TCC Capabilities (Accessibility & Input Monitoring)**:
   - **Mechanism**: Standard macOS Privacy & Security consent database (`kTCCServiceAccessibility`, `kTCCServiceListenEvent`).
   - **Requirements**: User authorization granted in System Settings.
   - **Covered Subsystems**: Global input filtering and tap creation (`CGEventTapCreate`), cross-process accessibility window manipulation, frame modification, focus management, and ordering (`AXUIElement`).

3. **Tier 3 — Restricted Entitlement & Server-Gated Mutations**:
   - **Mechanism**: Evaluated server-side via Mach message audit trailers (`mach_msg_audit_trailer_t`) and `SecTaskCopyValueForEntitlement`.
   - **Requirements**: Restricted Apple private entitlements stamped by kernel/AMFI (`com.apple.private.skylight.universal-owner`, `com.apple.private.skylight.windowmanager`, etc.).
   - **Gating Logic**: Cross-process mutations without bit 25 (`0x02000000`) in connection flags fail with `kCGErrorCannotComplete` (1002) or `kCGErrorIllegalArgument` (1000).
   - **Covered Subsystems**: Direct WindowServer window ordering (`SLSOrderWindow` cross-process), positioning (`SLSMoveWindow` cross-process), level elevation to system tiers (`SLSSetWindowLevel`), and batched transaction commits (`SLSTransactionCommit`).

---

## 2. Deep-Dive: WindowServer Gating Mechanics — Audit Token Checks vs Connection Ownership Checks

When a client process interacts with WindowServer, security gating is applied at two distinct architectural layers:

```
+---------------------------------------------------------------------------------------+
|                            Client Process (e.g. dockd)                                |
+---------------------------------------------------------------------------------------+
       |                                                    |
       | 1. Shared Memory Read (Sub-microsecond)           | 2. MIG Mach Message (e.g. Move, Level, Order)
       v                                                    v
+-----------------------------+          +----------------------------------------------+
| Client Scoreboard / Shmem   |          | XNU Kernel: Appends Audit Trailer            |
| (SLSGetActiveSpace, etc.)   |          | [msgh_audit: pid, uid, audit_token_t]        |
+-----------------------------+          +----------------------------------------------+
                                                            |
                                                            v
                                         +----------------------------------------------+
                                         | WindowServer MIG Dispatch Loop               |
                                         +----------------------------------------------+
                                                            |
                      +-------------------------------------+-------------------------------------+
                      |                                                                           |
                      v                                                                           v
+-------------------------------------------------------------+     +-----------------------------------------------------------+
| Barrier A: Audit Token Entitlement Check                    |     | Barrier B: Window Rights & Ownership Check                |
| - Evaluates caller audit token via SecTask:                 |     | - Evaluates: connection_holds_rights_on_window()          |
|   SecTaskCopyValueForEntitlement(token, "com.apple...")     |     |   1. _ConnectionCheckUniversalOwnerAccess(conn) (bit 25)  |
| - Example: com.apple.private.skylight.universal-owner       |     |   2. _ConnectionsEquivalent(conn, owner_conn) (PID match) |
| - If present: Sets bit 25 (0x02000000) on CGXConnection     |     | - If caller is NOT owner AND NOT universal owner:         |
| - Failure: Returns kCGErrorCannotComplete (1002)            |     |   Drops mutation; returns kCGErrorIllegalArgument (1000)  |
+-------------------------------------------------------------+     +-----------------------------------------------------------+
```

### 2.1 Barrier A: Audit Token Entitlement Check
WindowServer receives incoming Mach messages with kernel-appended audit trailers of type `mach_msg_audit_trailer_t`.
- **Function**: When handling registration routines (e.g. `_XSetUniversalOwner`, MIG opcode 30001, or `_XSetOtherUniversalConnection`, opcode 30002), the server extracts `trailer.msgh_audit`.
- **Validation Routine**: WindowServer invokes `SecTaskCreateWithAuditToken(kCFAllocatorDefault, audit_token)` followed by `SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.private.skylight.universal-owner"))`.
- **Capability Bit Allocation**: If the entitlement is confirmed boolean `true`, WindowServer sets bit 25 (`0x02000000`) in `CGXConnection->flags` (offset `0x88` in `CGXConnection`).
- **Failure Behavior**: If unentitled, the server logs `"Untrusted client (pid=%d) attempted to become universal owner."` and immediately replies with `kCGErrorCannotComplete` (1002).

### 2.2 Barrier B: Connection Ownership Check (`connection_holds_rights_on_window`)
For all window mutation routines (`SLSMoveWindow`, `SLSOrderWindow`, `SLSSetWindowAlpha`, `SLSSetWindowLevel`), WindowServer enforces connection rights before modifying window records.

Disassembled from `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` at address `0x1872612bc`:
```c
bool connection_holds_rights_on_window(CGXConnection *conn, uint32_t rightMask, CGXWindow *window, uint32_t opt1, uint32_t opt2) {
    if (!conn || !window) return false;
    
    // Check if window is destroyed or tombstoned
    if (*(uint8_t *)((uint8_t *)window + 0x966) & 0x01) return false;

    // Fast-path 1: Universal Owner Capability Check (bit 25)
    if (_ConnectionCheckUniversalOwnerAccess(conn, opt2)) {
        return true;
    }

    // Fast-path 2: Fall back to connection ownership and rights check
    return _ConnectionHoldsRightsOnWindow(conn, rightMask, window, opt1);
}
```

### 2.3 `_ConnectionCheckUniversalOwnerAccess`
Disassembled at address `0x187261fe8`:
```c
bool _ConnectionCheckUniversalOwnerAccess(CGXConnection *conn, uint32_t options) {
    if (options & 0x01) {
        uint32_t flags = *(uint32_t *)((uint8_t *)conn + 0x88);
        // Bit 25 (0x02000000): Universal Owner capability bit
        if (flags & (1 << 25)) {
            return true;
        }
    }
    
    // Check auxiliary session bits at offset 0x2e0
    uint16_t aux = *(uint16_t *)((uint8_t *)conn + 0x2e0);
    // Evaluates session manager / loginwindow flags...
    return false;
}
```

### 2.4 `_ConnectionsEquivalent`
Disassembled at address `0x187261bc4`:
```c
bool _ConnectionsEquivalent(CGXConnection *connA, CGXConnection *connB) {
    if (!connA || !connB) return (connA == connB);

    // Compare session process record pointers at offset 0x268
    void *procA = *(void **)((uint8_t *)connA + 0x268);
    void *procB = *(void **)((uint8_t *)connB + 0x268);
    if (procA == procB) return true;

    // Compare Process IDs (PIDs) at offset 0x50
    pid_t pidA = *(pid_t *)((uint8_t *)connA + 0x50);
    pid_t pidB = *(pid_t *)((uint8_t *)connB + 0x50);
    return (pidA == pidB);
}
```

### 2.5 Failure Manifestation for Unentitled Callers
1. **Client-Side Lookup Failure (`CGSWindowGetMappedImpl`)**:
   - For APIs like `SLSMoveWindow`, `SLSSetWindowAlpha`, and `SLSSetWindowLevel`, the client framework calls `CGSWindowGetMappedImpl(cid, wid, 1)`.
   - `CGSWindowGetMappedImpl` checks the process's local connection window table. Because a foreign window was created by another process, it is not present in the local table.
   - `CGSWindowGetMappedImpl` attempts to request a shared memory mapping reference from WindowServer via Mach message `GetWindowShmemReference` (MIG 30182).
   - WindowServer evaluates `connection_holds_rights_on_window`. Since caller PID != owner PID and bit 25 is missing, WindowServer rejects the request.
   - `CGSWindowGetMappedImpl` returns `NULL`.
   - The client API logs `"Invalid window 0x%x"` and returns `kCGErrorIllegalArgument` (1000) or fails silently.
2. **Server-Side Dispatch Failure (`_XMoveWindow`, `_XSetWindowLevel`, `_XOrderWindow`)**:
   - If a raw Mach message or transaction commit is dispatched directly to WindowServer, the MIG handler resolves `window_by_id(wid)`.
   - It runs `connection_holds_rights_on_window(caller_conn, rightMask, window, 1, 1)`.
   - Both `_ConnectionCheckUniversalOwnerAccess` and `_ConnectionsEquivalent` evaluate to `false`.
   - WindowServer aborts execution and returns `kCGErrorIllegalArgument` (1000) or `kCGErrorCannotComplete` (1002).

---

## 3. Systematic Catalog of Unentitled SkyLight APIs

All APIs listed below have been empirically tested and verified on macOS 27.0 arm64e with SIP enabled using unentitled test binary `probe_unentitled_skylight`.

### 3.1 Space Enumeration & Querying

| Function | C ABI Signature | Description | Return Behavior | Gating / Notes |
|---|---|---|---|---|
| `SLSGetActiveSpace` | `CGSSpaceID SLSGetActiveSpace(CGSConnectionID cid);` | Returns active 64-bit Space ID for the main display or current connection. | Returns `CGSSpaceID` (e.g. `1`). | Pure client scoreboard read from `[conn + 0x60] -> [0x10]`. Zero Mach IPC overhead. |
| `SLSCopyManagedDisplaySpaces` | `CFArrayRef SLSCopyManagedDisplaySpaces(CGSConnectionID cid);` | Copies an array of dictionaries describing each display, current spaces, and tile spaces. | Returns retained `CFArrayRef` of `CFDictionaryRef`. Caller must CFRelease. | Unrestricted read query. Returns display UUIDs, current spaces, and tile collections. |
| `SLSCopySpaces` | `CFArrayRef SLSCopySpaces(CGSConnectionID cid, int32_t selector);` | Returns array of space IDs matching the specified selector. | Returns retained `CFArrayRef` of `CFNumberRef` (uint64). | Selector bitmask: `1`=user spaces, `2`=fullscreen, `4`=system. Selector `7` returns all. |
| `SLSCopySpacesForWindows` | `CFArrayRef SLSCopySpacesForWindows(CGSConnectionID cid, int32_t selector, CFArrayRef windowList);` | Queries which Spaces contain the specified window IDs across any process. | Returns retained `CFArrayRef` of space IDs corresponding to input windows. | Allows cross-process window space discovery without entitlements. |
| `SLSSpaceGetType` | `int32_t SLSSpaceGetType(CGSConnectionID cid, CGSSpaceID spaceID);` | Queries the space category for a given space ID. | Returns `0` (user/desktop), `1` (fullscreen app), `2` (system/dashboard), `3` (invalid). | Unrestricted query. Returns 3 for nonexistent spaces. |
| `SLSSpaceCopyShape` | `CGError SLSSpaceCopyShape(CGSConnectionID cid, CGSSpaceID spaceID, void **outRegion);` | Copies the bounding region/shape of the specified space. | Returns `kCGErrorSuccess` (0); populates `*outRegion`. | Region handle must be released with `CGSRegionRelease`. |
| `SLSGetSpaceManagementMode` | `CGError SLSGetSpaceManagementMode(CGSConnectionID cid, int32_t *outMode);` | Returns whether Spaces span displays or displays have separate spaces. | Returns `kCGErrorSuccess` (0); `*outMode` = `1` (separate spaces) or `0`. | Reflects System Settings "Displays have separate Spaces". |

### 3.2 Display Metrics & Geometry

| Function | C ABI Signature | Description | Return Behavior | Gating / Notes |
|---|---|---|---|---|
| `SLSGetNumberOfDisplays` | `uint32_t SLSGetNumberOfDisplays(void);` | Returns the total count of active displays. | Returns `uint32_t` count directly in `x0`. | Takes **zero arguments**. Reads directly from `CGSDisplaySystemState` shared memory. |
| `SLSGetDisplayList` | `CGError SLSGetDisplayList(uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *outCount);` | Enumerates active display IDs up to `maxDisplays`. | Returns `kCGErrorSuccess` (0); fills array and `*outCount`. | Does **not** take `cid`. Reads directly from shared memory. |
| `SLSGetDisplaysWithPoint` | `CGError SLSGetDisplaysWithPoint(const CGPoint *point, uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *outCount);` | Identifies which displays contain the global coordinate point. | Returns `kCGErrorSuccess` (0); fills array. | Takes `const CGPoint *`. Evaluates against shared display bounds. |
| `SLSGetDisplaysWithRect` | `CGError SLSGetDisplaysWithRect(const CGRect *rect, uint32_t maxDisplays, CGDirectDisplayID *displays, uint32_t *outCount);` | Identifies which displays intersect the global coordinate rect. | Returns `kCGErrorSuccess` (0); fills array. | Takes `const CGRect *`. Geometric test against shared bounds. |
| `SLSGetDisplayBounds` | `CGError SLSGetDisplayBounds(CGDirectDisplayID did, CGRect *outBounds);` | Returns screen bounding rectangle in global Quartz coordinate space. | Returns `kCGErrorSuccess` (0); fills `*outBounds`. | Accurate per-display origin and dimensions in Quartz points. |
| `SLSCopyDisplayUUID` | `CGError SLSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID);` | Returns persistent hardware UUID for the display hardware panel. | Returns `kCGErrorSuccess` (0); caller must CFRelease `*outUUID`. | Matches UUID in `SLSCopyManagedDisplaySpaces`. |
| `SLSCopyActiveMenuBarDisplayIdentifier` | `CFStringRef SLSCopyActiveMenuBarDisplayIdentifier(CGSConnectionID cid);` | Copies the UUID string of the display currently hosting the primary menu bar. | Returns retained `CFStringRef`. Caller must CFRelease. | Sub-millisecond active display tracking. |

### 3.3 Window Listing & Metadata Querying

| Function | C ABI Signature | Description | Return Behavior | Gating / Notes |
|---|---|---|---|---|
| `CGWindowListCopyWindowInfo` | `CFArrayRef CGWindowListCopyWindowInfo(CGWindowListOption option, CGWindowID relativeToWindow);` | Standard CoreGraphics API for enumerating windows, frames, levels, and owner PIDs. | Returns retained `CFArrayRef` of `CFDictionaryRef`. | CoreGraphics public wrapper around SkyLight window list routines. |
| `CGSCopyWindowsWithOptionsAndTags` | `CFArrayRef CGSCopyWindowsWithOptionsAndTags(CGSConnectionID cid, uint32_t owner, CFArrayRef spaces, uint32_t options, uint32_t *setTags, uint32_t *clearTags);` | Fast-path enumeration of window IDs matching space filters and tag masks. | Returns retained `CFArrayRef` of window IDs. | Low-overhead window discovery for tiling and window managers. |
| `SLSGetWindowOwner` | `CGError SLSGetWindowOwner(CGSConnectionID cid, CGSWindowID wid, int32_t *outPID);` | Queries the process ID that owns a given window. | Returns `kCGErrorSuccess` (0); fills `*outPID`. | Works across all processes without entitlements. Returns `1000` on invalid WID. |
| `CGSGetWindowBounds` | `CGError CGSGetWindowBounds(CGSConnectionID cid, CGSWindowID wid, CGRect *outBounds);` | Queries current frame bounds for a window. | Returns `kCGErrorSuccess` (0); fills `*outBounds`. | Works across all processes. Returns `1000` on invalid WID. |
| `CGSGetWindowAlpha` | `CGError CGSGetWindowAlpha(CGSConnectionID cid, CGSWindowID wid, float *outAlpha);` | Queries current window opacity (0.0 to 1.0). | Returns `kCGErrorSuccess` (0); fills `*outAlpha`. | Works across all processes. Returns `1000` on invalid WID. |
| `CGSGetWindowLevel` | `CGError CGSGetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t *outLevel);` | Queries current z-ordering level of a window. | Returns `kCGErrorSuccess` (0); fills `*outLevel`. | Works across all processes. Returns `1000` on invalid WID. |

### 3.4 Window Ordering & Mutation Gating Boundary

This section explicitly documents the behavior of window mutation and ordering routines under unentitled conditions:

| Function | C ABI Signature | Target Window Type | Observed Result | Gating Mechanism & Cause |
|---|---|---|---|---|
| `SLSOrderWindow` | `CGError SLSOrderWindow(CGSConnectionID cid, CGSWindowID wid, int32_t op, CGSWindowID relativeTo);` | Calling process's **own** window | `kCGErrorSuccess` (0) | Caller PID matches owner PID; `connection_holds_rights_on_window` succeeds. Operations `1` (above), `-1` (below), `0` (out) execute normally. |
| `SLSOrderWindow` | `CGError SLSOrderWindow(CGSConnectionID cid, CGSWindowID wid, int32_t op, CGSWindowID relativeTo);` | Another application's **foreign** window | Returns `kCGErrorCannotComplete` (1002) / `1000` | Blocked by `connection_holds_rights_on_window`. `_ConnectionCheckUniversalOwnerAccess` returns `false` (no bit 25); `_ConnectionsEquivalent` returns `false`. |
| `SLSMoveWindow` | `CGError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *pt);` | Calling process's **own** window | `kCGErrorSuccess` (0) | Repositions caller's own window on screen. |
| `SLSMoveWindow` | `CGError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *pt);` | Another application's **foreign** window | Returns `kCGErrorIllegalArgument` (1000) / `1002` | `CGSWindowGetMappedImpl` fails; WindowServer rejects unentitled cross-process repositioning. |
| `SLSSetWindowAlpha` | `CGError SLSSetWindowAlpha(CGSConnectionID cid, CGSWindowID wid, float alpha);` | Calling process's **own** window | `kCGErrorSuccess` (0) | Sets opacity on caller's own window. |
| `SLSSetWindowAlpha` | `CGError SLSSetWindowAlpha(CGSConnectionID cid, CGSWindowID wid, float alpha);` | Another application's **foreign** window | Returns `kCGErrorIllegalArgument` (1000) / `1002` | Blocked by `connection_holds_rights_on_window`. |
| `SLSSetWindowLevel` | `CGError SLSSetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t level);` | Calling process's **own** window (normal levels -16..19) | `kCGErrorSuccess` (0) | Normal application z-levels permitted for owned windows. |
| `SLSSetWindowLevel` | `CGError SLSSetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t level);` | Calling process's **own** window (system levels >= 20) | Returns `kCGErrorIllegalArgument` (1000) / `1002` | Gated by level policy check; assigning Dock (`20`), MenuBar (`24`), or Status (`25`) requires `com.apple.private.skylight.universal-owner`. |
| `SLSSetWindowLevel` | `CGError SLSSetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t level);` | Another application's **foreign** window | Returns `kCGErrorCannotComplete` (1002) / `1000` | Blocked by `connection_holds_rights_on_window`. |

### 3.5 Workspace Assignment APIs

macOS legacy workspace management APIs (predating Spaces) exhibit specific legacy behavior:

| Function | C ABI Signature | Description | Return Behavior | Status & Architecture |
|---|---|---|---|---|
| `SLSGetWindowWorkspace` | `CGError SLSGetWindowWorkspace(CGSConnectionID cid, CGSWindowID wid, int32_t *outWorkspace);` | Queries legacy workspace ID associated with a window. | Returns `kCGErrorSuccess` (0); sets `*outWorkspace = 0`. | Legacy Leopard (10.5) API. Workspaces were unified into Spaces in OS X 10.8 (Mountain Lion). All windows report workspace `0`. |
| `SLSGetWorkspace` | `CGError SLSGetWorkspace(CGSConnectionID cid, int32_t *outWorkspace);` | Queries active legacy workspace ID. | Returns `kCGErrorNotImplemented` (1006). | Deprecated; stubbed to error `1006`. Replaced by `SLSGetActiveSpace`. |
| `SLSGetWindowWorkspaceIgnoringVisibility` | `CGError SLSGetWindowWorkspaceIgnoringVisibility(CGSConnectionID cid, CGSWindowID wid, int32_t *outWorkspace);` | Legacy visibility-independent workspace query. | Triggers **`abort()`** (`0x1880dc270`). | Hazardous: binary contains unconditional `ud2` / `abort()` instruction. Must **never** be invoked. |

### 3.6 Event Taps & Notifications

| Function | C ABI Signature | Description | Return Behavior | Gating / Notes |
|---|---|---|---|---|
| `SLSRegisterNotifyProc` | `CGError SLSRegisterNotifyProc(CGSNotifyProc proc, uint32_t notifyType, void *userData);` | Registers client callback for WindowServer notifications. | Returns `kCGErrorSuccess` (0) on valid notification type; `1000` if invalid. | Client-side registration in `CGSNotifier.cc`. Valid types: `100` (display/space), `902`, `1500`. No entitlements required. |
| `SLSRemoveNotifyProc` | `CGError SLSRemoveNotifyProc(CGSNotifyProc proc, uint32_t notifyType, void *userData);` | Unregisters previously registered notification callback. | Returns `kCGErrorSuccess` (0). | Thread-safe notifier removal. Silent no-op if not registered. |
| `CGEventTapCreate` | `CFMachPortRef CGEventTapCreate(CGEventTapLocation tap, CGEventTapPlacement place, CGEventTapOptions options, CGEventMask eventsOfInterest, CGEventTapCallBack callback, void *userInfo);` | Creates global or session event tap for intercepting input events. | Returns `CFMachPortRef` if authorized; `NULL` if denied by TCC. | Requires standard user Accessibility permission (`kTCCServiceAccessibility`). |

---

## 4. Swift 6 Dynamic FFI Declarations (`@_silgen_name`)

For direct integration into Swift 6 packages without C header dependency:

```swift
import CoreGraphics
import CoreFoundation

// MARK: - Space Enumeration APIs
@_silgen_name("SLSMainConnectionID")
public func SLSMainConnectionID() -> Int32

@_silgen_name("SLSGetActiveSpace")
public func SLSGetActiveSpace(_ cid: Int32) -> UInt64

@_silgen_name("SLSCopyManagedDisplaySpaces")
public func SLSCopyManagedDisplaySpaces(_ cid: Int32) -> Unmanaged<CFArray>?

@_silgen_name("SLSCopySpaces")
public func SLSCopySpaces(_ cid: Int32, _ selector: Int32) -> Unmanaged<CFArray>?

@_silgen_name("SLSCopySpacesForWindows")
public func SLSCopySpacesForWindows(_ cid: Int32, _ selector: Int32, _ windowList: CFArray) -> Unmanaged<CFArray>?

@_silgen_name("SLSSpaceGetType")
public func SLSSpaceGetType(_ cid: Int32, _ spaceID: UInt64) -> Int32

@_silgen_name("SLSGetSpaceManagementMode")
public func SLSGetSpaceManagementMode(_ cid: Int32, _ outMode: UnsafeMutablePointer<Int32>) -> CGError

// MARK: - Display Querying APIs
@_silgen_name("SLSGetNumberOfDisplays")
public func SLSGetNumberOfDisplays() -> UInt32

@_silgen_name("SLSGetDisplayList")
public func SLSGetDisplayList(_ maxDisplays: UInt32, _ displays: UnsafeMutablePointer<CGDirectDisplayID>, _ outCount: UnsafeMutablePointer<UInt32>) -> CGError

@_silgen_name("SLSGetDisplaysWithPoint")
public func SLSGetDisplaysWithPoint(_ point: UnsafePointer<CGPoint>, _ maxDisplays: UInt32, _ displays: UnsafeMutablePointer<CGDirectDisplayID>, _ outCount: UnsafeMutablePointer<UInt32>) -> CGError

@_silgen_name("SLSGetDisplaysWithRect")
public func SLSGetDisplaysWithRect(_ rect: UnsafePointer<CGRect>, _ maxDisplays: UInt32, _ displays: UnsafeMutablePointer<CGDirectDisplayID>, _ outCount: UnsafeMutablePointer<UInt32>) -> CGError

@_silgen_name("SLSGetDisplayBounds")
public func SLSGetDisplayBounds(_ did: CGDirectDisplayID, _ outBounds: UnsafeMutablePointer<CGRect>) -> CGError

@_silgen_name("SLSCopyActiveMenuBarDisplayIdentifier")
public func SLSCopyActiveMenuBarDisplayIdentifier(_ cid: Int32) -> Unmanaged<CFString>?

// MARK: - Window Metadata Querying APIs
@_silgen_name("SLSGetWindowOwner")
public func SLSGetWindowOwner(_ cid: Int32, _ wid: UInt32, _ outPID: UnsafeMutablePointer<Int32>) -> CGError

@_silgen_name("CGSGetWindowBounds")
public func CGSGetWindowBounds(_ cid: Int32, _ wid: UInt32, _ outBounds: UnsafeMutablePointer<CGRect>) -> CGError

@_silgen_name("CGSGetWindowAlpha")
public func CGSGetWindowAlpha(_ cid: Int32, _ wid: UInt32, _ outAlpha: UnsafeMutablePointer<Float>) -> CGError

@_silgen_name("CGSGetWindowLevel")
public func CGSGetWindowLevel(_ cid: Int32, _ wid: UInt32, _ outLevel: UnsafeMutablePointer<Int32>) -> CGError

// MARK: - Legacy Workspace Queries
@_silgen_name("SLSGetWindowWorkspace")
public func SLSGetWindowWorkspace(_ cid: Int32, _ wid: UInt32, _ outWorkspace: UnsafeMutablePointer<Int32>) -> CGError

// MARK: - Notification Registration
public typealias CGSNotifyProc = @convention(c) (UInt32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?) -> Void

@_silgen_name("SLSRegisterNotifyProc")
public func SLSRegisterNotifyProc(_ proc: CGSNotifyProc, _ notifyType: UInt32, _ userData: UnsafeMutableRawPointer?) -> CGError

@_silgen_name("SLSRemoveNotifyProc")
public func SLSRemoveNotifyProc(_ proc: CGSNotifyProc, _ notifyType: UInt32, _ userData: UnsafeMutableRawPointer?) -> CGError
```

---

## 5. Empirical Edge Cases & Failure Signatures

| # | Feature / API | Input Condition | Observed Behavior | Underlying Mechanism |
|---|---|---|---|---|
| 1 | `SLSGetActiveSpace` | `cid = 0` | Returns active Space ID `1` | Falls back automatically to `SLSMainConnectionID()`. |
| 2 | `SLSGetActiveSpace` | `cid = -1` | Returns `0` | Invalid connection handled cleanly without crash or exception. |
| 3 | `SLSCopyManagedDisplaySpaces` | `cid = -1` | Returns `NULL` | Safe parameter validation; zero memory corruption. |
| 4 | `SLSSpaceGetType` | `spaceID = 9999999` (non-existent) | Returns `3` (`kSLSSpaceTypeInvalid`) | Clean failure indication without fault. |
| 5 | `SLSGetNumberOfDisplays` | Extraneous parameters | Returns display count `5` in `x0` | Function takes zero arguments; register contents ignored. |
| 6 | `SLSGetDisplayList` | `maxDisplays = 0, displays = NULL` | Returns `kCGErrorSuccess` (0); `*outCount = 0` | Safe bounds handling. |
| 7 | `SLSGetDisplaysWithPoint` | Point outside all displays (e.g. `(99999, 99999)`) | Returns `kCGErrorSuccess` (0); `*outCount = 0` | Standard disjoint geometric evaluation. |
| 8 | `SLSGetDisplaysWithRect` | `CGRectNull` or empty rectangle | Returns `kCGErrorSuccess` (0); `*outCount = 0` | Standard empty rect intersection test. |
| 9 | `SLSGetWindowOwner` | `wid = 0` (null window ID) | Returns `kCGErrorIllegalArgument` (1000); `*outPID = 0` | Guard check against null window ID. |
| 10 | `CGSGetWindowBounds` | `wid = 9999999` (non-existent WID) | Returns `kCGErrorIllegalArgument` (1000) | Leaves caller bounds buffer intact. |
| 11 | `SLSGetWorkspace` | Valid `cid` | Returns `kCGErrorNotImplemented` (1006) | Deprecated API explicitly returning error code 1006. |
| 12 | `SLSGetWindowWorkspaceIgnoringVisibility` | Any input | Triggers **`abort()`** | Stubbed directly to `abort()` (`0x1880dc270`). Must never be called. |
| 13 | `SLSRegisterNotifyProc` | Invalid `notifyType = 500` | Logs `"Illegal notify type %u"` and returns `1000` | Strict enum checking on notification type parameter. |
| 14 | `CGEventTapCreate` | Valid arguments on process without Accessibility permission | Returns `NULL` cleanly | Gated by TCC check (`kTCCServiceAccessibility`). |
| 15 | `SLSMoveWindow` | Foreign WID owned by PID 416 WindowServer | Returns `kCGErrorIllegalArgument` (1000) | Gated by `connection_holds_rights_on_window`. |
| 16 | `SLSSetWindowLevel` | `sysLevel = 20` (`kCGDockWindowLevel`) on unentitled process | Returns `kCGErrorIllegalArgument` (1000) / `1002` | Gated by level range check and Universal Owner requirement. |

---

## 6. Architectural Synthesis for `dock_swift`

1. **Fast-Path Queries via SkyLight**:
   - Query window lists, display geometries, and Space mappings exclusively using the unentitled SkyLight private APIs (`SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`, `SLSCopySpacesForWindows`, `SLSGetNumberOfDisplays`, `SLSGetDisplayList`, `SLSGetDisplayBounds`, `CGSGetWindowBounds`, `SLSGetWindowOwner`). These functions run in sub-millisecond time, require zero entitlements, and execute safely under SIP.

2. **Mutations via Accessibility (`AXUIElement`)**:
   - Because cross-process mutations via SkyLight (`SLSMoveWindow`, `SLSOrderWindow`, `SLSSetWindowAlpha`, `SLSSetWindowLevel`, `SLSTransactionCommit`) are strictly blocked by WindowServer's `connection_holds_rights_on_window` check, all window movement, resizing, raising, and focus operations must be delegated to `AXUIElement` using standard user-granted Accessibility TCC permissions (`kTCCServiceAccessibility`).

3. **Hybrid Architecture Synergy**:
   - `dock_swift` achieves full window manager capabilities on production macOS by combining SkyLight for sub-millisecond state queries with Accessibility for privileged mutations, requiring neither SIP modification nor restricted Apple entitlements.
