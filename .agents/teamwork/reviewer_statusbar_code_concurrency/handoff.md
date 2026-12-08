# Handoff Report: Reviewer 2 (Swift 6 Strict Concurrency, C Header & Zero Stub Audit)

## Review Summary

**Verdict**: **REQUEST_CHANGES**

**Overall Quality Assessment**:
The deliverables demonstrate exceptional sophistication in Swift 6 concurrency patterns, correct Sendability modeling, real actor isolation (`OmniStatusItemRegistryActor`, `OmniSlotArbiterEngineActor`), and successful live WindowServer execution in `StatusBarTestHarness.swift`. Strict concurrency compilation under `-swift-version 6 -strict-concurrency=complete -warnings-as-errors` passes with **0 warnings and 0 errors**. The Zero Stub policy is satisfied as actors and data models feature genuine functional logic without placeholders or dummy returns.

However, deep binary inspection and machine code disassembly (arm64e) of `/System/Library/PrivateFrameworks/SkyLight.framework` on macOS 27.2 reveal **2 Critical and 4 Major ABI/signature defects**:
1. Non-existent symbol `CGSSetWindowOrigin` declared in both C and Swift, resulting in immediate link failure if referenced.
2. `SLSSystemStatusBarGetCurrentNavigationWindow` takes only `(CGSConnectionID cid)` and returns `CGSWindowID` directly in register `w0`; declaring it with an out-pointer causes callers to receive uninitialized memory and misinterpret window IDs as error codes.
3. `SLSSystemStatusBarGetWindowPreferredPosition` writes a 4-byte `float` (`s0`) to memory, not a 16-byte `CGPoint`; reading `CGPoint` causes uninitialized memory reads and float-to-double corruption.
4. `SLSTransactionSystemStatusBarSetDropPriority` reads floating point register `s0` (`float`), ignoring integer register `w2` (`Int32`).
5. `SLSSystemStatusBarWindowGetDragState` and `SLSSystemStatusBarWindowIsDraggedOutOfBar` return scalar values directly by value in `x0`, not through out-pointers.
6. `OmniSlotArbiterEngineActor.computeLayout` sorting comparator inverts system item priority by placing third-party items (`systemInsertOrder = -1`) ahead of system items (`systemInsertOrder >= 0`).

---

## 1. Observation

### Obs 1: Swift 6 Strict Concurrency Compilation
- **Target File**: `/Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift`
- **Command**:
  ```bash
  swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library \
    -c StatusBarSPI.swift -F /System/Library/PrivateFrameworks -framework SkyLight -o /tmp/rev2_spi.o
  ```
- **Result**: Exit code 0, 0 warnings, 0 errors.

### Obs 2: Test Harness Compilation and Live System Execution
- **Target Files**: `StatusBarTestHarness.swift`, `StatusBarSPI.swift`
- **Command**:
  ```bash
  swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
    StatusBarTestHarness.swift StatusBarSPI.swift -F /System/Library/PrivateFrameworks \
    -framework SkyLight -o /tmp/rev2_harness && /tmp/rev2_harness
  ```
- **Result**: Exit code 0. Output verbatim:
  ```text
  ================================================================================
    OmniBlack Status Bar Live System Verification Test Harness (macOS 27.2)
  ================================================================================

  [TEST 1/8] Connecting to SkyLight WindowServer...
    [PASS] Successfully obtained CGSConnectionID: 0xa9ce63 (11128419)

  [TEST 2/8] Verifying Window Level Constants via SkyLight SPI...
    - kCGStatusWindowLevelKey (CG): 25 (expected 25)
    - kCGStatusWindowLevelKey (SL): 25 (expected 25)
    - kCGMainMenuWindowLevelKey:    24 (expected 24)
    - kCGDockWindowLevelKey:        20 (expected 20)
    [PASS] Exact Window Level Hierarchy verified (Dock: 20 < MainMenu: 24 < StatusBar: 25)

  [TEST 3/8] Creating Live WindowServer Status Window...
    [PASS] Successfully created CGSWindowID: 62444 (0xf3ec)

  [TEST 4/8] Assigning kCGStatusWindowLevel (25) to Window 62444...
    [PASS] Window level set and confirmed at level 25

  [TEST 5/8] Applying OmniBlack Status Bar Window Tags...
    - Input Tags:  Word 0 = 0x1208820, Word 1 = 0xd040
    - Active Tags: Word 0 = 0x1208820, Word 1 = 0x5040
    [PASS] 64-bit window tags applied and verified (kCGSOnAllWorkspaces & kCGSAvoidsActivation active)

  [TEST 6/8] Testing Atomic WindowServer Transaction Batching...
    [PASS] Atomic transaction batch successfully committed using synchronous method

  [TEST 7/8] Verifying OmniBlack Swift 6 Actor Engines...
    - Registry item count: 1
    - Arbiter computed 2 slots: Slot 0 origin=(2518.0, 0.0), Slot 1 origin=(2478.0, 0.0)
    [PASS] Swift 6 actors (OmniStatusItemRegistryActor & OmniSlotArbiterEngineActor) verified

  [TEST 8/8] Live WindowServer Status Bar Windows Introspection...
    - Found Status Item Window (Layer 25): ID=62444, Owner='rev2_harness', Name='', Bounds=["Height": 30.0, "Width": 200.0, "Y": 100.0, "X": 100.0]
    - Found Status Item Window (Layer 25): ID=48, Owner='WeatherMenu', Name='', Bounds=["Height": 1411.0, "Y": 29.0, "Width": 332.0, "X": 2010.0]
    - Found Menu Bar Window (Layer 24): ID=27, Owner='MenuBarAgent', Name='', Bounds=["Height": 30.0, "Y": 0.0, "Width": 2560.0, "X": 0.0]
    - Found Menu Bar Window (Layer 24): ID=14, Owner='Window Server', Name='Menubar', Bounds=["Height": 30.0, "Y": -1080.0, "Width": 1920.0, "X": 2560.0]
    - Found Menu Bar Window (Layer 24): ID=9, Owner='Window Server', Name='Menubar', Bounds=["Height": 30.0, "Y": 0.0, "Width": 2560.0, "X": 0.0]
    - Total Layer 25 (Status Bar) Windows Active: 2
    - Total Layer 24 (Menu Bar) Windows Active:   4
    [PASS] Live compositor confirmation: Active status bar and menu bar windows verified at layers 25 and 24

  [CLEANUP] Releasing test window 62444...
    [PASS] Window 62444 released cleanly

  ================================================================================
    ALL VERIFICATION CHECKS PASSED (8/8) — EXIT CODE 0
  ================================================================================
  ```

### Obs 3: Symbol Existence in SkyLight and CoreGraphics
- **Source Lines**:
  - `SkyLight_StatusBar_SPI.h:166`: `CGSError CGSSetWindowOrigin(CGSConnectionID cid, CGSWindowID wid, CGPoint origin);`
  - `StatusBarSPI.swift:209-214`: `@_silgen_name("CGSSetWindowOrigin") public func CGSSetWindowOrigin(...)`
- **Linker Test Command**:
  ```bash
  swiftc -e 'import CoreGraphics; @_silgen_name("CGSSetWindowOrigin") func CGSSetWindowOrigin(_ cid: UInt32, _ wid: UInt32, _ pt: CGPoint) -> Int32; _ = CGSSetWindowOrigin(0, 0, .zero)' \
    -framework CoreGraphics -F /System/Library/PrivateFrameworks -framework SkyLight -o /tmp/test_cgs_link
  ```
- **Result**:
  ```text
  Undefined symbols for architecture arm64:
    "_CGSSetWindowOrigin", referenced from:
        _main in main-1.o
  ld: symbol(s) not found for architecture arm64
  ```
- Conversely, `_CGSMoveWindow` (in `CoreGraphics.tbd`) and `_SLSMoveWindow` (in `SkyLight.tbd`) link successfully with signature `(CGSConnectionID, CGSWindowID, const CGPoint *) -> CGSError`.

### Obs 4: Disassembly of `SLSSystemStatusBarGetCurrentNavigationWindow`
- **Source Lines**:
  - `SkyLight_StatusBar_SPI.h:274`: `CGSError SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID cid, CGSWindowID *outWid);`
  - `StatusBarSPI.swift:319-324`: `@_silgen_name("SLSSystemStatusBarGetCurrentNavigationWindow") public func SLSSystemStatusBarGetCurrentNavigationWindow(_ cid: CGSConnectionID, _ outWid: UnsafeMutablePointer<CGSWindowID>) -> CGSError`
- **LLDB Disassembly**:
  ```asm
  SkyLight`SLSSystemStatusBarGetCurrentNavigationWindow:
    pacibsp
    sub    sp, sp, #0x60
    stp    x20, x19, [sp, #0x40]
    stp    x29, x30, [sp, #0x50]
    add    x29, sp, #0x50
    ...
    bl     CGSGetConnectionPortById   ; x0=cid; clobbers x1! x1 is NEVER preserved!
    ...
    bl     0x1880d2b70                ; mach_msg send/receive
    ...
    ldr    w0, [sp, #0x2c]            ; loads returned window ID into w0!
    b      0x182a29714
    ...
    ldp    x29, x30, [sp, #0x50]
    ldp    x20, x19, [sp, #0x40]
    add    sp, sp, #0x60
    retab                             ; returns CGSWindowID directly in w0!
  ```
- **Live Verification**:
  ```swift
  @_silgen_name("SLSSystemStatusBarGetCurrentNavigationWindow") func getNavWin(_ cid: UInt32) -> UInt32
  let win = getNavWin(SLSMainConnectionID()) // Evaluates cleanly to 0 (or active window ID)
  ```

### Obs 5: Disassembly of `SLSSystemStatusBarGetWindowPreferredPosition`
- **Source Lines**:
  - `SkyLight_StatusBar_SPI.h:273`: `CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID cid, CGSWindowID wid, CGPoint *outPos);`
  - `StatusBarSPI.swift:312-318`: `@_silgen_name("SLSSystemStatusBarGetWindowPreferredPosition") public func SLSSystemStatusBarGetWindowPreferredPosition(_ cid: CGSConnectionID, _ wid: CGSWindowID, _ outPos: UnsafeMutablePointer<CGPoint>) -> CGSError`
- **LLDB Disassembly**:
  ```asm
  SkyLight`SLSSystemStatusBarGetWindowPreferredPosition:
    ...
    mov    x20, x2                    ; x20 = out pointer (3rd argument)
    ...
    mov    w8, #0x7f7fffff            ; 0x7F7FFFFF == FLT_MAX (IEEE 754 32-bit float default!)
    str    w8, [x20]                  ; writes 4 bytes (Float), NOT 16 bytes (CGPoint)!
    ...
    ldr    s0, [sp, #0x2c]            ; reads single-precision 32-bit float from Mach reply
    str    s0, [x20]                  ; writes 4 bytes (Float) into [x20]!
    ...
    retab
  ```

### Obs 6: Disassembly of `SLSTransactionSystemStatusBarSetDropPriority`
- **Source Lines**:
  - `SkyLight_StatusBar_SPI.h:257`: `void SLSTransactionSystemStatusBarSetDropPriority(SLSTransactionRef transaction, CGSWindowID wid, int32_t dropPriority);`
  - `StatusBarSPI.swift:293-298`: `@_silgen_name("SLSTransactionSystemStatusBarSetDropPriority") public func SLSTransactionSystemStatusBarSetDropPriority(_ transaction: SLSTransactionRef, _ wid: CGSWindowID, _ dropPriority: Int32)`
- **LLDB Disassembly**:
  ```asm
  SkyLight`SLSTransactionSystemStatusBarSetDropPriority:
    pacibsp
    stp    d9, d8, [sp, #-0x30]!
    stp    x20, x19, [sp, #0x10]
    stp    x29, x30, [sp, #0x20]
    add    x29, sp, #0x20
    mov.16b v8, v0                    ; Copies v0 (float argument in s0/d0) into v8!
    mov    x20, x1                    ; wid
    mov    x19, x0                    ; transaction
    ...
    mov    w9, #0x3e                  ; Opcode 0x3E
    ...
    mov    w1, w20
    bl     _SLSTransactionEncode_packed64
    frintm s0, s8                     ; Floating-point rounding
    ...
    fcvtzs x1, s8                     ; Converts s8 (float) to integer for packed64 encoding
    bl     _SLSTransactionEncode_packed64
    ...
  ```
- **Result**: Integer register `x2` (`w2`) is never read. The drop priority is passed as `Float` in floating-point register `s0`.

### Obs 7: Disassembly of `SLSSystemStatusBarWindowGetDragState` and `SLSSystemStatusBarWindowIsDraggedOutOfBar`
- **Source Lines**:
  - `SkyLight_StatusBar_SPI.h:276-277`:
    `CGSError SLSSystemStatusBarWindowGetDragState(CGSConnectionID cid, CGSWindowID wid, int32_t *outState);`
    `CGSError SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID cid, CGSWindowID wid, bool *outDraggedOut);`
- **LLDB Disassembly**:
  - `SLSSystemStatusBarWindowGetDragState`: Calls `_CGSSystemStatusBarWindowGetDragState(cid, wid, &localStackVar)`. Returns `ldr x0, [sp]` directly in register `x0`. Argument register `x2` is never read.
  - `SLSSystemStatusBarWindowIsDraggedOutOfBar`: Calls `_CGSSystemStatusBarWindowGetDragState(cid, wid, &localStackVar)`. Runs `ubfx x0, x8, #1, #1` to extract bit 1 and returns `bool` directly in register `x0`. Argument register `x2` is never read.

### Obs 8: `OmniSlotArbiterEngineActor.computeLayout` Sorting Logic
- **Source Lines**: `StatusBarSPI.swift:516-525`:
  ```swift
  // Sort: system items (systemInsertOrder >= 0) first, then by preferred position, then priority
  let sortedItems = visibleItems.sorted { lhs, rhs in
      if lhs.preferredPosition > 0 && rhs.preferredPosition > 0 {
          return lhs.preferredPosition < rhs.preferredPosition
      }
      if lhs.priority != rhs.priority {
          return lhs.priority < rhs.priority
      }
      return lhs.systemInsertOrder < rhs.systemInsertOrder
  }
  ```
- Third-party status items initialize with default `systemInsertOrder: Int32 = -1` (line 422). System items use `systemInsertOrder >= 0`.
- Because `lhs.systemInsertOrder < rhs.systemInsertOrder` evaluates `-1 < 0` to `true`, third-party items sort before system items whenever priorities match.

---

## 2. Logic Chain

1. **Link-Time Integrity**: From Obs 3, `_CGSSetWindowOrigin` does not exist in any system library or TBD stub. While `StatusBarSPI.swift` compiles cleanly with `-c` or `-parse-as-library`, any code calling `CGSSetWindowOrigin` fails at link time with `Undefined symbol: _CGSSetWindowOrigin`. The correct symbol is `CGSMoveWindow` or `SLSMoveWindow`.
2. **Calling Convention & ABI Correctness**:
   - From Obs 4, `SLSSystemStatusBarGetCurrentNavigationWindow` takes `(cid)` only and returns `wid` directly in `w0`. Declaring it with `outWid: UnsafeMutablePointer<CGSWindowID>` clobbers `x1` and returns the window ID in `w0`, which callers treat as a non-zero `CGSError` failure.
   - From Obs 5, `SLSSystemStatusBarGetWindowPreferredPosition` initializes `[x20]` with 4-byte `0x7f7fffff` (`FLT_MAX`) and writes a 4-byte `float` from the Mach reply. Passing a pointer to a 16-byte `CGPoint` writes only the first 4 bytes, leaving the remaining 12 bytes uninitialized and corrupting the resulting `CGPoint.x` and `CGPoint.y`.
   - From Obs 6, `SLSTransactionSystemStatusBarSetDropPriority` reads floating point register `s0`. Passing `Int32` in `w2` leaves `s0` uninitialized, committing garbage drop priorities.
   - From Obs 7, `SLSSystemStatusBarWindowGetDragState` and `SLSSystemStatusBarWindowIsDraggedOutOfBar` return values directly in `x0`. The C header declarations expecting `int32_t *` and `bool *` out-pointers do not match the binary calling convention.
3. **Layout Sorting Inversion**: From Obs 8, the documented contract specifies system items (`systemInsertOrder >= 0`) must take precedence on the trailing side of the menu bar. Because `systemInsertOrder` defaults to `-1` for third-party items and is evaluated last with `<` comparison, third-party items sort ahead of system items, directly violating the layout invariant.

---

## 3. Findings

### [Critical] Finding 1: Calling Convention and Return Value Defect in `SLSSystemStatusBarGetCurrentNavigationWindow`
- **Location**: `SkyLight_StatusBar_SPI.h:274`, `StatusBarSPI.swift:319-324`
- **Impact**: Window ID return value is treated as an error code; `outWid` pointer is never populated; register `x1` is clobbered.
- **Assembly Ground Truth**: Takes `(CGSConnectionID cid) -> CGSWindowID`.
- **Fix Direction**: Update signature in both files to:
  ```swift
  @_silgen_name("SLSSystemStatusBarGetCurrentNavigationWindow")
  public func SLSSystemStatusBarGetCurrentNavigationWindow(
      _ cid: CGSConnectionID
  ) -> CGSWindowID
  ```
  In C header:
  ```c
  CGSWindowID SLSSystemStatusBarGetCurrentNavigationWindow(CGSConnectionID cid);
  ```

### [Critical] Finding 2: Memory Layout and Type Mismatch in `SLSSystemStatusBarGetWindowPreferredPosition`
- **Location**: `SkyLight_StatusBar_SPI.h:273`, `StatusBarSPI.swift:312-318`
- **Impact**: System function writes 4 bytes (`Float`), but caller passes 16-byte `CGPoint`. Results in uninitialized memory reads and float-to-double corruption.
- **Assembly Ground Truth**: Takes `(CGSConnectionID cid, CGSWindowID wid, float *outPreferredPosition) -> CGSError`.
- **Fix Direction**:
  ```swift
  @_silgen_name("SLSSystemStatusBarGetWindowPreferredPosition")
  public func SLSSystemStatusBarGetWindowPreferredPosition(
      _ cid: CGSConnectionID,
      _ wid: CGSWindowID,
      _ outPos: UnsafeMutablePointer<Float>
  ) -> CGSError
  ```
  In C header:
  ```c
  CGSError SLSSystemStatusBarGetWindowPreferredPosition(CGSConnectionID cid, CGSWindowID wid, float *outPos);
  ```

### [Major] Finding 3: Non-Existent Symbol `CGSSetWindowOrigin`
- **Location**: `SkyLight_StatusBar_SPI.h:166`, `StatusBarSPI.swift:209-214`
- **Impact**: Linker error `Undefined symbols for architecture arm64: "_CGSSetWindowOrigin"` on any call site.
- **Fix Direction**: Replace with the actual SkyLight/CoreGraphics symbol `CGSMoveWindow` or `SLSMoveWindow`:
  ```swift
  @_silgen_name("SLSMoveWindow")
  public func SLSMoveWindow(
      _ cid: CGSConnectionID,
      _ wid: CGSWindowID,
      _ point: UnsafePointer<CGPoint>
  ) -> CGSError
  ```
  In C header:
  ```c
  CGSError SLSMoveWindow(CGSConnectionID cid, CGSWindowID wid, const CGPoint *point);
  ```

### [Major] Finding 4: Calling Convention / Register Mismatch in `SLSTransactionSystemStatusBarSetDropPriority`
- **Location**: `SkyLight_StatusBar_SPI.h:257-261`, `StatusBarSPI.swift:293-298`
- **Impact**: Function encodes `s0` (`float`). Declaring `dropPriority: Int32` places the value in `w2`, leaving `s0` uninitialized and committing garbage drop priorities.
- **Fix Direction**:
  ```swift
  @_silgen_name("SLSTransactionSystemStatusBarSetDropPriority")
  public func SLSTransactionSystemStatusBarSetDropPriority(
      _ transaction: SLSTransactionRef,
      _ wid: CGSWindowID,
      _ dropPriority: Float
  )
  ```
  In C header:
  ```c
  void SLSTransactionSystemStatusBarSetDropPriority(SLSTransactionRef transaction, CGSWindowID wid, float dropPriority);
  ```

### [Major] Finding 5: Out-Pointer Calling Convention Mismatch in Drag State SPIs
- **Location**: `SkyLight_StatusBar_SPI.h:276-277`
- **Impact**: Functions return scalar values directly in `x0`. Header prototypes declare out-pointers and `CGSError` returns.
- **Fix Direction**: Update prototypes in `SkyLight_StatusBar_SPI.h` and expose them in `StatusBarSPI.swift`:
  ```c
  int32_t SLSSystemStatusBarWindowGetDragState(CGSConnectionID cid, CGSWindowID wid);
  bool SLSSystemStatusBarWindowIsDraggedOutOfBar(CGSConnectionID cid, CGSWindowID wid);
  ```

### [Major] Finding 6: Inversion of System Item Sorting in `OmniSlotArbiterEngineActor.computeLayout`
- **Location**: `StatusBarSPI.swift:516-525`
- **Impact**: System items (`systemInsertOrder >= 0`) are displaced by third-party items (`systemInsertOrder = -1`) when priorities match; comparator violates transitivity when mixing items with and without preferred positions.
- **Fix Direction**: Refactor comparator to prioritize system items first:
  ```swift
  let sortedItems = visibleItems.sorted { lhs, rhs in
      let lhsIsSystem = lhs.systemInsertOrder >= 0
      let rhsIsSystem = rhs.systemInsertOrder >= 0
      if lhsIsSystem != rhsIsSystem {
          return lhsIsSystem && !rhsIsSystem
      }
      if lhsIsSystem {
          return lhs.systemInsertOrder < rhs.systemInsertOrder
      }
      if lhs.preferredPosition > 0 && rhs.preferredPosition > 0 {
          return lhs.preferredPosition < rhs.preferredPosition
      }
      if lhs.priority != rhs.priority {
          return lhs.priority < rhs.priority
      }
      return lhs.id.uuidString < rhs.id.uuidString
  }
  ```

### [Minor] Finding 7: Public API Usage in Test Harness
- **Location**: `StatusBarTestHarness.swift:179`
- **Impact**: Uses public CoreGraphics API `CGWindowListCopyWindowInfo` instead of private SkyLight SPI `SLSGetProcessMenuBarWindowList` or `SLSCopyWindowList`.

---

## 4. Adversarial Stress Test Results

| Challenge Scenario | Stress Target | Expected Behavior | Actual Behavior | Result |
|---|---|---|---|---|
| Link invocation of `CGSSetWindowOrigin` | Symbol resolution | Clean link to dynamic framework | Linker failure: `Undefined symbol: _CGSSetWindowOrigin` | **FAIL** |
| Register inspection of `SLSSystemStatusBarGetCurrentNavigationWindow` | ABI return convention | Return `CGSError`, write `outWid` | Ignores `outWid`; returns `CGSWindowID` in `w0` | **FAIL** |
| Memory write footprint of `SLSSystemStatusBarGetWindowPreferredPosition` | Pointer memory write | Writes 16-byte `CGPoint` | Writes 4-byte `Float` (`0x7f7fffff`) | **FAIL** |
| Register inspection of `SLSTransactionSystemStatusBarSetDropPriority` | Calling convention | Reads `w2` (`Int32`) | Reads `s0` (`Float`), ignores `w2` | **FAIL** |
| Disassembly of `SLSSystemStatusBarWindowGetDragState` | Out-pointer convention | Writes `outState`, returns `CGSError` | Returns `int32_t` directly in `x0` | **FAIL** |
| Third-party vs System item layout ordering | `computeLayout` sort invariant | System items placed at trailing edge | Third-party items (`-1`) sort before system items (`0`) | **FAIL** |
| Swift 6 Strict Concurrency compiler check | Compiler conformance | 0 errors, 0 warnings with complete strict concurrency | 0 errors, 0 warnings | **PASS** |
| Live WindowServer window creation & tagging | WindowServer integration | Creates status window at layer 25 with 64-bit tags | Window 62444 created, tagged, level 25 verified | **PASS** |
| Atomic transaction commit using method 1 | WindowServer transaction | Synchronous transaction commit | Commit succeeds cleanly | **PASS** |

---

## 5. Caveats
- No modifications were made to the source files during this review, strictly adhering to the review-only protocol.
- The disassembly analysis was conducted live against macOS 27.2 (`Darwin 27.2.0 arm64e`, Apple Silicon) using LLDB batch analysis against loaded frameworks.

---

## 6. Conclusion
The Status Bar deliverables provide an impressive foundation and pass pure Swift 6 strict concurrency checks without warnings. However, because several SPI declarations and ABI calling conventions fail at link time or cause memory corruption/uninitialized register usage, the work product cannot be approved in its current state.

**Verdict**: **REQUEST_CHANGES**

Addressing the 6 specific ABI, symbol, and sorting fixes listed in Findings 1–6 will bring the Status Bar SPI into full compliance with both the macOS ABI and OmniBlack engineering guidelines.

---

## 7. Verification Method
To independently reproduce and verify all findings:

1. **Verify Swift 6 Strict Concurrency Compilation**:
   ```bash
   swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library \
     -c /Users/barut/OmniBlack/Documentation/ReverseEngineering/StatusBar/StatusBarSPI.swift \
     -F /System/Library/PrivateFrameworks -framework SkyLight -o /tmp/rev2_spi.o
   ```
2. **Reproduce `CGSSetWindowOrigin` Link Failure**:
   ```bash
   swiftc -e 'import CoreGraphics; @_silgen_name("CGSSetWindowOrigin") func CGSSetWindowOrigin(_ cid: UInt32, _ wid: UInt32, _ pt: CGPoint) -> Int32; _ = CGSSetWindowOrigin(0, 0, .zero)' \
     -framework CoreGraphics -F /System/Library/PrivateFrameworks -framework SkyLight -o /tmp/test_cgs_link
   ```
3. **Verify LLDB Disassembly of Navigation Window Return Register**:
   ```bash
   lldb --batch -o 'disassemble -n SLSSystemStatusBarGetCurrentNavigationWindow' /tmp/rev2_harness
   ```
4. **Verify LLDB Disassembly of Preferred Position Memory Write**:
   ```bash
   lldb --batch -o 'disassemble -n SLSSystemStatusBarGetWindowPreferredPosition' /tmp/rev2_harness
   ```
5. **Verify LLDB Disassembly of Drop Priority Floating Point Register**:
   ```bash
   lldb --batch -o 'disassemble -n SLSTransactionSystemStatusBarSetDropPriority' /tmp/rev2_harness
   ```
