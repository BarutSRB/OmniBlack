# Handoff Report: Reverse Engineering of WindowServer & SkyLight Mach MIG IPC Subsystems

**Agent**: `teamwork_preview_explorer_survey_12_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_12_1/`  
**Host Architecture**: Apple Silicon `arm64e` (Darwin Kernel 27.2.0, macOS 27.2)  
**Deliverable Document**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_12_1/analysis.md`  

---

## 1. Observation

Direct observations and evidence obtained from the host operating system:

1. **WindowServer Binary Structure & Execution**:
   - The launcher binary at `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer` is a 105,744-byte Mach-O arm64e executable.
   - Disassembly via `otool -tv` verifies that `_main` immediately drops privileges to UID 88 / GID 88 (`_windowserver`), initializes sandbox profiles, and transfers control to `_SLXServer` inside `SkyLight.framework`. All Mach IPC subsystems reside within `SkyLight.framework`.

2. **Launchd Bootstrap Registrations**:
   - `/System/Library/LaunchDaemons/com.apple.WindowServer.plist` defines MachServices:
     - `com.apple.windowserver` (`true`)
     - `com.apple.windowserver.active` (`HideUntilCheckIn = true`)
     - `com.apple.windowserver.watchdog` (`HideUntilCheckIn = true`)
     - `com.apple.CARenderServer` (`HideUntilCheckIn = true`)
     - `com.apple.CoreDisplay.master` (`HideUntilCheckIn = true`)
     - `com.apple.CoreDisplay.Notification` (`HideUntilCheckIn = true`, `ResetAtClose = true`)
     - `com.apple.VirtualDisplay` (`HideUntilCheckIn = true`)
     - `com.apple.SpatialConnect.host` (`HideUntilCheckIn = true`)
     - `com.apple.iohideventsystem` (`ResetAtClose = true`)
     - `com.apple.backboard.hid-services.xpc` (`_ExperimentalNonLaunching = true`)
   - Running `launchctl print system/com.apple.WindowServer` verifies live active port rights on WindowServer (PID 621):
     `com.apple.windowserver` (port 0x13803), `com.apple.windowserver.active` (port 0x11603), `com.apple.CARenderServer` (port 0x11503), `com.apple.iohideventsystem` (port 0x29733).
   - Running `launchctl print gui/501/com.apple.Dock.agent` verifies live active port rights on Dock (PID 1387):
     `com.apple.dock.server` (port 0xdf103), `com.apple.dock.spaces` (port 0xdf203), `com.apple.dock.fullscreen` (port 0xdf303).

3. **WindowServer Bootstrap Registration Call Chain in `SkyLight`**:
   - `CGXRootWindowServerPort` (`0x1828d27f0`): invokes `bootstrap_check_in(bootstrap_port, "com.apple.windowserver", &sRootPort)`.
   - `CGXActiveWindowServerPort` (`0x1828d2a14`): invokes `bootstrap_check_in(bootstrap_port, "com.apple.windowserver.active", &sActivePort)`.
   - `CGXEnableRootWindowServerPort` (`0x1828d2790`): attaches callback `rootRendezvousHandler` (`0x1828d2940`) to both ports.
   - `rootRendezvousHandler` routes incoming messages to `CGXRendezvous_server` (`0x182b218bc`), serving Subsystem 29000 (`_CGXCGXRendezvous_subsystem`).

4. **Discovery of 6 MIG Subsystems in `SkyLight.framework` (arm64e Dyld Shared Cache)**:
   By traversing `mig_subsystem_t` table structures in `SkyLight` (`0x19587d000`, slide `0x131e8000`), 6 subsystems were verified:
   - `_CGXCGXRendezvous_subsystem` at `0x1f540ce38` (demuxer `0x195d06008`, Range 29000–29041, 42 routines, max reply 68 bytes).
   - `_CGXCGXServices_subsystem` at `0x1f540e7d0` (demuxer `0x195d19bb4`, Range 30000–30647, 648 routines, max reply 73,824 bytes).
   - `_CGXCGXWindowServer_subsystem` at `0x1f540da70` (demuxer `0x195d0da1c`, Range 32000–32073, 74 routines, max reply 4,148 bytes).
   - `_WSXServicesRelocated_subsystem` at `0x1f540d4e8` (demuxer `0x195d09ecc`, Range 33000–33028, 29 routines, max reply 56 bytes).
   - `_WSXServerRelocated_subsystem` at `0x1f540e620` (demuxer `0x195d15088`, Range 34000–34009, 10 routines, max reply 72 bytes).
   - `_DDXCGXHMD_subsystem` at `0x1f540cce0` (demuxer `0x195d04508`, Range 35000–35004, 5 routines, max reply 52 bytes).
   Total SkyLight MIG routines: **808 routines**.

5. **Discovery of Dock MIG Subsystem in `Dock.app`**:
   - Binary: `/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock` (Slice 0 offset `0x2c2698`, VA `0x1002bc698`).
   - Demuxer `dock_server_routine` (`0x1000af718`), Range 96500–96551 (52 routine slots: 42 active, 10 deprecated/null, max reply 72 bytes).

6. **Key Routine Implementation Analysis**:
   - `_XNewConnectionPort` (32000 at `0x182b25a58`): Evaluates `MACH_MSGH_BITS_COMPLEX`, demands exactly 2 port descriptors (event receive right, death watch port) and inline client name string; returns server connection port and CID.
   - `_XSetUniversalOwner` (30001 at `0x1829ca6e0` / `0x1872b368c`): Gated on audit token entitlement `com.apple.private.skylight.universal-owner`. Sets bit 25 (`0x02000000`) in `CGXConnection` flags (`+0x88`).
   - `_XSetOtherUniversalConnection` (30002 at `0x1829ca8c4` / `0x19a77722c`): Gated ONLY on caller having bit 25. Delegates bit 25 to target connection ID without evaluating target entitlements. Dispatched asynchronously (`rcv_size = 0`).
   - `_XTransactionCommitAsync` (30429 at `0x182b4fde4`): Unmarshals out-of-line memory descriptor (`mach_msg_ool_descriptor_t`) containing serialized `SLSTransaction` payload, passing directly to `PKGTransactionCommit`.

---

## 2. Logic Chain

1. **Observation 1 & 2 -> Execution Target**: Because `WindowServer` transfers control to `_SLXServer` inside `SkyLight.framework`, reverse engineering the display server's IPC surface requires analyzing `SkyLight.framework` within the dyld shared cache rather than the small launcher on disk.
2. **Observation 3 -> Initial Entry Point**: Since `CGXRootWindowServerPort` and `CGXActiveWindowServerPort` register `rootRendezvousHandler` using `CGXRendezvous_server`, clients initially communicating over `com.apple.windowserver` only have access to Subsystem 29000 (Rendezvous: server info, session management, timeline connections).
3. **Observation 4 & 6 (`_XNewConnectionPort`) -> Connection Elevation**: Clients connect to `com.apple.windowserver` (or `com.apple.windowserver.active`) and invoke message ID 32000 (`_XNewConnectionPort` via Subsystem 32000) passing an event receive right and death port. WindowServer responds with a dedicated per-connection Mach port (`CGXConnection`), which unlocks Subsystem 30000 (`_CGXCGXServices_subsystem`, 648 routines) for window and display manipulation.
4. **Observation 6 (`30001` vs `30002`) -> Universal Ownership Architecture**: Because `_XSetUniversalOwner` (30001) strictly checks the caller's audit token for entitlement `com.apple.private.skylight.universal-owner`, unentitled third-party processes cannot self-elevate. However, `_XSetOtherUniversalConnection` (30002) allows any existing Universal Owner to delegate full ownership rights (bit 25) to another connection without target entitlement verification. This allows OmniBlack (or a privileged coordinator) to delegate universal window control to auxiliary worker processes or subcomponents.
5. **Observation 4 & 6 (`30429`) -> High Performance Atomic Batching**: Modern window operations avoid single-call roundtrips. Instead, window movements, ordering, and level adjustments are serialized into an out-of-line memory descriptor passed via `_XTransactionCommitAsync` (30429). The kernel maps the memory directly to WindowServer, where `PKGTransactionCommit` applies the transaction atomically at the display vblank boundary.
6. **Observation 5 -> Dock Interoperability**: `com.apple.dock.server` remains the definitive IPC mechanism for tile bouncing (96501), window minimization (96507/96508), restore (96509/96515), and geometry queries (96519). OmniBlack's mock server in `Sources/OmniBridge/OmniBridge.c` matches the 52-routine jump table layout exactly.

---

## 3. Caveats

1. **Dyld Shared Cache Slide**: The absolute virtual addresses in the dyld shared cache (`0x19587d000` base, slide `0x131e8000` on this boot) vary per boot due to kernel ASLR. All code interacting directly with these pointers must use `dlsym` or calculate offsets relative to `_dyld_get_image_header` for `SkyLight`.
2. **Entitlement Restrictions**: Invoking `_XSetUniversalOwner` (30001) requires code-signing with the restricted entitlement `com.apple.private.skylight.universal-owner`. Without SIP disabled or Apple platform signing, calling 30001 returns error `0x3e8` (`kCGErrorIllegalArgument`). Auxiliary processes should be granted ownership via `_XSetOtherUniversalConnection` (30002) by a process possessing the entitlement.
3. **Internal Data Formats for OOL Transactions**: The exact byte stream encoding of `SLSTransaction` payload inside `_XTransactionCommitAsync` (30429) is internal to `SkyLight`. While the MIG wrapper structure is completely mapped and compilable, client code should prefer `SLSTransactionCreate` / `SLSTransactionCommit` SPIs when available, falling back to raw MIG OOL construction only when bypassing framework hooks.

---

## 4. Conclusion

1. **Bootstrap Topology**: WindowServer exposes 10 MachServices in launchd. The primary communication bootstrap ports are `com.apple.windowserver` and `com.apple.windowserver.active`.
2. **Subsystem Mapping**: All 6 MIG subsystems in `SkyLight` (808 routines) and the Dock subsystem (52 routines) have been completely identified, cataloged, and mapped:
   - Rendezvous: 29000–29041 (42 routines)
   - Services: 30000–30647 (648 routines)
   - WindowServer: 32000–32073 (74 routines)
   - Services Relocated: 33000–33028 (29 routines)
   - Server Relocated: 34000–34009 (10 routines)
   - DDXCGXHMD: 35000–35004 (5 routines)
   - Dock Server: 96500–96551 (52 routines)
3. **C Interface Availability**: Compilable C headers and struct definitions for all key message types (`CGXNewConnectionRequest`, `CGXSetUniversalOwnerRequest`, `CGXSetOtherUniversalConnectionRequest`, `CGXMoveWindowRequest`, `CGXOrderWindowRequest`, `CGXTransactionCommitAsyncRequest`, etc.) are provided in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_survey_12_1/analysis.md`.
4. **Conformance**: The findings strictly adhere to OmniBlack's API Selection Hierarchy (Restricted MIG SPI > Private SkyLight SPI > Public API) and the Zero Stub policy.

---

## 5. Verification Method

To independently verify all findings on the host machine, execute the following commands:

1. **Verify WindowServer & Dock MachServices**:
   ```bash
   launchctl print system/com.apple.WindowServer | grep -E "com.apple.windowserver|CARenderServer"
   launchctl print gui/$(id -u)/com.apple.Dock.agent | grep "com.apple.dock.server"
   ```
   *Expected Output*: Active Mach port endpoints matching ports recorded in Section 2 of `analysis.md`.

2. **Verify Dock MIG Subsystem in Slice 0**:
   ```bash
   otool -v -s __DATA_CONST __const /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock | head -n 40
   ```
   *Expected Output*: Demuxer function pointer `0x1000af718`, base ID 96500 (`0x000178fc`), max ID 96552 (`0x00017930`), max reply size 72 (`0x00000048`).

3. **Verify SkyLight Subsystem Demuxer Symbols**:
   ```bash
   nm -gU /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight | grep "_subsystem"
   ```
   *Expected Output*:
   - `__CGXCGXRendezvous_subsystem`
   - `__CGXCGXServices_subsystem`
   - `__CGXCGXWindowServer_subsystem`
   - `__WSXServicesRelocated_subsystem`
   - `__WSXServerRelocated_subsystem`
   - `__DDXCGXHMD_subsystem`

4. **Verify Project Compilation & Existing Mock Demuxer**:
   ```bash
   swift test
   ```
   *Expected Output*: OmniBlack test suite passes with 0 warnings and 0 errors, validating the existing `OmniBridge` mock Dock Mach demuxer.

5. **Invalidation Conditions**:
   - Modification of MIG base IDs in future major macOS versions (e.g. macOS 28+).
   - Invalidation of dyld shared cache offsets across host reboots (requires re-reading `_dyld_get_image_header` slide).
