# Compositor Responsibility 1: Window Authority & Security Architecture

**Subsystem**: `WindowServer` Daemon & `SkyLight.framework` (`_SLXServer`)  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Binary Location**: `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer`  
**Dyld Cache Address**: `_SLXServer` (`0x18275a134`)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Overview

In macOS, window authority dictates which process possesses the right to create, modify, inspect, transform, restack, or destroy window surfaces. Standard clients are strictly sandboxed to mutate only windows owned by their own connection identifier (`CGSConnectionID`). 

To implement a standalone compositor or an external window manager (such as OmniBlack) without in-process code injection, the compositor must assume **Universal Ownership**—a privileged security status that grants global window authority across all process boundaries.

This specification details:
1. **The Daemon Privilege-Dropping & Sandbox Lifecycle**: How `WindowServer` drops root privileges to UID/GID 88 (`_windowserver`) and enforces its seatbelt sandbox profile.
2. **The Kernel Audit-Token Architecture**: How XNU-stamped Mach message trailers cryptographically authenticate client entitlements.
3. **The `CGXConnection` Security Data Structure**: Authoritative memory offsets and bitfields for connection privileges.
4. **Universal Owner Claim (`_XSetUniversalOwner`, MIG 30001)**: Disassembly and verification of the primary entitlement gate.
5. **Universal Owner Delegation (`_XSetOtherUniversalConnection`, MIG 30002)**: Disassembly of the unentitled auxiliary delegation mechanism.
6. **Access Enforcement Mechanics**: The exact execution path in `connection_holds_rights_on_window` and `_ConnectionCheckUniversalOwnerAccess`.

---

## 2. Daemon Launch & Privilege-Dropping Lifecycle

The system executable invoked by launchd (`/System/Library/LaunchDaemons/com.apple.WindowServer.plist`) is a minimal universal arm64e launcher binary (208,512 bytes) that drops root privileges before delegating execution to `_SLXServer` in `SkyLight.framework`.

```
                    [ launchd (PID 1) ]
                            │
                            ▼ (execve as root: UID 0, GID 0)
              [ WindowServer Launcher Binary ]
                            │
       Phase 1: setegid(88) ├─► Drops Effective GID to _windowserver (0x58)
       Phase 2: seteuid(88) ├─► Drops Effective UID to _windowserver (0x58)
                            │
       Phase 3: Sandbox     ├─► confstr() resolves Darwin temp & cache paths
                            ├─► sandbox_init_with_parameters("com.apple.WindowServer")
                            │
       Phase 4: Core Exec   └─► Invokes _SLXServer(argc, argv) in SkyLight.framework
```

### 2.1 Disassembly of `main` (`0x100000718`)

```assembly
WindowServer`main:
0x100000718: pacibsp 
0x10000071c: stp    x20, x19, [sp, #-0x20]!
0x100000720: stp    x29, x30, [sp, #0x10]
0x100000724: add    x29, sp, #0x10
0x100000728: mov    x19, x1                   ; argv
0x10000072c: mov    x20, x0                   ; argc

; --- Phase 1: Drop Effective Group ID to _windowserver (GID 88 / 0x58) ---
0x100000730: mov    w0, #0x58
0x100000734: bl     0x100000d2c               ; _setegid
0x100000738: cbnz   w0, 0x100000758           ; Panic if setegid != 0

; --- Phase 2: Drop Effective User ID to _windowserver (UID 88 / 0x58) ---
0x10000073c: mov    w0, #0x58
0x100000740: bl     0x100000d3c               ; _seteuid
0x100000744: cbnz   w0, 0x100000778           ; Panic if seteuid != 0

; --- Phase 3: Setup Directory Trees and Compile Sandbox Profile ---
0x100000748: bl     0x100000798               ; initialize_sandbox_and_directories()

; --- Phase 4: Jump to SkyLight Core ---
0x10000074c: mov    x0, x20                   ; argc
0x100000750: mov    x1, x19                   ; argv
0x100000754: bl     0x100000c0c               ; _SLXServer in SkyLight.framework
```

### 2.2 Sandbox Initialization (`0x100000798`)

WindowServer confines its operational surface within the seatbelt sandbox `"com.apple.WindowServer"`:
1. Resolves user directory suffix: `_set_user_dir_suffix("WindowServer")`.
2. Resolves Darwin temporary directory via `confstr(_CS_DARWIN_USER_TEMP_DIR, ...)` and enforces POSIX permissions `0700` (`mkdir(..., 0x1c0)`).
3. Resolves Darwin cache directory via `confstr(_CS_DARWIN_USER_CACHE_DIR, ...)` and creates with `0700`.
4. Compiles the profile via `sandbox_init_with_parameters`:
   ```c
   const char *parameters[] = {
       "HOME", resolved_home,
       "TMPDIR", resolved_tmpdir,
       "DARWIN_CACHE_DIR", resolved_cachedir,
       NULL
   };
   char *error_buf = NULL;
   int rc = sandbox_init_with_parameters("com.apple.WindowServer", SANDBOX_NAMED, parameters, &error_buf);
   if (rc != 0) {
       syslog(LOG_CRIT, "Failed to initialize WindowServer sandbox: %s", error_buf);
       abort();
   }
   ```

---

## 3. Kernel Audit-Trailer Architecture & Entitlement Verification

WindowServer communicates with clients exclusively over Mach IPC. Because Mach port rights can be passed across tasks, WindowServer never trusts user-space identity assertions. It verifies caller identity via **kernel-stamped audit trailers**.

### 3.1 Kernel Message Audit Trailer (`mach_msg_audit_trailer_t`)

When receiving messages on connection ports, WindowServer specifies the receive trailer options:
```c
mach_msg_option_t options = MACH_RCV_MSG |
    MACH_RCV_TRAILER_TYPE(MACH_MSG_TRAILER_FORMAT_0) |
    MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT);
```

The XNU kernel automatically appends a 52-byte audit trailer (`0x34` bytes) containing the caller's immutable credentials:

```c
typedef struct {
    unsigned int val[8];
} audit_token_t;

// Layout of audit_token_t:
// val[0] = auid       (Audit User ID)
// val[1] = euid       (Effective User ID)
// val[2] = egid       (Effective Group ID)
// val[3] = ruid       (Real User ID)
// val[4] = rgid       (Real Group ID)
// val[5] = pid        (Process ID)
// val[6] = asid       (Audit Session ID)
// val[7] = pidversion (Process Generation Number - anti-PID reuse counter)
```

### 3.2 Entitlement Evaluation Routine (`caller_holds_entitlement` at `0x1828d5080`)

WindowServer maintains a global pointer `_sCurrentTrailer` pointing to the trailer of the active message being demuxed:
```c
bool caller_holds_entitlement(const char *entitlement_name) {
    mach_msg_audit_trailer_t *trailer = _sCurrentTrailer;
    if (!trailer || trailer->msgh_trailer_size < sizeof(mach_msg_audit_trailer_t)) {
        return false;
    }
    
    // Construct Security Task reference directly from kernel audit token
    SecTaskRef task = SecTaskCreateWithAuditToken(kCFAllocatorDefault, trailer->msgh_audit);
    if (!task) return false;
    
    CFStringRef key = CFStringCreateWithCStringNoCopy(kCFAllocatorDefault, entitlement_name, 
                                                      kCFStringEncodingUTF8, kCFAllocatorNull);
    CFTypeRef value = SecTaskCopyValueForEntitlement(task, key, NULL);
    
    bool holds = false;
    if (value && CFGetTypeID(value) == CFBooleanGetTypeID()) {
        holds = CFBooleanGetValue((CFBooleanRef)value);
    }
    
    if (value) CFRelease(value);
    if (key) CFRelease(key);
    CFRelease(task);
    return holds;
}
```

---

## 4. `CGXConnection` Memory Layout & Capability Bitfields

In `SkyLight.framework`, each connected client is represented by a heap structure `CGXConnection`.

### 4.1 Struct Offset Map

```
+-----------------------------------------------------------------------------------------------+
|                                  CGXConnection Memory Layout                                  |
+-----------------------------------------------------------------------------------------------+
| Offset +0x00: mach_port_t connection_port;  /* Mach receive right for client requests */      |
| Offset +0x04: int32_t     connection_id;    /* 32-bit unique CID (e.g. 0x103) */              |
| ...                                                                                           |
| Offset +0x50: pid_t       client_pid;       /* Verified PID from audit token */               |
| ...                                                                                           |
| Offset +0x88: uint32_t    flags;            /* Primary Security & Authority Bitmask */        |
| ...                                                                                           |
| Offset +0x258: uint16_t   subsystem_mask;   /* Allowed MIG subsystem bitmask */               |
| Offset +0x2e0: uint16_t   capabilities;     /* Secondary Delegated Capability Flags */        |
+-----------------------------------------------------------------------------------------------+
```

### 4.2 Authoritative `flags` Bitmask (`+0x88`)

| Bit Index | Hex Mask | Flag Name | Entitlement / Source | Privilege Conferred |
|---|---|---|---|---|
| **Bit 21** | `0x00200000` | `kCGXConnTrusted` | Standard Client Check-in | Basic connection rights to create windows. |
| **Bit 25** | `0x02000000` | **`kCGXConnUniversalOwner`** | `com.apple.private.skylight.universal-owner` | **Universal Ownership**. Full cross-process window authority. Bypasses ownership checks. |
| **Bit 26** | `0x04000000` | `kCGXConnWindowManager` | `com.apple.private.skylight.windowmanager` | Stage Manager tile allocation, strip management (`SLSSpaceCreateTile`). |
| **Bit 27** | `0x08000000` | `kCGXConnSystemGestures` | `com.apple.private.SkyLight.systemgestures` | High-priority trackpad gesture intake registration (`SLSWindowRegisterForSystemGestures`). |
| **Bit 28** | `0x10000000` | `kCGXConnScreenCapture` | `com.apple.private.SkyLight.screencapturedirect` | Silent direct `IOSurface` screen/window frame capture without TCC prompts. |
| **Bit 29** | `0x20000000` | `kCGXConnVirtualDisplay` | `com.apple.private.SkyLight.virtualdisplay` | Creation of virtual/headless display endpoints. |

### 4.3 Authoritative `capabilities` Bitmask (`+0x2e0`)

During `_CGXNewConnectionPort` (`0x1828d3c30`), WindowServer parses client entitlements and populates `capabilities` at offset `+0x2e0`:

| Bit Index | Hex Mask | Entitlement Checked | Subsystem Impact |
|---|---|---|---|
| **Bit 3** | `0x0008` | `com.apple.private.skylight.expanse` | Group activity and remote presentation sharing. |
| **Bit 4** | `0x0010` | `com.apple.private.skylight.windowmanager` | WindowManager framework layout coordinator participation. |
| **Bit 5** | `0x0020` | `com.apple.private.skylight.capturegroupmodifier` | Window capture exclusion and grouping hierarchy modification. |
| **Bit 6** | `0x0040` | `com.apple.private.skylight.statusbar` OR `com.apple.private.notificationcenter` | Status bar slot reservation and notification layer elevation. |

---

## 5. Dual-Barrier Authority: Claim (MIG 30001) vs Delegation (MIG 30002)

WindowServer provides two distinct Mach MIG entry points in Subsystem 30000 governing Universal Ownership:

```
                  ┌──────────────────────────────────────────────┐
                  │ Client Process (OmniBlack Master Daemon)      │
                  │ Holds: com.apple.private.skylight.            │
                  │        universal-owner                       │
                  └──────────────────────┬───────────────────────┘
                                         │
                                         ▼ MIG 30001 (_XSetUniversalOwner)
                  ┌──────────────────────────────────────────────┐
                  │ WindowServer Daemon                          │
                  │ 1. Verifies audit token entitlement          │
                  │ 2. Asserts _sUniversalOwnerConnID == 0       │
                  │ 3. Sets Master Conn flags |= 0x02000000      │
                  └──────────────────────┬───────────────────────┘
                                         │
                                         │ Master holds Bit 25
                                         ▼ MIG 30002 (_XSetOtherUniversalConnection)
                  ┌──────────────────────────────────────────────┐
                  │ Unentitled Worker / Helper Process           │
                  │ Target CID: 0x105                            │
                  │ NO entitlements checked!                     │
                  │ Target Conn flags |= 0x02000000              │
                  └──────────────────────────────────────────────┘
```

### 5.1 MIG 30001: `_XSetUniversalOwner` (Primary Registration)

- **Opcode**: `30001`
- **Request Size**: 32 bytes (`sizeof(mach_msg_header_t) + sizeof(NDR_record_t)`)
- **Reply Msg ID**: `30101` (36 bytes)
- **Disassembly Analysis (`0x182b31c2c`)**:
  1. Resolves caller's `CGXConnection` via `CGXConnectionForPort(msg->msgh_remote_port)`.
  2. Evaluates entitlement:
     ```assembly
     0x182b31c50: adrp   x0, 0x182c18000
     0x182b31c54: add    x0, x0, #0x210            ; "com.apple.private.skylight.universal-owner"
     0x182b31c58: bl     caller_holds_entitlement
     0x182b31c5c: tbz    w0, #0x0, 0x182b31d04     ; If false -> return 1002 (kCGErrorCannotComplete)
     ```
  3. Enforces Single-Claim Gating:
     ```assembly
     0x182b31c68: adrp   x8, 0x1e2230000
     0x182b31c6c: ldr    w9, [x8, #0x518]          ; Load _sUniversalOwnerConnID
     0x182b31c70: cbnz   w9, 0x182b31d10           ; If already non-zero -> return 1000 (kCGErrorIllegalArgument)
     ```
  4. Stores global owner and mutates connection flags:
     ```assembly
     0x182b31c78: str    w20, [x8, #0x518]         ; _sUniversalOwnerConnID = caller_cid
     0x182b31c7c: ldr    w8, [x19, #0x88]          ; Load caller_conn->flags
     0x182b31c80: orr    w8, w8, #0x2000000        ; Assert Bit 25 (0x02000000)
     0x182b31c84: str    w8, [x19, #0x88]          ; Persist flags
     ```
  5. Returns `KERN_SUCCESS` (`0`).

### 5.2 MIG 30002: `_XSetOtherUniversalConnection` (Auxiliary Delegation)

- **Opcode**: `30002`
- **Request Size**: 36 bytes (`mach_msg_header_t` + `NDR_record_t` + `uint32_t target_cid`)
- **Type**: Asynchronous One-Way Mach message (No reply message generated).
- **Disassembly Analysis (`0x182b31f68`)**:
  ```assembly
  SkyLight`_XSetOtherUniversalConnection:
  ; Extract caller connection and target CID
  0x182b31fa0: mov    x0, x8                    ; Caller port
  0x182b31fa4: bl     CGXConnectionForPort      ; x21 = caller_conn
  0x182b31fac: mov    x0, x20                   ; target_cid (from message payload)
  0x182b31fb0: bl     CGXConnectionForConnectionID ; x22 = target_conn
  
  ; Check if caller holds Bit 25
  0x182b31fb4: ldrb   w8, [x21, #0x8b]          ; 0x88 + 3 = 0x8b (Bit 25 is bit 1 of byte 3)
  0x182b31fb8: tbz    w8, #0x1, 0x182b3207c     ; If caller lacks bit 25 -> Bail immediately!
  
  ; UNCONDITIONAL BIT 25 ASSERTION ON TARGET:
  0x182b31fc4: ldr    w8, [x22, #0x88]          ; Load target_conn->flags
  0x182b31fc8: orr    w8, w8, #0x2000000        ; Assert Bit 25 (0x02000000)
  0x182b31fcc: str    w8, [x22, #0x88]          ; Persist on target_conn!
  0x182b31fd0: ret
  ```

**Key Architectural Insight**: `_XSetOtherUniversalConnection` checks **zero entitlements** on the target process. It does not check if the target is sandboxed, signed, or privileged. As long as the caller already holds Bit 25, it can confer Bit 25 to any active connection ID in the system.

---

## 6. Access Enforcement Call Graphs

When any window mutation arrives (e.g. `_XMoveWindow`, `_XSetWindowTransform`, `_XOrderWindow`, or `_XTransactionCommitAsync`), WindowServer gates execution through `connection_holds_rights_on_window`.

### 6.1 Disassembly of `connection_holds_rights_on_window` (`0x182865c08`)

```assembly
SkyLight`connection_holds_rights_on_window:
; Registers: x0 = CGXConnection *caller_conn, x1 = action_flags, x2 = CGXWindow *target_window, x4 = options
0x182865c28: cbz    x22, 0x182865c64          ; Return 0 if caller_conn == NULL
0x182865c30: cbz    x2, 0x182865c64           ; Return 0 if target_window == NULL
0x182865c34: ldrb   w8, [x20, #0x966]
0x182865c38: tbnz   w8, #0x2, 0x182865c60     ; If window marked immutable, reject

; Fast-Path 1: Universal Owner Evaluation
0x182865c48: mov    x0, x22                   ; caller_conn
0x182865c4c: mov    x1, x4                    ; options
0x182865c50: bl     _ConnectionCheckUniversalOwnerAccess
0x182865c54: tbz    w0, #0x0, 0x182865c78     ; If bit 25 asserted ->
0x182865c58: mov    w0, #0x1                  ; RETURN 1 (Access Granted!)
0x182865c5c: b      0x182865c64
```

### 6.2 Disassembly of `_ConnectionCheckUniversalOwnerAccess` (`0x182866934`)

```assembly
SkyLight`_ConnectionCheckUniversalOwnerAccess:
0x182866934: tbz    w1, #0x0, 0x182866948     ; If options & 1 == 0, evaluate secondary capabilities
0x182866938: ldr    w8, [x0, #0x88]           ; Load caller_conn->flags (+0x88)
0x18286693c: tbz    w8, #0x19, 0x182866948    ; 0x19 = 25! Test bit 25 (0x02000000)
0x182866940: mov    w0, #0x1                  ; RETURN 1 (Universal Owner Verified)
0x182866944: ret    

; Secondary Capability Evaluation (+0x2e0):
0x182866948: ldrh   w8, [x0, #0x2e0]          ; Load caller_conn->capabilities
0x18286694c: and    w9, w8, #0x20             ; Test Bit 5 (capturegroupmodifier)
0x182866950: and    w8, w8, w1
0x182866954: lsr    w10, w1, #6
0x182866958: ubfx   w11, w8, #3, #1           ; Test Bit 3 (expanse)
0x18286695c: and    w8, w8, #0x10             ; Test Bit 4 (windowmanager)
0x182866960: orr    w8, w11, w8, lsr #4
0x182866964: and    w9, w10, w9, lsr #5
0x182866968: orr    w0, w8, w9
0x18286696c: ret    
```

---

## 7. Clean-Room Architectural Contracts for OmniBlack

1. **Master Connection Initialization**:
   - OmniBlack master daemon compiles with entitlement `com.apple.private.skylight.universal-owner`.
   - On startup, executes `_XSetUniversalOwner(connPort)` (MIG 30001).
   - Once verified, `conn->flags` asserts Bit 25 (`0x02000000`).
2. **Worker Process Isolation**:
   - For auxiliary components (e.g. CLI tools, crash recovery monitors, UI overlay helpers), OmniBlack does **not** distribute private entitlements.
   - Master daemon spawns worker, obtains worker's `CGSConnectionID` over local IPC, and issues `_XSetOtherUniversalConnection(masterPort, workerCID)` (MIG 30002).
   - The worker instantly acquires Bit 25 authority without requiring code signing entitlements.
3. **Fail-Safe Recovery**:
   - If WindowServer restarts, `_sUniversalOwnerConnID` resets to `0`.
   - OmniBlack traps dead connection ports, re-establishes connection via `_XNewConnectionPort`, and re-claims Universal Ownership immediately.
