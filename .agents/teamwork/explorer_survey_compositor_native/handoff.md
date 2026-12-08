# Handoff Report: Compositor, Surface & Native App Compatibility Survey (R2 & R4)

**Agent**: Explorer 2 (Compositor, Surface & Native App Compatibility Survey Explorer)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_compositor_native`  
**Target Specification Deliverable**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_compositor_native/survey_report.md`  
**Date**: 2026-09-26T06:18:00Z  
**Type**: Hard Handoff (Task Complete)  

---

## 1. Observation

1. **System Environment & Architecture**:
   - Host: macOS 27.2 Build 26B5091g, Darwin Kernel 27.2.0 (`xnu-13432.40.162~92/RELEASE_ARM64_T6041`), Apple Silicon arm64e.
   - Dyld shared cache path: `/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e`.

2. **CARenderServer & Surface C Export Catalog**:
   - `dyld_info -exports /System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore` exposes:
     - `_CARenderServerGetServerPort` at `0x183712358`
     - `_CARenderServerGetPort` at `0x1837b95c8`
     - `_CARenderServerGetClientPort` at `0x18394b6c8`
     - `_CARenderServerGetClientProcessId` at `0x18394b8d0`
     - `_CARenderServerRenderDisplay` at `0x18394d0e4`
     - `_CARenderServerCaptureDisplay` at `0x18394d348`
     - `_CARenderServerGetMaxRenderableIOSurfaceSize` at `0x18394b400`
     - `_CARenderServerGetNeededAlignment` at `0x1837130d0`
     - `_CARenderServerIsRunning` at `0x18394dc98`
     - `_CABackingStoreCreate` at `0x183718920`, `_CABackingStoreBeginUpdate` at `0x1837fa6c8`, `_CABackingStoreEndUpdate` at `0x1837fa6d4`, `_CABackingStoreRetainFrontTexture` at `0x183730488`.
   - `dyld_info -exports /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` exposes:
     - `_SLSAddSurface` at `0x1829B1248`, `_SLSBindSurface` at `0x1829B1A14`, `_SLSOrderSurface` at `0x1829B27CC`, `_SLSMoveSurface` at `0x1829B265C`.
     - `_SLSSetSurfaceBounds` at `0x1829B37F4`, `_SLSGetSurfaceBounds` at `0x1829B38E8`, `_SLSSetSurfaceResolution` at `0x1829B9340`, `_SLSSetSurfaceColorSpace` at `0x1829B8F10`.
     - `_SLSFlushSurface` at `0x1829B37E4`, `_SLSFlushSurfaceWithOptions` at `0x1829B2F30`, `_SLSGetSurfaceFrontBufferID` at `0x1829B4784`.
     - `_slglsTexImageIOSurface2D` at `0x1829170B0`, `_slglsGetSurface` at `0x182916A4C`.
     - `_SLSTransactionBindSurface` at `0x182742774`, `_SLSTransactionSetSurfaceBounds` at `0x18274295C`.

3. **SkyLight & AppKit Dual Client-Side Caches**:
   - `dyld_info -disassemble /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight`:
     - At `0x182998958`: `bl _CGSCurrentProcessOwnsConnectionID` followed at `0x18299895C` by `tbnz w0, #0x0, 0x18299898c` which branches over and skips `_window_invalidate_cache_unlocked`.
     - At `0x182999798`: `bl _CGSCurrentProcessOwnsConnectionID` followed at `0x18299979C` by `tbnz w0, #0x0, 0x1829997c0` skipping lower invalidation.
   - `dyld_info -disassemble /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit`:
     - In `-[NSCGSWindow frame]` at `0x1875354F4`: `ldrb w8, [x19, #0x30]`, `0x1875354F8`: `tbz w8, #0x0, 0x187535504`, `0x1875354FC`: `ldur q0, [x19, #0x98]`, replacing server dimensions with cached `_size` when bit 0 is set.

4. **AppKit Geometry Negotiation & `_confirmSize:force:` Clamping**:
   - In `-[NSWindow _resizeFromWindowManagerWithTargetGeometry:springSettings:completion:]`:
     - At `0x1872C56E4`: `mov w3, #0x0` (`force = false`), `0x1872C56E8`: `bl _confirmSize:force:`.
     - At `0x1872C57DC`: `mov w3, #0x0` (`force = false`), `0x1872C57E0`: `bl _confirmSize:force:`.
     - Disassembly of `-[NSWindow _confirmSize:force:]` at `0x186A31124` confirms it receives `force` in `w3`, checks `[NSWindow minSize]`, and clamps the target dimensions.

5. **Existing Codebase Architecture in OmniBlack**:
   - `Sources/OmniBridge/include/OmniBridge_MachMIG.h` defines `CGXTransactionCommitAsyncRequest` (MIG 30429) with 1 OOL descriptor.
   - `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h` defines 24 opcodes, including 2D/3D affine matrix math, corner radii (0x69, 0x0D), Solarium blur (0x86), trust bit (0x8C).
   - `Sources/OmniBridge/OmniBridge_ClientResize.c` constructs raw Mach MIG messages for `com.apple.axserver` routine 860005 (`AXSize`).
   - `Sources/OmniCore/ClientResizePipeline.swift` implements an actor managing port caching and structured concurrency batching for client resizes.
   - `Sources/OmniCore/LiveWindowManager.swift`: Line 1981 in `applyWindowServerGeometry` moves windows via `OmniBridge_MoveWindowWithGroup`, but does not call `ClientResizePipeline` to command client view relayout.

---

## 2. Logic Chain

1. **Premise**: OmniBlack must operate strictly outside managed application processes without code injection, swizzling, or memory patching (from `ORIGINAL_REQUEST.md` and `PROJECT.md`).
2. **From Observation 2 & 5**: WindowServer's compositor is controllable via `SLSTransaction` under Universal Ownership (entitlement `com.apple.private.skylight.universal-owner`, Bit 25 on `CGXConnection->flags`).
3. **From Observation 2**: Surface composition in macOS utilizes zero-copy unified memory via `IOSurface`. Applications render into their `IOSurface`, pass surface tokens across `CARenderServer` / `SkyLight`, and WindowServer composites them using Metal fragment and compute shaders.
4. **From Observation 3 & 4**: Manipulating server presentation bounds or transform matrices (`SLSMoveWindow`, `SLSTransactionSetWindowLockedBounds`, `SLSTransactionSetWindowTransform`) modifies only how WindowServer projects the existing surface quad onto the screen. Because of the dual client-side caches (SkyLight shape cache and AppKit frame cache), client applications do not observe or adopt foreign server-side geometry changes.
5. **From Observation 4**: In order to make a native application reallocate its `IOSurface` and reflow its internal layout at 1:1 pixel dimensions, the compositor must command the client via `_WMClientResizeWindowRequest` or raw Mach AX message (`860005: _XSetAttributeValue` for `AXSize`).
6. **From Observation 4**: When `_WMClientResizeWindowRequest` is received by AppKit, `_resizeFromWindowManagerWithTargetGeometry:springSettings:completion:` explicitly calls `_confirmSize:force:` with `force = false` (`0x1872C56E4` and `0x1872C57DC`), clamping the size to `[NSWindow minSize]`.
7. **Deduction**: Therefore, for an external compositor:
   - For window dimensions $\ge \text{minSize}$, client resize negotiation produces crisp 1:1 pixel rendering.
   - For window dimensions $< \text{minSize}$, unmodified AppKit clamps the client surface to `minSize`. The external compositor must either adapt its tiling layout to honor `minSize` (matching Apple's Stage Manager), or apply a hardware transform downscale ($S \times T$) via `SLSTransactionSetWindowTransform` to fit the clamped surface into the smaller tile slot.

---

## 3. Caveats

1. **System Volume Modification Boundary**: The research fixture in `analysis/resize-policy-2026-09-23/` demonstrated arbitrary 100×100 native AppKit reflow by NOP'ing `_confirmSize:force:` in an offline dyld shared cache image. On this live host, Authenticated Root is enabled and root snapshot is sealed; no modified cache is booted on the live system.
2. **WebKit & Electron Remote Contexts**: Multi-process applications use `CALayerHost` bridging remote `CAContext`s. Resizing commands must target the top-level `NSWindow` in the browser UI process, which subsequently triggers WebKit/Chromium internal viewport resize IPC to its child processes.

---

## 4. Conclusion

1. **Internal Compositor & Surface Engine**: macOS hardware compositing is governed by `SLSTransaction` and `CARenderServer` via unified `IOSurface` memory. An external manager holding Universal Ownership can non-intrusively transform (2D affine / 3D perspective), clip (polygonal regions / corner radii), depth-order (18 window levels), and obscure foreign surfaces without client assistance.
2. **Native Client Lifecycle & Geometry Negotiation**: Window lifecycle is managed via `_SLSNewWindow` / `_SLSReleaseWindow`. Native client relayout requires active negotiation via `_WMClientResizeWindowRequest` or raw Mach AX IPC (`860005`), constrained by AppKit's `-[NSWindow _confirmSize:force:]` minimum size clamp.
3. **Repository Action Items**:
   - Plumb `ClientResizePipeline` into `LiveWindowManager.applyWindowServerGeometry` to trigger client view reflow upon window resize.
   - Add C declarations for `SLSAddSurface`, `SLSBindSurface`, `SLSOrderSurface`, `SLSSetSurfaceBounds`, `SLSFlushSurfaceWithOptions` into `OmniBridge.h`.
   - Implement multi-window fenced synchronization via `SLSTransactionCommitUsingMethod(txn, 2)` during grouped tiling layout.

---

## 5. Verification Method

To independently verify the observations and conclusions:

1. **Verify Disassembly of AppKit `_confirmSize:force:`**:
   ```sh
   dyld_info -disassemble -arch arm64e /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit | grep -A 30 "0x1872C56DC" | head -n 20
   ```
   *Expected*: Shows `mov w3, #0x0` followed by `bl _confirmSize:force:` at `0x1872C56E8`.

2. **Verify Disassembly of SkyLight Shape Cache Skips**:
   ```sh
   dyld_info -disassemble -arch arm64e /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight | grep -A 10 "0x182998958"
   ```
   *Expected*: Shows `bl _CGSCurrentProcessOwnsConnectionID` and `tbnz w0, #0x0, 0x18299898c`.

3. **Verify CARenderServer & SkyLight Surface Symbols**:
   ```sh
   dyld_info -exports /System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore | grep -E "CARenderServerGetServerPort|CABackingStoreCreate"
   dyld_info -exports /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight | grep -E "SLSAddSurface|SLSBindSurface|SLSFlushSurface"
   ```

4. **Run Project Test Suite**:
   ```sh
   swift test --filter ClientResizePipelineTests
   swift test --filter AnimatedLayoutCommitTests
   swift test --filter DisplayLinkTimebaseTests
   ```
   *Expected*: All tests pass under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`).
