// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 BarutSRB — https://github.com/BarutSRB/OmniWM

#ifndef OMNI_BRIDGE_WINDOW_MANAGER_H
#define OMNI_BRIDGE_WINDOW_MANAGER_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include "OmniBridge_WindowManagement.h"

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-extension"
#pragma clang diagnostic ignored "-Wc23-extensions"
#pragma clang diagnostic ignored "-Wunused-function"
#endif

#if defined(__OBJC__)
#import <Foundation/Foundation.h>
#else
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

#ifdef __cplusplus
}
#endif

/* ========================================================================= */
/* Objective-C Protocols and Interfaces                                       */
/* ========================================================================= */

#if defined(__OBJC__)

/* ========================================================================= */
/* WindowManager.AgentXPCProxyServerInterface                                 */
/* Exported by com.apple.windowmanager.server (52 Discrete Methods)          */
/* ========================================================================= */

@protocol AgentXPCProxyServerInterface <NSObject>

// Window Activation & Spatial Movement
- (void)xpcActivateWindowWithWindow:(uint32_t)wid completion:(void (^)(BOOL success))completion;
- (void)xpcAddWindowsToSpaceWithWindowIDs:(NSArray<NSNumber *> *)wids spaceID:(uint64_t)spaceID completion:(void (^)(BOOL success))completion;
- (void)xpcAssignWindows:(NSArray<NSNumber *> *)wids toSpaces:(NSArray<NSNumber *> *)spaces removingFrom:(uint32_t)flags fence:(nullable id)fence completion:(void (^)(BOOL success))completion;

// Desktop Peek & Reveal
- (void)xpcBeginDesktopPeekMonitor:(id)monitorID completion:(void (^)(BOOL success))completion;
- (void)xpcEndDesktopPeekMonitor:(id)monitorID completion:(void (^)(BOOL success))completion;
- (void)xpcRevealWindowFromShowDesktop:(id)token windowID:(uint32_t)wid completion:(void (^)(BOOL success))completion;

// Draggable Overlay Sessions
- (void)xpcBeginDraggableOverlaySession:(id)sessionID target:(id)target overlayWindowID:(uint32_t)wid contentInsets:(NSEdgeInsets)insets completion:(void (^)(BOOL success))completion;
- (void)xpcEndDraggableOverlaySession:(id)sessionID completion:(void (^)(BOOL success))completion;
- (void)xpcGetExpectedFrameForTarget:(id)target overlaySize:(CGSize)size contentInsets:(NSEdgeInsets)insets completion:(void (^)(CGRect frame))completion;

// Expose & Mission Control Coordination
- (void)xpcBeginExposeCoordinator:(id)coordID completion:(void (^)(BOOL success))completion;
- (void)xpcEndExposeCoordinator:(id)coordID completion:(void (^)(BOOL success))completion;
- (void)xpcExposeCoordinator:(id)coordID toggleExposeMode:(id)mode transition:(id)transition completion:(void (^)(BOOL success))completion;
- (void)xpcExposeCoordinator:(id)coordID toggleExposeMode:(id)mode transition:(id)transition shownBy:(id)shownBy completion:(void (^)(BOOL success))completion;
- (void)xpcSetSpaceChangeDeltasEnabledWithExposeCoordinator:(id)coordID enabled:(BOOL)enabled completion:(void (^)(BOOL success))completion;

// Window Picking Modes
- (void)xpcBeginWindowPickingModeWithSelectedWindow:(uint32_t)wid completion:(void (^)(BOOL success))completion;
- (void)xpcEndWindowPickingModeWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcBeginWindowPickingSessionWithConfiguration:(id)config completion:(void (^)(BOOL success))completion;
- (void)xpcEndWindowPickingSessionWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcHighlightWindowForPicking:(uint32_t)wid completion:(void (^)(BOOL success))completion;
- (void)xpcGetCurrentWindowPickingOrderedWindowsPerSpaceWithCompletion:(void (^)(NSDictionary *windows))completion;
- (void)xpcUpdateWindowPickingSessionClientInfo:(id)info completion:(void (^)(BOOL success))completion;

// Windowing Mode & Stage Manager
- (void)xpcBeginWindowingModeMonitor:(id)monitorID completion:(void (^)(BOOL success))completion;
- (void)xpcEndWindowingModeMonitor:(id)monitorID completion:(void (^)(BOOL success))completion;
- (void)xpcSetStageManagerEnabled:(BOOL)enabled completion:(void (^)(BOOL success))completion;

// Remote Transitions & Space Swaps
- (void)xpcRequestRemoteTransitionCoordinationWithTransitionType:(id)type completion:(void (^)(BOOL success))completion;
- (void)xpcInitializeRemoteTransitionInWithFinalLayoutState:(id)state windowAnimations:(id)wAnims displayAnimations:(id)dAnims options:(uint8_t)opts startingAt:(double)timestamp completion:(void (^)(BOOL success))completion;
- (void)xpcInitializeRemoteTransitionCoordinationOutWithInitialLayoutState:(id)state windowAnimations:(id)wAnims displayAnimations:(id)dAnims options:(uint8_t)opts startingAt:(double)timestamp completion:(void (^)(BOOL success))completion;
- (void)xpcUpdateRemoteTransitionInTo:(double)progress completion:(void (^)(BOOL success))completion;
- (void)xpcUpdateRemoteTransitionOutTo:(double)progress completion:(void (^)(BOOL success))completion;
- (void)xpcFinalizeRemoteTransitionInCompletion:(void (^)(BOOL success))completion;
- (void)xpcFinalizeRemoteTransitionOutWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcCancelRemoteTransitionInCompletion:(void (^)(BOOL success))completion;
- (void)xpcCancelRemoteTransitionOutWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcReleaseRemoteTransitionCoordinationWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcPerformWindowSwapFadeFromWindow:(uint32_t)fromWID toWindow:(uint32_t)toWID frameSpring:(id)fSpring alphaSpring:(id)aSpring completion:(void (^)(BOOL success))completion;

// Space Management
- (void)xpcCreateManagedSpaceWithDisplayUUID:(nullable NSString *)displayUUID completion:(void (^)(uint64_t spaceID))completion;
- (void)xpcDestroySpaceWithSpace:(uint64_t)spaceID completion:(void (^)(BOOL success))completion;
- (void)xpcProvideVisibilityHintForSpace:(uint64_t)spaceID completion:(void (^)(BOOL success))completion;
- (void)xpcUpdateFullscreenSpaceNames:(id)names completion:(void (^)(BOOL success))completion;

// Layout Control & Invalidation
- (void)xpcRequestLayoutControlWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcReleaseLayoutControlWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcRequestLayoutStateWithCompletion:(void (^)(id layoutState))completion;
- (void)xpcCommitPendingUpdatesWithCompletion:(void (^)(BOOL success))completion;
- (void)xpcDiagnose:(void (^)(NSDictionary *diagnosticInfo))completion;

// Assertions
- (void)xpcTakeExposeDisableAssertion:(id)assertionID completion:(void (^)(BOOL success))completion;
- (void)xpcReleaseExposeDisableAssertion:(id)assertionID completion:(void (^)(BOOL success))completion;
- (void)xpcTakeSystemGestureDisableAssertion:(id)assertionID completion:(void (^)(BOOL success))completion;
- (void)xpcReleaseSystemGestureDisableAssertion:(id)assertionID completion:(void (^)(BOOL success))completion;
- (void)xpcTakeModalRevealAssertion:(id)assertionID withInclusions:(id)inclusions animated:(BOOL)animated completion:(void (^)(BOOL success))completion;
- (void)xpcReleaseModalRevealAssertion:(id)assertionID completion:(void (^)(BOOL success))completion;

// Dock & Shell Coordination
- (void)xpcSetDockInfo:(uint32_t)displayID currentInset:(double)cInset maximumInset:(double)mInset orientation:(uint32_t)orientation completion:(void (^)(BOOL success))completion;

// Native Window Tiling (macOS 15)
- (void)xpcTileWindow:(id)request completion:(void (^)(BOOL success))completion;

@end

/* ========================================================================= */
/* WindowManager.AgentXPCProxyClientInterface                                 */
/* Exported by Dock.app for push notifications (12 Callbacks)                 */
/* ========================================================================= */

@protocol AgentXPCProxyClientInterface <NSObject>

- (void)assertionsDidCancelWithIDs:(NSArray<id> *)ids;
- (void)currentDockWindowIDs:(void (^)(NSArray<NSNumber *> *windowIDs))reply;
- (void)desktopPeekMonitorStateDidChange:(id)state;
- (void)didCancelWindowPickingMode;
- (void)didEndWindowPickingModeWithSelectedWindow:(uint32_t)wid;
- (void)draggableOverlaySessionTargetDidClose:(id)target;
- (void)exposeModeDidChange:(id)mode;
- (void)minimumDockRevealAmountDidChange:(double)amount;
- (void)spacesDidChange:(NSArray<id> *)spaces;
- (void)spacesDidChangeOrder;
- (void)windowPickingSessionDidUpdateWithOrderedWindows:(NSArray<id> *)windows;
- (void)windowingModeStateDidChange:(id)state;

@end

/* ========================================================================= */
/* macOS 15 Native Window Tiling Runtime Notes                               */
/* ========================================================================= */

/**
 * In WindowManager.framework (macOS 15+):
 * - Native tiling requests over XPC are transported via the internal Swift class:
 *     WindowManager.WindowManagerXPCTilingPositionRequest
 *   which conforms to NSSecureCoding and is accepted by:
 *     -[AgentXPCProxyServerInterface xpcTileWindow:completion:]
 * - Because this class is defined in Swift without an un-prefixed @objc symbol name,
 *   its Objective-C runtime name is "WindowManager.WindowManagerXPCTilingPositionRequest"
 *   and no static Mach-O symbol "_OBJC_CLASS_$_WindowManager..." is exported.
 * - Dynamic resolution:
 *     Class xpcRequestCls = NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest");
 * - WindowManager.WindowManager is an internal Swift actor/class inheriting from
 *   _TtCs12_SwiftObject with zero exposed Objective-C class or instance methods.
 *   Synchronous window management is coordinated via AgentXPCProxyServerInterface
 *   or restricted SkyLight transaction primitives (SLSTransactionSetWindowLockedBounds).
 */

#endif /* defined(__OBJC__) */

NS_ASSUME_NONNULL_END

#if defined(__clang__)
#pragma clang diagnostic pop
#endif

#endif /* OMNI_BRIDGE_WINDOW_MANAGER_H */
