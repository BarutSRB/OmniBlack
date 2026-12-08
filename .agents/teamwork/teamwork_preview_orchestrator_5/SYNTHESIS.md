# Survey Synthesis: macOS WindowServer, SkyLight, CARenderServer & Compositor Subsystems

## Executive Summary
The three survey specialists have completed exhaustive reverse engineering of macOS 27.2 (ARM64e Build 26B5091g):
1. **R1: Server Architecture & MIG Subsystems**:
   - `WindowServer` binary drops privileges to UID/GID 88 (`_windowserver`), sets up sandbox `com.apple.WindowServer`, and calls `_SLXServer`.
   - `_SLXServer` initializes `ws_main_thread`, activates watchdog, registers `com.apple.windowserver` and `com.apple.windowserver.active`, and enters infinite `server_loop` -> `CGXRunOneServicesPass`.
   - 860 total Mach MIG routines cataloged:
     - 29000 Rendezvous (42 routines)
     - 30000 Services (648 routines)
     - 32000 WindowServer (74 routines)
     - 33000 ServicesRelocated (29 routines)
     - 34000 ServerRelocated (10 routines)
     - 35000 DDXCGXHMD (5 routines)
     - 96500 com.apple.dock.server (52 routines)
   - Dual-barrier security: `_XSetUniversalOwner` (MIG 30001) asserts Bit 25 (`0x02000000`) on `CGXConnection->flags` (+0x88) gated by audit token `com.apple.private.skylight.universal-owner`. `_XSetOtherUniversalConnection` (MIG 30002) allows unentitled delegation. Capabilities at `+0x2e0` hold bits 3-6.
   - Identified gaps: Only 54 request structs exist in `OmniBridge_MachMIG.h`; zero MIG `.defs` exist in the repository.

2. **R2: Compositor, Surface & Rendering Integration**:
   - `CARenderServer` protocol (`com.apple.CARenderServer`), `_CARenderServerGetServerPort`, `CAContext`, `CALayerHost`, and zero-copy `IOSurface` unified GPU memory handoff via Metal texture binding (`_slglsTexImageIOSurface2D`).
   - Unassisted foreign surface manipulation under Universal Ownership: 2D affine (0x01) with absolute screen-to-surface semantics $T \times S$ and resting transform $T(-fx, -fy) \ne \mathbf{I}$; 3D transform (0x88); polygonal clipping (0x06); corner radii (0x69, 0x0D); Solarium blur (0x86); 18 window levels (0x0A).
   - Frame scheduling: `_XTransactionCommitAsync` (MIG 30429, OOL descriptor, LEB128 encoding) with cross-process fences (`CAFenceHandle`) and 120Hz/60Hz ProMotion VBlank timebase.

3. **R3: Input Pipeline & Focus Targeting**:
   - Event intake from `com.apple.iohideventsystem` and `com.apple.backboard.hid-services.xpc`, cryptographic authentication via MIG 29038 (`_XVerifyEventAuthenticationMessageSignature`).
   - Direct ~10ns zero-IPC scoreboard read for `SecureEventInput` at `CGSScoreboard` offset `0x3e`.
   - Server-side spatial hit-testing (`_XFindWindow`), cursor shapes (`_SLSRegisterCursorWithImages`, anti-spoofing assertion), pointer warping (`SLSWarpCursorPosition`), and Focus-Follows-Mouse via `SLSSetMouseFocusWindow` (MIG 30088) with `com.apple.private.skylight.mouse-focus-thief`.
   - Keyboard focus targeting, dead keys (`UCKeyTranslate`), and symbolic hotkey disarming (`SLSSetSymbolicHotKeyEnabled`).

4. **R4: Native Application Compatibility Contract**:
   - Native client lifecycle: `_SLSNewWindow`, `_SLSReleaseWindow`, property configuration without code injection.
   - Geometry negotiation: `_WMClientResizeWindowRequest` disassembles to `NSWMWindowCoordinator.clientWindowManager:performResizeWindowRequest:` -> `-[NSWindow _resizeFromWindowManagerWithTargetGeometry:springSettings:completion:]`.
   - Clamping constraint: Two calls to `-[NSWindow _confirmSize:force:]` with `force = false` at unslid `0x1872C56E8` and `0x1872C57E0` clamp dimensions to `[NSWindow minSize]`.
   - Dual client cache bypass: SkyLight shape cache skips (`0x18299895c`, `0x18299979c`) and AppKit frame cache skips (`0x1875354f8`).
   - Required wiring: `LiveWindowManager` must integrate with `ClientResizePipeline` to trigger client view reflow.

5. **R5: Display Management & Session Integration**:
   - Display modes (`SLDisplayCopyAllDisplayModes`), HiDPI resolution override (MIG 32065), ProMotion 120Hz timing (MIG 33023).
   - Multi-monitor persistence: Atomic transactions (`SLSBeginDisplayConfiguration`, `SLSConfigureDisplayOrigin`, `SLSCompleteDisplayConfiguration` / MIG 33009) keyed to composite hardware identity (`UUID + VendorID:ProductID:SerialNumber`).
   - Session lifecycle: `loginwindow` authority (`_XSetLoginwindowConnection`), lock screen shielding (`SLSSessionIDSetScreenLockWindowID` / MIG 29011 to `kSLSSpaceAbsoluteLevelScreenLock`), delegation via `SACLockScreenImmediate`, fast user switching (`_XSwitchConsoleToSession` / MIG 29007), and crash watchdog recovery.

6. **R6: Verification Probes & Clean-Room Headers**:
   - Compilable C headers required in `Sources/OmniBridge/include/`.
   - MIG `.defs` required in `MIG/` or `Sources/OmniBridge/include/mig/`.
   - Standalone live empirical test probes in `scripts/probes/` validating ABI struct sizes, offsets, and return codes.
