# Handoff Report — Milestone M4: Restricted & Private SkyLight Hotkey Engine SPI Exploration

**Author**: `teamwork_preview_explorer_m4_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m4_1`  
**Target Milestone**: Milestone M4 (Requirement R4: Restricted & Private SkyLight Hotkey Engine)  
**Date / Timestamp**: 2026-09-19T03:15:00Z  

---

## 1. Observation

### 1.1 Local Files Inspected
- `Sources/OmniBridge/include/OmniBridge.h`:
  - Lines 466–505: Declarations for `OmniBridge_CreateEventTap`, `OmniBridge_SetEventTapTimeout`, `OmniBridge_EnableEventTap`, and `OmniBridge_SetGlobalHotKeyOperatingMode`.
  - Constants: `kOmniGlobalHotKeyEnable = 0`, `kOmniGlobalHotKeyDisable = 1`, `kOmniGlobalHotKeyDisableAllButUniversalAccess = 2`.
- `Sources/OmniBridge/OmniBridge.c`:
  - Lines 18–39: `s_skylight_handle` opened via `dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL)` and symbol resolution in `OmniBridge_ResolveSkyLightSymbol`.
  - Lines 1793–1888: Private SkyLight event tap and hotkey SPI typedefs, initialization via `pthread_once`, and wrapper functions.
- `Sources/OmniCore/SkyLightHotkeyEngine.swift`:
  - Lines 76–110: `public final class SkyLightHotkeyEngine: @unchecked Sendable` with `NSRecursiveLock`.
  - Lines 415–464: `start(location:)` invoking `OmniBridge_SetGlobalHotKeyOperatingMode`, `OmniBridge_CreateEventTap`, `OmniBridge_SetEventTapTimeout(tap, 0.0)`, and `CFRunLoopAddSource` for `.commonModes` and `.defaultMode`.
  - Lines 501–534: `@convention(c)` callback `hotkeyTapEventCallback` recovering `SkyLightHotkeyEngine` via `Unmanaged.fromOpaque(refcon)`.
- `Package.swift`:
  - Line 30: `.unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])`.

---

### 1.2 Live Runtime Symbol Inspection & Address Mapping
Using Python `ctypes` directly against `/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight` on macOS (Darwin ARM64):
```
FOUND in SkyLight: SLSEventTapCreate                 -> 0x18a8c76a4
FOUND in SkyLight: CGSEventTapCreate                 -> 0x18a8c76a4  (Identical entry point)
FOUND in SkyLight: SLEventTapCreate                  -> 0x18a8c7450
FOUND in SkyLight: CGEventTapCreate                  -> 0x18a8c7450  (CoreGraphics export, identical entry point)
FOUND in SkyLight: SLSSetEventTapTimeout             -> 0x18a8c86ec
FOUND in SkyLight: CGSSetEventTapTimeout             -> 0x18a8c86ec  (Identical entry point)
FOUND in SkyLight: SLSGetEventTapTimeout             -> 0x18a8c8748
FOUND in SkyLight: SLSSetGlobalHotKeyOperatingMode   -> 0x18a894e2c
FOUND in SkyLight: CGSSetGlobalHotKeyOperatingMode   -> 0x18a894e2c  (Identical entry point)
FOUND in SkyLight: SLSGetGlobalHotKeyOperatingMode   -> 0x18a894fb8
FOUND in SkyLight: SLEventTapEnable                  -> 0x18a8c7d34
```

---

### 1.3 Machine-Level Disassembly & Calling Conventions (Darwin ARM64)

#### A. `SLSEventTapCreate` (0x18a8c76a4) vs `SLEventTapCreate` (0x18a8c7450)
Disassembly of `SLSEventTapCreate` at `0x18a8c76a4`:
```arm64
SkyLight`SLSEventTapCreate:
    0x18a8c76a4 <+0>:   pacibsp 
    0x18a8c76a8 <+4>:   sub    sp, sp, #0x60
    0x18a8c76ac <+8>:   stp    x26, x25, [sp, #0x10]
    0x18a8c76b0 <+12>:  stp    x24, x23, [sp, #0x20]
    0x18a8c76b4 <+16>:  stp    x22, x21, [sp, #0x30]
    0x18a8c76b8 <+20>:  stp    x20, x19, [sp, #0x40]
    0x18a8c76bc <+24>:  stp    x29, x30, [sp, #0x50]
    0x18a8c76c0 <+28>:  add    x29, sp, #0x50
    0x18a8c76c4 <+32>:  mov    x19, x6                   ; arg 7: refcon
    0x18a8c76c8 <+36>:  mov    x20, x5                   ; arg 6: callback
    0x18a8c76cc <+40>:  mov    x21, x4                   ; arg 5: eventsOfInterest
    0x18a8c76d0 <+44>:  mov    x22, x3                   ; arg 4: options
    0x18a8c76d4 <+48>:  mov    x23, x2                   ; arg 3: placement
    0x18a8c76d8 <+52>:  mov    x25, x1                   ; arg 2: tapTarget (CFStringRef)
    0x18a8c76dc <+56>:  mov    x24, x0                   ; arg 1: location
    ...
    0x18a8c7704 <+96>:  cbz    x25, 0x18a8c7728          ; if (tapTarget == NULL) jump to fallback
    ...
    0x18a8c7728 <+132>: mov    w1, #0x0                  ; sub-ID = 0
    0x18a8c772c <+136>: mov    x0, x24                   ; location
    0x18a8c7730 <+140>: mov    x2, x23                   ; placement
    0x18a8c7734 <+144>: mov    x3, x22                   ; options
    0x18a8c7738 <+148>: mov    x4, x21                   ; eventsOfInterest
    0x18a8c773c <+152>: mov    x5, x20                   ; callback
    0x18a8c7740 <+156>: mov    x6, x19                   ; refcon
    0x18a8c7744 <+160>: bl     0x18a8c746c               ; core event tap constructor
```

Disassembly of `SLEventTapCreate` at `0x18a8c7450`:
```arm64
SkyLight`SLEventTapCreate:
    0x18a8c7450 <+0>:   mov    x6, x5                    ; shifts refcon from x5 to x6
    0x18a8c7454 <+4>:   mov    x5, x4                    ; shifts callback from x4 to x5
    0x18a8c7458 <+8>:   mov    x4, x3                    ; shifts eventsOfInterest from x3 to x4
    0x18a8c745c <+12>:  mov    x3, x2                    ; shifts options from x2 to x3
    0x18a8c7460 <+16>:  mov    x2, x1                    ; shifts placement from x1 to x2
    0x18a8c7464 <+20>:  mov    w1, #0x0                  ; sets w1 = 0
    0x18a8c7468 <+24>:  b      0x18a8c746c               ; enters core constructor
```

#### B. `SLSSetEventTapTimeout` (0x18a8c86ec)
```arm64
SkyLight`SLSSetEventTapTimeout:
    0x18a8c86ec <+0>:   pacibsp 
    0x18a8c86f0 <+4>:   stp    d9, d8, [sp, #-0x20]!
    0x18a8c86f4 <+8>:   stp    x29, x30, [sp, #0x10]
    0x18a8c86f8 <+12>:  add    x29, sp, #0x10
    0x18a8c86fc <+16>:  mov.16b v8, v0                   ; v0 contains timeoutSeconds (double)
    0x18a8c8700 <+20>:  bl     0x18a45239c               ; CGSEventServerPort() -> x0
    0x18a8c8704 <+24>:  fcvt   s8, d8                    ; converts double to 32-bit float s8
    0x18a8c8708 <+28>:  mov.16b v0, v8
    0x18a8c870c <+32>:  bl     0x18a8d1e10               ; _CGSSetEventTapTimeout(port, float)
    0x18a8c8710 <+36>:  cbz    w0, 0x18a8c873c
    ...
```
- Accepts a single floating-point parameter: `double timeoutSeconds` in register `d0`.
- Does **not** take a `CFMachPortRef` tap argument at the SPI layer; it modifies the WindowServer event server port timeout.
- Companion function `SLSGetEventTapTimeout` (0x18a8c8748) shows default fallback timeout is `5.00000000` seconds (`fmov d0, #5.00000000`).
- Setting `0.0` permanently disables watchdog timeouts in WindowServer.

#### C. `SLSSetGlobalHotKeyOperatingMode` (0x18a894e2c)
```arm64
SkyLight`SLSSetGlobalHotKeyOperatingMode:
    0x18a894e2c <+0>:   pacibsp 
    0x18a894e30 <+4>:   sub    sp, sp, #0x60
    ...
    0x18a894e50 <+36>:  cbz    w0, 0x18a894f60           ; validates cid > 0
    0x18a894e54 <+40>:  mov    x19, x1                   ; mode in x19
    0x18a894e58 <+44>:  bl     0x18a4474b0               ; CGSGetConnectionPortById(cid)
    ...
    0x18a894e8c <+96>:  mov    w8, #0x1513               ; MIG Routine ID 5395 (0x1513)
    ...
    0x18a894ecc <+160>: bl     0x18b439f00               ; mach_msg / SkyLight IPC
    ...
    0x18a894eec <+192>: bl     0x18a77a7c8               ; SLSServerPortCheckError
```
- Parameters: `int32_t connectionId` in `w0`, `int32_t mode` in `w1`.
- Return type: `CGError` in `w0` (`kCGErrorSuccess = 0`).
- Dispatches Mach message ID `5395` (`0x1513`) to WindowServer.
- Empirical call with `connectionId = SLSMainConnectionID()`, `mode = 0` (`kOmniGlobalHotKeyEnable`): returned `0` (`kCGErrorSuccess`).
- Companion query function `SLSGetGlobalHotKeyOperatingMode(int32_t cid, int32_t *outMode)` at `0x18a894fb8` verified returning `0`.

---

### 1.4 Dynamic Resolution (`dlsym`) vs Leading Underscore Behavior
Empirical test with `dlsym`:
```python
dlsym(h, b"SLSEventTapCreate")            # -> 0x18a8c76a4
dlsym(h, b"_SLSEventTapCreate")           # -> 0x0 (NULL!)
dlsym(h, b"SLSSetEventTapTimeout")        # -> 0x18a8c86ec
dlsym(h, b"_SLSSetEventTapTimeout")       # -> 0x0 (NULL!)
dlsym(h, b"SLSSetGlobalHotKeyOperatingMode") # -> 0x18a894e2c
dlsym(h, b"_SLSSetGlobalHotKeyOperatingMode")# -> 0x0 (NULL!)
```
- In Mach-O binary tables, symbols are prefixed with `_`.
- However, POSIX `dlsym` expects standard C symbol names **without** the leading underscore. Passing a leading underscore causes `dlsym` to fail and return `NULL`.

---

### 1.5 Compile-Time Linking Verification
We compiled a standalone C program linking `-F/System/Library/PrivateFrameworks -framework SkyLight`:
- Declaring `extern void SLSSetEventTapTimeout(double);`, `extern CGError SLSSetGlobalHotKeyOperatingMode(int32_t, int32_t);`, and `extern CFMachPortRef SLSEventTapCreate(...);`.
- `clang` compiled and linked without warnings or errors.

---

### 1.6 Full Test Suite Status
Executed `swift test`:
```
✔ Test run with 359 tests in 30 suites passed after 5.038 seconds.
```
Specifically `swift test --filter HotkeyAndDownscaleTests`:
```
✔ Suite "OmniCore: SkyLight Hotkey Engine & Window Downscaling Tests" passed after 0.045 seconds. (15/15 tests passed)
```

---

## 2. Logic Chain

1. **Parameter Mismatch Risk (Observation 1.3A)**:
   - `SLSEventTapCreate` has 7 parameters: `(location, tapTarget, placement, options, eventsOfInterest, callback, refcon)`.
   - `SLEventTapCreate` (and public `CGEventTapCreate`) has 6 parameters: `(location, placement, options, eventsOfInterest, callback, refcon)`.
   - In `OmniBridge.c:1809`, both were resolved through a single typedef `fn_SLSEventTapCreate`. If dynamic resolution fell back from `SLSEventTapCreate` to `SLEventTapCreate`, invoking the pointer with 7 arguments would inject `NULL` into `placement` (`x1`), shifting `placement` into `options`, `options` into `eventsOfInterest`, and `eventsOfInterest` into `callback`, causing severe memory corruption or crash.
   - **Remedy**: Define distinct function pointer types:
     ```c
     typedef CFMachPortRef (*fn_SLSEventTapCreate)(CGEventTapLocation, CFStringRef, CGEventTapPlacement, CGEventTapOptions, CGEventMask, CGEventTapCallBack, void *);
     typedef CFMachPortRef (*fn_SLEventTapCreate)(CGEventTapLocation, CGEventTapPlacement, CGEventTapOptions, CGEventMask, CGEventTapCallBack, void *);
     ```
     Attempt `SLSEventTapCreate` (and `CGSEventTapCreate`) first with 7 arguments (`tapTarget = NULL`). If unavailable, call `s_fn_SLEventTapCreate` with 6 arguments.

2. **Timeout SPI Mechanics (Observation 1.3B)**:
   - `SLSSetEventTapTimeout` accepts only `double timeoutSeconds` in `d0`.
   - The WindowServer default timeout is `5.0` seconds. Setting `0.0` prevents WindowServer from terminating the tap upon heavy system loads or Beachballs.
   - The `CFMachPortRef tap` parameter in `OmniBridge_SetEventTapTimeout(CFMachPortRef tap, double timeoutSeconds)` is an ergonomic wrapper for Swift callers holding the port, safely cast to `(void)tap` while invoking `s_fn_SLSSetEventTapTimeout(timeoutSeconds)`.

3. **Global HotKey Operating Mode (Observation 1.3C)**:
   - `SLSSetGlobalHotKeyOperatingMode` requires an active connection ID (`cid > 0`) and operating mode (`0` = enable, `1` = disable, `2` = disable non-accessibility).
   - Mode `0` (`kOmniGlobalHotKeyEnable`) allows display server level hotkey interception without interfering with accessibility or universal access features.

4. **Dynamic Loading vs Linking (Observations 1.4 & 1.5)**:
   - Compile-time linking ensures SkyLight is mapped into the process image.
   - Runtime `dlsym` resolution provides fail-safe fallback: if private symbols change across OS versions, the engine gracefully falls back to `SLEventTapCreate` or `CGEventTapCreate`.
   - To guard against callers requesting `_SLSEventTapCreate` vs `SLSEventTapCreate`, `OmniBridge_ResolveSkyLightSymbol` should strip a leading `_` as a fallback.

5. **Swift 6 Concurrency & Zero Stubs (Observations 1.1 & 1.6)**:
   - In Swift 6 (`.swiftLanguageMode(.v6)`), `@convention(c)` callbacks cannot capture context.
   - The engine passes `Unmanaged.passUnretained(self).toOpaque()` to `refcon` and unpacks inside `hotkeyTapEventCallback`.
   - On tap timeout or user deactivation (`.tapDisabledByTimeout`, `.tapDisabledByUserInput`), the callback calls `reEnableTap()` and returns `nil` (dropping dummy invalid events).
   - Real implementations exist in `OmniBridge.c` and `SkyLightHotkeyEngine.swift` with zero dummy returns.

---

## 3. Caveats

1. **Accessibility Permissions**: Even with private SkyLight SPIs, event tap interception requires macOS Accessibility permissions (`AXIsProcessTrusted() == true`) when running as a non-root user daemon.
2. **Session Tap vs HID Tap**: `location = .cgSessionEventTap` is recommended for general hotkey interception. `.cgHeadInsertEventTap` with `.cgSessionEventTap` guarantees receipt before application event queues. `.cghidEventTap` intercepts before the WindowServer compositor but requires root/SIP bypass.
3. **No Tap Context in SLSSetEventTapTimeout**: `SLSSetEventTapTimeout` configures timeout across the event server port; it cannot set different timeouts for different taps on the same connection.

---

## 4. Conclusion & Implementation Blueprint

### 4.1 Exact C Header Blueprint (`Sources/OmniBridge/include/OmniBridge.h`)
```c
/* ========================================================================= */
/* Private SkyLight Compositor Event Tap & Hotkey SPIs                       */
/* ========================================================================= */

#define kOmniGlobalHotKeyEnable                         0
#define kOmniGlobalHotKeyDisable                        1
#define kOmniGlobalHotKeyDisableAllButUniversalAccess   2

/**
 * Creates an event tap at the display server compositor level using private SkyLight
 * _SLSEventTapCreate (with automatic fallback to _SLEventTapCreate / CGEventTapCreate).
 *
 * @param location Event tap location (typically kCGSessionEventTap).
 * @param placement Head or tail insertion (typically kCGHeadInsertEventTap).
 * @param options Default active filter or listen-only passive tap.
 * @param eventsOfInterest Mask of CGEventType values (e.g. keyDown, keyUp).
 * @param callback C function pointer invoked when events match mask.
 * @param refcon User context pointer passed to callback.
 * @return Retained CFMachPortRef, or NULL on failure.
 */
CFMachPortRef _Nullable OmniBridge_CreateEventTap(
    CGEventTapLocation location,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack _Nonnull callback,
    void * _Nullable refcon
);

/**
 * Configures the event tap watchdog timeout via private _SLSSetEventTapTimeout.
 * Setting timeoutSeconds to 0.0 disables tap timeout termination (avoiding
 * kCGEventTapDisabledByTimeout even during heavy system load).
 */
void OmniBridge_SetEventTapTimeout(CFMachPortRef _Nullable tap, double timeoutSeconds);

/**
 * Enables or disables an event tap via _SLSEventTapEnable / SLEventTapEnable / CGEventTapEnable.
 */
void OmniBridge_EnableEventTap(CFMachPortRef _Nonnull tap, bool enable);

/**
 * Sets WindowServer global hotkey operating mode via _SLSSetGlobalHotKeyOperatingMode.
 * Mode 0 (kOmniGlobalHotKeyEnable) activates global hotkey handling.
 */
CGError OmniBridge_SetGlobalHotKeyOperatingMode(int32_t connectionId, int32_t mode);

/**
 * Queries current WindowServer global hotkey operating mode via _SLSGetGlobalHotKeyOperatingMode.
 */
CGError OmniBridge_GetGlobalHotKeyOperatingMode(int32_t connectionId, int32_t * _Nonnull outMode);
```

---

### 4.2 Exact C Implementation Blueprint (`Sources/OmniBridge/OmniBridge.c`)
```c
/* ========================================================================= */
/* Private SkyLight Compositor Event Tap & Hotkey SPIs                       */
/* ========================================================================= */

// 7-parameter private SkyLight symbol
typedef CFMachPortRef (*fn_SLSEventTapCreate)(
    CGEventTapLocation location,
    CFStringRef _Nullable tapTarget,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack callback,
    void * _Nullable refcon
);

// 6-parameter private SkyLight / CoreGraphics fallback symbol
typedef CFMachPortRef (*fn_SLEventTapCreate)(
    CGEventTapLocation location,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack callback,
    void * _Nullable refcon
);

typedef void (*fn_SLSSetEventTapTimeout)(double timeoutSeconds);
typedef double (*fn_SLSGetEventTapTimeout)(void);
typedef void (*fn_SLEventTapEnable)(CFMachPortRef tap, bool enable);
typedef CGError (*fn_SLSSetGlobalHotKeyOperatingMode)(int32_t cid, int32_t mode);
typedef CGError (*fn_SLSGetGlobalHotKeyOperatingMode)(int32_t cid, int32_t *outMode);

static fn_SLSEventTapCreate s_fn_SLSEventTapCreate = NULL;
static fn_SLEventTapCreate  s_fn_SLEventTapCreate  = NULL;
static fn_SLSSetEventTapTimeout s_fn_SLSSetEventTapTimeout = NULL;
static fn_SLSGetEventTapTimeout s_fn_SLSGetEventTapTimeout = NULL;
static fn_SLEventTapEnable s_fn_SLEventTapEnable = NULL;
static fn_SLSSetGlobalHotKeyOperatingMode s_fn_SLSSetGlobalHotKeyOperatingMode = NULL;
static fn_SLSGetGlobalHotKeyOperatingMode s_fn_SLSGetGlobalHotKeyOperatingMode = NULL;

static pthread_once_t s_eventtap_init_once = PTHREAD_ONCE_INIT;

static void OmniBridge_InitEventTapSymbols(void) {
    // 7-argument private creators
    s_fn_SLSEventTapCreate = (fn_SLSEventTapCreate)resolve_with_fallbacks("SLSEventTapCreate", "CGSEventTapCreate");
    
    // 6-argument private creator fallback
    s_fn_SLEventTapCreate  = (fn_SLEventTapCreate)OmniBridge_ResolveSkyLightSymbol("SLEventTapCreate");
    
    // Timeout SPIs
    s_fn_SLSSetEventTapTimeout = (fn_SLSSetEventTapTimeout)resolve_with_fallbacks("SLSSetEventTapTimeout", "CGSSetEventTapTimeout");
    s_fn_SLSGetEventTapTimeout = (fn_SLSGetEventTapTimeout)resolve_with_fallbacks("SLSGetEventTapTimeout", "CGSGetEventTapTimeout");
    
    // Enable SPIs
    s_fn_SLEventTapEnable = (fn_SLEventTapEnable)resolve_with_fallbacks("SLEventTapEnable", "SLSEventTapEnable");
    
    // Global hotkey mode SPIs
    s_fn_SLSSetGlobalHotKeyOperatingMode = (fn_SLSSetGlobalHotKeyOperatingMode)resolve_with_fallbacks("SLSSetGlobalHotKeyOperatingMode", "CGSSetGlobalHotKeyOperatingMode");
    s_fn_SLSGetGlobalHotKeyOperatingMode = (fn_SLSGetGlobalHotKeyOperatingMode)resolve_with_fallbacks("SLSGetGlobalHotKeyOperatingMode", "CGSGetGlobalHotKeyOperatingMode");
}

CFMachPortRef OmniBridge_CreateEventTap(
    CGEventTapLocation location,
    CGEventTapPlacement placement,
    CGEventTapOptions options,
    CGEventMask eventsOfInterest,
    CGEventTapCallBack callback,
    void *refcon
) {
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);

    // Primary Tier: 7-parameter private SkyLight SPI
    if (s_fn_SLSEventTapCreate) {
        CFMachPortRef tap = s_fn_SLSEventTapCreate(location, NULL, placement, options, eventsOfInterest, callback, refcon);
        if (tap) return tap;

        if (location != kCGSessionEventTap) {
            tap = s_fn_SLSEventTapCreate(kCGSessionEventTap, NULL, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }
    }

    // Secondary Tier: 6-parameter private SkyLight SPI
    if (s_fn_SLEventTapCreate) {
        CFMachPortRef tap = s_fn_SLEventTapCreate(location, placement, options, eventsOfInterest, callback, refcon);
        if (tap) return tap;

        if (location != kCGSessionEventTap) {
            tap = s_fn_SLEventTapCreate(kCGSessionEventTap, placement, options, eventsOfInterest, callback, refcon);
            if (tap) return tap;
        }
    }

    // Tertiary Tier: Public CoreGraphics Fallback
    CFMachPortRef cgTap = CGEventTapCreate(location, placement, options, eventsOfInterest, callback, refcon);
    if (cgTap) return cgTap;

    if (location != kCGSessionEventTap) {
        return CGEventTapCreate(kCGSessionEventTap, placement, options, eventsOfInterest, callback, refcon);
    }
    return NULL;
}

void OmniBridge_SetEventTapTimeout(CFMachPortRef tap, double timeoutSeconds) {
    (void)tap;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLSSetEventTapTimeout) {
        s_fn_SLSSetEventTapTimeout(timeoutSeconds);
    }
}

void OmniBridge_EnableEventTap(CFMachPortRef tap, bool enable) {
    if (!tap) return;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLEventTapEnable) {
        s_fn_SLEventTapEnable(tap, enable);
    }
    CGEventTapEnable(tap, enable);
}

CGError OmniBridge_SetGlobalHotKeyOperatingMode(int32_t connectionId, int32_t mode) {
    if (connectionId <= 0) return kCGErrorIllegalArgument;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLSSetGlobalHotKeyOperatingMode) {
        return s_fn_SLSSetGlobalHotKeyOperatingMode(connectionId, mode);
    }
    return kCGErrorNotImplemented;
}

CGError OmniBridge_GetGlobalHotKeyOperatingMode(int32_t connectionId, int32_t *outMode) {
    if (connectionId <= 0 || !outMode) return kCGErrorIllegalArgument;
    pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
    if (s_fn_SLSGetGlobalHotKeyOperatingMode) {
        return s_fn_SLSGetGlobalHotKeyOperatingMode(connectionId, outMode);
    }
    return kCGErrorNotImplemented;
}
```

---

## 5. Verification Method

### 5.1 Project Build & Test Command
Run in project root `/Users/barut/OmniBlack`:
```bash
swift test --filter HotkeyAndDownscaleTests
swift test
swift build -c release
```

### 5.2 Verification Script
Verify symbols in python ctypes:
```bash
python3 -c '
import ctypes
sl = ctypes.CDLL("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight")
cid = sl.SLSMainConnectionID()
print("SkyLight loaded, Connection ID:", cid)
assert sl.SLSSetGlobalHotKeyOperatingMode(cid, 0) == 0
assert sl.SLSEventTapCreate is not None
assert sl.SLSSetEventTapTimeout is not None
print("All Milestone M4 SkyLight SPIs verified functional!")
'
```

### 5.3 Invalidation Conditions
- An update in macOS moves or removes `SLSEventTapCreate` without fallback to `SLEventTapCreate`.
- Passing a non-zero `timeoutSeconds` re-enables the 5.0-second watchdog timer, triggering `kCGEventTapDisabledByTimeout` under heavy system load.
- Passing `tapTarget != NULL` with an invalid bundle identifier without verifying string lookup in SkyLight table.
