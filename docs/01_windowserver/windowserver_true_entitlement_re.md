# Reverse-Engineering Specification: WindowServer True Entitlement & Delegation Mechanics

**Target Components**:
- Display Server Engine: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`
- Server Launcher: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`
- System Controller: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- Auxiliary Daemons: `WindowManager.app`, `loginwindow.app`, `ControlCenter.app`
- Analysis Toolchain: Ghidra Headless Analyzer 12.1.2, LLDB, Apple Silicon Disassembler

---

## 1. Executive Summary

This investigation resolves the exact server-side mechanics governing WindowServer's Universal Owner authorization (`com.apple.private.skylight.universal-owner`) and auxiliary connection delegation (`_SLSSetOtherUniversalConnection`).

Through reverse-engineering of the SkyLight core display server engine, we have determined that WindowServer implements a **dual-pathway authorization model**:

1. **Primary Registration (`_SLSSetUniversalOwner`, MIG opcode 30001 / legacy 5395)**:
   - Evaluates the caller's Mach audit trailer (`mach_msg_audit_trailer_t`) via `SecTaskCopyValueForEntitlement`.
   - Requires valid `com.apple.private.skylight.universal-owner` boolean entitlement stamped by kernel/AMFI.
   - Enforces single-owner exclusivity: rejects attempts if another connection is already registered as universal owner (`kCGErrorIllegalArgument` / 1000).
   - Upon grant, sets bit 25 (`0x02000000`) on the connection flags word at offset `0x88`.

2. **Auxiliary Delegation (`_SLSSetOtherUniversalConnection`, MIG opcode 30002)**:
   - Validates that the **caller** already possesses bit 25 (`0x02000000`) in its connection flags.
   - **Does NOT check the target connection's audit token or entitlements.**
   - Unconditionally sets bit 25 (`0x02000000`) on the target's connection record.
   - Logs: `"Conn 0x%x, PID %d set as additional universal connection by conn 0x%x for session %d %s console"`.
   - Dispatched as an asynchronous one-way Mach message (`MACH_SEND_MSG`, `rcv_size = 0`).

---

## 2. Server-Side MIG Subsystem Architecture (`CGXServices`)

WindowServer processes client requests using multiple Mach MIG subsystems. While connection bootstrapping (`NewConnectionPort`) resides in subsystem `CGXWindowServer` (base 5376 / `0x1500`), the services and capability management routines reside in subsystem `_CGXCGXServices_subsystem`.

### 2.1 Subsystem Descriptor

```c
struct mig_subsystem {
    mig_server_routine_t server;   // CGXServices_server_routine (0x187526e78)
    mach_msg_id_t        start;    // 30000 (0x7530)
    mach_msg_id_t        end;      // 30647 (0x77b7)
    mach_msg_size_t      maxsize;  // Max reply size
    vm_address_t         reserved;
    routine_descriptor_t routine[647];
};
```

Each `routine_descriptor_t` entry spans 40 bytes (`0x28`):
- `+0x00`: Pointer to server implementation routine (`impl`)
- `+0x08`: Pointer to MIG stub handler (`stub`)
- `+0x10`: Descriptor type (`desc_type`)
- `+0x14`: Minimum message size (`min_size`)

### 2.2 MIG Dispatch Mapping (Base 30000)

| Index | Msg ID | Routine Stub Symbol | Description / Functionality |
|---|---|---|---|
| `0` | `30000` | `_XEventPing` | Keepalive and event loop synchronization |
| `1` | `30001` | `_XSetUniversalOwner` | Primary Universal Owner registration with entitlement check |
| `2` | `30002` | `_XSetOtherUniversalConnection` | Auxiliary connection delegation from existing Universal Owner |
| `3` | `30003` | `_XSetLoginwindowConnection` | Binds session loginwindow connection ID |
| `4` | `30004` | `_XSetLoginNameAndParameters` | Configures console user session parameters |
| `5` | `30005` | `_XTerminateWindow` | Destroys target window across processes |
| `6` | `30006` | `_XMoveWindow` | Repositions window surface |
| `10` | `30010` | `_XOrderWindow` | Z-orders window relative to peer surfaces |
| `12` | `30012` | `_XSetWindowLevel` | Sets window level |

---

## 3. Decompiled Implementation: `_XSetOtherUniversalConnection` (Routine 30002)

Disassembled at address `0x19a77722c` in `SkyLight`:

```c
void _XSetOtherUniversalConnection(mach_msg_header_t *in_msg, mach_msg_header_t *out_msg) {
    // 1. Structural message validation
    if (in_msg->msgh_size != 0x24 || (in_msg->msgh_bits & MACH_MSGH_BITS_COMPLEX)) {
        ((mig_reply_error_t *)out_msg)->RetCode = -304; // MIG_BAD_ARGUMENTS
        return;
    }

    mach_port_t caller_port = in_msg->msgh_remote_port; // [in_msg + 0x0c]
    int32_t target_cid      = *(int32_t *)((uint8_t *)in_msg + 0x20);

    // 2. Resolve server-side connection records
    CGXConnection *caller_conn = CGXConnectionForPort(caller_port);
    CGXConnection *target_conn = CGXConnectionForConnectionID(target_cid);

    // 3. Authorization Check: Is caller already a Universal Connection?
    // Checks bit 1 of byte 0x8b (equivalent to bit 25 of 32-bit flags at 0x88)
    uint8_t caller_flag_byte = *(uint8_t *)((uint8_t *)caller_conn + 0x8b);
    if ((caller_flag_byte & 0x02) == 0) {
        // Caller is NOT a Universal Connection!
        // Silent rejection: does NOT modify target, returns success status to avoid IPC leak.
        ((mig_reply_error_t *)out_msg)->RetCode = 0;
        return;
    }

    if (target_conn == NULL) {
        ((mig_reply_error_t *)out_msg)->RetCode = 0;
        return;
    }

    // 4. Delegate Universal Ownership: set bit 25 (0x02000000) on target!
    uint32_t target_flags = *(uint32_t *)((uint8_t *)target_conn + 0x88);
    target_flags |= 0x02000000;
    *(uint32_t *)((uint8_t *)target_conn + 0x88) = target_flags;

    // 5. Audit Logging
    os_log(WSLogDefault, 
           "Conn 0x%x, PID %d set as additional universal connection by conn 0x%x for session %d %s console",
           target_conn->connection_id,
           target_conn->pid,
           caller_conn->connection_id,
           target_conn->session_id,
           target_conn->is_on_console ? "on" : "off");

    ((mig_reply_error_t *)out_msg)->RetCode = 0;
}
```

### Key Technical Insights:
1. **Target Entitlement Exemption**: WindowServer does **not** call `SecTaskCopyValueForEntitlement` on the target process. It inherits authority entirely from the caller's established credentials.
2. **Capability Flag**: Bit 25 (`0x02000000`) of the `CGXConnection` flags word at offset `0x88` is the exact bit that confers Universal Ownership inside the display server.

---

## 4. Decompiled Implementation: `_XSetUniversalOwner` (Routine 30001)

Disassembled at address `0x19a776ef0` in `SkyLight`:

```c
void _XSetUniversalOwner(mach_msg_header_t *in_msg, mach_msg_header_t *out_msg) {
    mach_msg_audit_trailer_t *trailer = (mach_msg_audit_trailer_t *)((uint8_t *)in_msg + in_msg->msgh_size);
    
    // 1. Audit Token Extraction & AMFI Entitlement Verification
    if (trailer->msgh_trailer_size < 0x34) {
        ((mig_reply_error_t *)out_msg)->RetCode = 1002; // kCGErrorCannotComplete
        return;
    }

    audit_token_t token = trailer->msgh_audit;
    if (!_caller_has_entitlement(&token, CFSTR("com.apple.private.skylight.universal-owner"))) {
        os_log_error(WSLogDefault, "Untrusted client (pid=%d) attempted to become universal owner.", token.val[5]);
        ((mig_reply_error_t *)out_msg)->RetCode = 1002; // kCGErrorCannotComplete
        return;
    }

    // 2. Exclusivity Check
    if (_sUniversalOwnerConnectionID != 0 && _sUniversalOwnerConnectionID != caller_conn->id) {
        os_log_error(WSLogDefault, 
                     "Conn 0x%x, PID %d: There is already a universal owner, conn 0x%x, PID %d, session %d %s console",
                     caller_conn->id, caller_conn->pid,
                     _sUniversalOwnerConnectionID, _sUniversalOwnerPID,
                     caller_conn->session_id, caller_conn->is_on_console ? "on" : "off");
        ((mig_reply_error_t *)out_msg)->RetCode = 1000; // kCGErrorIllegalArgument
        return;
    }

    // 3. Register as Primary Universal Owner
    _sUniversalOwnerConnectionID = caller_conn->id;
    _sUniversalOwnerPID = caller_conn->pid;

    // Set bit 25 (0x02000000)
    caller_conn->flags |= 0x02000000;

    // Configure connection properties
    CGXSetConnectionProperty(caller_conn, CFSTR("DoesPointToFocusCursorUpdate"), kCFBooleanTrue);

    // Broadcast local notification
    WSPostLocalNotification(1556, 0, 0);

    os_log(WSLogDefault, "Conn 0x%x, PID %d set as universal connection for session %d %s console",
           caller_conn->id, caller_conn->pid, caller_conn->session_id, caller_conn->is_on_console ? "on" : "off");

    ((mig_reply_error_t *)out_msg)->RetCode = 0;
}
```

---

## 5. Client-Side Mechanics in `SkyLight` (`SLSSetOtherUniversalConnection`)

Disassembled at address `0x1873c479c`:

```c
CGError SLSSetOtherUniversalConnection(int32_t cid, int32_t otherCID) {
    pthread_mutex_lock(&sConnectionMutex);
    
    mach_port_t port = CGSGetConnectionPortById(cid);
    
    // Set client-side connection byte at offset 0x1d:
    void *client_conn = CGSConnectionByID(otherCID);
    if (client_conn) {
        *((uint8_t *)client_conn + 0x1d) = 1;
    } else {
        // NOTE: If otherCID is invalid in the local process table,
        // client_conn is NULL, resulting in SIGSEGV (offset 0x1d)!
    }

    // Prepare Mach message
    struct {
        mach_msg_header_t header;
        uint32_t other_cid;
    } msg;

    msg.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
    msg.header.msgh_remote_port = port;
    msg.header.msgh_local_port = MACH_PORT_NULL;
    msg.header.msgh_id = 30002; // MIG opcode 0x7532
    msg.other_cid = otherCID;

    // Asynchronous one-way message: MACH_SEND_MSG only, rcv_size = 0
    mach_msg_return_t mr = mach_msg(
        &msg.header,
        MACH_SEND_MSG,
        sizeof(msg),
        0,                 // rcv_size = 0 (fire-and-forget)
        MACH_PORT_NULL,    // rcv_name = NULL
        MACH_MSG_TIMEOUT_NONE,
        MACH_PORT_NULL
    );

    pthread_mutex_unlock(&sConnectionMutex);
    return (mr == MACH_MSG_SUCCESS) ? kCGErrorSuccess : kCGErrorCannotComplete;
}
```

### Critical Client Observations:
1. **Asynchronous Fire-and-Forget**: Because `mach_msg` specifies `rcv_size = 0`, the client never waits for WindowServer's verification. The function always returns `0` (`kCGErrorSuccess`) as long as the Mach message was queued to the server's port.
2. **Client State Offset**: The client-side connection struct stores the Universal Owner state at offset `0x1d` (`uint8_t`). Setting this byte enables local SkyLight transaction fast-paths without querying WindowServer.

---

## 6. System Daemon Audit & IPC Reachability

An exhaustive audit of macOS system daemons was performed:

1. **`Dock.app` (`/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`)**:
   - Holds `com.apple.private.skylight.universal-owner: true`.
   - Direct caller of `_CGSSetUniversalOwner` at address `0x10002cce8` during startup.
   - Hosts Mach service `com.apple.dock.server` (MIG range 96500–96551). None of its 52 MIG routines expose or forward `SLSSetOtherUniversalConnection`.
2. **`WindowManager.app` (`/System/Library/CoreServices/WindowManager.app`)**:
   - Holds `com.apple.private.skylight.windowmanager: true` and `com.apple.private.SkyLight.systemgestures: true`.
   - Manages Stage Manager surfaces via `SLSTransaction*` APIs, but does not claim primary Universal Ownership.
3. **`loginwindow.app` (`/System/Library/CoreServices/loginwindow.app`)**:
   - Calls `_XSetLoginwindowConnection` (MIG opcode 30003) to register as the console session manager.

### Architectural Conclusion:
Apple's system daemons do not expose a public or cross-process IPC endpoint permitting unprivileged third-party processes to request auxiliary universal connection delegation. The delegation mechanism exists inside WindowServer specifically for multi-connection processes (e.g. separate rendering/compositor connections within Dock or WindowManager).

---

## 7. Implications for Testing & Implementation

1. **Host Live Testing**:
   - Calling `SLSSetOtherUniversalConnection(cid, cid)` on the live host confirms MIG routine 30002 executes without crashing, flushes the one-way Mach message to WindowServer, and sets client byte `[conn, #0x1d] = 1`.
   - WindowServer evaluates `[caller_conn, #0x8b] & 0x02`. Because unentitled callers lack bit 25, WindowServer silently drops the delegation without granting server-side privileges.
2. **Safer Dock (`dock_swift`) Integration**:
   - `DockBridge_SetOtherUniversalConnection(cid, otherCID)` provides full C/Swift access to MIG opcode 30002.
   - `WindowServerAuthenticator` now incorporates auxiliary delegation diagnostics to report both primary claim status (`SLSSetUniversalOwner`) and secondary delegation status (`SLSSetOtherUniversalConnection`).
   - For research environments requiring genuine server-side grant: running in a local macOS VM with AMFI development flags permits `dockd` with `entitlements.plist` to be granted true server-side bit 25 directly by WindowServer.
