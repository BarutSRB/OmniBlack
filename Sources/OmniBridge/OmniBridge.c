#include "OmniBridge.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <CoreVideo/CoreVideo.h>
#include <QuartzCore/QuartzCore.h>

/* ========================================================================= */
/* Dynamic Symbol Loader & Handle Management                                 */
/* ========================================================================= */

static void *s_skylight_handle = NULL;
static pthread_once_t s_skylight_init_once = PTHREAD_ONCE_INIT;

static void OmniBridge_InitSkyLightInternal(void) {
    s_skylight_handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL);
    if (!s_skylight_handle) {
        s_skylight_handle = RTLD_DEFAULT;
    }
}

void* OmniBridge_ResolveSkyLightSymbol(const char *name) {
    if (!name) return NULL;
    pthread_once(&s_skylight_init_once, OmniBridge_InitSkyLightInternal);
    void *sym = NULL;
    if (s_skylight_handle && s_skylight_handle != RTLD_DEFAULT) {
        sym = dlsym(s_skylight_handle, name);
    }
    if (!sym) {
        sym = dlsym(RTLD_DEFAULT, name);
    }
    return sym;
}

bool OmniBridge_IsSkyLightLoaded(void) {
    pthread_once(&s_skylight_init_once, OmniBridge_InitSkyLightInternal);
    return (s_skylight_handle != NULL);
}

/* ========================================================================= */
/* SkyLight Function Typedefs                                                */
/* ========================================================================= */

typedef int32_t (*fn_GetConnectionID)(void);
typedef uint64_t (*fn_GetActiveSpace)(int32_t);
typedef CFArrayRef (*fn_CopyManagedDisplaySpaces)(int32_t);
typedef CFArrayRef (*fn_CopySpacesForWindows)(int32_t, int32_t, CFArrayRef);
typedef CGError (*fn_GetWindowBounds)(int32_t, uint32_t, CGRect *);
typedef CGError (*fn_GetWindowOwner)(int32_t, uint32_t, int32_t *);
typedef CGError (*fn_GetWindowLevel)(int32_t, uint32_t, int32_t *);
typedef CFArrayRef (*fn_CopyWindowsWithOptionsAndTags)(int32_t, uint32_t, CFArrayRef, uint32_t, uint32_t *, uint32_t *);
typedef void* (*fn_TransactionCreate)(int32_t);
typedef void (*fn_SLSTransactionCommit)(void *transaction, int32_t synchronous);
typedef void (*fn_SLSTransactionOrderWindow)(void *transaction, uint32_t wid, int32_t order, uint32_t relWid);
typedef void (*fn_SLSTransactionSetWindowTransform)(void *transaction, uint32_t wid, uint32_t flags, int reserved, const CGAffineTransform *transform);
typedef void (*fn_SLSTransactionSetWindowAlpha)(void *transaction, uint32_t wid, float alpha);
typedef void (*fn_TransactionMoveWindowsToSpace)(void *transaction, CFArrayRef windowIDs, uint64_t spaceID);
typedef void (*fn_SLSTransactionSetWindowLockedBounds)(void *transaction, uint32_t wid, CGRect bounds);
typedef CFStringRef (*fn_CopyDisplayUUID)(int32_t, CFStringRef);
typedef CGError (*fn_SLSSetUniversalOwner)(int32_t);
typedef CGError (*fn_SLSSetOtherUniversalConnection)(int32_t, int32_t);
typedef void (*fn_SLSTransactionSetWindowSystemLevel)(void *, uint32_t, int32_t);
typedef CGError (*fn_CGSAddWindowToWindowMovementGroup)(int32_t, uint32_t, uint32_t);
typedef CGError (*fn_CGSRemoveWindowFromWindowMovementGroup)(int32_t, uint32_t, uint32_t);
typedef CGError (*fn_CGSConnectionGetPID)(int32_t, pid_t *);
typedef void* (*fn_CGSConnectionByID)(int32_t);
typedef AXError (*fn_AXUIElementGetWindow)(AXUIElementRef, CGWindowID *);

static fn_GetConnectionID                  s_fn_GetConnectionID = NULL;
static fn_GetActiveSpace                   s_fn_GetActiveSpace = NULL;
static fn_CopyManagedDisplaySpaces         s_fn_CopyManagedDisplaySpaces = NULL;
static fn_CopySpacesForWindows             s_fn_CopySpacesForWindows = NULL;
static fn_GetWindowBounds                  s_fn_GetWindowBounds = NULL;
static fn_GetWindowOwner                   s_fn_GetWindowOwner = NULL;
static fn_GetWindowLevel                   s_fn_GetWindowLevel = NULL;
static fn_CopyWindowsWithOptionsAndTags    s_fn_CopyWindowsWithOptionsAndTags = NULL;
static fn_TransactionCreate                s_fn_TransactionCreate = NULL;
static fn_SLSTransactionCommit             s_fn_SLSTransactionCommit = NULL;
static fn_SLSTransactionOrderWindow        s_fn_SLSTransactionOrderWindow = NULL;
static fn_SLSTransactionSetWindowTransform s_fn_SLSTransactionSetWindowTransform = NULL;
static fn_SLSTransactionSetWindowAlpha     s_fn_SLSTransactionSetWindowAlpha = NULL;
static fn_TransactionMoveWindowsToSpace    s_fn_TransactionMoveWindowsToSpace = NULL;
static fn_SLSTransactionSetWindowLockedBounds s_fn_SLSTransactionSetWindowLockedBounds = NULL;
static fn_CopyDisplayUUID                  s_fn_CopyDisplayUUID = NULL;
static fn_SLSSetUniversalOwner             s_fn_SLSSetUniversalOwner = NULL;
static fn_SLSSetOtherUniversalConnection   s_fn_SLSSetOtherUniversalConnection = NULL;
static fn_SLSTransactionSetWindowSystemLevel s_fn_SLSTransactionSetWindowSystemLevel = NULL;
static fn_CGSAddWindowToWindowMovementGroup s_fn_CGSAddWindowToWindowMovementGroup = NULL;
static fn_CGSRemoveWindowFromWindowMovementGroup s_fn_CGSRemoveWindowFromWindowMovementGroup = NULL;
static fn_CGSConnectionGetPID              s_fn_CGSConnectionGetPID = NULL;
static fn_CGSConnectionByID                s_fn_CGSConnectionByID = NULL;
static fn_AXUIElementGetWindow             s_fn_AXUIElementGetWindow = NULL;

static pthread_once_t s_symbols_init_once = PTHREAD_ONCE_INIT;
static pthread_once_t s_cgs_conn_init_once = PTHREAD_ONCE_INIT;
static pthread_once_t s_ax_init_once = PTHREAD_ONCE_INIT;

static void* resolve_with_fallbacks(const char *primary, const char *secondary) {
    void *sym = OmniBridge_ResolveSkyLightSymbol(primary);
    if (!sym && secondary) {
        sym = OmniBridge_ResolveSkyLightSymbol(secondary);
    }
    return sym;
}

static void OmniBridge_InitAllSymbolsInternal(void) {
    s_fn_GetConnectionID = (fn_GetConnectionID)resolve_with_fallbacks("SLSMainConnectionID", "CGSMainConnectionID");
    s_fn_GetActiveSpace = (fn_GetActiveSpace)resolve_with_fallbacks("SLSGetActiveSpace", "CGSGetActiveSpace");
    s_fn_CopyManagedDisplaySpaces = (fn_CopyManagedDisplaySpaces)resolve_with_fallbacks("SLSCopyManagedDisplaySpaces", NULL);
    s_fn_CopySpacesForWindows = (fn_CopySpacesForWindows)resolve_with_fallbacks("SLSCopySpacesForWindows", "CGSCopySpacesForWindows");
    s_fn_GetWindowBounds = (fn_GetWindowBounds)resolve_with_fallbacks("SLSGetWindowBounds", "CGSGetWindowBounds");
    s_fn_GetWindowOwner = (fn_GetWindowOwner)resolve_with_fallbacks("SLSGetWindowOwner", "CGSGetWindowOwner");
    s_fn_GetWindowLevel = (fn_GetWindowLevel)resolve_with_fallbacks("SLSGetWindowLevel", "CGSGetWindowLevel");
    s_fn_CopyWindowsWithOptionsAndTags = (fn_CopyWindowsWithOptionsAndTags)resolve_with_fallbacks("SLSCopyWindowsWithOptionsAndTags", "CGSCopyWindowsWithOptionsAndTags");
    s_fn_TransactionCreate = (fn_TransactionCreate)resolve_with_fallbacks("SLSTransactionCreate", NULL);
    s_fn_SLSTransactionCommit = (fn_SLSTransactionCommit)resolve_with_fallbacks("SLSTransactionCommit", NULL);
    s_fn_SLSTransactionOrderWindow = (fn_SLSTransactionOrderWindow)resolve_with_fallbacks("SLSTransactionOrderWindow", NULL);
    s_fn_SLSTransactionSetWindowTransform = (fn_SLSTransactionSetWindowTransform)resolve_with_fallbacks("SLSTransactionSetWindowTransform", NULL);
    s_fn_SLSTransactionSetWindowAlpha = (fn_SLSTransactionSetWindowAlpha)resolve_with_fallbacks("SLSTransactionSetWindowAlpha", NULL);
    s_fn_TransactionMoveWindowsToSpace = (fn_TransactionMoveWindowsToSpace)resolve_with_fallbacks("SLSTransactionMoveWindowsToManagedSpace", "SLSTransactionMoveWindowsToSpace");
    s_fn_SLSTransactionSetWindowLockedBounds = (fn_SLSTransactionSetWindowLockedBounds)resolve_with_fallbacks("SLSTransactionSetWindowLockedBounds", NULL);
    s_fn_CopyDisplayUUID = (fn_CopyDisplayUUID)resolve_with_fallbacks("SLSCopyDisplayUUID", "CGSCopyDisplayUUID");
    s_fn_SLSSetUniversalOwner = (fn_SLSSetUniversalOwner)resolve_with_fallbacks("SLSSetUniversalOwner", "CGSSetUniversalOwner");
    s_fn_SLSSetOtherUniversalConnection = (fn_SLSSetOtherUniversalConnection)resolve_with_fallbacks("SLSSetOtherUniversalConnection", "CGSSetOtherUniversalConnection");
    s_fn_SLSTransactionSetWindowSystemLevel = (fn_SLSTransactionSetWindowSystemLevel)resolve_with_fallbacks("SLSTransactionSetWindowSystemLevel", NULL);
    s_fn_CGSAddWindowToWindowMovementGroup = (fn_CGSAddWindowToWindowMovementGroup)resolve_with_fallbacks("SLSAddWindowToWindowMovementGroup", "CGSAddWindowToWindowMovementGroup");
    s_fn_CGSRemoveWindowFromWindowMovementGroup = (fn_CGSRemoveWindowFromWindowMovementGroup)resolve_with_fallbacks("SLSRemoveWindowFromWindowMovementGroup", "CGSRemoveWindowFromWindowMovementGroup");
    s_fn_CGSConnectionGetPID = (fn_CGSConnectionGetPID)resolve_with_fallbacks("SLSConnectionGetPID", "CGSConnectionGetPID");
}

static void OmniBridge_InitAXSymbolsInternal(void) {
    void *hiservices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY | RTLD_GLOBAL);
    if (hiservices) {
        s_fn_AXUIElementGetWindow = (fn_AXUIElementGetWindow)dlsym(hiservices, "_AXUIElementGetWindow");
    }
    if (!s_fn_AXUIElementGetWindow) {
        s_fn_AXUIElementGetWindow = (fn_AXUIElementGetWindow)dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");
    }
}

static inline void ensure_symbols_initialized(void) {
    pthread_once(&s_symbols_init_once, OmniBridge_InitAllSymbolsInternal);
}

static inline void ensure_ax_symbols_initialized(void) {
    pthread_once(&s_ax_init_once, OmniBridge_InitAXSymbolsInternal);
}

#if defined(__aarch64__) || defined(__arm64__)
#if defined(__has_feature)
#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif
#endif

static fn_CGSConnectionByID scan_function_for_cgs_connection(const void *anchor, int max_words) {
    if (!anchor) return NULL;
    const uint32_t *p;
#if defined(__has_feature) && __has_feature(ptrauth_calls)
    p = (const uint32_t *)ptrauth_strip(anchor, ptrauth_key_function_pointer);
#else
    p = (const uint32_t *)anchor;
#endif

    for (int i = 2; i < max_words; i++) {
        if ((p[i] & 0xFFFFFC00) == 0x39007400) {
            for (int k = 1; k <= 4 && (i - k) >= 0; k++) {
                uint32_t bl_inst = p[i - k];
                if ((bl_inst & 0xFC000000) == 0x94000000) {
                    int32_t imm26 = (int32_t)(bl_inst & 0x03FFFFFF);
                    if (imm26 & 0x02000000) {
                        imm26 |= (int32_t)0xFC000000;
                    }
                    intptr_t target = (intptr_t)&p[i - k] + ((intptr_t)imm26 * 4);
                    return (fn_CGSConnectionByID)(uintptr_t)target;
                }
            }
        }
    }
    return NULL;
}
#endif

static void OmniBridge_InitCGSConnectionByIDInternal(void) {
    if (s_fn_GetConnectionID) {
        (void)s_fn_GetConnectionID();
    }
    void *direct_sym = OmniBridge_ResolveSkyLightSymbol("CGSConnectionByID");
    if (direct_sym) {
        s_fn_CGSConnectionByID = (fn_CGSConnectionByID)direct_sym;
        return;
    }

#if defined(__aarch64__) || defined(__arm64__)
    if (s_fn_SLSSetOtherUniversalConnection) {
        s_fn_CGSConnectionByID = scan_function_for_cgs_connection((const void *)s_fn_SLSSetOtherUniversalConnection, 128);
        if (s_fn_CGSConnectionByID) return;
    }
    if (s_fn_SLSSetUniversalOwner) {
        s_fn_CGSConnectionByID = scan_function_for_cgs_connection((const void *)s_fn_SLSSetUniversalOwner, 128);
        if (s_fn_CGSConnectionByID) return;
    }
#endif
}

static inline void ensure_cgs_connection_initialized(void) {
    ensure_symbols_initialized();
    pthread_once(&s_cgs_conn_init_once, OmniBridge_InitCGSConnectionByIDInternal);
}

/* ========================================================================= */
/* SkyLight Wrapper Implementations                                          */
/* ========================================================================= */

int32_t OmniBridge_GetConnectionID(void) {
    ensure_symbols_initialized();
    return s_fn_GetConnectionID ? s_fn_GetConnectionID() : 0;
}

uint64_t OmniBridge_GetActiveSpace(int32_t cid) {
    ensure_symbols_initialized();
    return (s_fn_GetActiveSpace && cid > 0) ? s_fn_GetActiveSpace(cid) : 0;
}

CFArrayRef OmniBridge_CopyManagedDisplaySpaces(int32_t cid) {
    ensure_symbols_initialized();
    return (s_fn_CopyManagedDisplaySpaces && cid > 0) ? s_fn_CopyManagedDisplaySpaces(cid) : NULL;
}

CFArrayRef OmniBridge_CopySpacesForWindows(int32_t cid, int32_t selector, CFArrayRef windowList) {
    ensure_symbols_initialized();
    return (s_fn_CopySpacesForWindows && cid > 0 && windowList) ? s_fn_CopySpacesForWindows(cid, selector, windowList) : NULL;
}

CGError OmniBridge_GetWindowBounds(int32_t cid, uint32_t wid, CGRect *outBounds) {
    if (!outBounds || cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_GetWindowBounds ? s_fn_GetWindowBounds(cid, wid, outBounds) : kCGErrorNotImplemented;
}

CGError OmniBridge_GetWindowOwner(int32_t cid, uint32_t wid, int32_t *outPID) {
    if (!outPID || cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_GetWindowOwner ? s_fn_GetWindowOwner(cid, wid, outPID) : kCGErrorNotImplemented;
}

CGError OmniBridge_GetWindowLevel(int32_t cid, uint32_t wid, int32_t *outLevel) {
    if (!outLevel || cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_GetWindowLevel ? s_fn_GetWindowLevel(cid, wid, outLevel) : kCGErrorNotImplemented;
}

CFArrayRef OmniBridge_CopyWindowsWithOptionsAndTags(int32_t cid, uint32_t owner, CFArrayRef spaces, uint32_t options, uint32_t *setTags, uint32_t *clearTags) {
    ensure_symbols_initialized();
    return (s_fn_CopyWindowsWithOptionsAndTags && cid > 0) ? s_fn_CopyWindowsWithOptionsAndTags(cid, owner, spaces, options, setTags, clearTags) : NULL;
}

void* OmniBridge_TransactionCreate(int32_t cid) {
    ensure_symbols_initialized();
    return (s_fn_TransactionCreate && cid > 0) ? s_fn_TransactionCreate(cid) : NULL;
}

CGError OmniBridge_TransactionCommit(void *txn, int32_t synchronous) {
    if (!txn) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionCommit) {
        s_fn_SLSTransactionCommit(txn, synchronous);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionOrderWindow(void *txn, uint32_t wid, int32_t order, uint32_t relWid) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionOrderWindow) {
        s_fn_SLSTransactionOrderWindow(txn, wid, order, relWid);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowTransform(void *txn, uint32_t wid, uint32_t flags, int reserved, const CGAffineTransform *transform) {
    if (!txn || wid == 0 || !transform) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowTransform) {
        s_fn_SLSTransactionSetWindowTransform(txn, wid, flags, reserved, transform);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowAlpha(void *txn, uint32_t wid, float alpha) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowAlpha) {
        s_fn_SLSTransactionSetWindowAlpha(txn, wid, alpha);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

void OmniBridge_TransactionMoveWindowsToSpace(void *txn, CFArrayRef windowList, uint64_t spaceID) {
    if (!txn || !windowList || spaceID == 0) return;
    ensure_symbols_initialized();
    if (s_fn_TransactionMoveWindowsToSpace) {
        s_fn_TransactionMoveWindowsToSpace(txn, windowList, spaceID);
    }
}

CGError OmniBridge_TransactionSetWindowLockedBounds(void *txn, uint32_t wid, CGRect bounds) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowLockedBounds) {
        s_fn_SLSTransactionSetWindowLockedBounds(txn, wid, bounds);
        return kCGErrorSuccess;
    }
    CGAffineTransform transform = CGAffineTransformMakeTranslation(bounds.origin.x, bounds.origin.y);
    return OmniBridge_TransactionSetWindowTransform(txn, wid, 0, 0, &transform);
}

CGError OmniBridge_CopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID) {
    if (!outUUID) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    CFUUIDRef uuid = (CFUUIDRef)CGDisplayCreateUUIDFromDisplayID(did);
    if (uuid) {
        *outUUID = uuid;
        return kCGErrorSuccess;
    }
    return kCGErrorFailure;
}

CGError OmniBridge_SetUniversalOwner(int32_t cid) {
    if (cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_SLSSetUniversalOwner ? s_fn_SLSSetUniversalOwner(cid) : kCGErrorNotImplemented;
}

CGError OmniBridge_SetOtherUniversalConnection(int32_t cid, int32_t otherCID) {
    if (cid <= 0 || otherCID <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_SLSSetOtherUniversalConnection ? s_fn_SLSSetOtherUniversalConnection(cid, otherCID) : kCGErrorNotImplemented;
}

bool OmniBridge_IsUniversalOwner(int32_t cid) {
    if (cid <= 0) return false;
    ensure_cgs_connection_initialized();
    if (!s_fn_CGSConnectionByID) return false;
    void *conn = s_fn_CGSConnectionByID(cid);
    if (!conn) return false;
    uint8_t flag = *((uint8_t *)conn + 0x1d);
    return (flag != 0);
}

void OmniBridge_ResetUniversalOwner(int32_t cid) {
    if (cid <= 0) return;
    ensure_cgs_connection_initialized();
    if (!s_fn_CGSConnectionByID) return;
    void *conn = s_fn_CGSConnectionByID(cid);
    if (conn) {
        *((uint8_t *)conn + 0x1d) = 0;
    }
}

CGError OmniBridge_TransactionSetWindowSystemLevel(void *txn, uint32_t wid, int32_t level) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowSystemLevel) {
        s_fn_SLSTransactionSetWindowSystemLevel(txn, wid, level);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_AddWindowToWindowMovementGroup(int32_t cid, uint32_t parentWID, uint32_t childWID) {
    if (cid <= 0 || parentWID == 0 || childWID == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_CGSAddWindowToWindowMovementGroup ? s_fn_CGSAddWindowToWindowMovementGroup(cid, parentWID, childWID) : kCGErrorNotImplemented;
}

CGError OmniBridge_RemoveWindowFromWindowMovementGroup(int32_t cid, uint32_t parentWID, uint32_t childWID) {
    if (cid <= 0 || parentWID == 0 || childWID == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_CGSRemoveWindowFromWindowMovementGroup ? s_fn_CGSRemoveWindowFromWindowMovementGroup(cid, parentWID, childWID) : kCGErrorNotImplemented;
}

typedef CGImageRef (*fn_CGWindowListCreateImageFromArray)(CGRect, CFArrayRef, uint32_t);
static fn_CGWindowListCreateImageFromArray s_fn_CGWindowListCreateImageFromArray = NULL;

CGImageRef OmniBridge_CaptureWindowContents(int32_t cid, uint32_t wid, CGRect rect, uint32_t options) {
    (void)cid;
    (void)options;
    if (!s_fn_CGWindowListCreateImageFromArray) {
        s_fn_CGWindowListCreateImageFromArray = (fn_CGWindowListCreateImageFromArray)dlsym(RTLD_DEFAULT, "CGWindowListCreateImageFromArray");
    }
    if (!s_fn_CGWindowListCreateImageFromArray) return NULL;
    CFArrayRef windowIDs = CFArrayCreate(kCFAllocatorDefault, (const void*[]){ (const void*)(uintptr_t)wid }, 1, NULL);
    CGImageRef image = s_fn_CGWindowListCreateImageFromArray(rect, windowIDs, 1 /* kCGWindowListOptionIncludingWindow */);
    if (windowIDs) CFRelease(windowIDs);
    return image;
}

CGError OmniBridge_GetConnectionPID(int32_t cid, pid_t *outPID) {
    if (!outPID || cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_CGSConnectionGetPID ? s_fn_CGSConnectionGetPID(cid, outPID) : kCGErrorNotImplemented;
}

/* ========================================================================= */
/* Mach IPC Dummy Responder Server Engine                                     */
/* ========================================================================= */

static mach_port_t s_dock_server_port = MACH_PORT_NULL;
static pthread_t   s_dock_server_thread = NULL;
static volatile bool s_dock_server_running = false;
static pthread_mutex_t s_dock_server_mutex = PTHREAD_MUTEX_INITIALIZER;

boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t *reply) {
    if (!request || !reply) return FALSE;

    mach_msg_id_t msg_id = request->msgh_id;
    if (msg_id < DOCK_MIG_BASE_MSG_ID || msg_id > DOCK_MIG_MAX_MSG_ID) {
        /* Not a recognized Dock routine */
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

    /* Handlers for known Dock routines */
    if (msg_id == DOCK_MSG_GET_RECT_AND_ORIENTATION) {
        /* 96519: Routine GetRectAndOrientation */
        OmniMIGGetRectReply *rectReply = (OmniMIGGetRectReply *)reply;
        rectReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
        rectReply->head.msgh_size = sizeof(OmniMIGGetRectReply);
        rectReply->head.msgh_remote_port = request->msgh_remote_port;
        rectReply->head.msgh_local_port = MACH_PORT_NULL;
        rectReply->head.msgh_id = msg_id + 100;
        rectReply->ndr = NDR_record;
        /* Zero rect indicating no inset margin used by classic dock */
        rectReply->rect = CGRectZero;
        rectReply->orientation = 1; /* bottom */
        rectReply->pinning = 2;     /* middle */
        rectReply->retCode = KERN_SUCCESS;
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

static void* dock_mach_server_loop(void *arg) {
    (void)arg;
    mach_msg_size_t max_req_size = DOCK_MIG_MAX_MESSAGE_SIZE;
    mach_msg_size_t max_rep_size = sizeof(OmniMIGGetRectReply) + 64;

    uint8_t req_buf[DOCK_MIG_MAX_MESSAGE_SIZE];
    uint8_t rep_buf[sizeof(OmniMIGGetRectReply) + 64];

    while (s_dock_server_running) {
        mach_msg_header_t *req = (mach_msg_header_t *)req_buf;
        mach_msg_return_t mr = mach_msg(
            req,
            MACH_RCV_MSG | MACH_RCV_TIMEOUT,
            0,
            max_req_size,
            s_dock_server_port,
            500, /* 500ms timeout for graceful thread shutdown check */
            MACH_PORT_NULL
        );

        if (mr == MACH_RCV_TIMED_OUT) {
            continue;
        }

        if (mr != MACH_MSG_SUCCESS) {
            if (!s_dock_server_running) break;
            continue;
        }

        if (!s_dock_server_running) {
            if (req->msgh_remote_port != MACH_PORT_NULL) {
                mach_port_deallocate(mach_task_self(), req->msgh_remote_port);
            }
            break;
        }

        /* Check if reply requested */
        if (req->msgh_remote_port != MACH_PORT_NULL) {
            mach_msg_header_t *rep = (mach_msg_header_t *)rep_buf;
            memset(rep, 0, max_rep_size);
            if (OmniBridge_DockMachDemux(req, rep)) {
                mach_msg_return_t smr = mach_msg(
                    rep,
                    MACH_SEND_MSG | MACH_SEND_TIMEOUT,
                    rep->msgh_size,
                    0,
                    MACH_PORT_NULL,
                    500,
                    MACH_PORT_NULL
                );
                if (smr != MACH_MSG_SUCCESS) {
                    mach_msg_destroy(rep);
                }
            } else {
                mach_port_deallocate(mach_task_self(), req->msgh_remote_port);
            }
        }

        /* Clean up any received complex descriptors to prevent leaks */
        if (MACH_MSGH_BITS_IS_COMPLEX(req->msgh_bits)) {
            mach_msg_destroy(req);
        }
    }
    return NULL;
}

int OmniBridge_StartDockMachServer(const char *serviceName, mach_port_t *outServerPort) {
    pthread_mutex_lock(&s_dock_server_mutex);
    if (s_dock_server_running) {
        if (outServerPort) *outServerPort = s_dock_server_port;
        pthread_mutex_unlock(&s_dock_server_mutex);
        return 0;
    }

    const char *targetService = serviceName ? serviceName : DOCK_SERVICE_NAME;
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_check_in(bootstrap_port, targetService, &port);
    if (kr != KERN_SUCCESS) {
        /* Fallback: allocate private receive port with send right for tests/simulation */
        kr = mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port);
        if (kr != KERN_SUCCESS) {
            pthread_mutex_unlock(&s_dock_server_mutex);
            return (int)kr;
        }
        kr = mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND);
        if (kr != KERN_SUCCESS) {
            mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
            pthread_mutex_unlock(&s_dock_server_mutex);
            return (int)kr;
        }
    }

    s_dock_server_port = port;
    s_dock_server_running = true;

    if (pthread_create(&s_dock_server_thread, NULL, dock_mach_server_loop, NULL) != 0) {
        s_dock_server_running = false;
        pthread_mutex_unlock(&s_dock_server_mutex);
        return -1;
    }

    if (outServerPort) {
        *outServerPort = port;
    }
    pthread_mutex_unlock(&s_dock_server_mutex);
    return 0;
}

void OmniBridge_StopDockMachServer(void) {
    pthread_mutex_lock(&s_dock_server_mutex);
    if (!s_dock_server_running) {
        pthread_mutex_unlock(&s_dock_server_mutex);
        return;
    }
    s_dock_server_running = false;
    if (s_dock_server_port != MACH_PORT_NULL) {
        mach_msg_header_t wake;
        memset(&wake, 0, sizeof(wake));
        wake.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MAKE_SEND, 0);
        wake.msgh_size = sizeof(wake);
        wake.msgh_remote_port = s_dock_server_port;
        wake.msgh_local_port = MACH_PORT_NULL;
        wake.msgh_id = 0;
        mach_msg(&wake, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(wake), 0, MACH_PORT_NULL, 50, MACH_PORT_NULL);
    }
    if (s_dock_server_thread) {
        pthread_join(s_dock_server_thread, NULL);
        s_dock_server_thread = NULL;
    }
    if (s_dock_server_port != MACH_PORT_NULL) {
        mach_port_mod_refs(mach_task_self(), s_dock_server_port, MACH_PORT_RIGHT_RECEIVE, -1);
        mach_port_deallocate(mach_task_self(), s_dock_server_port);
        s_dock_server_port = MACH_PORT_NULL;
    }
    pthread_mutex_unlock(&s_dock_server_mutex);
}

/* ========================================================================= */
/* Mach IPC Helper Implementations                                           */
/* ========================================================================= */

kern_return_t OmniBridge_LookUpMachPort(const char *serviceName, mach_port_t *outPort) {
    if (!serviceName || !outPort) return KERN_INVALID_ARGUMENT;
    return bootstrap_look_up(bootstrap_port, serviceName, outPort);
}

kern_return_t OmniBridge_SendMachMessage(mach_port_t port, mach_msg_header_t *msg, mach_msg_size_t size) {
    if (port == MACH_PORT_NULL || !msg) return KERN_INVALID_ARGUMENT;
    msg->msgh_remote_port = port;
    return mach_msg(msg, MACH_SEND_MSG | MACH_SEND_TIMEOUT, size, 0, MACH_PORT_NULL, 1000, MACH_PORT_NULL);
}

kern_return_t OmniBridge_SendDockRPC(
    mach_port_t serverPort,
    mach_port_t replyPort,
    mach_msg_id_t msgId,
    mach_msg_header_t *outReply,
    mach_msg_size_t replyBufferSize,
    uint32_t timeoutMs
) {
    if (serverPort == MACH_PORT_NULL || !outReply || replyBufferSize < sizeof(mach_msg_header_t)) {
        return KERN_INVALID_ARGUMENT;
    }

    bool ownReplyPort = false;
    mach_port_t rcvPort = replyPort;
    if (rcvPort == MACH_PORT_NULL) {
        kern_return_t kr = mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &rcvPort);
        if (kr != KERN_SUCCESS) {
            return kr;
        }
        ownReplyPort = true;
    }

    uint8_t buffer[256];
    mach_msg_header_t *msg = (mach_msg_header_t *)buffer;
    memset(buffer, 0, sizeof(buffer));

    msg->msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    msg->msgh_size = sizeof(mach_msg_header_t);
    msg->msgh_remote_port = serverPort;
    msg->msgh_local_port = rcvPort;
    msg->msgh_id = msgId;

    mach_msg_return_t mr = mach_msg(
        msg,
        MACH_SEND_MSG | MACH_RCV_MSG | MACH_SEND_TIMEOUT | MACH_RCV_TIMEOUT,
        sizeof(mach_msg_header_t),
        sizeof(buffer),
        rcvPort,
        timeoutMs,
        MACH_PORT_NULL
    );

    if (mr == MACH_MSG_SUCCESS) {
        mach_msg_size_t copyLen = (msg->msgh_size <= replyBufferSize) ? msg->msgh_size : replyBufferSize;
        memcpy(outReply, buffer, copyLen);
    }

    if (ownReplyPort) {
        OmniBridge_DeallocateReceivePort(rcvPort);
    }

    return (kern_return_t)mr;
}

kern_return_t OmniBridge_ProbeMachService(const char *serviceName, mach_port_t *outPort) {
    if (!serviceName) return KERN_INVALID_ARGUMENT;
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_look_up(bootstrap_port, serviceName, &port);
    if (kr != KERN_SUCCESS) {
        if (outPort) *outPort = MACH_PORT_NULL;
        return kr;
    }

    mach_port_type_t ptype = 0;
    kr = mach_port_type(mach_task_self(), port, &ptype);
    if (kr != KERN_SUCCESS) {
        mach_port_deallocate(mach_task_self(), port);
        if (outPort) *outPort = MACH_PORT_NULL;
        return kr;
    }

    if (ptype & MACH_PORT_TYPE_DEAD_NAME) {
        mach_port_deallocate(mach_task_self(), port);
        if (outPort) *outPort = MACH_PORT_NULL;
        return KERN_NAME_EXISTS;
    }

    if (outPort) {
        *outPort = port;
    } else {
        mach_port_deallocate(mach_task_self(), port);
    }
    return KERN_SUCCESS;
}

kern_return_t OmniBridge_RecoverMachPort(const char *serviceName, mach_port_t port) {
    mach_port_t target = port;
    bool deallocSend = false;

    if (target == MACH_PORT_NULL && serviceName != NULL) {
        kern_return_t kr = bootstrap_look_up(bootstrap_port, (char *)serviceName, &target);
        if (kr != KERN_SUCCESS) {
            return KERN_SUCCESS;
        }
        deallocSend = true;
    }

    if (target != MACH_PORT_NULL) {
        mach_port_type_t ptype = 0;
        kern_return_t kr = mach_port_type(mach_task_self(), target, &ptype);
        if (kr == KERN_SUCCESS) {
            if (ptype & MACH_PORT_TYPE_DEAD_NAME) {
                mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, -1);
            } else if (ptype & MACH_PORT_TYPE_RECEIVE) {
                mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
            } else if (ptype & MACH_PORT_TYPE_SEND) {
                mach_port_deallocate(mach_task_self(), target);
            }
        } else if (deallocSend) {
            mach_port_deallocate(mach_task_self(), target);
        }
    }
    return KERN_SUCCESS;
}

mach_port_t OmniBridge_AllocateReceivePort(void) {
    mach_port_t port = MACH_PORT_NULL;
    return (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port) == KERN_SUCCESS) ? port : MACH_PORT_NULL;
}

kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
    if (port == MACH_PORT_NULL) return KERN_SUCCESS;
    return mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
}

kern_return_t OmniBridge_RequestDeadNameNotification(mach_port_t targetPort, mach_port_t notifyPort, mach_port_t *outPrevious) {
    if (targetPort == MACH_PORT_NULL || notifyPort == MACH_PORT_NULL) return KERN_INVALID_ARGUMENT;
    mach_port_t prev = MACH_PORT_NULL;
    kern_return_t kr = mach_port_request_notification(mach_task_self(), targetPort, MACH_NOTIFY_DEAD_NAME, 0, notifyPort, MACH_MSG_TYPE_MAKE_SEND_ONCE, &prev);
    if (outPrevious) *outPrevious = prev;
    return kr;
}

#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_port_name_t not_port;
    mach_msg_trailer_t trailer;
} DeadNameNotificationMsg;
#pragma pack(pop)

kern_return_t OmniBridge_ReceiveDeadNameNotification(mach_port_t notifyPort, uint32_t timeoutMs, mach_port_t *outDeadPort) {
    if (notifyPort == MACH_PORT_NULL) return KERN_INVALID_ARGUMENT;
    DeadNameNotificationMsg msg;
    memset(&msg, 0, sizeof(msg));
    mach_msg_return_t mr = mach_msg(&msg.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof(msg), notifyPort, timeoutMs, MACH_PORT_NULL);
    if (mr != MACH_MSG_SUCCESS) return (kern_return_t)mr;
    if (msg.header.msgh_id == MACH_NOTIFY_DEAD_NAME) {
        if (outDeadPort) *outDeadPort = msg.not_port;
        return KERN_SUCCESS;
    }
    return KERN_FAILURE;
}

/* ========================================================================= */
/* Accessibility & Window Mutation Implementations                           */
/* ========================================================================= */

bool OmniBridge_GetWindowPID(int32_t cid, uint32_t wid, pid_t *outPID) {
    if (cid <= 0 || wid == 0 || outPID == NULL) return false;
    ensure_symbols_initialized();
    if (s_fn_GetWindowOwner && s_fn_CGSConnectionGetPID) {
        int32_t ownerCID = 0;
        CGError err = s_fn_GetWindowOwner(cid, wid, &ownerCID);
        if (err == kCGErrorSuccess && ownerCID > 0) {
            pid_t pid = 0;
            err = s_fn_CGSConnectionGetPID(ownerCID, &pid);
            if (err == kCGErrorSuccess && pid > 0) {
                *outPID = pid;
                return true;
            }
        }
    }
    CFArrayRef windowIDs = CFArrayCreate(kCFAllocatorDefault, (const void*[]){ (const void*)(uintptr_t)wid }, 1, NULL);
    if (windowIDs) {
        CFArrayRef infoList = CGWindowListCreateDescriptionFromArray(windowIDs);
        CFRelease(windowIDs);
        if (infoList) {
            if (CFArrayGetCount(infoList) > 0) {
                CFDictionaryRef info = (CFDictionaryRef)CFArrayGetValueAtIndex(infoList, 0);
                if (info) {
                    CFNumberRef pidNum = (CFNumberRef)CFDictionaryGetValue(info, kCGWindowOwnerPID);
                    if (pidNum) {
                        int val = 0;
                        if (CFNumberGetValue(pidNum, kCFNumberIntType, &val) && val > 0) {
                            *outPID = (pid_t)val;
                            CFRelease(infoList);
                            return true;
                        }
                    }
                }
            }
            CFRelease(infoList);
        }
    }
    return false;
}

bool OmniBridge_IsProcessTrusted(void) {
    return AXIsProcessTrusted();
}

AXUIElementRef OmniBridge_CopyWindowAXElement(pid_t pid, uint32_t wid) {
    if (pid <= 0 || wid == 0) return NULL;
    ensure_ax_symbols_initialized();
    AXUIElementRef appRef = AXUIElementCreateApplication(pid);
    if (!appRef) return NULL;

    CFTypeRef windowListRef = NULL;
    AXError err = AXUIElementCopyAttributeValue(appRef, (CFStringRef)kAXWindowsAttribute, &windowListRef);
    if (err != kAXErrorSuccess || !windowListRef || CFGetTypeID(windowListRef) != CFArrayGetTypeID()) {
        if (windowListRef) CFRelease(windowListRef);
        CFRelease(appRef);
        return NULL;
    }

    CFArrayRef windows = (CFArrayRef)windowListRef;
    CFIndex count = CFArrayGetCount(windows);
    AXUIElementRef matchedElement = NULL;

    if (s_fn_AXUIElementGetWindow) {
        for (CFIndex i = 0; i < count; i++) {
            AXUIElementRef win = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
            if (!win || CFGetTypeID(win) != AXUIElementGetTypeID()) continue;
            CGWindowID winID = 0;
            if (s_fn_AXUIElementGetWindow(win, &winID) == kAXErrorSuccess && winID == wid) {
                matchedElement = (AXUIElementRef)CFRetain(win);
                break;
            }
        }
    }

    if (!matchedElement) {
        int32_t cid = OmniBridge_GetConnectionID();
        CGRect targetBounds = CGRectNull;
        if (cid > 0 && OmniBridge_GetWindowBounds(cid, wid, &targetBounds) == kCGErrorSuccess && !CGRectIsNull(targetBounds)) {
            for (CFIndex i = 0; i < count; i++) {
                AXUIElementRef win = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
                if (!win || CFGetTypeID(win) != AXUIElementGetTypeID()) continue;
                CFTypeRef posVal = NULL, sizeVal = NULL;
                CGPoint pos = CGPointZero;
                CGSize size = CGSizeZero;
                bool hasPos = false, hasSize = false;

                if (AXUIElementCopyAttributeValue(win, (CFStringRef)kAXPositionAttribute, &posVal) == kAXErrorSuccess && posVal) {
                    if (CFGetTypeID(posVal) == AXValueGetTypeID()) {
                        hasPos = AXValueGetValue((AXValueRef)posVal, kAXValueTypeCGPoint, &pos);
                    }
                    CFRelease(posVal);
                }
                if (AXUIElementCopyAttributeValue(win, (CFStringRef)kAXSizeAttribute, &sizeVal) == kAXErrorSuccess && sizeVal) {
                    if (CFGetTypeID(sizeVal) == AXValueGetTypeID()) {
                        hasSize = AXValueGetValue((AXValueRef)sizeVal, kAXValueTypeCGSize, &size);
                    }
                    CFRelease(sizeVal);
                }
                if (hasPos && hasSize) {
                    if (fabs(pos.x - targetBounds.origin.x) < 3.0 &&
                        fabs(pos.y - targetBounds.origin.y) < 3.0 &&
                        fabs(size.width - targetBounds.size.width) < 3.0 &&
                        fabs(size.height - targetBounds.size.height) < 3.0) {
                        matchedElement = (AXUIElementRef)CFRetain(win);
                        break;
                    }
                }
            }
        }
    }

    CFRelease(windowListRef);
    CFRelease(appRef);
    return matchedElement;
}

bool OmniBridge_SetWindowPosition(AXUIElementRef windowElement, CGPoint pos) {
    if (!windowElement) return false;
    AXValueRef valRef = AXValueCreate(kAXValueTypeCGPoint, &pos);
    if (!valRef) return false;
    AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXPositionAttribute, valRef);
    CFRelease(valRef);
    return (err == kAXErrorSuccess);
}

bool OmniBridge_SetWindowSize(AXUIElementRef windowElement, CGSize size) {
    if (!windowElement || size.width <= 0 || size.height <= 0) return false;
    AXValueRef valRef = AXValueCreate(kAXValueTypeCGSize, &size);
    if (!valRef) return false;
    AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXSizeAttribute, valRef);
    CFRelease(valRef);
    return (err == kAXErrorSuccess);
}

bool OmniBridge_RaiseWindow(AXUIElementRef windowElement) {
    if (!windowElement) return false;
    return (AXUIElementPerformAction(windowElement, (CFStringRef)kAXRaiseAction) == kAXErrorSuccess);
}

bool OmniBridge_FocusWindow(AXUIElementRef windowElement) {
    if (!windowElement) return false;
    AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXMainAttribute, kCFBooleanTrue);
    pid_t pid = 0;
    if (AXUIElementGetPid(windowElement, &pid) == kAXErrorSuccess && pid > 0) {
        AXUIElementRef appRef = AXUIElementCreateApplication(pid);
        if (appRef) {
            AXUIElementSetAttributeValue(appRef, (CFStringRef)kAXFrontmostAttribute, kCFBooleanTrue);
            CFRelease(appRef);
        }
    }
    return true;
}

/* ========================================================================= */
/* System Gestures & DisplayLink / VBlank Synchronization                    */
/* ========================================================================= */

typedef CGError (*fn_SLSWindowRegisterForSystemGestures)(int32_t, uint32_t, uint32_t);
static fn_SLSWindowRegisterForSystemGestures s_fn_SLSWindowRegisterForSystemGestures = NULL;

CGError OmniBridge_RegisterForSystemGestures(int32_t cid, uint32_t wid, uint32_t gestureMask) {
    if (!s_fn_SLSWindowRegisterForSystemGestures) {
        s_fn_SLSWindowRegisterForSystemGestures = (fn_SLSWindowRegisterForSystemGestures)resolve_with_fallbacks(
            "_SLSWindowRegisterForSystemGestures",
            "SLSWindowRegisterForSystemGestures"
        );
    }
    if (s_fn_SLSWindowRegisterForSystemGestures) {
        return s_fn_SLSWindowRegisterForSystemGestures(cid, wid, gestureMask);
    }
    return kCGErrorCannotComplete;
}

typedef struct {
    CVDisplayLinkRef cvLink;
    OmniDisplayLinkCallback callback;
    void *userData;
    bool isRunning;
} OmniDisplayLinkWrapper;

static CVReturn OmniDisplayLink_OutputCallback(
    CVDisplayLinkRef displayLink,
    const CVTimeStamp *inNow,
    const CVTimeStamp *inOutputTime,
    CVOptionFlags flagsIn,
    CVOptionFlags *flagsOut,
    void *displayLinkContext
) {
    OmniDisplayLinkWrapper *wrapper = (OmniDisplayLinkWrapper *)displayLinkContext;
    if (!wrapper || !wrapper->callback) return kCVReturnSuccess;

    double nowSeconds = 0.0;
    double targetSeconds = 0.0;
    if (inNow && (inNow->flags & kCVTimeStampHostTimeValid)) {
        nowSeconds = (double)inNow->hostTime / 1000000000.0;
    } else {
        nowSeconds = CACurrentMediaTime();
    }
    if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
        targetSeconds = (double)inOutputTime->hostTime / 1000000000.0;
    } else {
        targetSeconds = nowSeconds + (1.0 / 120.0);
    }

    wrapper->callback(wrapper->userData, nowSeconds, targetSeconds);
    return kCVReturnSuccess;
}

void* OmniBridge_CreateDisplayLink(OmniDisplayLinkCallback callback, void *userData) {
    if (!callback) return NULL;
    OmniDisplayLinkWrapper *wrapper = (OmniDisplayLinkWrapper *)calloc(1, sizeof(OmniDisplayLinkWrapper));
    if (!wrapper) return NULL;

    wrapper->callback = callback;
    wrapper->userData = userData;

    CVReturn ret = CVDisplayLinkCreateWithActiveCGDisplays(&wrapper->cvLink);
    if (ret != kCVReturnSuccess || !wrapper->cvLink) {
        free(wrapper);
        return NULL;
    }

    CVDisplayLinkSetOutputCallback(wrapper->cvLink, OmniDisplayLink_OutputCallback, wrapper);
    return wrapper;
}

bool OmniBridge_StartDisplayLink(void *displayLinkRef) {
    if (!displayLinkRef) return false;
    OmniDisplayLinkWrapper *wrapper = (OmniDisplayLinkWrapper *)displayLinkRef;
    if (wrapper->isRunning) return true;
    CVReturn ret = CVDisplayLinkStart(wrapper->cvLink);
    if (ret == kCVReturnSuccess) {
        wrapper->isRunning = true;
        return true;
    }
    return false;
}

bool OmniBridge_StopDisplayLink(void *displayLinkRef) {
    if (!displayLinkRef) return false;
    OmniDisplayLinkWrapper *wrapper = (OmniDisplayLinkWrapper *)displayLinkRef;
    if (!wrapper->isRunning) return true;
    CVReturn ret = CVDisplayLinkStop(wrapper->cvLink);
    if (ret == kCVReturnSuccess) {
        wrapper->isRunning = false;
        return true;
    }
    return false;
}

void OmniBridge_DestroyDisplayLink(void *displayLinkRef) {
    if (!displayLinkRef) return;
    OmniDisplayLinkWrapper *wrapper = (OmniDisplayLinkWrapper *)displayLinkRef;
    if (wrapper->isRunning) {
        CVDisplayLinkStop(wrapper->cvLink);
        wrapper->isRunning = false;
    }
    if (wrapper->cvLink) {
        CVDisplayLinkRelease(wrapper->cvLink);
        wrapper->cvLink = NULL;
    }
    free(wrapper);
}
