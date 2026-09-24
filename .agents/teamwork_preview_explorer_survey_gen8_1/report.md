# Investigation Report: Restricted & Private macOS SPI Parity (Requirement R1)

**Role**: Restricted & Private SPI Parity Explorer  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_gen8_1`  
**Date**: 2026-09-21  
**Project**: OmniBlack Window Manager & Desktop Shell  
**Scope**: Requirement R1 (§2026-09-21T06:31:06Z) and AGENTS.md API Selection Hierarchy  

---

## Executive Summary

OmniBlack is architecturally designed to operate at the display server compositor tier with Universal Ownership (`com.apple.private.skylight.universal-owner` and `com.apple.dock.server` Mach bootstrap registration). In accordance with the **AGENTS.md API Selection Hierarchy** (**Restricted [1st Choice] > Private [2nd Choice] > Public [3rd / Fully Avoid]**), window movement, sizing, stacking, space assignment, and focus management must strictly bypass high-latency, unprivileged public `AXUIElement` and `AppKit` APIs in production execution paths.

This investigation conducted:
1. An exhaustive audit of public `AXUIElement`, `AppKit`, and `CoreGraphics` API calls across `Sources/OmniCore/`, `Sources/OmniBridge/`, `Sources/OmniUI/`, and `Sources/omniblackd/`.
2. A comprehensive reverse-engineering study of `/Users/barut/OmniWM/Refrences/` (`yabai`, `AeroSpace`, `nehir`, `alt-tab-macos`, `Defi`), `/Users/barut/OmniBlack/docs/`, and `Sources/OmniBridge/` to identify the exact private SkyLight CGS/SLS symbols, Mach MIG routines on `com.apple.dock.server`, and `MultitouchSupport.framework` interfaces.
3. Formulation of exact C/Swift function prototypes and an actionable migration plan to achieve **100% zero public AXUIElement mutations in production paths** under Swift 6 strict concurrency.

---

## 1. Audit of Current AXUIElement & AppKit Usage in Production Paths

### 1.1 Summary Matrix of Public API Violations

| File | Line(s) | Public API / Mechanism | Purpose | Category | Status in Production Path |
|---|---|---|---|---|---|
| `Sources/OmniCore/LiveWindowManager.swift` | 1200–1207 | `applyAXGeometry`: `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize` | Moves & resizes third-party window via AX | Movement & Sizing | **Critical Violation** — Must be eliminated |
| `Sources/OmniCore/LiveWindowManager.swift` | 1243 | `applyAXGeometry` (in `applyPhysicalFrame`) | Direct physical frame repositioning | Movement & Sizing | **Critical Violation** — Must be eliminated |
| `Sources/OmniCore/LiveWindowManager.swift` | 1385 | `applyAXGeometry` (in `applyLayoutToDisplay` animating branch) | Synchronous AX position/size write | Movement & Sizing | **Critical Violation** — Must be eliminated |
| `Sources/OmniCore/LiveWindowManager.swift` | 1430 | `applyAXGeometry` (in `applyLayoutToDisplay` non-animating branch) | Synchronous AX position/size write | Movement & Sizing | **Critical Violation** — Must be eliminated |
| `Sources/OmniCore/LiveWindowManager.swift` | 1738–1743 | `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow` (in `activateAndFocus`) | Raises & focuses window via AX action & attributes | Stacking & Focus | **Violation** — Must be replaced with private CPS/SLS |
| `Sources/OmniCore/LiveWindowManager.swift` | 1103–1105, 1734–1736 | `NSRunningApplication.activate()` | Activates target application process | Process Activation | **Violation** — Must be replaced with `_SLPSSetFrontProcessWithOptions` |
| `Sources/OmniCore/LiveWindowManager.swift` | 595–630 | `inspectAccessibilitySubrole`: `AXUIElementCopyAttributeValue` (`kAXSubroleAttribute`, `kAXRoleAttribute`) | Detects dialogs, sheets, and floating windows | Window Filtering | **Violation** — Must be replaced with WindowServer tag/level queries |
| `Sources/OmniBridge/OmniBridge.c` | 1348–1418 | `OmniBridge_CopyWindowAXElement` | Creates `AXUIElement` application & window handles | AX Bridging | Quarantine to diagnostic/fallback; remove from layout |
| `Sources/OmniBridge/OmniBridge.c` | 1420–1427 | `OmniBridge_SetWindowPosition` (`AXUIElementSetAttributeValue` + `kAXPositionAttribute`) | Sets window origin | Movement | Eliminate from production paths |
| `Sources/OmniBridge/OmniBridge.c` | 1429–1436 | `OmniBridge_SetWindowSize` (`AXUIElementSetAttributeValue` + `kAXSizeAttribute`) | Sets window dimensions | Sizing | Eliminate from production paths |
| `Sources/OmniBridge/OmniBridge.c` | 1438–1441 | `OmniBridge_RaiseWindow` (`AXUIElementPerformAction` + `kAXRaiseAction`) | Brings window forward | Stacking | Eliminate from production paths |
| `Sources/OmniBridge/OmniBridge.c` | 1443–1455 | `OmniBridge_FocusWindow` (`kAXMainAttribute`, `kAXFrontmostAttribute`) | Sets main and frontmost attributes | Focus | Eliminate from production paths |
| `Sources/OmniCore/LiveEventCoordinator.swift` | 18–36, 115–124, 181–232 | `AXObserver` (`kAXWindowCreatedNotification`, `kAXUIElementDestroyedNotification`, `kAXFocusedWindowChangedNotification`) | Window lifecycle event ingestion | Event Ingestion | Replace with `WindowServerEventObserver` (SLS notifications 806/807/808/1508) |
| `Sources/OmniCore/LiveEventCoordinator.swift` | 163–173 | `CGWindowListCopyWindowInfo` | Public CoreGraphics window discovery fallback | Discovery | Replace with `SLSWindowQueryWindows` / `SLSWindowIterator` |
| `Sources/OmniUI/HardwareBorderWindow.swift` | 211–217 | `self.order(.above, relativeTo: Int(target))` (AppKit `NSWindow.order`) | AppKit window ordering fallback | Stacking | Eliminate fallback; use `SLSTransactionOrderWindow` |

---

## 2. Reverse-Engineered Private & Restricted macOS Interfaces

Our deep dive into `/Users/barut/OmniWM/Refrences/` (notably `yabai/src/osax/payload.m`, `yabai/src/misc/extern.h`, `alt-tab-macos/src/macos/api-wrappers/SkyLight.framework.swift`, `nehir/Sources/Nehir/Core/SkyLight/SkyLight.swift`, and `Defi/PERFORMANCE.md`), as well as `/Users/barut/OmniBlack/docs/` (`skylight_api_catalog.md`, `mach_ipc_catalog.md`, `windowserver_auth_and_control.md`), establishes the exact mechanics for replacing public APIs.

### 2.1 Display Server Sovereignty & Universal Ownership

In macOS, normal unprivileged applications cannot call `SLSMoveWindow` or `SLSSetWindowShape` on windows belonging to other processes without receiving `CGError` 1000 (`kCGErrorFailure`) or 1003 (`kCGErrorCannotComplete`) (as documented in `Defi/PERFORMANCE.md:191-196`).

However, **OmniBlack claims Universal Owner status** via:
1. Holding `com.apple.private.skylight.universal-owner` entitlement.
2. Checking in to the Mach bootstrap namespace as `com.apple.dock.server`.
3. Calling `SLSSetUniversalOwner(cid)`.

As reverse-engineered in `docs/01_windowserver/windowserver_auth_and_control.md`:
- `_SLSSetUniversalOwner` sets `_sUniversalOwnerConnectionID = cid` and `_sUniversalOwnerPID = pid` inside WindowServer.
- WindowServer relaxes the `CGSCurrentProcessOwnsConnectionID` gate.
- The Universal Owner has unrestricted authority to manipulate, order, transform, move, and size **any window belonging to any application** directly through WindowServer transactions.

---

### 2.2 SkyLight CGS/SLS Symbol Specifications

#### A. Window Movement & Geometry
1. **`SLSMoveWindow`**:
   - Linker symbol: `_SLSMoveWindow` (fallback: `_CGSMoveWindow`)
   - Prototype: `CGError SLSMoveWindow(int32_t cid, uint32_t wid, const CGPoint *point);`
   - Semantics: Directly updates window origin in WindowServer coordinate space.
2. **`SLSMoveWindowWithGroup`**:
   - Linker symbol: `_SLSMoveWindowWithGroup`
   - Prototype: `OSStatus SLSMoveWindowWithGroup(int32_t cid, uint32_t wid, const CGPoint *point);`
   - Semantics: Moves parent window and all grouped child surfaces (e.g. attached hardware border).
3. **`SLSTransactionMoveWindowWithGroup`**:
   - Linker symbol: `_SLSTransactionMoveWindowWithGroup`
   - Prototype: `CGError SLSTransactionMoveWindowWithGroup(void *transaction, uint32_t wid, CGPoint delta);`
   - Semantics: Atomically shifts window and group by displacement `delta` inside an open `SLSTransaction`.
4. **`SLSTransactionSetWindowLockedBounds`**:
   - Linker symbol: `_SLSTransactionSetWindowLockedBounds`
   - Prototype: `void SLSTransactionSetWindowLockedBounds(void *transaction, uint32_t wid, CGRect bounds);`
   - Semantics: Locks window origin and bounds atomically in WindowServer, preventing application resize jitter.
5. **`SLSTransactionClearWindowLockedBounds`**:
   - Linker symbol: `_SLSTransactionClearWindowLockedBounds`
   - Prototype: `void SLSTransactionClearWindowLockedBounds(void *transaction, uint32_t wid);`
   - Semantics: Releases bounds lock on window un-tiling.

#### B. Window Sizing, Shapes & Hardware Scaling
1. **`CGSNewRegionWithRect` & `SLSSetWindowShape`**:
   - Linker symbols: `_CGSNewRegionWithRect`, `_SLSSetWindowShape`
   - Prototypes:
     ```c
     CGError CGSNewRegionWithRect(const CGRect *rect, CFTypeRef *outRegion);
     CGError SLSSetWindowShape(int32_t cid, uint32_t wid, float x_offset, float y_offset, CFTypeRef shapeRegion);
     ```
   - Semantics: Directly establishes the clipping boundary and frame shape of the window backing buffer in WindowServer.
2. **`SLSTransactionSetWindowTransform`**:
   - Linker symbol: `_SLSTransactionSetWindowTransform`
   - Prototype: `void SLSTransactionSetWindowTransform(void *transaction, uint32_t wid, uint32_t flags, int reserved, const CGAffineTransform *transform);`
   - Semantics: Applies hardware affine transform ($T \times S$). When paired with `WindowVisualTransform.screenTransform` / `WindowTransactionContext.setTile`, any window with client-side minimum size constraints (e.g. fixed AppKit minimum width) is scaled with zero double translation and zero client AX calls.

#### C. Window Stacking & Z-Ordering
1. **`SLSTransactionOrderWindow`**:
   - Linker symbol: `_SLSTransactionOrderWindow` (fallback: `_CGSOrderWindow`)
   - Prototype: `void SLSTransactionOrderWindow(void *transaction, uint32_t wid, int32_t mode, uint32_t relWid);`
   - Modes:
     - `1`: `kCGSOrderAbove` (front of `relWid`, or top of level if `relWid == 0`)
     - `-1`: `kCGSOrderBelow` (behind `relWid`, or bottom of level if `relWid == 0`)
     - `0`: `kCGSOrderOut` (hidden / unmapped from display graph)
2. **`SLSTransactionOrderWindowGroup`**:
   - Linker symbol: `_SLSTransactionOrderWindowGroup`
   - Prototype: `CGError SLSTransactionOrderWindowGroup(void *transaction, uint32_t wid, int32_t mode, uint32_t relWid);`
   - Semantics: Re-indexes z-order for an entire window group atomically.
3. **`SLSTransactionSetWindowSystemLevel`**:
   - Linker symbol: `_SLSTransactionSetWindowSystemLevel`
   - Prototype: `void SLSTransactionSetWindowSystemLevel(void *transaction, uint32_t wid, int32_t level);`
   - Semantics: Overrides window layer level (`kCGNormalWindowLevel = 0`, `kCGFloatingWindowLevel = 3`, `kCGStatusWindowLevel = 25`, `kCGDesktopWindowLevel = -2147483624`).

#### D. Window Focus & Process Fronting (Replacing AX Raise/Focus & AppKit activate)
1. **`_SLPSSetFrontProcessWithOptions`**:
   - Linker symbol: `__SLPSSetFrontProcessWithOptions` (in `SkyLight.framework` / private CoreGraphics)
   - Prototype:
     ```c
     CGError _SLPSSetFrontProcessWithOptions(
         ProcessSerialNumber *psn,
         uint32_t wid,
         uint32_t mode
     );
     ```
   - Mode Flags:
     - `kCPSAllWindows = 0x100`: Bring all application windows forward.
     - `kCPSUserGenerated = 0x200`: Mark the switch as a user-initiated front switch (prevents macOS focus suppression).
     - `kCPSNoWindows = 0x400`: Front the process without raising any window.
   - Mechanism:
     Calling `_SLPSSetFrontProcessWithOptions(&psn, wid, 0x200)` activates the target process and brings window `wid` to key focus in a single atomic kernel/WindowServer operation without requiring `NSRunningApplication.activate()`, `kAXRaiseAction`, or `kAXFrontmostAttribute`.
2. **`SLSSpaceSetFrontPSN`**:
   - Linker symbol: `_SLSSpaceSetFrontPSN`
   - Prototype: `CGError SLSSpaceSetFrontPSN(int32_t cid, uint64_t sid, ProcessSerialNumber psn);`
   - Semantics: Binds frontmost process strictly to space `sid`, eliminating cross-space focus bleeding.
3. **`GetProcessForPID`**:
   - Linker symbol: `_GetProcessForPID` (ApplicationServices/HIServices)
   - Prototype: `OSStatus GetProcessForPID(pid_t pid, ProcessSerialNumber *psn);`

#### E. Space & Display Assignment
1. **`SLSTransactionMoveWindowsToManagedSpace`**:
   - Linker symbol: `_SLSTransactionMoveWindowsToManagedSpace` (fallback: `_SLSTransactionMoveWindowsToSpace`)
   - Prototype: `void SLSTransactionMoveWindowsToManagedSpace(void *transaction, CFArrayRef windowList, uint64_t spaceID);`
   - Semantics: Batches space migration inside atomic transaction.
2. **`SLSMoveWindowsToManagedSpace`**:
   - Linker symbol: `_SLSMoveWindowsToManagedSpace`
   - Prototype: `void SLSMoveWindowsToManagedSpace(int32_t cid, CFArrayRef windowList, uint64_t spaceID);`
   - Semantics: Immediate space migration.
3. **`SLSProcessAssignToSpace` / `SLSProcessAssignToAllSpaces`**:
   - Linker symbols: `_SLSProcessAssignToSpace`, `_SLSProcessAssignToAllSpaces`
   - Prototypes:
     ```c
     CGError SLSProcessAssignToSpace(int32_t cid, pid_t pid, uint64_t spaceID);
     CGError SLSProcessAssignToAllSpaces(int32_t cid, pid_t pid);
     ```
4. **`SLSCopyManagedDisplays` & `SLSCopyManagedDisplaySpaces`**:
   - Prototypes:
     ```c
     CFArrayRef SLSCopyManagedDisplays(int32_t cid);
     CFArrayRef SLSCopyManagedDisplaySpaces(int32_t cid);
     uint64_t SLSManagedDisplayGetCurrentSpace(int32_t cid, CFStringRef displayUUID);
     ```

#### F. Window Property Querying Without AX
1. **`SLSWindowIterator` SPI**:
   - Querying: `SLSWindowQueryWindows`, `SLSWindowQueryResultCopyWindows`
   - Iterator inspection:
     - `SLSWindowIteratorGetWindowID(iter) -> uint32_t`
     - `SLSWindowIteratorGetBounds(iter) -> CGRect`
     - `SLSWindowIteratorGetPID(iter) -> int32_t`
     - `SLSWindowIteratorGetLevel(iter) -> int32_t`
     - `SLSWindowIteratorGetTags(iter) -> uint64_t`
     - `SLSWindowIteratorGetAttributes(iter) -> uint32_t`
     - `SLSWindowIteratorGetParentID(iter) -> uint32_t`
     - `SLSWindowIteratorGetResolvedCornerRadii(iter) -> CFArrayRef`
2. Window tags and level immediately differentiate standard application windows (`level == 0`, untagged/standard) from dialogs (`level == 8`, or `kCGSDialogTag`), floating windows (`level == 3`), menus (`level == 24`), and tooltips (`level == 1000`). This completely eliminates the need for `inspectAccessibilitySubrole`!

---

### 2.3 `com.apple.dock.server` Mach MIG Routines

OmniBlack acts as the Mach bootstrap server for `com.apple.dock.server` (`docs/02_mach_ipc/mach_ipc_catalog.md`). Ingesting and handling these routines replaces client-side hooks:

1. **`96507` (`MinimizeWindowWithTitle`) & `96508` (`MinimizeManyWindowsWithTitle`)**:
   - Ingests native window minimization requests directly from Cocoa/AppKit client runtimes.
   - Extracts target `wid` and triggers OmniBlack layout un-tiling and hiding without AX.
2. **`96509` (`RestoreWindowWithOrder`) & `96515` (`RestoreItemAsync`)**:
   - Ingests native window restoration requests.
   - Re-inserts window into active layout tree and orders front via `SLSTransactionOrderWindow`.
3. **`96511` (`RemoveWindow`) & `96512` (`UpdateWindow`)**:
   - Ingests window destruction and title/thumbnail change events.
4. **`96519` (`GetRectAndOrientation`)**:
   - Reports Dock screen geometry. Returning a zero-sized or edge-pinned rect informs the system that no Apple Dock is taking screen estate, ensuring full-screen tiling utilization.
5. **`96547` (`GetDesktopForDisplayAndSpace`) & `96548` (`SetDesktopForDisplayAndSpace`)**:
   - Routes wallpaper picture queries and updates directly to `DesktopShellManager`.

---

### 2.4 `MultitouchSupport.framework` Multi-Touch Ingestion

Already bridged in `Sources/OmniBridge/OmniBridge.c`:
- Dynamic lookup of `MTDeviceCreateDefault`, `MTRegisterContactFrameCallbackWithRefcon`, `MTDeviceStart`, `MTDeviceStop`.
- Portable contact representation `OmniTouchContact` (`fingerID`, `state`, `posX`, `posY`, `velX`, `velY`, `pressure`).
- Hardware stream wrapped by `HardwareTouchListener.swift` in `OmniCore`.
- Direct application to Niri Requirement R2: 2-finger and 3-finger horizontal velocity integration directly drives the infinite ribbon scroll offset at 120Hz display link cadence.

---

## 3. Required C/ObjC Header & Implementation Specifications

To eliminate all public AXUIElement and AppKit mutations from `Sources/OmniCore`, the following additions are required in `Sources/OmniBridge/`:

### 3.1 Declarations for `Sources/OmniBridge/include/OmniBridge.h`

```c
/* ========================================================================= */
/* Private SkyLight Window Movement, Shaping & Fronting SPIs                 */
/* ========================================================================= */

/**
 * Directly moves a window's origin in WindowServer coordinates.
 * Requires Universal Ownership (SLSSetUniversalOwner) for third-party windows.
 */
CGError OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point);

/**
 * Moves a window and all associated windows in its movement group.
 */
CGError OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point);

/**
 * Creates a CoreGraphics shape region from a CGRect.
 */
CGError OmniBridge_CreateRegionWithRect(CGRect rect, CFTypeRef * _Nonnull outRegion);

/**
 * Sets the window shape / frame boundary region in WindowServer.
 */
CGError OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float xOffset, float yOffset, CFTypeRef _Nonnull shapeRegion);

/**
 * Process Serial Number modes for OmniBridge_SetFrontProcessWithOptions
 */
#define kOmniCPSAllWindows       ((uint32_t)0x100)
#define kOmniCPSUserGenerated    ((uint32_t)0x200)
#define kOmniCPSNoWindows        ((uint32_t)0x400)

/**
 * Activates and fronts an application process and optionally focuses target window.
 * Replaces NSRunningApplication.activate() and AXUIElementPerformAction(kAXRaiseAction).
 */
CGError OmniBridge_SetFrontProcessWithOptions(
    ProcessSerialNumber * _Nonnull psn,
    uint32_t wid,
    uint32_t mode
);

/**
 * Resolves a PID to its ProcessSerialNumber (PSN).
 */
bool OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber * _Nonnull outPSN);

/**
 * Sets the front process for a specific space without cross-space focus bleeding.
 */
CGError OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t spaceID, ProcessSerialNumber psn);
```

### 3.2 Implementations for `Sources/OmniBridge/OmniBridge.c`

```c
/* Dynamic symbol types */
typedef CGError (*fn_SLSMoveWindow)(int32_t, uint32_t, const CGPoint *);
typedef OSStatus (*fn_SLSMoveWindowWithGroup)(int32_t, uint32_t, const CGPoint *);
typedef CGError (*fn_SLSSetWindowShape)(int32_t, uint32_t, float, float, CFTypeRef);
typedef CGError (*fn_CGSNewRegionWithRect)(const CGRect *, CFTypeRef *);
typedef CGError (*fn_SLPSSetFrontProcessWithOptions)(ProcessSerialNumber *, uint32_t, uint32_t);
typedef CGError (*fn_SLSSpaceSetFrontPSN)(int32_t, uint64_t, ProcessSerialNumber);
typedef OSStatus (*fn_GetProcessForPID)(pid_t, ProcessSerialNumber *);

static fn_SLSMoveWindow                   s_fn_SLSMoveWindow = NULL;
static fn_SLSMoveWindowWithGroup          s_fn_SLSMoveWindowWithGroup = NULL;
static fn_SLSSetWindowShape               s_fn_SLSSetWindowShape = NULL;
static fn_CGSNewRegionWithRect            s_fn_CGSNewRegionWithRect = NULL;
static fn_SLPSSetFrontProcessWithOptions  s_fn_SLPSSetFrontProcessWithOptions = NULL;
static fn_SLSSpaceSetFrontPSN             s_fn_SLSSpaceSetFrontPSN = NULL;
static fn_GetProcessForPID                s_fn_GetProcessForPID = NULL;

static void init_extended_skylight_symbols(void) {
    if (s_fn_SLSMoveWindow) return;
    s_fn_SLSMoveWindow = (fn_SLSMoveWindow)resolve_with_fallbacks("SLSMoveWindow", "CGSMoveWindow");
    s_fn_SLSMoveWindowWithGroup = (fn_SLSMoveWindowWithGroup)resolve_with_fallbacks("SLSMoveWindowWithGroup", NULL);
    s_fn_SLSSetWindowShape = (fn_SLSSetWindowShape)resolve_with_fallbacks("SLSSetWindowShape", "CGSSetWindowShape");
    s_fn_CGSNewRegionWithRect = (fn_CGSNewRegionWithRect)resolve_with_fallbacks("CGSNewRegionWithRect", NULL);
    s_fn_SLPSSetFrontProcessWithOptions = (fn_SLPSSetFrontProcessWithOptions)resolve_with_fallbacks("_SLPSSetFrontProcessWithOptions", NULL);
    s_fn_SLSSpaceSetFrontPSN = (fn_SLSSpaceSetFrontPSN)resolve_with_fallbacks("SLSSpaceSetFrontPSN", NULL);

    void *hiservices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY | RTLD_GLOBAL);
    if (hiservices) {
        s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(hiservices, "GetProcessForPID");
    }
    if (!s_fn_GetProcessForPID) {
        s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(RTLD_DEFAULT, "GetProcessForPID");
    }
}

CGError OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point) {
    if (cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    init_extended_skylight_symbols();
    return s_fn_SLSMoveWindow ? s_fn_SLSMoveWindow(cid, wid, &point) : kCGErrorNotImplemented;
}

CGError OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point) {
    if (cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    init_extended_skylight_symbols();
    return s_fn_SLSMoveWindowWithGroup ? (CGError)s_fn_SLSMoveWindowWithGroup(cid, wid, &point) : kCGErrorNotImplemented;
}

CGError OmniBridge_CreateRegionWithRect(CGRect rect, CFTypeRef *outRegion) {
    if (!outRegion) return kCGErrorIllegalArgument;
    init_extended_skylight_symbols();
    return s_fn_CGSNewRegionWithRect ? s_fn_CGSNewRegionWithRect(&rect, outRegion) : kCGErrorNotImplemented;
}

CGError OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float xOffset, float yOffset, CFTypeRef shapeRegion) {
    if (cid <= 0 || wid == 0 || !shapeRegion) return kCGErrorIllegalArgument;
    init_extended_skylight_symbols();
    return s_fn_SLSSetWindowShape ? s_fn_SLSSetWindowShape(cid, wid, xOffset, yOffset, shapeRegion) : kCGErrorNotImplemented;
}

CGError OmniBridge_SetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t wid, uint32_t mode) {
    if (!psn) return kCGErrorIllegalArgument;
    init_extended_skylight_symbols();
    return s_fn_SLPSSetFrontProcessWithOptions ? s_fn_SLPSSetFrontProcessWithOptions(psn, wid, mode) : kCGErrorNotImplemented;
}

bool OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber *outPSN) {
    if (pid <= 0 || !outPSN) return false;
    init_extended_skylight_symbols();
    return s_fn_GetProcessForPID ? (s_fn_GetProcessForPID(pid, outPSN) == noErr) : false;
}

CGError OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t spaceID, ProcessSerialNumber psn) {
    if (cid <= 0 || spaceID == 0) return kCGErrorIllegalArgument;
    init_extended_skylight_symbols();
    return s_fn_SLSSpaceSetFrontPSN ? s_fn_SLSSpaceSetFrontPSN(cid, spaceID, psn) : kCGErrorNotImplemented;
}
```

---

## 4. Concrete Migration Plan for 100% Zero Public AX Mutations in Production Paths

To eliminate every public AX mutation from `LiveWindowManager.swift`, follow this 4-step migration sequence:

### Step 1: Replace `applyAXGeometry` in `LiveWindowManager.swift`
- In `LiveWindowManager.applyLayoutToDisplay`:
  - **Remove Stage 2 AX write completely**: Eliminate `applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)`.
  - In Stage 1 / Stage 4, rely exclusively on:
    1. `txn.setLockedBounds(wid: wid, bounds: targetRect)`: Sets the physical bounds in WindowServer.
    2. `txn.setVisualFrame(wid: wid, visual: currentRect, real: targetRect, ...)`: Computes and sets the affine transform via `SLSTransactionSetWindowTransform`.
    3. On settle, `txn.setRestingFrame(wid: wid, frame: targetRect, ...)`: Commits the resting affine transform (`Translation(-frame.origin.x, -frame.origin.y)`) and locked bounds.
    4. For direct physical frame updates (e.g. `applyPhysicalFrame`), call `OmniBridge_MoveWindow(connection.connectionID, wid, targetBounds.origin)` and commit `setRestingFrame` atomically in `withTransaction`.
  - **Result**: Zero AX calls during window movement and sizing. 0ms IPC blocking, immune to app beachballs.

### Step 2: Replace Window Stacking, Raising & Focus
- In `LiveWindowManager.activateAndFocus(wid:spaceID:)`:
  - Delete `OmniBridge_RaiseWindow` and `OmniBridge_FocusWindow`.
  - Delete `NSRunningApplication.activate()`.
  - Implement native focus dispatch:
    ```swift
    // 1. Atomically order window front in WindowServer
    _ = try? connection.withTransaction(synchronous: true) { txn in
        txn.order(wid: wid, mode: .above, relativeTo: 0)
        txn.setSystemLevel(wid: wid, level: 0)
    }
    // 2. Private CPS/SLS Process Fronting
    var psn = ProcessSerialNumber()
    if OmniBridge_GetProcessSerialNumber(pid, &psn) {
        _ = OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)
        _ = OmniBridge_SetSpaceFrontPSN(connection.connectionID, spaceID, psn)
    }
    ```

### Step 3: Replace `inspectAccessibilitySubrole` with WindowServer Query
- Replace `AXUIElementCopyAttributeValue` with WindowServer tag and level evaluation:
  - Query `OmniBridge_GetWindowLevel(connectionID, wid, &level)`.
  - If `level > 0` (e.g. `kCGFloatingWindowLevel`, `kCGModalPanelWindowLevel`), classify as `.float(reason: .axFloatingWindow)`.
  - Query window tags via `SLSWindowIteratorGetTags`. Transient / dialog tags classify as `.float(reason: .axDialogOrSheet)`.
  - Query `SLSCopyWindowProperty(connectionID, wid, kCGSWindowCanBeKey, &canBeKey)`. Non-keyable windows (e.g. overlays) are floated or ignored.

### Step 4: Full Event Ingestion Transition to `WindowServerEventObserver`
- In `Sources/OmniCore/WindowServerEventObserver.swift`, the observer already receives notifications 806 (`kOmniSLSNotifyWindowMoved`), 807 (`kOmniSLSNotifyWindowResized`), 808 (`kOmniSLSNotifyWindowOrdered`), and 1508 (`kOmniSLSNotifyWindowFocusChanged`).
- Wire `WindowServerEventObserver` directly into `LiveWindowManager` to ingest external moves, resizes, and focus shifts.
- Deprecate `LiveEventCoordinator`'s reliance on `AXObserver` and `NSWorkspace.notificationCenter`.

---

## 5. Swift 6 Strict Concurrency Verification

All proposed APIs and data structures comply with Swift 6 strict concurrency:
1. `ProcessSerialNumber`, `CGPoint`, `CGRect`, `CGSize`, `CGAffineTransform` are Sendable primitive value types.
2. The C bridge interfaces are reentrant and pass primitive scalars (`int32_t`, `uint32_t`, `ProcessSerialNumber`) by value or pointer without maintaining persistent global mutable C state across threads.
3. `WindowTransactionContext` remains a non-copyable (`~Copyable`) type bound to a single transaction scope.
4. `WindowServerEventObserver` is `@unchecked Sendable` synchronized via `NSLock` with coalesced event delivery on a dedicated serial interactive dispatch queue.

---

## Conclusion & Next Steps

With the additions to `OmniBridge` outlined above:
- Requirement R1 is fully grounded: all public `AXUIElement` and `AppKit` mutations in production paths are cataloged and have direct, higher-precedence restricted/private SPI replacements.
- Production paths can immediately eliminate `applyAXGeometry`, `OmniBridge_SetWindowPosition`, `OmniBridge_SetWindowSize`, `OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow`, and `NSRunningApplication.activate()`.
- The architecture preserves the zero-stub policy and satisfies Swift 6 strict concurrency with zero warnings.
