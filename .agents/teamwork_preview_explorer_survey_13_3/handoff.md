# Handoff Report: Channel 3 Investigation (WindowServer CGS Connection Event Injection & SkyLight Private Geometry)

**Agent**: `explorer_survey_13_3`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3`  
**Recipient**: `teamwork_preview_orchestrator_13` (ID: `5bcbb18d-01b7-448a-aa02-9b8957255059`)  
**Type**: Hard Handoff (Investigation & Survey Complete)  
**Date**: 2026-09-22T19:35:00Z  

---

## 1. Observation

1. **`WindowTransaction.swift:181–195` (Hardware Downscale Fallback)**:
   In `Sources/OmniCore/WindowTransaction.swift`, `setTile(wid:targetBounds:physicalSize:)` executes:
   ```swift
   setLockedBounds(wid: wid, bounds: targetBounds)
   if let phys = physicalSize, phys.width > 0, phys.height > 0,
      (phys.width > targetBounds.size.width || phys.height > targetBounds.size.height) {
       let scaleX = max(0.001, min(1.0, targetBounds.size.width / max(1.0, phys.width)))
       let scaleY = max(0.001, min(1.0, targetBounds.size.height / max(1.0, phys.height)))
       let transform = CGAffineTransform(scaleX: scaleX, y: scaleY)
       setTransform(wid: wid, transform: transform)
   }
   ```
   `setLockedBounds` commits `SLSTransactionSetWindowLockedBounds` (Opcode `0x04`). This sets compositor bounds in WindowServer but leaves the client application's backing surface at its original physical size, requiring an affine downscaling transform to avoid surface clipping.

2. **Cataloged SkyLight Symbols & Missing Resize APIs**:
   Inspection of the 2,922 exports from `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight` via `dyld_info -exports` confirms:
   - Present: `SLSSetWindowShape`, `SLSTransactionSetWindowShape`, `SLSTransactionSetWindowLockedBounds`, `SLSPostNotificationToConnection`, `SLSTransactionPostNotificationToConnection`, `SLSRegisterConnectionNotifyProc`.
   - Absent: `SLSSetWindowBounds`, `CGSSetWindowBounds`, `SLSSetWindowFrame`, `CGSSetWindowFrame`, `SLSResizeWindow`, `CGSResizeWindow`.

3. **AppKit Event Subtypes in `<AppKit/NSEvent.h>` Lines 236–243**:
   ```objc
   typedef NS_ENUM(short, NSEventSubtype) {
       NSEventSubtypeWindowExposed            = 0,
       NSEventSubtypeApplicationActivated     = 1,
       NSEventSubtypeApplicationDeactivated   = 2,
       NSEventSubtypeWindowMoved              = 4,
       NSEventSubtypeScreenChanged            = 8,
       NSEventSubtypePowerOff                 = 1,
   };
   ```
   Cocoa's event table (`NSEventTypeAppKitDefined = 13`) defines `NSEventSubtypeWindowMoved = 4`, but defines **no subtype for window resizing**.

4. **Dynamic DYLD Interposer Trace of AppKit Notification Registrations**:
   Interposing `SLSRegisterConnectionNotifyProc` and `SLSRequestNotificationsForWindows` on an initializing AppKit process revealed that AppKit registered for 26 notification codes (1308, 1401, 1309, 906, 907, 904, 905, 102, 103, 1200, 1201, 767, 121, 101, 119, 127, 912, 913, 821, 1209, 822, 1337, 1343, 1344, 827, 1504), but **never called `SLSRegisterConnectionNotifyProc` for 806 (`WindowMoved`) or 807 (`WindowResized`)**, and never invoked `SLSRequestNotificationsForWindows`.

5. **Disassembly of `SLSPostNotificationToConnection` (`0x195bb5458`)**:
   - `w22 = arg0 (eventType)`
   - `x21 = arg1 (data pointer)`
   - `w19 = arg2 (length, asserted <= 0x4000 = 16384 bytes at CGSConnection.mm:1967)`
   - `w20 = arg3 (cid)`
   - Sends Mach message ID `30123` (`0x75ab`, `_XPostNotificationToConnection`) to WindowServer (`CGSGetMainConnectionMachPort`).
   - Transactional counterpart: `SLSTransactionPostNotificationToConnection` (`0x19592a538`) delegates to `_SLSTransactionPostNotification`.

6. **Mach MIG Subsystem Catalog Audit**:
   Exhaustive inspection of 860 routines in `docs/02_mach_ipc/windowserver_mig_catalog.json` across `_CGXCGXServices_subsystem` (30000–30647), `_CGXCGXWindowServer_subsystem` (32000–32073), and `_WSXServicesRelocated_subsystem` (33000–33028) revealed **zero routines** that command a client application to reflow view hierarchies or reallocate surface buffers.

7. **Empirical Benchmarks on Running Target Applications**:
   Testing `SLSPostNotificationToConnection(807, &targetWid, 4, cid)` against running instances on the host produced:
   - **Google Chrome (PID 24881, WID 1085, CID 1068723)**: Latency 114 ticks (~4.7 µs), Return `kCGErrorSuccess` (0), Process Stable, Bounds before `(1302, 595, 500, 375)`, Bounds after `(1302, 595, 500, 375)` (`Changed? false`).
   - **Apple Safari (PID 24825, WID 1108, CID 915555)**: Latency 236 ticks (~9.8 µs), Return `kCGErrorSuccess` (0), Process Stable, Bounds before `(1544, 714, 574, 220)`, Bounds after `(1544, 714, 574, 220)` (`Changed? false`).
   - **Apple Calendar (PID 25044, WID 1137, CID 968731)**: Latency 204 ticks (~8.5 µs), Return `kCGErrorSuccess` (0), Process Stable, Bounds before `(1642, 736, 680, 503)`, Bounds after `(1642, 736, 680, 503)` (`Changed? false`).
   - **Commander One (PID 9068, WID 906, CID 703619)**: Latency 124 ticks (~5.1 µs), Return `kCGErrorSuccess` (0), Process Stable, Bounds before `(1489, 485, 950, 550)`, Bounds after `(1489, 485, 950, 550)` (`Changed? false`).
   - Combining `SLSSetWindowShape` with notification `807` on Chrome WID 1085 changed the compositor clipping shape without triggering buffer reallocation or view reflow (`CGSGetWindowBounds` remained `500 x 375`).

---

## 2. Logic Chain

1. **Premise**: In macOS display architecture, WindowServer is a compositor/display server, while client processes (AppKit, WebKit, Chromium) are independent layout engines managing their own view hierarchies and `IOSurface` backing stores (Observation 1).
2. **From Observation 1**: `SLSTransactionSetWindowLockedBounds` and `SLSSetWindowShape` manipulate only the WindowServer scene graph bounding box. Because the client application is unaware of this change, its backing surface remains sized to its old frame, necessitating `CGAffineTransform(scaleX:scaleY:)` downscaling to prevent clipping.
3. **From Observations 2, 3, and 4**: WindowServer broadcasts CGS notification `807` (`kOmniSLSNotifyWindowResized`) as an outgoing notification for external observers. AppKit never registers for notification `807`, and Cocoa's event stream has no `windowResized` event subtype.
4. **From Observations 5, 6, and 7**: While `SLSPostNotificationToConnection` (MIG routine `30123`) can deliver notification `807` into any client application's CGS connection in under 10 microseconds without crashing the target, the client application's runloop silently ignores it. No Auto Layout pass is initiated, no views are resized, and `CGSGetWindowBounds` confirms zero change in window geometry.
5. **Deduction**: WindowServer CGS Connection Event Injection (Channel 3) **cannot command third-party applications to reflow their internal views or reallocate their backing surfaces**.

---

## 3. Caveats

- **Native Fullscreen / Split View Tiling Spaces**: WindowServer supports native Split View spaces (`kCGSSpaceTiled = 4`) and Stage Manager dividers via `_XSpaceMoveSpacersToPoint` (MIG `30421`) and `kSLSCoordinatedTileResizeNotificationName`. However, this mechanism requires applications to adopt Apple's native Split View protocol and fullscreen spaces (`kCGSTagFullScreenTileCapable`), and does not apply to arbitrary floating or tiled desktop windows for third-party apps like Google Chrome, Commander One, or terminal emulators.
- **In-Process Injection Independence**: This investigation focused strictly on Channel 3 (WindowServer CGS Connection Event Injection & SkyLight Private Geometry). It did not evaluate in-process dylib injection (Channel 1) or raw client-side accessibility Mach IPC (Channel 2), which operate directly inside or against the target application process.

---

## 4. Conclusion

1. **Why CGS/SkyLight bounds resizing does not reflow client views**: WindowServer is an output compositor, not an application layout engine. It does not possess an RPC interface to command client view reflows.
2. **Event Opcodes**: CGS notification `807` (`WindowResized`) and `806` (`WindowMoved`) exist for external observers with a 4-byte `wid` payload. Client event queues support `NSEventTypeAppKitDefined = 13` with `NSEventSubtypeWindowMoved = 4`, but possess **no resize subtype**.
3. **Universal Owner Event Injection Feasibility**: MIG routine `30123` (`SLSPostNotificationToConnection`) successfully injects notifications in sub-10 microseconds without crashing clients, but is **100% ineffective** for triggering view reflow because clients do not listen to notification `807`.
4. **Mach MIG Catalog Audit**: No routine in `_CGXCGXServices_subsystem` (30000+), `_CGXCGXWindowServer_subsystem` (32000+), or `_WSXServicesRelocated_subsystem` (33000+) commands client view reflow.
5. **Channel 3 Viability**: Channel 3 is **unviable** for native view layout resizing.

---

## 5. Recommended Implementation Strategy

To eliminate texture squashing in OmniBlack without public Accessibility APIs:

1. **Primary Recommendation (Channel 1 — In-Process Mach Injection)**:
   In this SIP-disabled arm64e environment, OmniBlack should obtain target application task ports (`task_for_pid`) and inject a minimalist runtime helper (`libomnireflow.dylib`):
   - In Cocoa/AppKit applications: dispatch `-[NSWindow setFrame:display:]` directly on the main thread.
   - In Chromium/Electron applications: invoke `RenderWidgetHostViewMac::SetSize` or `[NSWindow setFrame:]`.
   - This produces native Auto Layout reflow and allocates a true 1:1 crisp `IOSurface` at target tile dimensions with zero texture distortion.

2. **Secondary Recommendation (Channel 2 — Raw AX Mach IPC / MIG)**:
   If in-process dylib injection is avoided for specific processes, interact directly with the target process's accessibility Mach port via raw Mach messages, bypassing the slow, thread-blocking public `AXUIElementSetAttributeValue` wrappers in `HIServices.framework`.

3. **SkyLight's Correct Architectural Role**:
   Retain `SLSTransaction` for atomic compositor batching, layer ordering, and dynamic animation transforms, but remove the steady-state `scaleX/scaleY` hardware downscaling transform once true client view reflow is executed.

---

## 6. Verification Method

To independently reproduce and verify every finding in this report:

1. **Verify Missing AppKit Registrations via DYLD Interposer**:
   ```bash
   clang -dynamiclib -o /tmp/libcgs_tracer.dylib /tmp/cgs_tracer.c -framework CoreGraphics -F /System/Library/PrivateFrameworks -framework SkyLight
   DYLD_INSERT_LIBRARIES=/tmp/libcgs_tracer.dylib /tmp/test_appkit
   ```
   *Expected*: Shows AppKit registering for 26 notification codes; confirms zero registrations for 806 or 807.

2. **Verify Live Injection Behavior on Chrome, Safari, Calendar, Commander One**:
   Run the benchmark script:
   ```bash
   swift -e '
   import Foundation
   import CoreGraphics
   typealias SLSPostNotificationToConnectionFunc = @convention(c) (UInt32, UnsafeRawPointer, Int, UInt32) -> CGError
   typealias CGSGetWindowBoundsFunc = @convention(c) (Int32, UInt32, UnsafeMutablePointer<CGRect>) -> CGError
   let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
   let postFn = unsafeBitCast(dlsym(handle, "SLSPostNotificationToConnection")!, to: SLSPostNotificationToConnectionFunc.self)
   let getBounds = unsafeBitCast(dlsym(handle, "CGSGetWindowBounds")!, to: CGSGetWindowBoundsFunc.self)
   let mainCid = unsafeBitCast(dlsym(handle, "SLSMainConnectionID")!, to: (@convention(c) () -> Int32).self)()

   // Chrome: WID 1085, CID 1068723
   var bBefore = CGRect.zero; _ = getBounds(mainCid, 1085, &bBefore)
   var wid: UInt32 = 1085
   let err = postFn(807, &wid, 4, 1068723)
   usleep(100_000)
   var bAfter = CGRect.zero; _ = getBounds(mainCid, 1085, &bAfter)
   print("Return: \(err.rawValue), Before: \(bBefore), After: \(bAfter), Reflowed: \(bBefore != bAfter)")
   '
   ```
   *Expected*: `Return: 0, Before: (1302.0, 595.0, 500.0, 375.0), After: (1302.0, 595.0, 500.0, 375.0), Reflowed: false`.

3. **Examine Detailed Technical Survey**:
   Review `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_13_3/survey.md`.
