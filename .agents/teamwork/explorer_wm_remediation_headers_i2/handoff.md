# Handoff Report: Remediation Strategy for WindowManager Subsystem Headers

**Author:** `explorer_wm_remediation_headers_i2`  
**Working Directory:** `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_headers_i2`  
**Handoff Type:** Hard  
**Target:** `teamwork_preview_orchestrator_4` (`4217235b-c413-49fe-898b-edc142c80e14`)  
**Associated Workers:** `worker_remediation_i2` / `worker_wm_headers_code_1`  
**Date:** 2026-09-26T04:12:00Z  

---

## 1. Observation

### Obs 1.1: Fabricated Objective-C Interfaces in `Sources/OmniBridge/include/OmniBridge_WindowManager.h`
In `Sources/OmniBridge/include/OmniBridge_WindowManager.h`:
- Line 74: `@class WindowManagerTilingPositionRequest;`
- Lines 187–196:
  ```objc
  @interface WindowManagerTilingPositionRequest : NSObject <NSCopying, NSSecureCoding>
  @property (nonatomic, readonly) uint32_t targetWindowID;
  @property (nonatomic, readonly) WMWindowTilingPosition position;
  @property (nonatomic, readonly, copy, nullable) NSUUID *displayUUID;

  - (instancetype)initWithTargetWindowID:(uint32_t)targetWindowID
                                position:(WMWindowTilingPosition)position
                             displayUUID:(nullable NSUUID *)displayUUID;
  + (BOOL)supportsSecureCoding;
  @end
  ```
- Lines 198–202:
  ```objc
  @interface WindowManager : NSObject
  + (instancetype)sharedManager;
  + (BOOL)synchronouslyTileWindowWithRequest:(WindowManagerTilingPositionRequest *)request error:(NSError * _Nullable * _Nullable)error;
  - (BOOL)synchronouslyTileWindowWithRequest:(WindowManagerTilingPositionRequest *)request error:(NSError * _Nullable * _Nullable)error;
  @end
  ```
Direct empirical tool execution:
```bash
swift -e '
import Foundation
import ObjectiveC
dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager", RTLD_NOW)
print("NSClassFromString(WindowManager):", NSClassFromString("WindowManager") as Any)
print("NSClassFromString(WindowManagerTilingPositionRequest):", NSClassFromString("WindowManagerTilingPositionRequest") as Any)
'
```
Result:
```text
NSClassFromString(WindowManager): nil
NSClassFromString(WindowManagerTilingPositionRequest): nil
```

### Obs 1.2: Actual Binary Structure of `WindowManager.framework`
Reflection against the dyld image (`image 410`, `/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager`):
- `WindowManager.WindowManager`:
  - Superclass: `_TtCs12_SwiftObject`
  - Instance methods: 0
  - Class methods: 0
- `WindowManager.WindowManagerTilingPositionRequest`:
  - Swift struct descriptor symbol: `$s13WindowManager0aB21TilingPositionRequestVMn` (`dlsym` returns non-NULL).
  - Swift type metadata symbol: `$s13WindowManager0aB21TilingPositionRequestVN` (`dlsym` returns non-NULL).
  - Not an Objective-C class.
- `WindowManager.WindowManagerXPCTilingPositionRequest`:
  - Superclass: `NSObject`
  - Conforms to: `NSSecureCoding`
  - Instance methods: `initWithCoder:`, `encodeWithCoder:`, `init`, `.cxx_destruct`
  - Class methods: `+ (BOOL)supportsSecureCoding`
  - Runtime class name: `"WindowManager.WindowManagerXPCTilingPositionRequest"`
  - Objective-C class symbol `_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest`: `dlsym` returns `NULL`.
  - Swift metadata symbol `$s13WindowManager0aB24XPCTilingPositionRequestCN`: `dlsym` returns non-NULL.
- Static Linker Trap: Compiling an `@interface` with `__attribute__((objc_runtime_name("WindowManager.WindowManagerXPCTilingPositionRequest")))` causes Clang/Swift to emit an undefined reference to `_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest`. Linking against `WindowManager.framework` fails with:
  ```text
  Undefined symbols for architecture arm64:
    "_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest"
  ```
- Genuine Protocol Contract: Inspection of `WindowManager.AgentXPCProxyServerInterface` via `protocol_getMethodDescription(proto, "xpcTileWindow:completion:", true, true)` yields:
  - Selector: `xpcTileWindow:completion:`
  - Type encoding: `v32@0:8@16@?24` (`@16` is untyped `id`)

### Obs 1.3: Incomplete Enumerator in `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`
In `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`:
- Lines 161–183 define `WMWindowTilingPosition` with values `0..20` (`WMWindowTilingPositionTopThreeUp = 20`).
- Calling `NSStringFromWMWindowTilingPosition(21)` via `dlsym` in `WindowManagement.framework` dynamically outputs:
  ```text
  TilingPosition 21: bottomThreeUp
  TilingPosition 22: unknown
  ```
- In `Sources/OmniBridge/OmniBridge.c:2356`, `WMWindowTilingPositionName` handles up to case 20, missing case 21.

### Obs 1.4: Draft Opcode Collisions in `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`
In `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`:
- Line 26: `#define kSLSTransactionOpcodeMoveWindowWithGroup 0x0C`
- Line 27: `#define kSLSTransactionOpcodeSetWindowSubLevel 0x0C` (collision at `0x0C`)
- Line 29: `#define kSLSTransactionOpcodeOrderWindowGroup 0x0E`
- Line 30: `#define kSLSTransactionOpcodeSetWindowBorder 0x0E` (collision at `0x0E`)
- Line 34: `#define kSLSTransactionOpcodeMoveWindowsToManagedSpace 0x12`
- Line 35: `#define kSLSTransactionOpcodeSetWindowShadowProperties 0x12` (collision at `0x12`)
- Lines 36–41: Draft guessed values `0x13..0x18` conflict with the disassembly-recovered transaction dispatcher table in `docs/01_windowserver/skylight_transaction_architecture.md`.

---

## 2. Logic Chain

1. **Premise**: Under the Reverse-Engineering Symbol Fidelity check and `AGENTS.md` rules, every declared class, interface, and protocol must correspond to authentic macOS binary interfaces and must not be fabricated.
2. **From Obs 1.1**: `@interface WindowManager` and `@interface WindowManagerTilingPositionRequest` do not exist in the Objective-C runtime (`NSClassFromString` returns `nil`).
3. **From Obs 1.2**: In `WindowManager.framework`, `WindowManager.WindowManager` is a Swift class with zero Objective-C methods, `WindowManagerTilingPositionRequest` is a Swift struct, and `WindowManagerXPCTilingPositionRequest` is an internal Swift class registered dynamically without a Mach-O `_OBJC_CLASS_$_` export.
4. **Inference**: Declaring `@interface WindowManagerXPCTilingPositionRequest` directly in C/Obj-C causes unresolved linker symbols upon usage. Conversely, `AgentXPCProxyServerInterface`'s method `- (void)xpcTileWindow:(id)request completion:(void (^)(BOOL success))completion;` types the request parameter as `(id)` (type encoding `v32@0:8@16@?24`).
5. **Conclusion 1**: The fabricated `@interface WindowManager` and `@interface WindowManagerTilingPositionRequest` must be eliminated from `OmniBridge_WindowManager.h`. The genuine protocols (`AgentXPCProxyServerInterface` and `AgentXPCProxyClientInterface`) must be preserved. Dynamic lookup via `NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest")` should be documented.
6. **From Obs 1.3**: `WindowManagement.framework` maps integer 21 to `"bottomThreeUp"`.
7. **Conclusion 2**: `WMWindowTilingPositionBottomThreeUp = 21` must be added to `WMWindowTilingPosition` in `OmniBridge_WindowManagement.h` and handled in `WMWindowTilingPositionName` in `OmniBridge.c`.
8. **From Obs 1.4**: Duplicate macro values at `0x0C`, `0x0E`, `0x12` in `OmniBridge_SkyLightTransactions.h` contradict the authoritative table in `docs/01_windowserver/skylight_transaction_architecture.md`.
9. **Conclusion 3**: Cleaning up these draft opcode aliases eliminates collisions and achieves 100% 1-to-1 consistency across docs and headers without affecting any Swift callers.

---

## 3. Caveats

1. **`WindowManagerSynchronouslyTileWindow` Implementation Scope**:
   This report covers the header contracts in `Sources/OmniBridge/include/`. The corresponding C function implementation in `Sources/OmniBridge/OmniBridge.c` is being investigated in parallel by `explorer_wm_remediation_code_i2`. The header documentation has been updated to require proper error reporting (`false` + `*error` set) if the service is unavailable.
2. **Private BoardServices Entitlements**:
   Triggering `-[AgentXPCProxyServerInterface xpcTileWindow:completion:]` requires the host process to possess entitlement `com.apple.private.windowmanager` and connect to Mach service `com.apple.windowmanager.server`. In non-entitled test environments, calls will fail; production code must report this cleanly via standard `NSError`/`CFErrorRef` rather than dummy success.

---

## 4. Conclusion

The header remediation strategy is fully defined, empirically verified, and concrete:
1. **`Sources/OmniBridge/include/OmniBridge_WindowManager.h`**:
   - Delete line 74 (`@class WindowManagerTilingPositionRequest;`).
   - Delete lines 187–202 (`@interface WindowManagerTilingPositionRequest` and `@interface WindowManager`).
   - Retain `@protocol AgentXPCProxyServerInterface` (52 methods) and `@protocol AgentXPCProxyClientInterface` (12 callbacks).
   - Add authoritative documentation explaining `WindowManager.WindowManagerXPCTilingPositionRequest` runtime dynamics.
2. **`Sources/OmniBridge/include/OmniBridge_WindowManagement.h`**:
   - Add `WMWindowTilingPositionBottomThreeUp = 21` to `WMWindowTilingPosition`.
   - Update header comment to `(21 Enums)`.
3. **`Sources/OmniBridge/OmniBridge.c`**:
   - Add `case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";` to `WMWindowTilingPositionName`.
4. **`Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`**:
   - Replace lines 17–62 with the 1-to-1 reconciled table matching `docs/01_windowserver/skylight_transaction_architecture.md`.

Detailed diffs, technical rationale, and analysis are recorded in:
`/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_remediation_headers_i2/remediation_headers_report.md`

---

## 5. Verification Method

To independently verify these findings on macOS:

1. **Verify Fabricated Classes Return Nil**:
   ```bash
   swift -e '
   import Foundation
   dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager", RTLD_NOW)
   assert(NSClassFromString("WindowManager") == nil)
   assert(NSClassFromString("WindowManagerTilingPositionRequest") == nil)
   assert(NSClassFromString("WindowManager.WindowManagerXPCTilingPositionRequest") != nil)
   print("PASSED: Verified class existence and non-existence.")
   '
   ```

2. **Verify Tiling Position 21**:
   ```bash
   swift -e '
   import Foundation
   let h = dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/Versions/A/WindowManagement", RTLD_NOW)
   typealias StrFunc = @convention(c) (Int) -> Unmanaged<CFString>?
   let fn = unsafeBitCast(dlsym(h, "NSStringFromWMWindowTilingPosition"), to: StrFunc.self)
   assert(fn(21)?.takeUnretainedValue() as String? == "bottomThreeUp")
   print("PASSED: Verified WMWindowTilingPositionBottomThreeUp = 21.")
   '
   ```

3. **Verify Header Compilation with Clang & Swift**:
   ```bash
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/*.h
   clang -fsyntax-only -I Sources/OmniBridge/include -x objective-c Sources/OmniBridge/include/OmniBridge.h
   swift build
   ```

4. **Invalidation Conditions**:
   This remediation strategy is invalidated if Apple exports `_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest` as a static Mach-O symbol in a future macOS release, or if `WindowManagement.framework` changes `NSStringFromWMWindowTilingPosition` mapping for index 21.
