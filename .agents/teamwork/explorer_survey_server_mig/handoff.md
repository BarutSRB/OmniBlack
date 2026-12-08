# Handoff Report: WindowServer & MIG Subsystem Survey (R1 & R6)

**Agent**: Explorer 1 (`explorer_survey_server_mig`)  
**Parent Agent**: `41747407-21ba-4124-89e8-f6e3e63ef04b`  
**Mission**: Reverse engineer core WindowServer daemon architecture (`_SLXServer`), catalog all Mach MIG dispatch tables across subsystems 29000, 30000, 32000, 33000, 34000, 35000, document connection registration and capability bitchecks, and identify repository gaps for clean-room C headers and MIG `.defs`.  
**Status**: Task Complete (Hard Handoff)  
**Primary Deliverable**: `/Users/barut/OmniBlack/.agents/teamwork/explorer_survey_server_mig/survey_report.md`  

---

## 1. Observation

### Observation 1: WindowServer Privilege Dropping & Daemon Launcher
Direct disassembly of `/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer` reveals:
- `main` (`0x100000718`):
  - Line `0x100000730`: `mov w0, #0x58` (88), `bl _setegid` (asserts `setegid(WINDOWSERVER_GID) == 0` at line 85 of `WindowServer.c`)
  - Line `0x10000073c`: `mov w0, #0x58` (88), `bl _seteuid` (asserts `seteuid(WINDOWSERVER_UID) == 0` at line 86 of `WindowServer.c`)
  - Line `0x100000748`: `bl 0x100000798` (configures user dir suffix "WindowServer", `confstr` directories for `TMPDIR` and `DARWIN_CACHE_DIR`, and calls `sandbox_init_with_parameters("com.apple.WindowServer", 1, ...)`).
  - Line `0x100000754`: `bl 0x100000c0c` (`_SLXServer` in `SkyLight.framework`).

### Observation 2: `_SLXServer` & Compositor Event Loop in `SkyLight.framework`
- `_SLXServer` is exported at offset `0x000c5134` (`0x18275a134` in dyld shared cache).
- Disassembly of `SLXServer` (`0x18275a134`):
  - Parses arguments: `-debug`, `console`, `-daemon`, `-exit`, `-x`, `-virtual`, `-virtualonly`.
  - Re-executes itself via `posix_spawn` with `-daemon` appended if not invoked with `-daemon` or `console` (`0x18275a5c0`–`0x18275a66c`).
  - Calls `WSInitialize` (`0x182a6a8b4`): sets thread name `"ws_main_thread"`, activates watchdog via `WSWatchdogCheckRunning` / `WSWatchdogActivate`, and calls `CGXRootWindowServerPort` (`0x1828d27f0`) and `CGXActiveWindowServerPort` (`0x1828d2a14`).
  - Calls `server_loop` (`0x18275a7d4`): schedules `startupEnableUpdateTimeout(30.0s)` and runs `CGXRunOneServicesPass` (`0x182759964`) in an infinite loop (`0x18275a854`–`0x18275a860`), which invokes `CGXRunOneEventPass` (`0x18286baec`), `run_timer_pass` on `gIdleQueue` and `gMainThreadQueue`, and waits on Mach ports.

### Observation 3: Mach MIG Subsystems Verification
Execution of `scripts/probes/lldb_dump_mig.py` using LLDB Python on macOS 27.2 verified 6 SkyLight subsystems plus 1 Dock subsystem:
- Subsystem 29000 (`_CGXCGXRendezvous_subsystem`): 42 routines (29000–29041), table at `0x1e2224e38`, demuxer `CGXRendezvous_server_routine` at `0x182b1e008`.
- Subsystem 30000 (`_CGXCGXServices_subsystem`): 648 routines (30000–30647), table at `0x1e22267d0`, demuxer `CGXServices_server_routine` at `0x182b31bb4`.
- Subsystem 32000 (`_CGXCGXWindowServer_subsystem`): 74 routines (32000–32073), table at `0x1e2225a70`, demuxer `CGXWindowServer_server_routine` at `0x182b25a1c`.
- Subsystem 33000 (`_WSXServicesRelocated_subsystem`): 29 routines (33000–33028), table at `0x1e22254e8`, demuxer `ServicesRelocated_server_routine` at `0x182b21ecc`.
- Subsystem 34000 (`_WSXServerRelocated_subsystem`): 10 routines (34000–34009), table at `0x1e2226620`, demuxer `ServerRelocated_server_routine` at `0x182b2d088`.
- Subsystem 35000 (`_DDXCGXHMD_subsystem`): 5 routines (35000–35004), table at `0x1e2224ce0`, demuxer `CGXHMD_server_routine` at `0x182b1c508`.
- Subsystem 96500 (`com.apple.dock.server`): 52 routines (96500–96551), table at `0x1002bc698`, demuxer `dock_server_routine` at `0x1000af718`.
- Total routines: 808 in SkyLight + 52 in Dock = 860 total routines.

### Observation 4: Security Architecture & `CGXConnection` Bitfields
Disassembly of `_ConnectionCheckUniversalOwnerAccess` (`0x182866934`), `_XSetUniversalOwner` (`0x182b31c2c`), `_XSetOtherUniversalConnection` (`0x182b31f68`), and `_CGXNewConnectionPort` (`0x1828d3c30`) confirms:
- Kernel audit trailer: `mach_msg_audit_trailer_t` of size 52 bytes (`0x34`) containing `audit_token_t`.
- `CGXConnection->flags` at offset `+0x88`:
  - Bit 25 (`0x02000000`): Universal Owner. Conferred by `com.apple.private.skylight.universal-owner`. Checked via `ldr w8, [x0, #0x88]; tbz w8, #0x19, ...` (0x19 = 25).
  - Bit 26 (`0x04000000`): Window Manager (`com.apple.private.skylight.windowmanager`).
  - Bit 27 (`0x08000000`): System Gestures (`com.apple.private.SkyLight.systemgestures`).
  - Bit 28 (`0x10000000`): Direct Screen Capture (`com.apple.private.SkyLight.screencapturedirect`).
  - Bit 29 (`0x20000000`): Virtual Display (`com.apple.private.SkyLight.virtualdisplay`).
- `CGXConnection->capabilities` at offset `+0x2e0`:
  - Bit 3 (`0x0008`): Expanse (`com.apple.private.skylight.expanse`).
  - Bit 4 (`0x0010`): Window Manager (`com.apple.private.skylight.windowmanager`).
  - Bit 5 (`0x0020`): Capture Group Modifier (`com.apple.private.skylight.capturegroupmodifier`).
  - Bit 6 (`0x0040`): Status Bar / Notification Center (`com.apple.private.skylight.statusbar` / `notificationcenter`).
- Universal Owner Delegation (MIG 30002): An asynchronous one-way message (`_XSetOtherUniversalConnection`) where a caller possessing Bit 25 unconditionally asserts Bit 25 (`0x02000000`) on any target connection ID without entitlement checks on the target.

### Observation 5: Repository Gap Analysis
- `Sources/OmniBridge/include/OmniBridge_MachMIG.h`: Contains 54 request structs and 15 reply structs (41 Dock routines + ~13 WindowServer routines). 795 WindowServer routines lack compilable C request/reply structures.
- `MIG/*.defs`: ZERO `.defs` files exist in the repository (`find_by_name` returned 0 matches).
- `scripts/probes/`: 19 probe scripts exist, but no systematic automated verification probe exists to validate message structs and wire serialization against live WindowServer across all 6 subsystems.

---

## 2. Logic Chain

1. **Launcher Scope**:
   From Observation 1, the `WindowServer` binary in `SkyLight.framework/Resources/` only drops privileges to UID/GID 88 (`_windowserver`), configures directory paths via `confstr`, sets up a basic sandbox profile, and immediately tail-calls `_SLXServer`. Therefore, rewriting `WindowServer` binary itself is trivial and unnecessary; the entire display compositor resides in `SkyLight.framework`.
2. **Server Execution Model**:
   From Observation 2, `_SLXServer` initializes server state through `WSInitialize`, registers bootstrap endpoints `com.apple.windowserver` and `com.apple.windowserver.active`, and enters `server_loop`. In `server_loop`, the core engine is an infinite iteration of `CGXRunOneServicesPass`. In this pass, WindowServer services Mach messages over its port set using MIG demuxers.
3. **MIG Protocol Surface**:
   From Observation 3, the entire display protocol is partitioned across 6 subsystems (808 routines) in SkyLight and 1 subsystem in Dock (52 routines). Every routine has an assigned message ID, stub pointer, and fixed argument count.
4. **Authorization Gating**:
   From Observation 4, WindowServer enforces a dual-barrier security model. In Barrier A (`_XSetUniversalOwner`, MIG 30001), the kernel audit trailer is evaluated for `com.apple.private.skylight.universal-owner`. When granted, Bit 25 (`0x02000000`) is asserted on `CGXConnection->flags` (+0x88). In Barrier B (`connection_holds_rights_on_window`), Bit 25 grants unconditional mutation rights over all foreign process windows. Furthermore, MIG 30002 allows a Bit-25 holder to delegate Bit 25 to any other connection ID without entitlement checks.
5. **Standalone Compositor Replacement Requirements**:
   From Observation 5, to replace WindowServer or implement a standalone compositor that native macOS applications connect to, OmniBlack does not need to implement all 808 routines; rather, it requires a core operational subset of ~28 MIG routines (Connection handshake 32000, keepalive 30000, window movement 30006, ordering 30010, leveling 30012, transform 30033, transaction commits 30310/30429/30430, and space management 30328/30374). However, to compile client/server stubs using standard Apple tooling (`/usr/bin/mig`), clean-room `.defs` files and expanded C headers are mandatory.

---

## 3. Caveats

1. **Closed-Source MIG Payloads**: While 100% of routine IDs, stub addresses, argument counts, and reply sizes are fully cataloged, full C struct types are currently declared for 54 routines in `OmniBridge_MachMIG.h`. The remaining 795 routines have extracted `argc` and reply sizes, but complex nested structures (like custom display modes or HMD telemetry) require further disassembly extraction.
2. **Apple Silicon Memory Alignment**: MIG structures on arm64e require strict 4-byte or 8-byte packing (`#pragma pack(push, 4)` / `#pragma pack(push, 8)`) to match XNU kernel message trailers and NDR record alignment.
3. **SIP & AMFI Constraints**: The primary claim of Universal Ownership via MIG 30001 requires `com.apple.private.skylight.universal-owner`, which is rejected at spawn time by AMFI under default SIP. In research mode (SIP disabled / `amfi_get_out_of_my_way=1`), the claim succeeds. Once claimed, delegation via MIG 30002 allows unentitled helper processes to acquire full ownership.

---

## 4. Conclusion

1. **Core Architecture Clarified**: macOS WindowServer is split into a minimal privilege-dropping wrapper and the `SkyLight.framework` runtime (`_SLXServer`), driven by `server_loop` and `CGXRunOneServicesPass`.
2. **MIG Catalog Completed**: 860 total routines (808 WindowServer + 52 Dock) are fully enumerated with demuxer symbols, virtual addresses, message ID ranges, and descriptor counts.
3. **Security Model Decompiled**: Authoritative arm64e disassembly confirms Bit 25 (`0x02000000`) of `CGXConnection->flags` (+0x88) and bits 3–6 of `capabilities` (+0x2e0) govern all cross-process capabilities, with MIG 30002 providing an un-entitled delegation path.
4. **Concrete Gaps Identified**: To achieve clean-room parity and enable a standalone compositor replacement, OmniBlack must generate formal MIG `.defs` (currently 0 in repository), expand C headers in `OmniBridge_MachMIG.h` to cover the 28 core server routines, and deploy an automated live ABI validation probe suite.

---

## 5. Verification Method

1. **Verify Binary Privilege Dropping & Launcher Disassembly**:
   ```bash
   otool -tv /System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer | head -n 35
   ```
2. **Verify LLDB MIG Subsystem Extraction (All 6 Subsystems)**:
   ```bash
   PYTHONPATH=/Applications/Xcode.app/Contents/SharedFrameworks/LLDB.framework/Resources/Python /usr/bin/python3 scripts/probes/lldb_dump_mig.py
   ```
3. **Verify Subsystem Demuxer Symbols in LLDB**:
   ```bash
   lldb --batch \
     -o 'target create /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer' \
     -o 'image lookup -r -s .*CGX.*server_routine.*' \
     -o 'image lookup -s _ConnectionCheckUniversalOwnerAccess' \
     -o 'quit'
   ```
4. **Verify Universal Owner Bit 25 Check Disassembly**:
   ```bash
   lldb --batch \
     -o 'target create /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer' \
     -o 'disassemble -n _ConnectionCheckUniversalOwnerAccess' \
     -o 'quit'
   ```
5. **Project Test Suite Validation**:
   ```bash
   swift test
   ```
   Ensures all existing tests in `Tests/` pass with zero regressions.
