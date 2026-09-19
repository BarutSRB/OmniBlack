# Milestone M4 Review & Adversarial Audit Report: SkyLight Hotkey Engine

**Reviewer / Critic**: `teamwork_preview_reviewer_m4_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m4_2`  
**Milestone**: Milestone M4 (Requirement R4: Restricted & Private SkyLight Hotkey Engine & Test Suite)  
**Date**: 2026-09-19T03:24:00Z  
**Verdict**: **APPROVE**  

---

## 1. Observation

### 1.1 Source Code Verification

1. **Package Access Level for `hotkeyTapEventCallback` and Safe `@convention(c)` Bridging**:
   - In `Sources/OmniCore/SkyLightHotkeyEngine.swift:508–540`:
     ```swift
     package func hotkeyTapEventCallback(
         proxy: CGEventTapProxy,
         type: CGEventType,
         event: CGEvent,
         refcon: UnsafeMutableRawPointer?
     ) -> Unmanaged<CGEvent>? {
         guard let refcon = refcon else {
             return Unmanaged.passUnretained(event)
         }

         let engine = Unmanaged<SkyLightHotkeyEngine>.fromOpaque(refcon).takeUnretainedValue()

         // Automatically recover if tap was disabled; return nil as event is not valid
         if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
             engine.reEnableTap()
             return nil
         }

         guard type == .keyDown else {
             return Unmanaged.passUnretained(event)
         }

         let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
         let flags = event.flags

         if engine.handleKeyEvent(keyCode: keyCode, flags: flags) {
             // Return nil to suppress the event from propagating to frontmost applications
             return nil
         }

         // Pass through unhandled keyboard event
         return Unmanaged.passUnretained(event)
     }
     ```
   - In `Sources/OmniCore/SkyLightHotkeyEngine.swift:434–446`:
     ```swift
     let contextPtr = Unmanaged.passUnretained(self).toOpaque()

     guard let unmanagedTap = OmniBridge_CreateEventTap(
         location,
         .headInsertEventTap,
         .defaultTap,
         CGEventMask(mask),
         hotkeyTapEventCallback,
         contextPtr
     ) else {
         return false
     }
     ```
   - *Observation*: The callback is declared with `package` access level, exposing it to `@testable import OmniCore` and internal unit tests without public leakage. The callback matches `CGEventTapCallBack` signature and converts cleanly to `@convention(c)` without requiring unsafe thunks or global state. The `refcon` is checked for `nil` before unwrapping, and `takeUnretainedValue()` safely accesses `self` during the engine's lifecycle.

2. **Start Configuration & Private SkyLight SPIs**:
   - In `Sources/OmniCore/SkyLightHotkeyEngine.swift:423–471`:
     - Global hotkey operating mode: `OmniBridge_SetGlobalHotKeyOperatingMode(connectionID, Int32(kOmniGlobalHotKeyEnable))` sets mode to `0` (`kOmniGlobalHotKeyEnable`).
     - Event tap location defaults to `.cgSessionEventTap` (`location: CGEventTapLocation = .cgSessionEventTap`).
     - Placement is `.headInsertEventTap`.
     - Options is `.defaultTap` (permitting active filtering and returning `nil` to swallow events).
     - Watchdog timeout is permanently disabled via private SkyLight SPI `OmniBridge_SetEventTapTimeout(tap, 0.0)`.
     - RunLoop attachment:
       ```swift
       let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
       let mainLoop = CFRunLoopGetMain()
       let currentLoop = CFRunLoopGetCurrent()
       CFRunLoopAddSource(mainLoop, source, .commonModes)
       CFRunLoopAddSource(mainLoop, source, .defaultMode)
       if currentLoop != mainLoop {
           CFRunLoopAddSource(currentLoop, source, .commonModes)
           CFRunLoopAddSource(currentLoop, source, .defaultMode)
       }
       ```
       Attached symmetrically to both `mainLoop` and `currentLoop` under both `.commonModes` and `.defaultMode`.
     - In `stop()` (`SkyLightHotkeyEngine.swift:474–503`), all sources are symmetrically removed from `mainLoop` and `currentLoop`, `eventTapPort` is disabled and invalidated (`CFMachPortInvalidate`), and state is cleared.

3. **Auto-Recovery Logic**:
   - In `SkyLightHotkeyEngine.swift:521–524`:
     - Both `.tapDisabledByTimeout` and `.tapDisabledByUserInput` trigger `engine.reEnableTap()` and immediately return `nil`.
     - Returning `nil` discards the corrupt/dummy system notification packet, preventing phantom keystrokes from leaking downstream to active applications.
     - `engine.reEnableTap()` (`lines 411–417`) acquires `lock` and calls `OmniBridge_EnableEventTap(tap, true)`, invoking both `SLEventTapEnable` (private SkyLight SPI) and `CGEventTapEnable`.

4. **Swift 6 Strict Concurrency Compliance**:
   - `SkyLightHotkeyEngine` is annotated `@unchecked Sendable` (`line 76`) with state protected by `NSRecursiveLock`.
   - `bindings`, `customActionHandlers`, `windowManager`, `onOverviewToggle`, `onConfigReloadRequested`, `eventTapPort`, `runLoopSource`, and `isListening` are synchronized under `lock`.
   - In `handleKeyEvent(keyCode:flags:)` (`lines 305–388`), target actions and callback references are read under `lock`, the lock is released before executing handlers (`custom()`, `overviewHandler?()`, `reloadHandler?()`, `wm` directional moves), guaranteeing zero lock inversion or deadlocks.
   - Closures are typed as `@Sendable () -> Void`.
   - Compiles under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` with 0 warnings and 0 errors.

5. **OmniBridge Private SPI Dynamic Dispatch & Underscore Stripping**:
   - In `Sources/OmniBridge/OmniBridge.c:28–48`:
     `OmniBridge_ResolveSkyLightSymbol` automatically tests `name[0] == '_'` and strips the leading underscore to ensure compatibility with POSIX `dlsym`.
   - In `Sources/OmniBridge/OmniBridge.c:1806–1877`:
     Separates 7-parameter `fn_SLSEventTapCreate` from 6-parameter `fn_SLEventTapCreate`, completely preventing ARM64 ABI register shift where `tapTarget = NULL` would have shifted `placement` into `x2` and corrupting event tap creation.
   - In `Sources/OmniBridge/OmniBridge.c:1920–1926`:
     `OmniBridge_SetEventTapTimeout` routes `timeoutSeconds` (passing 0.0 in register `d0`) directly to `s_fn_SLSSetEventTapTimeout`.
   - In `Sources/OmniBridge/OmniBridge.c:1937–1944`:
     `OmniBridge_SetGlobalHotKeyOperatingMode` validates `connectionId > 0` before invoking `s_fn_SLSSetGlobalHotKeyOperatingMode`.

6. **Dedicated Test Suite Coverage (`Tests/OmniCoreTests/SkyLightHotkeyEngineTests.swift`)**:
   - Contains all 6 comprehensive test suites annotated `.serialized`:
     1. `testKeyChordStringParsing`: Verifies standard keys, modifiers, arrow keys, hyphenated aliases, modifier synonyms (`super`, `cmd`, `opt`, `ctrl`), whitespace trimming, bracket/punctuation parsing (`[`, `]`, `-`, `+`, `Option++`), editing keys (`del`, `backspace`, `page-up`), and invalid/malformed string rejection.
     2. `testEventTapCallbackInvocation`: Verifies handled events return `nil` (swallowed) and trigger actions, unhandled keypresses and `keyUp` return unretained event references (pass-through), and `nil` refcon executes safely.
     3. `testAutoRecoveryCallback`: Verifies both `tapDisabledByTimeout` and `tapDisabledByUserInput` trigger `reEnableTap()` and return `nil`.
     4. `testZeroTimeoutAndGlobalHotkeyOperatingMode`: Verifies underscore stripping for symbol resolution, setting 0.0 timeout, argument validation on `OmniBridge_SetGlobalHotKeyOperatingMode`, and start/stop lifecycle idempotency.
     5. `testLiveHotkeyRebindingStress`: Verifies dynamic runtime keymap swapping via `loadBindings` and concurrent read/write stress testing (4 readers x 400 iterations, 2 writers x 80 iterations) under `NSRecursiveLock`.
     6. `testDefaultHotkeysActionDispatchMapping`: Seeds `LiveWindowManager` with mock windows, iterates all default hotkeys from `OmniConfig.defaultHotkeys`, confirms 100% parse and handle successfully, and validates all 27 `HotkeyAction.allCases`.

---

### 1.2 Verbatim Tool Outputs

1. **`swift test --filter SkyLightHotkeyEngineTests`**:
   ```
   ◇ Test run started.
   ↳ Testing Library Version: 2070
   ↳ Target Platform: arm64e-apple-macos14.0
   ◇ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" started.
   ◇ Test "Test 1: KeyChord String Parsing for Modifiers, Single Keys, Arrows, Symbols, Brackets, Aliases" started.
   ✔ Test "Test 1: KeyChord String Parsing for Modifiers, Single Keys, Arrows, Symbols, Brackets, Aliases" passed after 0.001 seconds.
   ◇ Test "Test 2: Event Tap Callback Invocation: Handled Events Swallowed (nil), Unhandled Passed Through" started.
   ✔ Test "Test 2: Event Tap Callback Invocation: Handled Events Swallowed (nil), Unhandled Passed Through" passed after 0.021 seconds.
   ◇ Test "Test 3: Auto-Recovery Callback: Recovers on tapDisabledByTimeout and tapDisabledByUserInput and Returns nil" started.
   ✔ Test "Test 3: Auto-Recovery Callback: Recovers on tapDisabledByTimeout and tapDisabledByUserInput and Returns nil" passed after 0.001 seconds.
   ◇ Test "Test 4: Zero Timeout, Global Hotkey Operating Mode, and Dynamic Symbol Resolution via OmniBridge" started.
   ✔ Test "Test 4: Zero Timeout, Global Hotkey Operating Mode, and Dynamic Symbol Resolution via OmniBridge" passed after 0.016 seconds.
   ◇ Test "Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock (loadBindings Dynamic Swap)" started.
   ✔ Test "Test 5: Live Hotkey Re-Binding Stress under NSRecursiveLock (loadBindings Dynamic Swap)" passed after 0.006 seconds.
   ◇ Test "Test 6: Action Dispatch Mapping Verification for All Default Hotkeys" started.
   ✔ Test "Test 6: Action Dispatch Mapping Verification for All Default Hotkeys" passed after 0.052 seconds.
   ✔ Suite "OmniCore: SkyLight Hotkey Engine Comprehensive Test Suite" passed after 0.097 seconds.
   ✔ Test run with 6 tests in 1 suite passed after 0.097 seconds.
   ```
   *(Exit code: 0, 6/6 tests passed)*

2. **`swift build --build-tests -Xswiftc -warnings-as-errors`**:
   ```
   [Pre-planning 1 / 328]
   [Planning deferred tasks]
   Build complete! (5.63 secs.)
   ```
   *(Exit code: 0, 0 warnings, 0 errors)*

3. **`swift build -c release`**:
   ```
   Building for production...
   Build complete! (0.49 secs.)
   ```
   *(Exit code: 0, 0 warnings, 0 errors)*

4. **`swift test` (All 31 Test Suites)**:
   ```
   ✔ Test run with 365 tests in 31 suites passed after 5.182 seconds.
   ```
   *(Exit code: 0, 100% pass rate, 0 regressions across entire codebase)*

---

## 2. Logic Chain

1. **Integrity & Authenticity Audit**:
   - *Observation*: Source files `SkyLightHotkeyEngine.swift` and `OmniBridge.c` implement complete logic without dummy returns, hardcoded test return values, or stubbed shortcuts.
   - *Logic*: `parse(binding:)` processes arbitrary string tokens; `keyCode(for:)` maps over 70 virtual key codes; `handleKeyEvent` dynamically reads bindings from an `NSRecursiveLock`-synchronized dictionary; and `hotkeyTapEventCallback` executes real event inspection, action triggering, and swallow/pass-through filtering.
   - *Conclusion*: Zero integrity violations detected. The implementation is authentic, production-grade, and free of facades.

2. **Access Control & Concurrency Safety**:
   - *Observation*: `hotkeyTapEventCallback` is declared `package func` at file scope in `SkyLightHotkeyEngine.swift:508`.
   - *Logic*: Declaring the function `package` allows internal unit tests in `Tests/OmniCoreTests` to invoke the callback with synthetic `CGEvent` instances without breaking encapsulation to external consumers. Because the callback is a free C function taking an opaque `refcon`, it satisfies `@convention(c)` requirements without capturing Swift context.
   - *Conclusion*: Access level and bridging are correctly designed and conform to Swift 6 strict concurrency.

3. **WindowServer Hotkey Operating Mode & Timeout Immunity**:
   - *Observation*: Calling `start()` sets global hotkey operating mode to `0` (`kOmniGlobalHotKeyEnable`) and invokes `OmniBridge_SetEventTapTimeout(tap, 0.0)`.
   - *Logic*: Mode 0 instructs WindowServer to route global hotkeys to the compositor tap rather than system default handlers. Setting the timeout to 0.0 seconds permanently disables WindowServer's watchdog deactivation timer, guaranteeing that heavy system load or app beachballs do not kill the tap.
   - *Conclusion*: Satisfies Requirement R4 from `ORIGINAL_REQUEST.md`.

4. **Fault Recovery & Input Integrity**:
   - *Observation*: WindowServer emits `.tapDisabledByTimeout` or `.tapDisabledByUserInput` when deactivating taps. The associated `CGEvent` is an invalid notification wrapper rather than a user keystroke.
   - *Logic*: Returning `nil` from `hotkeyTapEventCallback` discards the invalid packet, preventing system apps from receiving garbage input. Calling `reEnableTap()` re-arms the tap via both private `_SLEventTapEnable` and public `CGEventTapEnable`.
   - *Conclusion*: Self-healing auto-recovery operates with zero input leakage.

5. **Adversarial Analysis & Stress-Testing**:
   - *Hypothesis 1 (Concurrency race during live config reload)*: If a user edits `config.toml` while typing, does `loadBindings` race with `handleKeyEvent`?
     - *Evaluation*: Tested in `testLiveHotkeyRebindingStress` with 4 concurrent reader tasks (1,600 queries) and 2 writer tasks (160 swaps). Protected by `NSRecursiveLock`, zero race conditions or crashes occurred.
   - *Hypothesis 2 (Symbol resolution failure with leading underscores)*: Does `_SLSEventTapCreate` fail under `dlsym`?
     - *Evaluation*: Tested in `testZeroTimeoutAndGlobalHotkeyOperatingMode`. Both `"SLSEventTapCreate"` and `"_SLSEventTapCreate"` resolve to the exact same pointer via `OmniBridge_ResolveSkyLightSymbol`.
   - *Hypothesis 3 (Event tap memory leak on rapid start/stop)*: Does repeatedly creating and tearing down taps leak runloop sources or Mach ports?
     - *Evaluation*: `stop()` calls `CFMachPortInvalidate` and removes sources from both `.commonModes` and `.defaultMode` on both `mainLoop` and `currentLoop`. Idempotent start/stop calls tested cleanly.
   - *Conclusion*: All adversarial hypotheses were tested and verified robust.

---

## 3. Caveats

- **Accessibility (TCC) Runtime Permissions**: In a live macOS production environment outside headless test runs, installing a global event tap via `CGEventTapCreate` or `_SLSEventTapCreate` requires Accessibility privileges (`AXIsProcessTrusted() == true`). The test suite correctly exercises all engine paths, parsing, dispatch, and recovery using synthetic events and C callback invocation, ensuring testability in CI and unprivileged environments.
- **Secure Keyboard Entry**: When a password dialog or secure input session is active in macOS, WindowServer bypasses all event taps at the kernel level for security. This is macOS platform security behavior and applies to all global hotkey engines.
- No other caveats.

---

## 4. Conclusion

Milestone M4 (Requirement R4: Restricted & Private SkyLight Hotkey Engine) is **fully implemented**, architecturally sound, thoroughly tested, and compliant with all project and user rules:
- `package func hotkeyTapEventCallback` provides safe `@convention(c)` bridging and full unit testability.
- `start()` establishes global hotkey mode 0, `.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`, 0.0 watchdog timeout, and complete runloop integration.
- Auto-recovery safely drops dummy events on `.tapDisabledByTimeout` / `.tapDisabledByUserInput` and re-arms the event tap.
- Concurrency complies strictly with Swift 6 (`@unchecked Sendable`, `NSRecursiveLock`, `@Sendable` closures, zero warnings under `-warnings-as-errors`).
- All 6 test suites in `SkyLightHotkeyEngineTests.swift` pass cleanly, and the complete project suite (365 tests across 31 suites) passes with 100% success rate.
- Release build compiles with zero errors.

**Explicit Verdict**: **APPROVE**

---

## 5. Verification Method

To independently verify the implementation and findings:

1. **Run Dedicated Hotkey Test Suite**:
   ```bash
   swift test --filter SkyLightHotkeyEngineTests
   ```
   *Expected Result*: All 6 tests in `SkyLightHotkeyEngineTests` pass in <0.15s.

2. **Verify Swift 6 Strict Concurrency & Zero Warnings**:
   ```bash
   swift build --build-tests -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Build completes with exit code 0 and 0 warnings.

3. **Verify Production Release Compilation**:
   ```bash
   swift build -c release
   ```
   *Expected Result*: Production build completes with exit code 0.

4. **Verify Full Project Test Suite**:
   ```bash
   swift test
   ```
   *Expected Result*: 365 tests in 31 suites pass with 100% success rate.

5. **Invalidation Conditions**:
   - Any failure in `SkyLightHotkeyEngineTests`.
   - Any compiler warning under `-Xswiftc -warnings-as-errors`.
   - Leaking dummy events to frontmost apps when tap is disabled.
   - Race conditions or deadlocks during concurrent `loadBindings` and `handleKeyEvent`.
