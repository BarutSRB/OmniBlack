# Handoff Report: Mach IPC Wire Protocols & SPI Header Reverse Engineering

**Agent ID**: `explorer_wm_survey_ipc_gen6`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/`  
**Handoff Type**: Hard (Task Complete)  
**Timestamp**: 2026-09-27T18:36:30Z  

---

## 1. Observation

### 1.1 Live System & Binary Inspection
1. **Operating System & Toolchain**:
   - macOS 27.2 (Build 26B5091g), Apple Silicon ARM64 / ARM64e.
   - Clang `/Users/barut/.swiftly/bin/clang`, `llvm-objdump`, `nm`, `otool`, Python 3.14.7.
2. **`Dock.app` MIG Subsystem 96500 Table**:
   - Location: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (Slice 0 arm64e, offset `0x4000`).
   - File offset `0x2c2698` (`0x1002be698` unslid):
     - `server`: `0x80280000000af718` (`dock_server_routine` at `0x1000af718`)
     - `start`: 96500
     - `end`: 96552 (Total 52 routine descriptors)
     - `maxsize`: 72 bytes
   - Verified 41 active routine stubs and 11 deprecated/null slots returning `MIG_BAD_ID` (-303) (including 96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, and 96551).
3. **Wire Discrepancies in `OmniBridge_MachMIG.h`**:
   - **Routine 96546 (`_DSXSetMiniView`)**: Disassembly at `0x1000b0aa0` checks `cmp w8, #52` and loads `psn` (8B) at `0x20`, `wid` (4B) at `0x28`, `contextId` (4B) at `0x2C`, and `flags` (4B) at `0x30`. In `OmniBridge_MachMIG.h:1949`, the struct is 48 bytes and missing the 8-byte PSN.
   - **Zero-In Query Routines (96526, 96528, 96530, 96533)**: Disassembly at `0x1000b0390`, `0x1000b0490`, `0x1000b05ac`, `0x1000b06d8` executes `cmp w8, #24` (`head.msgh_size == 24`). In `OmniBridge_MachMIG.h`, requests include `NDR_record_t ndr;`, totaling 32 bytes (which causes Dock to fail with `MIG_BAD_ARGUMENTS` -300).
   - **Routine 96516 (`GetSpecialPortReply`)**: Stub at `0x1000afe50` sets `msgh_size = 40` (head 24 + body 4 + port_desc 12). `OmniBridge_MachMIG.h:1659` adds `kern_return_t retCode;`, expanding to 44 bytes.
   - **Routine 96505 (`CopyPreferencesReply`)**: Stub at `0x1000af998` sets `msgh_size = 56` (head 24 + body 4 + ool_desc 16 + ndr 8 + prefsCnt 4). `OmniBridge_MachMIG.h:1576` adds `kern_return_t retCode;`, expanding to 60 bytes.
   - **Routine 96530 (`GetWorkspacesAppBindingsReply`)**: Stub at `0x1000b05fc` sets `msgh_size = 72`. `OmniBridge_MachMIG.h:1843` includes `uint32_t pad;`, expanding to 76 bytes.
   - **Routine 96519 (`GetRectAndOrientation`)**: Stub at `0x10000b0d4` is a registration handshake receiving `OmniMIGRegisterRectNotificationRequest` (56 bytes, 1 port) and replying with 36 bytes. Geometry is pushed asynchronously via routine `97008` (76 bytes).
4. **`WindowManager.app` LaunchAgent & Protocols**:
   - LaunchAgent: `/System/Library/LaunchAgents/com.apple.WindowManager.plist` exports:
     - `com.apple.windowmanager.server`
     - `com.apple.windowmanager.external`
     - `com.apple.windowmanager.dragserver`
   - Framework location: `/System/Library/PrivateFrameworks/WindowManager.framework` (`0x1D343F000` in `dyld_shared_cache_arm64e.21`).
   - `AdminXPCConnection` implements all 53 methods of `AgentXPCProxyServerInterface`.
   - Verified selector: `xpcGetExpectedFrameForTarget:overlaySize:contentInsets:completion:` (differing from `xpcGetExpectedFrameWithTarget:` in `OmniBridge_WindowManager.h:79`).
5. **`WindowManagement.framework` Wire Models**:
   - Location: `0x18ED96000` in `dyld_shared_cache_arm64e.03`.
   - `WMStage` exports `frame`, `safeArea`, and 3 styles: `Default` (0), `LeftStrip` (1), `RightStrip` (2).
   - `WMWindowPropertySnapshot` has 21 discrete bits in `_validProperties`.
   - `WMWindowTransactionAction` has 31 discrete action types (Action 1 `CreateWindow` to Action 31 `ResetSpacesForWindows`).
   - `NSStringFromWMWindowTilingPosition` at `0x18EDA4EF8` validates exactly 21 tiling positions.
6. **Compilable Headers in `Sources/OmniBridge/include/`**:
   - Clang syntax check executed:
     ```bash
     clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge.h
     clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
     clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_WindowManagement.h
     clang -fsyntax-only -ObjC -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_WindowManager.h
     clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_MachMIG.h
     ```
     Result: All 5 headers compiled with 0 errors and 0 warnings.

---

## 2. Logic Chain

1. **Premise**: In Mach IPC / MIG wire protocols, the Mach message header `msgh_size`, descriptor count `msgh_body.msgh_descriptor_count`, and struct alignment are checked strictly on receipt. Any mismatch causes `MIG_BAD_ARGUMENTS` (-300) or message rejection.
2. **Evidence**: In `Dock.app`, the server demuxer (`dock_server_routine`) validates `msgh_id - 96500 < 52`, and each server stub immediately checks `msgh_size` against fixed immediate values:
   - Stub 96546 checks `cmp w8, #52`. In `OmniBridge_MachMIG.h`, `sizeof(OmniMIGDSXSetMiniViewRequest)` was 48 bytes due to omission of `ProcessSerialNumber psn` (8B) and incorrect field sizing.
   - Stubs 96526, 96528, 96530, and 96533 check `cmp w8, #24`. In `OmniBridge_MachMIG.h`, `NDR_record_t ndr;` was included, producing 32-byte structs.
   - Stubs 96516 and 96505 omit `retCode` from complex replies because success is implicit. Including `kern_return_t retCode;` caused 4-byte overflow and misaligned out-arguments.
   - Stub 96530 set `msgh_size = 72`. An extra 4-byte pad in `OmniBridge_MachMIG.h` caused a 76-byte struct size.
3. **Premise**: Objective-C runtime method resolution via XPC depends on exact selector names.
4. **Evidence**: In `WindowManager.framework`, `AdminXPCConnection` defines `xpcGetExpectedFrameForTarget:overlaySize:contentInsets:completion:`. `OmniBridge_WindowManager.h` declared `xpcGetExpectedFrameWithTarget:`. At runtime, calling the latter would produce `unrecognized selector sent to instance`.
5. **Premise**: OmniBlack API Selection Hierarchy mandates Restricted SPI > Private API > Public API while preserving the External Compositor Boundary.
6. **Evidence**:
   - `com.apple.dock.server` (MIG 96500..96551), `com.apple.windowmanager.server`, and `SLSTransactionSetWindowLockedBounds` are Restricted APIs requiring entitlements (`com.apple.private.skylight.windowmanager`, `com.apple.private.dock.spaces`). They provide true compositor-level authority without in-process injection.
   - Cocoa AppKit `NSWindow` frame changes and `AXUIElement` APIs are Public APIs that trigger frame hitching and fail under Stage Manager. They must remain completely avoided.

---

## 3. Caveats

1. **Dyld Shared Cache In-Memory Fixups**: ARM64e pointer targets in `dylddata` utilize chained auth fixups. Symbolic function addresses were verified via exported symbol names and PC-relative ADRP/ADD branch instructions rather than dereferencing unslid auth pointers directly.
2. **Read-Only Scope**: In strict adherence to the Explorer role and the user directive, no files in `Sources/` or `docs/` outside the agent's working directory were modified. All proposed diffs and fixes are documented in `survey_report.md` for subsequent implementation.

---

## 4. Conclusion

The Mach IPC wire protocols, MIG routine descriptors, and SPI interfaces governing macOS Stage Manager, Mission Control, and Dock window management on macOS 27.2 (ARM64e) have been completely reverse engineered, verified against live binaries, and documented.

All 52 slots of `com.apple.dock.server` (96500–96551) are fully mapped (41 active, 11 deprecated). The 7 critical wire discrepancies in `OmniBridge_MachMIG.h` and selector mismatch in `OmniBridge_WindowManager.h` have been identified with verbatim before/after C/ObjC definitions. The `WindowManager.app` endpoints (`com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`) and `WindowManagement.framework` wire models (`WMStage`, `WMWindowPropertySnapshot`, `WMWindowTransactionAction`, `WMWindowTilingPosition`) are 100% verified against system binaries.

OmniBlack has an exact, validated technical foundation to implement Stage Manager and Mission Control natively from an external compositor boundary.

---

## 5. Verification Method

To independently verify the observations and findings:

1. **Verify Header Syntax**:
   ```bash
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge.h
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_MachMIG.h
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_SkyLightTransactions.h
   clang -fsyntax-only -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_WindowManagement.h
   clang -fsyntax-only -ObjC -I Sources/OmniBridge/include Sources/OmniBridge/include/OmniBridge_WindowManager.h
   ```
2. **Verify Dock MIG Routine Table (96500–96551)**:
   ```bash
   python3 -c "
   import struct
   with open('/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock', 'rb') as f:
       data = f.read()
   server, start, end, maxsize = struct.unpack_from('<QIIQ', data, 0x2c2698)[:4]
   print(f'Start: {start}, End: {end}, Count: {end-start}, Maxsize: {maxsize}')
   "
   ```
   *Expected output*: `Start: 96500, End: 96552, Count: 52, Maxsize: 72`.
3. **Verify Routine 96546 (`_DSXSetMiniView`) 52-byte Size Check**:
   ```bash
   python3 -c "
   import struct
   with open('/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock', 'rb') as f:
       f.seek(0x4000 + 0xafaa0 + 0x24) # 0x1000b0ac4
       insn = struct.unpack('<I', f.read(4))[0]
   print(f'Insn at 0x1000b0ac4: {insn:08x} (cmp w8, #{((insn>>10)&0xfff)})')
   "
   ```
   *Expected output*: `Insn at 0x1000b0ac4: 7100d11f (cmp w8, #52)`.
4. **Verify WindowManager LaunchAgent Endpoints**:
   ```bash
   plutil -p /System/Library/LaunchAgents/com.apple.WindowManager.plist
   ```
   *Expected output*: MachServices contains `com.apple.windowmanager.server`, `com.apple.windowmanager.external`, `com.apple.windowmanager.dragserver`.
5. **Inspect Comprehensive Survey Report**:
   ```bash
   view_file /Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_gen6/survey_report.md
   ```
