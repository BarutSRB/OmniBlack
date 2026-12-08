# Standalone Compositor & Display Server Technical Architecture Specification

**System**: OmniBlack Standalone Compositor (`omniblackd`)  
**Target Platform**: macOS 27.2 (Darwin 27.2.0, arm64e Apple Silicon, Build 26B5091g)  
**Document**: `docs/08_standalone_compositor_spec.md`  
**Classification**: Clean-Room Architectural Blueprint for 100% WindowServer Replacement  

---

## 1. Executive Summary

This document establishes the end-to-end clean-room technical architecture for deploying OmniBlack as a **100% standalone compositor and display server replacement** on macOS Apple Silicon. 

Historically, window managers on macOS operated either as in-process code injectors (requiring SIP disablement, `mach_inject`, and method swizzling) or as unprivileged accessibility clients (limited by slow `AXUIElement` IPC and inability to control transforms or frame timing). 

OmniBlack establishes a fundamentally new paradigm:
1. **The External Compositor Boundary**: OmniBlack resides strictly outside managed application address spaces. It uses zero per-application code injection, zero swizzling, and zero memory patching.
2. **Universal Window Authority**: OmniBlack operates under restricted Mach bootstrap interfaces and Universal Ownership (`com.apple.private.skylight.universal-owner`), asserting Bit 25 (`0x02000000`) on connection flags to command foreign window surfaces.
3. **Full Autonomous Display Server Capabilities**: By implementing the 11 core compositor responsibilities, OmniBlack can host unmodified native macOS applications (AppKit, SwiftUI, WebKit/Safari, Chromium/Electron) as an autonomous display server daemon, replacing Apple's `WindowServer` entirely.

---

## 2. Synthesis of the 11 Core Compositor Responsibilities

To host native applications and present hardware-accelerated graphics without external display servers, OmniBlack unifies all 11 core compositor responsibilities:

```
+----------------------------------------------------------------------------------------------------+
|                      OmniBlack Standalone Compositor Architecture (omniblackd)                     |
+----------------------------------------------------------------------------------------------------+
|                                                                                                    |
|  [ 1. Window Authority ]       [ 2. Layout Policy ]           [ 3. Scene Graph ]                   |
|  - Privilege dropping (GID/UID 88) - Absolute Screen-to-Surface   - CAContext / CALayerHost remote |
|  - Sandbox com.apple.WindowServer  - Resting Invariant T(-fx,-fy) - Foreign clipping (0x06, 0x69)  |
|  - Universal Owner (Bit 25)        - Multi-monitor coordinate norm- 18 Window Level priority tiers |
|                                                                                                    |
|  [ 4. Visibility & Hit-Testing][ 5. Input Routing ]           [ 6. Native Compatibility ]          |
|  - Top-down spatial hit test       - IOHID / BackBoard intake     - AppKit / SwiftUI / WebKit host |
|  - _XFindWindow (MIG 30014)        - Cryptographic auth (29038)   - Geometry negotiation (_WMCRWR) |
|  - Occlusion culling               - Scoreboard (offset 0x3E)     - Clamping (_confirmSize:force:) |
|  - Obscuration trust (0x8C)        - Server FFM (mouse-focus-thief - Dual client cache bypass      |
|                                                                                                    |
|  [ 7. Surface Rendering ]      [ 8. Frame Scheduling ]        [ 9. Display Management ]            |
|  - CARenderServer protocol         - _XTransactionCommitAsync(30429- Mode enumeration (Retina/HiDPI)|
|  - IOSurface zero-copy UMA GPU     - CAFenceHandle cross-process  - ProMotion 120Hz VBlank sync    |
|  - Metal _slglsTexImageIOSurface2D - Clamped dt [0.001, 0.05]s    - Multi-monitor persistence      |
|                                                                                                    |
|  [ 10. Desktop Shell ]                                        [ 11. Session Lifecycle ]            |
|  - Dynamic menu bar height reservation (SLSGetDisplayMenubarHeight- loginwindow bootstrap coordination |
|  - Dock reservation struts (SLSSetDockRectWithReason)         - Lock screen shield (MIG 29011)     |
|  - 4-edge layer shell usable tiling frame computation         - Watchdog recovery & reconnect      |
|                                                                                                    |
+----------------------------------------------------------------------------------------------------+
```

---

## 3. Daemon Execution, Sandbox & Mach Bootstrap Endpoints

When deployed as the primary display server, `omniblackd` assumes the system role declared in `/System/Library/LaunchDaemons/com.apple.WindowServer.plist`.

### 3.1 Privilege Dropping & Seatbelt Sandbox
1. Launchd executes `omniblackd` as root (`UID 0, GID 0`).
2. `omniblackd` drops effective privileges:
   ```c
   setegid(88); // GID _windowserver
   seteuid(88); // UID _windowserver
   ```
3. Compiles and activates sandbox `"com.apple.WindowServer"` via `sandbox_init_with_parameters` with resolved `HOME`, `TMPDIR`, and `DARWIN_CACHE_DIR`.

### 3.2 Mach Bootstrap Service Registration
`omniblackd` registers the 10 standard display server Mach endpoints:
- `com.apple.windowserver`: Public rendezvous port for early client discovery.
- `com.apple.windowserver.active`: Session-bound active port (`HideUntilCheckIn = true`).
- `com.apple.CARenderServer`: CoreAnimation render server IPC endpoint.
- `com.apple.CoreDisplay.master`: Hardware display controller master arbitration.
- `com.apple.CoreDisplay.Notification`: Asynchronous display reconfiguration events.
- `com.apple.VirtualDisplay`: Virtual/headless display instantiation.
- `com.apple.SpatialConnect.host`: Apple Vision Pro / HMD spatial presentation host.
- `com.apple.iohideventsystem`: Raw hardware HID event stream intake.
- `com.apple.backboard.hid-services.xpc`: BackBoard cross-platform input service.
- `com.apple.windowserver.watchdog`: Watchdog health check channel.

---

## 4. Mach MIG Subsystem Responder Architecture

To communicate with native system frameworks (`SkyLight`, `QuartzCore`, `AppKit`), `omniblackd` runs a multi-threaded Mach message demuxer processing the 6 SkyLight MIG subsystems:

```
[ Incoming Mach Message on Port Set ]
                │
                ▼ mach_msg_overwrite()
    [ Master Demuxer Router ]
                │
  ├── [ MsgID 29000 - 29041 ] ──► CGXRendezvous_server_routine (Version, Sessions, Lock Screen)
  ├── [ MsgID 30000 - 30647 ] ──► CGXServices_server_routine (Universal Owner, Windows, Spaces, Commit)
  ├── [ MsgID 32000 - 32073 ] ──► CGXWindowServer_server_routine (NewConnection, Hotkeys, Cursor, Taps)
  ├── [ MsgID 33000 - 33028 ] ──► ServicesRelocated_server_routine (Display Config, Refresh Rate)
  ├── [ MsgID 34000 - 34009 ] ──► ServerRelocated_server_routine (GPU Accelerators, Shared Memory)
  └── [ MsgID 35000 - 35004 ] ──► CGXHMD_server_routine (Spatial Presentation)
```

### 4.1 Minimal Standalone Operational MIG Subset
To satisfy AppKit and QuartzCore requirements, `omniblackd` implements the **30 core routines** identified in our reverse engineering catalog:
1. `_XNewConnectionPort` (32000): Allocates `CGXConnection`, assigns CID, returns connection port.
2. `_XConnectionGetPIDAndVersion` (32001): Returns protocol version (`kCGSVersion`).
3. `_XGetEventShmem` (32006): Maps `CGSScoreboard` shared memory.
4. `_XGetRealtimeDisplayInfoShmem` (32007): Maps display timing information.
5. `_XGetWindowServerTimebase` (32063): Returns host timebase conversion factors.
6. `_XEventPing` (30000): Keepalive ping responder.
7. `_XSetUniversalOwner` (30001): Universal ownership registration.
8. `_XSetOtherUniversalConnection` (30002): Universal ownership delegation.
9. `_XMoveWindow` (30006): Window repositioning.
10. `_XOrderWindow` (30010): Z-order restacking within tier.
11. `_XSetWindowLevel` (30012) & `_XGetWindowLevel` (30013): Window layer management.
12. `_XFindWindow` (30014): Top-down spatial hit testing.
13. `_XSetWindowTransform` (30033) & `_XGetWindowTransform` (30034): 2D affine transforms.
14. `_XSetWindowListSystemAlpha` (30040) & `_XSetWindowListAlpha` (30041): Opacity control.
15. `_XSetWindowProperty` (30048): Property dictionary association.
16. `_XGetWindowList` (30067): Window enumeration.
17. `_XTransactionCommit` (30310): Synchronous transaction stream handler.
18. `_XCopySpaces` (30324) & `_XSpaceCreate` (30328): Spaces management.
19. `_XCopyManagedDisplaySpaces` (30356): Display-to-space configuration dictionary.
20. `_XMoveWindowsToManagedSpace` (30374): Space window migration.
21. `_XTransactionCommitAsync` (30429): Master compositor transaction pipeline (opcodes 0x01–0x8E).
22. `_XTransactionCommitSync` (30430): Synchronous commit with VBlank seed acknowledgment.
23. `_XWindowQuery` (30474): High-performance bulk property queries.
24. `_XPlaceTap` (32028): Global CGEvent tap installation.
25. `_XCopyWindowDescriptionList` (32041): `CGWindowListCopyWindowInfo` queries.
26. `_XCompleteDisplayConfiguration` (33009): Atomic display arrangement commit.
27. `_XDisplayGetRefreshTiming` (33023): ProMotion 120Hz refresh timing.
28. `_XSetSessionScreenLockWindow` (29011): Lock screen shield designation.
29. `_XSwitchConsoleToSession` (29007): Fast user switching console transfer.
30. `_XInitialEnableOfDisplayUpdates` (32010): Post-boot display freeze release.

---

## 5. Metal Hardware Scene Graph & Rendering Pipeline

`omniblackd` executes hardware scene composition using Apple's Metal API:

```
+---------------------------------------------------------------------------------------------------+
|                              Metal Hardware Composition Pass                                      |
+---------------------------------------------------------------------------------------------------+
|                                                                                                   |
|  1. Occlusion Optimization:                                                                       |
|     - Calculates visible regions R_visible = R_bounds \ Union(R_opaque_above)                     |
|     - Skips draw passes for fully occluded windows                                                |
|                                                                                                   |
|  2. Zero-Copy Texture Binding:                                                                    |
|     - For each visible window surface: binds IOSurface via [metalDevice newTextureWithDescriptor:]|
|                                                                                                   |
|  3. Vertex Shader:                                                                                |
|     - Projects quad corners using Screen-to-Surface matrix: M_world = M_space * M_window          |
|     - Enforces non-identity resting transform: M_resting = Translation(-fx, -fy)                  |
|                                                                                                   |
|  4. Fragment Shader:                                                                              |
|     - Evaluates signed distance field corner radii: d = length(max(|p - c| - (b - r), 0)) - r     |
|     - Discards fragments where d > 0                                                              |
|     - Samples background blur buffer if backdrop filter active (dual-Kawase compute pass)         |
|     - Multiplies window system alpha and client alpha                                             |
|                                                                                                   |
|  5. Presentation Commit:                                                                          |
|     - Waits for CAFenceHandle or MTLSharedEvent signal                                            |
|     - Commits MTLCommandBuffer to CAMetalLayer present queue before VBlank deadline              |
|                                                                                                   |
+---------------------------------------------------------------------------------------------------+
```

---

## 6. Native Client Hosting & Geometry Negotiation

To host unmodified native applications:
1. **Creation**: When AppKit calls `_SLSNewWindow`, `omniblackd` allocates a `CGXWindow` node and returns a unique `wid`.
2. **Backing Store**: Client attaches its layer tree via `CAContext` or allocates `IOSurface` via `_SLSAddSurface`.
3. **Geometry Resizing**:
   - `omniblackd`'s layout engine calculates optimal tiling bounds.
   - Dispatches `_WMClientResizeWindowRequest` over BoardServices (`com.apple.windowmanager.app-service`).
   - AppKit executes `-[NSWindow _resizeFromWindowManagerWithTargetGeometry:springSettings:completion:]`, reallocates its `IOSurface`, and runs autolayout.
   - Minimum sizes are respected via Clamped Tiling, or downscaled via GPU affine transform.

---

## 7. Phased Implementation Roadmap

Transitioning from an external window manager to a complete standalone display server follows three discrete engineering phases:

```
+----------------------------------------------------------------------------------------------------+
|                                    Phased Implementation Roadmap                                   |
+----------------------------------------------------------------------------------------------------+
|                                                                                                    |
|  Phase 1: Hybrid Universal Owner Compositor (Current OmniBlack State)                              |
|  - Runs alongside Apple's WindowServer as an external compositor.                                  |
|  - Claims Universal Ownership (MIG 30001) using com.apple.private.skylight.universal-owner.        |
|  - Controls foreign surfaces via SLSTransactionCommitAsync (MIG 30429) and relativeToFrame transforms|
|  - Handles client resize negotiation via ClientResizePipeline (AX Mach MIG 860005).               |
|                                                                                                    |
|  Phase 2: Interposing Proxy / Shadow Compositor                                                    |
|  - Interposes Mach bootstrap ports com.apple.windowserver and com.apple.CARenderServer.             |
|  - Intercepts client window creation and surface registration.                                    |
|  - Validates MIG message serialization, ABI structures, and timing on live workloads.              |
|                                                                                                    |
|  Phase 3: 100% Standalone Display Server Replacement                                               |
|  - WindowServer binary replaced or superseded by omniblackd via LaunchDaemons plist.               |
|  - omniblackd directly binds IOKit display framebuffers and IOHIDEventSystem.                      |
|  - Executes complete Metal rendering scene graph and demuxes all 6 SkyLight MIG subsystems.        |
|  - Fully autonomous desktop environment on macOS Apple Silicon.                                    |
|                                                                                                    |
+----------------------------------------------------------------------------------------------------+
```

---

## 8. Conclusion

By implementing the authoritative contracts, wire layouts, and mathematical invariants specified across the 11 core compositor responsibilities, OmniBlack achieves the technical blueprint required for a complete, 100% standalone display server and compositor replacement on macOS.
