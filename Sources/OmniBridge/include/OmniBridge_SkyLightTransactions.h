#ifndef OMNI_BRIDGE_SKYLIGHT_TRANSACTIONS_H
#define OMNI_BRIDGE_SKYLIGHT_TRANSACTIONS_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-extension"
#pragma clang diagnostic ignored "-Wc23-extensions"
#pragma clang diagnostic ignored "-Wunused-function"
#endif

/* ========================================================================= */
/* 1. SLSTransaction Binary Opcodes (Wire Protocol)                          */
/* ========================================================================= */

#define kSLSTransactionOpcodeSetWindowTransform             0x01
#define kSLSTransactionOpcodeSetWindowAlpha                 0x02
#define kSLSTransactionOpcodeOrderWindow                    0x03
#define kSLSTransactionOpcodeSetWindowLockedBounds          0x04
#define kSLSTransactionOpcodeClearWindowLockedBounds        0x05
#define kSLSTransactionOpcodeSetWindowShape                 0x06
#define kSLSTransactionOpcodeSetWindowResolution            0x07
#define kSLSTransactionOpcodeSetWindowSystemAlpha           0x08
#define kSLSTransactionOpcodeSetWindowGeometryDelegate      0x09
#define kSLSTransactionOpcodeSetWindowSystemLevel           0x0A
#define kSLSTransactionOpcodeSetWindowAlphaModulation       0x0B
#define kSLSTransactionOpcodeMoveWindowWithGroup            0x0C
#define kSLSTransactionOpcodeSetWindowCornerRadii           0x0D
#define kSLSTransactionOpcodeOrderWindowGroup               0x0E
#define kSLSTransactionOpcodeSetWindowGrouping              0x0F
#define kSLSTransactionOpcodeClearWindowGrouping            0x10
#define kSLSTransactionOpcodeSetWindowLevel                 0x11
#define kSLSTransactionOpcodeMoveWindowsToManagedSpace      0x12
#define kSLSTransactionOpcodeRemoveWindowsFromManagedSpace  0x13
#define kSLSTransactionOpcodeSetWindowTags                  0x14
#define kSLSTransactionOpcodeClearWindowTags                0x15
#define kSLSTransactionOpcodeSetWindowColorSpace            0x16
#define kSLSTransactionOpcodeSetWindowBackgroundBlurRadius  0x17
#define kSLSTransactionOpcodeSetWindowShadowAndRimParameters 0x18
#define kSLSTransactionOpcodeSetWindowBrightness            0x19
#define kSLSTransactionOpcodeSetWindowBackdropFilter        0x1A
#define kSLSTransactionOpcodeSetWindowCornerMask            0x1B
#define kSLSTransactionOpcodeSetSpaceTransform              0x1C
#define kSLSTransactionOpcodeSetSpaceShape                 0x1D
#define kSLSTransactionOpcodeSetSpaceOrderingWeight         0x1E
#define kSLSTransactionOpcodeSetSpaceAbsoluteLevel          0x1F
#define kSLSTransactionOpcodeSetSpaceAlpha                  0x20
#define kSLSTransactionOpcodeSetSpaceFlags                  0x21
#define kSLSTransactionOpcodeSetSpaceManagedDisplay         0x22
#define kSLSTransactionOpcodeWillSwitchSpaces               0x23
#define kSLSTransactionOpcodeDidSwitchSpaces                0x24
#define kSLSTransactionOpcodeSpaceAddWindows                0x25
#define kSLSTransactionOpcodeSpaceRemoveWindows             0x26
#define kSLSTransactionOpcodeSpaceDestroy                   0x27
#define kSLSTransactionOpcodeSpaceHide                      0x28
#define kSLSTransactionOpcodeSpaceShow                      0x29
#define kSLSTransactionOpcodeSetManagedDisplayCurrentSpace  0x2A
#define kSLSTransactionOpcodeSetManagedDisplayIsAnimating   0x2B
#define kSLSTransactionOpcodeSetSpaceReveal                 0x2C
#define kSLSTransactionOpcodeSetWindowCornerRadius          0x69
#define kSLSTransactionOpcodeSetWindowContentBlurRadius     0x86
#define kSLSTransactionOpcodeSetWindowTransform3D           0x88
#define kSLSTransactionOpcodeSetWindowTrustedForObscuring   0x8C
#define kSLSTransactionOpcodeSetWindowTouchCornerResizeRegion 0x8E

/* ========================================================================= */
/* 2. Batch Wire Types (Contiguous Memory Layouts)                           */
/* ========================================================================= */

#pragma pack(push, 4)

typedef struct {
    uint32_t wid;
    uint32_t flags;
    int32_t  reserved;
    double   a, b, c, d, tx, ty; /* 48-byte CGAffineTransform */
} SLSTransactionWireWindowTransform;

typedef struct {
    uint32_t wid;
    float    alpha;
} SLSTransactionWireWindowAlpha;

typedef struct {
    uint32_t wid;
    int32_t  mode;   /* 1 = Above, -1 = Below, 0 = Out */
    uint32_t relWid; /* 0 = level top/bottom, >0 = relative to target window */
} SLSTransactionWireOrderWindow;

typedef struct {
    uint32_t wid;
    double   originX;
    double   originY;
    double   width;
    double   height;
} SLSTransactionWireWindowLockedBounds;

typedef struct {
    uint32_t wid;
} SLSTransactionWireClearWindowLockedBounds;

typedef struct {
    uint32_t wid;
    int32_t  level;
} SLSTransactionWireWindowSystemLevel;

typedef struct {
    uint32_t wid;
    double   deltaX;
    double   deltaY;
} SLSTransactionWireMoveWindowWithGroup;

typedef struct {
    uint64_t spaceID;
    uint32_t type;
    double   a, b, c, d, tx, ty;
} SLSTransactionWireSpaceTransform;

typedef struct {
    uint64_t spaceID;
    float    alpha;
} SLSTransactionWireSpaceAlpha;

typedef struct {
    uint8_t  displayUUID[16];
    uint64_t spaceID;
} SLSTransactionWireManagedDisplayCurrentSpace;

typedef struct {
    uint8_t  displayUUID[16];
    uint8_t  isAnimating;
} SLSTransactionWireManagedDisplayIsAnimating;

typedef struct {
    uint32_t wid;
    uint32_t isTrusted;
} SLSTransactionWireWindowTrustedForObscuring;

typedef struct {
    uint32_t wid;
    CFTypeRef _Nullable region;
} SLSTransactionWireWindowTouchCornerResizeRegion;

typedef struct {
    uint32_t wid;
    double   radius;
} SLSTransactionWireWindowCornerRadius;

typedef struct {
    uint32_t wid;
    double   radius;
} SLSTransactionWireWindowContentBlurRadius;

typedef struct {
    uint32_t wid;
    float    brightness;
} SLSTransactionWireWindowBrightness;

typedef struct {
    uint32_t wid;
    double   m[16]; /* 128-byte 4x4 transform matrix (CATransform3D) */
} SLSTransactionWireWindowTransform3D;

typedef struct {
    uint32_t wid;
    double   topLeft;
    double   topRight;
    double   bottomLeft;
    double   bottomRight;
} SLSTransactionWireWindowCornerRadii;

typedef struct {
    uint32_t wid;
    float    width;
    float    r, g, b, a;
} SLSTransactionWireWindowBorder;

typedef struct {
    uint32_t wid;
    int32_t  subLevel;
} SLSTransactionWireWindowSubLevel;

typedef struct {
    uint64_t spaceID;
} SLSTransactionWireSpaceDestroy;

typedef struct {
    uint64_t spaceID;
} SLSTransactionWireSpaceHide;

typedef struct {
    uint64_t spaceID;
} SLSTransactionWireSpaceShow;

#pragma pack(pop)

/* ========================================================================= */
/* 3. SkyLight SLSTransaction C Function Declarations                        */
/* ========================================================================= */

CFTypeRef _Nullable SLSTransactionCreate(int32_t cid);
CGError             SLSTransactionCommit(CFTypeRef _Nonnull transaction, int32_t synchronous);
CGError             SLSTransactionCommitUsingMethod(CFTypeRef _Nonnull transaction, uint32_t method);
CFTypeRef _Nullable SLSTransactionGetFencingContext(CFTypeRef _Nonnull transaction);

/* Window Mutations */
CGError SLSTransactionSetWindowTransform(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    uint32_t flags,
    int32_t reserved,
    const CGAffineTransform * _Nonnull transform
);

CGError SLSTransactionSetWindowLockedBounds(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    CGRect bounds
);

CGError SLSTransactionClearWindowLockedBounds(
    CFTypeRef _Nonnull transaction,
    uint32_t wid
);

CGError SLSTransactionOrderWindow(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    int32_t mode,
    uint32_t relWid
);

CGError SLSTransactionSetWindowAlpha(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    float alpha
);

CGError SLSTransactionSetWindowSystemAlpha(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    float alpha
);

CGError SLSTransactionSetWindowSystemLevel(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    int32_t level
);

CGError SLSTransactionMoveWindowWithGroup(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    CGPoint delta
);

void SLSTransactionMoveWindowsToManagedSpace(
    CFTypeRef _Nonnull transaction,
    CFArrayRef _Nonnull windowIDs,
    uint64_t spaceID
);

/* Space & Display Mutations */
void SLSTransactionSetSpaceTransform(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID,
    uint32_t type,
    const CGAffineTransform * _Nonnull transform
);

void SLSTransactionSetSpaceAlpha(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID,
    float alpha
);

void SLSTransactionSetManagedDisplayCurrentSpace(
    CFTypeRef _Nonnull transaction,
    CFStringRef _Nonnull displayUUID,
    uint64_t spaceID
);

void SLSTransactionSetManagedDisplayIsAnimating(
    CFTypeRef _Nonnull transaction,
    CFStringRef _Nonnull displayUUID,
    Boolean isAnimating
);

void SLSTransactionWillSwitchSpaces(
    CFTypeRef _Nonnull transaction,
    CFArrayRef _Nonnull spaceList
);

CGError SLSTransactionSetSpaceShape(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID,
    CFTypeRef _Nonnull shapeRegion
);

CGError SLSTransactionSetSpaceOrderingWeight(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID,
    float weight
);

CGError SLSTransactionSetSpaceAbsoluteLevel(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID,
    int32_t level
);

CGError SLSTransactionSetSpaceReveal(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID,
    uint32_t flags
);

void SLSTransactionSetWindowTrustedForObscuring(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    Boolean isTrusted
);

void SLSTransactionSetWindowTouchCornerResizeRegion(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    CFTypeRef _Nonnull region
);

void SLSTransactionSetWindowTransform3D(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    const void * _Nonnull transform3D
);

void SLSTransactionSetWindowCornerRadius(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    double radius
);

void SLSTransactionSetWindowContentBlurRadius(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    double radius
);

void SLSTransactionSetWindowBrightness(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    float brightness
);

CGError SLSTransactionSetWindowSubLevel(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    int32_t subLevel
);

CGError SLSTransactionSetWindowCornerRadii(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    double topLeft,
    double topRight,
    double bottomLeft,
    double bottomRight
);

CGError SLSTransactionSetWindowBorder(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    float width,
    float r,
    float g,
    float b,
    float a
);

CGError SLSTransactionSetWindowShadowProperties(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    const void * _Nonnull shadowProperties
);

CGError SLSTransactionSetWindowBackdropFilter(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    CFStringRef _Nonnull filterName,
    double radius
);

CGError SLSTransactionSetWindowShape(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    float offsetX,
    float offsetY,
    CFTypeRef _Nonnull shapeRegion
);

CGError SLSTransactionOrderWindowGroup(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    int32_t mode,
    uint32_t relWid
);

CGError SLSTransactionAddWindowToSpace(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    uint64_t spaceID
);

CGError SLSTransactionRemoveWindowFromSpace(
    CFTypeRef _Nonnull transaction,
    uint32_t wid,
    uint64_t spaceID
);

CGError SLSTransactionBatchReassociateWindowsToSpace(
    CFTypeRef _Nonnull transaction,
    CFArrayRef _Nonnull windows,
    uint64_t spaceID
);

CGError SLSTransactionDestroySpace(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID
);

CGError SLSTransactionHideSpace(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID
);

CGError SLSTransactionShowSpace(
    CFTypeRef _Nonnull transaction,
    uint64_t spaceID
);

CGError SLSTransactionDidSwitchSpaces(
    CFTypeRef _Nonnull transaction,
    CFArrayRef _Nonnull spaceList
);

#if defined(__clang__)
#pragma clang diagnostic pop
#endif

#ifdef __cplusplus
}
#endif

#endif /* OMNI_BRIDGE_SKYLIGHT_TRANSACTIONS_H */
