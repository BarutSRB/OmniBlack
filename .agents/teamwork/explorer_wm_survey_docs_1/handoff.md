# Handoff Report: Reverse-Engineering Survey and Delta Expansion Plan

**Agent**: `explorer_wm_survey_docs_1`  
**Milestone**: macOS Window Management, SkyLight, Mach IPC, and WindowManager Subsystems Survey  
**Recipient**: `teamwork_preview_orchestrator_4` (`4217235b-c413-49fe-898b-edc142c80e14`)  
**Type**: Hard Handoff  
**Date**: September 26, 2026  

---

## 1. Observation

### A. Documentation Audit
- `docs/01_windowserver/`: Audited all 12 files. Covers core CGS/SLS transaction primitives (`SLSTransactionCreate`, `SLSTransactionCommit`), dirty region invalidation, external resize handshakes (`_CGSWindowSetResizeCoalesceTime`), and window tags. However, it lacks 32-bit transaction opcodes `0x0B` through `0x24` (specifically alpha, corner radii, borders, shadows, brightness, and backdrop filters) and window tags introduced in macOS 14/15 (`kCGSWindowTagStageManagerExclude`, `kCGSWindowTagTilingSnapPreview`).
- `docs/02_mach_ipc/`: Audited all 7 files. Documents `com.apple.dock.server` (MIG subsystem 96500) with routine offset tables 96500–96551. However, typed C request/reply structs are only provided for 7 routines; 45 routines lack full message layouts, and Subsystem 30000 space tiling routine IDs are omitted.
- `docs/macosspacesrev/`: Audited all decompiled files and analyses. In `03_SPACE_API_EVOLUTION.md`, the document asserts: *"In modern macOS (13+), all direct CGS space symbols (e.g. `CGSSpaceCreate`, `CGSAddWindowsToSpaces`) were removed from CoreGraphics and made completely inaccessible."*
- `docs/COMPONENT_PARITY_MAP.md`: Shows that CoreGraphics re-exports SkyLight symbols via `LC_REEXPORT_DYLIB`. Tool command `dyld_info -reexports /System/Library/Frameworks/CoreGraphics.framework/CoreGraphics` confirms 911 CGS/SLS symbols are dynamically re-exported and accessible. The barrier is entitlement gating (`com.apple.private.dock.spaces`), not symbol removal.

### B. Header & Codebase Audit
- `Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h`:
  Lines 20–21 verbatim:
  ```c
  #define kSLSTransactionOpcodeSetWindowLockedBounds 0x04
  #define kSLSTransactionOpcodeSetWindowBrightness   0x04
  ```
  Both opcodes are `#define`d to `0x04`. In SkyLight disassembly, `SetWindowLockedBounds` is `0x04` and `SetWindowBrightness` is `0x19`.
- `Sources/OmniBridge/OmniBridge.c`:
  Lines 1859–1872 verbatim:
  ```c
  default: {
      mig_reply_error_t *simpleReply = (mig_reply_error_t *)reply;
      simpleReply->Head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(req->msgh_bits), 0);
      simpleReply->Head.msgh_remote_port = req->msgh_remote_port;
      simpleReply->Head.msgh_local_port = MACH_PORT_NULL;
      simpleReply->Head.msgh_size = sizeof(mig_reply_error_t);
      simpleReply->Head.msgh_id = req->msgh_id + 100;
      simpleReply->NDR = NDR_record;
      simpleReply->retCode = KERN_SUCCESS;
      return KERN_SUCCESS;
  }
  ```
  Returns dummy `KERN_SUCCESS` for 45 out of 52 `com.apple.dock.server` MIG routines, violating the Zero Stub Policy.
- Compilation status:
  - `clang -fsyntax-only` on all headers in `Sources/OmniBridge/include/` succeeded with 0 warnings and 0 errors.
  - `swift build` on host completed cleanly in 0.43s.

### C. Binary Disassembly & Symbol Recovery
- Binary: `/System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager` (Apple Silicon `arm64e`).
- Swift mangled symbol: `$s13WindowManager0aB21TilingPositionRequestV8PositionO`
- Demangled enum cases recovered (21 discrete tiling cases):
  `top`, `bottom`, `left`, `right`, `topLeft`, `topRight`, `bottomLeft`, `bottomRight`, `quarters`, `rightQuarters`, `leftThreeUp`, `rightThreeUp`, `topThreeUp`, `bottomThreeUp`, `leftAndRight`, `rightAndLeft`, `topAndBottom`, `bottomAndTop`, `fill`, `center`, `untile`.
- Binary: `/System/Library/CoreServices/WindowManager.app/Contents/Info.plist`:
  Declares launchd MachServices:
  1. `com.apple.windowmanager.server`
  2. `com.apple.windowmanager.external`
  3. `com.apple.windowmanager.dragserver`
- Entitlements recovered:
  - `WindowManager.app`: `com.apple.private.skylight.windowmanager` (WindowServer connection flag bit 26), `com.apple.private.dock.spaces`.
  - `Dock.app`: `com.apple.private.skylight.universal-owner` (WindowServer connection flag bit 25), `com.apple.private.dock.spaces`, `com.apple.private.windowmanager`.

---

## 2. Logic Chain

1. **Dual-Framework Bifurcation**:
   - *Observation*: `WindowManager.framework` contains Swift symbols for tiling and gestures; `WindowManagement.framework` contains Objective-C symbols (`WMStage`, `WMWindowTransaction`, `_WMClientResizeWindowRequest`).
   - *Inference*: macOS 14+ split high-level user interface windowing logic (Stage Manager, macOS 15 tiling) into Swift (`WindowManager.framework`), while retaining the C/ObjC transactional geometry engine in `WindowManagement.framework` and `SkyLight.framework`.
   - *Conclusion*: OmniBlack must interface with both layers — private CGS/SLS primitives for atomic transactions and hardware borders, and `WindowManager.framework` for native macOS 15 tiling and Stage Manager parity.

2. **Opcode Collision Impact**:
   - *Observation*: `OmniBridge_SkyLightTransactions.h` maps both `kSLSTransactionOpcodeSetWindowLockedBounds` and `kSLSTransactionOpcodeSetWindowBrightness` to `0x04`.
   - *Inference*: In SkyLight's internal transaction processor (`SLSTransactionProcessActions`), opcode `0x04` reads fixed window bounds structs. Calling `SLSTransactionSetWindowBrightness` will send a brightness float payload into the bounds handler, corrupting window coordinates or panicking WindowServer.
   - *Conclusion*: Opcode `0x19` must be assigned to brightness, and missing opcodes (0x0B–0x24) must be added.

3. **Zero Stub Policy Violation**:
   - *Observation*: `OmniBridge.c:1859-1872` replies `KERN_SUCCESS` with a simple reply header to all routines from 96507 to 96551.
   - *Inference*: Routines like `dock_get_display_spaces` (96508) and `dock_spaces_request_switch` (96515) expect structured NDR data or complex Mach port descriptors. Returning an uninitialized simple error reply causes callers to fault or freeze.
   - *Conclusion*: Every routine must be implemented with a concrete request/reply struct, state tracking, and compliant Mach port transfer semantics.

4. **Documentation Delta vs. Duplication**:
   - *Observation*: Existing documentation contains valuable reverse-engineered baselines with localized omissions.
   - *Inference*: Creating duplicate files would fracture documentation consistency and maintenance.
   - *Conclusion*: A targeted delta expansion plan directly updates existing files, while creating a new, dedicated `docs/05_windowmanager/` module for the newly discovered subsystem.

---

## 3. Caveats

1. **Foreign Window Ownership without Entitlements**:
   - Under SIP-enabled environments, an unentitled process cannot acquire WindowServer connection flag bit 25 (`universal-owner`) or bit 26 (`windowmanager`).
   - While SIP is currently disabled on this development host, OmniBlack's design must accommodate graceful degradation: when running without universal-owner, OmniBlack can utilize `WindowManagerTilingPositionRequest` via `com.apple.windowmanager.external` or fallback to client-synchronized external resize protocols.
2. **macOS 15 Stage Manager State Volatility**:
   - If an external window manager manipulates window levels while Stage Manager is actively cycling stages, WindowServer can force-hide inactive stage windows. Stage Manager exclusion tags (`kCGSWindowTagStageManagerExclude`) must be applied before mutating window frames in active stages.

---

## 4. Conclusion

1. The reverse-engineering survey of macOS window management is complete. The full technical report has been generated at:
   `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_docs_1/survey_docs_report.md`
2. All 21 discrete cases of macOS 15 native window tiling have been demystified and recovered from `WindowManager.framework`.
3. The exact delta expansions for existing files (`docs/01_windowserver/`, `docs/02_mach_ipc/`, `docs/macosspacesrev/`, `docs/COMPONENT_PARITY_MAP.md`) and the full structural specification for `docs/05_windowmanager/` (5 comprehensive docs) are finalized.
4. Concrete C and Swift code fixes have been specified for `OmniBridge_SkyLightTransactions.h`, `OmniBridge_MachMIG.h`, and `OmniBridge.c` to eliminate opcode collisions and achieve 100% compliance with OmniBlack's Zero Stub Policy and External Compositor Boundary.

---

## 5. Verification Method

To independently verify the observations, symbols, and compilation states:

1. **Verify Binary Symbols & Tiling Cases**:
   ```bash
   nm -gU /System/Library/PrivateFrameworks/WindowManager.framework/Versions/A/WindowManager | grep TilingPositionRequest
   ```
   *Expected output*: Demangled symbols containing `WindowManagerTilingPositionRequest.Position` and `synchronouslyTileWindow`.

2. **Verify WindowManager MachServices & Entitlements**:
   ```bash
   plutil -p /System/Library/CoreServices/WindowManager.app/Contents/Info.plist | grep MachServices -A 10
   codesign -d --entitlements :- /System/Library/CoreServices/WindowManager.app
   ```
   *Expected output*: MachServices `com.apple.windowmanager.server`, `external`, `dragserver` and entitlement `com.apple.private.skylight.windowmanager`.

3. **Verify Header Compilation & Syntax**:
   ```bash
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge.h
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_MachMIG.h
   ```
   *Expected output*: Clean exit with code 0.

4. **Verify Swift Strict Concurrency Build**:
   ```bash
   swift build
   ```
   *Expected output*: Build complete with zero warnings and zero errors.

5. **Verify Opcode Collision in Header**:
   ```bash
   grep -n "kSLSTransactionOpcode" Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
   ```
   *Expected output*: Lines 20 and 21 both showing value `0x04`.
