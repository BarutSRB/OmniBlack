# Technical Survey & Implementation Plan: Requirement R2 (Mach IPC Real Dispatches)

**Author**: `teamwork_preview_explorer_survey_1`  
**Date**: September 18, 2026  
**Workspace**: `/Users/barut/OmniBlack`  
**Target Milestone**: Requirement R2 (Replace Mach IPC Dummy Stubs with Real Dispatches)  
**Host Architecture**: macOS (Darwin 27.2.0, arm64e), Apple Swift 6.4 (Swift 6 strict concurrency)

---

## 1. Executive Summary & Problem Boundary

### 1.1 Objective
Under the authoritative user request (2026-09-18T10:20:57Z) and PLAN.md Phase 1, OmniBlack claims universal ownership of the macOS Dock subsystem by binding to `com.apple.dock.server`. However, forensic auditing revealed that **51 of the 52 Mach MIG routines** (MsgIDs 96500–96518, 96520–96551) are currently blanket-intercepted by a static 36-byte `KERN_SUCCESS` stub in `Sources/OmniBridge/OmniBridge.c:456-465`.

As a result:
1. When AppKit or WindowServer requests window minimization (`96507`/`96508`), OmniBlack acknowledges success but does not parse the target window ID or notify the window manager. Windows remain stuck on screen or freeze their state.
2. When a minimized window is clicked or ordered restored (`96509`), the call is silently acknowledged with zero layout reconciliation in `DwindleLayoutEngine`.
3. Calls to wallpaper query (`96547`) receive an empty 36-byte status reply rather than the expected Out-Of-Line (OOL) data descriptor, causing client RPC deserialization failures.
4. Active MIG request logging is completely absent, blinding diagnostics and monitoring.

### 1.2 Investigation Methodology
To provide unshakeable ground-truth layouts, we bypassed secondary documentation and directly decompiled the host system binary `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (universal `arm64e` binary). We extracted the native MIG subsystem table (`mig_subsystem`) at file offset `0x2be650`, disassembled the unmarshalling server stubs (`0x1000af038`, `0x1000af354`, `0x1000af42c`, `0x100024774`, `0x1000b0388`, `0x1000b04dc`), and analyzed the exact argument registers, offsets, sizes, and descriptor expectations.

---

## 2. Audit of Current `OmniBridge_DockMachDemux` and the 51 Dummy Stubs

### 2.1 Current Implementation in `Sources/OmniBridge/OmniBridge.c`
In `OmniBridge.c:421-466`, incoming messages to `com.apple.dock.server` are processed by:

```c
boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t *reply) {
    if (!request || !reply) return FALSE;

    mach_msg_id_t msg_id = request->msgh_id;
    if (msg_id < DOCK_MIG_BASE_MSG_ID || msg_id > DOCK_MIG_MAX_MSG_ID) {
        /* Returns MIG_BAD_ID (-303) */
        ...
        return TRUE;
    }

    if (msg_id == DOCK_MSG_GET_RECT_AND_ORIENTATION) {
        /* 96519: Returns CGRectZero, orientation=1, pinning=2 */
        ...
        return TRUE;
    }

    /* Generic successful stub for all other 51 routines */
    OmniMIGSimpleReply *simpleReply = (OmniMIGSimpleReply *)reply;
    simpleReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
    simpleReply->head.msgh_size = sizeof(OmniMIGSimpleReply);
    simpleReply->head.msgh_remote_port = request->msgh_remote_port;
    simpleReply->head.msgh_local_port = MACH_PORT_NULL;
    simpleReply->head.msgh_id = msg_id + 100;
    simpleReply->ndr = NDR_record;
    simpleReply->retCode = KERN_SUCCESS;
    return TRUE;
}
```

### 2.2 Forensic Deficits
1. **Zero Argument Extraction**: The generic stub never casts `request` to any specific payload struct. Field values (`wid`, `order_window`, `operation`, `bundleID`, `display_id`) are discarded.
2. **Missing C-to-Swift Callback Hooks**: No function pointers, blocks, or notifier mechanisms exist to signal `OmniCore` or `DwindleLayoutEngine`.
3. **Protocol Violations on Complex Messages**:
   - Complex requests (such as 96507, 96508, 96548) contain Mach descriptors (`mach_msg_body_t` and `mach_msg_ool_descriptor_t`). If `msgh_remote_port` is NULL or if deallocation is requested, descriptor memory leaks or Mach port right leaks can occur.
   - Getter routines (such as 96547) expect a complex reply with an OOL memory descriptor (`MACH_MSGH_BITS_COMPLEX`). Returning a simple 36-byte status reply causes the calling client's MIG unmarshaller to fail with `MIG_TYPE_ERROR` (-305).
4. **Complete Absence of Logging**: Despite PLAN.md Phase 1.2 claiming routine logging, not a single line of `os_log`, `printf`, or telemetry exists in the demuxer.

---

## 3. Ground-Truth MIG Protocol & Exact C Struct Layouts

From our disassembly of `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` on Darwin 27.2.0 (macOS 15/Sequoia arm64e), the MIG subsystem table defines the following parameters for the target routines:

| MsgID | Routine Name | Server Stub | Argc | Descriptors | Min Req Size | Max Reply Size | Message Complexity |
|:---|:---|:---|:---:|:---:|:---:|:---:|:---|
| **96501** | `BounceAppTile` | `0x1000af038` | 11 | 0 | 40 / 44 B | 36 B | Simple |
| **96507** | `MinimizeWindowWithTitle` | `0x1000af354` | 15 | 1 | 72 B | 36 B | Complex (OOL Title) |
| **96508** | `MinimizeManyWindowsWithTitle` | `0x100024774` | 14 | 1 | 68 B | 36 B | Complex (OOL WIDs) |
| **96509** | `RestoreWindowWithOrder` | `0x1000af42c` | 15 | 0 | 56 B | 36 B | Simple |
| **96547** | `GetDesktopForDisplayAndSpace` | `0x1000b0388` | 14 | 0 | 48 B | 56 B | Complex Reply (OOL Path) |
| **96548** | `SetDesktopForDisplayAndSpace` | `0x1000b04dc` | 14 | 1 | 72 B | 36 B | Complex Request |

---

### 3.1 Routine 96501: `BounceAppTile`

#### Disassembly Evidence (`0x1000af038` calling `0x100056328`)
```assembly
00000001000af054 ldr  w8, [x0]            ; msgh_bits
00000001000af058 tbnz w8, #0x1f, ...      ; Must NOT be complex
00000001000af060 ldr  w21, [x0, #0x4]     ; w21 = msgh_size
00000001000af064 sub  w8, w21, #0x42d     ; Size validation (44 <= size <= 1068)
00000001000af070 ldr  w8, [x20, #0x24]    ; w8 = bundleIdLen (mach_msg_type_number_t at offset 36)
00000001000af0a8 add  x0, x20, #0x28     ; x0 = pointer to bundleId string (offset 40)
00000001000af118 ldr  w2, [x9, #0x428]    ; w2 = bounce_type (at offset 40 + round_up(bundleIdLen, 4))
00000001000af130 bl   0x100056328         ; Implementation: os_log "BounceAppTile bundleID=%s op=%d"
```

#### Exact C Request Struct Layout
```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t      head;           /* 24 bytes (offset 0x00..0x17) */
    NDR_record_t           ndr;            /*  8 bytes (offset 0x18..0x1F) */
    uint32_t               unused_pad;     /*  4 bytes (offset 0x20..0x23) */
    mach_msg_type_number_t bundleIdLen;    /*  4 bytes (offset 0x24..0x27) */
    char                   bundleId[1024]; /* Variable string, 4-byte aligned (offset 0x28..) */
    /* Following bundleId string at offset (0x28 + round_up(bundleIdLen, 4)):
       int32_t bounce_type; (1 = once/informational, 2 = continuous/critical) */
} OmniMIGBounceAppTileRequest;

/* Legacy / Alternative PSN Request Layout (when msgh_size == 40 or 44) */
typedef struct {
    mach_msg_header_t   head;           /* 24 bytes (0x00..0x17) */
    NDR_record_t        ndr;            /*  8 bytes (0x18..0x1F) */
    ProcessSerialNumber psn;            /*  8 bytes (0x20..0x27): highLong (4B), lowLong (4B) */
    int32_t             bounce_type;    /*  4 bytes (0x28..0x2B): 1 = once, 2 = continuous */
} OmniMIGBounceAppTilePSNRequest;
#pragma pack(pop)
```

#### Exact C Reply Struct Layout
```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t head;    /* 24 bytes: msgh_id = 96601, msgh_size = 36 */
    NDR_record_t      ndr;     /*  8 bytes: NDR_record */
    kern_return_t     retCode; /*  4 bytes: KERN_SUCCESS (0) (offset 0x20..0x23) */
} OmniMIGSimpleReply;
#pragma pack(pop)
```

---

### 3.2 Routine 96507: `MinimizeWindowWithTitle`

#### Disassembly Evidence (`0x1000af354` calling `0x1000568b8`)
```assembly
00000001000af36c ldr  w8, [x0]            ; msgh_bits
00000001000af370 tbz  w8, #0x1f, ...      ; MUST be complex (bit 31 == 1)
00000001000af374 ldr  w8, [x0, #0x18]     ; msgh_body.msgh_descriptor_count
00000001000af378 cmp  w8, #0x1            ; MUST have exactly 1 descriptor
00000001000af380 ldr  w8, [x0, #0x4]      ; msgh_size
00000001000af384 cmp  w8, #0x48           ; MUST be exactly 72 bytes (0x48)
00000001000af38c ldrb w8, [x0, #0x27]     ; title_desc.type
00000001000af390 cmp  w8, #0x1            ; MUST be MACH_MSG_OOL_DESCRIPTOR (1)
00000001000af398 ldr  w4, [x0, #0x28]     ; title_desc.size
00000001000af39c ldr  w8, [x0, #0x40]     ; titleCnt
00000001000af3a0 cmp  w4, w8              ; Verify title_desc.size == titleCnt
00000001000af3fc ldr  w2, [x0, #0x3c]     ; w2 = wid (Window ID at offset 0x3C = 60)
00000001000af400 ldur x3, [x0, #0x1c]     ; x3 = title string pointer (OOL address at 0x1C)
00000001000af404 ldr  w5, [x0, #0x44]     ; w5 = transaction_id (at offset 0x44 = 68)
00000001000af408 ldur x1, [x0, #0x34]     ; x1 = psn (ProcessSerialNumber at offset 0x34 = 52)
00000001000af420 bl   0x1000568b8         ; Implementation: os_log "MinimizeWindowWithTitle psn=(0x%x 0x%x) window=0x%x transaction_id=%d"
```

#### Exact C Request Struct Layout
```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t         head;           /* 24 bytes (offset 0x00..0x17) */
    mach_msg_body_t           body;           /*  4 bytes: msgh_descriptor_count = 1 (offset 0x18..0x1B) */
    mach_msg_ool_descriptor_t title_desc;     /* 16 bytes: address (8B), flags (4B), size (4B) (offset 0x1C..0x2B) */
    NDR_record_t              ndr;            /*  8 bytes (offset 0x2C..0x33) */
    ProcessSerialNumber       psn;            /*  8 bytes: highLong (4B), lowLong (4B) (offset 0x34..0x3B) */
    uint32_t                  wid;            /*  4 bytes: Window ID (offset 0x3C..0x3F) */
    mach_msg_type_number_t    titleCnt;       /*  4 bytes: Title byte length (offset 0x40..0x43) */
    uint32_t                  transaction_id; /*  4 bytes: WindowServer transaction ID (offset 0x44..0x47) */
} OmniMIGMinimizeWindowRequest;
#pragma pack(pop)
```
*Total Struct Size*: `24 + 4 + 16 + 8 + 8 + 4 + 4 + 4 = 72 bytes (0x48)`.  
*Reply*: `OmniMIGSimpleReply` (`msgh_id = 96607`, `msgh_size = 36`, `retCode = KERN_SUCCESS`).

---

### 3.3 Routine 96508: `MinimizeManyWindowsWithTitle`

#### Disassembly Evidence (`0x100024774` calling `0x1000253b4`)
```assembly
0000000100024790 tbz  w8, #0x1f, ...      ; MUST be complex
0000000100024794 ldr  w8, [x0, #0x18]     ; msgh_body.msgh_descriptor_count
0000000100024798 cmp  w8, #0x1            ; MUST have 1 descriptor
00000001000247a0 ldr  w8, [x0, #0x4]      ; msgh_size
00000001000247a4 cmp  w8, #0x44           ; MUST be 68 bytes (0x44)
00000001000247ac ldrb w8, [x0, #0x27]     ; wids_desc.type == MACH_MSG_OOL_DESCRIPTOR (1)
000000010002481c ldur x2, [x0, #0x1c]     ; x2 = pointer to uint32_t window ID array
0000000100024820 ldr  w4, [x0, #0x40]     ; w4 = transaction_id (offset 0x40 = 64)
0000000100024824 ldur x1, [x0, #0x34]     ; x1 = psn (offset 0x34 = 52)
```

#### Exact C Request Struct Layout
```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t         head;           /* 24 bytes (offset 0x00..0x17) */
    mach_msg_body_t           body;           /*  4 bytes: msgh_descriptor_count = 1 (offset 0x18..0x1B) */
    mach_msg_ool_descriptor_t wids_desc;      /* 16 bytes: address (uint32_t *), size (offset 0x1C..0x2B) */
    NDR_record_t              ndr;            /*  8 bytes (offset 0x2C..0x33) */
    ProcessSerialNumber       psn;            /*  8 bytes (offset 0x34..0x3B) */
    mach_msg_type_number_t    widsCnt;        /*  4 bytes: count of window IDs (offset 0x3C..0x3F) */
    uint32_t                  transaction_id; /*  4 bytes: WindowServer transaction ID (offset 0x40..0x43) */
} OmniMIGMinimizeManyWindowsRequest;
#pragma pack(pop)
```
*Total Struct Size*: `24 + 4 + 16 + 8 + 8 + 4 + 4 = 68 bytes (0x44)`.  
*Reply*: `OmniMIGSimpleReply` (`msgh_id = 96608`, `msgh_size = 36`, `retCode = KERN_SUCCESS`).

---

### 3.4 Routine 96509: `RestoreWindowWithOrder`

#### Disassembly Evidence (`0x1000af42c` calling `0x100057278`)
```assembly
00000001000af444 ldr  w8, [x0]            ; msgh_bits
00000001000af448 tbnz w8, #0x1f, ...      ; Must NOT be complex
00000001000af44c ldr  w8, [x0, #0x4]      ; msgh_size
00000001000af450 cmp  w8, #0x38           ; MUST be exactly 56 bytes (0x38)
00000001000af4ac ldr  x1, [x0, #0x20]     ; x1 = psn (ProcessSerialNumber at offset 0x20 = 32)
00000001000af4a4 ldp  w2, w3, [x0, #0x28] ; w2 = wid (offset 0x28 = 40), w3 = order_window (offset 0x2C = 44)
00000001000af4a8 ldp  w4, w5, [x0, #0x30] ; w4 = operation (offset 0x30 = 48), w5 = transaction_id (offset 0x34 = 52)
00000001000af4c4 bl   0x100057278         ; Implementation: os_log "RestoreWindowWithOrder psn=(0x%x 0x%x) window=0x%x order_window=0x%x operation=%d transaction_id=%d"
```

#### Exact C Request Struct Layout
```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t   head;           /* 24 bytes (offset 0x00..0x17) */
    NDR_record_t        ndr;            /*  8 bytes (offset 0x18..0x1F) */
    ProcessSerialNumber psn;            /*  8 bytes: owning application PSN (offset 0x20..0x27) */
    uint32_t            wid;            /*  4 bytes: Target Window ID to restore (offset 0x28..0x2B) */
    uint32_t            order_window;   /*  4 bytes: Relative reference Window ID (offset 0x2C..0x2F) */
    int32_t             operation;      /*  4 bytes: 1 = above, -1 = below, 0 = out (offset 0x30..0x33) */
    uint32_t            transaction_id; /*  4 bytes: WindowServer transaction ID (offset 0x34..0x37) */
} OmniMIGRestoreWindowRequest;
#pragma pack(pop)
```
*Total Struct Size*: `24 + 8 + 8 + 4 + 4 + 4 + 4 = 56 bytes (0x38)`.  
*Reply*: `OmniMIGSimpleReply` (`msgh_id = 96609`, `msgh_size = 36`, `retCode = KERN_SUCCESS`).

---

### 3.5 Routine 96547: `GetDesktopForDisplayAndSpace`

#### Disassembly Evidence (`0x1000b0388` calling `0x10009ee14`)
```assembly
00000001000b0474 ldr  w1, [x20, #0x20]    ; w1 = forDisplay (display_id at offset 0x20 = 32)
00000001000b0488 add  x2, x20, #0x2c     ; x2 = pointer to spaceUUID string (offset 0x2C = 44)
00000001000b0478 ldr  w3, [x9, #0x42c]    ; w3 = hasUUID (integer after spaceUUID string)
00000001000b0498 bl   0x10009ee14         ; Implementation: os_log "GetDesktopForDisplayAndSpace hasUUID:%d forSpace:%{public}s forDisplay:0x%x pid:%d"
...
00000001000b04c4 orr  w8, w8, #0x80000000 ; Reply msgh_bits |= MACH_MSGH_BITS_COMPLEX
00000001000b04c8 mov  w9, #0x38           ; Reply msgh_size = 56 bytes (0x38)
00000001000b04d0 mov  w8, #0x1            ; Reply msgh_descriptor_count = 1
```

#### Exact C Reply Struct Layout
```c
#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t         head;      /* 24 bytes (offset 0x00..0x17), msgh_bits has MACH_MSGH_BITS_COMPLEX */
    mach_msg_body_t           body;      /*  4 bytes: msgh_descriptor_count = 1 (offset 0x18..0x1B) */
    mach_msg_ool_descriptor_t path_desc; /* 16 bytes: address (8B), deallocate=0, copy=0, pad=0, type=1, size (4B) (offset 0x1C..0x2B) */
    NDR_record_t              ndr;       /*  8 bytes (offset 0x2C..0x33) */
    mach_msg_type_number_t    pathCnt;   /*  4 bytes: byte count of returned path (offset 0x34..0x37) */
} OmniMIGGetDesktopReply;
#pragma pack(pop)
```
*Total Struct Size*: `24 + 4 + 16 + 8 + 4 = 56 bytes (0x38)`.  
*Fallback Reply*: If no wallpaper is configured or error occurs, server returns `OmniMIGSimpleReply` (36 bytes) with `retCode = KERN_SUCCESS` or `KERN_FAILURE`.

---

### 3.6 Routine 96548: `SetDesktopForDisplayAndSpace`

#### Disassembly Evidence (`0x1000b04dc` calling `0x1000a869c`)
```assembly
00000001000b0500 tbnz w8, #0x1f, ...      ; MUST be complex (bit 31 == 1)
00000001000b053c cmp  w9, #0x1            ; MUST have 1 descriptor (OOL wallpaper data)
00000001000b0558 ldrb w8, [x20, #0x27]    ; Descriptor type MUST be MACH_MSG_OOL_DESCRIPTOR (1)
00000001000b0594 add  x23, x20, w9, uxtw  ; Resolves space UUID and display parameters
```
*Reply*: `OmniMIGSimpleReply` (36 bytes), `head.msgh_id = 96648`, `retCode = KERN_SUCCESS`.

---

## 4. High-Performance, Non-Blocking MIG Request Logging Architecture

### 4.1 The Performance Trap of Synchronous Logging
In `Phase5IntegrationTests.swift`, tests execute rapid bursts of **10,000 requests in 0.057s** (~175,000 req/s). Calling `printf()`, `NSLog()`, or blocking file I/O inside `OmniBridge_DockMachDemux` would introduce syscall lock contention, causing request processing latency to exceed the Mach 500ms timeout window and collapsing throughput by 100x–500x.

### 4.2 Non-Blocking Architecture: Dual-Tier Logging

```
Incoming Mach Message (dock_mach_server_loop)
          │
          ├──> Tier 1: Zero-Allocation Atomic Counters (Always Active, ~1ns)
          │             atomic_fetch_add_explicit(&s_mig_counts[msg_id - BASE], 1)
          │
          ├──> Tier 2: Apple os_log Unified Ring Buffer (Zero Allocation, Asynchronous)
          │             os_log_type_enabled(omni_log, type) check
          │             - State mutations (96501, 96507, 96509, 96548) -> OS_LOG_TYPE_DEFAULT
          │             - High-volume queries (96519) -> OS_LOG_TYPE_DEBUG (zero cost unless streaming)
          │
          └──> Tier 3: Lockless In-Memory Telemetry Ring Buffer (Inspection API)
                        Circular atomic buffer storing (timestamp, msg_id, wid, pid, status)
```

### 4.3 C Implementation Details in `OmniBridge.c`

```c
#include <os/log.h>
#include <stdatomic.h>

static os_log_t s_omni_mig_log = NULL;

/* Lockless Atomic Call Counters */
static _Atomic uint64_t s_mig_call_counts[DOCK_MIG_ROUTINE_COUNT];

/* Lockless Circular Telemetry Ring Buffer */
#define OMNI_MIG_TELEMETRY_CAPACITY 512
typedef struct {
    uint64_t      timestamp_mach;
    mach_msg_id_t msg_id;
    uint32_t      wid;
    int32_t       operation;
    kern_return_t ret_code;
    pid_t         client_pid;
} OmniMIGTelemetryRecord;

static OmniMIGTelemetryRecord s_telemetry_ring[OMNI_MIG_TELEMETRY_CAPACITY];
static _Atomic uint64_t s_telemetry_cursor = 0;

static inline void omni_mig_record_telemetry(mach_msg_id_t msg_id, uint32_t wid, int32_t op, kern_return_t ret, pid_t pid) {
    uint64_t slot = atomic_fetch_add_explicit(&s_telemetry_cursor, 1, memory_order_relaxed) % OMNI_MIG_TELEMETRY_CAPACITY;
    s_telemetry_ring[slot].timestamp_mach = mach_absolute_time();
    s_telemetry_ring[slot].msg_id = msg_id;
    s_telemetry_ring[slot].wid = wid;
    s_telemetry_ring[slot].operation = op;
    s_telemetry_ring[slot].ret_code = ret;
    s_telemetry_ring[slot].client_pid = pid;
}

static inline void omni_mig_log_request(mach_msg_id_t msg_id, uint32_t wid, int32_t op, pid_t pid) {
    if (!s_omni_mig_log) {
        s_omni_mig_log = os_log_create("org.omniblack", "mach_ipc");
    }

    /* Update atomic counter */
    if (msg_id >= DOCK_MIG_BASE_MSG_ID && msg_id <= DOCK_MIG_MAX_MSG_ID) {
        atomic_fetch_add_explicit(&s_mig_call_counts[msg_id - DOCK_MIG_BASE_MSG_ID], 1, memory_order_relaxed);
    }

    /* Selective os_log filtering */
    if (msg_id == DOCK_MSG_GET_RECT_AND_ORIENTATION) {
        /* High-volume query: log only under debug */
        if (os_log_type_enabled(s_omni_mig_log, OS_LOG_TYPE_DEBUG)) {
            os_log_debug(s_omni_mig_log, "MIG GetRectAndOrientation (96519) from pid=%d", pid);
        }
    } else {
        /* State mutations: default visibility in Console.app / log stream */
        os_log(s_omni_mig_log, "MIG msg_id=%d wid=0x%x op=%d pid=%d", msg_id, wid, op, pid);
    }
}
```

---

## 5. C-to-Swift Callback Bridge Signatures & Architecture

### 5.1 C Header API (`Sources/OmniBridge/include/OmniBridge.h`)

```c
/* ========================================================================= */
/* Mach MIG Dock Event Callback Signatures                                   */
/* ========================================================================= */

typedef void (*OmniBridgeMinimizeWindowCallback)(
    void *context,
    uint32_t wid,
    uint32_t transactionID,
    const char *title,
    ProcessSerialNumber psn
);

typedef void (*OmniBridgeRestoreWindowCallback)(
    void *context,
    uint32_t wid,
    uint32_t orderWindow,
    int32_t operation,
    uint32_t transactionID,
    ProcessSerialNumber psn
);

typedef void (*OmniBridgeBounceAppTileCallback)(
    void *context,
    const char *bundleID,
    int32_t bounceType,
    ProcessSerialNumber psn
);

typedef void (*OmniBridgeSetDesktopCallback)(
    void *context,
    uint32_t displayID,
    uint64_t spaceID,
    const char *wallpaperPath
);

typedef struct {
    void *context;
    OmniBridgeMinimizeWindowCallback onMinimizeWindow;
    OmniBridgeRestoreWindowCallback  onRestoreWindow;
    OmniBridgeBounceAppTileCallback  onBounceAppTile;
    OmniBridgeSetDesktopCallback     onSetDesktop;
} OmniBridgeDockCallbacks;

/**
 * Registers global callbacks invoked by OmniBridge_DockMachDemux when state-mutating
 * MIG routines arrive. Callbacks execute on the background Mach responder thread.
 */
void OmniBridge_SetDockCallbacks(const OmniBridgeDockCallbacks *callbacks);
void OmniBridge_ClearDockCallbacks(void);

/**
 * Returns total count of MIG requests processed for the given routine ID.
 */
uint64_t OmniBridge_GetMIGRoutineCount(mach_msg_id_t msg_id);
```

### 5.2 Swift Integration Architecture

In Swift 6 strict concurrency (`-strict-concurrency=complete`), callbacks invoked from C threads must not violate isolation invariants. The recommended architecture establishes an event stream or thread-safe dispatch handler:

```
Mach Responder Thread (C)
          │
          ├──> OmniBridge_SetDockCallbacks
          │         │
          │         └──> @convention(c) Function Pointers
          │                   │
          │                   └──> Unmanaged<MachDockServer>.fromOpaque(ctx)
          │                             │
          │                             └──> MachDockServerActor / AsyncStream
          │                                       │
          │                                       ├──> DwindleLayoutEngine.remove(wid)
          │                                       ├──> DwindleLayoutEngine.insert(window)
          │                                       ├──> DesktopShellManager.setWallpaper(...)
          │                                       └──> PhysicsEngine / SLSTransactionCommit
```

#### Swift 6 Bridge Implementation in `MachDockServer.swift`:
```swift
import Foundation
import CoreGraphics
import OmniBridge

public enum DockMIGEvent: Sendable {
    case minimize(wid: UInt32, transactionID: UInt32, title: String)
    case restore(wid: UInt32, orderWindow: UInt32, operation: Int32, transactionID: UInt32)
    case bounce(bundleID: String, bounceType: Int32)
    case setDesktop(displayID: UInt32, spaceID: UInt64, path: String)
}

public actor MachDockServer {
    public private(set) var isRunning: Bool = false
    public private(set) var serverPort: mach_port_t = 0
    public nonisolated let serviceName: String

    private var eventContinuation: AsyncStream<DockMIGEvent>.Continuation?

    public init(serviceName: String = DOCK_SERVICE_NAME) {
        self.serviceName = serviceName
    }

    /// Exposes an AsyncStream of incoming Dock MIG events for the window manager daemon.
    public func events() -> AsyncStream<DockMIGEvent> {
        AsyncStream { continuation in
            self.eventContinuation = continuation
        }
    }

    public func start() throws {
        guard !isRunning else { return }

        // Setup C callback dispatch table
        var callbacks = OmniBridgeDockCallbacks()
        callbacks.context = Unmanaged.passUnretained(self).toOpaque()

        callbacks.onMinimizeWindow = { ctx, wid, txnID, titlePtr, _ in
            guard let ctx else { return }
            let server = Unmanaged<MachDockServer>.fromOpaque(ctx).takeUnretainedValue()
            let title = titlePtr != nil ? String(cString: titlePtr!) : ""
            Task {
                await server.handleMIGEvent(.minimize(wid: wid, transactionID: txnID, title: title))
            }
        }

        callbacks.onRestoreWindow = { ctx, wid, orderWid, op, txnID, _ in
            guard let ctx else { return }
            let server = Unmanaged<MachDockServer>.fromOpaque(ctx).takeUnretainedValue()
            Task {
                await server.handleMIGEvent(.restore(wid: wid, orderWindow: orderWid, operation: op, transactionID: txnID))
            }
        }

        callbacks.onBounceAppTile = { ctx, bundleIDPtr, bounceType, _ in
            guard let ctx else { return }
            let server = Unmanaged<MachDockServer>.fromOpaque(ctx).takeUnretainedValue()
            let bundleID = bundleIDPtr != nil ? String(cString: bundleIDPtr!) : ""
            Task {
                await server.handleMIGEvent(.bounce(bundleID: bundleID, bounceType: bounceType))
            }
        }

        OmniBridge_SetDockCallbacks(&callbacks)

        var port: mach_port_t = 0
        let status = OmniBridge_StartDockMachServer(serviceName, &port)
        guard status == 0 else {
            throw OmniError.connectionFailure(reason: "Failed to start Mach dock server", code: kern_return_t(status))
        }

        self.serverPort = port
        self.isRunning = true
    }

    private func handleMIGEvent(_ event: DockMIGEvent) {
        eventContinuation?.yield(event)
    }

    public func stop() {
        guard isRunning else { return }
        OmniBridge_ClearDockCallbacks()
        OmniBridge_StopDockMachServer()
        eventContinuation?.finish()
        self.isRunning = false
        self.serverPort = 0
    }
}
```

---

## 6. Wiring into OmniBlack's Core Tiling Loop

### 6.1 Wiring Minimize (`96507`/`96508`) to `DwindleLayoutEngine`
When a minimize event arrives for window `wid`:
1. `DwindleLayoutEngine.remove(windowID: wid, workspaceID: activeWorkspaceID)`:
   - Removes the leaf node corresponding to `wid` from the binary space partitioning tree.
   - Collapses the sibling node to occupy the full parent partition.
2. `DwindleLayoutEngine.applyLayout(workspaceID: activeWorkspaceID, ...)`:
   - Computes the new spiral geometries for remaining tiled windows.
   - Commits an atomic `WindowTransactionContext` to WindowServer via `SLSTransactionCommit`.
   - Optionally feeds the target frames into `HyprlandPhysicsEngine` for smooth animated retiling.
3. Call `SLSTransactionOrderWindow(txn, wid, kDockBridgeOrderOut, 0)` to order the minimized window off-screen.

### 6.2 Wiring Restore (`96509`) to `DwindleLayoutEngine`
When a restore event arrives for window `wid` with `order_window` and `operation`:
1. Query the window's existing frame or default bounds from WindowServer via `OmniBridge_GetWindowBounds(cid, wid, &bounds)`.
2. Construct a `WindowInfo(id: wid, frame: bounds, level: 0)`.
3. `DwindleLayoutEngine.insert(window: info, workspaceID: activeWorkspaceID)`:
   - Re-inserts the window into the BSP tree at the focused or root position.
   - Solves the dwindle layout and computes updated frames for all windows.
4. Order the restored window into WindowServer:
   - `SLSTransactionOrderWindow(txn, wid, operation == 1 ? kDockBridgeOrderAbove : kDockBridgeOrderBelow, order_window)`.
   - Commit atomic transaction so window ordering and tile boundaries update in a single VBlank composite.

### 6.3 Wiring Desktop (`96547`/`96548`) to `DesktopShellManager`
1. For `96548` (`SetDesktopForDisplayAndSpace`):
   - Update `DesktopShellWindow` for the matching `display_id` to render the specified image or obsidian gradient.
   - Persist display-to-space wallpaper path in `UserDefaults` or `DesktopShellManager`.
2. For `96547` (`GetDesktopForDisplayAndSpace`):
   - `DesktopShellManager` provides the active wallpaper path string.
   - `OmniBridge_DockMachDemux` allocates an OOL memory buffer via `vm_allocate`, copies the UTF-8 path, and constructs an `OmniMIGGetDesktopReply` (56 bytes, complex flag set).

---

## 7. Concrete Implementation Plan & Step-by-Step Roadmap

### Phase 1: Update C Headers and Struct Definitions (`OmniBridge.h`)
1. Define the exact C request and reply structs:
   - `OmniMIGBounceAppTileRequest`
   - `OmniMIGMinimizeWindowRequest`
   - `OmniMIGMinimizeManyWindowsRequest`
   - `OmniMIGRestoreWindowRequest`
   - `OmniMIGGetDesktopReply`
2. Define callback function pointer types and `OmniBridgeDockCallbacks`.
3. Declare registration functions `OmniBridge_SetDockCallbacks` and telemetry query functions.

### Phase 2: Implement Real Deserializers and Dispatches (`OmniBridge.c`)
1. Implement static callback storage and synchronization mutex (`s_dock_callbacks_mutex`).
2. Replace the blanket catch-all in `OmniBridge_DockMachDemux`:
   - Routine `96501`: Parse `bundleId` or `psn` and `bounce_type`, invoke `onBounceAppTile`, reply with `OmniMIGSimpleReply`.
   - Routine `96507`: Parse complex message, validate descriptor, extract `wid`, `title`, `transaction_id`, invoke `onMinimizeWindow`, reply with `OmniMIGSimpleReply`.
   - Routine `96508`: Parse complex message, iterate `wids` array, invoke `onMinimizeWindow` for each `wid`, reply with `OmniMIGSimpleReply`.
   - Routine `96509`: Parse simple message, extract `wid`, `order_window`, `operation`, `transaction_id`, invoke `onRestoreWindow`, reply with `OmniMIGSimpleReply`.
   - Routine `96547`: Return OOL desktop path or standard simple success reply.
   - Routine `96548`: Parse OOL descriptor, invoke `onSetDesktop`, reply with `OmniMIGSimpleReply`.
3. Add `omni_mig_log_request` with `os_log` and atomic telemetry counters for all 52 slots.

### Phase 3: Update `MachDockServer.swift` and Daemon Tiling Integration
1. Extend `MachDockServer` with `events() -> AsyncStream<DockMIGEvent>`.
2. In `omniblackd/main.swift`:
   - Consume `machDockServer.events()`.
   - Connect minimize and restore events to `dwindleLayoutEngine.remove()` and `dwindleLayoutEngine.insert()`.
   - Commit layout changes via `CompositorAnimationLoop` and `WindowTransactionContext`.

### Phase 4: Verification Suite (`Tests/OmniCoreTests/`)
1. Add unit tests for `OmniMIGMinimizeWindowRequest` and `OmniMIGRestoreWindowRequest` serialization/deserialization.
2. Add end-to-end integration tests in `Phase5IntegrationTests.swift`:
   - Send real MIG 96507 minimize RPC with window ID and title, verify callback fires with expected parameters.
   - Send real MIG 96509 restore RPC with window ID and ordering, verify callback fires and layout engine re-tiles.
   - Verify high-throughput stress test (>10,000 req/s) maintains 100% pass rate with active `os_log` logging enabled.

---

## 8. Summary Table of Actionable Bridge Implementations

| Msg ID | Name | Request Complexity | Key Request Fields Extracted | Swift Event / Action | Reply Format |
|:---:|:---|:---:|:---|:---|:---:|
| **96501** | `BounceAppTile` | Simple | `bundleId` (char*), `bounce_type` (int32_t) | Forward to status bar / app launcher badge | 36B Simple |
| **96507** | `MinimizeWindowWithTitle` | Complex | `wid` (uint32_t at 0x3C), `title` (OOL char*), `transaction_id` | `DwindleLayoutEngine.remove(wid)` + `applyLayout` | 36B Simple |
| **96508** | `MinimizeManyWindows` | Complex | `wids` (OOL uint32_t*), `widsCnt` (uint32_t) | Batch remove from tiling tree + `applyLayout` | 36B Simple |
| **96509** | `RestoreWindowWithOrder` | Simple | `wid` (uint32_t at 0x28), `order_window`, `operation` | `DwindleLayoutEngine.insert(wid)` + `orderWindow` | 36B Simple |
| **96547** | `GetDesktop` | Simple | `display_id` (uint32_t), `spaceUUID` (char*) | Read from `DesktopShellManager` | 56B Complex (OOL Path) |
| **96548** | `SetDesktop` | Complex | `display_id`, `spaceUUID`, `wallpaperPath` (OOL) | `DesktopShellManager.updateWallpaper(...)` | 36B Simple |
| **96519** | `GetRectAndOrientation` | Simple | None | Return `CGRectZero`, orientation=1, pinning=2 | 76B Custom Geometry |
