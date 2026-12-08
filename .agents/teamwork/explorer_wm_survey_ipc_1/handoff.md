# Handoff Report: Mach IPC Wire Protocols, MIG Routines, and WindowManager Subsystems

**Agent**: `explorer_wm_survey_ipc_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1`  
**Target Recipient**: `teamwork_preview_orchestrator_4` (`4217235b-c413-49fe-898b-edc142c80e14`)  
**Report Artifact**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/survey_ipc_report.md`  

---

## 1. Observation

1. **Dock.app MIG Subsystem (`com.apple.dock.server`) Binary Layout**:
   - Binary path: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (Mach-O 64-bit arm64e).
   - Subsystem dispatch table: Virtual address `0x1002bc698` in `__DATA_CONST.__const`.
   - Server demuxer: `dock_server_routine` at `0x1000af718`.
   - Routine Range: 96500 to 96551 (52 slots total).
   - Disassembly using `otool -arch arm64e -tvV /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` confirms 41 active routines and 11 deprecated/null slots returning `MIG_BAD_ID` (-303) at `0x0`:
     - Deprecated slots: 96502, 96503, 96510, 96513, 96514, 96532, 96534, 96535, 96536, 96537, 96551.
   - Exact assembly checks for routine 96507 (`MinimizeWindowWithTitle`) at `0x1000afb10`:
     ```asm
     00000001000afb28    ldr w8, [x0]
     00000001000afb2c    tbz w8, #0x1f, 0x1000afb84   ; Enforces MACH_MSGH_BITS_COMPLEX
     00000001000afb30    ldr w8, [x0, #0x18]
     00000001000afb34    cmp w8, #0x1                 ; msgh_descriptor_count == 1
     00000001000afb3c    ldr w8, [x0, #0x4]
     00000001000afb40    cmp w8, #0x48                ; msgh_size == 72 bytes (0x48)
     00000001000afb48    ldrb w8, [x0, #0x27]
     00000001000afb4c    cmp w8, #0x1                 ; type == MACH_MSG_OOL_DESCRIPTOR (1)
     00000001000afb54    ldr w4, [x0, #0x28]          ; descriptor size
     00000001000afb58    ldr w8, [x0, #0x40]          ; titleCnt
     00000001000afb5c    cmp w4, w8                   ; size must equal titleCnt
     ```
   - Routine 96519 (`GetRectAndOrientation`) at `0x10000b0d4`:
     - Checks `tbz w8, #0x1f` (complex message), descriptor count `0x1`, message size `0x38` (56 bytes), descriptor type `MACH_MSG_PORT_DESCRIPTOR` (0).
     - Registers client receive/send right into Dock's internal listener dictionary (`_CFMachPortCreateWithPort`, `_CFDictionarySetValue`).
     - Server pushes geometry notifications to registered ports via routine `0x10000b3a8`: sends Mach message with `msgh_id = 0x17af0` (97008), size 76 bytes (`0x4c`), containing `CGRect` (32 bytes), `orientation` (int32), `pinning` (int32), and flags.

2. **Reply Sizes in Dock.app Disassembly**:
   - In `0x1000aff80` (`GetContainerRect`, 96518): stores `CGRect` (32 bytes) at `x19 + 0x24` and flags at `x19 + 0x44`; total reply size = 72 bytes (`0x48`).
   - In `0x1000b0044` (`GetBooleanPreference`, 96520): stores `retCode` at `x19 + 0x20`, `boolean_t val` at `x19 + 0x24`; total reply size = 44 bytes (`0x2c`).
   - In `0x1000b0150` (`GetFloatPreference`, 96522): stores `retCode` at `0x20`, `float val` at `0x24`; reply size = 44 bytes (`0x2c`).
   - In `0x1000b0264` (`GetEnumPreference`, 96524): stores `retCode` at `0x20`, `int32_t val` at `0x24`; reply size = 44 bytes (`0x2c`).
   - In `0x1000b0370` (`GetOrientationPreference`, 96526): stores `orientation` at `0x24`, `pinning` at `0x28`, `aux` at `0x2c`; reply size = 48 bytes (`0x30`).
   - In `0x1000b0478` (`GetWorkspacesKeyBindings`, 96528): stores 5 x uint32_t shortcut slots at `0x24..0x37`; reply size = 56 bytes (`0x38`).
   - In `0x1000b06b8` (`GetWorkspacesCountPreference`, 96533): stores `count` at `0x24`; reply size = 44 bytes (`0x2c`).
   - In `0x1000af998` (`CopyPreferences`, 96505): sets `MACH_MSGH_BITS_COMPLEX`, descriptor count `1`, OOL descriptor at `0x1C`, `prefsCnt` at `0x34`; reply size = 56 bytes (`0x38`).

3. **WindowManager.app & WindowManager.framework Interfaces**:
   - Running launchd endpoints inspected via `launchctl print gui/501/com.apple.WindowManager.agent`:
     - `"com.apple.windowmanager.server"` (port `0x3971b`)
     - `"com.apple.windowmanager.external"` (port `0x38a27`)
     - `"com.apple.windowmanager.dragserver"` (port `0x3060f`)
   - Objective-C runtime inspection of `/System/Library/PrivateFrameworks/WindowManager.framework`:
     - `WindowManager.AgentXPCProxyServerInterface`: 53 methods including `xpcAssignWindows:toSpaces:removingFrom:fence:completion:`, `xpcAddWindowsToSpaceWithWindowIDs:spaceID:completion:`, `xpcSetStageManagerEnabled:completion:`, `xpcTileWindow:completion:`, `xpcPerformWindowSwapFadeFromWindow:toWindow:frameSpring:alphaSpring:completion:`, `xpcRequestLayoutControlWithCompletion:`.
     - `WindowManager.AgentXPCProxyClientInterface`: 12 delegate methods including `spacesDidChange:`, `spacesDidChangeOrder`, `windowingModeStateDidChange:`, `desktopPeekMonitorStateDidChange:`, `exposeModeDidChange:`.
   - Entitlements held by `WindowManager.app` (`codesign -d --entitlements :-`):
     - `com.apple.private.dock.spaces`
     - `com.apple.private.skylight.windowmanager`
     - `com.apple.private.skylight.capturegroupmodifier`
     - `com.apple.private.SkyLight.systemgestures`
     - `com.apple.runningboard.windowmanager`

4. **SLSTransaction Batching Engine in SkyLight.framework**:
   - Subsystem: `_CGXCGXServices_subsystem` (Base 30000). Commit routines: 30429 (`_XTransactionCommitAsync`), 30430 (`_XTransactionCommitSync`), 30310 (`_XTransactionCommit`), 30568 (`_XSetTransactionCompletion`).
   - Serialization helpers: Variable-length 7-bit integer packing (`__SLSTransactionEncode_packed64` / LEB128), UUID 16-byte packing (`__ZL32_SLSTransactionEncode_UUIDString`), 48-byte matrix write (`__SLSTransactionEncode_matrix48`).
   - Verified opcodes: `0x01` (WindowTransform), `0x02` (WindowAlpha), `0x03` (OrderWindow), `0x04` (WindowLockedBounds), `0x05` (ClearWindowLockedBounds), `0x06` (WindowShape), `0x08` (SystemAlpha), `0x0A` (SystemLevel), `0x0C` (MoveWindowWithGroup), `0x0E` (OrderWindowGroup), `0x12` (MoveWindowsToManagedSpace), `0x1C` (SetSpaceTransform), `0x1D` (SetSpaceShape), `0x1E` (SetSpaceOrderingWeight), `0x1F` (SetSpaceAbsoluteLevel), `0x20` (SetSpaceAlpha), `0x23` (WillSwitchSpaces), `0x2A` (SetManagedDisplayCurrentSpace), `0x2B` (SetManagedDisplayIsAnimating), `0x2C` (SetSpaceReveal), `0x69` (SetWindowCornerRadius), `0x86` (SetWindowContentBlurRadius), `0x88` (SetWindowTransform3D, 128B), `0x8C` (SetWindowTrustedForObscuring), `0x8E` (SetWindowTouchCornerResizeRegion).

5. **Existing OmniBlack Source Code Audit**:
   - `Sources/OmniBridge/include/OmniBridge_MachMIG.h`: Contains basic definitions for 32000, 30001, 30002, 30006, 30010, 30012, 30033, 30429, 30430, 30328, 30374, 30645. Lacks explicit C structs for the newly analyzed Dock MIG request/replies (96500, 96505, 96516, 96518, 96520, 96522, 96524, 96526, 96528, 96530, 96533, 96549, 96550).
   - `Sources/OmniBridge/OmniBridge.c` (lines 1609..1872): `OmniBridge_DockMachDemux` handles 96519, 96501, 96507, 96508, 96509, 96547, 96548, but returns a generic 36-byte `OmniMIGSimpleReply` for all remaining 34 active routines.

---

## 2. Logic Chain

1. **MIG Unmarshalling Invariant**: When AppKit or Cocoa applications invoke a MIG routine, the client stub (`mig_user.c`) expects a reply packet whose `msgh_size` matches the expected reply structure size. If a server returns an undersized reply (such as 36 bytes for `GetContainerRect` which expects 72 bytes, or for `GetOrientationPreference` which expects 48 bytes), the client unmarshalling stub encounters truncated parameters or reads undefined stack garbage, precipitating client crashes or beachball hangs.
2. **Dock Server Protocol Fidelity**: To fulfill OmniBlack's mission of owning the desktop shell and cleanly replacing or intercepting `com.apple.dock.server`, `OmniBridge_DockMachDemux` must construct replies conforming exactly to the sizes and field offsets extracted from `Dock.app`'s server stubs.
3. **Stage Manager & WindowManager Clean Integration**: `WindowManager.app` manages Stage Manager sets and window animations via XPC over `com.apple.windowmanager.server` using `AgentXPCProxyServerInterface`. By exposing and implementing this interface on OmniBlack's external compositor boundary, OmniBlack can control Stage Manager sets, window picking, and peek animations natively without in-process code injection.
4. **SLSTransaction Atomicity**: Scene graph mutations must be executed within `SLSTransactionCommitAsync` (30429) or `SLSTransactionCommitSync` (30430) with Universal Owner authority. In accordance with the Resting Transform Invariant, unscaled nominal window positioning requires an explicit offset transform $\text{Translation}(-fx, -fy)$ rather than the Identity matrix $\mathbf{I}$.

---

## 3. Caveats

- **macOS Major Version Differences**: The analysis was conducted directly against macOS 27.2 / Darwin 27.2.0 arm64e. On older releases (macOS 12 Monterey or macOS 13 Ventura), certain opcodes (e.g. `0x8C`, `0x8E`, `0x88`) or specific `WindowManager.framework` methods may differ slightly or be absent.
- **Root / Entitlement Gating**: Checking in `"com.apple.dock.server"` or `"com.apple.windowmanager.server"` directly with launchd requires terminating the corresponding system job (`com.apple.Dock.agent` / `com.apple.WindowManager.agent`) and possessing matching entitlements (`com.apple.private.dock.spaces`, `com.apple.private.skylight.windowmanager`).

---

## 4. Conclusion

The Mach IPC protocols, MIG routines, message layouts, and transaction batching mechanics of `com.apple.dock.server`, `SkyLight.framework`, and `WindowManager.framework` have been completely reverse engineered from live system binaries:
1. All 52 routines of `com.apple.dock.server` are cataloged with byte sizes, complexity flags, OOL memory descriptors, and port descriptors.
2. The dual-function mechanics of 96519 (`GetRectAndOrientation` registration + server push notification `0x17af0` / 97008) have been uncovered and structurally documented.
3. Complete compilable C structure definitions for requests and replies have been specified in `survey_ipc_report.md`.
4. The full Objective-C / Swift protocol interface for `WindowManager.framework` (`AgentXPCProxyServerInterface` with 53 methods and `AgentXPCProxyClientInterface` with 12 callbacks) has been extracted.
5. Concrete expansion plans for `docs/02_mach_ipc/` and `Sources/OmniBridge/include/` are established.

---

## 5. Verification Method

To independently verify the reverse engineering findings:

1. **Verify Disassembly of `com.apple.dock.server` Stubs**:
   ```bash
   otool -arch arm64e -tvV /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock | grep -A 25 "00000001000afb10"
   otool -arch arm64e -tvV /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock | grep -A 25 "000000010000b0d4"
   ```
   *Expected Result*: Verifies the exact instructions checking `msgh_size`, `MACH_MSGH_BITS_COMPLEX`, and descriptor types.

2. **Verify `WindowManager.framework` Objective-C Protocol Signatures**:
   ```bash
   python3 -c "
   import ctypes
   ctypes.cdll.LoadLibrary('/System/Library/PrivateFrameworks/WindowManager.framework/WindowManager')
   objc = ctypes.cdll.LoadLibrary('/usr/lib/libobjc.A.dylib')
   proto = objc.objc_getProtocol(b'WindowManager.AgentXPCProxyServerInterface')
   print('AgentXPCProxyServerInterface loaded:', hex(proto))
   "
   ```
   *Expected Result*: Returns non-null pointer address for `AgentXPCProxyServerInterface`.

3. **Verify Existing Project Build & Tests**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test
   ```
   *Expected Result*: Test suite builds and passes cleanly, verifying no regressions were introduced.

4. **Verify Report Artifacts**:
   - Inspect `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/survey_ipc_report.md`.
   - Inspect `/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_ipc_1/handoff.md`.
