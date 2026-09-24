#include "OmniBridge.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <os/log.h>
#include <stdatomic.h>
#include <unistd.h>
#include <mach/mach_time.h>
#include <CoreVideo/CoreVideo.h>
#include <QuartzCore/QuartzCore.h>
#include <IOKit/pwr_mgt/IOPMLib.h>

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

    // Strip leading underscore if passed by callers (POSIX dlsym requires un-prefixed symbol names)
    const char *lookup_name = (name[0] == '_') ? (name + 1) : name;
    void *sym = NULL;
    if (s_skylight_handle && s_skylight_handle != RTLD_DEFAULT) {
        sym = dlsym(s_skylight_handle, lookup_name);
        if (!sym && lookup_name != name) {
            sym = dlsym(s_skylight_handle, name);
        }
    }
    if (!sym) {
        sym = dlsym(RTLD_DEFAULT, lookup_name);
        if (!sym && lookup_name != name) {
            sym = dlsym(RTLD_DEFAULT, name);
        }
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
typedef CGError (*fn_SLSTransactionMoveWindowWithGroup)(void *transaction, uint32_t wid, CGPoint delta);
typedef void (*fn_SLSTransactionClearWindowLockedBounds)(void *transaction, uint32_t wid);
typedef CGError (*fn_CopyDisplayUUID)(CGDirectDisplayID, CFUUIDRef *);
typedef CFDictionaryRef (*fn_SLSCopyDisplayInfoDictionary)(CGDirectDisplayID);
typedef CGError (*fn_SLSBeginDisplayConfiguration)(CGSDisplayConfigRef *);
typedef CGError (*fn_SLSConfigureDisplayOrigin)(CGSDisplayConfigRef, CGDirectDisplayID, int32_t, int32_t);
typedef CGError (*fn_SLSCompleteDisplayConfiguration)(CGSDisplayConfigRef, CGConfigureOption);
typedef CGError (*fn_SLSCancelDisplayConfiguration)(CGSDisplayConfigRef);
typedef CGError (*fn_SLRestorePermanentDisplayConfiguration)(void);
typedef CGError (*fn_SLSGetDisplayMenubarHeight)(CGDirectDisplayID, int32_t *);
typedef CGError (*fn_SLSSetDockRectWithReason)(int32_t, CGRect, int32_t);
typedef CGError (*fn_SLSSetUniversalOwner)(int32_t);
typedef CGError (*fn_SLSSetOtherUniversalConnection)(int32_t, int32_t);
typedef void (*fn_SLSTransactionSetWindowSystemLevel)(void *, uint32_t, int32_t);
typedef void (*fn_SLSTransactionSetWindowTrustedForObscuring)(void *, uint32_t, Boolean);
typedef CGError (*fn_SLSWindowSetTrustedForObscuring)(int32_t, uint32_t);
typedef void (*fn_SLSTransactionSetWindowTouchCornerResizeRegion)(void *, uint32_t, CFTypeRef);
typedef void (*fn_SLSTransactionSetWindowTransform3D)(void *, uint32_t, const void *);
typedef CFDictionaryRef (*fn_SLSWindowDescriptionDictionaryCreateCleansedCopy)(CFDictionaryRef, uint32_t);
typedef CFArrayRef (*fn_SLSWindowDescriptionArrayCreateCleansedCopy)(CFArrayRef, uint32_t);
typedef SLSLegacyCursorData (*fn_SLSCopyLegacyCursorData)(void);
typedef CFTypeRef (*fn_SLSGetCornerTouchResizeRegionLegacy)(uint32_t);
typedef CGError (*fn_SLSLegacyCursorDataTransformLayerToISpace)(void *, void *);
typedef CGError (*fn_CGSAddWindowToWindowMovementGroup)(int32_t, uint32_t, uint32_t);
typedef CGError (*fn_CGSRemoveWindowFromWindowMovementGroup)(int32_t, uint32_t, uint32_t);
typedef CGError (*fn_CGSConnectionGetPID)(int32_t, pid_t *);
typedef void* (*fn_CGSConnectionByID)(int32_t);
typedef CGError (*fn_SLSCaptureWindowsContentsToRectWithOptions)(int32_t, const uint32_t *, bool, CGRect, uint32_t, CGImageRef *);
typedef CFArrayRef (*fn_SLSHWCaptureWindowListInRect)(int32_t, const uint32_t *, uint32_t, uint32_t, CGRect);
typedef void (*fn_SACLockScreenImmediate)(void);
typedef double (*fn_SLSSecondsSinceLastInputEvent)(uint32_t);
typedef CGError (*fn_DisplayServicesSetPowerMode)(CGDirectDisplayID, int);
typedef int (*fn_DisplayServicesGetPowerMode)(CGDirectDisplayID);
typedef CGError (*fn_SLSDisplayManagerRequestDisplaysIdle)(void);
typedef void (*fn_SLSTransactionSetWindowCornerRadius)(void *, uint32_t, double);
typedef void (*fn_SLSTransactionSetWindowContentBlurRadius)(void *, uint32_t, double);
typedef void (*fn_SLSTransactionSetWindowBrightness)(void *, uint32_t, float);
typedef CGError (*fn_SLSSetWindowListBrightness)(int32_t, const uint32_t *, const float *, uint32_t);
typedef CGError (*fn_SLSSetWindowShadowAndRimParameters)(int32_t, uint32_t, double, double, double, double, double);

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
static fn_SLSTransactionMoveWindowWithGroup s_fn_SLSTransactionMoveWindowWithGroup = NULL;
static fn_SLSTransactionClearWindowLockedBounds s_fn_SLSTransactionClearWindowLockedBounds = NULL;
static fn_CopyDisplayUUID                  s_fn_CopyDisplayUUID = NULL;
static fn_SLSSetUniversalOwner             s_fn_SLSSetUniversalOwner = NULL;
static fn_SLSSetOtherUniversalConnection   s_fn_SLSSetOtherUniversalConnection = NULL;
static fn_SLSTransactionSetWindowSystemLevel s_fn_SLSTransactionSetWindowSystemLevel = NULL;
static fn_SLSTransactionSetWindowTrustedForObscuring s_fn_SLSTransactionSetWindowTrustedForObscuring = NULL;
static fn_SLSWindowSetTrustedForObscuring  s_fn_SLSWindowSetTrustedForObscuring = NULL;
static fn_SLSTransactionSetWindowTouchCornerResizeRegion s_fn_SLSTransactionSetWindowTouchCornerResizeRegion = NULL;
static fn_SLSTransactionSetWindowTransform3D s_fn_SLSTransactionSetWindowTransform3D = NULL;
static fn_SLSWindowDescriptionDictionaryCreateCleansedCopy s_fn_SLSWindowDescriptionDictionaryCreateCleansedCopy = NULL;
static fn_SLSWindowDescriptionArrayCreateCleansedCopy s_fn_SLSWindowDescriptionArrayCreateCleansedCopy = NULL;
static fn_SLSCopyLegacyCursorData          s_fn_SLSCopyLegacyCursorData = NULL;
static fn_SLSGetCornerTouchResizeRegionLegacy s_fn_SLSGetCornerTouchResizeRegionLegacy = NULL;
static fn_SLSLegacyCursorDataTransformLayerToISpace s_fn_SLSLegacyCursorDataTransformLayerToISpace = NULL;
static fn_CGSAddWindowToWindowMovementGroup s_fn_CGSAddWindowToWindowMovementGroup = NULL;
static fn_CGSRemoveWindowFromWindowMovementGroup s_fn_CGSRemoveWindowFromWindowMovementGroup = NULL;
static fn_CGSConnectionGetPID              s_fn_CGSConnectionGetPID = NULL;
static fn_CGSConnectionByID                s_fn_CGSConnectionByID = NULL;

/* Function pointer typedefs for Window Query and Corner Radii */
typedef void* (*fn_SLSWindowQueryCreate)(CFDictionaryRef);
typedef void* (*fn_SLSWindowQueryRun)(int32_t, void*, uint64_t);
typedef void* (*fn_SLSWindowQueryResultCopyWindows)(void*);
typedef int32_t (*fn_SLSWindowIteratorGetCount)(void*);
typedef uint32_t (*fn_SLSWindowIteratorGetWindowID)(void*, int32_t);
typedef CFArrayRef (*fn_SLSWindowIteratorGetResolvedCornerRadii)(void*, int32_t);
typedef bool (*fn_SLSWindowIteratorAdvance)(void*);

/* Function pointer typedefs for Connection Notifications */
typedef CGError (*fn_CGSRegisterConnectionNotifyProc)(int32_t, OmniWindowNotifyProc, uint32_t, void*);
typedef CGError (*fn_CGSRemoveConnectionNotifyProc)(int32_t, OmniWindowNotifyProc, uint32_t, void*);
typedef CGError (*fn_SLSRequestNotificationsForWindows)(int32_t, const uint32_t*, int32_t);

/* Function pointer typedefs for Window Movement, Shaping & Fronting SPIs */
typedef CGError (*fn_SLSMoveWindow)(int32_t, uint32_t, const CGPoint *);
typedef CGError (*fn_SLSMoveWindowWithGroup)(int32_t, uint32_t, const CGPoint *);
typedef CGError (*fn_SLSSetWindowShape)(int32_t, uint32_t, float, float, CFTypeRef);
typedef CGError (*fn_CGSNewRegionWithRect)(const CGRect *, CFTypeRef *);
typedef CGError (*fn_SLPSSetFrontProcessWithOptions)(ProcessSerialNumber *, uint32_t, uint32_t);
typedef OSStatus (*fn_GetProcessForPID)(pid_t, ProcessSerialNumber *);
typedef CGError (*fn_SLSSpaceSetFrontPSN)(int32_t, uint64_t, ProcessSerialNumber);
typedef uint64_t (*fn_SLSWindowIteratorGetTags)(void*, int32_t);
typedef uint32_t (*fn_SLSWindowIteratorGetParentID)(void*, int32_t);
typedef CGError (*fn_SLPSPostEventRecordTo)(ProcessSerialNumber *, const uint8_t *);
typedef CGError (*fn_SLSGetSymbolicHotKeyValue)(uint32_t, uint16_t *, uint16_t *, uint32_t *);
typedef bool (*fn_SLSIsSymbolicHotKeyEnabled)(uint32_t);
typedef CGError (*fn_SLSSetSymbolicHotKeyEnabled)(uint32_t, bool);
typedef CGError (*fn_SLSGetSymbolicHotKeyValuesAndStates)(const uint32_t *, uint32_t, uint16_t *, uint16_t *, uint32_t *, unsigned char *);
typedef int32_t (*fn_SLSSpaceGetType)(int32_t, uint64_t);
typedef CGError (*fn_SLSWarpCursorPosition)(int32_t, float, float);
typedef CGError (*fn_SLSSetMouseFocusWindow)(int32_t, uint32_t);
typedef CGError (*fn_SLSTakeMouseFocusTracking)(bool, ...);

static fn_SLSWindowQueryCreate                  s_fn_SLSWindowQueryCreate = NULL;
static fn_SLSWindowQueryRun                     s_fn_SLSWindowQueryRun = NULL;
static fn_SLSWindowQueryResultCopyWindows       s_fn_SLSWindowQueryResultCopyWindows = NULL;
static fn_SLSWindowIteratorGetCount             s_fn_SLSWindowIteratorGetCount = NULL;
static fn_SLSWindowIteratorGetWindowID          s_fn_SLSWindowIteratorGetWindowID = NULL;
static fn_SLSWindowIteratorGetResolvedCornerRadii s_fn_SLSWindowIteratorGetResolvedCornerRadii = NULL;
static fn_SLSWindowIteratorAdvance              s_fn_SLSWindowIteratorAdvance = NULL;

static fn_CGSRegisterConnectionNotifyProc       s_fn_CGSRegisterConnectionNotifyProc = NULL;
static fn_CGSRemoveConnectionNotifyProc          s_fn_CGSRemoveConnectionNotifyProc = NULL;
static fn_SLSRequestNotificationsForWindows      s_fn_SLSRequestNotificationsForWindows = NULL;

static fn_SLSMoveWindow                   s_fn_SLSMoveWindow = NULL;
static fn_SLSMoveWindowWithGroup          s_fn_SLSMoveWindowWithGroup = NULL;
static fn_SLSSetWindowShape               s_fn_SLSSetWindowShape = NULL;
static fn_CGSNewRegionWithRect            s_fn_CGSNewRegionWithRect = NULL;
static fn_SLPSSetFrontProcessWithOptions  s_fn_SLPSSetFrontProcessWithOptions = NULL;
static fn_GetProcessForPID                s_fn_GetProcessForPID = NULL;
static fn_SLSSpaceSetFrontPSN             s_fn_SLSSpaceSetFrontPSN = NULL;
static fn_SLSWindowIteratorGetTags        s_fn_SLSWindowIteratorGetTags = NULL;
static fn_SLSWindowIteratorGetParentID    s_fn_SLSWindowIteratorGetParentID = NULL;
static fn_SLPSPostEventRecordTo           s_fn_SLPSPostEventRecordTo = NULL;
static fn_SLSGetSymbolicHotKeyValue       s_fn_SLSGetSymbolicHotKeyValue = NULL;
static fn_SLSIsSymbolicHotKeyEnabled      s_fn_SLSIsSymbolicHotKeyEnabled = NULL;
static fn_SLSSetSymbolicHotKeyEnabled     s_fn_SLSSetSymbolicHotKeyEnabled = NULL;
static fn_SLSGetSymbolicHotKeyValuesAndStates s_fn_SLSGetSymbolicHotKeyValuesAndStates = NULL;
static fn_SLSSpaceGetType                 s_fn_SLSSpaceGetType = NULL;
static fn_SLSWarpCursorPosition            s_fn_SLSWarpCursorPosition = NULL;
static fn_SLSSetMouseFocusWindow           s_fn_SLSSetMouseFocusWindow = NULL;
static fn_SLSTakeMouseFocusTracking        s_fn_SLSTakeMouseFocusTracking = NULL;
static fn_SLSCopyDisplayInfoDictionary    s_fn_SLSCopyDisplayInfoDictionary = NULL;
static fn_SLSBeginDisplayConfiguration    s_fn_SLSBeginDisplayConfiguration = NULL;
static fn_SLSConfigureDisplayOrigin       s_fn_SLSConfigureDisplayOrigin = NULL;
static fn_SLSCompleteDisplayConfiguration s_fn_SLSCompleteDisplayConfiguration = NULL;
static fn_SLSCancelDisplayConfiguration   s_fn_SLSCancelDisplayConfiguration = NULL;
static fn_SLRestorePermanentDisplayConfiguration s_fn_SLRestorePermanentDisplayConfiguration = NULL;
static fn_SLSGetDisplayMenubarHeight      s_fn_SLSGetDisplayMenubarHeight = NULL;
static fn_SLSSetDockRectWithReason        s_fn_SLSSetDockRectWithReason = NULL;
static fn_SLSCaptureWindowsContentsToRectWithOptions s_fn_SLSCaptureWindowsContentsToRectWithOptions = NULL;
static fn_SLSHWCaptureWindowListInRect    s_fn_SLSHWCaptureWindowListInRect = NULL;
static fn_SACLockScreenImmediate          s_fn_SACLockScreenImmediate = NULL;
static fn_SLSSecondsSinceLastInputEvent   s_fn_SLSSecondsSinceLastInputEvent = NULL;
static fn_DisplayServicesSetPowerMode     s_fn_DisplayServicesSetPowerMode = NULL;
static fn_DisplayServicesGetPowerMode     s_fn_DisplayServicesGetPowerMode = NULL;
static fn_SLSDisplayManagerRequestDisplaysIdle s_fn_SLSDisplayManagerRequestDisplaysIdle = NULL;
static fn_SLSTransactionSetWindowCornerRadius s_fn_SLSTransactionSetWindowCornerRadius = NULL;
static fn_SLSTransactionSetWindowContentBlurRadius s_fn_SLSTransactionSetWindowContentBlurRadius = NULL;
static fn_SLSTransactionSetWindowBrightness s_fn_SLSTransactionSetWindowBrightness = NULL;
static fn_SLSSetWindowListBrightness      s_fn_SLSSetWindowListBrightness = NULL;
static fn_SLSSetWindowShadowAndRimParameters s_fn_SLSSetWindowShadowAndRimParameters = NULL;

static _Atomic(uint64_t) s_ax_mutation_count = 0;

static pthread_once_t s_symbols_init_once = PTHREAD_ONCE_INIT;
static pthread_once_t s_cgs_conn_init_once = PTHREAD_ONCE_INIT;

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
    s_fn_SLSTransactionMoveWindowWithGroup = (fn_SLSTransactionMoveWindowWithGroup)resolve_with_fallbacks("SLSTransactionMoveWindowWithGroup", NULL);
    s_fn_SLSTransactionClearWindowLockedBounds = (fn_SLSTransactionClearWindowLockedBounds)resolve_with_fallbacks("SLSTransactionClearWindowLockedBounds", NULL);
    s_fn_CopyDisplayUUID = (fn_CopyDisplayUUID)resolve_with_fallbacks("SLSCopyDisplayUUID", "CGSCopyDisplayUUID");
    s_fn_SLSSetUniversalOwner = (fn_SLSSetUniversalOwner)resolve_with_fallbacks("SLSSetUniversalOwner", "CGSSetUniversalOwner");
    s_fn_SLSSetOtherUniversalConnection = (fn_SLSSetOtherUniversalConnection)resolve_with_fallbacks("SLSSetOtherUniversalConnection", "CGSSetOtherUniversalConnection");
    s_fn_SLSTransactionSetWindowSystemLevel = (fn_SLSTransactionSetWindowSystemLevel)resolve_with_fallbacks("SLSTransactionSetWindowSystemLevel", NULL);
    s_fn_SLSTransactionSetWindowTrustedForObscuring = (fn_SLSTransactionSetWindowTrustedForObscuring)resolve_with_fallbacks("SLSTransactionSetWindowTrustedForObscuring", "_SLSTransactionSetWindowTrustedForObscuring");
    s_fn_SLSWindowSetTrustedForObscuring = (fn_SLSWindowSetTrustedForObscuring)resolve_with_fallbacks("SLSWindowSetTrustedForObscuring", "_SLSWindowSetTrustedForObscuring");
    s_fn_SLSTransactionSetWindowTouchCornerResizeRegion = (fn_SLSTransactionSetWindowTouchCornerResizeRegion)resolve_with_fallbacks("SLSTransactionSetWindowTouchCornerResizeRegion", "SLSTransactionSetWindowDirectTouchResizeEventShape");
    if (!s_fn_SLSTransactionSetWindowTouchCornerResizeRegion) {
        s_fn_SLSTransactionSetWindowTouchCornerResizeRegion = (fn_SLSTransactionSetWindowTouchCornerResizeRegion)resolve_with_fallbacks("_SLSTransactionSetWindowTouchCornerResizeRegion", NULL);
    }
    s_fn_SLSTransactionSetWindowTransform3D = (fn_SLSTransactionSetWindowTransform3D)resolve_with_fallbacks("SLSTransactionSetWindowTransform3D", "_SLSTransactionSetWindowTransform3D");
    s_fn_SLSWindowDescriptionDictionaryCreateCleansedCopy = (fn_SLSWindowDescriptionDictionaryCreateCleansedCopy)resolve_with_fallbacks("SLSWindowDescriptionDictionaryCreateCleansedCopy", "SLSWindowDescriptionCreateCleansedCopyStrippingRestrictedValues");
    s_fn_SLSWindowDescriptionArrayCreateCleansedCopy = (fn_SLSWindowDescriptionArrayCreateCleansedCopy)resolve_with_fallbacks("SLSWindowDescriptionArrayCreateCleansedCopy", "SLSWindowDescriptionArrayCreateCleansedCopyStrippingDefaultUncapturable");
    s_fn_SLSCopyLegacyCursorData = (fn_SLSCopyLegacyCursorData)resolve_with_fallbacks("SLSCopyLegacyCursorData", "_SLSCopyLegacyCursorData");
    s_fn_SLSGetCornerTouchResizeRegionLegacy = (fn_SLSGetCornerTouchResizeRegionLegacy)resolve_with_fallbacks("SLSGetCornerTouchResizeRegionLegacy", "_SLSGetCornerTouchResizeRegionLegacy");
    s_fn_SLSLegacyCursorDataTransformLayerToISpace = (fn_SLSLegacyCursorDataTransformLayerToISpace)resolve_with_fallbacks("SLSLegacyCursorDataTransformLayerToISpace", "_SLSLegacyCursorDataTransformLayerToISpace");
    s_fn_CGSAddWindowToWindowMovementGroup = (fn_CGSAddWindowToWindowMovementGroup)resolve_with_fallbacks("SLSAddWindowToWindowMovementGroup", "CGSAddWindowToWindowMovementGroup");
    s_fn_CGSRemoveWindowFromWindowMovementGroup = (fn_CGSRemoveWindowFromWindowMovementGroup)resolve_with_fallbacks("SLSRemoveWindowFromWindowMovementGroup", "CGSRemoveWindowFromWindowMovementGroup");
    s_fn_CGSConnectionGetPID = (fn_CGSConnectionGetPID)resolve_with_fallbacks("SLSConnectionGetPID", "CGSConnectionGetPID");

    s_fn_SLSWindowQueryCreate = (fn_SLSWindowQueryCreate)resolve_with_fallbacks("SLSWindowQueryCreate", "CGSWindowQueryCreate");
    s_fn_SLSWindowQueryRun = (fn_SLSWindowQueryRun)resolve_with_fallbacks("SLSWindowQueryRun", "CGSWindowQueryRun");
    s_fn_SLSWindowQueryResultCopyWindows = (fn_SLSWindowQueryResultCopyWindows)resolve_with_fallbacks("SLSWindowQueryResultCopyWindows", NULL);
    s_fn_SLSWindowIteratorGetCount = (fn_SLSWindowIteratorGetCount)resolve_with_fallbacks("SLSWindowIteratorGetCount", NULL);
    s_fn_SLSWindowIteratorGetWindowID = (fn_SLSWindowIteratorGetWindowID)resolve_with_fallbacks("SLSWindowIteratorGetWindowID", NULL);
    s_fn_SLSWindowIteratorGetResolvedCornerRadii = (fn_SLSWindowIteratorGetResolvedCornerRadii)resolve_with_fallbacks("SLSWindowIteratorGetResolvedCornerRadii", NULL);
    s_fn_SLSWindowIteratorAdvance = (fn_SLSWindowIteratorAdvance)resolve_with_fallbacks("SLSWindowIteratorAdvance", NULL);

    s_fn_CGSRegisterConnectionNotifyProc = (fn_CGSRegisterConnectionNotifyProc)resolve_with_fallbacks("CGSRegisterConnectionNotifyProc", "SLSRegisterConnectionNotifyProc");
    s_fn_CGSRemoveConnectionNotifyProc = (fn_CGSRemoveConnectionNotifyProc)resolve_with_fallbacks("CGSRemoveConnectionNotifyProc", "SLSRemoveConnectionNotifyProc");
    s_fn_SLSRequestNotificationsForWindows = (fn_SLSRequestNotificationsForWindows)resolve_with_fallbacks("SLSRequestNotificationsForWindows", "CGSRequestNotificationsForWindows");

    s_fn_SLSMoveWindow = (fn_SLSMoveWindow)resolve_with_fallbacks("SLSMoveWindow", "CGSMoveWindow");
    s_fn_SLSMoveWindowWithGroup = (fn_SLSMoveWindowWithGroup)resolve_with_fallbacks("SLSMoveWindowWithGroup", "CGSMoveWindowWithGroup");
    s_fn_SLSSetWindowShape = (fn_SLSSetWindowShape)resolve_with_fallbacks("SLSSetWindowShape", "CGSSetWindowShape");
    s_fn_CGSNewRegionWithRect = (fn_CGSNewRegionWithRect)resolve_with_fallbacks("CGSNewRegionWithRect", "SLSNewRegionWithRect");
    s_fn_SLPSSetFrontProcessWithOptions = (fn_SLPSSetFrontProcessWithOptions)resolve_with_fallbacks("_SLPSSetFrontProcessWithOptions", "SLPSSetFrontProcessWithOptions");
    if (!s_fn_SLPSSetFrontProcessWithOptions) {
        s_fn_SLPSSetFrontProcessWithOptions = (fn_SLPSSetFrontProcessWithOptions)dlsym(RTLD_DEFAULT, "_SLPSSetFrontProcessWithOptions");
        if (!s_fn_SLPSSetFrontProcessWithOptions) {
            s_fn_SLPSSetFrontProcessWithOptions = (fn_SLPSSetFrontProcessWithOptions)dlsym(RTLD_DEFAULT, "SLPSSetFrontProcessWithOptions");
        }
    }
    s_fn_SLSSpaceSetFrontPSN = (fn_SLSSpaceSetFrontPSN)resolve_with_fallbacks("SLSSpaceSetFrontPSN", "CGSSpaceSetFrontPSN");
    s_fn_SLSWindowIteratorGetTags = (fn_SLSWindowIteratorGetTags)resolve_with_fallbacks("SLSWindowIteratorGetTags", "CGSWindowIteratorGetTags");
    s_fn_SLSWindowIteratorGetParentID = (fn_SLSWindowIteratorGetParentID)resolve_with_fallbacks("SLSWindowIteratorGetParentID", "CGSWindowIteratorGetParentID");

    s_fn_SLPSPostEventRecordTo = (fn_SLPSPostEventRecordTo)resolve_with_fallbacks("SLPSPostEventRecordTo", "_SLPSPostEventRecordTo");
    if (!s_fn_SLPSPostEventRecordTo) {
        s_fn_SLPSPostEventRecordTo = (fn_SLPSPostEventRecordTo)dlsym(RTLD_DEFAULT, "SLPSPostEventRecordTo");
        if (!s_fn_SLPSPostEventRecordTo) {
            s_fn_SLPSPostEventRecordTo = (fn_SLPSPostEventRecordTo)dlsym(RTLD_DEFAULT, "_SLPSPostEventRecordTo");
        }
    }
    s_fn_SLSGetSymbolicHotKeyValue = (fn_SLSGetSymbolicHotKeyValue)resolve_with_fallbacks("SLSGetSymbolicHotKeyValue", "CGSGetSymbolicHotKeyValue");
    s_fn_SLSIsSymbolicHotKeyEnabled = (fn_SLSIsSymbolicHotKeyEnabled)resolve_with_fallbacks("SLSIsSymbolicHotKeyEnabled", "CGSIsSymbolicHotKeyEnabled");
    s_fn_SLSSetSymbolicHotKeyEnabled = (fn_SLSSetSymbolicHotKeyEnabled)resolve_with_fallbacks("SLSSetSymbolicHotKeyEnabled", "CGSSetSymbolicHotKeyEnabled");
    s_fn_SLSGetSymbolicHotKeyValuesAndStates = (fn_SLSGetSymbolicHotKeyValuesAndStates)resolve_with_fallbacks("SLSGetSymbolicHotKeyValuesAndStates", "CGSGetSymbolicHotKeyValuesAndStates");
    s_fn_SLSSpaceGetType = (fn_SLSSpaceGetType)resolve_with_fallbacks("SLSSpaceGetType", "CGSSpaceGetType");
    s_fn_SLSWarpCursorPosition = (fn_SLSWarpCursorPosition)resolve_with_fallbacks("SLSWarpCursorPosition", "CGSWarpCursorPosition");
    if (!s_fn_SLSWarpCursorPosition) {
        s_fn_SLSWarpCursorPosition = (fn_SLSWarpCursorPosition)resolve_with_fallbacks("_SLSWarpCursorPosition", "_CGSWarpCursorPosition");
    }
    s_fn_SLSSetMouseFocusWindow = (fn_SLSSetMouseFocusWindow)resolve_with_fallbacks("SLSSetMouseFocusWindow", "CGSSetMouseFocusWindow");
    if (!s_fn_SLSSetMouseFocusWindow) {
        s_fn_SLSSetMouseFocusWindow = (fn_SLSSetMouseFocusWindow)resolve_with_fallbacks("_SLSSetMouseFocusWindow", "_CGSSetMouseFocusWindow");
    }
    s_fn_SLSTakeMouseFocusTracking = (fn_SLSTakeMouseFocusTracking)resolve_with_fallbacks("SLSTakeMouseFocusTracking", "_SLSTakeMouseFocusTracking");
    if (!s_fn_SLSTakeMouseFocusTracking) {
        s_fn_SLSTakeMouseFocusTracking = (fn_SLSTakeMouseFocusTracking)resolve_with_fallbacks("CGSTakeMouseFocusTracking", "_CGSTakeMouseFocusTracking");
    }

    s_fn_SLSCopyDisplayInfoDictionary = (fn_SLSCopyDisplayInfoDictionary)resolve_with_fallbacks("SLSCopyDisplayInfoDictionary", "CGSCopyDisplayInfoDictionary");
    s_fn_SLSBeginDisplayConfiguration = (fn_SLSBeginDisplayConfiguration)resolve_with_fallbacks("SLSBeginDisplayConfiguration", "CGSBeginDisplayConfiguration");
    s_fn_SLSConfigureDisplayOrigin = (fn_SLSConfigureDisplayOrigin)resolve_with_fallbacks("SLSConfigureDisplayOrigin", "CGSConfigureDisplayOrigin");
    s_fn_SLSCompleteDisplayConfiguration = (fn_SLSCompleteDisplayConfiguration)resolve_with_fallbacks("SLSCompleteDisplayConfiguration", "CGSCompleteDisplayConfiguration");
    s_fn_SLSCancelDisplayConfiguration = (fn_SLSCancelDisplayConfiguration)resolve_with_fallbacks("SLSCancelDisplayConfiguration", "CGSCancelDisplayConfiguration");
    s_fn_SLRestorePermanentDisplayConfiguration = (fn_SLRestorePermanentDisplayConfiguration)resolve_with_fallbacks("SLRestorePermanentDisplayConfiguration", "SLSRestorePermanentDisplayConfiguration");
    s_fn_SLSGetDisplayMenubarHeight = (fn_SLSGetDisplayMenubarHeight)resolve_with_fallbacks("SLSGetDisplayMenubarHeight", "CGSGetDisplayMenubarHeight");
    s_fn_SLSSetDockRectWithReason = (fn_SLSSetDockRectWithReason)resolve_with_fallbacks("SLSSetDockRectWithReason", "CGSSetDockRectWithReason");

    s_fn_SLSCaptureWindowsContentsToRectWithOptions = (fn_SLSCaptureWindowsContentsToRectWithOptions)resolve_with_fallbacks("SLSCaptureWindowsContentsToRectWithOptions", "_SLSCaptureWindowsContentsToRectWithOptions");
    s_fn_SLSHWCaptureWindowListInRect = (fn_SLSHWCaptureWindowListInRect)resolve_with_fallbacks("SLSHWCaptureWindowListInRect", "_SLSHWCaptureWindowListInRect");

    void *login_handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY | RTLD_GLOBAL);
    if (login_handle) {
        s_fn_SACLockScreenImmediate = (fn_SACLockScreenImmediate)dlsym(login_handle, "SACLockScreenImmediate");
        if (!s_fn_SACLockScreenImmediate) {
            s_fn_SACLockScreenImmediate = (fn_SACLockScreenImmediate)dlsym(login_handle, "_SACLockScreenImmediate");
        }
    }
    if (!s_fn_SACLockScreenImmediate) {
        s_fn_SACLockScreenImmediate = (fn_SACLockScreenImmediate)dlsym(RTLD_DEFAULT, "SACLockScreenImmediate");
        if (!s_fn_SACLockScreenImmediate) {
            s_fn_SACLockScreenImmediate = (fn_SACLockScreenImmediate)dlsym(RTLD_DEFAULT, "_SACLockScreenImmediate");
        }
    }

    s_fn_SLSSecondsSinceLastInputEvent = (fn_SLSSecondsSinceLastInputEvent)resolve_with_fallbacks("SLSSecondsSinceLastInputEvent", "_SLSSecondsSinceLastInputEvent");
    if (!s_fn_SLSSecondsSinceLastInputEvent) {
        s_fn_SLSSecondsSinceLastInputEvent = (fn_SLSSecondsSinceLastInputEvent)resolve_with_fallbacks("CGSSecondsSinceLastInputEvent", "_CGSSecondsSinceLastInputEvent");
    }

    void *ds_handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_GLOBAL);
    if (ds_handle) {
        s_fn_DisplayServicesSetPowerMode = (fn_DisplayServicesSetPowerMode)dlsym(ds_handle, "DisplayServicesSetPowerMode");
        if (!s_fn_DisplayServicesSetPowerMode) {
            s_fn_DisplayServicesSetPowerMode = (fn_DisplayServicesSetPowerMode)dlsym(ds_handle, "_DisplayServicesSetPowerMode");
        }
        s_fn_DisplayServicesGetPowerMode = (fn_DisplayServicesGetPowerMode)dlsym(ds_handle, "DisplayServicesGetPowerMode");
        if (!s_fn_DisplayServicesGetPowerMode) {
            s_fn_DisplayServicesGetPowerMode = (fn_DisplayServicesGetPowerMode)dlsym(ds_handle, "_DisplayServicesGetPowerMode");
        }
    }
    if (!s_fn_DisplayServicesSetPowerMode) {
        s_fn_DisplayServicesSetPowerMode = (fn_DisplayServicesSetPowerMode)dlsym(RTLD_DEFAULT, "DisplayServicesSetPowerMode");
    }
    if (!s_fn_DisplayServicesGetPowerMode) {
        s_fn_DisplayServicesGetPowerMode = (fn_DisplayServicesGetPowerMode)dlsym(RTLD_DEFAULT, "DisplayServicesGetPowerMode");
    }

    s_fn_SLSDisplayManagerRequestDisplaysIdle = (fn_SLSDisplayManagerRequestDisplaysIdle)resolve_with_fallbacks("SLSDisplayManagerRequestDisplaysIdle", "_SLSDisplayManagerRequestDisplaysIdle");

    s_fn_SLSTransactionSetWindowCornerRadius = (fn_SLSTransactionSetWindowCornerRadius)resolve_with_fallbacks("SLSTransactionSetWindowCornerRadius", "_SLSTransactionSetWindowCornerRadius");
    s_fn_SLSTransactionSetWindowContentBlurRadius = (fn_SLSTransactionSetWindowContentBlurRadius)resolve_with_fallbacks("SLSTransactionSetWindowContentBlurRadius", "_SLSTransactionSetWindowContentBlurRadius");
    s_fn_SLSTransactionSetWindowBrightness = (fn_SLSTransactionSetWindowBrightness)resolve_with_fallbacks("SLSTransactionSetWindowBrightness", "_SLSTransactionSetWindowBrightness");
    s_fn_SLSSetWindowListBrightness = (fn_SLSSetWindowListBrightness)resolve_with_fallbacks("SLSSetWindowListBrightness", "_SLSSetWindowListBrightness");
    s_fn_SLSSetWindowShadowAndRimParameters = (fn_SLSSetWindowShadowAndRimParameters)resolve_with_fallbacks("SLSSetWindowShadowAndRimParameters", "_SLSSetWindowShadowAndRimParameters");

    void *hiservices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY | RTLD_GLOBAL);
    if (hiservices) {
        s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(hiservices, "GetProcessForPID");
        if (!s_fn_GetProcessForPID) {
            s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(hiservices, "_GetProcessForPID");
        }
    }
    if (!s_fn_GetProcessForPID) {
        s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(RTLD_DEFAULT, "GetProcessForPID");
        if (!s_fn_GetProcessForPID) {
            s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(RTLD_DEFAULT, "_GetProcessForPID");
        }
    }
}

static inline void ensure_symbols_initialized(void) {
    pthread_once(&s_symbols_init_once, OmniBridge_InitAllSymbolsInternal);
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
    if (!s_fn_CopyWindowsWithOptionsAndTags || cid <= 0) return NULL;
    CFArrayRef emptySpaces = NULL;
    CFArrayRef effectiveSpaces = spaces;
    if (!effectiveSpaces) {
        emptySpaces = CFArrayCreate(kCFAllocatorDefault, NULL, 0, &kCFTypeArrayCallBacks);
        effectiveSpaces = emptySpaces;
    }
    CFArrayRef res = s_fn_CopyWindowsWithOptionsAndTags(cid, owner, effectiveSpaces, options, setTags, clearTags);
    if (emptySpaces) {
        CFRelease(emptySpaces);
    }
    return res;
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

CGError OmniBridge_TransactionMoveWindowWithGroup(void *txn, uint32_t wid, CGPoint delta) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionMoveWindowWithGroup) {
        return s_fn_SLSTransactionMoveWindowWithGroup(txn, wid, delta);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionClearWindowLockedBounds(void *txn, uint32_t wid) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionClearWindowLockedBounds) {
        s_fn_SLSTransactionClearWindowLockedBounds(txn, wid);
        return kCGErrorSuccess;
    }
    // Graceful fallback: reset locked bounds to zero rect
    if (s_fn_SLSTransactionSetWindowLockedBounds) {
        s_fn_SLSTransactionSetWindowLockedBounds(txn, wid, CGRectZero);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_SetWindowTransform(int32_t cid, uint32_t wid, const CGAffineTransform *transform) {
    if (cid <= 0 || wid == 0 || !transform) return kCGErrorIllegalArgument;
    void *sym = resolve_with_fallbacks("SLSSetWindowTransform", "CGSSetWindowTransform");
    if (sym) {
        typedef CGError (*fn_SetTransform)(int32_t, uint32_t, const CGAffineTransform *);
        return ((fn_SetTransform)sym)(cid, wid, transform);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_CopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID) {
    if (!outUUID) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_CopyDisplayUUID) {
        CGError err = s_fn_CopyDisplayUUID(did, outUUID);
        if (err == kCGErrorSuccess && *outUUID) {
            return kCGErrorSuccess;
        }
    }
    CFUUIDRef uuid = (CFUUIDRef)CGDisplayCreateUUIDFromDisplayID(did);
    if (uuid) {
        *outUUID = uuid;
        return kCGErrorSuccess;
    }
    return kCGErrorFailure;
}

CFDictionaryRef OmniBridge_CopyDisplayInfoDictionary(CGDirectDisplayID did) {
    ensure_symbols_initialized();
    if (s_fn_SLSCopyDisplayInfoDictionary) {
        return s_fn_SLSCopyDisplayInfoDictionary(did);
    }
    return NULL;
}

CGError OmniBridge_BeginDisplayConfiguration(CGSDisplayConfigRef *outConfig) {
    if (!outConfig) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSBeginDisplayConfiguration) {
        return s_fn_SLSBeginDisplayConfiguration(outConfig);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_ConfigureDisplayOrigin(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y) {
    if (!config) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSConfigureDisplayOrigin) {
        return s_fn_SLSConfigureDisplayOrigin(config, did, x, y);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_CompleteDisplayConfiguration(CGSDisplayConfigRef config, CGConfigureOption option) {
    if (!config) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSCompleteDisplayConfiguration) {
        return s_fn_SLSCompleteDisplayConfiguration(config, option);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_CancelDisplayConfiguration(CGSDisplayConfigRef config) {
    if (!config) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSCancelDisplayConfiguration) {
        return s_fn_SLSCancelDisplayConfiguration(config);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_RestorePermanentDisplayConfiguration(void) {
    ensure_symbols_initialized();
    if (s_fn_SLRestorePermanentDisplayConfiguration) {
        return s_fn_SLRestorePermanentDisplayConfiguration();
    }
    return kCGErrorNotImplemented;
}

CGFloat OmniBridge_GetDisplayMenubarHeight(CGDirectDisplayID did) {
    ensure_symbols_initialized();
    if (s_fn_SLSGetDisplayMenubarHeight) {
        int32_t height = 0;
        CGError err = s_fn_SLSGetDisplayMenubarHeight(did, &height);
        if (err == kCGErrorSuccess && height > 0) {
            return (CGFloat)height;
        }
    }
    return 25.0;
}

CGError OmniBridge_SetDockRectWithReason(int32_t cid, CGRect rect, int32_t reason) {
    if (cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSSetDockRectWithReason) {
        return s_fn_SLSSetDockRectWithReason(cid, rect, reason);
    }
    return kCGErrorNotImplemented;
}

CFDictionaryRef SLSCopyDisplayInfoDictionary(CGDirectDisplayID did) {
    return OmniBridge_CopyDisplayInfoDictionary(did);
}

CGError SLSBeginDisplayConfiguration(CGSDisplayConfigRef *outConfig) {
    return OmniBridge_BeginDisplayConfiguration(outConfig);
}

CGError SLSConfigureDisplayOrigin(CGSDisplayConfigRef config, CGDirectDisplayID did, int32_t x, int32_t y) {
    return OmniBridge_ConfigureDisplayOrigin(config, did, x, y);
}

CGError SLSCompleteDisplayConfiguration(CGSDisplayConfigRef config, CGConfigureOption option) {
    return OmniBridge_CompleteDisplayConfiguration(config, option);
}

CGError SLSCancelDisplayConfiguration(CGSDisplayConfigRef config) {
    return OmniBridge_CancelDisplayConfiguration(config);
}

CGError SLRestorePermanentDisplayConfiguration(void) {
    return OmniBridge_RestorePermanentDisplayConfiguration();
}

CGFloat SLSGetDisplayMenubarHeight(CGDirectDisplayID did) {
    return OmniBridge_GetDisplayMenubarHeight(did);
}

CGError SLSSetDockRectWithReason(int32_t cid, CGRect rect, int32_t reason) {
    return OmniBridge_SetDockRectWithReason(cid, rect, reason);
}

CGError SLSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef *outUUID) {
    return OmniBridge_CopyDisplayUUID(did, outUUID);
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

CGError OmniBridge_SetWindowTrustedForObscuring(int32_t cid, uint32_t wid) {
    if (cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSWindowSetTrustedForObscuring) {
        return s_fn_SLSWindowSetTrustedForObscuring(cid, wid);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowTrustedForObscuring(void *txn, uint32_t wid, bool isTrusted) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowTrustedForObscuring) {
        s_fn_SLSTransactionSetWindowTrustedForObscuring(txn, wid, isTrusted ? 1 : 0);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowTouchCornerResizeRegion(void *txn, uint32_t wid, CFTypeRef region) {
    if (!txn || wid == 0 || !region) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowTouchCornerResizeRegion) {
        s_fn_SLSTransactionSetWindowTouchCornerResizeRegion(txn, wid, region);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowTransform3D(void *txn, uint32_t wid, const void *transform3D) {
    if (!txn || wid == 0 || !transform3D) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowTransform3D) {
        s_fn_SLSTransactionSetWindowTransform3D(txn, wid, transform3D);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowCornerRadius(void *txn, uint32_t wid, float radius) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowCornerRadius) {
        s_fn_SLSTransactionSetWindowCornerRadius(txn, wid, (double)radius);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowContentBlurRadius(void *txn, uint32_t wid, float radius) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowContentBlurRadius) {
        s_fn_SLSTransactionSetWindowContentBlurRadius(txn, wid, (double)radius);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_TransactionSetWindowBrightness(void *txn, uint32_t wid, float brightness) {
    if (!txn || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTransactionSetWindowBrightness) {
        s_fn_SLSTransactionSetWindowBrightness(txn, wid, brightness);
        return kCGErrorSuccess;
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_SetWindowListBrightness(int32_t cid, const uint32_t *wids, const float *brightness, uint32_t count) {
    if (!wids || !brightness || count == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (cid <= 0 && s_fn_GetConnectionID) {
        cid = s_fn_GetConnectionID();
    }
    if (s_fn_SLSSetWindowListBrightness) {
        return s_fn_SLSSetWindowListBrightness(cid, wids, brightness, count);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_SetWindowShadowAndRimParameters(int32_t cid, uint32_t wid, double standard, double density, double radius, double shadowOffsetX, double shadowOffsetY) {
    if (wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (cid <= 0 && s_fn_GetConnectionID) {
        cid = s_fn_GetConnectionID();
    }
    if (s_fn_SLSSetWindowShadowAndRimParameters) {
        return s_fn_SLSSetWindowShadowAndRimParameters(cid, wid, standard, density, radius, shadowOffsetX, shadowOffsetY);
    }
    return kCGErrorNotImplemented;
}

CFDictionaryRef OmniBridge_WindowDescriptionDictionaryCreateCleansedCopy(CFDictionaryRef desc) {
    if (!desc) return NULL;
    ensure_symbols_initialized();
    if (s_fn_SLSWindowDescriptionDictionaryCreateCleansedCopy) {
        return s_fn_SLSWindowDescriptionDictionaryCreateCleansedCopy(desc, 3 /* kSLSWindowDescriptionCleanseDefault */);
    }
    return (CFDictionaryRef)CFRetain(desc);
}

CFArrayRef OmniBridge_WindowDescriptionArrayCreateCleansedCopy(CFArrayRef descArray) {
    if (!descArray) return NULL;
    ensure_symbols_initialized();
    if (s_fn_SLSWindowDescriptionArrayCreateCleansedCopy) {
        return s_fn_SLSWindowDescriptionArrayCreateCleansedCopy(descArray, 3 /* kSLSWindowDescriptionCleanseDefault */);
    }
    return (CFArrayRef)CFRetain(descArray);
}

CFArrayRef OmniBridge_CopyCleansedOnScreenWindowDescriptions(void) {
    ensure_symbols_initialized();
    ensure_cgs_connection_initialized();

    int32_t cid = OmniBridge_GetConnectionID();
    if (cid <= 0) return NULL;

    CFArrayRef arr = NULL;
    if (s_fn_SLSWindowQueryCreate && s_fn_SLSWindowQueryRun &&
        s_fn_SLSWindowQueryResultCopyWindows && s_fn_SLSWindowIteratorGetCount &&
        s_fn_SLSWindowIteratorGetWindowID) {
        void *query = s_fn_SLSWindowQueryCreate(NULL);
        if (query) {
            void *result = s_fn_SLSWindowQueryRun(cid, query, 0);
            CFRelease(query);
            if (result) {
                void *iter = s_fn_SLSWindowQueryResultCopyWindows(result);
                if (iter) {
                    int32_t count = s_fn_SLSWindowIteratorGetCount(iter);
                    if (count > 0) {
                        const void **wids = (const void **)malloc((size_t)count * sizeof(void *));
                        if (wids) {
                            int32_t collected = 0;
                            for (int32_t i = 0; i < count; i++) {
                                uint32_t wid = s_fn_SLSWindowIteratorGetWindowID(iter, i);
                                if (wid > 0) {
                                    wids[collected++] = (const void *)(uintptr_t)wid;
                                }
                            }
                            if (collected > 0) {
                                arr = CFArrayCreate(kCFAllocatorDefault, wids, collected, NULL);
                            }
                            free(wids);
                        }
                    }
                    CFRelease(iter);
                }
                CFRelease(result);
            }
        }
    }

    if (!arr) {
        uint32_t setTags[2] = {0, 0};
        uint32_t clearTags[2] = {0, 0};
        CFArrayRef numArr = OmniBridge_CopyWindowsWithOptionsAndTags(cid, 0, NULL, 2 /* on-screen */, setTags, clearTags);
        if (numArr) {
            CFIndex numCount = CFArrayGetCount(numArr);
            if (numCount > 0) {
                const void **wids = (const void **)malloc((size_t)numCount * sizeof(void *));
                if (wids) {
                    CFIndex collected = 0;
                    for (CFIndex i = 0; i < numCount; i++) {
                        CFNumberRef num = (CFNumberRef)CFArrayGetValueAtIndex(numArr, i);
                        if (num) {
                            uint32_t wid = 0;
                            if (CFNumberGetValue(num, kCFNumberSInt32Type, &wid) && wid > 0) {
                                wids[collected++] = (const void *)(uintptr_t)wid;
                            }
                        }
                    }
                    if (collected > 0) {
                        arr = CFArrayCreate(kCFAllocatorDefault, wids, collected, NULL);
                    }
                    free(wids);
                }
            }
            CFRelease(numArr);
        }
    }

    if (!arr) return NULL;

    CFIndex n = CFArrayGetCount(arr);
    if (n <= 0) {
        CFRelease(arr);
        return NULL;
    }

    CFArrayRef rawInfoList = CGWindowListCreateDescriptionFromArray(arr);
    CFRelease(arr);
    if (!rawInfoList) return NULL;

    CFArrayRef cleansed = OmniBridge_WindowDescriptionArrayCreateCleansedCopy(rawInfoList);
    CFRelease(rawInfoList);
    return cleansed;
}

CFStringRef OmniBridge_CopyFrontWindowNameForPID(pid_t targetPID) {
    if (targetPID <= 0) return NULL;

    CFArrayRef infoList = OmniBridge_CopyCleansedOnScreenWindowDescriptions();
    if (!infoList) return NULL;

    CFStringRef resultName = NULL;
    CFIndex descCount = CFArrayGetCount(infoList);
    for (CFIndex i = 0; i < descCount; i++) {
        CFDictionaryRef dict = (CFDictionaryRef)CFArrayGetValueAtIndex(infoList, i);
        if (!dict) continue;

        CFNumberRef pidNum = (CFNumberRef)CFDictionaryGetValue(dict, kCGWindowOwnerPID);
        CFNumberRef layerNum = (CFNumberRef)CFDictionaryGetValue(dict, kCGWindowLayer);
        if (!pidNum || !layerNum) continue;

        int windowPID = 0;
        int layer = 0;
        CFNumberGetValue(pidNum, kCFNumberIntType, &windowPID);
        CFNumberGetValue(layerNum, kCFNumberIntType, &layer);

        if ((pid_t)windowPID == targetPID && layer == 0) {
            CFStringRef name = (CFStringRef)CFDictionaryGetValue(dict, kCGWindowName);
            if (name && CFStringGetLength(name) > 0) {
                resultName = (CFStringRef)CFRetain(name);
                break;
            }
        }
    }
    CFRelease(infoList);
    return resultName;
}

uint32_t OmniBridge_CopyFrontWindowIDForPID(pid_t targetPID) {
    if (targetPID <= 0) return 0;

    CFArrayRef infoList = OmniBridge_CopyCleansedOnScreenWindowDescriptions();
    if (!infoList) return 0;

    uint32_t resultWID = 0;
    CFIndex descCount = CFArrayGetCount(infoList);
    for (CFIndex i = 0; i < descCount; i++) {
        CFDictionaryRef dict = (CFDictionaryRef)CFArrayGetValueAtIndex(infoList, i);
        if (!dict) continue;

        CFNumberRef pidNum = (CFNumberRef)CFDictionaryGetValue(dict, kCGWindowOwnerPID);
        CFNumberRef layerNum = (CFNumberRef)CFDictionaryGetValue(dict, kCGWindowLayer);
        if (!pidNum || !layerNum) continue;

        int windowPID = 0;
        int layer = 0;
        CFNumberGetValue(pidNum, kCFNumberIntType, &windowPID);
        CFNumberGetValue(layerNum, kCFNumberIntType, &layer);

        if ((pid_t)windowPID == targetPID && layer == 0) {
            CFNumberRef widNum = (CFNumberRef)CFDictionaryGetValue(dict, kCGWindowNumber);
            if (widNum) {
                int wid = 0;
                if (CFNumberGetValue(widNum, kCFNumberIntType, &wid) && wid > 0) {
                    resultWID = (uint32_t)wid;
                    break;
                }
            }
        }
    }
    CFRelease(infoList);
    return resultWID;
}

bool OmniBridge_CopyLegacyCursorData(SLSLegacyCursorData *outData) {
    if (!outData) return false;
    ensure_symbols_initialized();
    if (s_fn_SLSCopyLegacyCursorData) {
        *outData = s_fn_SLSCopyLegacyCursorData();
        return true;
    }
    memset(outData, 0, sizeof(*outData));
    return false;
}

CGError OmniBridge_GetCornerTouchResizeRegionLegacy(int32_t cid, uint32_t wid, CFTypeRef *outRegion) {
    (void)cid;
    if (wid == 0 || !outRegion) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSGetCornerTouchResizeRegionLegacy) {
        CFTypeRef region = s_fn_SLSGetCornerTouchResizeRegionLegacy(wid);
        *outRegion = region;
        return region ? kCGErrorSuccess : kCGErrorFailure;
    }
    *outRegion = NULL;
    return kCGErrorNotImplemented;
}

CFTypeRef OmniBridge_CopyCornerTouchResizeRegionLegacy(uint32_t wid) {
    if (wid == 0) return NULL;
    ensure_symbols_initialized();
    return s_fn_SLSGetCornerTouchResizeRegionLegacy ? s_fn_SLSGetCornerTouchResizeRegionLegacy(wid) : NULL;
}

CGError OmniBridge_LegacyCursorDataTransformLayerToISpace(void *layer, void *matrix) {
    if (!layer || !matrix) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSLegacyCursorDataTransformLayerToISpace) {
        return s_fn_SLSLegacyCursorDataTransformLayerToISpace(layer, matrix);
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

/* ========================================================================= */
/* Runtime AX Mutation Tracking for Verification                             */
/* ========================================================================= */

uint64_t OmniBridge_GetAXMutationCount(void) {
    return atomic_load(&s_ax_mutation_count);
}

void OmniBridge_ResetAXMutationCount(void) {
    atomic_store(&s_ax_mutation_count, 0);
}

/* ========================================================================= */
/* Private SkyLight Window Movement, Shaping & Fronting SPIs                 */
/* ========================================================================= */

CGError OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point) {
    if (cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSMoveWindow) return kCGErrorNotImplemented;
    return s_fn_SLSMoveWindow(cid, wid, &point);
}

CGError OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point) {
    if (cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSMoveWindowWithGroup) {
        return s_fn_SLSMoveWindowWithGroup(cid, wid, &point);
    }
    if (s_fn_SLSMoveWindow) {
        return s_fn_SLSMoveWindow(cid, wid, &point);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float xOffset, float yOffset, CFTypeRef shapeRegion) {
    if (cid <= 0 || wid == 0 || !shapeRegion) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSSetWindowShape) return kCGErrorNotImplemented;
    return s_fn_SLSSetWindowShape(cid, wid, xOffset, yOffset, shapeRegion);
}

CGError OmniBridge_CreateRegionWithRect(CGRect rect, CFTypeRef *outRegion) {
    if (!outRegion) return kCGErrorIllegalArgument;
    if (isnan(rect.origin.x) || isnan(rect.origin.y) ||
        isnan(rect.size.width) || isnan(rect.size.height) ||
        isinf(rect.origin.x) || isinf(rect.origin.y) ||
        isinf(rect.size.width) || isinf(rect.size.height) ||
        CGRectIsInfinite(rect) ||
        CGRectIsNull(rect) || CGRectIsEmpty(rect) || rect.size.width <= 0 || rect.size.height <= 0) {
        *outRegion = NULL;
        return kCGErrorIllegalArgument;
    }
    ensure_symbols_initialized();
    if (!s_fn_CGSNewRegionWithRect) {
        *outRegion = NULL;
        return kCGErrorNotImplemented;
    }
    CFTypeRef region = NULL;
    CGError err = s_fn_CGSNewRegionWithRect(&rect, &region);
    if (err == kCGErrorSuccess && region != NULL) {
        *outRegion = region;
        return kCGErrorSuccess;
    }
    *outRegion = NULL;
    return (err != kCGErrorSuccess) ? err : kCGErrorFailure;
}

CGError OmniBridge_SetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t wid, uint32_t mode) {
    if (!psn) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLPSSetFrontProcessWithOptions) return kCGErrorNotImplemented;
    return s_fn_SLPSSetFrontProcessWithOptions(psn, wid, mode);
}

static pthread_mutex_t s_psn_mutex = PTHREAD_MUTEX_INITIALIZER;

bool OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber *outPSN) {
    if (pid <= 0 || !outPSN) return false;
    ensure_symbols_initialized();
    if (!s_fn_GetProcessForPID) return false;
    pthread_mutex_lock(&s_psn_mutex);
    OSStatus status = s_fn_GetProcessForPID(pid, outPSN);
    if (status != noErr) {
        // Retry once after brief yield in case Carbon process table experienced lock contention
        usleep(500);
        status = s_fn_GetProcessForPID(pid, outPSN);
    }
    pthread_mutex_unlock(&s_psn_mutex);
    return (status == noErr);
}

CGError OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t spaceID, ProcessSerialNumber psn) {
    if (cid <= 0 || spaceID == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSSpaceSetFrontPSN) return kCGErrorNotImplemented;
    return s_fn_SLSSpaceSetFrontPSN(cid, spaceID, psn);
}

bool OmniBridge_GetWindowTagsAndParent(int32_t cid, uint32_t wid, uint64_t *outTags, uint32_t *outParentID) {
    if (cid <= 0 || wid == 0) return false;
    ensure_cgs_connection_initialized();
    if (!s_fn_SLSWindowQueryCreate || !s_fn_SLSWindowQueryRun || 
        !s_fn_SLSWindowQueryResultCopyWindows || !s_fn_SLSWindowIteratorGetCount || 
        !s_fn_SLSWindowIteratorGetWindowID || !s_fn_SLSWindowIteratorAdvance) {
        return false;
    }

    void *query = s_fn_SLSWindowQueryCreate(NULL);
    if (!query) return false;
    void *result = s_fn_SLSWindowQueryRun(cid, query, 0);
    CFRelease(query);
    if (!result) return false;

    void *iter = s_fn_SLSWindowQueryResultCopyWindows(result);
    if (!iter) {
        CFRelease(result);
        return false;
    }

    int32_t count = s_fn_SLSWindowIteratorGetCount(iter);
    bool found = false;
    for (int32_t i = 0; i < count; i++) {
        if (s_fn_SLSWindowIteratorGetWindowID(iter, i) == wid) {
            if (outTags && s_fn_SLSWindowIteratorGetTags) {
                *outTags = s_fn_SLSWindowIteratorGetTags(iter, i);
            }
            if (outParentID && s_fn_SLSWindowIteratorGetParentID) {
                *outParentID = s_fn_SLSWindowIteratorGetParentID(iter, i);
            }
            found = true;
            break;
        }
    }
    CFRelease(iter);
    CFRelease(result);
    return found;
}

CGError OmniBridge_PostEventRecordTo(ProcessSerialNumber *psn, const uint8_t *bytes) {
    if (!psn || !bytes) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLPSPostEventRecordTo) return kCGErrorNotImplemented;
    return s_fn_SLPSPostEventRecordTo(psn, bytes);
}

CGError OmniBridge_FocusTargetWindowInProcess(ProcessSerialNumber *psn, uint32_t targetWID, uint32_t prevWID) {
    if (!psn || targetWID == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLPSPostEventRecordTo) return kCGErrorNotImplemented;

    // Step 1: Deactivate previous key window if in same process
    if (prevWID > 0 && prevWID != targetWID) {
        uint8_t deactBytes[256] = {0};
        deactBytes[0x04] = 0xF8;
        deactBytes[0x08] = 0x0D; // Focus handoff event
        deactBytes[0x8A] = 0x02; // Deactivated
        memcpy(deactBytes + 0x3C, &prevWID, sizeof(uint32_t));
        s_fn_SLPSPostEventRecordTo(psn, deactBytes);
    }

    // Step 2: Activate target window
    uint8_t actBytes[256] = {0};
    actBytes[0x04] = 0xF8;
    actBytes[0x08] = 0x0D; // Focus handoff event
    actBytes[0x8A] = 0x01; // Activated
    memcpy(actBytes + 0x3C, &targetWID, sizeof(uint32_t));
    s_fn_SLPSPostEventRecordTo(psn, actBytes);

    // Step 3: Front process with user-generated flag
    if (s_fn_SLPSSetFrontProcessWithOptions) {
        s_fn_SLPSSetFrontProcessWithOptions(psn, targetWID, 0x0001 /* kCPSUserGenerated */);
    }

    // Step 4: Make key window via synthetic mouse down / up
    uint8_t keyBytes[256] = {0};
    keyBytes[0x04] = 0xF8;
    keyBytes[0x3A] = 0x10; // Key window flag
    memcpy(keyBytes + 0x3C, &targetWID, sizeof(uint32_t));
    double farX = 300000.0;
    double farY = 300000.0;
    memcpy(keyBytes + 0x20, &farX, sizeof(double));
    memcpy(keyBytes + 0x28, &farY, sizeof(double));

    keyBytes[0x08] = 0x01; // MouseDown
    s_fn_SLPSPostEventRecordTo(psn, keyBytes);

    keyBytes[0x08] = 0x02; // MouseUp
    s_fn_SLPSPostEventRecordTo(psn, keyBytes);

    return kCGErrorSuccess;
}

CGError OmniBridge_GetSymbolicHotKeyValue(uint32_t hotkey, uint32_t *outKey, uint32_t *outMods) {
    if (!outKey || !outMods) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSGetSymbolicHotKeyValue) return kCGErrorNotImplemented;

    uint16_t key = 0;
    uint16_t unk = 0;
    uint32_t mods = 0;
    CGError err = s_fn_SLSGetSymbolicHotKeyValue(hotkey, &key, &unk, &mods);
    if (err == kCGErrorSuccess) {
        *outKey = (unk != 0 && unk != 0xFFFF) ? (uint32_t)unk : (uint32_t)key;
        *outMods = mods;
    }
    return err;
}

bool OmniBridge_IsSymbolicHotKeyEnabled(uint32_t hotkey) {
    ensure_symbols_initialized();
    if (!s_fn_SLSIsSymbolicHotKeyEnabled) return false;
    return s_fn_SLSIsSymbolicHotKeyEnabled(hotkey);
}

CGError OmniBridge_SetSymbolicHotKeyEnabled(uint32_t hotkey, bool enabled) {
    ensure_symbols_initialized();
    if (!s_fn_SLSSetSymbolicHotKeyEnabled) return kCGErrorNotImplemented;
    return s_fn_SLSSetSymbolicHotKeyEnabled(hotkey, enabled);
}

CGError OmniBridge_GetSymbolicHotKeyValuesAndStates(
    const uint32_t *hotkeyIDs,
    uint32_t count,
    uint16_t *outKeys,
    uint32_t *outMods,
    bool *outEnabled
) {
    if (!hotkeyIDs || count == 0 || count > 256) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSGetSymbolicHotKeyValuesAndStates) return kCGErrorNotImplemented;

    uint16_t rawKeys[256] = {0};
    uint16_t keyCodes[256] = {0};
    uint32_t localMods[256] = {0};
    unsigned char localEnabled[256] = {0};

    CGError err = s_fn_SLSGetSymbolicHotKeyValuesAndStates(
        hotkeyIDs,
        count,
        rawKeys,
        keyCodes,
        localMods,
        localEnabled
    );

    if (err == kCGErrorSuccess) {
        if (outKeys) {
            for (uint32_t i = 0; i < count; i++) {
                outKeys[i] = (keyCodes[i] != 0 && keyCodes[i] != 0xFFFF) ? keyCodes[i] : rawKeys[i];
            }
        }
        if (outMods) {
            for (uint32_t i = 0; i < count; i++) {
                outMods[i] = localMods[i];
            }
        }
        if (outEnabled) {
            for (uint32_t i = 0; i < count; i++) {
                outEnabled[i] = (localEnabled[i] != 0);
            }
        }
    }
    return err;
}

int32_t OmniBridge_GetSpaceType(int32_t cid, uint64_t spaceID) {
    if (cid <= 0 || spaceID == 0) return 3 /* kSLSSpaceTypeInvalid */;
    ensure_symbols_initialized();
    if (!s_fn_SLSSpaceGetType) return 0;
    return s_fn_SLSSpaceGetType(cid, spaceID);
}

CGError OmniBridge_CaptureWindowsContentsToRectWithOptions(
    int32_t cid,
    const uint32_t *wids,
    bool includeClip,
    CGRect rect,
    uint32_t flags,
    CGImageRef *outImage
) {
    if (!wids || !outImage) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (cid <= 0 && s_fn_GetConnectionID) {
        cid = s_fn_GetConnectionID();
    }
    if (s_fn_SLSCaptureWindowsContentsToRectWithOptions) {
        return s_fn_SLSCaptureWindowsContentsToRectWithOptions(cid, wids, includeClip, rect, flags, outImage);
    }
    *outImage = NULL;
    return kCGErrorNotImplemented;
}

CFArrayRef OmniBridge_HWCaptureWindowListInRect(
    int32_t cid,
    const uint32_t *wids,
    uint32_t count,
    uint32_t options,
    CGRect rect
) {
    if (!wids || count == 0) return NULL;
    ensure_symbols_initialized();
    if (cid <= 0 && s_fn_GetConnectionID) {
        cid = s_fn_GetConnectionID();
    }
    if (s_fn_SLSHWCaptureWindowListInRect) {
        return s_fn_SLSHWCaptureWindowListInRect(cid, wids, count, options, rect);
    }
    return NULL;
}

CGImageRef OmniBridge_CaptureWindowContents(int32_t cid, uint32_t wid, CGRect rect, uint32_t options) {
    if (wid == 0) return NULL;
    ensure_symbols_initialized();
    if (cid <= 0 && s_fn_GetConnectionID) {
        cid = s_fn_GetConnectionID();
    }

    // Tier 1: SLSCaptureWindowsContentsToRectWithOptions
    if (s_fn_SLSCaptureWindowsContentsToRectWithOptions) {
        CGImageRef image = NULL;
        uint32_t flags = (options != 0) ? options : (1 << 8);
        CGError err = s_fn_SLSCaptureWindowsContentsToRectWithOptions(cid, &wid, true, rect, flags, &image);
        if (err == kCGErrorSuccess && image != NULL) {
            return image;
        }
    }

    // Tier 2: SLSHWCaptureWindowListInRect
    if (s_fn_SLSHWCaptureWindowListInRect) {
        CFArrayRef arr = s_fn_SLSHWCaptureWindowListInRect(cid, &wid, 1, options, rect);
        if (arr) {
            CGImageRef image = NULL;
            if (CFArrayGetCount(arr) > 0) {
                image = (CGImageRef)CFArrayGetValueAtIndex(arr, 0);
                if (image) CFRetain(image);
            }
            CFRelease(arr);
            if (image) return image;
        }
    }

    return NULL;
}

int OmniBridge_SACLockScreenImmediate(void) {
    ensure_symbols_initialized();
    if (s_fn_SACLockScreenImmediate) {
        s_fn_SACLockScreenImmediate();
        return 0;
    }
    return -1;
}

double OmniBridge_SecondsSinceLastInputEvent(int32_t cid) {
    ensure_symbols_initialized();
    if (s_fn_SLSSecondsSinceLastInputEvent) {
        uint32_t eventType = (cid > 0) ? (uint32_t)cid : 0xFFFFFFFF;
        return s_fn_SLSSecondsSinceLastInputEvent(eventType);
    }
    return 0.0;
}

uint32_t OmniBridge_CreateKeepAwakeAssertion(CFStringRef reason, uint32_t *outAssertionID) {
    if (!outAssertionID) return kIOReturnBadArgument;
    CFStringRef assertionType = kIOPMAssertionTypePreventUserIdleDisplaySleep;
    CFStringRef name = reason ? reason : CFSTR("OmniBlack Display Keep-Awake");
    IOPMAssertionID assertionID = kIOPMNullAssertionID;
    IOReturn kr = IOPMAssertionCreateWithName(
        assertionType,
        kIOPMAssertionLevelOn,
        name,
        &assertionID
    );
    if (kr == kIOReturnSuccess) {
        *outAssertionID = (uint32_t)assertionID;
    } else {
        *outAssertionID = 0;
    }
    return (uint32_t)kr;
}

uint32_t OmniBridge_ReleaseKeepAwakeAssertion(uint32_t assertionID) {
    if (assertionID == 0) return kIOReturnBadArgument;
    return (uint32_t)IOPMAssertionRelease((IOPMAssertionID)assertionID);
}

CGError OmniBridge_SetDisplayPowerMode(CGDirectDisplayID displayID, int powerMode) {
    ensure_symbols_initialized();
    if (s_fn_DisplayServicesSetPowerMode) {
        return s_fn_DisplayServicesSetPowerMode(displayID, powerMode);
    }
    return kCGErrorNotImplemented;
}

int OmniBridge_GetDisplayPowerMode(CGDirectDisplayID displayID) {
    ensure_symbols_initialized();
    if (s_fn_DisplayServicesGetPowerMode) {
        return s_fn_DisplayServicesGetPowerMode(displayID);
    }
    return -1;
}

CGError OmniBridge_RequestDisplaysIdle(void) {
    ensure_symbols_initialized();
    if (s_fn_SLSDisplayManagerRequestDisplaysIdle) {
        return s_fn_SLSDisplayManagerRequestDisplaysIdle();
    }
    return kCGErrorNotImplemented;
}

int32_t OmniBridge_SleepSystem(void) {
    io_connect_t fb = IOPMFindPowerManagement(MACH_PORT_NULL);
    if (fb == MACH_PORT_NULL) {
        return (int32_t)kIOReturnNotPrivileged;
    }
    IOReturn kr = IOPMSleepSystem(fb);
    IOServiceClose(fb);
    return (int32_t)kr;
}

CGError OmniBridge_GetConnectionPID(int32_t cid, pid_t *outPID) {
    if (!outPID || cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    return s_fn_CGSConnectionGetPID ? s_fn_CGSConnectionGetPID(cid, outPID) : kCGErrorNotImplemented;
}

/* ========================================================================= */
/* Mach IPC Dummy Responder Server Engine                                     */
/* ========================================================================= */

/* ========================================================================= */
/* Mach IPC Responder Server Engine & MIG Callbacks / Telemetry               */
/* ========================================================================= */

static mach_port_t s_dock_server_port = MACH_PORT_NULL;
static pthread_t   s_dock_server_thread = NULL;
static volatile bool s_dock_server_running = false;
static pthread_mutex_t s_dock_server_mutex = PTHREAD_MUTEX_INITIALIZER;

static os_log_t s_omni_mig_log = NULL;
static pthread_once_t s_mig_log_once = PTHREAD_ONCE_INIT;
static _Atomic uint64_t s_mig_request_counts[DOCK_MIG_ROUTINE_COUNT];

static OmniMIGCallbacks s_mig_callbacks = { 0 };
static void *s_mig_user_data = NULL;
static pthread_mutex_t s_mig_callbacks_mutex = PTHREAD_MUTEX_INITIALIZER;

static void omni_mig_log_init(void) {
    s_omni_mig_log = os_log_create("com.omniblack.dock", "mach_ipc");
}

static inline os_log_t get_omni_mig_log(void) {
    pthread_once(&s_mig_log_once, omni_mig_log_init);
    return s_omni_mig_log;
}

void OmniBridge_SetMIGCallbacks(const OmniMIGCallbacks *callbacks, void *userData) {
    pthread_mutex_lock(&s_mig_callbacks_mutex);
    if (callbacks) {
        s_mig_callbacks = *callbacks;
        s_mig_user_data = userData;
    } else {
        memset(&s_mig_callbacks, 0, sizeof(s_mig_callbacks));
        s_mig_user_data = NULL;
    }
    pthread_mutex_unlock(&s_mig_callbacks_mutex);
}

void OmniBridge_ClearMIGCallbacks(void) {
    pthread_mutex_lock(&s_mig_callbacks_mutex);
    memset(&s_mig_callbacks, 0, sizeof(s_mig_callbacks));
    s_mig_user_data = NULL;
    pthread_mutex_unlock(&s_mig_callbacks_mutex);
}

uint64_t OmniBridge_GetMIGRequestCount(mach_msg_id_t msg_id) {
    if (msg_id >= DOCK_MIG_BASE_MSG_ID && msg_id <= DOCK_MIG_MAX_MSG_ID) {
        return atomic_load_explicit(&s_mig_request_counts[msg_id - DOCK_MIG_BASE_MSG_ID], memory_order_relaxed);
    }
    return 0;
}

void OmniBridge_ResetMIGCounters(void) {
    for (int i = 0; i < DOCK_MIG_ROUTINE_COUNT; i++) {
        atomic_store_explicit(&s_mig_request_counts[i], 0, memory_order_relaxed);
    }
}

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

    /* Helper macro for standard simple success reply */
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

    if (msg_id == DOCK_MSG_GET_RECT_AND_ORIENTATION) {
        /* 96519: Routine GetRectAndOrientation */
        if (os_log_type_enabled(log, OS_LOG_TYPE_DEBUG)) {
            os_log_debug(log, "MIG GetRectAndOrientation (96519)");
        }
        OmniMIGGetRectReply *rectReply = (OmniMIGGetRectReply *)reply;
        rectReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0);
        rectReply->head.msgh_size = sizeof(OmniMIGGetRectReply);
        rectReply->head.msgh_remote_port = request->msgh_remote_port;
        rectReply->head.msgh_local_port = MACH_PORT_NULL;
        rectReply->head.msgh_id = msg_id + 100;
        rectReply->ndr = NDR_record;
        rectReply->rect = CGRectZero;
        rectReply->orientation = 1; /* bottom */
        rectReply->pinning = 2;     /* middle */
        rectReply->retCode = KERN_SUCCESS;
        return TRUE;
    }

    if (msg_id == DOCK_MSG_BOUNCE_APP_TILE) {
        /* 96501: Routine BounceAppTile */
        char bundleID[1024] = {0};
        int32_t bounce_type = 1;
        if (request->msgh_size == sizeof(OmniMIGBounceAppTilePSNRequest)) {
            /* Legacy PSN request: exact 44-byte payload */
            OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
            bounce_type = psnReq->bounce_type;
            /* bundleID remains empty string "" */
        } else if (request->msgh_size > sizeof(OmniMIGBounceAppTilePSNRequest)) {
            /* String variant request: msgh_size > 44 bytes */
            OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
            uint32_t max_avail = (uint32_t)(request->msgh_size - 0x28);
            uint32_t len = bReq->bundleIdLen;
            if (len > max_avail) len = max_avail;
            if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
            if (len > 0) {
                memcpy(bundleID, bReq->bundleId, len);
            }
            bundleID[len] = '\0';
            if (bReq->bundleIdLen <= max_avail) {
                uint32_t aligned_len = (bReq->bundleIdLen + 3) & ~3;
                if (aligned_len <= max_avail && (max_avail - aligned_len >= sizeof(int32_t))) {
                    bounce_type = *(int32_t *)((uintptr_t)request + 0x28 + aligned_len);
                }
            }
        }
        os_log(log, "MIG BounceAppTile (96501): bundleID=%{public}s op=%d", bundleID, bounce_type);
        if (callbacks.bounce) {
            callbacks.bounce(bundleID, bounce_type, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE) {
        /* 96507: Routine MinimizeWindowWithTitle */
        uint32_t wid = 0;
        char title[1024] = {0};
        int32_t txId = 0;
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeWindowRequest)) {
            OmniMIGMinimizeWindowRequest *minReq = (OmniMIGMinimizeWindowRequest *)request;
            wid = minReq->wid;
            txId = (int32_t)minReq->transaction_id;
            if (minReq->title_desc.address && minReq->title_desc.size > 0 && minReq->titleCnt > 0) {
                uint32_t max_title = (uint32_t)minReq->title_desc.size;
                uint32_t tlen = minReq->titleCnt < max_title ? (uint32_t)minReq->titleCnt : max_title;
                if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
                memcpy(title, minReq->title_desc.address, tlen);
                title[tlen] = '\0';
            }
        }
        os_log(log, "MIG MinimizeWindowWithTitle (96507): wid=0x%x title=%{public}s txId=%d", wid, title, txId);
        if (callbacks.minimize && wid != 0) {
            callbacks.minimize(wid, title, txId, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_MINIMIZE_MANY_WINDOWS_WITH_TITLE) {
        /* 96508: Routine MinimizeManyWindowsWithTitle */
        int32_t txId = 0;
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeManyWindowsRequest)) {
            OmniMIGMinimizeManyWindowsRequest *manyReq = (OmniMIGMinimizeManyWindowsRequest *)request;
            txId = (int32_t)manyReq->transaction_id;
            uint32_t max_wids = (uint32_t)(manyReq->wids_desc.size / sizeof(uint32_t));
            uint32_t count = manyReq->widsCnt < max_wids ? (uint32_t)manyReq->widsCnt : max_wids;
            const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
            os_log(log, "MIG MinimizeManyWindowsWithTitle (96508): count=%u txId=%d", count, txId);
            if (wids && callbacks.minimize) {
                for (uint32_t i = 0; i < count; i++) {
                    callbacks.minimize(wids[i], "", txId, userData);
                }
            }
        } else {
            os_log(log, "MIG MinimizeManyWindowsWithTitle (96508)");
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_RESTORE_WINDOW_WITH_ORDER) {
        /* 96509: Routine RestoreWindowWithOrder */
        uint32_t wid = 0;
        uint32_t orderWid = 0;
        int32_t op = 0;
        int32_t txId = 0;
        if (request->msgh_size >= sizeof(OmniMIGRestoreWindowRequest)) {
            OmniMIGRestoreWindowRequest *resReq = (OmniMIGRestoreWindowRequest *)request;
            wid = resReq->wid;
            orderWid = resReq->order_window;
            op = resReq->operation;
            txId = (int32_t)resReq->transaction_id;
        }
        os_log(log, "MIG RestoreWindowWithOrder (96509): wid=0x%x orderWid=0x%x op=%d txId=%d", wid, orderWid, op, txId);
        if (callbacks.restore && wid != 0) {
            callbacks.restore(wid, orderWid, op, txId, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_GET_DESKTOP_FOR_DISPLAY_AND_SPACE) {
        /* 96547: Routine GetDesktopForDisplayAndSpace */
        uint32_t display_id = 0;
        char spaceUUID[256] = {0};
        if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + sizeof(uint32_t))) {
            OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
            display_id = getReq->display_id;
            if (request->msgh_size >= 0x2C) {
                uint32_t ulen = getReq->spaceUUIDLen;
                if (ulen > 0 && (request->msgh_size - 0x2C) >= ulen) {
                    if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
                    memcpy(spaceUUID, getReq->spaceUUID, ulen);
                    spaceUUID[ulen] = '\0';
                }
            }
        }
        os_log(log, "MIG GetDesktopForDisplayAndSpace (96547): display=0x%x uuid=%{public}s", display_id, spaceUUID);

        const char *path = callbacks.getDesktop ? callbacks.getDesktop(display_id, spaceUUID, userData) : NULL;
        if (path) {
            size_t path_len = strlen(path);
            if (path_len > 0) {
                vm_size_t ool_size = (vm_size_t)(path_len + 1);
                vm_address_t ool_addr = 0;
                kern_return_t vkr = vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE);
                if (vkr == KERN_SUCCESS && ool_addr != 0) {
                    memcpy((void *)ool_addr, path, ool_size);
                    free((void *)path);
                    path = NULL;

                    OmniMIGGetDesktopReply *dReply = (OmniMIGGetDesktopReply *)reply;
                    dReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0) | MACH_MSGH_BITS_COMPLEX;
                    dReply->head.msgh_size = sizeof(OmniMIGGetDesktopReply);
                    dReply->head.msgh_remote_port = request->msgh_remote_port;
                    dReply->head.msgh_local_port = MACH_PORT_NULL;
                    dReply->head.msgh_id = msg_id + 100;
                    dReply->body.msgh_descriptor_count = 1;
                    dReply->path_desc.address = (void *)ool_addr;
                    dReply->path_desc.size = (mach_msg_size_t)ool_size;
                    dReply->path_desc.deallocate = TRUE;
                    dReply->path_desc.copy = MACH_MSG_VIRTUAL_COPY;
                    dReply->path_desc.pad1 = 0;
                    dReply->path_desc.type = MACH_MSG_OOL_DESCRIPTOR;
                    dReply->ndr = NDR_record;
                    dReply->pathCnt = (mach_msg_type_number_t)ool_size;
                    return TRUE;
                }
            }
            free((void *)path);
            path = NULL;
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_SET_DESKTOP_FOR_DISPLAY_AND_SPACE) {
        /* 96548: Routine SetDesktopForDisplayAndSpace */
        uint32_t display_id = 0;
        char spaceUUID[128] = {0};
        char path[1024] = {0};
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= (0x3C)) {
            OmniMIGSetDesktopRequest *setReq = (OmniMIGSetDesktopRequest *)request;
            display_id = setReq->display_id;
            uint32_t ulen = setReq->spaceUUIDLen;
            if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
            if (ulen > 0) {
                memcpy(spaceUUID, setReq->spaceUUID, ulen);
                spaceUUID[ulen] = '\0';
            }
            if (setReq->path_desc.address && setReq->path_desc.size > 0) {
                uint32_t plen = setReq->path_desc.size;
                if (plen >= sizeof(path)) plen = sizeof(path) - 1;
                memcpy(path, setReq->path_desc.address, plen);
                path[plen] = '\0';
            }
        }
        os_log(log, "MIG SetDesktopForDisplayAndSpace (96548): display=0x%x uuid=%{public}s path=%{public}s", display_id, spaceUUID, path);
        if (callbacks.setDesktop) {
            callbacks.setDesktop(display_id, spaceUUID, path, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    #undef SET_SIMPLE_REPLY

    /* Generic successful stub for other routines */
    if (os_log_type_enabled(log, OS_LOG_TYPE_DEBUG)) {
        os_log_debug(log, "MIG generic routine: msg_id=%d", msg_id);
    }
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
    mach_msg_size_t max_rep_size = 1024;

    uint8_t req_buf[DOCK_MIG_MAX_MESSAGE_SIZE];
    uint8_t rep_buf[1024];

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
            OmniBridge_DeallocateReceivePort(port);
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
        OmniBridge_RecoverMachPort(NULL, s_dock_server_port);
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

kern_return_t OmniBridge_SendDockRPCWithPayload(
    mach_port_t serverPort,
    mach_port_t replyPort,
    mach_msg_header_t *inRequest,
    mach_msg_size_t requestSize,
    mach_msg_header_t *outReply,
    mach_msg_size_t replyBufferSize,
    uint32_t timeoutMs
) {
    if (serverPort == MACH_PORT_NULL || !inRequest || !outReply || replyBufferSize < sizeof(mach_msg_header_t)) {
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

    mach_msg_size_t bufSize = (requestSize > replyBufferSize ? requestSize : replyBufferSize) + 256;
    if (bufSize < 1024) bufSize = 1024;
    uint8_t *rpcBuffer = (uint8_t *)malloc(bufSize);
    if (!rpcBuffer) {
        if (ownReplyPort) OmniBridge_DeallocateReceivePort(rcvPort);
        return KERN_RESOURCE_SHORTAGE;
    }
    memset(rpcBuffer, 0, bufSize);
    memcpy(rpcBuffer, inRequest, requestSize);

    mach_msg_header_t *msg = (mach_msg_header_t *)rpcBuffer;
    msg->msgh_remote_port = serverPort;
    msg->msgh_local_port = rcvPort;
    msg->msgh_size = requestSize;
    if (msg->msgh_bits == 0) {
        msg->msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    } else {
        msg->msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(msg->msgh_bits), MACH_MSG_TYPE_MAKE_SEND_ONCE) | (msg->msgh_bits & MACH_MSGH_BITS_COMPLEX);
    }

    mach_msg_return_t mr = mach_msg(
        msg,
        MACH_SEND_MSG | MACH_RCV_MSG | MACH_SEND_TIMEOUT | MACH_RCV_TIMEOUT,
        requestSize,
        bufSize,
        rcvPort,
        timeoutMs,
        MACH_PORT_NULL
    );

    if (mr == MACH_MSG_SUCCESS) {
        mach_msg_size_t copyLen = (msg->msgh_size <= replyBufferSize) ? msg->msgh_size : replyBufferSize;
        memcpy(outReply, msg, copyLen);
    }

    free(rpcBuffer);

    if (ownReplyPort) {
        OmniBridge_DeallocateReceivePort(rcvPort);
    }

    return (kern_return_t)mr;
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

    uint8_t buffer[512];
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
    mach_port_t bp = MACH_PORT_NULL;
    kern_return_t bkr = task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp);
    if (bkr != KERN_SUCCESS || bp == MACH_PORT_NULL) {
        bp = bootstrap_port;
    }
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_look_up(bp, serviceName, &port);
    if (bp != MACH_PORT_NULL && bp != bootstrap_port) {
        mach_port_deallocate(mach_task_self(), bp);
    }
    if (kr != KERN_SUCCESS) {
        if (outPort) *outPort = MACH_PORT_NULL;
        return kr;
    }

    mach_port_type_t ptype = 0;
    kr = mach_port_type(mach_task_self(), port, &ptype);
    if (kr != KERN_SUCCESS) {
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

    mach_port_t current_bp = MACH_PORT_NULL;
    task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &current_bp);
    if (target == mach_task_self() || target == bootstrap_port || (current_bp != MACH_PORT_NULL && target == current_bp)) {
        if (current_bp != MACH_PORT_NULL && current_bp != bootstrap_port) {
            mach_port_deallocate(mach_task_self(), current_bp);
        }
        return KERN_SUCCESS;
    }

    // If no explicit port was passed, probe bootstrap for any lingering registration
    if (target == MACH_PORT_NULL && serviceName != NULL) {
        mach_port_t lookedUp = MACH_PORT_NULL;
        mach_port_t bp = (current_bp != MACH_PORT_NULL) ? current_bp : bootstrap_port;
        kern_return_t kr = bootstrap_look_up(bp, (char *)serviceName, &lookedUp);
        if (kr == KERN_SUCCESS && lookedUp != MACH_PORT_NULL) {
            target = lookedUp;
        } else {
            if (current_bp != MACH_PORT_NULL && current_bp != bootstrap_port) {
                mach_port_deallocate(mach_task_self(), current_bp);
            }
            return KERN_SUCCESS; // Clean: service is not registered in bootstrap
        }
    }

    if (current_bp != MACH_PORT_NULL && current_bp != bootstrap_port) {
        mach_port_deallocate(mach_task_self(), current_bp);
    }

    if (target == MACH_PORT_NULL || target == MACH_PORT_DEAD || target == mach_task_self() || target == bootstrap_port) {
        return KERN_SUCCESS;
    }

    mach_port_type_t ptype = 0;
    kern_return_t kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) {
        return (kr == KERN_INVALID_NAME) ? KERN_SUCCESS : kr;
    }

    // 1. Deallocate receive right if present
    if (ptype & MACH_PORT_TYPE_RECEIVE) {
        mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
    }

    // Re-validate port type before inspecting send right
    ptype = 0;
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) {
        return (kr == KERN_INVALID_NAME) ? KERN_SUCCESS : kr;
    }

    // 2. Deallocate send right if present (release one reference without wiping process-wide rights)
    if (ptype & MACH_PORT_TYPE_SEND) {
        mach_port_deallocate(mach_task_self(), target);
    }

    // Re-validate port type before inspecting send-once right
    ptype = 0;
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) {
        return (kr == KERN_INVALID_NAME) ? KERN_SUCCESS : kr;
    }

    // 3. Deallocate send-once right if present
    if (ptype & MACH_PORT_TYPE_SEND_ONCE) {
        mach_port_deallocate(mach_task_self(), target);
    }

    // Re-validate port type before inspecting dead-name right
    ptype = 0;
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) {
        return (kr == KERN_INVALID_NAME) ? KERN_SUCCESS : kr;
    }

    // 4. Deallocate dead-name right if present (exhaust all urefs to eliminate kernel leaks)
    if (ptype & MACH_PORT_TYPE_DEAD_NAME) {
        mach_port_urefs_t drefs = 0;
        if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, &drefs) == KERN_SUCCESS && drefs > 0) {
            mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, -((mach_port_delta_t)drefs));
        }
    }

    return KERN_SUCCESS;
}

mach_port_t OmniBridge_AllocateReceivePort(void) {
    mach_port_t port = MACH_PORT_NULL;
    return (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port) == KERN_SUCCESS) ? port : MACH_PORT_NULL;
}

kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
    if (port == MACH_PORT_NULL || port == MACH_PORT_DEAD) return KERN_SUCCESS;

    mach_port_type_t ptype = 0;
    kern_return_t kr = mach_port_type(mach_task_self(), port, &ptype);
    if (kr != KERN_SUCCESS || !(ptype & MACH_PORT_TYPE_RECEIVE)) {
        return KERN_SUCCESS;
    }

    kr = mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
    if (kr == KERN_INVALID_NAME || kr == KERN_INVALID_RIGHT) {
        return KERN_SUCCESS;
    }
    return kr;
}

kern_return_t OmniBridge_RequestDeadNameNotification(mach_port_t targetPort, mach_port_t notifyPort, mach_port_t *outPrevious) {
    if (targetPort == MACH_PORT_NULL || notifyPort == MACH_PORT_NULL) return KERN_INVALID_ARGUMENT;
    mach_port_t prev = MACH_PORT_NULL;
    kern_return_t kr = mach_port_request_notification(
        mach_task_self(),
        targetPort,
        MACH_NOTIFY_DEAD_NAME,
        0,
        notifyPort,
        MACH_MSG_TYPE_MAKE_SEND_ONCE,
        &prev
    );
    if (outPrevious) {
        *outPrevious = prev;
    } else if (prev != MACH_PORT_NULL) {
        mach_port_deallocate(mach_task_self(), prev);
    }
    return kr;
}

#pragma pack(push, 4)
typedef struct {
    mach_msg_header_t header;       // 24 bytes
    NDR_record_t NDR;               // 8 bytes (fixes 4-byte offset bug)
    mach_port_name_t not_port;      // 4 bytes (dead port name at offset 32)
    mach_msg_max_trailer_t trailer; // 68 bytes (prevents MACH_RCV_TOO_LARGE)
} DeadNameNotificationMsg;
#pragma pack(pop)

kern_return_t OmniBridge_ReceiveDeadNameNotification(mach_port_t notifyPort, uint32_t timeoutMs, mach_port_t *outDeadPort) {
    if (notifyPort == MACH_PORT_NULL) return KERN_INVALID_ARGUMENT;
    if (outDeadPort) *outDeadPort = MACH_PORT_NULL;
    DeadNameNotificationMsg msg;
    memset(&msg, 0, sizeof(msg));
    mach_msg_return_t mr = mach_msg(
        &msg.header,
        MACH_RCV_MSG | MACH_RCV_TIMEOUT,
        0,
        sizeof(msg),
        notifyPort,
        timeoutMs,
        MACH_PORT_NULL
    );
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
        CFArrayRef rawInfoList = CGWindowListCreateDescriptionFromArray(windowIDs);
        CFRelease(windowIDs);
        if (rawInfoList) {
            CFArrayRef infoList = OmniBridge_WindowDescriptionArrayCreateCleansedCopy(rawInfoList);
            CFRelease(rawInfoList);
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
    }
    return false;
}

bool OmniBridge_IsProcessTrusted(void) {
    return AXIsProcessTrusted();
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

/* ========================================================================= */
/* Mach Timebase Info & Host Time Conversion                                 */
/* ========================================================================= */

static mach_timebase_info_data_t s_host_timebase_info = {0, 0};
static double s_host_timebase_scale = 0.0;
static pthread_once_t s_host_timebase_once = PTHREAD_ONCE_INIT;

static void s_init_host_timebase(void) {
    if (mach_timebase_info(&s_host_timebase_info) == KERN_SUCCESS && s_host_timebase_info.denom != 0) {
        // scale = (numer / denom) / 1e9 = numer / (denom * 1,000,000,000.0)
        s_host_timebase_scale = ((double)s_host_timebase_info.numer) /
                                (((double)s_host_timebase_info.denom) * 1000000000.0);
    } else {
        // Fallback to 1 tick = 1 ns
        s_host_timebase_scale = 1.0 / 1000000000.0;
    }
}

double OmniBridge_HostTimeToSeconds(uint64_t hostTime) {
    pthread_once(&s_host_timebase_once, s_init_host_timebase);
    return (double)hostTime * s_host_timebase_scale;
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
        nowSeconds = OmniBridge_HostTimeToSeconds(inNow->hostTime);
    } else {
        nowSeconds = CACurrentMediaTime();
    }

    if (inOutputTime && (inOutputTime->flags & kCVTimeStampHostTimeValid)) {
        targetSeconds = OmniBridge_HostTimeToSeconds(inOutputTime->hostTime);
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

/* ========================================================================= */
/* Live Multi-Touch Trackpad Hardware Ingestion Bridge Implementation       */
/* ========================================================================= */

typedef void* MTDeviceRef;

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

#pragma pack(push, 4)
typedef struct {
    int32_t frame;               /* Offset 0: Frame sequence number */
    double timestamp;            /* Offset 4: Timestamp (packed 4-byte alignment!) */
    int32_t pathIndex;           /* Offset 12: Internal driver path index */
    int32_t state;               /* Offset 16: Touch state (MTTouchState) */
    int32_t fingerID;            /* Offset 20: Persistent finger ID */
    int32_t handID;              /* Offset 24: Typically 1 */
    MTVector normalizedVector;   /* Offset 28: pos (x,y) [0,1], vel (x,y) 1/s */
    float zTotal;                /* Offset 44: Contact pressure / total area */
    int32_t field9;              /* Offset 48: Reserved */
    float angle;                 /* Offset 52: Ellipse angle */
    float majorAxis;             /* Offset 56: Major axis */
    float minorAxis;             /* Offset 60: Minor axis */
    MTVector absoluteVector;     /* Offset 64: Physical coordinates (mm, mm/s) */
    int32_t field14;             /* Offset 80: Reserved */
    int32_t field15;             /* Offset 84: Reserved */
    float zDensity;              /* Offset 88: Peak pressure density */
} MTTouch;                       /* Total Size: 92 bytes */
#pragma pack(pop)

typedef int (*MTContactCallbackFunctionWithRefcon)(
    MTDeviceRef device,
    MTTouch *touches,
    int numTouches,
    double timestamp,
    int frame,
    void *refcon
);

typedef MTDeviceRef (*fn_MTDeviceCreateDefault)(void);
typedef void (*fn_MTRegisterContactFrameCallbackWithRefcon)(
    MTDeviceRef device,
    MTContactCallbackFunctionWithRefcon callback,
    void *refcon
);
typedef void (*fn_MTUnregisterContactFrameCallback)(MTDeviceRef device, void *callback);
typedef void (*fn_MTDeviceStart)(MTDeviceRef device, int mode);
typedef void (*fn_MTDeviceStop)(MTDeviceRef device);
typedef bool (*fn_MTDeviceIsRunning)(MTDeviceRef device);
typedef void (*fn_MTDeviceRelease)(MTDeviceRef device);

struct OmniTouchListener {
    void *frameworkHandle;
    MTDeviceRef device;
    OmniTouchFrameCallback callback;
    void *userData;
    _Atomic bool isRunning;
    _Atomic int32_t activeCallbacks;
    bool isMock;
    pthread_mutex_t lifecycleMutex;

    /* Resolved Dynamic Function Pointers */
    fn_MTDeviceCreateDefault p_MTDeviceCreateDefault;
    fn_MTRegisterContactFrameCallbackWithRefcon p_MTRegisterContactFrameCallbackWithRefcon;
    fn_MTUnregisterContactFrameCallback p_MTUnregisterContactFrameCallback;
    fn_MTDeviceStart p_MTDeviceStart;
    fn_MTDeviceStop p_MTDeviceStop;
    fn_MTDeviceIsRunning p_MTDeviceIsRunning;
    fn_MTDeviceRelease p_MTDeviceRelease;
};

/**
 * Internal bridge callback trampoline invoked directly by MultitouchSupport.
 * Concurrently processes hardware frames, converts contacts, and forwards to Swift.
 */
static int OmniBridge_InternalTouchCallback(
    MTDeviceRef device,
    MTTouch *touches,
    int numTouches,
    double timestamp,
    int frame,
    void *refcon
) {
    (void)device;
    OmniTouchListener *listener = (OmniTouchListener *)refcon;
    if (!listener) return 0;
    if (!atomic_load_explicit(&listener->isRunning, memory_order_acquire)) return 0;

    atomic_fetch_add_explicit(&listener->activeCallbacks, 1, memory_order_acquire);

    if (atomic_load_explicit(&listener->isRunning, memory_order_acquire) && listener->callback) {
        if (numTouches <= 0 || !touches) {
            listener->callback(listener->userData, NULL, 0, timestamp, frame);
        } else {
            /* Zero-allocation stack buffer for up to 32 simultaneous touches */
            #define OMNI_MAX_TOUCH_CONTACTS 32
            OmniTouchContact stackContacts[OMNI_MAX_TOUCH_CONTACTS];
            int count = (numTouches > OMNI_MAX_TOUCH_CONTACTS) ? OMNI_MAX_TOUCH_CONTACTS : numTouches;

            for (int i = 0; i < count; i++) {
                stackContacts[i].fingerID = touches[i].fingerID;
                stackContacts[i].state    = touches[i].state;
                stackContacts[i].posX     = touches[i].normalizedVector.position.x;
                stackContacts[i].posY     = touches[i].normalizedVector.position.y;
                stackContacts[i].velX     = touches[i].normalizedVector.velocity.x;
                stackContacts[i].velY     = touches[i].normalizedVector.velocity.y;
                stackContacts[i].pressure = touches[i].zTotal;
            }

            listener->callback(listener->userData, stackContacts, count, timestamp, frame);
            #undef OMNI_MAX_TOUCH_CONTACTS
        }
    }

    atomic_fetch_sub_explicit(&listener->activeCallbacks, 1, memory_order_release);
    return 0;
}

OmniTouchListener* OmniBridge_CreateTouchListener(OmniTouchFrameCallback callback, void *userData) {
    if (!callback) return NULL;

    /* Check if environment explicitly requests mock mode for headless CI */
    const char *mockEnv = getenv("OMNIBLACK_MOCK_TOUCH");
    if (mockEnv && strcmp(mockEnv, "1") == 0) {
        return OmniBridge_CreateMockTouchListener(callback, userData);
    }

    void *handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY | RTLD_LOCAL);
    if (!handle) return NULL;

    fn_MTDeviceCreateDefault p_create = (fn_MTDeviceCreateDefault)dlsym(handle, "MTDeviceCreateDefault");
    fn_MTRegisterContactFrameCallbackWithRefcon p_reg = (fn_MTRegisterContactFrameCallbackWithRefcon)dlsym(handle, "MTRegisterContactFrameCallbackWithRefcon");
    fn_MTUnregisterContactFrameCallback p_unreg = (fn_MTUnregisterContactFrameCallback)dlsym(handle, "MTUnregisterContactFrameCallback");
    fn_MTDeviceStart p_start = (fn_MTDeviceStart)dlsym(handle, "MTDeviceStart");
    fn_MTDeviceStop p_stop = (fn_MTDeviceStop)dlsym(handle, "MTDeviceStop");
    fn_MTDeviceIsRunning p_is_running = (fn_MTDeviceIsRunning)dlsym(handle, "MTDeviceIsRunning");
    fn_MTDeviceRelease p_release = (fn_MTDeviceRelease)dlsym(handle, "MTDeviceRelease");

    if (!p_create || !p_reg || !p_start || !p_stop) {
        dlclose(handle);
        return NULL;
    }

    MTDeviceRef dev = p_create();
    if (!dev) {
        /* Non-trackpad environment (e.g. Mac mini / iMac with standard mouse): return NULL safely */
        dlclose(handle);
        return NULL;
    }

    OmniTouchListener *listener = (OmniTouchListener *)calloc(1, sizeof(OmniTouchListener));
    if (!listener) {
        if (p_release) p_release(dev);
        else CFRelease((CFTypeRef)dev);
        dlclose(handle);
        return NULL;
    }

    listener->frameworkHandle = handle;
    listener->device = dev;
    listener->callback = callback;
    listener->userData = userData;
    atomic_store_explicit(&listener->isRunning, false, memory_order_relaxed);
    atomic_store_explicit(&listener->activeCallbacks, 0, memory_order_relaxed);
    listener->isMock = false;
    pthread_mutex_init(&listener->lifecycleMutex, NULL);

    listener->p_MTDeviceCreateDefault = p_create;
    listener->p_MTRegisterContactFrameCallbackWithRefcon = p_reg;
    listener->p_MTUnregisterContactFrameCallback = p_unreg;
    listener->p_MTDeviceStart = p_start;
    listener->p_MTDeviceStop = p_stop;
    listener->p_MTDeviceIsRunning = p_is_running;
    listener->p_MTDeviceRelease = p_release;

    listener->p_MTRegisterContactFrameCallbackWithRefcon(dev, OmniBridge_InternalTouchCallback, listener);
    return listener;
}

OmniTouchListener* OmniBridge_CreateMockTouchListener(OmniTouchFrameCallback callback, void *userData) {
    if (!callback) return NULL;

    OmniTouchListener *listener = (OmniTouchListener *)calloc(1, sizeof(OmniTouchListener));
    if (!listener) return NULL;

    listener->frameworkHandle = NULL;
    listener->device = NULL;
    listener->callback = callback;
    listener->userData = userData;
    atomic_store_explicit(&listener->isRunning, false, memory_order_relaxed);
    atomic_store_explicit(&listener->activeCallbacks, 0, memory_order_relaxed);
    listener->isMock = true;
    pthread_mutex_init(&listener->lifecycleMutex, NULL);
    return listener;
}

bool OmniBridge_StartTouchListener(OmniTouchListener *listener) {
    if (!listener) return false;

    pthread_mutex_lock(&listener->lifecycleMutex);
    if (atomic_load_explicit(&listener->isRunning, memory_order_acquire)) {
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return true;
    }

    if (listener->isMock) {
        atomic_store_explicit(&listener->isRunning, true, memory_order_release);
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return true;
    }

    if (!listener->device || !listener->p_MTDeviceStart) {
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return false;
    }

    listener->p_MTDeviceStart(listener->device, 0);
    atomic_store_explicit(&listener->isRunning, true, memory_order_release);
    pthread_mutex_unlock(&listener->lifecycleMutex);
    return true;
}

bool OmniBridge_StopTouchListener(OmniTouchListener *listener) {
    if (!listener) return false;

    pthread_mutex_lock(&listener->lifecycleMutex);
    if (!atomic_load_explicit(&listener->isRunning, memory_order_acquire)) {
        pthread_mutex_unlock(&listener->lifecycleMutex);
        return true;
    }

    /* 1. Signal callback to abort immediately */
    atomic_store_explicit(&listener->isRunning, false, memory_order_release);

    /* 2. Stop hardware device stream */
    if (!listener->isMock && listener->device && listener->p_MTDeviceStop) {
        listener->p_MTDeviceStop(listener->device);
    }

    /* 3. Drain in-flight callback executions */
    while (atomic_load_explicit(&listener->activeCallbacks, memory_order_acquire) > 0) {
        usleep(1000); /* 1ms sleep */
    }

    pthread_mutex_unlock(&listener->lifecycleMutex);
    return true;
}

void OmniBridge_DestroyTouchListener(OmniTouchListener *listener) {
    if (!listener) return;

    /* Ensure device is stopped and all active callbacks have drained */
    OmniBridge_StopTouchListener(listener);

    pthread_mutex_lock(&listener->lifecycleMutex);
    if (!listener->isMock && listener->device) {
        if (listener->p_MTUnregisterContactFrameCallback) {
            listener->p_MTUnregisterContactFrameCallback(listener->device, (void *)OmniBridge_InternalTouchCallback);
        }
        if (listener->p_MTDeviceRelease) {
            listener->p_MTDeviceRelease(listener->device);
        } else {
            CFRelease((CFTypeRef)listener->device);
        }
        listener->device = NULL;
    }

    if (listener->frameworkHandle) {
        dlclose(listener->frameworkHandle);
        listener->frameworkHandle = NULL;
    }

    pthread_mutex_unlock(&listener->lifecycleMutex);
    pthread_mutex_destroy(&listener->lifecycleMutex);
    free(listener);
}

void OmniBridge_InjectTouchFrameForTesting(
    OmniTouchListener *listener,
    const OmniTouchContact *contacts,
    int count,
    double timestamp,
    int frame
) {
    if (!listener) return;
    if (count < 0) return;
    if (count > 0 && !contacts) return;
    if (!atomic_load_explicit(&listener->isRunning, memory_order_acquire)) return;

    atomic_fetch_add_explicit(&listener->activeCallbacks, 1, memory_order_acquire);
    if (atomic_load_explicit(&listener->isRunning, memory_order_acquire) && listener->callback) {
        listener->callback(listener->userData, contacts, count, timestamp, frame);
    }
    atomic_fetch_sub_explicit(&listener->activeCallbacks, 1, memory_order_release);
}

/* ========================================================================= */
/* Private SkyLight Compositor Event Tap & Hotkey SPIs                       */
/* ========================================================================= */

typedef CFMachPortRef (*fn_SLSEventTapCreate)(
    CGEventTapLocation location,
    CFStringRef _Nullable tapTarget,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack callback,
    void * _Nullable refcon
);

typedef CFMachPortRef (*fn_SLEventTapCreate)(
    CGEventTapLocation location,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack callback,
    void * _Nullable refcon
);

typedef void (*fn_SLSSetEventTapTimeout)(double timeoutSeconds);
typedef void (*fn_SLEventTapEnable)(CFMachPortRef tap, bool enable);
typedef CGError (*fn_SLSSetGlobalHotKeyOperatingMode)(int32_t cid, int32_t mode);

static fn_SLSEventTapCreate s_fn_SLSEventTapCreate = NULL;
static fn_SLEventTapCreate s_fn_SLEventTapCreate = NULL;
static fn_SLSSetEventTapTimeout s_fn_SLSSetEventTapTimeout = NULL;
static fn_SLEventTapEnable s_fn_SLEventTapEnable = NULL;
static fn_SLSSetGlobalHotKeyOperatingMode s_fn_SLSSetGlobalHotKeyOperatingMode = NULL;
static pthread_once_t s_eventtap_init_once = PTHREAD_ONCE_INIT;

static void OmniBridge_InitEventTapSymbols(void) {
    // 7-argument private creators
    s_fn_SLSEventTapCreate = (fn_SLSEventTapCreate)resolve_with_fallbacks("SLSEventTapCreate", "CGSEventTapCreate");

    // 6-argument private creator fallbacks
    s_fn_SLEventTapCreate = (fn_SLEventTapCreate)resolve_with_fallbacks("SLEventTapCreate", "CGEventTapCreate");

    s_fn_SLSSetEventTapTimeout = (fn_SLSSetEventTapTimeout)resolve_with_fallbacks("SLSSetEventTapTimeout", "CGSSetEventTapTimeout");
    s_fn_SLEventTapEnable = (fn_SLEventTapEnable)resolve_with_fallbacks("SLEventTapEnable", "SLSEventTapEnable");
    s_fn_SLSSetGlobalHotKeyOperatingMode = (fn_SLSSetGlobalHotKeyOperatingMode)resolve_with_fallbacks("SLSSetGlobalHotKeyOperatingMode", "CGSSetGlobalHotKeyOperatingMode");
}

CFMachPortRef OmniBridge_CreateEventTap(
    CGEventTapLocation location,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack callback,
    void *refcon
) {
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);

    // Primary Tier: 7-parameter private SkyLight SPI (SLSEventTapCreate / CGSEventTapCreate)
    if (s_fn_SLSEventTapCreate) {
        CFMachPortRef tap = s_fn_SLSEventTapCreate(location, NULL, placement, options, eventsOfInterest, callback, refcon);
        if (tap) return tap;

        if (location != kCGSessionEventTap) {
            tap = s_fn_SLSEventTapCreate(kCGSessionEventTap, NULL, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }

        if (location != kCGAnnotatedSessionEventTap) {
            tap = s_fn_SLSEventTapCreate(kCGAnnotatedSessionEventTap, NULL, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }

        if (location != kCGHIDEventTap) {
            tap = s_fn_SLSEventTapCreate(kCGHIDEventTap, NULL, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }
    }

    // Secondary Tier: 6-parameter private SkyLight SPI (SLEventTapCreate / CGEventTapCreate)
    if (s_fn_SLEventTapCreate) {
        CFMachPortRef tap = s_fn_SLEventTapCreate(location, placement, options, eventsOfInterest, callback, refcon);
        if (tap) return tap;

        if (location != kCGSessionEventTap) {
            tap = s_fn_SLEventTapCreate(kCGSessionEventTap, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }

        if (location != kCGAnnotatedSessionEventTap) {
            tap = s_fn_SLEventTapCreate(kCGAnnotatedSessionEventTap, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }

        if (location != kCGHIDEventTap) {
            tap = s_fn_SLEventTapCreate(kCGHIDEventTap, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }
    }

    // Tertiary Tier: Public CoreGraphics Fallback
    CFMachPortRef cgTap = CGEventTapCreate(location, placement, options, eventsOfInterest, callback, refcon);
    if (cgTap) return cgTap;

    if (location != kCGSessionEventTap) {
        cgTap = CGEventTapCreate(kCGSessionEventTap, placement, options, eventsOfInterest, callback, refcon);
        if (cgTap) return cgTap;
    }

    if (location != kCGAnnotatedSessionEventTap) {
        cgTap = CGEventTapCreate(kCGAnnotatedSessionEventTap, placement, options, eventsOfInterest, callback, refcon);
        if (cgTap) return cgTap;
    }

    if (location != kCGHIDEventTap) {
        return CGEventTapCreate(kCGHIDEventTap, placement, options, eventsOfInterest, callback, refcon);
    }
    return NULL;
}

void OmniBridge_SetEventTapTimeout(CFMachPortRef tap, double timeoutSeconds) {
    (void)tap;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLSSetEventTapTimeout) {
        s_fn_SLSSetEventTapTimeout(timeoutSeconds);
    }
}

void OmniBridge_EnableEventTap(CFMachPortRef tap, bool enable) {
    if (!tap) return;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLEventTapEnable) {
        s_fn_SLEventTapEnable(tap, enable);
    }
    CGEventTapEnable(tap, enable);
}

CGError OmniBridge_SetGlobalHotKeyOperatingMode(int32_t connectionId, int32_t mode) {
    if (connectionId <= 0) return kCGErrorIllegalArgument;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLSSetGlobalHotKeyOperatingMode) {
        return s_fn_SLSSetGlobalHotKeyOperatingMode(connectionId, mode);
    }
    return kCGErrorNotImplemented;
}

/* ========================================================================= */
/* Window Server Corner Radii & Notification Implementations                 */
/* ========================================================================= */

bool OmniBridge_CopyWindowCornerRadii(uint32_t wid, double radii[4]) {
    int32_t cid = OmniBridge_GetConnectionID();
    return OmniBridge_CopyWindowCornerRadiiWithConnection(cid, wid, radii);
}

bool OmniBridge_CopyWindowCornerRadiiWithConnection(int32_t cid, uint32_t wid, double radii[4]) {
    if (radii == NULL) {
        return false;
    }
    radii[0] = 0.0;
    radii[1] = 0.0;
    radii[2] = 0.0;
    radii[3] = 0.0;

    if (cid <= 0 || wid == 0) {
        return false;
    }

    ensure_cgs_connection_initialized();

    if (!s_fn_SLSWindowQueryCreate || !s_fn_SLSWindowQueryRun || 
        !s_fn_SLSWindowQueryResultCopyWindows || !s_fn_SLSWindowIteratorGetCount || 
        !s_fn_SLSWindowIteratorGetWindowID || !s_fn_SLSWindowIteratorGetResolvedCornerRadii || 
        !s_fn_SLSWindowIteratorAdvance) {
        return false;
    }

    void *query = s_fn_SLSWindowQueryCreate(NULL);
    if (!query) {
        return false;
    }

    void *result = s_fn_SLSWindowQueryRun(cid, query, 0);
    CFRelease(query);
    if (!result) {
        return false;
    }

    void *iter = s_fn_SLSWindowQueryResultCopyWindows(result);
    if (!iter) {
        CFRelease(result);
        return false;
    }

    int32_t count = s_fn_SLSWindowIteratorGetCount(iter);
    bool found = false;

    for (int32_t i = 0; i < count; i++) {
        uint32_t currentWID = s_fn_SLSWindowIteratorGetWindowID(iter, i);
        if (currentWID == wid) {
            CFArrayRef radiiArr = s_fn_SLSWindowIteratorGetResolvedCornerRadii(iter, i);
            if (radiiArr) {
                CFIndex numCorners = CFArrayGetCount(radiiArr);
                for (CFIndex c = 0; c < 4 && c < numCorners; c++) {
                    CFNumberRef num = (CFNumberRef)CFArrayGetValueAtIndex(radiiArr, c);
                    if (num) {
                        CFNumberGetValue(num, kCFNumberDoubleType, &radii[c]);
                    }
                }
                CFRelease(radiiArr);
                found = true;
            }
            break;
        }
    }

    CFRelease(iter);
    CFRelease(result);
    return found;
}

CGError OmniBridge_RegisterConnectionNotifyProc(
    int32_t cid,
    OmniWindowNotifyProc proc,
    uint32_t eventType,
    void *userData
) {
    if (cid <= 0 || !proc) {
        return kCGErrorIllegalArgument;
    }
    ensure_cgs_connection_initialized();
    if (s_fn_CGSRegisterConnectionNotifyProc) {
        return s_fn_CGSRegisterConnectionNotifyProc(cid, proc, eventType, userData);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_RemoveConnectionNotifyProc(
    int32_t cid,
    OmniWindowNotifyProc proc,
    uint32_t eventType,
    void *userData
) {
    if (cid <= 0 || !proc) {
        return kCGErrorIllegalArgument;
    }
    ensure_cgs_connection_initialized();
    if (s_fn_CGSRemoveConnectionNotifyProc) {
        return s_fn_CGSRemoveConnectionNotifyProc(cid, proc, eventType, userData);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_RequestNotificationsForWindows(
    int32_t cid,
    const uint32_t *windowList,
    int32_t windowCount
) {
    if (cid <= 0 || !windowList || windowCount <= 0) {
        return kCGErrorIllegalArgument;
    }
    ensure_cgs_connection_initialized();
    if (s_fn_SLSRequestNotificationsForWindows) {
        return s_fn_SLSRequestNotificationsForWindows(cid, windowList, windowCount);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_WarpCursorPosition(int32_t cid, float x, float y) {
    if (cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSWarpCursorPosition) {
        return s_fn_SLSWarpCursorPosition(cid, x, y);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_SetMouseFocusWindow(int32_t cid, uint32_t wid) {
    if (cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSSetMouseFocusWindow) {
        return s_fn_SLSSetMouseFocusWindow(cid, wid);
    }
    return kCGErrorCannotComplete;
}

CGError OmniBridge_TakeMouseFocusTracking(int32_t cid, bool enable) {
    if (cid <= 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSTakeMouseFocusTracking) {
        return s_fn_SLSTakeMouseFocusTracking(enable, 0, 0, 0, 0, 0);
    }
    return kCGErrorCannotComplete;
}



