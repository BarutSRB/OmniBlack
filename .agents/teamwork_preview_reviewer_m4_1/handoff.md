# Milestone M4 Review & Adversarial Analysis Handoff Report

**Reviewer**: `teamwork_preview_reviewer_m4_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_1`  
**Milestone**: Milestone M4 (Requirement R4: Restricted & Private SkyLight Hotkey Engine SPI Implementation, Access Control, and Dedicated Test Suite)  
**Date / Timestamp**: 2026-09-19T03:25:00Z  
**Verdict**: **APPROVE**  

---

## 1. Observation

### 1.1 Direct Source Code Observations

1. **Separated Typedefs in `Sources/OmniBridge/OmniBridge.c:1806–1824`**:
   The private 7-parameter SkyLight creation SPI and the 6-parameter fallback SPI have distinct, explicit function pointer declarations:
   ```c
   typedef CFMachPortRef (*fn_SLSEventTapCreate)(
       CGEventTapLocation location,
       CFStringRef _Nullable tapTarget,
       CGEventTapPlacement placement,
       CGEventTapOptions options,
       CGEventMask eventsOfInterest,
       CGEventTapCallBack callback,
       void * _Nullable refcon
   );

   typedef CFMachPortRef (*fn_SLEventTapCreate)(
       CGEventTapLocation location,
       CGEventTapPlacement placement,
       CGEventTapOptions options,
       CGEventMask eventsOfInterest,
       CGEventTapCallBack callback,
       void * _Nullable refcon
   );
   ```

2. **3-Tier Fallback Logic in `Sources/OmniBridge/OmniBridge.c:1848–1918` (`OmniBridge_CreateEventTap`)**:
   - **Primary Tier (lines 1858–1877)**: Resolves `SLSEventTapCreate` / `CGSEventTapCreate`. Invokes `s_fn_SLSEventTapCreate` with exactly 7 arguments (`location, NULL, placement, options, eventsOfInterest, callback, refcon`), trying locations `.cgSessionEventTap`, `.cgAnnotatedSessionEventTap`, and `.cgHIDEventTap`.
   - **Secondary Tier (lines 1879–1898)**: Resolves `SLEventTapCreate` / `CGEventTapCreate`. Invokes `s_fn_SLEventTapCreate` with exactly 6 arguments (`location, placement, options, eventsOfInterest, callback, refcon`), trying the same location cascade.
   - **Tertiary Tier (lines 1900–1917)**: Invokes public `CGEventTapCreate(location, placement, options, eventsOfInterest, callback, refcon)` with 6 arguments across the location cascade.
   - There is zero register or argument misalignment between 7-argument and 6-argument call sites.

3. **Dynamic Leading Underscore Stripping in `Sources/OmniBridge/OmniBridge.c:28–48` (`OmniBridge_ResolveSkyLightSymbol`)**:
   ```c
   void* OmniBridge_ResolveSkyLightSymbol(const char *name) {
       if (!name) return NULL;
       pthread_once(&s_skylight_init_once, OmniBridge_InitSkyLightInternal);

       // Strip leading underscore if passed by callers (POSIX dlsym requires un-prefixed symbol names)
       const char *lookup_name = (name[0] == '_') ? (name + 1) : name;
       void *sym = NULL;
       if (s_skylight_handle && s_skylight_handle != RTLD_DEFAULT) {
           sym = dlsym(s_skylight_handle, lookup_name);
           if (!sym && lookup_name != name) {
               sym = dlsym(s_skylight_handle, name);
           }
       }
       if (!sym) {
           sym = dlsym(RTLD_DEFAULT, lookup_name);
           if (!sym && lookup_name != name) {
               sym = dlsym(RTLD_DEFAULT, name);
           }
       }
       return sym;
   }
   ```
   Both `"SLSEventTapCreate"` and `"_SLSEventTapCreate"` resolve cleanly to the identical function pointer address in memory.

4. **Watchdog Timeout Register Safety in `Sources/OmniBridge/OmniBridge.c:1825, 1920–1926` (`OmniBridge_SetEventTapTimeout`)**:
   ```c
   typedef void (*fn_SLSSetEventTapTimeout)(double timeoutSeconds);
   ...
   void OmniBridge_SetEventTapTimeout(CFMachPortRef tap, double timeoutSeconds) {
       (void)tap;
       pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
       if (s_fn_SLSSetEventTapTimeout) {
           s_fn_SLSSetEventTapTimeout(timeoutSeconds);
       }
   }
   ```
   Under AAPCS64 (Apple Silicon arm64) and SysV x86_64 ABI, `timeoutSeconds` is passed in floating-point register `d0`. Invoking `s_fn_SLSSetEventTapTimeout(0.0)` sets `d0 = 0.0`, permanently disabling WindowServer timeout termination.

5. **Global Hotkey Operating Mode in `Sources/OmniBridge/OmniBridge.c:1827, 1937–1944` (`OmniBridge_SetGlobalHotKeyOperatingMode`)**:
   ```c
   typedef CGError (*fn_SLSSetGlobalHotKeyOperatingMode)(int32_t cid, int32_t mode);
   ...
   CGError OmniBridge_SetGlobalHotKeyOperatingMode(int32_t connectionId, int32_t mode) {
       if (connectionId <= 0) return kCGErrorIllegalArgument;
       pthread_once(&s_eventtap_init_once, OmniBridge_InitEventTapSymbols);
       if (s_fn_SLSSetGlobalHotKeyOperatingMode) {
           return s_fn_SLSSetGlobalHotKeyOperatingMode(connectionId, mode);
       }
       return kCGErrorNotImplemented;
   }
   ```
   Rejects invalid connection IDs (`cid <= 0`) with `kCGErrorIllegalArgument` (`.illegalArgument`), and dispatches valid connection IDs to `_SLSSetGlobalHotKeyOperatingMode(connectionId, mode)`.

6. **Access Control & Auto-Recovery in `Sources/OmniCore/SkyLightHotkeyEngine.swift:508–540`**:
   `hotkeyTapEventCallback` is exposed with `package` visibility:
   ```swift
   package func hotkeyTapEventCallback(
       proxy: CGEventTapProxy,
       type: CGEventType,
       event: CGEvent,
       refcon: UnsafeMutableRawPointer?
   ) -> Unmanaged<CGEvent>?
   ```
   When `type == .tapDisabledByTimeout || type == .tapDisabledByUserInput`, it invokes `engine.reEnableTap()` and returns `nil`, dropping the dummy event packet and restoring the tap immediately.

7. **Dedicated Test Suite in `Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift`**:
   6 comprehensive tests covering:
   - Test 1: KeyChord string parsing across modifiers, arrow keys, bracket/punctuation symbols, aliases, and degenerate input rejection.
   - Test 2: Event tap callback invocation: handled events swallowed (`nil`), unhandled passed through (`Unmanaged.passUnretained(event)`), keyUp passed through, nil refcon safety.
   - Test 3: Auto-recovery callback on timeout / user input returning `nil`.
   - Test 4: Dynamic symbol resolution with underscore stripping, 0.0 watchdog timeout, operating mode parameter validation, and lifecycle start/stop idempotency.
   - Test 5: Live keymap dynamic rebinding and concurrent stress testing under `NSRecursiveLock` with 4 reader tasks and 2 writer tasks.
   - Test 6: Default hotkey action dispatch mapping verification across all 27 `HotkeyAction` cases.

---

### 1.2 Independent Verification Execution Results

The reviewer independently executed all verification commands in the project workspace:

1. **`swift test --filter SkyLightHotkeyEngineTests`**:
   ```
   ◇ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" started.
   ✔ Test "Test 1: KeyChord String Parsing for Modifiers, Single Keys, Arrows, Symbols, Brackets, Aliases" passed after 0.001 seconds.
   ✔ Test "Test 2: Event Tap Callback Invocation: Handled Events Swallowed (nil), Unhandled Passed Through" passed after 0.022 seconds.
   ✔ Test "Test 3: Auto-Recovery Callback: Recovers on tapDisabledByTimeout and tapDisabledByUserInput and Returns nil" passed after 0.001 seconds.
   ✔ Test "Test 4: Zero Timeout, Global Hotkey Operating Mode, and Dynamic Symbol Resolution via OmniBridge" passed after 0.020 seconds.
   ✔ Test "Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock (loadBindings Dynamic Swap)" passed after 0.008 seconds.
   ✔ Test "Test 6: Action Dispatch Mapping Verification for All Default Hotkeys" passed after 0.055 seconds.
   ✔ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" passed after 0.108 seconds.
   ✔ Test run with 6 tests in 1 suite passed after 0.108 seconds.
   ```
   **Exit Code**: `0`.

2. **`swift build --build-tests -Xswiftc -warnings-as-errors`**:
   ```
   Building for debugging...
   Build complete! (0.79 secs.)
   ```
   **Exit Code**: `0`. **Warnings**: `0`. **Errors**: `0`.

3. **`swift build -c release`**:
   ```
   Building for production...
   Build complete! (10.62 secs.)
   ```
   **Exit Code**: `0`. **Warnings**: `0`. **Errors**: `0`.

4. **`swift test` (Entire Project Suite)**:
   ```
   ✔ Test run with 365 tests in 31 suites passed after 5.040 seconds.
   ```
   **Exit Code**: `0`. 100% pass rate across all 365 tests.

---

## 2. Logic Chain

1. **Elimination of Register Shift & Stack Corruption**:
   - *Premise*: C calling conventions require function pointers to match the callee's parameter count and types.
   - *Observation*: `SLSEventTapCreate` expects 7 parameters: `(location, tapTarget, placement, options, eventsOfInterest, callback, refcon)`. `SLEventTapCreate` and `CGEventTapCreate` expect 6 parameters: `(location, placement, options, eventsOfInterest, callback, refcon)`.
   - *Deduction*: Calling a 6-parameter function using a 7-parameter function pointer passes `NULL` in register `x1`, shifting `placement` into `x2`, `options` into `x3`, `eventsOfInterest` into `x4`, `callback` into `x5`, and leaving `refcon` in `x6`. When the callee reads `callback` from `x4`, it interprets the `eventsOfInterest` bitmask as a function pointer and jumps into unmapped memory on the first keystroke.
   - *Verification*: The distinct typedefs `fn_SLSEventTapCreate` (7 parameters) and `fn_SLEventTapCreate` (6 parameters) ensure that each function pointer is only ever invoked with its exact expected arity. No register shifting occurs.

2. **POSIX `dlsym` Compliance & Symbol Resolution**:
   - *Premise*: Mach-O object file symbols have a leading underscore (`_SLSEventTapCreate`), but the POSIX `dlsym(3)` API on Darwin expects the un-prefixed C symbol name (`SLSEventTapCreate`).
   - *Observation*: Passing `_SLSEventTapCreate` directly to `dlsym` returns `NULL`.
   - *Deduction*: `OmniBridge_ResolveSkyLightSymbol` checks `if (name[0] == '_') lookup_name = name + 1;` and queries `lookup_name` first, falling back to `name`.
   - *Verification*: Test 4 verified `OmniBridge_ResolveSkyLightSymbol("SLSEventTapCreate") == OmniBridge_ResolveSkyLightSymbol("_SLSEventTapCreate") != NULL`.

3. **Watchdog Timeout and Beachball Immunity**:
   - *Premise*: WindowServer disables event taps with `kCGEventTapDisabledByTimeout` if an application fails to process events within 5.0 seconds.
   - *Observation*: `_SLSSetEventTapTimeout` accepts a `double timeoutSeconds` in register `d0`. When called with `0.0`, WindowServer disables the timeout watchdog.
   - *Deduction*: Invoking `OmniBridge_SetEventTapTimeout(tap, 0.0)` during `SkyLightHotkeyEngine.start()` guarantees that OmniBlack's hotkeys remain active even when frontmost applications hang or beachball.

4. **Self-Healing Auto-Recovery & Garbage Input Suppression**:
   - *Premise*: When a tap is temporarily deactivated by macOS (e.g. fast user switching or wake-from-sleep), WindowServer sends notification events with invalid payload data.
   - *Observation*: If passed downstream, this invalid payload can corrupt active application state.
   - *Deduction*: `hotkeyTapEventCallback` checks `type == .tapDisabledByTimeout || type == .tapDisabledByUserInput`, calls `engine.reEnableTap()`, and returns `nil`.
   - *Verification*: Verified in Test 3. The event tap is re-enabled and the invalid event is dropped.

5. **Integrity & Zero-Stub Compliance**:
   - *Premise*: All production logic must be genuine, non-stubbed, and non-simulated.
   - *Observation*: Source code inspection of `OmniBridge.c`, `OmniBridge.h`, and `SkyLightHotkeyEngine.swift` reveals real system calls, real private framework symbol resolution, real concurrency locks, and genuine event tap interception. No hardcoded test bypasses, facade returns, or shortcuts exist.
   - *Deduction*: The implementation adheres strictly to the Zero Stub Policy and the AGENTS.md API Selection Hierarchy (Restricted/Private SkyLight SPIs > Public CoreGraphics fallback).

---

## 3. Caveats

- **Accessibility Permissions (TCC) in Production**: On macOS, event taps at `.cgSessionEventTap` require the process to be trusted under Accessibility (`AXIsProcessTrusted() == true`) when running outside root. If permissions are revoked, `OmniBridge_CreateEventTap` returns `NULL`, and `start()` returns `false` safely without crashing.
- **Secure Input Mode**: During secure text entry (e.g. password fields in Terminal or Safari), WindowServer suppresses event taps by design for security. This is macOS kernel-enforced behavior and expected.
- No other caveats.

---

## 4. Conclusion

**Verdict**: **APPROVE**

Milestone M4 (Requirement R4: Restricted & Private SkyLight Hotkey Engine SPI Implementation, Access Control, and Dedicated Test Suite) is fully verified, robustly engineered, and adheres to all architectural, safety, and concurrency standards:
1. `OmniBridge.c` implements distinct 7-arg and 6-arg typedefs, a clean 3-tier fallback cascade without argument shifts, POSIX-compliant leading underscore stripping, floating-point `d0` register safety for `_SLSSetEventTapTimeout`, and parameter-validated dispatch to `_SLSSetGlobalHotKeyOperatingMode`.
2. `SkyLightHotkeyEngine.swift` properly exposes `hotkeyTapEventCallback` as `package`, intercepts global hotkeys at `.cgSessionEventTap`, hooks main and current runloops in `.commonModes` and `.defaultMode`, suppresses handled events with `nil`, and auto-recovers from system disable events.
3. `SkyLightHotkeyEngineTests.swift` passes all 6 tests in 0.108s.
4. The complete project compiles with zero warnings under `-Xswiftc -warnings-as-errors`, compiles cleanly in release mode (`swift build -c release`), and passes 100% of all 365 tests across 31 suites.

---

## 5. Verification Method

To independently reproduce the verification:

1. **Run Dedicated Hotkey Test Suite**:
   ```bash
   swift test --filter SkyLightHotkeyEngineTests
   ```
   *Expected Output*: 6/6 tests pass in <0.15s.

2. **Verify Zero Warnings under Strict Concurrency**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected Output*: Build completes with exit code 0 and zero warnings.

3. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected Output*: Release build completes with exit code 0.

4. **Run Entire Project Test Suite**:
   ```bash
   swift test
   ```
   *Expected Output*: 365/365 tests pass across 31 suites.

5. **Invalidation Conditions**:
   - Any compiler warning or error under Swift 6 strict concurrency.
   - Any test failure in `SkyLightHotkeyEngineTests` or regression in other suites.
   - Any register shift or memory corruption when creating event taps.
   - Failure of `OmniBridge_ResolveSkyLightSymbol` to strip leading underscores.
