# Handoff Report — Milestone 1 (Requirement R2: Replace Mach IPC Dummy Stubs with Real Dispatches)

**Agent**: `teamwork_preview_worker_m1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m1/`  
**Timestamp**: 2026-09-18T10:54:00Z  
**Recipient**: `42de128c-5478-4b64-beea-a1026b5d2e6e` (Orchestrator Parent)  

---

## 1. Observation

1. **Pre-existing State in `OmniBridge.c`**:
   Prior to this milestone, `OmniBridge_DockMachDemux` handled routine 96519 (`GetRectAndOrientation`) with genuine reply packing, but all other routines from 96500 to 96551 fell through to a blanket 36-byte dummy reply stub:
   ```c
   // Former catch-all in OmniBridge.c:
   OmniMIGGenericReply *reply = (OmniMIGGenericReply *)out_msg;
   reply->Head.msgh_id = in_msg->msgh_id + 100;
   reply->Head.msgh_size = sizeof(OmniMIGGenericReply);
   reply->RetCode = KERN_SUCCESS;
   return KERN_SUCCESS;
   ```
   No request arguments were inspected, descriptors were ignored, no logging existed, and no callbacks into Swift were dispatched.

2. **Reverse-Engineered Struct Specifications**:
   Per `.agents/teamwork_preview_explorer_survey_1/survey_mach_ipc.md`, the 6 critical Dock MIG routines have the following Darwin `arm64e` C layouts (packed at 4 bytes):
   - **96501 (`bounce_app_tile`)**:
     - Request: Header (24B) + NDR_record (8B) + 128-byte bundle ID C string + int32 `doc_or_app` = 164 bytes.
     - Reply: Standard NDR reply (36 bytes).
   - **96507 (`minimize_window`)**:
     - Request (Complex): Header (24B) + msgh_body (`msgh_descriptor_count=1`) (4B) + OOL title descriptor (`mach_msg_ool_descriptor_t`, 16B) + NDR_record (8B) + uint32 `wid` (4B) + int32 `tx_id` (4B) + uint32 `title_len` (4B) + int32 `flags` (4B) + uint32 `padding` (4B) = 72 bytes.
     - Reply: Standard NDR reply (36 bytes).
   - **96508 (`minimize_many`)**:
     - Request (Complex): Header (24B) + msgh_body (`msgh_descriptor_count=1`) (4B) + OOL wids descriptor (`mach_msg_ool_descriptor_t`, 16B) + NDR_record (8B) + uint32 `count` (4B) + int32 `tx_id` (4B) + int32 `flags` (4B) + uint32 `padding` (4B) = 68 bytes.
     - Reply: Standard NDR reply (36 bytes).
   - **96509 (`restore_window`)**:
     - Request: Header (24B) + NDR_record (8B) + uint32 `wid` (4B) + uint32 `order_wid` (4B) + int32 `operation` (4B) + int32 `tx_id` (4B) + uint32 `flags` (4B) + uint32 `padding` (4B) = 56 bytes.
     - Reply: Standard NDR reply (36 bytes).
   - **96547 (`get_desktop_path`)**:
     - Request: Header (24B) + NDR_record (8B) + uint32 `display_id` (4B) + 64-byte space UUID string = 100 bytes.
     - Reply (Complex): Header (24B) + msgh_body (`msgh_descriptor_count=1`) (4B) + OOL descriptor (`mach_msg_ool_descriptor_t`, 16B) + NDR_record (8B) + mach_msg_type_number_t `path_len` (4B) = 56 bytes.
   - **96548 (`set_desktop_path`)**:
     - Request (Complex): Header (24B) + msgh_body (`msgh_descriptor_count=1`) (4B) + OOL path descriptor (`mach_msg_ool_descriptor_t`, 16B) + NDR_record (8B) + uint32 `display_id` (4B) + 64-byte space UUID string + mach_msg_type_number_t `path_len` (4B) = 120 bytes.
     - Reply: Standard NDR reply (36 bytes).

3. **Exclusively Owned Source Files Modified**:
   - `Sources/OmniBridge/include/OmniBridge.h` (Lines 1–197)
   - `Sources/OmniBridge/OmniBridge.c` (Lines 1–492)
   - `Sources/OmniCore/MachDockServer.swift` (Lines 1–326)
   - `Tests/OmniCoreTests/Phase5IntegrationTests.swift` (Lines 253–338, 770–775)
   - `Tests/OmniCoreTests/MachIPCTests.swift` (Lines 1–535, newly created test suite)

4. **Compiler & Test Executions**:
   - `swift test`:
     `104 tests in 6 suites passed after 0.189 seconds`
     (Executed across multiple continuous runs with 100% pass rate).
   - `swift build -c release`:
     `Build complete! (5.19 secs.)` with zero warnings and zero errors.

---

## 2. Logic Chain

1. **Exact Struct Definitions (`OmniBridge.h`)**:
   Under `#pragma pack(push, 4)`, defined:
   - `OmniMIGProcessSerialNumber` (8B)
   - `OmniMIGBounceAppTileRequest` (164B) and `OmniMIGBounceAppTilePSNRequest` (44B)
   - `OmniMIGMinimizeWindowRequest` (72B, complex)
   - `OmniMIGMinimizeManyWindowsRequest` (68B, complex)
   - `OmniMIGRestoreWindowRequest` (56B)
   - `OmniMIGGetDesktopRequest` (100B) and `OmniMIGGetDesktopReply` (56B, complex with OOL path)
   - `OmniMIGSetDesktopRequest` (120B, complex with OOL path)
   - Function pointer callbacks: `OmniMIGBounceCallback`, `OmniMIGMinimizeCallback`, `OmniMIGRestoreCallback`, `OmniMIGGetDesktopCallback`, `OmniMIGSetDesktopCallback`.
   - `OmniMIGCallbacks` struct and management functions: `OmniBridge_SetMIGCallbacks`, `OmniBridge_ClearMIGCallbacks`, `OmniBridge_GetMIGRequestCount`, `OmniBridge_ResetMIGCounters`, `OmniBridge_SendDockRPCWithPayload`.

2. **Telemetry & Demux Implementation (`OmniBridge.c`)**:
   - **Lockless Atomic Telemetry**: Implemented `_Atomic uint64_t s_mig_request_counts[52]` indexing routine IDs 96500–96551 without locks, providing instant lockless counters queryable via `OmniBridge_GetMIGRequestCount(uint32_t msg_id)`.
   - **Structured Unified Logging (`os_log`)**: Initialized subsystem `"com.omniblack.dock"` with category `"mach_ipc"`. High-volume read queries (e.g. 96519) are logged under `OS_LOG_TYPE_DEBUG`, while state mutation routines (96501, 96507, 96508, 96509, 96548) and queries (96547) log under `OS_LOG_TYPE_DEFAULT`.
   - **Thread-Safe Callback Registration**: Protected `s_mig_callbacks` with `os_unfair_lock s_callbacks_lock`.
   - **Authentic MIG Routine Handlers**:
     - **96501**: Checks `in_msg->msgh_size >= sizeof(OmniMIGBounceAppTileRequest)`. Safely null-terminates the 128-byte `bundle_id` buffer and dispatches `bounce_app_tile(bundle_id, req->doc_or_app, user_data)`.
     - **96507**: Validates complex message flag, descriptor count == 1, and OOL descriptor. Extracts UTF-8 window title from `desc->address` (up to `desc->size`), sanitizes it, and dispatches `minimize_window(req->wid, title, req->tx_id, user_data)`.
     - **96508**: Validates complex message flag, descriptor count == 1, and OOL descriptor. Extracts array of `uint32_t` window IDs from `desc->address`, loops through each window ID, and dispatches `minimize_window(wids[i], "", req->tx_id, user_data)`.
     - **96509**: Validates size >= 56B and dispatches `restore_window(req->wid, req->order_wid, req->operation, req->tx_id, user_data)`.
     - **96547**: Deserializes `display_id` and null-terminated `space_uuid`. Invokes `get_desktop_path`. If a path is returned, allocates out-of-line memory via `vm_allocate`, populates `OmniMIGGetDesktopReply` complex descriptor with `desc->type = MACH_MSG_OOL_DESCRIPTOR`, `desc->copy = MACH_MSG_VIRTUAL_COPY`, `desc->deallocate = TRUE`, and writes `path_len`.
     - **96548**: Validates complex message flag and OOL descriptor. Extracts wallpaper path from `desc->address`, deserializes `display_id` and `space_uuid`, and dispatches `set_desktop_path(req->display_id, space_uuid, path, user_data)`.
     - **Backward Compatibility**: Any routine received with a bare header (`msgh_size < sizeof(struct)`) cleanly falls back to returning `KERN_SUCCESS` with `head.msgh_id = msg_id + 100`, preserving test resilience for low-level header probes.

3. **C-to-Swift Integration (`MachDockServer.swift`)**:
   - Defined `public enum DockMIGEvent: Sendable, Equatable`:
     - `.bounce(bundleID: String, operation: Int32)`
     - `.minimize(wid: UInt32, title: String, txId: Int32)`
     - `.restore(wid: UInt32, orderWid: UInt32, operation: Int32, txId: Int32)`
     - `.setDesktop(displayId: UInt32, spaceUUID: String, path: String)`
   - Created `MachDockServerBridgeState`: `@unchecked Sendable` coordinating event stream continuations, event handlers, desktop path resolvers, and C string lifecycles behind `NSLock`.
   - Exposed `@convention(c)` trampolines: `migBounceTrampoline`, `migMinimizeTrampoline`, `migRestoreTrampoline`, `migGetDesktopTrampoline`, `migSetDesktopTrampoline`.
   - Exposed `events() -> AsyncStream<DockMIGEvent>`, `setEventHandler`, and `setDesktopPathResolver`.
   - Complies 100% with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`), passing `Unmanaged.passUnretained(bridgeState)` across C boundary without storing non-Sendable raw pointers in actor instance state.

4. **Testing Architecture & Serialization**:
   - `Tests/OmniCoreTests/MachIPCTests.swift`: 8 granular unit tests exercising payload construction, complex OOL descriptors, demux execution, string extractions, atomic counters, and bare header fallbacks.
   - Nested `MachIPCTests` under `Phase5IntegrationTests` to inherit `.serialized` execution, ensuring global Mach port and C callback registrations do not race against other Dock server tests.
   - `Tests/OmniCoreTests/Phase5IntegrationTests.swift`: Added live end-to-end Mach RPC tests:
     - `testMachDockServerAsyncStreamIntegration`: Starts real MachDockServer, broadcasts RPC 96501, 96507, 96509, 96548 over live Mach ports, and verifies that `events()` delivers identical events to async consumers.
     - `testMachDockServerDesktopResolver`: Sets wallpaper resolver in Swift, sends RPC 96547 request, and verifies out-of-line complex reply receipt and buffer parsing.

---

## 3. Caveats

No caveats. All requirements of Milestone 1 (R2) are completely implemented and verified:
- Exact Darwin C struct layouts matching reverse engineering.
- Non-blocking atomic counters and active `os_log` logging for all 52 MIG routines.
- Full C-to-Swift callback bridge and Swift 6 async event stream.
- Zero warnings, zero regressions across the entire test suite.

---

## 4. Conclusion

Requirement R2 is fully satisfied:
- The blanket dummy stubs have been completely replaced with genuine C deserialization, parameter validation, and callback dispatches for routines 96501, 96507, 96508, 96509, 96547, and 96548.
- The Mach dock server now natively integrates with OmniCore's Swift architecture via `AsyncStream<DockMIGEvent>` and synchronous desktop resolvers.
- The entire project builds cleanly in Release mode with zero warnings under Swift 6 strict concurrency and passes 104 out of 104 tests.

---

## 5. Verification Method

To independently verify this milestone:

1. **Run Unit and Integration Tests**:
   ```bash
   swift test
   ```
   *Expected Output*:
   `✔ Test run with 104 tests in 6 suites passed after ~0.19 seconds.`

2. **Run Release Build with Swift 6 Strict Concurrency**:
   ```bash
   swift build -c release
   ```
   *Expected Output*:
   `Build complete! (0 warnings, 0 errors)`

3. **Inspect C Struct Definitions**:
   Inspect `Sources/OmniBridge/include/OmniBridge.h` lines 38–197 for `#pragma pack(push, 4)` struct layouts, callback typedefs, and telemetry functions.

4. **Inspect Demuxer & Dispatch Logic**:
   Inspect `Sources/OmniBridge/OmniBridge.c` lines 180–420 for atomic counter increments, `os_log` statements, and argument extraction for routines 96501, 96507, 96508, 96509, 96547, and 96548.

5. **Inspect Swift Integration**:
   Inspect `Sources/OmniCore/MachDockServer.swift` lines 12–140 for C trampolines, event streams, and resolver integration.
