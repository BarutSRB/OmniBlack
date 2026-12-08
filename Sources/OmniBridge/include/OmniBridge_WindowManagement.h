// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 BarutSRB — https://github.com/BarutSRB/OmniWM

#ifndef OMNI_BRIDGE_WINDOW_MANAGEMENT_H
#define OMNI_BRIDGE_WINDOW_MANAGEMENT_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>

#if defined(__OBJC__)
#import <Foundation/Foundation.h>
#else
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

#if !defined(NSINTEGER_DEFINED)
#if __LP64__
typedef long NSInteger;
typedef unsigned long NSUInteger;
#else
typedef int NSInteger;
typedef unsigned int NSUInteger;
#endif
#define NSINTEGER_DEFINED 1
#endif

#endif

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-extension"
#pragma clang diagnostic ignored "-Wc23-extensions"
#pragma clang diagnostic ignored "-Wunused-function"
#endif

#if !defined(__OBJC__)
#if defined(__clang__)
#define NS_ENUM(_type, _name) _type _name; enum
#define NS_OPTIONS(_type, _name) _type _name; enum
#elif defined(__STDC_VERSION__) && __STDC_VERSION__ >= 202311L
#define NS_ENUM(_type, _name) enum _name : _type _name; enum _name : _type
#define NS_OPTIONS(_type, _name) enum _name : _type _name; enum _name : _type
#else
#define NS_ENUM(_type, _name) _type _name; enum
#define NS_OPTIONS(_type, _name) _type _name; enum
#endif
#endif

#ifndef NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_BEGIN
#endif

#ifndef NS_ASSUME_NONNULL_END
#define NS_ASSUME_NONNULL_END
#endif

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/* ========================================================================= */
/* 1. Spatial Staging Model: WMStage                                         */
/* ========================================================================= */

typedef NS_ENUM(NSUInteger, WMStageStyle) {
    WMStageStyleDefault    = 0, /* Primary on-stage workspace */
    WMStageStyleLeftStrip  = 1, /* Left-hand thumbnail strip for inactive stage piles */
    WMStageStyleRightStrip = 2  /* Right-hand thumbnail strip (when Dock is on left) */
};

/* ========================================================================= */
/* 2. Window Model Snapshotting: WMWindowPropertySnapshot._validProperties   */
/*    Exhaustive 21-Bit Property Mask from propertiesByMergingProperties:     */
/* ========================================================================= */

typedef NS_OPTIONS(uint64_t, WMWindowPropertyMask) {
    WMWindowPropertySnapshotValidFrame                     = (1ULL << 0),  /* 0x00000001: CGRect _frame */
    WMWindowPropertySnapshotValidWindowLevel               = (1ULL << 1),  /* 0x00000002: int32_t _windowLevel */
    WMWindowPropertySnapshotValidTitle                     = (1ULL << 3),  /* 0x00000008: NSString *_title */
    WMWindowPropertySnapshotValidPersistentIdentifier      = (1ULL << 4),  /* 0x00000010: NSString *_persistentIdentifier */
    WMWindowPropertySnapshotValidTypeIdentifier            = (1ULL << 6),  /* 0x00000040: NSString *_typeIdentifier */
    WMWindowPropertySnapshotValidType                      = (1ULL << 7),  /* 0x00000080: uint64_t _type */
    WMWindowPropertySnapshotValidPresentationMode          = (1ULL << 9),  /* 0x00000200: uint64_t _presentationMode */
    WMWindowPropertySnapshotValidDesktopIconRects          = (1ULL << 12), /* 0x00001000: NSArray<WMWindowDesktopIconRectInfo*>* */
    WMWindowPropertySnapshotValidShadowProperties          = (1ULL << 13), /* 0x00002000: _WMWindowShadowProperties* */
    WMWindowPropertySnapshotValidCornerRadius              = (1ULL << 14), /* 0x00004000: double _cornerRadius */
    WMWindowPropertySnapshotValidChildWindowInfos          = (1ULL << 15), /* 0x00008000: NSArray<WMWindowChildInfo*>* */
    WMWindowPropertySnapshotValidTags                      = (1ULL << 18), /* 0x00040000: NSSet<NSNumber*>* _tags */
    WMWindowPropertySnapshotValidStyleMask                 = (1ULL << 20), /* 0x00100000: uint64_t _styleMask */
    WMWindowPropertySnapshotValidExplicitCollectionBehavior = (1ULL << 22), /* 0x00400000: uint64_t _explicitCollectionBehavior */
    WMWindowPropertySnapshotValidImplicitCollectionBehavior = (1ULL << 23), /* 0x00800000: uint64_t _implicitCollectionBehavior */
    WMWindowPropertySnapshotValidUnmanagedFrame            = (1ULL << 25), /* 0x02000000: CGRect _unmanagedFrame */
    WMWindowPropertySnapshotValidDisplayChangeSeed         = (1ULL << 26), /* 0x04000000: uint64_t _displayChangeSeed */
    WMWindowPropertySnapshotValidFrameEventTime            = (1ULL << 27), /* 0x08000000: uint64_t _frameEventTime */
    WMWindowPropertySnapshotValidCGWindowID                = (1ULL << 28), /* 0x10000000: CGWindowID _windowID */
    WMWindowPropertySnapshotValidStubProcessSerialNumber   = (1ULL << 29), /* 0x20000000: CPSProcessSerNum _stubProcessSerialNumber */
    WMWindowPropertySnapshotValidBottomMargin              = (1ULL << 30)  /* 0x40000000: double _bottomMargin */
};

/* ========================================================================= */
/* 3. Transactional Wire Actions: WMWindowTransactionAction                  */
/*    Exhaustive 31-Type Action Catalog                                      */
/* ========================================================================= */

typedef NS_ENUM(NSInteger, WMWindowTransactionActionType) {
    WMWindowTransactionActionCreateWindow                  = 1,
    WMWindowTransactionActionUpdateWindow                  = 2,
    WMWindowTransactionActionDestroyWindow                 = 3,
    WMWindowTransactionActionOrderWindow                   = 4,
    WMWindowTransactionActionMiniaturizeWindows            = 5,
    WMWindowTransactionActionDeminiaturizeWindows          = 6,
    WMWindowTransactionActionHideApplication               = 7,
    WMWindowTransactionActionUnhideApplication             = 8,
    WMWindowTransactionActionStartLoginTransition          = 9,
    WMWindowTransactionActionFinishLoginTransition         = 10,
    WMWindowTransactionActionCycleWindowsForward           = 11,
    WMWindowTransactionActionCycleWindowsBackward          = 12,
    WMWindowTransactionActionReplaceWindowSetWindow        = 13,
    WMWindowTransactionActionFinishRestoration             = 14,
    WMWindowTransactionActionBeginTermination              = 15,
    WMWindowTransactionActionCancelTermination             = 16,
    WMWindowTransactionActionWillEnterFullscreen           = 17,
    WMWindowTransactionActionDidEnterFullscreen            = 18,
    WMWindowTransactionActionWillExitFullscreen            = 19,
    WMWindowTransactionActionDidExitFullscreen             = 20,
    WMWindowTransactionActionOrderAllWindowsFront          = 21,
    WMWindowTransactionActionProposeKeyWindow              = 22,
    WMWindowTransactionActionProposeMainWindow             = 23,
    WMWindowTransactionActionRemoveWindowFromUserSet       = 24,
    WMWindowTransactionActionAssignToSpaces                = 25,
    WMWindowTransactionActionClearDisplayAffinity          = 26,
    WMWindowTransactionActionRequestTilingPosition         = 27,
    WMWindowTransactionActionRestoreTilingState            = 28,
    WMWindowTransactionActionClientResizeResponse          = 29,
    WMWindowTransactionActionWindowProcessedDisplayReconfig = 30,
    WMWindowTransactionActionResetSpacesForWindows         = 31
};

/* ========================================================================= */
/* 4. Motion Physics: _WMSpringAnimationSettings Record                      */
/* ========================================================================= */

typedef struct {
    double mass;
    double stiffness;
    double damping;
    double epsilon;
    double initialVelocity;
} WMSpringAnimationSettingsRecord;

/* ========================================================================= */
/* 5. Window Shadow Physics: _WMWindowShadowProperties Record                */
/* ========================================================================= */

typedef struct {
    double activeShadowElevation;
    double activeShadowRadius;
    double activeShadowOpacity;
    double inactiveShadowElevation;
    double inactiveShadowRadius;
    double inactiveShadowOpacity;
    CGSize shadowOffset;
} WMWindowShadowPropertiesRecord;

/* ========================================================================= */
/* 6. Native Window Tiling Positions: WMWindowTilingPosition (21 Enums)       */
/* ========================================================================= */

typedef NS_ENUM(NSInteger, WMWindowTilingPosition) {
    WMWindowTilingPositionUnknown       = 0,
    WMWindowTilingPositionTop           = 1,
    WMWindowTilingPositionLeft          = 2,
    WMWindowTilingPositionBottom        = 3,
    WMWindowTilingPositionRight         = 4,
    WMWindowTilingPositionCenter        = 5,
    WMWindowTilingPositionFill          = 6,
    WMWindowTilingPositionUntile        = 7,
    WMWindowTilingPositionTopLeft       = 8,
    WMWindowTilingPositionTopRight      = 9,
    WMWindowTilingPositionBottomLeft    = 10,
    WMWindowTilingPositionBottomRight   = 11,
    WMWindowTilingPositionLeftAndRight  = 12,
    WMWindowTilingPositionRightAndLeft  = 13,
    WMWindowTilingPositionTopAndBottom  = 14,
    WMWindowTilingPositionBottomAndTop  = 15,
    WMWindowTilingPositionQuarters      = 16,
    WMWindowTilingPositionRightQuarters = 17,
    WMWindowTilingPositionLeftThreeUp   = 18,
    WMWindowTilingPositionRightThreeUp  = 19,
    WMWindowTilingPositionTopThreeUp    = 20,
    WMWindowTilingPositionBottomThreeUp = 21
};

/* Helper Functions */
const char * _Nonnull WMWindowTransactionActionTypeName(WMWindowTransactionActionType type);
const char * _Nonnull WMWindowTilingPositionName(WMWindowTilingPosition position);

#ifdef __cplusplus
}
#endif

/* ========================================================================= */
/* Objective-C Interfaces (When compiling with ObjC support)                  */
/* ========================================================================= */

#if defined(__OBJC__)

@interface WMStage : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, readonly) CGRect frame;
@property (nonatomic, readonly) CGRect safeArea;
@property (nonatomic, readonly) NSUInteger style; // WMStageStyle

- (instancetype)initWithFrame:(CGRect)frame style:(NSUInteger)style;
- (instancetype)initWithFrame:(CGRect)frame safeArea:(CGRect)safeArea style:(NSUInteger)style;
+ (BOOL)supportsSecureCoding;
@end

@interface _WMSpringAnimationSettings : NSObject <NSCopying, NSMutableCopying, NSSecureCoding>
@property (nonatomic, readonly) double mass;
@property (nonatomic, readonly) double stiffness;
@property (nonatomic, readonly) double damping;
@property (nonatomic, readonly) double epsilon;
@property (nonatomic, readonly) double initialVelocity;

- (instancetype)initWithMass:(double)mass
                   stiffness:(double)stiffness
                     damping:(double)damping
                     epsilon:(double)epsilon
             initialVelocity:(double)initialVelocity;
+ (BOOL)supportsSecureCoding;
@end

@interface _WMWindowShadowProperties : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, readonly) double activeShadowElevation;
@property (nonatomic, readonly) double activeShadowRadius;
@property (nonatomic, readonly) double activeShadowOpacity;
@property (nonatomic, readonly) double inactiveShadowElevation;
@property (nonatomic, readonly) double inactiveShadowRadius;
@property (nonatomic, readonly) double inactiveShadowOpacity;
@property (nonatomic, readonly) CGSize shadowOffset;
+ (BOOL)supportsSecureCoding;
@end

@interface _WMWindowTilingState : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, readonly) NSInteger tilingPosition; // WMWindowTilingPosition
+ (BOOL)supportsSecureCoding;
@end

@interface WMWindowTransactionAction : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, readonly) NSInteger actionType; // WMWindowTransactionActionType
@property (nonatomic, readonly, nullable) NSArray *fences;
+ (BOOL)supportsSecureCoding;
@end

#endif /* defined(__OBJC__) */

NS_ASSUME_NONNULL_END

#if defined(__clang__)
#pragma clang diagnostic pop
#endif

#endif /* OMNI_BRIDGE_WINDOW_MANAGEMENT_H */
