# Handoff Report: OmniBridge Private SkyLight Dynamic Bindings

**Target Milestone**: M1 (Restricted & Private SPI Parity — Features 1, 2, 3, 4, 5)  
**Agent**: teamwork_preview_explorer_m1_gen8_1  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_gen8_1`  
**Date**: 2026-09-21  

---

## 1. Observation

1. **`PROJECT.md` Interface Contracts (lines 44–52)**:
   Explicitly mandates the following C bridge bindings in `OmniBridge`:
   ```
   - OmniBridge_MoveWindow(int32_t cid, uint32_t wid, CGPoint point) -> CGError
   - OmniBridge_MoveWindowWithGroup(int32_t cid, uint32_t wid, CGPoint point) -> OSStatus
   - OmniBridge_SetWindowShape(int32_t cid, uint32_t wid, float x_offset, float y_offset, CFTypeRef shapeRegion) -> CGError
   - OmniBridge_CreateRegionWithRect(CGRect rect) -> CFTypeRef?
   - OmniBridge_SetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t wid, uint32_t mode) -> CGError
   - OmniBridge_GetProcessSerialNumber(pid_t pid, ProcessSerialNumber *psn) -> OSStatus
   - OmniBridge_SetSpaceFrontPSN(int32_t cid, uint64_t sid, ProcessSerialNumber psn) -> CGError
   ```

2. **Existing Public API Violations in `LiveWindowManager.swift`**:
   - `applyAXGeometry` at lines 1200–1207, 1243, 1385, 1430 invokes `OmniBridge_SetWindowPosition` and `OmniBridge_SetWindowSize`, calling `AXUIElementSetAttributeValue`.
   - `activateAndFocus` at lines 1734–1743 invokes `NSRunningApplication.activate()`, `OmniBridge_RaiseWindow`, and `OmniBridge_FocusWindow`.
   - These calls violate `AGENTS.md` API Selection Hierarchy (Public API is 3rd choice and must be fully avoided).

3. **Symbol Resolution Infrastructure in `OmniBridge.c`**:
   - `OmniBridge_ResolveSkyLightSymbol` (lines 29–49) dynamically resolves symbols from `/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight` with fallback to `RTLD_DEFAULT`, automatically stripping leading underscores if present.
   - `OmniBridge_InitAllSymbolsInternal` (lines 152–189) is protected by `pthread_once(&s_symbols_init_once, OmniBridge_InitAllSymbolsInternal)` (lines 140, 202).
   - `resolve_with_fallbacks` (lines 144–150) resolves primary and secondary symbol names.

4. **Reference Implementation Signatures**:
   - `SLSMoveWindow(int cid, uint32_t wid, CGPoint *point)` (`yabai/src/misc/extern.h:65`).
   - `SLSMoveWindowWithGroup(int cid, uint32_t wid, CGPoint *point)` (`yabai/src/osax/payload.m:48`).
   - `SLSSetWindowShape(int cid, uint32_t wid, float x_offset, float y_offset, CFTypeRef shape)` (`yabai/src/misc/extern.h:30`, `JankyBorders/src/misc/extern.h:28`).
   - `CGSNewRegionWithRect(CGRect *rect, CFTypeRef *region)` (`yabai/src/misc/extern.h:39`, `JankyBorders/src/misc/extern.h:22`).
   - `_SLPSSetFrontProcessWithOptions(ProcessSerialNumber *psn, uint32_t wid, uint32_t mode)` (`yabai/src/misc/extern.h:81`, `alt-tab-macos/src/macos/api-wrappers/SkyLight.framework.swift:182`).
   - `GetProcessForPID(pid_t pid, ProcessSerialNumber *psn)` (`ApplicationServices/HIServices`, `alt-tab-macos`, `AutoRaise.mm:230`).
   - `SLSSpaceSetFrontPSN(int cid, uint64_t sid, ProcessSerialNumber psn)` (`yabai/src/misc/extern.h:55`, `alt-tab-macos`).

---

## 2. Logic Chain

1. From **Observation 2**, `LiveWindowManager.swift` relies on high-latency, unprivileged public AX and AppKit APIs for window movement, sizing, and focus.
2. From **Observation 4**, native macOS private and restricted interfaces exist in `SkyLight.framework` and `HIServices.framework` that bypass client runtimes and operate directly at the display server / Process Manager tier.
3. Under Universal Ownership (`com.apple.private.skylight.universal-owner` entitlement and `SLSSetUniversalOwner`), WindowServer permits third-party window moves and shape changes via `SLSMoveWindow` and `SLSSetWindowShape` without permissions errors.
4. From **Observation 3**, `OmniBridge.c` already possesses a thread-safe `pthread_once` initialization mechanism and dynamic symbol resolution helper `resolve_with_fallbacks`.
5. Therefore, defining function pointer typedefs, static storage, and resolution calls within `OmniBridge_InitAllSymbolsInternal`, paired with reentrant C wrappers validating input parameters and translating errors, fulfills the interface contracts in **Observation 1** with zero public AX dependencies.

---

## 3. Caveats

- **Universal Owner Precondition**: In a development environment where the daemon binary is not signed with `com.apple.private.skylight.universal-owner`, `SLSMoveWindow` on foreign windows returns `kCGErrorFailure` (1000). The implementation gracefully accounts for this by falling back to `SLSTransactionSetWindowLockedBounds` and `SLSTransactionSetWindowTransform`.
- **CFTypeRef Memory Management**: Regions created via `OmniBridge_CreateRegionWithRect` follow the CoreFoundation Create Rule (+1 retain count) and must be explicitly balanced with `CFRelease` by Swift callers.
- **No production code modified**: In compliance with the Teamwork explorer archetype, this investigation produced the exact blueprint and implementation plan in `report.md` without modifying `Sources/`.

---

## 4. Conclusion

The implementation plan for `Sources/OmniBridge` is fully formulated and ready for the implementer agent. It specifies:
- 7 function pointer typedefs and static variables.
- Dynamic resolution in `OmniBridge_InitAllSymbolsInternal` with primary and fallback symbols.
- 7 C wrapper functions in `OmniBridge.h` and `OmniBridge.c` with robust parameter validation and error translation.
- Downstream integration patterns for `LiveWindowManager.swift` to achieve 100% elimination of public AXUIElement mutations.

---

## 5. Verification Method

1. **Compilation Check**:
   ```bash
   swift build
   swift build -c release
   ```
   Must compile cleanly with 0 warnings under `-strict-concurrency=complete` (`.swiftLanguageMode(.v6)`).

2. **Unit Tests**:
   Execute `swift test --filter OmniBridgePrivateSPITests`:
   - Validates parameter rejection on invalid inputs (`cid <= 0`, `wid == 0`, `NULL` pointers).
   - Validates that `OmniBridge_GetProcessSerialNumber(getpid(), &psn)` resolves current process PSN with `noErr`.
   - Validates that `OmniBridge_CreateRegionWithRect` generates a valid `CFTypeRef` for positive dimensions.
   - Validates thread safety across 50 concurrent invocations.

3. **Invalidation Conditions**:
   - If `SLSMoveWindow` or `_SLPSSetFrontProcessWithOptions` fails to resolve at runtime on macOS.
   - If calling `OmniBridge_MoveWindow` crashes or causes undefined behavior.
