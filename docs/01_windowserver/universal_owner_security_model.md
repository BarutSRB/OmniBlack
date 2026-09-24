# Universal Owner Security Model: Dual-Barrier Entitlement Gating & Cross-Process Window Mutation

**Platform**: macOS 11 through macOS 27.2 (Darwin arm64e, Apple Silicon)  
**Target Subsystems**: `WindowServer` (PID 621), `SkyLight.framework`, `Dock.app` (PID 1387)  
**Security Frameworks**: XNU MACF (Mandatory Access Control Framework), AMFI, Security.framework  

---

## 1. Executive Summary

In macOS WindowServer, window ownership is enforced strictly by process boundary: by default, a client connection (`CGXConnection`) may only mutate (move, resize, order, hide, or transform) windows created by its own process identifier (`PID`).

Any attempt by a standard client process to mutate a foreign window via private SkyLight SPIs (`_SLSMoveWindow`, `SLSTransactionSetWindowTransform`, `SLSTransactionSetWindowLockedBounds`) is intercepted by WindowServer's authorization subsystem and rejected with `kCGErrorIllegalArgument` (`1000`), accompanied by server-side audit logs: `"Invalid window 0x%x"`.

To enable desktop coordination, Apple implements a privileged capability designated as **Universal Ownership**. The Universal Owner possesses omnipotent control over all surfaces, windows, spaces, and input streams across all processes in the GUI login session.

Through static disassembly of `SkyLight.framework` and dynamic runtime probing on macOS 27.2, this report uncovers the internal **dual-barrier security architecture** governing Universal Ownership, the exact bitmask flag representation in `CGXConnection`, the delegation bypass via Mach MIG routine 30002, and empirical unified log evidence.

---

## 2. The Dual-Barrier Security Architecture

WindowServer protects cross-process window control behind two distinct evaluation gates:

```
Client Process (Sends Mach Message, e.g. MIG 30001 or MIG 30033/30429)
         │
         ▼ (XNU Kernel appends mach_msg_audit_trailer_t containing audit_token_t)
WindowServer MIG Dispatcher
         │
         ├───────────────────────────────────────────────────────┐
         │                                                       │
   [BARRIER A: Registration / Claim]                       [BARRIER B: Window Mutation]
         │                                                       │
   _XSetUniversalOwner (MIG 30001)                         connection_holds_rights_on_window()
         │                                                       │
   _caller_has_entitlement(audit_token,                          ├─► Fast Path 1: Bit 25 set on caller?
    "com.apple.private.skylight.universal-owner")                │   (CGXConnection->flags & 0x02000000)
         │                                                       │   YES ──► PERMIT MUTATION
         ├─► FALSE: Return kCGErrorCannotComplete (1002)         │
         │          Log: "Untrusted client attempted..."         ├─► Fast Path 2: Caller PID == Owner PID?
         │                                                       │   (_ConnectionsEquivalent)
         └─► TRUE: Exclusivity Check:                            │   YES ──► PERMIT MUTATION
             _sUniversalOwnerConnectionID == 0?                  │
                  │                                              └─► NO ──► REJECT MUTATION
                  ├─► NO: Return kCGErrorIllegalArgument (1000)      Return kCGErrorIllegalArgument (1000)
                  │       Log: "There is already a universal..."     Log: "Invalid window 0x%x"
                  │
                  └─► YES: Set bit 25 (0x02000000) on conn
                           _sUniversalOwnerConnectionID = cid
                           _sUniversalOwnerPID = pid
                           Set client byte [conn + 0x1d] = 1
                           Return kCGErrorSuccess (0)
```

### 2.1 Barrier A: Primary Universal Owner Registration (MIG 30001)

When a client invokes `SLSSetUniversalOwner(cid)`:
1. The client transmits Mach MIG message `30001` (`_XSetUniversalOwner`) to WindowServer.
2. The XNU kernel automatically appends a cryptographically verified `mach_msg_audit_trailer_t` containing the caller's task audit token (`audit_token_t`).
3. WindowServer creates a security task via `SecTaskCreateWithAuditToken` and inspects the boolean entitlement:
   ```xml
   <key>com.apple.private.skylight.universal-owner</key>
   <true/>
   ```
4. **Failure Case 1 (Missing Entitlement)**:
   If the entitlement is absent or false, WindowServer logs:
   ```text
   Untrusted client (pid=%d) attempted to become universal owner.
   ```
   and immediately returns `kCGErrorCannotComplete` (`1002`).
5. **Failure Case 2 (Exclusivity Violation)**:
   If the entitlement check succeeds, WindowServer inspects the global variable `_sUniversalOwnerConnectionID`:
   If `_sUniversalOwnerConnectionID != 0` and does not match the caller's connection ID, WindowServer rejects the claim:
   ```text
   Conn 0x%x, PID %d: There is already a universal owner, conn 0x%x, PID %d, session %d %s console
   ```
   and returns `kCGErrorIllegalArgument` (`1000`).
6. **Success Case**:
   WindowServer assigns `_sUniversalOwnerConnectionID = caller_conn->id`, asserts **Bit 25 (`0x02000000`)** in the caller's `CGXConnection->flags` at offset `+0x88`, sets `DoesPointToFocusCursorUpdate`, and broadcasts system notification `1556`.

---

## 3. Barrier B: Mutation Rights Evaluation & Disassembly Cross-References

Whenever an incoming transaction or single-window operation attempts to alter geometry, transform, or layer level, WindowServer executes `connection_holds_rights_on_window`.

### 3.1 Disassembly: `connection_holds_rights_on_window` (`0x1872612bc`)
```assembly
; connection_holds_rights_on_window(CGXConnection *conn, CGXWindow *window)
SkyLight[0x1872612bc]: stp    x20, x19, [sp, #-0x20]!
SkyLight[0x1872612c0]: stp    x29, x30, [sp, #0x10]
SkyLight[0x1872612c4]: add    x29, sp, #0x10
SkyLight[0x1872612c8]: mov    x19, x0                   ; x19 = caller CGXConnection
SkyLight[0x1872612cc]: mov    x20, x1                   ; x20 = target CGXWindow

; Fast Path 1: Check Universal Owner Bit 25
SkyLight[0x1872612d0]: mov    x0, x19
SkyLight[0x1872612d4]: bl     _ConnectionCheckUniversalOwnerAccess
SkyLight[0x1872612d8]: cbnz   w0, 0x187261318           ; If bit 25 asserted -> PERMIT (return 1)

; Fast Path 2: Check Connection Equivalence (Same PID)
SkyLight[0x1872612dc]: ldr    x1, [x20, #0x18]          ; x1 = window owner CGXConnection
SkyLight[0x1872612e0]: mov    x0, x19
SkyLight[0x1872612e4]: bl     _ConnectionsEquivalent    ; Compares conn->pid and proc pointer
SkyLight[0x1872612e8]: cbnz   w0, 0x187261318           ; If same PID -> PERMIT (return 1)

; Failure: Unauthorized foreign mutation
SkyLight[0x1872612ec]: mov    w0, #0x0                  ; Return 0 (Access Denied)
SkyLight[0x1872612f0]: ldp    x29, x30, [sp, #0x10]
SkyLight[0x1872612f4]: ldp    x20, x19, [sp], #0x20
SkyLight[0x1872612f8]: ret
```

### 3.2 Disassembly: `_ConnectionCheckUniversalOwnerAccess` (`0x187261fe8`)
```assembly
; _ConnectionCheckUniversalOwnerAccess(CGXConnection *conn, int options)
SkyLight[0x187261fe8]: ldr    w8, [x0, #0x88]           ; Load 32-bit flags from CGXConnection + 0x88
SkyLight[0x187261fec]: ubfx   w0, w8, #25, #1           ; Extract bit 25 (0x02000000)
SkyLight[0x187261ff0]: ret
```
This confirms that **Bit 25 (`0x02000000`) of `CGXConnection->flags` is the authoritative internal representation of Universal Ownership**.

### 3.3 Client-Side Struct Optimization (`CGSConnection->is_universal_owner`)
On the client process side, `SkyLight.framework` caches the Universal Ownership state at offset `+0x1d` of `CGSConnection`:
```c
struct CGSConnection {
    mach_port_t connection_port; /* +0x00 (4 bytes) */
    int32_t     connection_id;   /* +0x04 (4 bytes) */
    /* ... intermediate fields ... */
    uint8_t     is_universal;    /* +0x1d (1 byte: 1 = universal owner, 0 = normal) */
};
```
When `is_universal == 1`, client-side API stubs bypass preliminary local security assertions, preventing premature client-side bailouts.

---

## 4. Universal Owner Delegation: MIG 30001 vs 30002

WindowServer provides two distinct MIG routines for conferring Universal Ownership:

| Attribute | Primary Claim: `_XSetUniversalOwner` (30001) | Auxiliary Delegation: `_XSetOtherUniversalConnection` (30002) |
|---|---|---|
| **MIG Message ID** | `30001` | `30002` |
| **Mach Remote Port** | Connection Port | Connection Port |
| **Payload Size** | 32 bytes | 36 bytes (`[head: 24B] [ndr: 8B] [target_cid: 4B]`) |
| **Delivery Model** | Synchronous RPC (`rcv_size = 36`) | **Asynchronous One-Way** (`MACH_SEND_MSG`, `rcv_size = 0`) |
| **Caller Authorization** | `SecTaskCopyValueForEntitlement` (`com.apple.private.skylight.universal-owner`) | **Evaluates Caller's Bit 25** (`[caller_conn + 0x88] & 0x02000000`) |
| **Target Authorization** | N/A (Caller self-registers) | **ZERO entitlement or audit checks on target** |
| **Exclusivity Gated** | **YES** (`_sUniversalOwnerConnectionID == 0`) | **NO** (Can delegate to unlimited auxiliary connections) |
| **Return Code** | `0` (Success), `1002` (Unentitled), `1000` (Already owned) | Silent return (0); ignored if caller lacks bit 25 |

### 4.1 Decompiled Server Implementation: `_XSetOtherUniversalConnection` (`0x19a77722c`)
```c
void _XSetOtherUniversalConnection(mach_msg_header_t *in_msg, mach_msg_header_t *out_msg) {
    if (in_msg->msgh_size != 0x24 || (in_msg->msgh_bits & MACH_MSGH_BITS_COMPLEX)) {
        ((mig_reply_error_t *)out_msg)->RetCode = -304; // MIG_BAD_ARGUMENTS
        return;
    }

    mach_port_t caller_port = in_msg->msgh_remote_port;
    int32_t target_cid      = *(int32_t *)((uint8_t *)in_msg + 0x20);

    CGXConnection *caller_conn = CGXConnectionForPort(caller_port);
    CGXConnection *target_conn = CGXConnectionForConnectionID(target_cid);

    // Caller Authorization Check: Checks bit 1 of byte 0x8b (bit 25 of uint32 at 0x88)
    uint8_t caller_flag_byte = *(uint8_t *)((uint8_t *)caller_conn + 0x8b);
    if ((caller_flag_byte & 0x02) == 0) {
        // Caller is NOT a Universal Connection: silent rejection
        ((mig_reply_error_t *)out_msg)->RetCode = 0;
        return;
    }

    if (target_conn == NULL) {
        ((mig_reply_error_t *)out_msg)->RetCode = 0;
        return;
    }

    // Unconditional Bit 25 grant on target connection!
    *(uint32_t *)((uint8_t *)target_conn + 0x88) |= 0x02000000;

    os_log(WSLogDefault, 
           "Conn 0x%x, PID %d set as additional universal connection by conn 0x%x for session %d %s console",
           target_conn->id, target_conn->pid, caller_conn->id,
           target_conn->session_id, target_conn->is_on_console ? "on" : "off");

    ((mig_reply_error_t *)out_msg)->RetCode = 0;
}
```

### 4.2 The Architectural Power of Delegation (MIG 30002)
Because WindowServer does not verify the target connection's entitlements or audit token, **any process possessing Bit 25 can grant full Universal Ownership to any other process simply by knowing its connection ID (`cid`)**.
- A privileged root daemon or SIP-exempt coordinator can claim ownership and delegate Bit 25 to unprivileged UI helper processes, worker threads, or test runners.
- Helper processes immediately gain full rights to mutate all system windows without triggering AMFI violations or requiring SIP disabling on individual binaries.

---

## 5. Empirical Live System Log Evidence (macOS 27.2 Host)

Dynamic testing with `omniblackd --probe-primitives` against live WindowServer (PID 621) produced verbatim proof of the two-stage logic:

### Experiment 1: Unentitled Binary Execution
- Target binary signed without `com.apple.private.skylight.universal-owner`.
- Command: `.build/debug/omniblackd --probe-primitives`
- **Result**: `Universal Owner claim rejected or unverified. Status code: 1002` (`kCGErrorCannotComplete`).
- **Verbatim WindowServer System Log**:
  ```text
  WindowServer: (SkyLight) [com.apple.SkyLight:default] Untrusted client (pid=3606) attempted to become universal owner.
  ```
- **Analysis**: Barrier A rejected the caller at the entitlement verification stage.

### Experiment 2: Entitled Binary Execution while Dock.app is Running
- Target binary ad-hoc signed with `entitlements.plist` containing `com.apple.private.skylight.universal-owner = true` under NVRAM `amfi_get_out_of_my_way=1`.
- Command: `.build/debug/omniblackd --probe-primitives`
- **Result**: `Universal Owner claim rejected or unverified. Status code: 1000` (`kCGErrorIllegalArgument`).
- **Verbatim WindowServer System Log Captured via `/usr/bin/log`**:
  ```text
  2026-09-22 09:27:25.538054-0400 WindowServer: (SkyLight) [com.apple.SkyLight:default] 
  Conn 0xaec93, PID 3621: There is already a universal owner, conn 0x6a503, PID 1387, session 257 on console
  ```
- Inspecting PID 1387 via `ps -p 1387`:
  ```text
  /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock
  ```
- **Analysis**:
  1. The caller **successfully passed** Barrier A's entitlement check (`status != 1002`).
  2. The caller reached the exclusivity check, which detected `Dock.app` (PID 1387) already registered as the session's primary owner (`_sUniversalOwnerConnectionID == 0x6a503`), returning error `1000`.

---

## 6. Operational Capability Matrix

| Subsystem | Unentitled Behavior | Universal Owner Behavior (Bit 25 Asserted) |
|---|---|---|
| **Window Manipulation** | Foreign window mutations fail Barrier B (`connection_holds_rights_on_window`), returning `1000`. Requires high-latency public `AXUIElement` mutations. | Instantaneous, atomic cross-process window movement, sizing, and transforms via `SLSTransactionSetWindowTransform` and `SLSTransactionSetWindowLockedBounds` at 120Hz. |
| **Spaces Switching** | Read-only queries (`SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`). Space switching requires UI simulation. | Direct space association via `SLSTransactionMoveWindowsToManagedSpace`, animated display binding via `SLSTransactionSetManagedDisplayCurrentSpace` (Opcode 0x2A), and display sync assertion (`0x2B`). |
| **System Gestures** | Input events flow sequentially down AppKit/Carbon responder chains; event taps subject to TCC timeout disablement. | Authorizes `SLSWindowRegisterForSystemGestures` (bit 27). Multi-touch gesture frames captured with zero timeout risk. |
| **Layer Stacking** | Window levels clamped to standard client tiers (`kCGNormalWindowLevel` to `kCGFloatingWindowLevel`). | Arbitrary layer placement across all 18 tiers, including `kCGDesktopWindowLevel` and `kCGDockWindowLevel`. |
| **System Opacity** | Client-only opacity (`SLSTransactionSetWindowAlpha`). | Global system-level opacity override (`SLSTransactionSetWindowSystemAlpha`). |

---

## 7. OmniBlack Deployment Strategies

Based on these discoveries, OmniBlack adopts a two-tier operational model:

### 1. Stock macOS / Production Mode (SIP Enabled)
- Under SIP, Apple's native `Dock.app` cannot be unloaded, and third-party binaries cannot hold `com.apple.private.skylight.universal-owner`.
- OmniBlack operates in **Hybrid Mode**:
  - Uses unentitled SkyLight private SPIs (`SLSCopyManagedDisplaySpaces`, `SLSGetWindowLevel`, `SLSWindowIteratorGetTags`) for microsecond-fast state queries.
  - Controls native border panels and status bars atomically via `SLSTransaction`.
  - Mutates foreign windows via private `_SLPSSetFrontProcessWithOptions` and fallback accessibility APIs.

### 2. Research / Standalone Desktop Environment (SIP Disabled)
- In a research environment with NVRAM `amfi_get_out_of_my_way=1`:
  1. Unload Apple's Dock agent via `scripts/dock_unload.sh`:
     ```bash
     launchctl unload /System/Library/LaunchAgents/com.apple.Dock.plist
     ```
  2. Launch `omniblackd` signed with `com.apple.private.skylight.universal-owner`.
  3. `omniblackd` executes `SLSSetUniversalOwner`, claims `_sUniversalOwnerConnectionID`, and acquires Bit 25.
  4. `omniblackd` hosts the `com.apple.dock.server` Mach responder (all 52 MIG routines).
  5. `omniblackd` delegates Bit 25 to worker threads and helper tools via MIG routine 30002 (`_XSetOtherUniversalConnection`), enabling complete, instantaneous, standalone window manager independence.
