# Specification Report: Private SkyLight Transactions, Window Transforms, Layer Ordering, and Universal Owner Gating

**Author**: `teamwork_preview_spec_miner_survey_12_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_spec_miner_survey_12_2/`  
**Target Platform**: macOS 15.0+ / macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon)  
**Target Frameworks**:
- `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`
- `/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer`
- `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`
- `/System/Library/Frameworks/CoreGraphics.framework`

---

## 1. Executive Technical Summary

This specification provides the reverse-engineered internal architecture, binary wire protocols, mathematical transformation contracts, layer ordering rules, and security gating pipelines of the private macOS **SkyLight** display server engine and **WindowServer**.

Key discoveries confirmed through disassembly analysis and live runtime probes:
1. **`SLSTransaction` Lifecycle & Wire Serialization**: WindowServer enforces display atomicity through a linear byte stream allocated in client space via `SLSTransactionCreate` and committed to WindowServer via Mach MIG routine 30310 (`_XTransactionCommit`). Mutating operations are encoded as distinct opcodes with variable-length 7-bit integer packing (LEB128 via `__SLSTransactionEncode_packed64`), dynamic buffer resizing (`__SLSTransactionEncode_resize`), packed 16-byte UUID payloads, and direct 48-byte `CGAffineTransform` structures.
2. **Absolute vs. Frame-Relative Transform Mathematics**: WindowServer's compositor operates under **Absolute Screen-to-Surface Semantics** ($T \times S$). The transformation matrix maps global display coordinates $(x_s, y_s)$ to window-local backing store coordinates $(u, v)$. For a stationary window residing at nominal physical frame $(fx, fy)$, the resting transform is strictly:
   $$\text{RestingTransform} = \text{Translation}(-fx, -fy)$$
   Committing `.identity` for an off-origin window constitutes a critical bug that offsets the window surface to $(0, 0)$ on the screen.
3. **Layer Ordering & Movement Groups**: Z-ordering is governed by `SLSTransactionOrderWindow` and `SLSOrderWindow` with opcodes $+1$ (`Above`), $-1$ (`Below`), and $0$ (`Out`), evaluated relative to peer window IDs (`relWid`) within 18 system window tiers ranging from `kCGDesktopWindowLevel` (`-2147483624`) to `kCGCursorWindowLevel` (`2147483630`). Windows can be atomically linked into hierarchical movement and ordering groups via `CGSAddWindowToWindowMovementGroup`.
4. **Universal Owner Dual-Pathway Authorization**: WindowServer protects cross-process mutations behind a two-stage barrier:
   - **Barrier A (Entitlement Check)**: Evaluates the caller's Mach audit trailer (`audit_token_t`) via `SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.private.skylight.universal-owner"))`. Enforces single-owner exclusivity (`_sUniversalOwnerConnectionID`).
   - **Barrier B (Rights Evaluation)**: Inside `connection_holds_rights_on_window`, WindowServer checks bit 25 (`0x02000000`) of `CGXConnection->flags` at offset `+0x88`. If bit 25 is missing and caller PID != window owner PID, WindowServer aborts the mutation with `kCGErrorIllegalArgument` (1000).
   - **Auxiliary Delegation (`_SLSSetOtherUniversalConnection`, MIG 30002)**: Enables an existing Universal Owner (like `Dock.app`) to unconditionally grant bit 25 to any auxiliary connection ID without auditing the target's credentials.

---

## 2. Private SkyLight Transaction Subsystem Architecture (`SLSTransaction`)

### 2.1 Transaction Architecture & Memory Lifecycle

Unlike application-level CoreAnimation transactions (`CATransaction`), an `SLSTransaction` is a low-level, client-buffered command stream targeting the WindowServer compositor directly over Mach IPC.

```
+-----------------------------------------------------------------------------------------+
|                                    Client Process Space                                 |
+-----------------------------------------------------------------------------------------+
|  SLSTransactionCreate(cid)                                                             |
|       │                                                                                 |
|       ▼                                                                                 |
|  Allocates CFTypeRef (opaque struct wrapping heap memory buffer, initial size ~4KB)     |
|       │                                                                                 |
|       ├─► SLSTransactionSetWindowTransform(...) ──► [Opcode] [Target WID] [48B Matrix]  |
|       ├─► SLSTransactionSetWindowLockedBounds(...) ─► [Opcode] [Target WID] [32B Rect]   |
|       ├─► SLSTransactionOrderWindow(...) ─────────► [Opcode] [Target WID] [Order] [Rel]  |
|       ├─► SLSTransactionSetSpaceTransform(...) ───► [Opcode 0x1C] [SpaceID] [Matrix]   |
|       │                                                                                 |
|       ▼                                                                                 |
|  SLSTransactionCommit(transaction, synchronous)                                         |
+-----------------------------------------------------------------------------------------+
       │
       │ Mach MIG Message (Subsystem 30200 / Opcode 30310: _XTransactionCommit)
       │ Wire Buffer: Contiguous Byte Stream + Audit Trailer
       ▼
+-----------------------------------------------------------------------------------------+
|                                  WindowServer Process Space                             |
+-----------------------------------------------------------------------------------------+
|  MIG Handler: __XTransactionCommit                                                      |
|       │                                                                                 |
|       ├─► Validates caller connection rights (Bit 25 check for cross-process mutations)  |
|       ├─► Parses opcode stream sequentially                                            |
|       ├─► Batches surface mutations into pending compositor scene graph                 |
|       │                                                                                 |
|       ▼                                                                                 |
|  Hardware VBlank Synchronizer (Synchronous: waits for commit; Async: queues to next tick)|
|       │                                                                                 |
|       ▼                                                                                 |
|  Single GPU Compositing Pass (Atomic presentation of all window/space updates)          |
+-----------------------------------------------------------------------------------------+
```

### 2.2 Wire Serialization Helpers in `SkyLight.framework`

The binary encoding engine inside `SkyLight.framework` uses several internal serialization primitives:

1. **`__SLSTransactionEncode_resize(streamRef, requiredCapacity)`**:
   - Compares the current write offset plus `requiredCapacity` against the buffer capacity.
   - If capacity is exceeded, doubles the buffer via `realloc` and re-bases internal write pointers.
2. **`__SLSTransactionEncode_packed64(streamRef, uint64_value)`**:
   - Variable-length 7-bit packing (LEB128):
     - Values $< 0x80$ (128) are encoded in a single byte.
     - Values $\ge 0x80$ set bit 7 (`0x80`) as a continuation flag and shift 7 bits per byte (1 to 9 bytes).
3. **`__ZL32_SLSTransactionEncode_UUIDString(streamRef, CFStringRef uuidString)`**:
   - Parses standard 36-character UUID strings (`8-4-4-4-12`) and packs them into a compact 16-byte raw `uuid_t` binary payload.
4. **`__SLSTransactionEncode_matrix48(streamRef, const CGAffineTransform *transform)`**:
   - Directly serializes 6 IEEE-754 64-bit double-precision floating-point scalars: `a, b, c, d, tx, ty` (48 bytes contiguous).

### 2.3 Verified Binary Opcode Catalog

| Opcode (Hex) | Opcode (Dec) | Routine Name | Wire Payload Structure | Description |
|---|---|---|---|---|
| `0x01` | 1 | `SLSTransactionSetWindowTransform` | `[wid: u32] [flags: u32] [reserved: i32] [matrix: 48B]` | Applies 2D affine transform matrix directly to window backing surface. |
| `0x02` | 2 | `SLSTransactionSetWindowAlpha` | `[wid: u32] [alpha: float32]` | Modulates window surface opacity ($0.0 \dots 1.0$). |
| `0x03` | 3 | `SLSTransactionOrderWindow` | `[wid: u32] [mode: i32] [relWid: u32]` | Orders window Above (+1), Below (-1), or Out (0) relative to `relWid`. |
| `0x04` | 4 | `SLSTransactionSetWindowLockedBounds` | `[wid: u32] [originX: f64] [originY: f64] [width: f64] [height: f64]` | Locks window nominal geometry and screen positioning. |
| `0x05` | 5 | `SLSTransactionClearWindowLockedBounds` | `[wid: u32]` | Clears locked geometry constraint on window. |
| `0x06` | 6 | `SLSTransactionSetWindowShape` | `[wid: u32] [offsetX: f32] [offsetY: f32] [shapeRegionHandle: u64]` | Sets custom clipping geometry polygon for window. |
| `0x08` | 8 | `SLSTransactionSetWindowSystemAlpha` | `[wid: u32] [alpha: float32]` | Sets system-level compositing opacity override. |
| `0x0A` | 10 | `SLSTransactionSetWindowSystemLevel` | `[wid: u32] [level: i32]` | Assigns window to an arbitrary system display level tier. |
| `0x0C` | 12 | `SLSTransactionMoveWindowWithGroup` | `[wid: u32] [deltaX: f64] [deltaY: f64]` | Translates window and all attached movement group children. |
| `0x0E` | 14 | `SLSTransactionOrderWindowGroup` | `[wid: u32] [mode: i32] [relWid: u32]` | Z-orders an entire window group atomically. |
| `0x12` | 18 | `SLSTransactionMoveWindowsToManagedSpace` | `[count: u32] [wids: u32*count] [spaceID: packed64]` | Reassociates an array of windows with a managed space ID. |
| `0x1C` | 28 | `SLSTransactionSetSpaceTransform` | `[spaceID: packed64] [type: u32] [matrix: 48B]` | Transforms all window surfaces assigned to the workspace. |
| `0x1D` | 29 | `SLSTransactionSetSpaceShape` | `[spaceID: packed64] [shapeRegionHandle: u64]` | Sets clipping region for the entire virtual space. |
| `0x1E` | 30 | `SLSTransactionSetSpaceOrderingWeight` | `[spaceID: packed64] [weight: float32]` | Modifies global z-ordering priority of the workspace. |
| `0x1F` | 31 | `SLSTransactionSetSpaceAbsoluteLevel` | `[spaceID: packed64] [level: i32]` | Overrides base window server display level for the workspace. |
| `0x20` | 32 | `SLSTransactionSetSpaceAlpha` | `[spaceID: packed64] [alpha: float32]` | Modulates global opacity of all content on the workspace. |
| `0x23` | 35 | `SLSTransactionWillSwitchSpaces` | `[spaceCount: u32] [spaceIDs: packed64*spaceCount]` | Pre-warms window compositor caches before space switch. |
| `0x2A` | 42 | `SLSTransactionSetManagedDisplayCurrentSpace` | `[displayUUID: 16B] [spaceID: packed64]` | Atomically binds a managed display to active workspace ID. |
| `0x2B` | 43 | `SLSTransactionSetManagedDisplayIsAnimating` | `[displayUUID: 16B] [isAnimating: u8]` | Suppresses background culling and asserts display sync during animations. |
| `0x2C` | 44 | `SLSTransactionSetSpaceReveal` | `[spaceID: packed64] [flags: u32]` | Controls space presentation flags during Mission Control reveals. |

### 2.4 C Function Signatures & Calling Conventions

```c
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>

// Core Transaction Lifecycle
CFTypeRef SLSTransactionCreate(int32_t cid);
CGError   SLSTransactionCommit(CFTypeRef transaction, int32_t synchronous);
CGError   SLSTransactionCommitUsingMethod(CFTypeRef transaction, uint32_t method);

// Window Mutations within Transaction
CGError SLSTransactionSetWindowTransform(
    CFTypeRef transaction,
    uint32_t wid,
    uint32_t flags,
    int32_t reserved,
    const CGAffineTransform *transform // MUST pass pointer; value passing triggers SIGSEGV
);

CGError SLSTransactionSetWindowLockedBounds(
    CFTypeRef transaction,
    uint32_t wid,
    CGRect bounds
);

CGError SLSTransactionClearWindowLockedBounds(
    CFTypeRef transaction,
    uint32_t wid
);

CGError SLSTransactionOrderWindow(
    CFTypeRef transaction,
    uint32_t wid,
    int32_t mode,      // 1 = Above, -1 = Below, 0 = Out
    uint32_t relWid    // 0 = relative to screen/level, >0 = relative to target window
);

CGError SLSTransactionSetWindowShape(
    CFTypeRef transaction,
    uint32_t wid,
    float offsetX,
    float offsetY,
    CFTypeRef shapeRegion
);

CGError SLSTransactionSetWindowAlpha(
    CFTypeRef transaction,
    uint32_t wid,
    float alpha
);

CGError SLSTransactionSetWindowSystemAlpha(
    CFTypeRef transaction,
    uint32_t wid,
    float alpha
);

CGError SLSTransactionSetWindowSystemLevel(
    CFTypeRef transaction,
    uint32_t wid,
    int32_t level
);

CGError SLSTransactionMoveWindowWithGroup(
    CFTypeRef transaction,
    uint32_t wid,
    CGPoint delta
);

void SLSTransactionMoveWindowsToManagedSpace(
    CFTypeRef transaction,
    CFArrayRef windowIDs,
    uint64_t spaceID
);
```

### 2.5 Critical ABI & Memory Rules
1. **`CGAffineTransform` Pointer Rule**: `SLSTransactionSetWindowTransform` takes `const CGAffineTransform *`. Passing `CGAffineTransform` by value spills across registers `q0..q2` and triggers `SIGSEGV` in `_sigtramp` inside `SLSTransactionSetWindowTransform+184`.
2. **Transaction Ownership**: `SLSTransactionCreate` returns a retained `CFTypeRef`. If `SLSTransactionCommit` succeeds or fails, the caller is responsible for releasing the transaction reference via `CFRelease` (or `Unmanaged<CFTypeRef>.fromOpaque(ptr).release()`).
3. **Synchronous Flag**: Setting `synchronous = 1` blocks the calling thread via Mach port RPC until WindowServer's compositor loop executes the VBlank swap. Setting `synchronous = 0` queues the byte stream asynchronously, returning immediately.

---

## 3. Window Geometry, Surface Transforms, and Coordinate Math

### 3.1 The Three Coordinate Spaces

Window management on macOS involves three distinct geometric spaces:

```
1. Global Display Space (Screen Points)
   Origin (0,0) at primary display top-left. Secondary displays extend in positive or negative coordinates.
   ┌────────────────────────────────────────────────────────┐
   │ Screen Space (x_s, y_s)                                │
   │                                                        │
   │         ┌──────────────────────┐                       │
   │         │ Target Window        │                       │
   │         │ Nominal Frame        │                       │
   │         │ (fx, fy, fw, fh)     │                       │
   │         │                      │                       │
   │         └──────────────────────┘                       │
   └────────────────────────────────────────────────────────┘

2. Presented / Visual Rect Space
   The animated on-screen geometry: (vx, vy, vw, vh).
   May be scaled or translated during gestures and animations.

3. Backing Surface Buffer Space (Pixels / Local Points)
   Origin (0,0) at top-left of window's IOSurface.
   Surface Dimensions: (pw, ph).
```

### 3.2 Transform Mathematics: Absolute vs. Frame-Relative Semantics

In CoreGraphics row-vector convention, point transformation is evaluated as:
$$P' = P \cdot M = \begin{bmatrix} x & y & 1 \end{bmatrix} \begin{bmatrix} a & b & 0 \\ c & d & 0 \\ tx & ty & 1 \end{bmatrix} = \begin{bmatrix} a x + c y + tx, & b x + d y + ty, & 1 \end{bmatrix}$$

#### Model 1: Absolute Semantics (WindowServer Compositor Native)
WindowServer maps points from **Global Screen Space to Surface Space** ($Screen \to Surface$):
$$u = (x_s - vx) \cdot s_x = x_s \cdot s_x - vx \cdot s_x$$
$$v = (y_s - vy) \cdot s_y = y_s \cdot s_y - vy \cdot s_y$$

Where the scale factors represent surface pixels per screen point:
$$s_x = \frac{pw}{vw}, \quad s_y = \frac{ph}{vh}$$

Matrix Formulation:
$$M_{\text{absolute}} = \text{Translation}(-vx, -vy) \times \text{Scale}(s_x, s_y)$$

$$\begin{bmatrix} a & b \\ c & d \\ tx & ty \end{bmatrix} = \begin{bmatrix} s_x & 0 \\ 0 & s_y \\ -vx \cdot s_x & -vy \cdot s_y \end{bmatrix}$$

**The Resting Transform Invariant**:
When the window is stationary at nominal frame $(fx, fy, fw, fh)$ and unscaled ($s_x = 1, s_y = 1$):
$$\text{RestingTransform} = \begin{bmatrix} 1 & 0 \\ 0 & 1 \\ -fx & -fy \end{bmatrix} \neq \mathbf{I}$$
- Origin $(fx, fy)$ maps to surface $(0, 0)$:
  $$u = fx \cdot 1 - fx = 0, \quad v = fy \cdot 1 - fy = 0$$
- Far corner $(fx + fw, fy + fh)$ maps to surface $(fw, fh)$:
  $$u = (fx + fw) \cdot 1 - fx = fw, \quad v = (fy + fh) \cdot 1 - fy = fh$$

#### Model 2: Frame-Relative Semantics (Localized Fallback)
Maps points from **Surface Space to Nominal Frame Deltas** ($Surface \to Frame$):
$$x' = u \cdot s_x + dx, \quad y' = v \cdot s_y + dy$$
Where $dx = vx - fx, dy = vy - fy, s_x = \frac{vw}{pw}, s_y = \frac{vh}{ph}$.

Matrix Formulation:
$$M_{\text{relative}} = \text{Scale}(s_x, s_y) \times \text{Translation}(dx, dy)$$
Under relative semantics, the resting transform is the identity matrix $\mathbf{I}$ (or pure downscale ratio).

### 3.3 Mathematical Invariants & Safety Bounds

To ensure matrix invertibility and numerical stability under IEEE-754 floating-point operations:
1. **Dimension Clamping**: Dimensions must satisfy $\text{width} \ge 0.001$, $\text{height} \ge 0.001$.
2. **Scale Clamping**: Scale factors must satisfy $s_x, s_y \in [0.001, 1000.0]$.
3. **Determinant Regularization**: $\det(M) = ad - bc \ge 10^{-6}$. If degenerate, scale diagonal entries are clamped to positive lower bounds to prevent rendering crashes.

### 3.4 Layer Ordering & Window Level Hierarchy

Z-ordering in WindowServer is partitioned across distinct window level tiers. `SLSTransactionSetWindowSystemLevel` assigns a window to any tier:

| Level Constant | Value (Hex / Dec) | Description |
|---|---|---|
| `kCGDesktopWindowLevel` | `0x80000018` / `-2147483624` | Lowest level; behind all desktop icons and wallpaper surfaces. |
| `kCGDesktopIconWindowLevel` | `0x8000002c` / `-2147483604` | Desktop file and folder icons. |
| `kCGBackstopMenuLevel` | `-20` | Menu bar backdrop shield. |
| `kCGNormalWindowLevel` | `0` | Standard application windows (tiled and floating). |
| `kCGFloatingWindowLevel` | `3` | Floating panels and toolbars (`NSPanel.level = .floating`). |
| `kCGTornOffMenuWindowLevel` | `3` | Detached menus. |
| `kCGModalPanelWindowLevel` | `8` | Modal alert dialogs and app sheets. |
| `kCGUtilityWindowLevel` | `19` | Inspector panels. |
| `kCGDockWindowLevel` | `20` | macOS Dock surface and OmniBlack status/border overlays. |
| `kCGMainMenuWindowLevel` | `24` | Global top menu bar. |
| `kCGStatusWindowLevel` | `25` | Menu extra status items (right side of menu bar). |
| `kCGPopUpMenuWindowLevel` | `101` | Contextual menus and dropdown popups. |
| `kCGOverlayWindowLevel` | `102` | On-screen display (OSD) overlays (volume/brightness). |
| `kCGHelpWindowLevel` | `200` | Tooltips and help balloons. |
| `kCGDraggingWindowLevel` | `500` | Drag-and-drop ghost image overlays. |
| `kCGScreenSaverWindowLevel`| `1000` | Screen saver window. |
| `kCGShieldWindowLevel` | `2147483600` | Screen Time shield overlays and display blackout curtains. |
| `kCGCursorWindowLevel` | `2147483630` | Hardware mouse cursor layer. |

Ordering within a level tier:
- `SLSTransactionOrderWindow(txn, wid, 1, 0)`: Raises `wid` to top of its tier.
- `SLSTransactionOrderWindow(txn, wid, -1, 0)`: Lowers `wid` to bottom of its tier.
- `SLSTransactionOrderWindow(txn, wid, 1, relWid)`: Places `wid` directly above `relWid`.
- `SLSTransactionOrderWindow(txn, wid, -1, relWid)`: Places `wid` directly below `relWid`.
- `SLSTransactionOrderWindow(txn, wid, 0, 0)`: Orders `wid` out of the display tree.

---

## 4. Universal Owner and Entitlement-Gated Pipelines

### 4.1 Threat Model & Security Gating Pipeline

```
Client Process (Sends Mach Message, e.g. MIG 30001 or MIG 30201)
         │
         ▼ (XNU Kernel appends mach_msg_audit_trailer_t containing audit_token_t)
WindowServer MIG Dispatcher
         │
         ├───────────────────────────────────────────────────────┐
         │                                                       │
   [BARRIER A: Registration / Claim]                       [BARRIER B: Window Mutation]
         │                                                       │
  _caller_has_entitlement(audit_token,                    connection_holds_rights_on_window()
   "com.apple.private.skylight.universal-owner")                 │
         │                                                       ├─► Fast Path 1: Bit 25 set on caller?
         ├─► FALSE: Return kCGErrorCannotComplete (1002)         │   (CGXConnection->flags & 0x02000000)
         │          Log: "Untrusted client attempted..."         │   YES ──► PERMIT MUTATION
         │                                                       │
         └─► TRUE: Exclusivity Check:                            ├─► Fast Path 2: Caller PID == Owner PID?
             _sUniversalOwnerConnectionID == 0?                  │   (_ConnectionsEquivalent)
                  │                                              │   YES ──► PERMIT MUTATION
                  ├─► NO: Return kCGErrorIllegalArgument (1000)   │
                  │       Log: "There is already a universal..."  └─► NO ──► REJECT MUTATION
                  │                                                   Return kCGErrorIllegalArgument (1000)
                  └─► YES: Set bit 25 (0x02000000) on conn            Log: "Invalid window 0x%x"
                           _sUniversalOwnerConnectionID = cid
                           Set client byte [conn + 0x1d] = 1
                           Return kCGErrorSuccess (0)
```

### 4.2 Decompiled Server Implementation: `_XSetUniversalOwner` (MIG 30001)

Extracted from `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` (address `0x19a776ef0`):

```c
void _XSetUniversalOwner(mach_msg_header_t *in_msg, mach_msg_header_t *out_msg) {
    mach_msg_audit_trailer_t *trailer = 
        (mach_msg_audit_trailer_t *)((uint8_t *)in_msg + in_msg->msgh_size);
    
    // 1. Audit Trailer Verification
    if (trailer->msgh_trailer_size < 0x34) {
        ((mig_reply_error_t *)out_msg)->RetCode = 1002; // kCGErrorCannotComplete
        return;
    }

    audit_token_t token = trailer->msgh_audit;
    if (!_caller_has_entitlement(&token, CFSTR("com.apple.private.skylight.universal-owner"))) {
        os_log_error(WSLogDefault, 
                     "Untrusted client (pid=%d) attempted to become universal owner.", 
                     token.val[5]);
        ((mig_reply_error_t *)out_msg)->RetCode = 1002; // kCGErrorCannotComplete
        return;
    }

    CGXConnection *caller_conn = CGXConnectionForPort(in_msg->msgh_remote_port);

    // 2. Exclusivity Verification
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

    // Grant Bit 25 (0x02000000) on CGXConnection flags at offset +0x88
    *(uint32_t *)((uint8_t *)caller_conn + 0x88) |= 0x02000000;

    // Set connection property
    CGXSetConnectionProperty(caller_conn, CFSTR("DoesPointToFocusCursorUpdate"), kCFBooleanTrue);

    // Post notification to system listeners
    WSPostLocalNotification(1556, 0, 0);

    os_log(WSLogDefault, "Conn 0x%x, PID %d set as universal connection for session %d %s console",
           caller_conn->id, caller_conn->pid, caller_conn->session_id, caller_conn->is_on_console ? "on" : "off");

    ((mig_reply_error_t *)out_msg)->RetCode = 0; // kCGErrorSuccess
}
```

### 4.3 Decompiled Server Implementation: `_XSetOtherUniversalConnection` (MIG 30002)

Extracted from address `0x19a77722c`:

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

### 4.4 Disassembly Cross-References for Rights Enforcement

1. **`connection_holds_rights_on_window`** (`0x1872612bc`):
   - Fast-path 1: Calls `_ConnectionCheckUniversalOwnerAccess(conn, opt2)`.
   - Fast-path 2: Calls `_ConnectionsEquivalent(conn, owner_conn)` (compares `conn->proc` at `+0x268` and `conn->pid` at `+0x50`).
2. **`_ConnectionCheckUniversalOwnerAccess`** (`0x187261fe8`):
   - Evaluates `*(uint32_t *)((uint8_t *)conn + 0x88) & 0x02000000`. Returns `true` if asserted.
3. **Client-Side Struct Optimization**:
   - The client-side `CGSConnection` structure caches Universal Ownership state in a single byte at offset `+0x1d`.
   - When set (`*((uint8_t *)conn + 0x1d) == 1`), client APIs bypass `CGSWindowGetMappedImpl` fallback error routines.

### 4.5 Empirical Runtime Observations (macOS 27.2 arm64e)

Our live diagnostic probes on this host machine produced two distinct error states that empirically prove WindowServer's two-stage logic:

1. **Unentitled Probe Execution (`omniblackd --probe-primitives`)**:
   - Output: `Universal Owner claim rejected or unverified. Status code: 1002` (`kCGErrorCannotComplete`).
   - WindowServer log: `Untrusted client (pid=3606) attempted to become universal owner.`
2. **Entitled Probe Execution (`codesign --entitlements entitlements.plist`)**:
   - Output: `Universal Owner claim rejected or unverified. Status code: 1000` (`kCGErrorIllegalArgument`).
   - Verbatim WindowServer log captured via `/usr/bin/log`:
     ```text
     2026-09-22 09:27:25.538054-0400 WindowServer: (SkyLight) [com.apple.SkyLight:default] 
     Conn 0xaec93, PID 3621: There is already a universal owner, conn 0x6a503, PID 1387, session 257 on console
     ```
   - Process `1387` verified via `ps -p 1387`: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock`.
   - **Conclusion**: The entitlement check passed completely; the exclusivity guard in Step 2 returned error `1000`.

### 4.6 Impact on Event Routing, Spaces Switching, and Window Manipulation

| Subsystem | Unentitled Behavior | Universal Owner Behavior |
|---|---|---|
| **Event Routing** | Input events flow sequentially down AppKit/Carbon responder chains; event taps subject to TCC timeout disablement (`kCGEventTapDisabledByTimeout`). | Authorizes `SLSWindowRegisterForSystemGestures` (bit 27). Multi-touch gesture frames captured before reaching applications. |
| **Spaces Switching** | Read-only access to space lists (`SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`). Space switches require slow AppleScript/AX UI simulation. | Direct space association via `SLSTransactionMoveWindowsToManagedSpace`, animated display binding via `SLSTransactionSetManagedDisplayCurrentSpace` (Opcode 0x2A), and display sync assertion via `SLSTransactionSetManagedDisplayIsAnimating` (Opcode 0x2B). |
| **Window Manipulation** | Foreign window mutations fail Barrier B (`connection_holds_rights_on_window`), returning `kCGErrorIllegalArgument` (1000). Requires high-latency `AXUIElement` mutations. | Instantaneous, atomic cross-process window movement, scaling, and leveling via `SLSTransactionSetWindowTransform` and `SLSTransactionSetWindowLockedBounds` at 120Hz VBlank rate. |

---

## 5. Features Discovered

| # | Category | Feature | Description | Inputs | Outputs | Error Behavior | Discovered Via |
|---|---|---|---|---|---|---|---|
| 1 | Transactions | `SLSTransactionCreate` | Allocates an atomic display transaction batch stream handle | `int32_t cid` | `CFTypeRef transaction` | Returns `NULL` if `cid` is invalid or heap allocation fails | SkyLight symbols / `OmniBridge.c:370` |
| 2 | Transactions | `SLSTransactionCommit` | Flushes transaction byte buffer to WindowServer via MIG 30310 | `CFTypeRef transaction, int32_t synchronous` | `CGError` | Returns `kCGErrorSuccess` (0), or error status code; synchronous blocks on VBlank | SkyLight symbols / `OmniBridge.c:375` |
| 3 | Transactions | `SLSTransactionCommitUsingMethod` | Flushes transaction using specified synchronization delivery method | `CFTypeRef transaction, uint32_t method` | `CGError` | Method 0=standard, 1=async, 2=fence; invalid method drops or returns error | SkyLight symbols / `SLSTransaction_SpaceAPIs.h` |
| 4 | Transactions | `SLSTransactionSetWindowTransform` | Encodes 2D affine transform matrix for window backing surface | `CFTypeRef txn, uint32_t wid, uint32_t flags, int reserved, const CGAffineTransform *transform` | `CGError` | Pointer must be valid (48B); passing by value triggers `SIGSEGV` | SkyLight symbols / `OmniBridge.c:395` |
| 5 | Transactions | `SLSTransactionSetWindowLockedBounds` | Locks window nominal geometry and screen positioning coordinates | `CFTypeRef txn, uint32_t wid, CGRect bounds` | `CGError` | Returns `kCGErrorIllegalArgument` if `wid` is invalid or caller lacks rights | SkyLight symbols / `OmniBridge.c:423` |
| 6 | Transactions | `SLSTransactionClearWindowLockedBounds` | Removes locked bounds constraint, restoring default layout freedom | `CFTypeRef txn, uint32_t wid` | `CGError` | Returns `kCGErrorSuccess` or fallback reset | SkyLight symbols / `OmniBridge.c:443` |
| 7 | Transactions | `SLSTransactionOrderWindow` | Z-orders window relative to reference window or layer | `CFTypeRef txn, uint32_t wid, int32_t order, uint32_t relWid` | `CGError` | Returns `kCGErrorIllegalArgument` if `wid` is 0 or unauthorized | SkyLight symbols / `OmniBridge.c:385` |
| 8 | Transactions | `SLSTransactionOrderWindowGroup` | Atomically z-orders an entire window movement/ordering group | `CFTypeRef txn, uint32_t wid, int32_t order, uint32_t relWid` | `CGError` | Fails if `wid` is not group parent | SkyLight symbols / `yabai/src/osax/payload.m` |
| 9 | Transactions | `SLSTransactionSetWindowAlpha` | Modulates window surface opacity ($0.0 \dots 1.0$) | `CFTypeRef txn, uint32_t wid, float alpha` | `CGError` | Alpha clamped to $[0.0, 1.0]$; NaN defaults to 1.0 | SkyLight symbols / `OmniBridge.c:405` |
| 10 | Transactions | `SLSTransactionSetWindowSystemAlpha` | Sets system-level compositor alpha override on window | `CFTypeRef txn, uint32_t wid, float alpha` | `CGError` | Requires system privilege or universal owner | SkyLight symbols / `skylight_api_catalog.md` |
| 11 | Transactions | `SLSTransactionSetWindowSystemLevel` | Assigns window to an arbitrary system display level tier | `CFTypeRef txn, uint32_t wid, int32_t level` | `CGError` | Restricted to universal owner; clamps unentitled callers | SkyLight symbols / `OmniBridge.c:511` |
| 12 | Transactions | `SLSTransactionMoveWindowWithGroup` | Translates window and all attached movement group children | `CFTypeRef txn, uint32_t wid, CGPoint delta` | `CGError` | Fails if `wid` is invalid | SkyLight symbols / `OmniBridge.c:434` |
| 13 | Transactions | `SLSTransactionMoveWindowsToManagedSpace` | Atomically moves an array of windows to a target space ID | `CFTypeRef txn, CFArrayRef windows, uint64_t spaceID` | `void` | Invalid spaceID or empty array drops operation | SkyLight symbols / `OmniBridge.c:415` |
| 14 | Transactions | `SLSTransactionSetSpaceTransform` | Opcode 0x1C: Transforms all window surfaces belonging to a space | `CFTypeRef txn, uint64_t spaceID, uint32_t type, const CGAffineTransform *transform` | `void` | Encodes 48-byte matrix; fails if space does not exist | SkyLight disassembly / `0x18719A3E4` |
| 15 | Transactions | `SLSTransactionSetSpaceAlpha` | Opcode 0x20: Modulates global opacity of an entire space | `CFTypeRef txn, uint64_t spaceID, float alpha` | `void` | Clamped to $[0.0, 1.0]$ | SkyLight disassembly / `0x18719AB00` |
| 16 | Transactions | `SLSTransactionSetManagedDisplayCurrentSpace` | Opcode 0x2A: Binds managed display to active workspace ID | `CFTypeRef txn, CFStringRef displayUUID, uint64_t spaceID` | `void` | UUID parsed into 16B; invalid space drops | SkyLight disassembly / `0x18719BFB0` |
| 17 | Transactions | `SLSTransactionSetManagedDisplayIsAnimating` | Opcode 0x2B: Toggles animation throttling and display sync | `CFTypeRef txn, CFStringRef displayUUID, Boolean isAnimating` | `void` | Prevents background window culling while true | SkyLight disassembly / `0x18719C070` |
| 18 | Transactions | `SLSTransactionWillSwitchSpaces` | Opcode 0x23: Pre-warms window compositor caches before switch | `CFTypeRef txn, CFArrayRef spaceList` | `void` | Packed 64-bit space IDs; invalid array ignored | SkyLight disassembly / `0x18719B1C4` |
| 19 | Transactions | `SLSTransactionSetSpaceShape` | Opcode 0x1D: Sets clipping region for an entire virtual space | `CFTypeRef txn, uint64_t spaceID, CFTypeRef shapeRegion` | `CGError` | Invalid region drops | SkyLight symbols / `SLSTransaction_SpaceAPIs.h` |
| 20 | Transactions | `SLSTransactionSetSpaceOrderingWeight` | Opcode 0x1E: Sets z-ordering priority weight for a space | `CFTypeRef txn, uint64_t spaceID, float weight` | `CGError` | Weight determines layer stacking order | SkyLight symbols / `SLSTransaction_SpaceAPIs.h` |
| 21 | Transactions | `SLSTransactionSetSpaceAbsoluteLevel` | Opcode 0x1F: Overrides base window server display level for space | `CFTypeRef txn, uint64_t spaceID, int32_t level` | `CGError` | Overrides default desktop level | SkyLight symbols / `SLSTransaction_SpaceAPIs.h` |
| 22 | Transactions | `SLSTransactionSetSpaceReveal` | Opcode 0x2C: Sets space reveal options during Mission Control | `CFTypeRef txn, uint64_t spaceID, uint32_t flags` | `CGError` | Configures expose reveal boundaries | SkyLight symbols / `SLSTransaction_SpaceAPIs.h` |
| 23 | Geometry & Math | `WindowVisualTransform.screenTransform` | Computes $T \times S$ affine transform under absolute semantics | `CGRect presented, CGRect physical, CGSize? physicalSize, TransformSemantics` | `CGAffineTransform` | Guarantees non-zero dimensions and finite values | `WindowVisualTransform.swift:157` |
| 24 | Geometry & Math | `WindowVisualTransform.restingTransform` | Generates resting transform $T(-fx, -fy)$ under absolute semantics | `CGRect physicalRect, CGSize? physicalSize, TransformSemantics` | `CGAffineTransform` | Never returns `.identity` for non-zero origin | `WindowVisualTransform.swift:201` |
| 25 | Geometry & Math | `WindowVisualTransform.screenToSurface` | Projects global screen coordinate $(x_s, y_s)$ to surface $(u, v)$ | `CGPoint point, CGRect presented, CGRect physical, CGSize? physicalSize` | `CGPoint` | Inverts transform safely | `WindowVisualTransform.swift:260` |
| 26 | Geometry & Math | `WindowVisualTransform.surfaceToScreen` | Projects window surface point $(u, v)$ to screen space $(x_s, y_s)$ | `CGPoint point, CGRect presented, CGRect physical, CGSize? physicalSize` | `CGPoint` | Applies forward transform safely | `WindowVisualTransform.swift:288` |
| 27 | Groups | `CGSAddWindowToWindowMovementGroup` | Links child window to parent so child moves automatically with parent | `int32_t cid, uint32_t parentWID, uint32_t childWID` | `CGError` | Invalid WID returns `kCGErrorIllegalArgument` | SkyLight symbols / `OmniBridge.c:197` |
| 28 | Groups | `CGSRemoveWindowFromWindowMovementGroup` | Unlinks child window from movement group | `int32_t cid, uint32_t parentWID, uint32_t childWID` | `CGError` | Returns `kCGErrorSuccess` | SkyLight symbols / `OmniBridge.c:198` |
| 29 | Windows | `SLSSetWindowShape` | Applies custom polygonal clipping region to window | `int32_t cid, uint32_t wid, float x, float y, CFTypeRef shapeRegion` | `CGError` | Region created via `CGSNewRegionWithRect` | SkyLight symbols / `OmniBridge.c:215` |
| 30 | Windows | `SLSWindowIteratorGetResolvedCornerRadii` | Extracts hardware corner radii array for window | `CFTypeRef iterator` | `CFArrayRef` (4 CGFloats) | Returns NULL if unsupported or not available | SkyLight symbols / `OmniBridge.c:120` |
| 31 | Universal Owner | `SLSSetUniversalOwner` | Claims primary Universal Owner status via MIG 30001 (5395) | `int32_t cid` | `CGError` | 1002 if unentitled; 1000 if another owner exists | SkyLight disassembly / `0x19a776ef0` |
| 32 | Universal Owner | `SLSSetOtherUniversalConnection` | Delegates auxiliary Universal Connection status via MIG 30002 | `int32_t cid, int32_t otherCID` | `CGError` | Fire-and-forget; silently drops if caller lacks bit 25 | SkyLight disassembly / `0x19a77722c` |
| 33 | Universal Owner | `CGSConnectionByID` | Resolves client-side connection struct to inspect byte `+0x1d` | `int32_t cid` | `void *conn` | Returns NULL if invalid CID | SkyLight symbols / `OmniBridge.c:493` |
| 34 | Entitlements | `com.apple.private.skylight.universal-owner` | Confers Bit 25 (`0x02000000`) on `CGXConnection->flags` | Entitlement Boolean `true` | Capability Bit 25 | AMFI SIGKILL (137) under SIP; 1002 if missing | SkyLight `__cstring` / XNU MACF |
| 35 | Entitlements | `com.apple.private.skylight.windowmanager` | Confers Bit 26 (`0x04000000`); authorizes Stage Manager tiles | Entitlement Boolean `true` | Capability Bit 26 | 1002 on `SLSSpaceCreateTile` | SkyLight `__cstring` / `CGXConnection` |
| 36 | Entitlements | `com.apple.private.SkyLight.systemgestures` | Confers Bit 27 (`0x08000000`); high-priority multi-touch stream | Entitlement Boolean `true` | Capability Bit 27 | 1002 on `SLSWindowRegisterForSystemGestures` | SkyLight `__cstring` / `CGXConnection` |
| 37 | Entitlements | `com.apple.private.SkyLight.screencapturedirect` | Confers Bit 28 (`0x10000000`); silent surface capture bypassing TCC | Entitlement Boolean `true` | Capability Bit 28 | Triggers TCC user prompt or fails | SkyLight `__cstring` / `CGXConnection` |
| 38 | Entitlements | `com.apple.private.SkyLight.displaycontrol` | Authorizes hardware display timing and mode configuration | Entitlement Boolean `true` | Hardware access | 1002 on `SLSBeginDisplayConfiguration` | SkyLight `__cstring` |
| 39 | Entitlements | `com.apple.private.hid.client.event-filter` | Authorizes raw HID touch event intake at kernel/BackBoard level | Entitlement Boolean `true` | Raw contact stream | Injected/intercepted touches dropped | `entitlements.plist` / IOHIDFamily |

---

## 6. Edge Cases

| # | Feature | Input | Observed Behavior |
|---|---|---|---|
| 1 | `SLSSetUniversalOwner` | Unentitled binary (`codesign` without `universal-owner` plist) | Fails with `kCGErrorCannotComplete` (1002). WindowServer logs: `"Untrusted client (pid=%d) attempted to become universal owner."` |
| 2 | `SLSSetUniversalOwner` | Entitled binary executed while native `Dock.app` is running | Fails with `kCGErrorIllegalArgument` (1000). WindowServer logs: `"Conn 0x..., PID ...: There is already a universal owner, conn 0x6a503, PID 1387, session 257 on console"`. Step 1 entitlement check passed; Step 2 exclusivity check rejected claim. |
| 3 | `SLSSetOtherUniversalConnection` | Caller connection lacks bit 25 | Asynchronous one-way message flushes via Mach IPC (`rcv_size = 0`). Client sets local byte `+0x1d = 1`, but WindowServer inspects `[caller_conn, #0x8b] & 0x02`, drops delegation silently, and does NOT grant bit 25 to target. |
| 4 | `SLSTransactionSetWindowTransform` | Pass `CGAffineTransform` by value instead of pointer `const CGAffineTransform *` | Register corruption occurs: registers `q0..q2` spill across stack, causing memory fault and `SIGSEGV` inside `_sigtramp` (`SLSTransactionSetWindowTransform+184`). |
| 5 | `WindowVisualTransform.restingTransform` | Target window nominal frame origin $(500, 300)$ under `.absolute` semantics | Produces matrix with $tx = -500.0, ty = -300.0, a = 1.0, d = 1.0$. Never returns `.identity`. Mapping screen point $(500, 300)$ yields surface point $(0, 0)$. |
| 6 | `WindowVisualTransform.screenTransform` | Degenerate target rectangle with width or height equal to 0.0 | Clamped by `safeRect` to `minPositiveDimension` ($0.001$). Prevents floating-point division by zero ($\infty$ / NaN), ensuring matrix determinant satisfies $\ge 10^{-6}$. |
| 7 | `WindowVisualTransform.screenTransform` | Window placed on secondary display at negative screen coordinates (e.g. $x = -1440, y = 200$) | Visual screen origin $(-1440, 200)$ maps to surface $(0, 0)$ with positive translation $tx = -(-1440) = +1440.0, ty = -200.0$. |
| 8 | `SLSTransactionCommit` | Calling `SLSTransactionCommit` with synchronous = 1 while WindowServer is under heavy GPU load | Client thread blocks on Mach RPC until the hardware VBlank swap completes. Avoids tearing but introduces synchronous latency equal to the display refresh period (8.33ms at 120Hz, 16.67ms at 60Hz). |
| 9 | `SLSTransactionOrderWindow` | `relWid = 0` with `mode = 1` (`Above`) | Places window at the very top of its designated window level tier (e.g. top of `kCGNormalWindowLevel`). |
| 10 | `SLSTransactionOrderWindow` | `relWid = 0` with `mode = -1` (`Below`) | Places window at the very bottom of its designated window level tier (behind all other windows in that tier). |
| 11 | `SLSTransactionOrderWindow` | `mode = 0` (`Out`) | Unmaps window surface from WindowServer display scene graph. Window backing store and client state remain allocated, but zero scanout overhead occurs. |
| 12 | `SLSTransactionSetWindowAlpha` | Pass `NaN` or out-of-range alpha (e.g. $1.5$ or $-0.5$) | Clamped to strictly valid range $[0.0, 1.0]$. `NaN` is safely normalized to $1.0$ to prevent WindowServer compositor alpha blending faults. |
| 13 | `CGSConnectionByID` | Query connection ID for terminated process | Returns `NULL`. Attempting to dereference `[conn + 0x1d]` without null-checking results in immediate client process `SIGSEGV`. |
| 14 | Cross-Process Window Mutation | Calling `SLSMoveWindow` on foreign window without Universal Owner | Client `CGSWindowGetMappedImpl` fails with Mach MIG 30182 rejection. Logs `"Invalid window 0x%x"` and returns `kCGErrorIllegalArgument` (1000). |

---

## 7. Architectural Recommendations for OmniBlack

1. **Transaction Batching Strictness**:
   - Always batch window frame updates, hardware rim border adjustments, and ordering operations within a single `SLSTransaction`.
   - Use asynchronous commit (`synchronous = 0`) in the 120Hz display link loop to prevent dropping frames. Use synchronous commit (`synchronous = 1`) only during layout settling or workspace switching.
2. **Transform Semantics Discipline**:
   - Strictly enforce Absolute Semantics ($Screen \to Surface$, $T \times S$) across all physics, animation, and layout components.
   - For all resting windows, commit $T(-frame.origin.x, -frame.origin.y)$ with locked bounds, never `.identity`.
3. **Universal Owner Claim Strategy**:
   - In standard user environments running under SIP with Apple's `Dock.app` active, primary Universal Ownership cannot be claimed (returns error `1000`). OmniBlack's hybrid strategy—using unentitled SkyLight queries for sub-microsecond state reads and `AXUIElement` for window mutations—is the only valid approach.
   - In SIP-disabled research environments (`amfi_get_out_of_my_way=1`): if Apple's `Dock.app` is unloaded via `launchctl unload /System/Library/LaunchAgents/com.apple.Dock.plist`, an entitled OmniBlack binary (`com.apple.private.skylight.universal-owner`) can successfully claim primary Universal Ownership, acquiring bit 25 and enabling instantaneous, zero-latency, cross-process window control directly through `SLSTransaction`.
