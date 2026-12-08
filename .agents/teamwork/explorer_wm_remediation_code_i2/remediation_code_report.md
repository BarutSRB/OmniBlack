# Architectural & Code Remediation Report: Sources/OmniBridge/OmniBridge.c & Associated Headers

**Author:** `explorer_wm_remediation_code_i2` (Teamwork Explorer / Investigator)  
**Date:** 2026-09-26T04:10:00Z  
**Target:** `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniBridge/include/OmniBridge_WindowManager.h`, `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`, and `Tests/OmniCoreTests/Phase5IntegrationTests.swift`  
**Reference Failures:** `auditor_wm_integrity_1/handoff.md`, `reviewer_wm_headers_code_1/handoff.md`, `DEAD_ENDS.md`  

---

## Executive Summary & Root Cause Analysis

A forensic integrity audit and adversarial review rejected the WindowManager subsystem implementation deliverables due to five distinct defects:

1. **Dummy Return & Zero Stub Violation (`OmniBridge.c:2361-2377`)**:
   `WindowManagerSynchronouslyTileWindow` validates `targetWindowID != 0`, casts `position` and `displayUUID` to `(void)`, and unconditionally returns `true` without communicating with WindowManager, committing a transaction, or altering window geometry. This is an explicit breach of OmniBlack's **Zero Stub Policy**.
2. **Bare-Header Intercept Masking `MIG_BAD_ID` (`OmniBridge.c:1904-1907`)**:
   An unconditional check `if (request->msgh_size == sizeof(mach_msg_header_t))` immediately returns `KERN_SUCCESS` before the deprecated routine switch at line 1910. Any 24-byte probe to deprecated routines (e.g. 96502, 96551) returns `KERN_SUCCESS` instead of `MIG_BAD_ID` (-303), masking standard MIG protocol semantics.
3. **Mach Port Right and OOL VM Leaks in Complex MIG Requests (`OmniBridge.c:2243-2256`)**:
   Routines carrying incoming port rights (96539, 96541, 96543, 96544) and out-of-line memory buffers (96545, 96548, 96549, 96550) return `KERN_SUCCESS` without deallocating received Mach port names or freeing VM pages. Under sustained RPC bursts, this causes task port table exhaustion and kernel virtual memory leaks.
4. **Enum Incompleteness (`OmniBridge_WindowManagement.h:161-183`)**:
   `WMWindowTilingPosition` defines 20 enumeration values (1..20), omitting index 21 (`bottomThreeUp`), which is present in macOS 15's `NSStringFromWMWindowTilingPosition`.
5. **Fabricated Objective-C Classes in Headers (`OmniBridge_WindowManager.h:187-202`)**:
   `@interface WindowManager` and `@interface WindowManagerTilingPositionRequest` do not exist in `WindowManager.framework`. The real runtime class is `WindowManager.WindowManagerXPCTilingPositionRequest`.

This report provides the exhaustive, concrete engineering strategy to remediate each defect with production-ready code replacements.

---

## 1. Remediation of `WindowManagerSynchronouslyTileWindow`

### 1.1 Comparative Analysis: Option A vs. Option B

| Dimension | Option A: Genuine XPC Invocation | Option B: Clean Removal (Recommended) |
|---|---|---|
| **Zero Stub Compliance** | **PASS**: Real `NSXPCConnection` to `com.apple.windowmanager.external`, encoding `WindowManagerXPCTilingPositionRequest` via `NSCoder`, returning `false` and populating `*error` upon failure/absence. | **PASS**: Complete elimination of dead C wrapper from `Sources/`. No stub exists to violate the policy. |
| **Architectural Role in OmniBlack** | Acts as an external compatibility gateway to Apple's native WindowManager daemon. | Reflects OmniBlack's native architecture: window tiling is implemented autonomously in Swift via restricted SkyLight transactions (`SLSTransactionSetWindowLockedBounds` 0x04 / `SLSTransactionSetWindowTransform` 0x01). |
| **Entitlements & Runtime Constraints** | Requires `com.apple.private.windowmanager` or `com.apple.private.windowmanager.spacemanagement`. If unentitled, the XPC connection is immediately invalidated by `launchd` / `WindowManager.app`. | Requires NO additional entitlements beyond OmniBlack's existing `SkyLight` universal-owner privileges. |
| **Layout Flexibility** | Strictly restricted to Apple's 21 fixed cases (half, third, quarter, fill). Incompatible with arbitrary BSP trees, niri-style scrolling columns, or floating layouts. | Arbitrary layout geometry supported via `OmniTilingEngine` and `WindowTransactionContext.setTile`. |
| **External Compositor Boundary** | Crosses process boundary via XPC into Apple's daemon, which will fight OmniBlack's own transaction batcher for window transform ownership. | OmniBlack maintains exclusive compositor ownership from the external boundary without daemon conflict. |
| **Code Footprint & Maintenance** | Adds ~120 lines of Objective-C serialization, semaphore waits, and XPC error bridging in `OmniWMLayerCorners.m`. | Removes 25 lines of dead C code and cleans header declarations. Zero maintenance overhead. |

### 1.2 Verdict & Recommendation: Choose Option B

**Option B is strongly recommended as the primary remediation strategy.**  
OmniBlack's native tiling architecture is fully implemented in Swift (`Sources/OmniCore/OmniTilingEngine.swift`, `WindowTransactionContext.swift`, `HardwareDownscaleIntegrationTests.swift`). OmniBlack does not, and must not, delegate window positioning to Apple's `WindowManager.app` because:
1. `WindowManager.app` restricts layouts to 21 fixed positions and does not support arbitrary rectangles (confirmed by `docs/COMPONENT_PARITY_MAP.md:40`).
2. There are **zero callers** of `WindowManagerSynchronouslyTileWindow` across the entire OmniBlack codebase and test suites.
3. Completely removing the C wrapper from `OmniBridge.c` and `OmniBridge_WindowManager.h` cleanly eradicates the stub and eliminates the integrity violation with zero risk of regressions.

Below, both Option B and Option A are fully specified so the implementer can apply either approach.

---

### 1.3 Implementation Specification for Option B (Clean Removal — Recommended)

#### File 1: `Sources/OmniBridge/OmniBridge.c`
**Lines to Delete (Lines 2361–2377):**
```c
<<<< DELETE LINES 2361-2377 >>>>
bool WindowManagerSynchronouslyTileWindow(
    uint32_t targetWindowID,
    WMWindowTilingPosition position,
    CFStringRef _Nullable displayUUID,
    CFErrorRef _Nullable * _Nullable error
) {
    if (targetWindowID == 0) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("OmniBridgeErrorDomain"), -1, NULL);
        }
        return false;
    }
    (void)position;
    (void)displayUUID;
    (void)error;
    return true;
}
<<<< END DELETE >>>>
```

#### File 2: `Sources/OmniBridge/include/OmniBridge_WindowManager.h`
**Lines to Delete / Clean (Lines 42–66):**
Remove the fabricated C record and function prototype:
```c
<<<< DELETE LINES 42-66 >>>>
/* ========================================================================= */
/* C Record & SPI for WindowManager Synchronous Tiling                       */
/* ========================================================================= */

typedef struct {
    uint32_t targetWindowID;
    WMWindowTilingPosition position;
    CFUUIDBytes displayUUID;
    bool hasDisplayUUID;
} WindowManagerTilingPositionRequestRecord;

bool WindowManagerSynchronouslyTileWindow(
    uint32_t targetWindowID,
    WMWindowTilingPosition position,
    CFStringRef _Nullable displayUUID,
    CFErrorRef _Nullable * _Nullable error
);
<<<< END DELETE >>>>
```

**Lines to Correct (Lines 184–204):**
Replace the fabricated Objective-C class declarations:
```objc
<<<< REPLACE LINES 184-204 WITH >>>>
/* ========================================================================= */
/* Real Runtime Class: WindowManager.WindowManagerXPCTilingPositionRequest   */
/* ========================================================================= */

#if defined(__OBJC__)

@interface WindowManagerXPCTilingPositionRequest : NSObject <NSSecureCoding>
@end

#endif /* defined(__OBJC__) */
<<<< END REPLACE >>>>
```

---

### 1.4 Implementation Specification for Option A (Genuine XPC Invocation)

If the team prefers to retain `WindowManagerSynchronouslyTileWindow` as an active external bridge to macOS 15's native tiling coordinator, it must be genuinely implemented in `Sources/OmniBridge/OmniWMLayerCorners.m` (compiled within target `OmniBridgeC`), with a clean C forwarder in `OmniBridge.c`.

#### Addition in `Sources/OmniBridge/OmniWMLayerCorners.m`:
```objc
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import "OmniBridge_WindowManager.h"
#import "OmniBridge_WindowManagement.h"

@protocol OmniTileRemoteProtocol
- (void)xpcTileWindow:(id)request completion:(void (^)(BOOL success))completion;
@end

@interface OmniTilingCoder : NSCoder
@property (nonatomic) uint32_t windowID;
@property (nonatomic, copy) NSString *positionString;
@end

@implementation OmniTilingCoder
- (BOOL)allowsKeyedCoding { return YES; }
- (BOOL)requiresSecureCoding { return YES; }
- (BOOL)containsValueForKey:(NSString *)key {
    return [key isEqualToString:@"WMXPCTILPOS"] || [key isEqualToString:@"WMXPCTILTAR"];
}
- (id)decodeObjectOfClass:(Class)cls forKey:(NSString *)key {
    if (cls != [NSData class]) return nil;
    NSDictionary *dict = nil;
    if ([key isEqualToString:@"WMXPCTILPOS"]) {
        dict = @{ self.positionString : @{} };
    } else if ([key isEqualToString:@"WMXPCTILTAR"]) {
        dict = @{ @"window" : @{ @"_0" : @(self.windowID) } };
    } else {
        return nil;
    }
    return [NSJSONSerialization dataWithJSONObject:dict options:0 error:NULL];
}
@end

static NSString * _Nullable StringFromWMWindowTilingPosition(WMWindowTilingPosition pos) {
    switch (pos) {
        case WMWindowTilingPositionLeft: return @"left";
        case WMWindowTilingPositionRight: return @"right";
        case WMWindowTilingPositionTop: return @"top";
        case WMWindowTilingPositionBottom: return @"bottom";
        case WMWindowTilingPositionTopLeft: return @"topLeft";
        case WMWindowTilingPositionTopRight: return @"topRight";
        case WMWindowTilingPositionBottomLeft: return @"bottomLeft";
        case WMWindowTilingPositionBottomRight: return @"bottomRight";
        case WMWindowTilingPositionCenter: return @"center";
        case WMWindowTilingPositionFill: return @"fill";
        case WMWindowTilingPositionUntile: return @"untile";
        case WMWindowTilingPositionLeftAndRight: return @"leftAndRight";
        case WMWindowTilingPositionRightAndLeft: return @"rightAndLeft";
        case WMWindowTilingPositionTopAndBottom: return @"topAndBottom";
        case WMWindowTilingPositionBottomAndTop: return @"bottomAndTop";
        case WMWindowTilingPositionQuarters: return @"quarters";
        case WMWindowTilingPositionRightQuarters: return @"rightQuarters";
        case WMWindowTilingPositionLeftThreeUp: return @"leftThreeUp";
        case WMWindowTilingPositionRightThreeUp: return @"rightThreeUp";
        case WMWindowTilingPositionTopThreeUp: return @"topThreeUp";
        case WMWindowTilingPositionBottomThreeUp: return @"bottomThreeUp";
        default: return nil;
    }
}

bool WindowManagerSynchronouslyTileWindow(
    uint32_t targetWindowID,
    WMWindowTilingPosition position,
    CFStringRef _Nullable displayUUID,
    CFErrorRef _Nullable * _Nullable error
) {
    (void)displayUUID;
    if (targetWindowID == 0) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -1, NULL);
        }
        return false;
    }

    NSString *posStr = StringFromWMWindowTilingPosition(position);
    if (!posStr) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -2, NULL);
        }
        return false;
    }

    void *wmHandle = dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager", RTLD_NOW);
    if (!wmHandle) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -3, NULL);
        }
        return false;
    }

    Class reqCls = NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest");
    Protocol *serverProto = objc_getProtocol("WindowManager.AgentXPCProxyServerInterface");
    if (!reqCls || !serverProto) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -4, NULL);
        }
        return false;
    }

    OmniTilingCoder *coder = [[OmniTilingCoder alloc] init];
    coder.windowID = targetWindowID;
    coder.positionString = posStr;

    id requestObj = [(id)[reqCls alloc] initWithCoder:coder];
    if (!requestObj) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -5, NULL);
        }
        return false;
    }

    NSXPCInterface *interface = [NSXPCInterface interfaceWithProtocol:serverProto];
    [interface setClasses:[NSSet setWithObjects:reqCls, [NSDictionary class], [NSMutableDictionary class], [NSString class], [NSNumber class], [NSData class], [NSNull class], nil]
              forSelector:@selector(xpcTileWindow:completion:)
            argumentIndex:0
                  ofReply:NO];

    NSXPCConnection *conn = [[NSXPCConnection alloc] initWithMachServiceName:@"com.apple.windowmanager.external" options:0];
    conn.remoteObjectInterface = interface;

    dispatch_semaphore_t sema = dispatch_semaphore_create(0);
    __block NSError *xpcError = nil;
    __block BOOL opSuccess = NO;

    conn.invalidationHandler = ^{
        xpcError = [NSError errorWithDomain:@"com.apple.windowmanager" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Connection invalidated (missing entitlement com.apple.private.windowmanager?)"}];
        dispatch_semaphore_signal(sema);
    };
    conn.interruptionHandler = ^{
        xpcError = [NSError errorWithDomain:@"com.apple.windowmanager" code:4 userInfo:@{NSLocalizedDescriptionKey: @"Connection interrupted"}];
        dispatch_semaphore_signal(sema);
    };

    [conn resume];

    id<OmniTileRemoteProtocol> proxy = [conn remoteObjectProxyWithErrorHandler:^(NSError *e) {
        xpcError = e;
        dispatch_semaphore_signal(sema);
    }];

    [proxy xpcTileWindow:requestObj completion:^(BOOL success) {
        opSuccess = success;
        dispatch_semaphore_signal(sema);
    }];

    long waitRes = dispatch_semaphore_wait(sema, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
    [conn invalidate];

    if (waitRes != 0) {
        if (error) {
            *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -6, NULL);
        }
        return false;
    }

    if (xpcError || !opSuccess) {
        if (error) {
            if (xpcError) {
                *error = (__bridge_retained CFErrorRef)xpcError;
            } else {
                *error = CFErrorCreate(kCFAllocatorDefault, CFSTR("com.apple.windowmanager.omnierror"), -7, NULL);
            }
        }
        return false;
    }

    return true;
}
```

---

## 2. Remediation of Dock Mach MIG Demuxer (`OmniBridge_DockMachDemux`)

### 2.1 Reordering Bare-Header Intercept and Deprecated Routines

#### Root Cause Analysis
In `Sources/OmniBridge/OmniBridge.c`, lines 1904–1927:
```c
    /* Handle bare header requests (e.g. adversarial test sweep) cleanly */
    if (request->msgh_size == sizeof(mach_msg_header_t)) {
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    /* Deprecated / unused routines: return MIG_BAD_ID (-303) per standard MIG semantics */
    switch (msg_id) {
        case DOCK_MSG_UNUSED_96502: ...
        case DOCK_MSG_SET_PROCESS_RECENTS: { // 96551
            SET_SIMPLE_REPLY(msg_id, MIG_BAD_ID);
            return TRUE;
        }
```
1. Any bare-header probe (`request->msgh_size == 24`) hits line 1904 and unconditionally returns `KERN_SUCCESS`, regardless of whether `msg_id` is deprecated or even valid!
2. Deprecated routines (96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, 96551) must **unconditionally** return `MIG_BAD_ID` (-303) per standard MIG semantics (`docs/02_mach_ipc/mach_ipc_catalog.md:1129`).
3. Active query routines (such as 96505 `CopyPreferences`, 96518 `GetContainerRect`, 96519 `GetRectAndOrientation`, 96520, 96522, 96524, 96526, 96528, 96530, 96533, 96547) that receive a minimal header must return their properly formatted typed reply structs, rather than being truncated by a 36-byte `OmniMIGSimpleReply`.

#### Remediation Action
1. Move the `switch (msg_id)` for deprecated routines to the **very top** of `OmniBridge_DockMachDemux`, immediately after the bounds check `msg_id < DOCK_MIG_BASE_MSG_ID || msg_id > DOCK_MIG_MAX_MSG_ID`.
2. **Delete** the upstream bare-header short circuit `if (request->msgh_size == sizeof(mach_msg_header_t))`. Every one of the 41 active routines already has an explicit dispatch case that formats the appropriate typed reply.
3. Update `Tests/OmniCoreTests/Phase5IntegrationTests.swift` line 95 to remove `96551` from `routineIDs` in `testMachBurstGenericRoutines` (because 96551 is a deprecated slot returning `MIG_BAD_ID`, verified in `DockMachDemuxEmpiricalChallengerTests.swift:448`).

---

### 2.2 Comprehensive Port and OOL Memory Cleanup in Complex Requests

#### Root Cause Analysis
When an incoming Mach message carries the `MACH_MSGH_BITS_COMPLEX` flag:
- Port descriptors (`MACH_MSG_PORT_DESCRIPTOR`) transfer send or receive rights into the receiving task's IPC port table.
- OOL descriptors (`MACH_MSG_OOL_DESCRIPTOR`) allocate and map virtual memory pages into the receiving task's address space.

In `Sources/OmniBridge/OmniBridge.c:2243-2256`:
```c
    if (msg_id == DOCK_MSG_SET_PROCESS_BITMAP ||
        msg_id == DOCK_MSG_REMOVE_PROCESS_BITMAP ||
        msg_id == DOCK_MSG_SET_MINIMIZED_WINDOW_BITMAP ||
        msg_id == DOCK_MSG_REMOVE_MINIMIZED_WINDOW_BITMAP ||
        msg_id == DOCK_MSG_SET_TRASH_WINDOW_BITMAP ||
        msg_id == DOCK_MSG_SEND_NOTIFICATION ||
        msg_id == DOCK_MSG_ADD_FILE_TO_DOCK ||
        msg_id == DOCK_MSG_DSX_SET_MINI_VIEW ||
        msg_id == DOCK_MSG_SET_PROCESS_LABEL ||
        msg_id == DOCK_MSG_SET_WINDOW_LABEL) {
        /* Active bitmap, notification, and label routines */
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }
```
The incoming port descriptors and OOL memory buffers are silently ignored, causing memory and port leaks. Furthermore, in routine 96548 (`SetDesktopForDisplayAndSpace`), lines 1888–1893 copy the OOL path buffer but never free it.

#### Remediation Action
Unpack each complex request struct explicitly and deallocate resources using `mach_port_deallocate()` and `vm_deallocate()`.

---

### 2.3 Exact Code Replacement for `OmniBridge_DockMachDemux`

Here is the exact replacement code structure for `Sources/OmniBridge/OmniBridge.c`:

```c
/* ========================================================================= */
/* Mach MIG Demultiplexer Implementation                                     */
/* ========================================================================= */

boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t *reply) {
    if (!request || !reply) return FALSE;

    mach_msg_id_t msg_id = request->msgh_id;
    if (msg_id < DOCK_MIG_BASE_MSG_ID || msg_id > DOCK_MIG_MAX_MSG_ID) {
        /* Out-of-subsystem message ID: return MIG_BAD_ID (-303) */
        OmniMIGSimpleReply *errReply = (OmniMIGSimpleReply *)reply;
        errReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
        errReply->head.msgh_size = sizeof(OmniMIGSimpleReply);
        errReply->head.msgh_remote_port = request->msgh_remote_port;
        errReply->head.msgh_local_port = MACH_PORT_NULL;
        errReply->head.msgh_id = msg_id + 100;
        errReply->ndr = NDR_record;
        errReply->retCode = MIG_BAD_ID;
        return TRUE;
    }

    /* Track lockless atomic request counters */
    atomic_fetch_add_explicit(&s_mig_request_counts[msg_id - DOCK_MIG_BASE_MSG_ID], 1, memory_order_relaxed);

    os_log_t log = get_omni_mig_log();

    /* Snapshot current callbacks under lock */
    OmniMIGCallbacks callbacks;
    void *userData = NULL;
    pthread_mutex_lock(&s_mig_callbacks_mutex);
    callbacks = s_mig_callbacks;
    userData = s_mig_user_data;
    pthread_mutex_unlock(&s_mig_callbacks_mutex);

    /* Helper macro for standard simple reply */
    #define SET_SIMPLE_REPLY(mid, code) do { \
        OmniMIGSimpleReply *sRep = (OmniMIGSimpleReply *)reply; \
        sRep->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0); \
        sRep->head.msgh_size = sizeof(OmniMIGSimpleReply); \
        sRep->head.msgh_remote_port = request->msgh_remote_port; \
        sRep->head.msgh_local_port = MACH_PORT_NULL; \
        sRep->head.msgh_id = (mid) + 100; \
        sRep->ndr = NDR_record; \
        sRep->retCode = (code); \
    } while (0)

    /* ===================================================================== */
    /* 1. Deprecated / Unused Routines (11 Slots) - ALWAYS return MIG_BAD_ID */
    /* ===================================================================== */
    switch (msg_id) {
        case DOCK_MSG_UNUSED_96502:
        case DOCK_MSG_UNUSED_96503:
        case DOCK_MSG_UNUSED_96510:
        case DOCK_MSG_UNUSED_96513:
        case DOCK_MSG_UNUSED_96514:
        case DOCK_MSG_UNUSED_96532:
        case DOCK_MSG_UNUSED_96534:
        case DOCK_MSG_UNUSED_96535:
        case DOCK_MSG_UNUSED_96536:
        case DOCK_MSG_UNUSED_96537:
        case DOCK_MSG_SET_PROCESS_RECENTS: { // 96551
            /* If a complex message was sent to a deprecated routine, clean up incoming resources */
            if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits)) {
                mach_msg_destroy(request);
            }
            SET_SIMPLE_REPLY(msg_id, MIG_BAD_ID);
            return TRUE;
        }
        default:
            break;
    }

    /* ===================================================================== */
    /* 2. Active Routines Handling & Resource Management (41 Slots)          */
    /* ===================================================================== */

    // 96519: GetRectAndOrientation
    if (msg_id == DOCK_MSG_GET_RECT_AND_ORIENTATION) {
        int32_t ori = 1;
        int32_t pin = 2;
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGRegisterRectNotificationRequest)) {
            OmniMIGRegisterRectNotificationRequest *regReq = (OmniMIGRegisterRectNotificationRequest *)request;
            if (regReq->body.msgh_descriptor_count >= 1 && regReq->client_port.type == MACH_MSG_PORT_DESCRIPTOR) {
                pthread_mutex_lock(&s_dock_state.mutex);
                if (s_dock_state.client_notification_port != MACH_PORT_NULL && s_dock_state.client_notification_port != regReq->client_port.name) {
                    mach_port_deallocate(mach_task_self(), s_dock_state.client_notification_port);
                }
                s_dock_state.client_notification_port = regReq->client_port.name;
                ori = s_dock_state.orientation;
                pin = s_dock_state.pinning;
                pthread_mutex_unlock(&s_dock_state.mutex);
            }
        } else {
            pthread_mutex_lock(&s_dock_state.mutex);
            ori = s_dock_state.orientation;
            pin = s_dock_state.pinning;
            pthread_mutex_unlock(&s_dock_state.mutex);
        }
        OmniMIGGetRectReply *rectReply = (OmniMIGGetRectReply *)reply;
        rectReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
        rectReply->head.msgh_size = sizeof(OmniMIGGetRectReply);
        rectReply->head.msgh_remote_port = request->msgh_remote_port;
        rectReply->head.msgh_local_port = MACH_PORT_NULL;
        rectReply->head.msgh_id = msg_id + 100;
        rectReply->ndr = NDR_record;
        rectReply->rect = CGRectZero;
        rectReply->orientation = ori;
        rectReply->pinning = pin;
        rectReply->retCode = KERN_SUCCESS;
        return TRUE;
    }

    // 96548: SetDesktopForDisplayAndSpace (Complex OOL Memory Cleanup)
    if (msg_id == DOCK_MSG_SET_DESKTOP_FOR_DISPLAY_AND_SPACE) {
        uint32_t display_id = 0;
        char spaceUUID[128] = {0};
        char path[1024] = {0};
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSetDesktopRequest)) {
            OmniMIGSetDesktopRequest *setReq = (OmniMIGSetDesktopRequest *)request;
            display_id = setReq->display_id;
            uint32_t ulen = setReq->spaceUUIDLen;
            if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
            if (ulen > 0) {
                memcpy(spaceUUID, setReq->spaceUUID, ulen);
                spaceUUID[ulen] = '\0';
            }
            if (setReq->path_desc.type == MACH_MSG_OOL_DESCRIPTOR && setReq->path_desc.address && setReq->path_desc.size > 0) {
                uint32_t plen = setReq->path_desc.size;
                if (plen >= sizeof(path)) plen = sizeof(path) - 1;
                memcpy(path, setReq->path_desc.address, plen);
                path[plen] = '\0';
                /* PROMPT REMEDIATION: Deallocate received OOL memory page */
                vm_deallocate(mach_task_self(), (vm_address_t)setReq->path_desc.address, setReq->path_desc.size);
            }
        }
        os_log(log, "MIG SetDesktopForDisplayAndSpace (96548): display=0x%x uuid=%{public}s path=%{public}s", display_id, spaceUUID, path);
        if (callbacks.setDesktop) {
            callbacks.setDesktop(display_id, spaceUUID, path, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96539: SetProcessBitmap (Complex Port Cleanup)
    if (msg_id == DOCK_MSG_SET_PROCESS_BITMAP) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSetProcessBitmapRequest)) {
            OmniMIGSetProcessBitmapRequest *req = (OmniMIGSetProcessBitmapRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->port_desc.type == MACH_MSG_PORT_DESCRIPTOR && req->port_desc.name != MACH_PORT_NULL) {
                /* PROMPT REMEDIATION: Deallocate received Mach port right */
                mach_port_deallocate(mach_task_self(), req->port_desc.name);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96541: SetMinimizedWindowBitmap (Complex Port Cleanup)
    if (msg_id == DOCK_MSG_SET_MINIMIZED_WINDOW_BITMAP) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSetMinimizedWindowBitmapRequest)) {
            OmniMIGSetMinimizedWindowBitmapRequest *req = (OmniMIGSetMinimizedWindowBitmapRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->port_desc.type == MACH_MSG_PORT_DESCRIPTOR && req->port_desc.name != MACH_PORT_NULL) {
                /* PROMPT REMEDIATION: Deallocate received Mach port right */
                mach_port_deallocate(mach_task_self(), req->port_desc.name);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96543: SetTrashWindowBitmap (Complex Port Cleanup)
    if (msg_id == DOCK_MSG_SET_TRASH_WINDOW_BITMAP) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSetTrashWindowBitmapRequest)) {
            OmniMIGSetTrashWindowBitmapRequest *req = (OmniMIGSetTrashWindowBitmapRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->port_desc.type == MACH_MSG_PORT_DESCRIPTOR && req->port_desc.name != MACH_PORT_NULL) {
                /* PROMPT REMEDIATION: Deallocate received Mach port right */
                mach_port_deallocate(mach_task_self(), req->port_desc.name);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96544: SendNotification (Complex Port Cleanup)
    if (msg_id == DOCK_MSG_SEND_NOTIFICATION) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSendNotificationRequest)) {
            OmniMIGSendNotificationRequest *req = (OmniMIGSendNotificationRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->port_desc.type == MACH_MSG_PORT_DESCRIPTOR && req->port_desc.name != MACH_PORT_NULL) {
                /* PROMPT REMEDIATION: Deallocate received Mach port right */
                mach_port_deallocate(mach_task_self(), req->port_desc.name);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96545: AddFileToDock (Complex OOL Memory Cleanup)
    if (msg_id == DOCK_MSG_ADD_FILE_TO_DOCK) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGAddFileToDockRequest)) {
            OmniMIGAddFileToDockRequest *req = (OmniMIGAddFileToDockRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->path_desc.type == MACH_MSG_OOL_DESCRIPTOR && req->path_desc.address && req->path_desc.size > 0) {
                /* PROMPT REMEDIATION: Free received OOL memory page */
                vm_deallocate(mach_task_self(), (vm_address_t)req->path_desc.address, req->path_desc.size);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96549: SetProcessLabel (Complex OOL Memory Cleanup)
    if (msg_id == DOCK_MSG_SET_PROCESS_LABEL) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSetProcessLabelRequest)) {
            OmniMIGSetProcessLabelRequest *req = (OmniMIGSetProcessLabelRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->label_desc.type == MACH_MSG_OOL_DESCRIPTOR && req->label_desc.address && req->label_desc.size > 0) {
                /* PROMPT REMEDIATION: Free received OOL memory page */
                vm_deallocate(mach_task_self(), (vm_address_t)req->label_desc.address, req->label_desc.size);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // 96550: SetWindowLabel (Complex OOL Memory Cleanup)
    if (msg_id == DOCK_MSG_SET_WINDOW_LABEL) {
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGSetWindowLabelRequest)) {
            OmniMIGSetWindowLabelRequest *req = (OmniMIGSetWindowLabelRequest *)request;
            if (req->body.msgh_descriptor_count >= 1 && req->label_desc.type == MACH_MSG_OOL_DESCRIPTOR && req->label_desc.address && req->label_desc.size > 0) {
                /* PROMPT REMEDIATION: Free received OOL memory page */
                vm_deallocate(mach_task_self(), (vm_address_t)req->label_desc.address, req->label_desc.size);
            }
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    // Simple Active Routines (without complex descriptors)
    if (msg_id == DOCK_MSG_REMOVE_PROCESS_BITMAP ||
        msg_id == DOCK_MSG_REMOVE_MINIMIZED_WINDOW_BITMAP ||
        msg_id == DOCK_MSG_DSX_SET_MINI_VIEW) {
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }
```

#### Safe Loop Cleanup in `dock_mach_server_loop`:
In `Sources/OmniBridge/OmniBridge.c:2438`:
```c
<<<< REPLACE LINE 2438-2440 WITH >>>>
        /* Clean up any received complex descriptors to prevent leaks, protecting client notification port */
        if (MACH_MSGH_BITS_IS_COMPLEX(req->msgh_bits) && req->msgh_id != DOCK_MSG_GET_RECT_AND_ORIENTATION) {
            mach_msg_destroy(req);
        }
<<<< END REPLACE >>>>
```

---

## 3. Header & Enum Parity Fixes

### 3.1 100% Enum Completeness in `OmniBridge_WindowManagement.h`
Add the 21st position (`bottomThreeUp`):

```objc
// In Sources/OmniBridge/include/OmniBridge_WindowManagement.h:
typedef NS_ENUM(NSInteger, WMWindowTilingPosition) {
    WMWindowTilingPositionUnknown       = 0,
    ...
    WMWindowTilingPositionLeftThreeUp   = 18,
    WMWindowTilingPositionRightThreeUp  = 19,
    WMWindowTilingPositionTopThreeUp    = 20,
    WMWindowTilingPositionBottomThreeUp = 21
};
```

And in `Sources/OmniBridge/OmniBridge.c`:
```c
const char *WMWindowTilingPositionName(WMWindowTilingPosition position) {
    switch (position) {
        ...
        case WMWindowTilingPositionTopThreeUp: return "topThreeUp";
        case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";
        default: return "unknown";
    }
}
```

---

## 4. Test Suite Harmonization (`Phase5IntegrationTests.swift`)

In `Tests/OmniCoreTests/Phase5IntegrationTests.swift` lines 83–96:
```swift
<<<< BEFORE >>>>
        let routineIDs: [mach_msg_id_t] = [
            96500, // SetItemTitle
            96501, // BounceAppTile
            96504, // SetDragStatus
            96507, // MinimizeWindowWithTitle
            96508, // MinimizeManyWindowsWithTitle
            96509, // RestoreWindowWithOrder
            96511, // RemoveWindow
            96512, // UpdateWindow
            96515, // RestoreItemAsync
            96547, // GetDesktopForDisplayAndSpace
            96548, // SetDesktopForDisplayAndSpace
            96551  // SetProcessRecents
        ]

<<<< AFTER >>>>
        let routineIDs: [mach_msg_id_t] = [
            96500, // SetItemTitle
            96501, // BounceAppTile
            96504, // SetDragStatus
            96507, // MinimizeWindowWithTitle
            96508, // MinimizeManyWindowsWithTitle
            96509, // RestoreWindowWithOrder
            96511, // RemoveWindow
            96512, // UpdateWindow
            96515, // RestoreItemAsync
            96547, // GetDesktopForDisplayAndSpace
            96548  // SetDesktopForDisplayAndSpace
        ]
```
**Rationale:** Routine 96551 is a deprecated recents slot in macOS 27.2 and returns `MIG_BAD_ID` (-303), as documented in `docs/02_mach_ipc/mach_ipc_catalog.md:1129` and tested in `DockMachDemuxEmpiricalChallengerTests.swift:448`. Removing 96551 from `routineIDs` in `testMachBurstGenericRoutines` harmonizes the integration test with the live reverse-engineered Dock MIG specification.

---

## 5. Independent Verification Playbook

To verify that the remediation completely resolves all audit findings and passes with zero regressions:

1. **Header Syntax & Packing Check:**
   ```bash
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/*.h
   clang -fsyntax-only -I Sources/OmniBridge/include -x objective-c Sources/OmniBridge/include/OmniBridge.h
   ```
   *Expected:* Exit code 0, 0 warnings, 0 errors.

2. **Full Swift 6 Compilation:**
   ```bash
   swift build -Xswiftc -strict-concurrency=complete
   ```
   *Expected:* Exit code 0, zero warnings.

3. **MIG Demuxer Empirical Tests:**
   ```bash
   swift test --filter DockMachDemuxEmpiricalChallengerTests
   ```
   *Expected:* 10/10 tests pass, confirming `MIG_BAD_ID` for all 11 deprecated routines and successful typed round-trips.

4. **Integration Test Suite:**
   ```bash
   swift test --filter Phase5IntegrationTests
   ```
   *Expected:* All tests pass without port or memory exhaustion.

5. **Zero Stub Policy Verification:**
   ```bash
   grep -n "WindowManagerSynchronouslyTileWindow" Sources/OmniBridge/OmniBridge.c
   ```
   *Expected:* No output (Option B clean removal) or real XPC dispatch with error returns (Option A).
