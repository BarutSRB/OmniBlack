#ifndef OMNIBRIDGE_INPUT_DISPLAY_H
#define OMNIBRIDGE_INPUT_DISPLAY_H

#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <ApplicationServices/ApplicationServices.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-completeness"
#pragma clang diagnostic ignored "-Wnullability-extension"
#pragma clang diagnostic ignored "-Wc23-extensions"
#pragma clang diagnostic ignored "-Wunused-function"
#endif

/* ========================================================================= */
/* 1. Basic Type Definitions                                                 */
/* ========================================================================= */

#ifndef _CGS_TYPES_DEFINED
#define _CGS_TYPES_DEFINED
typedef int32_t  CGSConnectionID;
typedef uint32_t CGSWindowID;
typedef uint32_t CGSSurfaceID;
typedef uint32_t CAContextID;
#endif

typedef void *SLDisplayModeRef;

#ifndef _CGS_DISPLAY_CONFIG_REF_DEFINED
#define _CGS_DISPLAY_CONFIG_REF_DEFINED
typedef void *CGSDisplayConfigRef;
#endif

/* ========================================================================= */
/* 2. Display Refresh Timing Struct                                          */
/* ========================================================================= */

typedef struct {
    double   framePeriod;       /* Frame duration in seconds (e.g. 0.008333s for 120Hz) */
    uint32_t hostTimebase;      /* Host timebase sync marker */
    uint32_t refreshRateHz;     /* Nominal refresh rate in Hz (e.g. 120) */
    uint32_t reserved;
} SLSDisplayRefreshTiming;

/* ========================================================================= */
/* 3. Cursor Types & Constants                                               */
/* ========================================================================= */

#define kSLSCursorArrow                 0
#define kSLSCursorIBeam                 1
#define kSLSCursorCrosshair             2
#define kSLSCursorClosedHand            3
#define kSLSCursorOpenHand              4
#define kSLSCursorPointingHand          5
#define kSLSCursorResizeLeftRight       6
#define kSLSCursorResizeUpDown          7
#define kSLSCursorNotAllowed            8
#define kSLSCursorWait                  9

/* ========================================================================= */
/* 4. Server-Side Hit-Testing & Focus Tracking SPIs                          */
/* ========================================================================= */

/**
 * Resolves window and owning process at display coordinates (x, y).
 */
CGError SLSFindWindowAndOwner(
    CGSConnectionID cid,
    uint32_t targetSpace,
    uint32_t searchFlags,
    const CGPoint * _Nonnull point,
    CGPoint * _Nullable outLocalPoint,
    uint32_t * _Nonnull outWindowID,
    int32_t * _Nonnull outOwnerCID
);

/**
 * Sets mouse focus window at display server level (Focus-Follows-Mouse).
 * Gated by com.apple.private.skylight.mouse-focus-thief.
 */
CGError SLSSetMouseFocusWindow(CGSConnectionID cid, uint32_t wid);

/**
 * Directs WindowServer to route all mouse tracking exclusively to connection.
 */
CGError SLSTakeMouseFocusTracking(
    bool enable,
    int32_t a,
    int32_t b,
    int32_t c,
    int32_t d,
    int32_t e
);

/**
 * Forcibly claims server-side key input focus.
 */
CGError _SLPSStealKeyFocus(CGSConnectionID cid, uint32_t wid);

/**
 * Releases server-side key focus back to previous owner.
 */
CGError _SLPSReleaseKeyFocus(CGSConnectionID cid, uint32_t wid);

/**
 * Fronts process with explicit target window focus and CPS options.
 */
CGError _SLPSSetFrontProcessWithOptions(ProcessSerialNumber * _Nonnull psn, uint32_t wid, uint32_t mode);

/**
 * Injects 256-byte CPS event record directly into application input queue.
 */
CGError SLPSPostEventRecordTo(ProcessSerialNumber * _Nonnull psn, const uint8_t * _Nonnull bytes);

/**
 * Queries process serial number currently holding key input focus.
 */
CGError _SLPSGetKeyFocusProcess(ProcessSerialNumber * _Nonnull psn);

/* ========================================================================= */
/* 5. Pointer Warping & Region Locking SPIs                                  */
/* ========================================================================= */

/**
 * Teleports system pointer immediately to (x, y) without synthesized delta events.
 */
CGError SLSWarpCursorPosition(CGSConnectionID cid, float x, float y);

/**
 * Couples or decouples physical mouse motion from visible system cursor.
 */
CGError SLSAssociateMouseAndMouseCursorPosition(CGSConnectionID cid, bool associate);

/**
 * Confines pointer motion within a bounding rectangle.
 */
CGError SLSSetCursorRegionLock(CGSConnectionID cid, CGRect bounds);

/**
 * Confines cursor strictly within an arbitrary polygon shape region.
 */
CGError SLSSetWindowCursorRestrictionShape(CGSConnectionID cid, uint32_t wid, CFTypeRef _Nullable shapeRegion);

/* ========================================================================= */
/* 6. CGSScoreboard & Hardware Cursor Management                             */
/* ========================================================================= */

/**
 * Zero-IPC check of Secure Event Input active state via shared scoreboard byte offset 0x3E.
 */
bool SLSIsSecureEventInputSet(void);

/**
 * Queries cumulative elapsed idle seconds since last user hardware input event.
 */
double SLSSecondsSinceLastInputEvent(CGSConnectionID cid);

/**
 * Queries cursor visibility flag.
 */
bool SLSCursorIsVisible(void);

/**
 * Queries cursor shape change generation counter seed.
 */
uint32_t SLSCurrentCursorSeed(void);

/**
 * Queries cursor magnification factor (1.0 to 4.0).
 */
float SLSGetCursorScale(CGSConnectionID cid);

/**
 * Cursor visibility state operations.
 */
CGError SLSHideCursor(CGSConnectionID cid);
CGError SLSShowCursor(CGSConnectionID cid);
CGError SLSObscureCursor(CGSConnectionID cid);
CGError SLSRevealCursor(CGSConnectionID cid);
CGError SLSDisableCursorObscure(CGSConnectionID cid);
CGError SLSReenableCursorObscure(CGSConnectionID cid);

/**
 * Sets standard system cursor shape (arrow, I-beam, etc.).
 */
CGError _SLSSetSystemDefinedCursor(CGSConnectionID cid, uint32_t cursorType);

/**
 * Registers custom multi-resolution cursor image set.
 */
CGError _SLSRegisterCursorWithImages(
    CGSConnectionID cid,
    CFStringRef _Nonnull cursorName,
    CFArrayRef _Nonnull imagesArray,
    uint32_t count,
    CGPoint hotSpot,
    double scale
);

/* ========================================================================= */
/* 7. Display Mode Enumeration & Introspection                               */
/* ========================================================================= */

CFArrayRef _Nullable       SLDisplayCopyAllDisplayModes(CGDirectDisplayID did);
SLDisplayModeRef _Nullable SLDisplayCopyDisplayMode(CGDirectDisplayID did);
int32_t                    SLDisplayModeGetWidth(SLDisplayModeRef _Nonnull mode);
int32_t                    SLDisplayModeGetHeight(SLDisplayModeRef _Nonnull mode);
int32_t                    SLDisplayModeGetPixelWidth(SLDisplayModeRef _Nonnull mode);
int32_t                    SLDisplayModeGetPixelHeight(SLDisplayModeRef _Nonnull mode);
double                     SLDisplayModeGetPixelDensity(SLDisplayModeRef _Nonnull mode);
double                     SLDisplayModeGetRefreshRate(SLDisplayModeRef _Nonnull mode);
int32_t                    SLDisplayModeGetIODisplayModeID(SLDisplayModeRef _Nonnull mode);
uint32_t                   SLDisplayModeGetIOFlags(SLDisplayModeRef _Nonnull mode);
bool                       SLDisplayModeIsUsableForDesktopGUI(SLDisplayModeRef _Nonnull mode);
bool                       SLSIsDisplayModeVRR(SLDisplayModeRef _Nonnull mode);
bool                       SLSIsDisplayModeProMotion(SLDisplayModeRef _Nonnull mode);
double                     SLSGetDisplayModeMinRefreshRate(SLDisplayModeRef _Nonnull mode);

/**
 * Queries hardware refresh rate and timing via MIG 33023.
 */
CGError SLSDisplayGetRefreshTiming(CGDirectDisplayID did, SLSDisplayRefreshTiming * _Nonnull timing);

/* ========================================================================= */
/* 8. Display Configuration Transactions                                     */
/* ========================================================================= */

CGError         SLSBeginDisplayConfiguration(CGSDisplayConfigRef _Nullable * _Nullable outConfig);
CGError         SLSConfigureDisplayOrigin(CGSDisplayConfigRef _Nullable config, CGDirectDisplayID did, int32_t x, int32_t y);
CGError         SLSCompleteDisplayConfiguration(CGSDisplayConfigRef _Nullable config, CGConfigureOption option);
CGError         SLSCancelDisplayConfiguration(CGSDisplayConfigRef _Nullable config);
CGError         SLRestorePermanentDisplayConfiguration(void);
CGError         SLSCopyDisplayUUID(CGDirectDisplayID did, CFUUIDRef _Nullable * _Nullable outUUID);
CFDictionaryRef _Nullable SLSCopyDisplayInfoDictionary(CGDirectDisplayID did);
CGFloat         SLSGetDisplayMenubarHeight(CGDirectDisplayID did);
CGError         SLSSetDockRectWithReason(CGSConnectionID cid, CGRect rect, int32_t reason);

/* ========================================================================= */
/* 9. Session Lifecycle & Shielding                                          */
/* ========================================================================= */

/**
 * Designates exclusive screen lock shield surface (MIG 29011).
 */
CGError SLSSessionIDSetScreenLockWindowID(int32_t sessionID, uint32_t wid);

/**
 * Requests immediate screen lock via login.framework.
 */
int32_t SACLockScreenImmediate(void);

/* ========================================================================= */
/* 10. Symbolic Hotkeys Arbitration                                          */
/* ========================================================================= */

bool    SLSIsSymbolicHotKeyEnabled(uint32_t hotkeyID);
CGError SLSSetSymbolicHotKeyEnabled(uint32_t hotkeyID, bool enabled);
CGError SLSGetSymbolicHotKeyValue(uint32_t hotkeyID, uint32_t * _Nullable outKey, uint32_t * _Nullable outMods);
CGError SLSSetSymbolicHotKeyValue(uint32_t hotkeyID, uint32_t key, uint32_t mods);
CGError SLSGetSymbolicHotKeyValuesAndStates(
    const uint32_t * _Nonnull hotkeyIDs,
    uint32_t count,
    uint16_t * _Nullable outKeys,
    uint32_t * _Nullable outMods,
    bool * _Nullable outStates
);
bool SLSIsEventMatchingSymbolicHotKey(CGSConnectionID cid, const void * _Nonnull eventRecord, uint32_t * _Nonnull outHotkeyID);

#if defined(__clang__)
#pragma clang diagnostic pop
#endif

#ifdef __cplusplus
}
#endif

#endif /* OMNIBRIDGE_INPUT_DISPLAY_H */
