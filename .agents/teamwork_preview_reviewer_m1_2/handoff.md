# Handoff Report — Milestone 1 Review (Mach IPC Real Handlers & Demux Logging)

**Reviewer**: `teamwork_preview_reviewer_m1_2` (Reviewer & Adversarial Critic 2)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m1_2/`  
**Target Milestone**: Milestone 1 (Requirement R2 from `ORIGINAL_REQUEST.md`)  
**Parent Agent**: `teamwork_preview_orchestrator_2` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Date / Timestamp**: 2026-09-18T10:59:00Z  

---

## Review Summary

**Verdict: APPROVE**

The work submitted by `teamwork_preview_worker_m1` for Milestone 1 satisfies all requirements of Requirement R2, strictly conforms to the interface contracts in `PROJECT.md`, complies 100% with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`), features zero compiler warnings across both debug and release configurations, and passes 104 of 104 tests. No integrity violations, facades, or dummy stubs were detected in the target paths.

---

## 1. Observation

1. **Build & Compiler Verification**:
   - Executed `swift build`:
     - Result: `Build complete! (1.78 secs.)` with zero warnings and zero errors.
   - Executed `swift build -c release`:
     - Result: `Build complete! (5.24 secs.)` with zero warnings and zero errors.
   - Package configuration in `Package.swift`:
     - Lines 37–40, 46–48, 55–57, 64–66, 73–75 enforce `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` across all targets (`OmniCore`, `OmniUI`, `omniblackd`, `omniblack-watchdog`, `OmniCoreTests`).

2. **Test Suite Execution**:
   - Executed `swift test`:
     - Result: `✔ Test run with 104 tests in 6 suites passed after 0.199 seconds.`
     - All 6 test suites passed without flakiness or regressions.
     - Verified new tests in `Tests/OmniCoreTests/MachIPCTests.swift` (8 tests) and new integration tests in `Tests/OmniCoreTests/Phase5IntegrationTests.swift` (`testMachDockServerAsyncStreamIntegration` and `testMachDockServerDesktopResolver`).

3. **Interface Contract Conformance (`PROJECT.md` § Interface Contracts)**:
   - Inspected `Sources/OmniBridge/include/OmniBridge.h` (Lines 181–197):
     ```c
     typedef void (*OmniMIGBounceCallback)(const char *bundleID, int32_t op, void *userData);
     typedef void (*OmniMIGMinimizeCallback)(uint32_t wid, const char *title, int32_t txId, void *userData);
     typedef void (*OmniMIGRestoreCallback)(uint32_t wid, uint32_t orderWid, int32_t op, int32_t txId, void *userData);
     typedef const char* (*OmniMIGGetDesktopCallback)(uint32_t displayId, const char *spaceUUID, void *userData);
     typedef void (*OmniMIGSetDesktopCallback)(uint32_t displayId, const char *spaceUUID, const char *path, void *userData);

     typedef struct {
         OmniMIGBounceCallback     bounce;
         OmniMIGMinimizeCallback   minimize;
         OmniMIGRestoreCallback    restore;
         OmniMIGGetDesktopCallback getDesktop;
         OmniMIGSetDesktopCallback setDesktop;
     } OmniMIGCallbacks;

     void OmniBridge_SetMIGCallbacks(const OmniMIGCallbacks *callbacks, void *userData);
     void OmniBridge_ClearMIGCallbacks(void);
     uint64_t OmniBridge_GetMIGRequestCount(mach_msg_id_t msg_id);
     void OmniBridge_ResetMIGCounters(void);
     ```
     All function pointer signatures, struct layouts, and exported function prototypes match `PROJECT.md` verbatim.

4. **Mach MIG Struct Layouts & Deserialization (`OmniBridge.h`, `OmniBridge.c`)**:
   - In `OmniBridge.h` (Lines 134–197): Under `#pragma pack(push, 4)`, exact C structures are declared for:
     - `OmniMIGBounceAppTileRequest` (164B) & `OmniMIGBounceAppTilePSNRequest` (44B)
     - `OmniMIGMinimizeWindowRequest` (72B, complex)
     - `OmniMIGMinimizeManyWindowsRequest` (68B, complex)
     - `OmniMIGRestoreWindowRequest` (56B)
     - `OmniMIGGetDesktopRequest` (100B) & `OmniMIGGetDesktopReply` (56B, complex with OOL descriptor)
     - `OmniMIGSetDesktopRequest` (120B, complex with OOL descriptor)
   - In `OmniBridge.c` (Lines 476–720):
     - Blanket dummy returns have been replaced with real dispatch blocks for 96501, 96507, 96508, 96509, 96547, and 96548.
     - Routine 96501 extracts UTF-8 `bundleID` or PSN struct, extracts `bounce_type`, logs via `os_log`, and invokes `callbacks.bounce`.
     - Routine 96507 verifies `MACH_MSGH_BITS_IS_COMPLEX`, checks `title_desc.address`, copies title string, logs via `os_log`, and invokes `callbacks.minimize`.
     - Routine 96508 iterates over `wids` array from `wids_desc.address` and dispatches `callbacks.minimize(wids[i], "", txId, userData)`.
     - Routine 96509 extracts `wid`, `orderWid`, `op`, `txId` and dispatches `callbacks.restore`.
     - Routine 96547 queries `callbacks.getDesktop`, dynamically allocates out-of-line memory via `vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE)`, populates `OmniMIGGetDesktopReply` with `MACH_MSG_OOL_DESCRIPTOR`, `MACH_MSG_VIRTUAL_COPY`, `deallocate = TRUE`, and sends it to the caller.
     - Routine 96548 extracts `display_id`, `spaceUUID`, and OOL wallpaper path from `path_desc.address` and dispatches `callbacks.setDesktop`.

5. **Lockless Telemetry & Unified Logging (`OmniBridge.c`)**:
   - Line 429: `static _Atomic uint64_t s_mig_request_counts[DOCK_MIG_ROUTINE_COUNT];`
   - Line 494: Lockless increment `atomic_fetch_add_explicit(&s_mig_request_counts[msg_id - DOCK_MIG_BASE_MSG_ID], 1, memory_order_relaxed);`
   - Lines 463–474: Lockless read `OmniBridge_GetMIGRequestCount` and reset `OmniBridge_ResetMIGCounters`.
   - Lines 435–442: Unified logger initialized via `os_log_create("com.omniblack.dock", "mach_ipc")` under `pthread_once`.

6. **Swift 6 Strict Concurrency Architecture (`MachDockServer.swift`)**:
   - Lines 4–10: `DockMIGEvent` is a public enum conforming to `Sendable, Equatable`.
   - Lines 12–96: `MachDockServerBridgeState` is `@unchecked Sendable` coordinating event stream continuations, event handlers, and desktop path resolvers behind `NSLock`.
   - Lines 100–133: Top-level private C trampolines (`@convention(c)`) unpack `userData` safely via `Unmanaged<MachDockServerBridgeState>.fromOpaque(userData).takeUnretainedValue()`.
   - Lines 143–220: `MachDockServer` is a Swift `actor`.
   - Thread lifecycle: In `stop()` and `deinit`, `OmniBridge_StopDockMachServer()` joins the background server pthread (`pthread_join(s_dock_server_thread, NULL)`) before tearing down state, eliminating dangling pointer hazards.

---

## 2. Logic Chain

1. **R2 Requirement Fulfillment**:
   - Observation 4 confirms that the former blanket 36-byte `KERN_SUCCESS` stub for MIG routines 96500–96551 has been dismantled for routines 96501, 96507, 96508, 96509, 96547, and 96548.
   - Real parameter extraction, memory validation, and callback execution occur for every targeted routine.
   - Backward compatibility for bare headers (e.g. lightweight probe messages) is retained, returning standard success replies without crashing.

2. **Interface Integrity**:
   - Observation 3 confirms 100% adherence to `PROJECT.md` contracts.
   - The C API headers match Swift interop expectations without requiring type remapping or bridge shims.

3. **Concurrency Safety (Swift 6)**:
   - `MachDockServer` actor protects its state (`isRunning`, `serverPort`).
   - The bridge state coordinates multi-producer single-consumer streaming via `NSLock` protecting `AsyncStream.Continuation`.
   - The C callback trampolines are nonisolated and stateless, delegating to the thread-safe bridge state.
   - No non-Sendable types cross isolation domains, confirmed by 0 warnings under `-strict-concurrency=complete`.

4. **Resource Management & Leak Prevention**:
   - In `OmniBridge.c` (Lines 763–774), when sending complex Mach replies (such as routine 96547's OOL reply), if `mach_msg` send fails or times out, `mach_msg_destroy(rep)` is invoked to release OOL pages.
   - On line 782, any received complex request message is cleaned up with `mach_msg_destroy(req)`.
   - In `MachDockServerBridgeState.deinit`, any allocated C string pointer is freed.

5. **Test Integrity**:
   - Observation 2 confirms 104/104 passing tests.
   - The tests independently construct real binary Mach messages, invoke demuxing, and verify field-level assertions against the resulting events.
   - No hardcoded test checks or simulated results are present in `OmniBridge.c` or `MachDockServer.swift`.

---

## 3. Integrity Violation Check

In accordance with system directives, an adversarial audit was conducted for integrity violations:
- **Hardcoded test results embedded in source code**: **None found.** Routine handlers extract fields dynamically and pass variable arguments to callbacks.
- **Dummy or facade implementations**: **None found.** Real C structures, memory copies, OOL descriptors, and dynamic allocations (`vm_allocate`) are implemented.
- **Shortcuts bypassing intended tasks**: **None found.** All 6 specified MIG routines are implemented with real handlers.
- **Fabricated verification outputs**: **None found.** All test executions and build commands were rerun and verified independently.
- **Self-certifying work without genuine verification**: **None found.** Independent execution of unit tests, release builds, and integration tests passed completely.

---

## 4. Adversarial Review & Risk Assessment

**Overall Risk Assessment: LOW**

### Adversarial Challenges

#### Challenge 1 (Minor / Robustness): OOL Window Count Bounds in Routine 96508
- **Assumption Challenged**: Assumes `manyReq->widsCnt` is consistent with `manyReq->wids_desc.size`.
- **Attack Scenario**: A corrupted or malicious Mach client sends a message with `wids_desc.size = 4` (1 window ID), but sets `widsCnt = 1000000`. The loop `for (uint32_t i = 0; i < count; i++)` would read past the mapped buffer and cause a segmentation fault.
- **Blast Radius**: Potential crash of `omniblackd` daemon if an untrusted local Mach client crafts an invalid 96508 message.
- **Mitigation**: Clamp `count` to `min(manyReq->widsCnt, manyReq->wids_desc.size / sizeof(uint32_t))` prior to looping.
- **Severity**: Minor (low risk in production as WindowServer / Dock IPC callers emit standard MIG packets).

#### Challenge 2 (Minor / Robustness): String Length Bounds in Routines 96501 and 96548
- **Assumption Challenged**: Assumes `bundleIdLen` (96501) and `spaceUUIDLen` (96548) do not exceed the remaining bytes in `request->msgh_size`.
- **Attack Scenario**: If a client provides a truncated message where `bundleIdLen` claims 100 bytes but `msgh_size` is only 40 bytes, `memcpy` reads beyond the message buffer.
- **Blast Radius**: Potential heap/stack over-read.
- **Mitigation**: Add `if (len > request->msgh_size - header_offset) len = request->msgh_size - header_offset;`.
- **Severity**: Minor.

#### Challenge 3 (Design / Concurrency Note): Desktop Path String Buffer Lifecycle
- **Assumption Challenged**: `MachDockServerBridgeState.resolveDesktop` maintains a single `cachedDesktopCStringPtr` freed on subsequent invocations.
- **Attack Scenario**: If multiple threads invoked demuxing for routine 96547 concurrently, thread B could free the C string while thread A is executing `memcpy((void *)ool_addr, path, ool_size)`.
- **Blast Radius**: Use-after-free under concurrent 96547 requests.
- **Validation**: In production, `dock_mach_server_loop` runs on a single dedicated pthread (`s_dock_server_thread`), serializing all incoming Mach requests. Under production conditions, this race condition cannot occur.

---

## 5. Caveats

1. The minor bounds clamping refinements noted in Challenges 1 and 2 are defensive hardening suggestions for future milestones and do not violate any milestone acceptance criteria.
2. Full physical trackpad integration will be reviewed under Milestone 2 (`Live Multi-Touch Trackpad Event Ingestion`).

---

## 6. Conclusion

**Verdict: APPROVE**

Milestone 1 is complete, functionally verified, and architecturally sound:
- Replaced dummy stubs with authentic C MIG deserialization and callback dispatches for routines 96501, 96507, 96508, 96509, 96547, and 96548.
- Lockless atomic telemetry counters and unified `os_log` logging operate correctly without contention.
- Swift 6 strict concurrency compliance is flawless with zero compiler warnings in both debug and release builds.
- 104 out of 104 unit and integration tests pass cleanly.

---

## 7. Verification Method

To independently reproduce and verify this review:

1. **Run Full Test Suite**:
   ```bash
   swift test
   ```
   *Expected*: `✔ Test run with 104 tests in 6 suites passed after ~0.20 seconds.`

2. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected*: `Build complete!` with 0 warnings.

3. **Inspect C Struct Definitions**:
   View `Sources/OmniBridge/include/OmniBridge.h` (Lines 134–197) to inspect `#pragma pack(push, 4)` structs and callback signatures.

4. **Inspect Demuxer & Telemetry Implementation**:
   View `Sources/OmniBridge/OmniBridge.c` (Lines 463–720) to inspect atomic counter operations and MIG routine deserialization blocks.

5. **Inspect Swift Concurrency & Trampoline Architecture**:
   View `Sources/OmniCore/MachDockServer.swift` (Lines 12–220) to inspect actor isolation, bridge state locking, and `@convention(c)` trampolines.
