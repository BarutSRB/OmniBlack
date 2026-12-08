/*
 * SkyLight_StatusBar_SPI.h
 * OmniBlack Status Bar Reverse-Engineered Private & Restricted SPI Declarations
 *
 * Target OS: macOS 27.2 (Darwin 27.2.0 arm64e, Apple Silicon, Build 26B5091g)
 * Framework: /System/Library/PrivateFrameworks/SkyLight.framework
 *
 * Compliance: OmniBlack API Selection Hierarchy (Restricted > Private > Public Avoid)
 * Zero Stub Policy: Genuine function prototypes mapping to live symbols in SkyLight.
 */

#ifndef SKYLIGHT_STATUSBAR_SPI_H
#define SKYLIGHT_STATUSBAR_SPI_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: - Core Types & Handles

typedef uint32_t CGSConnectionID;
typedef uint32_t CGSWindowID;
typedef uint32_t CGSSurfaceID;
typedef int32_t  CGSError;
typedef void*    CGSRegionRef;
typedef void*    SLSTransactionRef;

// MARK: - Window Levels (Exact Values on macOS 27.2)

#define kCGBaseWindowLevelValue           ((int32_t)-2147483648)
#define kCGMinimumWindowLevelValue        ((int32_t)-2147483643)
#define kCGDesktopWindowLevelValue        ((int32_t)-2147483623)
#define kCGBackstopMenuLevelValue         ((int32_t)-20)
#define kCGNormalWindowLevelValue         ((int32_t)0)
#define kCGFloatingWindowLevelValue       ((int32_t)3)
#define kCFTornOffMenuWindowLevelValue    ((int32_t)3)
#define kCGModalPanelWindowLevelValue     ((int32_t)8)
#define kCGHelpWindowLevelValue           ((int32_t)19)
#define kCGDockWindowLevelValue           ((int32_t)20)
#define kCGMainMenuWindowLevelValue       ((int32_t)24)
#define kCGStatusWindowLevelValue         ((int32_t)25)
#define kCGTableViewLevelValue            ((int32_t)101)
#define kCGMaximumWindowLevelValue        ((int32_t)102)
#define kCGOverlayWindowLevelValue        ((int32_t)200)
#define kCGPopUpMenuWindowLevelValue      ((int32_t)500)
#define kCGAssistiveTechHighLevelValue    ((int32_t)999)
#define kCGDraggingWindowLevelValue       ((int32_t)1000)
#define kCGCursorWindowLevelValue         ((int32_t)1500)
#define kCGScreenSaverWindowLevelValue    ((int32_t)2147483631)

// MARK: - 64-bit Window Tag Masks (WSWindowTagBitMask)

#define kCGSDocumentWindowTagMask                 (1ULL << 0)
#define kCGSFloatingWindowTagMask                 (1ULL << 1)
#define kCGSDoNotShowBadgeInDockTagMask           (1ULL << 2)
#define kCGSDisableShadowTagMask                  (1ULL << 3)
#define kCGSSetsCursorInBackgroundTagMask         (1ULL << 5)
#define kCGSWorksWhenModalTagMask                 (1ULL << 6)
#define kCGSAttachedWindowTagMask                 (1ULL << 7)
#define kCGSIgnoreAlphaForDraggingTagMask         (1ULL << 8)
#define kCGSIgnoreForEventsTagMask                (1ULL << 9)
#define kCGSOpaqueForEventsTagMask                (1ULL << 10)
#define kCGSOnAllWorkspacesTagMask                (1ULL << 11) // 0x800
#define kCGSPointerEventsAvoidCPSTagMask          (1ULL << 12)
#define kCGSKitVisibleTagMask                     (1ULL << 13)
#define kCGSHideOnDeactivateTagMask               (1ULL << 14)
#define kCGSAvoidsActivationTagMask               (1ULL << 15) // 0x8000
#define kCGSPreventsActivationTagMask             (1ULL << 16)
#define kCGSIgnoresOptionTagMask                  (1ULL << 17)
#define kCGSIgnoresCycleTagMask                   (1ULL << 18)
#define kCGSDefersOrderingTagMask                 (1ULL << 19)
#define kCGSDefersActivationTagMask               (1ULL << 20)
#define kCGSIgnoreAsFrontWindowTagMask            (1ULL << 21) // 0x200000
#define kCGSEnableServerSideDragTagMask           (1ULL << 22)
#define kCGSMouseDownEventsGrabbedTagMask         (1ULL << 23)
#define kCGSDontHideTagMask                       (1ULL << 24) // 0x1000000
#define kCGSDontDimWindowDisplayTagMask           (1ULL << 25)
#define kCGSInstantMouserWindowTagMask            (1ULL << 26)
#define kCGSWindowOwnerFollowsForegroundTagMask   (1ULL << 27)
#define kCGSActivationWindowLevelTagMask          (1ULL << 28)
#define kCGSBringOwningApplicationForwardTagMask  (1ULL << 29)
#define kCGSPermittedBeforeLoginTagMask           (1ULL << 30)
#define kCGSModalWindowTagMask                    (1ULL << 31)
#define kCGSFollowsUserTagMask                    (1ULL << 33)
#define kCGSWindowDoesNotCastMirrorReflectTagMask (1ULL << 34)
#define kCGSMeshedWindowTagMask                   (1ULL << 35)
#define kCGSCoreDragIsDraggingWindowTagMask       (1ULL << 36)
#define kCGSAvoidsCaptureTagMask                  (1ULL << 37) // 0x2000000000
#define kCGSIgnoreForExposeTagMask                (1ULL << 38) // Word 1, bit 6 (0x40)
#define kCGSHiddenTagMask                         (1ULL << 39)
#define kCGSIncludeInCycleTagMask                 (1ULL << 40)
#define kCGSWantGesturesInBackgroundTagMask       (1ULL << 41)
#define kCGSFullScreenTagMask                     (1ULL << 42)
#define kCGSWindowIsMagicZoomTagMask              (1ULL << 43)
#define kCGSSuperStickyTagMask                    (1ULL << 44) // Word 1, bit 12 (0x1000)
#define kSLSMenuBarTagMask                        (1ULL << 46) // Word 1, bit 14 (0x4000)
#define kCGSMergesWithMenuBarMask                 (1ULL << 47) // Word 1, bit 15 (0x8000)
#define kCGSNeverStickyTagMask                    (1ULL << 48)
#define kCGSDesktopPictureTagMask                 (1ULL << 49)
#define kCGSIgnoresWorkspaceHeuristicsTagMask     (1ULL << 50)
#define kCGSOrdersForwardWhenSurfaceFlushedTagMask (1ULL << 51)
#define kCGSDragsMovementGroupParentTagMask       (1ULL << 54)
#define kCGSNeverFlattenSurfacesDuringSwipeTagMask (1ULL << 55)
#define kCGSFullScreenCapableTagMask              (1ULL << 56)
#define kCGSFullScreenTileCapableTagMask          (1ULL << 57)
#define kSLSShareAlongWithParentTagMask           (1ULL << 59)

// Standard OmniBlack Status Bar Window Tag Words:
// Word 0 (bits 0-31): 0x800 | 0x20 | 0x8000 | 0x200000 | 0x1000000 = 0x01208820
// Word 1 (bits 32-63): 0x40 (bit 38) | 0x1000 (bit 44) | 0x4000 (bit 46) | 0x8000 (bit 47) = 0x0000D040
#define kOmniBlackStatusBarTagWord0               0x01208820U
#define kOmniBlackStatusBarTagWord1               0x0000D040U

// MARK: - Connection & Window Server Lifecycle

CGSConnectionID SLSMainConnectionID(void);

// MARK: - Window Levels Query & Modification

int32_t CGWindowLevelForKey(int32_t key);
int32_t SLWindowLevelForKey(int32_t key);
CGSError SLSSetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t level);
CGSError SLSGetWindowLevel(CGSConnectionID cid, CGSWindowID wid, int32_t *outLevel);

// MARK: - Window Lifecycle SPIs

CGSError SLSNewWindow(
    CGSConnectionID cid,
    uint32_t type,
    double x,
    double y,
    CGSRegionRef shape,
    CGSWindowID *outWindowID
);

CGSError SLSNewWindowWithOpaqueShapeAndContext(
    CGSConnectionID cid,
    uint32_t type,
    double x,
    double y,
    CGSRegionRef shape,
    CGSRegionRef opaqueShape,
    int32_t depth,
    CGSWindowID *outWindowID,
    uint32_t flags,
    void *context
);

CGSError SLSReleaseWindow(CGSConnectionID cid, CGSWindowID wid);

// MARK: - Window Tags SPIs (64-bit / 2x32-bit words)

CGSError SLSSetWindowTags(CGSConnectionID cid, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);
CGSError SLSGetWindowTags(CGSConnectionID cid, CGSWindowID wid, uint32_t *tags, int32_t tagSizeInBits);
CGSError SLSClearWindowTags(CGSConnectionID cid, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);

// MARK: - Window Positioning, Bounds & Ordering

CGSError CGSGetWindowBounds(CGSConnectionID cid, CGSWindowID wid, CGRect *outBounds);
CGSError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *point);
CGSError CGSOrderWindow(CGSConnectionID cid, CGSWindowID wid, int32_t mode, CGSWindowID relativeToWid);

// MARK: - Atomic Transaction Lifecycle & Mutation SPIs

SLSTransactionRef SLSTransactionCreate(CGSConnectionID cid);
void SLSTransactionCommit(SLSTransactionRef transaction, uint32_t flags);
void SLSTransactionCommitUsingMethod(SLSTransactionRef transaction, uint32_t method);

void SLSTransactionSetWindowLevel(SLSTransactionRef tx, CGSWindowID wid, int32_t level);
void SLSTransactionSetWindowTags(SLSTransactionRef tx, CGSWindowID wid, const uint32_t *tags, int32_t tagSizeInBits);
void SLSTransactionSetWindowAlpha(SLSTransactionRef tx, CGSWindowID wid, float alpha);
void SLSTransactionSetWindowShape(SLSTransactionRef tx, CGSWindowID wid, double x, double y, CGSRegionRef shape);
void SLSTransactionSetWindowCornerRadii(SLSTransactionRef tx, CGSWindowID wid, double topLeft, double bottomLeft, double topRight, double bottomRight);
void SLSTransactionSetWindowContentBlurRadius(SLSTransactionRef tx, CGSWindowID wid, uint32_t blurRadius);

// MARK: - Menu Bar & Companion Window Transaction SPIs

// Opcode 0x61
void SLSTransactionSetMenuBarCompanionWindow(
    SLSTransactionRef transaction,
    uint64_t spaceID,
    CGSWindowID companionWid,
    double height
);

CGSError SLSSetMenuBarCompanionWindow(
    CGSConnectionID cid,
    uint64_t spaceID,
    CGSWindowID companionWid,
    double height
);

// Opcode 0x88
void SLSTransactionSetMenuBarOverrideStatusBarClipping(
    SLSTransactionRef transaction,
    bool overrideClipping
);

void SLSTransactionSetMenuBarOverrideMaximumReveal(
    SLSTransactionRef transaction,
    double maximumReveal
);

void SLSTransactionSpaceRebuildMenuBar(
    SLSTransactionRef transaction,
    uint64_t spaceID,
    bool immediate
);

// MARK: - Status Bar Atomic Transaction Operations

// Opcode 0x3a
void SLSTransactionSystemStatusBarRegisterSortedWindow(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    int32_t priority,
    CFStringRef identifier,
    uint32_t displayID,
    int32_t alignment,
    float length,
    uint32_t appearanceTheme
);

// Opcode 0x3b
void SLSTransactionSystemStatusBarRegisterReplicantWindow(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    CGSWindowID parentWid,
    CFStringRef identifier,
    uint32_t displayID,
    int32_t alignment,
    float length,
    uint32_t appearanceTheme
);

// Opcode 0x3c
void SLSTransactionSystemStatusBarUnregisterWindow(
    SLSTransactionRef transaction,
    CGSWindowID wid
);

// Opcode 0x3d
void SLSTransactionSystemStatusBarSetSelectedContentFrameWithOptions(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    CGRect frame,
    uint32_t options
);

// Opcode 0x3e
void SLSTransactionSystemStatusBarSetDropPriority(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    float dropPriority
);

// Opcode 0x87
void SLSTransactionSystemStatusBarSetOverflowSpecifierPriority(
    SLSTransactionRef transaction,
    CGSWindowID wid,
    int32_t overflowPriority
);

// MARK: - Status Bar Querying & Navigation SPIs

CFDictionaryRef SLSCopySystemStatusBarMetrics(void);
CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID cid, CGSWindowID wid, float *outPos);
CGSWindowID SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID cid);
CGSError SLSSystemStatusBarNavigateFromWindow(CGSConnectionID cid, CGSWindowID wid, int32_t direction, CGSWindowID *outTargetWid);
int32_t SLSSystemStatusBarWindowGetDragState(CGSConnectionID cid, CGSWindowID wid);
bool SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID cid, CGSWindowID wid);

// MARK: - Update Freeze & Screen Blit Synchronization

CGSError SLSDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableUpdate(CGSConnectionID cid);
CGSError SLSDisableDisableUpdate(CGSConnectionID cid);
CGSError SLSReenableDisableUpdate(CGSConnectionID cid);

// MARK: - Menu Bar Ownership & Spatial Configuration

CGSError SLSSetUniversalOwner(CGSConnectionID cid);
CGSError SLSGetMenuBar(CGSConnectionID cid, uint64_t spaceID, CGRect *outRect, CGSWindowID *outWid, uint32_t *outAttributes);
CGSError SLSGetProcessMenuBarWindowList(CGSConnectionID cid, pid_t pid, int32_t maxWindows, CGSWindowID *outList, int32_t *outCount);
CGSError SLSSetMenuBars(CGSConnectionID cid, CFDictionaryRef globalSettings, CFArrayRef perMenuBarData);
void SLSTransactionSetMenuBars(SLSTransactionRef transaction, CFDictionaryRef globalSettings, CFArrayRef perMenuBarData);

// MARK: - Region Primitives (CoreGraphics SPI)

CGSError CGSNewRegionWithRect(const CGRect *rect, CGSRegionRef *outRegion);
CGSError CGSReleaseRegion(CGSRegionRef region);

#ifdef __cplusplus
}
#endif

#endif /* SKYLIGHT_STATUSBAR_SPI_H */
