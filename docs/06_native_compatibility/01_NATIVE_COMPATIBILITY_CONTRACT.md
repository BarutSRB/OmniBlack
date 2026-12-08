# Compositor Responsibility 6: Native Application Compatibility Contract

**Subsystems**: `AppKit.framework`, `WindowManagement.framework`, `SkyLight.framework`, `QuartzCore.framework`  
**Target Environment**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Status**: Authoritative Clean-Room Architectural Specification  

---

## 1. Executive Summary

A standalone compositor or external window manager must host unmodified native macOS applications (AppKit, SwiftUI, WebKit/Safari, and Chromium/Electron) without resident code injection, method swizzling, or application memory patching. 

To achieve 1:1 crisp pixel rendering, fluid resizing, and flawless lifecycle management, the compositor must interface with two decoupled architectural planes:
1. **The Display Server Plane (WindowServer)**: Owns presentation bounds, surface allocation (`_SLSNewWindow`, `_SLSReleaseWindow`), layer-backed contexts, and affine/3D transforms.
2. **The Client Layout Plane (AppKit/Cocoa)**: Owns autolayout, view hierarchy reflow, and backing store reallocation via `-[NSWindow setFrame:display:]`.

This specification details:
- The complete native client lifecycle (allocation, surface attachment, property configuration, release).
- The geometry negotiation protocol: `_WMClientResizeWindowRequest` over BoardServices / XPC.
- The disassembly analysis of AppKit’s `-[NSWindow _confirmSize:force:]` clamping site (`force = false`) at unslid `0x1872C56E8` and `0x1872C57E0`.
- The Dual Client-Side Cache Obstacle (SkyLight shape cache skip and AppKit `NSCGSWindow.frame` cache).
- The three architectural strategies for below-minimum windows.
- The clean-room integration contract for OmniBlack’s `ClientResizePipeline`.

---

## 2. Native Client Window Lifecycle

When a macOS client creates a window, it interacts with `WindowServer` across Mach IPC:

```
AppKit Process                                                WindowServer Process
      │                                                              │
      ├─► [NSWindow alloc] initWithContentRect:...                   │
      ├─► [NSCGSWindow initWithConnectionID:]                        │
      │     │                                                        │
      │     ├─► SLSNewWindow(cid, type, x, y, shape, &wid)           │
      │     │     │                                                  │
      │     │     ▼ MIG 32000 / 30000                                │
      │     └───────────────────────────────────────────────────────►│
      │                                                              ├─► Allocates CGXWindow
      │                                                              ├─► Assigns unique CGSWindowID
      │                                                              ├─► Binds to client connection
      │     ◄────────────────────────────────────────────────────────┤ Returns wid
      │                                                              │
      ├─► Allocates CAContext (contextId)                            │
      ├─► Allocates IOSurface backing store                          │
      ├─► SLSAddSurface(cid, wid, &surfaceID) ──────────────────────►│ Registers surface
      │                                                              │
      ├─► Configures properties: tags, level, opacity, color space   │
      │                                                              │
      ▼ On Close: [NSWindow close]                                   │
      ├─► SLSReleaseWindow(cid, wid) ───────────────────────────────►│ Deallocates CGXWindow
                                                                     └─► Reclaims IOSurface & GPU textures
```

### 2.1 Creation SPIs (`SkyLight.framework`)
```c
CGError SLSNewWindow(
    CGSConnectionID cid,
    uint32_t type,
    double x,
    double y,
    CGSRegionRef shape,
    CGSWindowID *outWindowID
);

CGError SLSNewWindowWithOpaqueShapeAndContext(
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
```
- **Window Types**: `0` = None, `1` = Standard Buffered, `2` = Double Buffered, `7` = Layer Backed.
- **Flags**: `0x40` (64) indicates standard application backing store allocation.

### 2.2 Framework Surface Attachment Mechanisms
- **AppKit**: Backing layer creates a `CAContext` attached to `cid`. Allocates `IOSurfaceRef` and binds via `_SLSAddSurface(cid, wid, &surfaceID)`.
- **SwiftUI**: Hosted inside `NSHostingView`, which lives atop AppKit's layer tree.
- **WebKit (Safari)**: Architecture separates UI process and WebContent / GPUProcess. GPUProcess creates a remote `CAContext`, passes `contextId` over Mach message to UIProcess, which hosts it in `CALayerHost`.
- **Chromium / Electron**: Browser process creates `NSWindow`. The `viz` GPU process creates a remote `CAContext`, exporting `contextId` across Mojo IPC to the browser process, which embeds it in `CALayerHost`.

---

## 3. Geometry Authority & The Client Resize Protocol

### 3.1 The Geometry Authority Paradox
An external window manager operating under Universal Ownership can modify a foreign window's server presentation bounds via:
- `SLSMoveWindow(cid, wid, point)` (MIG 30006)
- `SLSTransactionSetWindowLockedBounds(txn, wid, bounds)` (Opcode `0x04`)
- `SLSTransactionSetWindowTransform(txn, wid, ...)` (Opcode `0x01`)

**The Critical Reality**: Mutating server presentation bounds modifies **how WindowServer displays the window's surface**. It does **not** force the native client application to reflow its view layout, adjust autolayout constraints, or reallocate its `IOSurface` backing store!
- If an app's internal window size is $640 \times 480$, setting locked bounds to $300 \times 200$ scales down or clips the existing $640 \times 480$ buffer.
- To produce a crisp, 1:1 pixel-native resize, the client application **must** be commanded to execute `-[NSWindow setFrame:display:]`.

---

## 4. The Dual Client-Side Cache Obstacle

Why does sending a server-side shape or movement event fail to make the client adopt the server geometry? Empirical reverse engineering uncovered **two independent client-side caches**:

```
+-----------------------------------------------------------------------------------------------+
|                             The Dual Client-Side Geometry Caches                              |
+-----------------------------------------------------------------------------------------------+
|                                                                                               |
|  1. SkyLight Client Shape Cache (Dyld Shared Cache VA 0x18299895c / 0x18299979c)              |
|     - Implements _CGSCurrentProcessOwnsConnectionID check.                                    |
|     - If current process owns connection ID: SKIPS cache invalidation!                        |
|     - Client continues reading stale dimensions from local memory, ignoring server.          |
|                                                                                               |
|  2. AppKit Frame Cache (NSCGSWindow.frame, Dyld Shared Cache VA 0x1875354f8)                  |
|     - Reads _cachedFlags bit 0 at offset +0x30.                                               |
|     - If bit 0 is set: replaces returned server dimensions with cached _size!                 |
|     - Overrides any geometry payload delivered via event subtype 4.                           |
|                                                                                               |
+-----------------------------------------------------------------------------------------------+
```

### 4.1 Disassembly Proof: SkyLight Shape Cache Skip
At `0x182998958`:
```assembly
0x182998958   bl       _CGSCurrentProcessOwnsConnectionID 
0x18299895C   tbnz     w0, #0x0, 0x18299898c  ; Branch skips _window_invalidate_cache_unlocked!
0x182998980   mov      x0, x19
0x182998984   bl       _window_invalidate_cache_unlocked
```
At `0x182999798`:
```assembly
0x182999798   bl       _CGSCurrentProcessOwnsConnectionID 
0x18299979C   tbnz     w0, #0x0, 0x1829997c0  ; Branch skips shape invalidation helper!
```

### 4.2 Disassembly Proof: AppKit Frame Cache Override
At `0x1875354F4` in `-[NSCGSWindow frame]`:
```assembly
0x1875354F4   ldrb     w8, [x19, #0x30]       ; Load _cachedFlags
0x1875354F8   tbz      w8, #0x0, 0x187535504  ; If bit 0 == 0, use server dimensions
0x1875354FC   ldur     q0, [x19, #0x98]       ; Overwrite with cached _size!
0x187535500   str      q0, [sp, #0x20]
```

---

## 5. Geometry Negotiation: `_WMClientResizeWindowRequest`

The official macOS protocol for commanding an external AppKit application to resize its view layout is hosted in `WindowManagement.framework` (`com.apple.windowmanager.server[501]`, service `com.apple.windowmanager.app-service`).

### 5.1 Request Schema
```objc
- (instancetype)initWithRequestID:(NSString *)requestID
                         windowID:(NSString *)windowID
                   targetGeometry:(_WMResizeTargetGeometry *)targetGeometry
                   springSettings:(_WMSpringAnimationSettings *)springSettings
                 requiresResponse:(BOOL)requiresResponse;
```
- `requestID`: UUID string for correlation.
- `windowID`: Target window identifier.
- `targetGeometry`: Instance created via:
  ```objc
  +[_WMResizeTargetGeometry targetGeometryWithFrame:frame
                                    contentsGravity:8
                          disableScreenConstraining:YES];
  ```

### 5.2 Execution Path & Clamping Site in AppKit
When `_WMClientResizeWindowRequest` arrives at the client process:
```
NSWMWindowCoordinator.clientWindowManager:performResizeWindowRequest:
  │
  ▼ (dispatches to main thread)
NSWindow._resizeFromWindowManagerWithTargetGeometry:springSettings:completion:
  │
  ├─► Resolves requested size from targetGeometry
  │
  ├─► Disassembly VA 0x1872C56E8 (frame path) / 0x1872C57E0 (size path):
  │     mov   w3, #0x0            ; force = false (0)
  │     bl    _confirmSize:force:  ; <-- CLAMPS SIZE TO MINSIZE!
  │
  ├─► If disableScreenConstraining == YES: skips display boundary clamp
  │
  └─► Calls -[NSWindow setFrame:display:animate:]
        ├─► Reallocates backing store IOSurface to new size
        ├─► Runs autolayout & drawRect
        └─► Returns _WMClientResizeWindowResponseActionInfo (UUID matched)
```

### 5.3 Disassembly of the Clamping Site (`0x1872C56E0`)
```assembly
0x1872C56DC   sub      x2, x29, #0xa0         ; Target size struct pointer
0x1872C56E0   mov      x0, x19                ; self (NSWindow)
0x1872C56E4   mov      w3, #0x0               ; force = false!
0x1872C56E8   bl       _confirmSize:force:    ; Clamps against [NSWindow minSize]!
```
And at `0x1872C57DC` (size-only geometry path):
```assembly
0x1872C57D8   mov      x0, x19                ; self (NSWindow)
0x1872C57DC   mov      w3, #0x0               ; force = false!
0x1872C57E0   bl       _confirmSize:force:    ; Clamps against [NSWindow minSize]!
```

---

## 6. The Three Compositor Strategies for Below-Minimum Windows

Because `_confirmSize:force:` hard-clamps window dimensions to `[NSWindow minSize]`, an external window manager tiling windows into small columns has three concrete architectural choices:

| Strategy | Mechanism | Native Reflow? | Crispness | Pros / Cons |
|---|---|---|---|---|
| **A. Clamped Tiling (Native Standard)** | Honor `[NSWindow minSize]`. Tiling solver gives window its minimum width/height; adjacent columns adapt. | Yes | 100% Crisp 1:1 | Matches Apple Stage Manager behavior. Zero visual distortion. Recommended standard. |
| **B. Hardware Transform Downscale** | Request window at `minSize`. Apply affine transform $S \times T$ via `SLSTransactionSetWindowTransform` to scale surface down into tile slot. | No (scaled) | Downscaled texture | Preserves strict grid geometry. Handled via GPU bilinear/bicubic filter. |
| **C. OS Policy Patch (Research Fixture)** | NOP the two `_confirmSize:force:` call instructions (`0x1872C56E8`, `0x1872C57E0`) and SkyLight shape cache skips in an offline shared cache image. | Yes | 100% Crisp 1:1 | Proved arbitrary 100×100 native redraw in research fixture; requires custom OS image deployment. |

---

## 7. Clean-Room Integration Contract for OmniBlack

OmniBlack’s `ClientResizePipeline` bridges `LiveWindowManager` with the client geometry negotiation layer:

1. **Geometry Triggers**:
   When `LiveWindowManager.applyWindowServerGeometry` detects that `targetBounds.size != currentBounds.size`:
   ```swift
   ClientResizePipeline.shared.resizeAsyncFireAndForget(
       pid: windowInfo.pid,
       windowID: wid,
       targetSize: targetBounds.size
   )
   ```
2. **Dual Protocol Fallback**:
   - Primary: `_WMClientResizeWindowRequest` over BoardServices (`com.apple.windowmanager.app-service`).
   - Fallback: Direct Mach MIG message to `com.apple.axserver` routine `860005` (`AXSize`).
3. **Structured Concurrency**:
   - Managed via a dedicated Swift 6 actor.
   - Automatically coalesces rapid resize requests, invalidating pending intermediate sizes to prevent main-thread message flooding.
