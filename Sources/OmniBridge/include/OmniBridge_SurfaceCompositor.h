#ifndef OMNIBRIDGE_SURFACE_COMPOSITOR_H
#define OMNIBRIDGE_SURFACE_COMPOSITOR_H

#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOSurface/IOSurface.h>
#include <QuartzCore/QuartzCore.h>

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

/* ========================================================================= */
/* 2. CARenderServer Core SPIs (QuartzCore private)                         */
/* ========================================================================= */

/**
 * Resolves the master Mach send right for com.apple.CARenderServer.
 */
mach_port_t _CARenderServerGetServerPort(void);
mach_port_t CARenderServerGetServerPort(void);

/**
 * Returns the active render server communication port.
 */
mach_port_t _CARenderServerGetPort(void);
mach_port_t CARenderServerGetPort(void);

/**
 * Resolves the client-side reply Mach receive right.
 */
mach_port_t _CARenderServerGetClientPort(void);
mach_port_t CARenderServerGetClientPort(void);

/**
 * Obtains the PID associated with the render client connection.
 */
pid_t _CARenderServerGetClientProcessId(void);
pid_t CARenderServerGetClientProcessId(void);

/**
 * Returns the maximum GPU surface dimensions supported (e.g. 16384x16384).
 */
CGSize _CARenderServerGetMaxRenderableIOSurfaceSize(void);
CGSize CARenderServerGetMaxRenderableIOSurfaceSize(void);

/**
 * Returns required byte alignment for shared memory command buffers (e.g. 64B).
 */
size_t _CARenderServerGetNeededAlignment(void);
size_t CARenderServerGetNeededAlignment(void);

/**
 * Triggers explicit display composition pass for display ID.
 */
void _CARenderServerRenderDisplay(uint32_t displayId, void * _Nullable context);
void CARenderServerRenderDisplay(uint32_t displayId, void * _Nullable context);

/**
 * Captures display directly from render server framebuffers.
 */
CGImageRef _Nullable _CARenderServerCaptureDisplay(uint32_t displayId, ...);
CGImageRef _Nullable CARenderServerCaptureDisplay(uint32_t displayId, ...);

/**
 * Captures specific remote layer from server scene graph.
 */
CGImageRef _Nullable _CARenderServerCaptureLayer(uint32_t contextId, uint64_t layerId);
CGImageRef _Nullable CARenderServerCaptureLayer(uint32_t contextId, uint64_t layerId);

/**
 * Queries whether the render server event loop is active.
 */
bool _CARenderServerIsRunning(void);
bool CARenderServerIsRunning(void);

/* ========================================================================= */
/* 3. CAContext Client-Server Contracting & Cross-Process Hosting            */
/* ========================================================================= */

/**
 * Resolves server-side context instance by 32-bit CAContextID.
 */
void* _Nullable _CARenderContextById(CAContextID contextId);

/**
 * Instantiates a new server-side context record.
 */
void* _Nullable _CARenderContextNew(CFDictionaryRef _Nullable options);

/**
 * Resolves audit token associated with client context.
 */
audit_token_t* _Nullable _CARenderContextGetAuditToken(void * _Nonnull context);

/**
 * Resolves host context ID for embedded layer trees.
 */
CAContextID _CARenderContextGetHostContextId(void * _Nonnull context);

/**
 * Resolves root display context ID.
 */
CAContextID _CARenderContextGetRootContextId(void * _Nonnull context);

/**
 * Maps remote context ID into local compositor node identifier.
 */
CAContextID _CARenderSerializeRemoteToLocalContextId(CAContextID remoteContextId);

/**
 * Adds context to composition update pass.
 */
void _CARenderUpdateAddContext3(void * _Nonnull update, void * _Nonnull context, void * _Nullable transform);

/* ========================================================================= */
/* 4. IOSurface GPU Shared Memory Texture Binding                            */
/* ========================================================================= */

/**
 * Direct OpenGL/Metal texture binding from foreign IOSurfaceRef.
 */
void _slglsTexImageIOSurface2D(
    uint32_t target,
    uint32_t internalFormat,
    uint32_t width,
    uint32_t height,
    uint32_t format,
    uint32_t type,
    IOSurfaceRef _Nonnull surface,
    uint32_t plane
);

void slglsTexImageIOSurface2D(
    uint32_t target,
    uint32_t internalFormat,
    uint32_t width,
    uint32_t height,
    uint32_t format,
    uint32_t type,
    IOSurfaceRef _Nonnull surface,
    uint32_t plane
);

/* ========================================================================= */
/* 5. SkyLight Surface Lifecycle SPIs                                        */
/* ========================================================================= */

/* Surface Creation & Destruction */
CGError SLSAddSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID * _Nonnull outSurfaceID);
CGError _SLSAddSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID * _Nonnull outSurfaceID);

CGError SLSBindSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);
CGError _SLSBindSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);

CGError SLSRemoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);
CGError _SLSRemoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);

CGError SLSRemoveAllSurfaces(CGSConnectionID cid, CGSWindowID wid);
CGError _SLSRemoveAllSurfaces(CGSConnectionID cid, CGSWindowID wid);

/* Surface Geometry & Ordering */
CGError SLSSetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGRect bounds);
CGError _SLSSetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGRect bounds);

CGError SLSGetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGRect * _Nonnull outBounds);
CGError _SLSGetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGRect * _Nonnull outBounds);

CGError SLSOrderSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, int32_t mode, CGSSurfaceID relSurfaceID);
CGError _SLSOrderSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, int32_t mode, CGSSurfaceID relSurfaceID);

CGError SLSMoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGPoint origin);
CGError _SLSMoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGPoint origin);

/* Buffer Flush & Synchronization */
CGError SLSFlushSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags);
CGError _SLSFlushSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags);

CGError SLSFlushSurfaceWithOptions(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags, CFDictionaryRef _Nullable options);
CGError _SLSFlushSurfaceWithOptions(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags, CFDictionaryRef _Nullable options);

CGError SLSFlushSurfaceWithOptionsAndIndex(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags, uint32_t bufferIndex);
CGError _SLSFlushSurfaceWithOptionsAndIndex(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags, uint32_t bufferIndex);

uint32_t SLSGetSurfaceFrontBufferID(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);
uint32_t _SLSGetSurfaceFrontBufferID(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);

/* Appearance & Backing Options */
CGError SLSSetSurfaceOpacity(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, float opacity);
CGError _SLSSetSurfaceOpacity(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, float opacity);

CGError SLSSetSurfaceResolution(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, double scale);
CGError _SLSSetSurfaceResolution(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, double scale);

CGError SLSSetSurfaceColorSpace(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGColorSpaceRef _Nonnull colorSpace);
CGError _SLSSetSurfaceColorSpace(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGColorSpaceRef _Nonnull colorSpace);

CGError SLSSetSurfaceBackgroundBlur(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, double blurRadius);
CGError _SLSSetSurfaceBackgroundBlur(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, double blurRadius);

CGError SLSSetSurfaceLayerBackingOptions(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t options);
CGError _SLSSetSurfaceLayerBackingOptions(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t options);

/* ========================================================================= */
/* 6. High-Level OmniBridge Wrappers (Resilient dynamic symbol callers)       */
/* ========================================================================= */

CGError  OmniBridge_AddSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID * _Nonnull outSurfaceID);
CGError  OmniBridge_BindSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);
CGError  OmniBridge_RemoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);
CGError  OmniBridge_RemoveAllSurfaces(CGSConnectionID cid, CGSWindowID wid);
CGError  OmniBridge_SetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGRect bounds);
CGError  OmniBridge_GetSurfaceBounds(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGRect * _Nonnull outBounds);
CGError  OmniBridge_OrderSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, int32_t mode, CGSSurfaceID relSurfaceID);
CGError  OmniBridge_MoveSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, CGPoint origin);
CGError  OmniBridge_FlushSurface(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags);
CGError  OmniBridge_FlushSurfaceWithOptions(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, uint32_t flags, CFDictionaryRef _Nullable options);
uint32_t OmniBridge_GetSurfaceFrontBufferID(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID);
CGError  OmniBridge_SetSurfaceOpacity(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, float opacity);
CGError  OmniBridge_SetSurfaceResolution(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, double scale);
CGError  OmniBridge_SetSurfaceBackgroundBlur(CGSConnectionID cid, CGSWindowID wid, CGSSurfaceID surfaceID, double blurRadius);

mach_port_t OmniBridge_CARenderServerGetServerPort(void);
bool        OmniBridge_CARenderServerIsRunning(void);

#if defined(__clang__)
#pragma clang diagnostic pop
#endif

#ifdef __cplusplus
}
#endif

#endif /* OMNIBRIDGE_SURFACE_COMPOSITOR_H */
