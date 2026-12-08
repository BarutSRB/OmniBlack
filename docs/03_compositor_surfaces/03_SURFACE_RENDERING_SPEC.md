# Compositor Responsibility 7: Surface Rendering, CARenderServer & IOSurface GPU Pipeline

**Subsystems**: `QuartzCore.framework`, `IOSurface.framework`, `WindowServer` Metal Compositor  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

Surface rendering in macOS decouples client-side draw operations from display server raster presentation. Instead of transmitting pixel buffers across Mach IPC channels, macOS utilizes unified memory architecture (UMA) on Apple Silicon:
1. Application clients allocate zero-copy **`IOSurface`** buffers mapped directly into CPU and GPU address spaces.
2. Drawing is encoded into command buffers and committed to `WindowServer` via the private **`CARenderServer`** protocol.
3. WindowServer binds client `IOSurface` allocations as native Metal textures via `_slglsTexImageIOSurface2D` and composites them into the display scanout framebuffer with zero memory copying.

This specification details:
- The private `CARenderServer` protocol architecture and C SPI catalog.
- Low-level surface management SPIs (`SLSAddSurface`, `SLSBindSurface`, `SLSSetSurfaceBounds`, `SLSFlushSurfaceWithOptions`).
- The 5-stage buffer lifecycle state machine.
- Apple Silicon unified memory zero-copy mechanics and Metal texture binding.
- Hardware cross-process GPU synchronization via `IOSurfaceSharedEvent` and `CAFenceHandle`.

---

## 2. The Private CARenderServer Architecture

`CARenderServer` is the privileged display rendering engine hosted inside `WindowServer` (PID 621), publishing endpoint `com.apple.CARenderServer`.

```
Client Process (AppKit / SwiftUI / WebKit / Metal)
       │
       ├─► Allocates IOSurface (kCVPixelFormatType_32BGRA, 2560 x 1600)
       ├─► Locks surface via IOSurfaceLock(surface, 0, &seed)
       ├─► Encodes drawing commands (CoreGraphics / Metal Render Command Encoder)
       ├─► Unlocks surface via IOSurfaceUnlock(surface, 0, &seed)
       │
       ▼ [CATransaction commit] / Mach Message
+---------------------------------------------------------------------------------------------------+
| Mach IPC Transport (com.apple.CARenderServer, Routine 40004 / 40005)                             |
+---------------------------------------------------------------------------------------------------+
       │
       ▼
WindowServer (CARenderServer Daemon)
       │
       ├─► Validates Mach message audit trailer
       ├─► Extracts 32-bit IOSurface ID: IOSurfaceLookup(surfaceID)
       ├─► Zero-Copy Texture Binding: _slglsTexImageIOSurface2D / MTLTextureDescriptor
       ├─► Evaluates composition pass: transforms, corner radii, backdrop blur
       ├─► Encodes Metal compute / render commands into MTLCommandBuffer
       └─► Commits to Apple Silicon Display Controller hardware queue
```

### 2.1 Authoritative C SPI Catalog (`QuartzCore.framework`)

Introspection of `/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore` reveals the following low-level symbols:

| Symbol Name | Dyld Cache Address | Signature | Function / Role |
|---|---|---|---|
| `_CARenderServerGetServerPort` | `0x183712358` | `mach_port_t (void)` | Resolves master Mach send right for `com.apple.CARenderServer`. |
| `_CARenderServerGetPort` | `0x1837b95c8` | `mach_port_t (void)` | Returns the active render server communication port. |
| `_CARenderServerGetClientPort` | `0x18394b6c8` | `mach_port_t (void)` | Resolves client-side reply Mach receive right. |
| `_CARenderServerGetClientProcessId` | `0x18394b8d0` | `pid_t (void)` | Obtains PID associated with render client connection. |
| `_CARenderServerGetMaxRenderableIOSurfaceSize`| `0x18394b400`| `CGSize (void)` | Returns maximum surface size supported (16384 x 16384). |
| `_CARenderServerGetNeededAlignment` | `0x1837130d0` | `size_t (void)` | Returns memory byte alignment requirement (64 bytes). |
| `_CARenderServerRenderDisplay` | `0x18394d0e4` | `void (uint32_t did, void *ctx)` | Triggers explicit display composition pass for display ID. |
| `_CARenderServerCaptureDisplay` | `0x18394d348` | `CGImageRef (uint32_t did, ...)` | Hardware display capture directly from render server framebuffers. |
| `_CARenderServerCaptureLayer` | `0x18394d238` | `CGImageRef (uint32_t ctxId, uint64_t layerId)` | Captures specific remote layer from server scene graph. |
| `_CARenderServerIsRunning` | `0x18394dc98` | `bool (void)` | Queries whether render server event loop is active. |

---

## 3. SkyLight Low-Level Surface Management SPIs

In addition to layer-backed `CAContext` rendering, `SkyLight.framework` provides raw surface primitives for direct backing store manipulation:

```c
// --- Surface Allocation & Hierarchy Binding ---
CGError SLSAddSurface(int32_t cid, uint32_t wid, uint32_t *outSurfaceID);
CGError SLSBindSurface(int32_t cid, uint32_t wid, uint32_t surfaceID);
CGError SLSRemoveSurface(int32_t cid, uint32_t wid, uint32_t surfaceID);
CGError SLSRemoveAllSurfaces(int32_t cid, uint32_t wid);

// --- Geometry & Local Stacking ---
CGError SLSSetSurfaceBounds(int32_t cid, uint32_t wid, uint32_t surfaceID, CGRect bounds);
CGError SLSGetSurfaceBounds(int32_t cid, uint32_t wid, uint32_t surfaceID, CGRect *outBounds);
CGError SLSOrderSurface(int32_t cid, uint32_t wid, uint32_t surfaceID, int32_t mode, uint32_t relSurfaceID);
CGError SLSMoveSurface(int32_t cid, uint32_t wid, uint32_t surfaceID, CGPoint origin);

// --- Synchronization & Presentation ---
CGError SLSFlushSurface(int32_t cid, uint32_t wid, uint32_t surfaceID, uint32_t flags);
CGError SLSFlushSurfaceWithOptions(int32_t cid, uint32_t wid, uint32_t surfaceID, uint32_t flags, CFDictionaryRef options);
CGError SLSFlushSurfaceWithOptionsAndIndex(int32_t cid, uint32_t wid, uint32_t surfaceID, uint32_t flags, uint32_t bufferIndex);
uint32_t SLSGetSurfaceFrontBufferID(int32_t cid, uint32_t wid, uint32_t surfaceID);

// --- Materials & Shading Modifiers ---
CGError SLSSetSurfaceOpacity(int32_t cid, uint32_t wid, uint32_t surfaceID, float opacity);
CGError SLSSetSurfaceResolution(int32_t cid, uint32_t wid, uint32_t surfaceID, double scale);
CGError SLSSetSurfaceColorSpace(int32_t cid, uint32_t wid, uint32_t surfaceID, CGColorSpaceRef colorSpace);
CGError SLSSetSurfaceBackgroundBlur(int32_t cid, uint32_t wid, uint32_t surfaceID, double blurRadius);
```

---

## 4. The 5-Stage Buffer Lifecycle State Machine

CoreAnimation backing stores (`CABackingStore`) and `CAMetalLayer` manage multi-buffered swap chains using `IOSurface`:

```
+---------------------------------------------------------------------------------------------------+
|                                Buffer Lifecycle State Machine                                     |
+---------------------------------------------------------------------------------------------------+
|                                                                                                   |
|    [ 1. FREE / VOLATILE ]                                                                         |
|            │                                                                                      |
|            ├─► CABackingStoreBeginUpdate(store, &region)                                          |
|            │   - Checks volatility: CABackingStoreSetVolatile(store, 0)                           |
|            │   - If size changed: reallocates new IOSurface backing plane                         |
|            ▼                                                                                      |
|    [ 2. LOCKED / CLIENT_WRITING ]                                                                 |
|            │                                                                                      |
|            ├─► Client CPU/GPU drawing (CoreGraphics context or Metal render pass)                |
|            ├─► Inserts GPU fence / completion signal (MTLEvent / IOSurfaceSharedEvent)            |
|            ├─► CABackingStoreEndUpdate(store)                                                     |
|            ▼                                                                                      |
|    [ 3. QUEUED / PENDING_COMMIT ]                                                                 |
|            │                                                                                      |
|            ├─► [CATransaction commit] sends surface ID + commit seed to WindowServer              |
|            ├─► WindowServer receives transaction: advances CARenderContext commit seed             |
|            ▼                                                                                      |
|    [ 4. SERVER_READING / COMPOSITING ]                                                            |
|            │                                                                                      |
|            ├─► Metal compositor binds IOSurface texture (_slglsTexImageIOSurface2D)               |
|            ├─► GPU executes compositing shader pass (alpha blend, corner radius, backdrop blur)   |
|            ├─► Awaits hardware VBlank interrupt                                                   |
|            ▼                                                                                      |
|    [ 5. SCANOUT_ACTIVE ]                                                                          |
|            │                                                                                      |
|            ├─► Framebuffer scanout presents frame directly to display panel                       |
|            ├─► Once display scanout finishes: buffer marked available for next draw pass          |
|            ▼                                                                                      |
|    [ Return to 1. FREE / VOLATILE ]                                                               |
|                                                                                                   |
+---------------------------------------------------------------------------------------------------+
```

---

## 5. IOSurface Unified Memory Zero-Copy GPU Handoff

On Apple Silicon (M1/M2/M3/M4/M5 architecture), CPU cores, GPU execution units, and the Display Engine share a unified memory controller.

### 5.1 Zero-Copy Mechanics
1. **Physical Page Mapping**: When an `IOSurface` is created via `IOSurfaceCreate(dict)`, the kernel maps the physical RAM pages into the client process’s virtual memory space.
2. **IPC Descriptor Pass**: When the client registers the surface with WindowServer, only the 32-bit `IOSurfaceID` (or Mach port right) is transmitted.
3. **Server-Side Import**: WindowServer looks up the ID via `IOSurfaceLookup(surfaceID)`. The kernel maps the **exact same physical RAM pages** into WindowServer’s address space. Zero bytes of pixel data are copied over Mach IPC.

### 5.2 Metal Texture Binding (`_slglsTexImageIOSurface2D`)
Inside WindowServer, the `IOSurfaceRef` is wrapped directly into a Metal texture:

```objc
MTLTextureDescriptor *descriptor = [MTLTextureDescriptor 
    texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
    width:surfaceWidth 
    height:surfaceHeight 
    mipmapped:NO];

descriptor.storageMode = MTLStorageModeShared;
descriptor.usage = MTLTextureUsageShaderRead;

// Zero-copy texture allocation directly from client IOSurface backing memory
id<MTLTexture> compositorTexture = [metalDevice newTextureWithDescriptor:descriptor
                                                              iosurface:clientSurface
                                                                  plane:0];
```

The resulting `compositorTexture` points directly to the client's unified memory buffer. WindowServer binds this texture to fragment shader argument table slot 0 and renders the transformed quad.

---

## 6. Cross-Process GPU Synchronization

To guarantee that WindowServer never reads a buffer while the client GPU is still rasterizing into it, macOS employs hardware synchronization primitives:

1. **`IOSurfaceSharedEvent` / `MTLSharedEvent`**:
   - A GPU event object mapped across process boundaries.
   - The client encodes `[commandBuffer encodeSignalEvent:sharedEvent value:commitSeed]`.
   - WindowServer encodes `[compositorCommandBuffer encodeWaitForEvent:sharedEvent value:commitSeed]` before executing its composition render pass.
   - Synchronization occurs entirely in GPU hardware without CPU interrupts or context switches.
2. **`CAFenceHandle`**:
   - Mach-port-backed synchronization primitive.
   - Client attaches a fence to its transaction: `[context addFence:fenceHandle]`.
   - WindowServer suspends presenting the scene graph until the fence port receives the client notification or a 250ms watchdog timeout expires.
