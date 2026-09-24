# Implementation Plan: Sources/OmniBridge Private SkyLight Dynamic Bindings

**Target Milestone**: M1 (Restricted & Private SPI Parity — Features 1, 2, 3, 4, 5)  
**Author**: teamwork_preview_explorer_m1_gen8_1  
**Target Module**: `Sources/OmniBridge` (`OmniBridge.h` and `OmniBridge.c`)  
**Date**: 2026-09-21  
**Status**: Formulated & Ready for Implementation  

---

## 1. Executive Summary & Objective

In accordance with the **AGENTS.md API Selection Hierarchy** (**Restricted [1st Choice] > Private [2nd Choice] > Public [3rd Choice / Fully Avoid]**), OmniBlack eliminates all public `AXUIElement` and `AppKit` mutations from production window management execution paths. 

Currently, `Sources/OmniCore/LiveWindowManager.swift` contains legacy paths relying on `AXUIElementSetAttributeValue` (`applyAXGeometry` at lines 1200–1207, 1243, 1385, 1430), `AXUIElementPerformAction(kAXRaiseAction)` / `AXUIElementSetAttributeValue(kAXFrontmostAttribute)` (`OmniBridge_RaiseWindow`, `OmniBridge_FocusWindow` at lines 1738–1743), and `NSRunningApplication.activate()` (lines 1103, 1734).

To achieve 100% zero public AX mutations and sub-millisecond, beachball-immune window operations, `Sources/OmniBridge` must expose private SkyLight CGS/SLS symbols and Process Manager SPIs:
1. `_SLSMoveWindow` (fallback: `_CGSMoveWindow`)
2. `_SLSMoveWindowWithGroup` (fallback: `_CGSMoveWindowWithGroup`)
3. `_SLSSetWindowShape` (fallback: `_CGSSetWindowShape`)
4. `_CGSNewRegionWithRect` (fallback: `_SLSNewRegionWithRect`)
5. `_SLPSSetFrontProcessWithOptions` (fallback: `SLPSSetFrontProcessWithOptions`)
6. `_GetProcessForPID` (lookup in `HIServices.framework` / `RTLD_DEFAULT`)
7. `SLSSpaceSetFrontPSN` (fallback: `CGSSpaceSetFrontPSN`)

This plan provides the exact C function prototypes, function pointer typedefs, resolution logic, thread-safety architecture, error translation, and Swift 6 strict concurrency bindings.

---

## 2. Dynamic Loading & Symbol Resolution Architecture

### 2.1 Symbol Resolution & Fallback Matrix

| Public C Wrapper Function | Dynamic Symbol(s) Checked | Framework Library | Fallback Symbol / Strategy |
|---|---|---|---|
| `OmniBridge_MoveWindow` | `SLSMoveWindow` | `SkyLight.framework` | `CGSMoveWindow` |
| `OmniBridge_MoveWindowWithGroup` | `SLSMoveWindowWithGroup` | `SkyLight.framework` | `CGSMoveWindowWithGroup` -> `SLSMoveWindow` |
| `OmniBridge_SetWindowShape` | `SLSSetWindowShape` | `SkyLight.framework` | `CGSSetWindowShape` |
| `OmniBridge_CreateRegionWithRect` | `CGSNewRegionWithRect` | `SkyLight.framework` | `SLSNewRegionWithRect` |
| `OmniBridge_SetFrontProcessWithOptions` | `_SLPSSetFrontProcessWithOptions` | `SkyLight.framework` / `RTLD_DEFAULT` | `SLPSSetFrontProcessWithOptions` |
| `OmniBridge_GetProcessSerialNumber` | `GetProcessForPID` | `HIServices.framework` | `_GetProcessForPID` / `RTLD_DEFAULT` |
| `OmniBridge_SetSpaceFrontPSN` | `SLSSpaceSetFrontPSN` | `SkyLight.framework` | `CGSSpaceSetFrontPSN` |

### 2.2 Thread Safety & Caching Guarantees
- **Initialization via `pthread_once`**: All symbol resolution is centralized inside `OmniBridge_InitAllSymbolsInternal()` executed under `pthread_once(&s_symbols_init_once, OmniBridge_InitAllSymbolsInternal)`. This ensures that dynamic lookups (`dlsym`) execute exactly once across the process lifecycle, with zero data races or spinlocks across multi-threaded callers (such as background IPC tasks or display link threads).
- **Prefix Resiliency**: `OmniBridge_ResolveSkyLightSymbol` already handles leading underscores by testing both stripped (`lookup_name`) and original (`name`) symbol identifiers against `SkyLight` and `RTLD_DEFAULT`.
- **HIServices Dynamic Resolution**: `GetProcessForPID` is resolved by first probing `HIServices.framework` (`/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices`) and falling back to `RTLD_DEFAULT`.
- **Universal Owner Preconditions**: When `OmniBridge_SetUniversalOwner(cid)` is active, WindowServer relaxes per-connection ownership checks, permitting `SLSMoveWindow` and `SLSSetWindowShape` to manipulate third-party client windows without returning `kCGErrorFailure` (1000) or `kCGErrorCannotComplete` (1003).

---

## 3. Detailed C Header Specification (`OmniBridge.h`)

Append the following declarations to `Sources/OmniBridge/include/OmniBridge.h` before the `#pragma clang diagnostic pop` (around line 588):

```c
/* ========================================================================= */
/* Private SkyLight Window Movement, Shaping & Fronting SPIs                 */
/* ========================================================================= */

/**
 * Process Serial Number modes for OmniBridge_SetFrontProcessWithOptions
 */
#define kOmniCPSAllWindows       ((uint32_t)0x100)
#define kOmniCPSUserGenerated    ((uint32_t)0x200)
#define kOmniCPSNoWindows        ((uint32_t)0x400)

/**
 * Directly moves a window origin in WindowServer coordinate space.
 * Requires Universal Ownership (SLSSetUniversalOwner) for third-party windows.
 *
 * @param cid WindowServer connection ID.
 * @param wid Target window ID.
 * @param point Target origin in screen points.
 * @return kCGErrorSuccess on success, or CGError code.
 */
CGError OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point);

/**
 * Moves a window and all associated child surfaces in its movement group.
 *
 * @param cid WindowServer connection ID.
 * @param wid Target parent window ID.
 * @param point Target origin in screen points.
 * @return noErr (0) on success, or OSStatus/CGError code.
 */
OSStatus OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point);

/**
 * Sets the window shape / frame boundary region in WindowServer.
 *
 * @param cid WindowServer connection ID.
 * @param wid Target window ID.
 * @param xOffset X offset of shape region.
 * @param yOffset Y offset of shape region.
 * @param shapeRegion Shape region created via OmniBridge_CreateRegionWithRect.
 * @return kCGErrorSuccess on success, or CGError code.
 */
CGError OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float xOffset, float yOffset, CFTypeRef _Nonnull shapeRegion);

/**
 * Creates a CoreGraphics shape region from a CGRect.
 * Ownership: Follows CoreFoundation Create Rule (+1 retain count). Caller must CFRelease when done.
 *
 * @param rect Bounding rectangle for the region.
 * @return Retained CFTypeRef shape region, or NULL if rect is empty or symbol is unavailable.
 */
CFTypeRef _Nullable OmniBridge_CreateRegionWithRect(CGRect rect);

/**
 * Activates and fronts an application process and optionally focuses target window.
 * Replaces NSRunningApplication.activate() and AXUIElementPerformAction(kAXRaiseAction).
 *
 * @param psn Pointer to target application ProcessSerialNumber.
 * @param wid Target window ID to front (or 0 for application-level fronting).
 * @param mode CPS mode flags (e.g. kOmniCPSUserGenerated).
 * @return kCGErrorSuccess on success, or CGError code.
 */
CGError OmniBridge_SetFrontProcessWithOptions(
    ProcessSerialNumber * _Nonnull psn,
    uint32_t wid,
    uint32_t mode
);

/**
 * Resolves a UNIX PID to its Carbon/ProcessManager ProcessSerialNumber (PSN).
 *
 * @param pid Process ID of target application.
 * @param outPSN Output pointer to receive ProcessSerialNumber.
 * @return noErr (0) on success, or OSStatus error code.
 */
OSStatus OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber * _Nonnull outPSN);

/**
 * Binds the frontmost application process strictly to a managed space ID,
 * preventing cross-space focus bleeding during workspace switches.
 *
 * @param cid WindowServer connection ID.
 * @param spaceID Managed space ID.
 * @param psn ProcessSerialNumber of the front application.
 * @return kCGErrorSuccess on success, or CGError code.
 */
CGError OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t spaceID, ProcessSerialNumber psn);
```

Add backward compatibility aliases under `/* DockBridge Backward Compatibility Aliases */`:
```c
#define DockBridge_MoveWindow                 OmniBridge_MoveWindow
#define DockBridge_MoveWindowWithGroup        OmniBridge_MoveWindowWithGroup
#define DockBridge_SetWindowShape             OmniBridge_SetWindowShape
#define DockBridge_CreateRegionWithRect       OmniBridge_CreateRegionWithRect
#define DockBridge_SetFrontProcessWithOptions OmniBridge_SetFrontProcessWithOptions
#define DockBridge_GetProcessSerialNumber     OmniBridge_GetProcessSerialNumber
#define DockBridge_SetSpaceFrontPSN           OmniBridge_SetSpaceFrontPSN
```

---

## 4. Detailed C Implementation Specification (`OmniBridge.c`)

### 4.1 Function Pointer Typedefs & Storage
Add to the typedefs block (around line 86 of `Sources/OmniBridge/OmniBridge.c`):
```c
typedef CGError (*fn_SLSMoveWindow)(int32_t, uint32_t, const CGPoint *);
typedef OSStatus (*fn_SLSMoveWindowWithGroup)(int32_t, uint32_t, const CGPoint *);
typedef CGError (*fn_SLSSetWindowShape)(int32_t, uint32_t, float, float, CFTypeRef);
typedef CGError (*fn_CGSNewRegionWithRect)(const CGRect *, CFTypeRef *);
typedef CGError (*fn_SLPSSetFrontProcessWithOptions)(ProcessSerialNumber *, uint32_t, uint32_t);
typedef OSStatus (*fn_GetProcessForPID)(pid_t, ProcessSerialNumber *);
typedef CGError (*fn_SLSSpaceSetFrontPSN)(int32_t, uint64_t, ProcessSerialNumber);

static fn_SLSMoveWindow                   s_fn_SLSMoveWindow = NULL;
static fn_SLSMoveWindowWithGroup          s_fn_SLSMoveWindowWithGroup = NULL;
static fn_SLSSetWindowShape               s_fn_SLSSetWindowShape = NULL;
static fn_CGSNewRegionWithRect            s_fn_CGSNewRegionWithRect = NULL;
static fn_SLPSSetFrontProcessWithOptions  s_fn_SLPSSetFrontProcessWithOptions = NULL;
static fn_GetProcessForPID                s_fn_GetProcessForPID = NULL;
static fn_SLSSpaceSetFrontPSN             s_fn_SLSSpaceSetFrontPSN = NULL;
```

### 4.2 Dynamic Symbol Resolution in `OmniBridge_InitAllSymbolsInternal`
Inside `OmniBridge_InitAllSymbolsInternal()` (around line 189):
```c
    s_fn_SLSMoveWindow = (fn_SLSMoveWindow)resolve_with_fallbacks("SLSMoveWindow", "CGSMoveWindow");
    s_fn_SLSMoveWindowWithGroup = (fn_SLSMoveWindowWithGroup)resolve_with_fallbacks("SLSMoveWindowWithGroup", "CGSMoveWindowWithGroup");
    s_fn_SLSSetWindowShape = (fn_SLSSetWindowShape)resolve_with_fallbacks("SLSSetWindowShape", "CGSSetWindowShape");
    s_fn_CGSNewRegionWithRect = (fn_CGSNewRegionWithRect)resolve_with_fallbacks("CGSNewRegionWithRect", "SLSNewRegionWithRect");
    s_fn_SLPSSetFrontProcessWithOptions = (fn_SLPSSetFrontProcessWithOptions)resolve_with_fallbacks("_SLPSSetFrontProcessWithOptions", "SLPSSetFrontProcessWithOptions");
    s_fn_SLSSpaceSetFrontPSN = (fn_SLSSpaceSetFrontPSN)resolve_with_fallbacks("SLSSpaceSetFrontPSN", "CGSSpaceSetFrontPSN");

    void *hiservices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY | RTLD_GLOBAL);
    if (hiservices) {
        s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(hiservices, "GetProcessForPID");
        if (!s_fn_GetProcessForPID) {
            s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(hiservices, "_GetProcessForPID");
        }
    }
    if (!s_fn_GetProcessForPID) {
        s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(RTLD_DEFAULT, "GetProcessForPID");
        if (!s_fn_GetProcessForPID) {
            s_fn_GetProcessForPID = (fn_GetProcessForPID)dlsym(RTLD_DEFAULT, "_GetProcessForPID");
        }
    }
```

### 4.3 Wrapper Implementations
Add following wrapper function implementations (around line 450):
```c
CGError OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point) {
    if (cid <= 0 || wid == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSMoveWindow) return kCGErrorNotImplemented;
    return s_fn_SLSMoveWindow(cid, wid, &point);
}

OSStatus OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point) {
    if (cid <= 0 || wid == 0) return (OSStatus)kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (s_fn_SLSMoveWindowWithGroup) {
        return s_fn_SLSMoveWindowWithGroup(cid, wid, &point);
    }
    if (s_fn_SLSMoveWindow) {
        return (OSStatus)s_fn_SLSMoveWindow(cid, wid, &point);
    }
    return (OSStatus)kCGErrorNotImplemented;
}

CGError OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float xOffset, float yOffset, CFTypeRef shapeRegion) {
    if (cid <= 0 || wid == 0 || !shapeRegion) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSSetWindowShape) return kCGErrorNotImplemented;
    return s_fn_SLSSetWindowShape(cid, wid, xOffset, yOffset, shapeRegion);
}

CFTypeRef OmniBridge_CreateRegionWithRect(CGRect rect) {
    if (CGRectIsNull(rect) || CGRectIsEmpty(rect) || rect.size.width <= 0 || rect.size.height <= 0) {
        return NULL;
    }
    ensure_symbols_initialized();
    if (!s_fn_CGSNewRegionWithRect) return NULL;
    CFTypeRef region = NULL;
    CGError err = s_fn_CGSNewRegionWithRect(&rect, &region);
    if (err == kCGErrorSuccess && region != NULL) {
        return region;
    }
    return NULL;
}

CGError OmniBridge_SetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t wid, uint32_t mode) {
    if (!psn) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLPSSetFrontProcessWithOptions) return kCGErrorNotImplemented;
    return s_fn_SLPSSetFrontProcessWithOptions(psn, wid, mode);
}

OSStatus OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber *outPSN) {
    if (pid <= 0 || !outPSN) return (OSStatus)kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_GetProcessForPID) return (OSStatus)kCGErrorNotImplemented;
    return s_fn_GetProcessForPID(pid, outPSN);
}

CGError OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t spaceID, ProcessSerialNumber psn) {
    if (cid <= 0 || spaceID == 0) return kCGErrorIllegalArgument;
    ensure_symbols_initialized();
    if (!s_fn_SLSSpaceSetFrontPSN) return kCGErrorNotImplemented;
    return s_fn_SLSSpaceSetFrontPSN(cid, spaceID, psn);
}
```

---

## 5. Downstream Integration in `Sources/OmniCore`

The implementation of these OmniBridge functions directly enables the elimination of all public AX calls in `LiveWindowManager.swift`:

### 5.1 Direct Physical Window Repositioning (`applyPhysicalFrame` & `applyLayoutToDisplay`)
In `LiveWindowManager.swift`:
- Replace `applyAXGeometry(wid: wid, pid: pid, targetBounds: targetRect)` with:
  ```swift
  let err = OmniBridge_MoveWindow(connection.connectionID, wid, targetRect.origin)
  if err != .success {
      // Locked bounds and affine visual transform fallback
      _ = try? connection.withTransaction(synchronous: false) { txn in
          txn.setLockedBounds(wid: wid, bounds: targetRect)
      }
  }
  ```
- Resizing without AX:
  ```swift
  if let shape = OmniBridge_CreateRegionWithRect(targetRect) {
      defer { CFRelease(shape) }
      _ = OmniBridge_SetWindowShape(connection.connectionID, wid, 0, 0, shape)
  }
  ```

### 5.2 Atomic Window Activation & Focus (`activateAndFocus`)
In `LiveWindowManager.swift` (lines 1730–1745):
- Eliminate `NSRunningApplication.activate()`, `OmniBridge_RaiseWindow`, and `OmniBridge_FocusWindow`.
- Implement native CPS/SLS dispatch:
  ```swift
  // 1. Re-order window above in WindowServer
  _ = try? connection.withTransaction(synchronous: true) { txn in
      txn.order(wid: wid, mode: .above, relativeTo: 0)
      txn.setSystemLevel(wid: wid, level: 0)
  }

  // 2. Private Process Manager Fronting (atomic user-generated focus)
  var psn = ProcessSerialNumber()
  if OmniBridge_GetProcessSerialNumber(pid, &psn) == noErr {
      _ = OmniBridge_SetFrontProcessWithOptions(&psn, wid, kOmniCPSUserGenerated)
      if spaceID > 0 {
          _ = OmniBridge_SetSpaceFrontPSN(connection.connectionID, spaceID, psn)
      }
  }
  ```

---

## 6. Swift 6 Strict Concurrency Compliance

- All new types and signatures are standard primitives (`Int32`, `UInt32`, `Float`, `CGPoint`, `CGRect`, `ProcessSerialNumber`).
- `ProcessSerialNumber` is a Sendable value type struct imported from ApplicationServices.
- `CFTypeRef` returns are safely encapsulated in local scopes and released deterministically via `defer { CFRelease(...) }`.
- C wrapper functions are reentrant, stateless, and do not mutate thread-unsafe shared memory.

---

## 7. Verification & Testing Strategy

1. **Compilation Check**:
   Run `swift build` and `swift build -c release` with `-strict-concurrency=complete` / `.swiftLanguageMode(.v6)` ensuring 0 warnings.
2. **Dedicated Unit Suite (`Tests/OmniCoreTests/OmniBridgePrivateSPITests.swift`)**:
   - Verify argument bounds checking (`wid == 0`, `cid <= 0`, `NULL` pointers return `kCGErrorIllegalArgument` / `(OSStatus)kCGErrorIllegalArgument`).
   - Verify `OmniBridge_CreateRegionWithRect` produces non-nil `CFTypeRef` for valid rectangles and correctly returns `nil` for empty rects.
   - Verify `OmniBridge_GetProcessSerialNumber(getpid(), &psn)` resolves current process PSN with `noErr` return code.
   - Verify concurrent reentrancy: 50 tasks concurrently querying `OmniBridge_GetProcessSerialNumber` and creating regions.
3. **Integration Verification**:
   Execute `omniblackd --probe-primitives` and confirm WindowServer transforms and Universal Owner operations succeed without AX fallback.
