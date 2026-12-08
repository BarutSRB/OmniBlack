# Remediation Strategy Report: WindowManager Subsystem Headers

**Agent:** `explorer_wm_remediation_headers_i2`  
**Date:** 2026-09-26T04:10:00Z  
**Target Files:**  
- `Sources/OmniBridge/include/OmniBridge_WindowManager.h`  
- `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`  
- `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`  
- `Sources/OmniBridge/OmniBridge.c` (associated helper function `WMWindowTilingPositionName`)  
**Associated Audit Findings:**  
- `auditor_wm_integrity_1/handoff.md` (Observations 1.2, 1.3, Caveat 1)  
- `reviewer_wm_headers_code_1/handoff.md` (Obs 1.1, Obs 1.5, Finding 1)  
- `reviewer_wm_docs_1/handoff.md` (Minor Finding 1: C Header Macro Aliases)  
- `teamwork_preview_orchestrator_4/DEAD_ENDS.md` (Iteration 1)  

---

## Executive Summary

A deep forensic inspection of the macOS 15.0+ runtime (`/System/Library/PrivateFrameworks/WindowManager.framework` and `/System/Library/PrivateFrameworks/WindowManagement.framework`), dyld cache images, Swift metadata, and Objective-C runtime method tables reveals the exact root causes of the integrity audit failures:

1. **Non-Existent Objective-C Classes in `OmniBridge_WindowManager.h`**:
   - `@interface WindowManagerTilingPositionRequest` and `@interface WindowManager` (lines 187–202) are fabricated.
   - `NSClassFromString("WindowManager")` and `NSClassFromString("WindowManagerTilingPositionRequest")` both evaluate to `nil` at runtime.
   - `WindowManager.WindowManager` is an internal Swift actor/class inheriting from `_TtCs12_SwiftObject` with **zero** exposed Objective-C class or instance methods (no `+sharedManager`, no `+synchronouslyTileWindowWithRequest:error:`).
   - `WindowManager.WindowManagerTilingPositionRequest` is a **Swift struct** (`$s13WindowManager0aB21TilingPositionRequestVN`), not an Objective-C class.
   - The actual Objective-C-compatible class used across XPC is `WindowManager.WindowManagerXPCTilingPositionRequest` (`$s13WindowManager0aB24XPCTilingPositionRequestCN`), which inherits from `NSObject` and conforms to `NSSecureCoding`.
   - **Crucial Linker Trap**: Attempting to declare `@interface WindowManagerXPCTilingPositionRequest : NSObject` in C/Objective-C triggers an undefined external symbol reference `_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest` because Swift emits class metadata `$s...CN` rather than an un-prefixed Mach-O class symbol. Any direct static linkage fails.
   - In contrast, the real XPC protocol method on `AgentXPCProxyServerInterface` is `- (void)xpcTileWindow:(id)request completion:(void (^)(BOOL success))completion;` with runtime type signature `v32@0:8@16@?24` (where parameter `@16` is untyped `id`).
   - **Remediation**: Eliminate the fabricated `@interface WindowManager` and `@interface WindowManagerTilingPositionRequest`. Retain the verified, verbatim `@protocol AgentXPCProxyServerInterface` and `@protocol AgentXPCProxyClientInterface` protocols. Document the runtime class resolution via `NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest")`.

2. **Incomplete Enumeration in `OmniBridge_WindowManagement.h`**:
   - `WMWindowTilingPosition` (lines 161–183) currently defines 20 enumerators (`1..20`).
   - Dynamic invocation of `WindowManagement.framework`'s symbol `NSStringFromWMWindowTilingPosition` demonstrates that case 21 evaluates to `"bottomThreeUp"` (cases $\ge 22$ evaluate to `"unknown"`).
   - **Remediation**: Add `WMWindowTilingPositionBottomThreeUp = 21` to `WMWindowTilingPosition` in `OmniBridge_WindowManagement.h`, and add `case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";` to `WMWindowTilingPositionName` in `OmniBridge.c`.

3. **Draft Opcode Aliases and Duplicate Values in `OmniBridge_SkyLightTransactions.h`**:
   - Duplicate macro definitions exist for `0x0C` (`MoveWindowWithGroup` vs `SetWindowSubLevel`), `0x0E` (`OrderWindowGroup` vs `SetWindowBorder`), and `0x12` (`MoveWindowsToManagedSpace` vs `SetWindowShadowProperties`).
   - Early draft guesses `0x13..0x18` conflict with the disassembly-recovered transaction dispatcher table in `docs/01_windowserver/skylight_transaction_architecture.md`.
   - **Remediation**: Reconcile `OmniBridge_SkyLightTransactions.h` to the exact 1-to-1 table in `skylight_transaction_architecture.md`, eliminating collisions without affecting callers (zero uses of `kSLSTransactionOpcode*` exist in production Swift sources or tests).

---

## 1. Deep Forensic Investigation

### 1.1 Objective-C Runtime & Swift Metadata Analysis

Using runtime reflection against `/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager`:

```swift
import Foundation
import ObjectiveC

dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager", RTLD_NOW)
print("NSClassFromString(WindowManager):", NSClassFromString("WindowManager")) // nil
print("NSClassFromString(WindowManagerTilingPositionRequest):", NSClassFromString("WindowManagerTilingPositionRequest")) // nil
print("NSClassFromString(WindowManager.WindowManager):", NSClassFromString("WindowManager.WindowManager")) // WindowManager
print("NSClassFromString(WindowManager.WindowManagerXPCTilingPositionRequest):", NSClassFromString("WindowManager.WindowManagerXPCTilingPositionRequest")) // WindowManagerXPCTilingPositionRequest
```

#### Detailed Class Inspection: `WindowManager.WindowManager`
- **Superclass**: `_TtCs12_SwiftObject` (pure Swift object, not an `NSObject` subclass).
- **Instance Methods**: 0.
- **Class Methods**: 0.
- **Protocols**: 0.
- **Conclusion**: There is no Objective-C API on `WindowManager.WindowManager`. Any declaration of `@interface WindowManager : NSObject` with `+sharedManager` or `+synchronouslyTileWindowWithRequest:error:` is completely fabricated.

#### Detailed Class Inspection: `WindowManager.WindowManagerXPCTilingPositionRequest`
- **Superclass**: `NSObject`.
- **Protocols Conformed**: `NSSecureCoding`.
- **Class Methods**: `+ (BOOL)supportsSecureCoding` (`B16@0:8`).
- **Instance Methods**:
  - `initWithCoder:` (`@24@0:8@16`)
  - `encodeWithCoder:` (`v24@0:8@16`)
  - `init` (`@16@0:8`)
  - `.cxx_destruct` (`v16@0:8`)
- **Objective-C Properties**: 0 exposed properties.
- **Ivars**:
  - `positionBox` at offset 8
  - `targetBox` at offset 32
- **Swift Allocating Initializer Symbol**: `$s13WindowManager0aB24XPCTilingPositionRequestCACycfC`.
- **Swift Class Metadata Symbol**: `$s13WindowManager0aB24XPCTilingPositionRequestCN`.

#### Why `WindowManagerTilingPositionRequest` is a Swift Struct
Inspection of `WindowManager.framework` symbols:
- `dlsym(handle, "$s13WindowManager0aB21TilingPositionRequestVMa") != nil` is `true`.
- Demangled symbol: `type metadata accessor for WindowManager.WindowManagerTilingPositionRequest`.
- Notice the `V` suffix: In Swift name mangling, `V` designates a `struct`.
- The Swift struct `WindowManagerTilingPositionRequest` is the internal Swift representation, whereas `WindowManagerXPCTilingPositionRequest` (with `C` suffix for class) is the `NSSecureCoding`-compliant wrapper passed over XPC.

### 1.2 The Linker Trap of Declaring Swift Classes as `@interface`

If an Objective-C header declares:
```objc
__attribute__((objc_runtime_name("WindowManager.WindowManagerXPCTilingPositionRequest")))
@interface WindowManagerXPCTilingPositionRequest : NSObject <NSSecureCoding>
+ (BOOL)supportsSecureCoding;
@end
```
When Clang or Swift compiles a caller referencing `WindowManagerXPCTilingPositionRequest.self` or `[WindowManagerXPCTilingPositionRequest alloc]`:
1. The compiler emits a relocation entry for undefined external symbol:
   `_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest`
2. At link time, `ld` searches `WindowManager.framework` for this symbol.
3. Because Apple compiled `WindowManagerXPCTilingPositionRequest` in Swift without `@objc(CustomUnprefixedName)`, the Mach-O binary exports only:
   `$s13WindowManager0aB24XPCTilingPositionRequestCN` (Swift type metadata)
   and registers with the Objective-C runtime via dyld initialization.
4. `ld` fails with:
   ```text
   Undefined symbols for architecture arm64:
     "_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest"
   ld: symbol(s) not found for architecture arm64
   ```
5. **Conclusion**: Declaring a concrete `@interface` for a Swift-emitted class without an exported `_OBJC_CLASS_$_` symbol creates a fatal linker trap.

### 1.3 The Genuine XPC Protocol Method Signature

Inspection of `WindowManager.AgentXPCProxyServerInterface` via `protocol_getMethodDescription`:
```swift
let proto = objc_getProtocol("WindowManager.AgentXPCProxyServerInterface")!
let desc = protocol_getMethodDescription(proto, sel_registerName("xpcTileWindow:completion:"), true, true)
// desc.name = "xpcTileWindow:completion:"
// desc.types = "v32@0:8@16@?24"
```
Breakdown of type encoding `v32@0:8@16@?24`:
- `v`: returns `void`
- `32`: frame size in bytes
- `@0`: `id self`
- `:8`: `SEL _cmd`
- `@16`: `id request` (generic Objective-C object pointer, **not** a statically typed class)
- `@?24`: `void (^)(BOOL success)` block

In `Sources/OmniBridge/include/OmniBridge_WindowManager.h`, line 157 already declares:
```objc
- (void)xpcTileWindow:(id)request completion:(void (^)(BOOL success))completion;
```
This is 100% genuine and matches the binary runtime contract verbatim.

---

## 2. In-Depth Remediation Strategy

### 2.1 Remediation of `Sources/OmniBridge/include/OmniBridge_WindowManager.h`

1. **Remove Fabricated Class Declarations**:
   - Delete line 74: `@class WindowManagerTilingPositionRequest;`
   - Delete lines 184–203:
     ```objc
     @interface WindowManagerTilingPositionRequest : NSObject <NSCopying, NSSecureCoding>
     ...
     @end

     @interface WindowManager : NSObject
     ...
     @end
     ```
2. **Preserve Genuine Protocols**:
   - Keep `@protocol AgentXPCProxyServerInterface <NSObject>` (all 52 discrete methods).
   - Keep `@protocol AgentXPCProxyClientInterface <NSObject>` (all 12 callbacks).
3. **Add Authoritative Documentation for Runtime Types**:
   - Explain the relationship between `WindowManager.WindowManagerXPCTilingPositionRequest` (NSSecureCoding XPC class), `WindowManager.WindowManagerTilingPositionRequest` (internal Swift struct), and `AgentXPCProxyServerInterface`.
   - Provide the dynamic instantiation pattern for any caller needing to construct requests dynamically:
     ```objc
     Class requestClass = NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest");
     ```
4. **Contract for `WindowManagerSynchronouslyTileWindow`**:
   - If retained in C SPI headers: Update docstring to specify that if backend IPC or entitlement is unavailable, it returns `false` and populates `*error` with `kCGErrorCannotComplete` / `kCGErrorNotImplemented`, fulfilling the Zero Stub Policy.
   - If removed by the C implementation agent (`explorer_wm_remediation_code_i2`), remove the declaration from lines 57–62.

### 2.2 Remediation of `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`

1. **Add Missing Enumerator**:
   In `WMWindowTilingPosition` (lines 161–183), append:
   ```objc
   WMWindowTilingPositionBottomThreeUp = 21
   ```
2. **Update Header Comments**:
   Change `(20 Enums)` to `(21 Enums, 0..21)`.
3. **Synchronize `OmniBridge.c`**:
   In `WMWindowTilingPositionName` (`Sources/OmniBridge/OmniBridge.c:2334-2358`):
   ```c
   case WMWindowTilingPositionTopThreeUp: return "topThreeUp";
   case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";
   ```

### 2.3 Remediation of `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`

Clean up draft opcode aliases and reconcile lines 17–62 to match `docs/01_windowserver/skylight_transaction_architecture.md`:

| Opcode (Hex) | Dec | Authoritative Macro Name | Previous Flawed Macro | Collision / Issue Resolved |
|---|---|---|---|---|
| `0x0B` | 11 | `kSLSTransactionOpcodeSetWindowAlphaModulation` | `kSLSTransactionOpcodeSetWindowAlphaLegacy` | Corrected name from disassembly table |
| `0x0C` | 12 | `kSLSTransactionOpcodeMoveWindowWithGroup` | `kSLSTransactionOpcodeSetWindowSubLevel` | Removed duplicate definition for `0x0C` |
| `0x0E` | 14 | `kSLSTransactionOpcodeOrderWindowGroup` | `kSLSTransactionOpcodeSetWindowBorder` | Removed duplicate definition for `0x0E` |
| `0x0F` | 15 | `kSLSTransactionOpcodeSetWindowGrouping` | `kSLSTransactionOpcodeSetWindowResolution` | 0x0F is grouping; 0x07 is resolution |
| `0x10` | 16 | `kSLSTransactionOpcodeClearWindowGrouping` | `kSLSTransactionOpcodeSetWindowProperty` | 0x10 is clear grouping |
| `0x11` | 17 | `kSLSTransactionOpcodeSetWindowLevel` | `kSLSTransactionOpcodeSetWindowWarp` | 0x11 is window level |
| `0x12` | 18 | `kSLSTransactionOpcodeMoveWindowsToManagedSpace` | `kSLSTransactionOpcodeSetWindowShadowProperties` | Removed duplicate definition for `0x12` |
| `0x13` | 19 | `kSLSTransactionOpcodeRemoveWindowsFromManagedSpace` | `kSLSTransactionOpcodeAddWindowToSpace` | 0x13 is remove windows from managed space |
| `0x14` | 20 | `kSLSTransactionOpcodeSetWindowTags` | `kSLSTransactionOpcodeRemoveWindowFromSpace` | 0x14 is SetWindowTags |
| `0x15` | 21 | `kSLSTransactionOpcodeClearWindowTags` | `kSLSTransactionOpcodeBatchReassociateWindowsToSpace` | 0x15 is ClearWindowTags |
| `0x16` | 22 | `kSLSTransactionOpcodeSetWindowColorSpace` | `kSLSTransactionOpcodeDestroySpace` | 0x16 is SetWindowColorSpace |
| `0x17` | 23 | `kSLSTransactionOpcodeSetWindowBackgroundBlurRadius` | `kSLSTransactionOpcodeHideSpace` | 0x17 is background blur radius |
| `0x18` | 24 | `kSLSTransactionOpcodeSetWindowShadowAndRimParameters` | `kSLSTransactionOpcodeShowSpace` | 0x18 is shadow and rim parameters |
| `0x19` | 25 | `kSLSTransactionOpcodeSetWindowBrightness` | `kSLSTransactionOpcodeSetWindowBrightness` | Preserved (resolves collision with 0x04) |
| `0x1B` | 27 | `kSLSTransactionOpcodeSetWindowCornerMask` | `kSLSTransactionOpcodeSetSurfaceLayerBackingOptions` | 0x1B is corner mask |
| `0x21` | 33 | `kSLSTransactionOpcodeSetSpaceFlags` | `kSLSTransactionOpcodeSetSpaceBackdropFilter` | 0x21 is space flags |
| `0x22` | 34 | `kSLSTransactionOpcodeSetSpaceManagedDisplay` | `kSLSTransactionOpcodeSetSpaceFlags` | 0x22 is space managed display |

---

## 3. Concrete Before / After Code Specifications

### 3.1 Proposed Edit for `Sources/OmniBridge/include/OmniBridge_WindowManager.h`

```diff
--- a/Sources/OmniBridge/include/OmniBridge_WindowManager.h
+++ b/Sources/OmniBridge/include/OmniBridge_WindowManager.h
@@ -53,7 +53,9 @@
 /**
  * Synchronously tiles the target window to the requested position.
- * Backed by WindowManager.framework synchronouslyTileWindow(request:).
+ * Backed by AgentXPCProxyServerInterface xpcTileWindow:completion: or SkyLight locked bounds.
+ * If the service or entitlement is unavailable, returns false and populates *error.
  */
 bool WindowManagerSynchronouslyTileWindow(
     uint32_t targetWindowID,
@@ -71,8 +73,6 @@
 
 #if defined(__OBJC__)
 
-@class WindowManagerTilingPositionRequest;
-
 /* ========================================================================= */
 /* WindowManager.AgentXPCProxyServerInterface                                 */
 /* Exported by com.apple.windowmanager.server (52 Discrete Methods)          */
@@ -181,25 +181,24 @@
 @end
 
 /* ========================================================================= */
-/* WindowManagerTilingPositionRequest & WindowManager Interfaces             */
+/* macOS 15 Native Window Tiling Runtime Notes                               */
 /* ========================================================================= */
 
-@interface WindowManagerTilingPositionRequest : NSObject <NSCopying, NSSecureCoding>
-@property (nonatomic, readonly) uint32_t targetWindowID;
-@property (nonatomic, readonly) WMWindowTilingPosition position;
-@property (nonatomic, readonly, copy, nullable) NSUUID *displayUUID;
-
-- (instancetype)initWithTargetWindowID:(uint32_t)targetWindowID
-                              position:(WMWindowTilingPosition)position
-                           displayUUID:(nullable NSUUID *)displayUUID;
-+ (BOOL)supportsSecureCoding;
-@end
-
-@interface WindowManager : NSObject
-+ (instancetype)sharedManager;
-+ (BOOL)synchronouslyTileWindowWithRequest:(WindowManagerTilingPositionRequest *)request error:(NSError * _Nullable * _Nullable)error;
-- (BOOL)synchronouslyTileWindowWithRequest:(WindowManagerTilingPositionRequest *)request error:(NSError * _Nullable * _Nullable)error;
-@end
+/**
+ * In WindowManager.framework (macOS 15+):
+ * - Native tiling requests over XPC are transported via the internal Swift class:
+ *     WindowManager.WindowManagerXPCTilingPositionRequest
+ *   which conforms to NSSecureCoding and is accepted by:
+ *     -[AgentXPCProxyServerInterface xpcTileWindow:completion:]
+ * - Because this class is defined in Swift without an un-prefixed @objc symbol name,
+ *   its Objective-C runtime name is "WindowManager.WindowManagerXPCTilingPositionRequest"
+ *   and no static Mach-O symbol "_OBJC_CLASS_$_WindowManager..." is exported.
+ * - Dynamic resolution:
+ *     Class xpcRequestCls = NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest");
+ * - WindowManager.WindowManager is an internal Swift actor/class inheriting from
+ *   _TtCs12_SwiftObject with zero exposed Objective-C class or instance methods.
+ *   Synchronous window management is coordinated via AgentXPCProxyServerInterface
+ *   or restricted SkyLight transaction primitives (SLSTransactionSetWindowLockedBounds).
+ */
 
 #endif /* defined(__OBJC__) */
```

### 3.2 Proposed Edit for `Sources/OmniBridge/include/OmniBridge_WindowManagement.h`

```diff
--- a/Sources/OmniBridge/include/OmniBridge_WindowManagement.h
+++ b/Sources/OmniBridge/include/OmniBridge_WindowManagement.h
@@ -156,7 +156,7 @@
 /* ========================================================================= */
-/* 6. Native Window Tiling Positions: WMWindowTilingPosition (20 Enums)       */
+/* 6. Native Window Tiling Positions: WMWindowTilingPosition (21 Enums)       */
 /* ========================================================================= */
 
 typedef NS_ENUM(NSInteger, WMWindowTilingPosition) {
@@ -180,7 +180,8 @@
     WMWindowTilingPositionRightQuarters = 17,
     WMWindowTilingPositionLeftThreeUp   = 18,
     WMWindowTilingPositionRightThreeUp  = 19,
-    WMWindowTilingPositionTopThreeUp    = 20
+    WMWindowTilingPositionTopThreeUp    = 20,
+    WMWindowTilingPositionBottomThreeUp = 21
 };
 
 /* Helper Functions */
```

### 3.3 Proposed Edit for `Sources/OmniBridge/OmniBridge.c`

```diff
--- a/Sources/OmniBridge/OmniBridge.c
+++ b/Sources/OmniBridge/OmniBridge.c
@@ -2354,6 +2354,7 @@
         case WMWindowTilingPositionLeftThreeUp: return "leftThreeUp";
         case WMWindowTilingPositionRightThreeUp: return "rightThreeUp";
         case WMWindowTilingPositionTopThreeUp: return "topThreeUp";
+        case WMWindowTilingPositionBottomThreeUp: return "bottomThreeUp";
         default: return "unknown";
     }
 }
```

### 3.4 Proposed Edit for `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`

```diff
--- a/Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
+++ b/Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
@@ -22,34 +22,33 @@
 #define kSLSTransactionOpcodeSetWindowShape                 0x06
+#define kSLSTransactionOpcodeSetWindowResolution            0x07
 #define kSLSTransactionOpcodeSetWindowSystemAlpha           0x08
+#define kSLSTransactionOpcodeSetWindowGeometryDelegate      0x09
 #define kSLSTransactionOpcodeSetWindowSystemLevel           0x0A
-#define kSLSTransactionOpcodeSetWindowAlphaLegacy           0x0B
+#define kSLSTransactionOpcodeSetWindowAlphaModulation       0x0B
 #define kSLSTransactionOpcodeMoveWindowWithGroup            0x0C
-#define kSLSTransactionOpcodeSetWindowSubLevel              0x0C
 #define kSLSTransactionOpcodeSetWindowCornerRadii           0x0D
 #define kSLSTransactionOpcodeOrderWindowGroup               0x0E
-#define kSLSTransactionOpcodeSetWindowBorder                0x0E
-#define kSLSTransactionOpcodeSetWindowResolution            0x0F
-#define kSLSTransactionOpcodeSetWindowProperty              0x10
-#define kSLSTransactionOpcodeSetWindowWarp                  0x11
+#define kSLSTransactionOpcodeSetWindowGrouping              0x0F
+#define kSLSTransactionOpcodeClearWindowGrouping            0x10
+#define kSLSTransactionOpcodeSetWindowLevel                 0x11
 #define kSLSTransactionOpcodeMoveWindowsToManagedSpace      0x12
-#define kSLSTransactionOpcodeSetWindowShadowProperties      0x12
-#define kSLSTransactionOpcodeAddWindowToSpace               0x13
-#define kSLSTransactionOpcodeRemoveWindowFromSpace          0x14
-#define kSLSTransactionOpcodeBatchReassociateWindowsToSpace 0x15
-#define kSLSTransactionOpcodeDestroySpace                   0x16
-#define kSLSTransactionOpcodeHideSpace                      0x17
-#define kSLSTransactionOpcodeShowSpace                      0x18
+#define kSLSTransactionOpcodeRemoveWindowsFromManagedSpace  0x13
+#define kSLSTransactionOpcodeSetWindowTags                  0x14
+#define kSLSTransactionOpcodeClearWindowTags                0x15
+#define kSLSTransactionOpcodeSetWindowColorSpace            0x16
+#define kSLSTransactionOpcodeSetWindowBackgroundBlurRadius  0x17
+#define kSLSTransactionOpcodeSetWindowShadowAndRimParameters 0x18
 #define kSLSTransactionOpcodeSetWindowBrightness            0x19
 #define kSLSTransactionOpcodeSetWindowBackdropFilter        0x1A
-#define kSLSTransactionOpcodeSetSurfaceLayerBackingOptions  0x1B
+#define kSLSTransactionOpcodeSetWindowCornerMask            0x1B
 #define kSLSTransactionOpcodeSetSpaceTransform              0x1C
 #define kSLSTransactionOpcodeSetSpaceShape                 0x1D
 #define kSLSTransactionOpcodeSetSpaceOrderingWeight         0x1E
 #define kSLSTransactionOpcodeSetSpaceAbsoluteLevel          0x1F
 #define kSLSTransactionOpcodeSetSpaceAlpha                  0x20
-#define kSLSTransactionOpcodeSetSpaceBackdropFilter         0x21
-#define kSLSTransactionOpcodeSetSpaceFlags                  0x22
+#define kSLSTransactionOpcodeSetSpaceFlags                  0x21
+#define kSLSTransactionOpcodeSetSpaceManagedDisplay         0x22
 #define kSLSTransactionOpcodeWillSwitchSpaces               0x23
 #define kSLSTransactionOpcodeDidSwitchSpaces                0x24
```

---

## 4. Verification and Invalidation Criteria

### 4.1 Verification Commands
1. **Compilation Checks**:
   ```bash
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/*.h
   clang -fsyntax-only -I Sources/OmniBridge/include -x objective-c Sources/OmniBridge/include/OmniBridge.h
   swift build
   ```
2. **Objective-C Runtime Verification**:
   ```bash
   swift -e '
   import Foundation
   dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager", RTLD_NOW)
   assert(NSClassFromString("WindowManager") == nil)
   assert(NSClassFromString("WindowManagerTilingPositionRequest") == nil)
   assert(NSClassFromString("WindowManager.WindowManagerXPCTilingPositionRequest") != nil)
   print("Runtime classes verified.")
   '
   ```
3. **Tiling Position Completeness**:
   ```bash
   swift -e '
   import Foundation
   let h = dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/Versions/A/WindowManagement", RTLD_NOW)
   typealias StrFunc = @convention(c) (Int) -> Unmanaged<CFString>?
   let fn = unsafeBitCast(dlsym(h, "NSStringFromWMWindowTilingPosition"), to: StrFunc.self)
   assert(fn(21)?.takeUnretainedValue() as String? == "bottomThreeUp")
   print("Tiling position 21 verified as bottomThreeUp.")
   '
   ```

### 4.2 Invalidation Conditions
- If Apple adds a public/private `_OBJC_CLASS_$_WindowManager.WindowManagerXPCTilingPositionRequest` symbol to `WindowManager.framework` in a future macOS build, static `@interface` bindings may be re-evaluated.
- If `WindowManagement.framework` introduces enum cases $> 21$, `WMWindowTilingPosition` must be expanded accordingly.
