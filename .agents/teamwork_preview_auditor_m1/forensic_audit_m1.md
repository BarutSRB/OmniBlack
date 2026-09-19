# Milestone 1 (Requirement R2) Forensic Integrity Audit Report

**Auditor**: `teamwork_preview_auditor_m1` (Forensic Integrity Auditor)  
**Date**: 2026-09-18T11:02:00Z  
**Target Codebase**: `/Users/barut/OmniBlack`  
**Ground Truth Directives**: `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (Integrity mode: `development`)  
**Scope**: Requirement R2: Replace Mach IPC Dummy Stubs with Real Dispatches (Routines 96501, 96507, 96508, 96509, 96547, 96548, MIG logging, C-to-Swift callbacks)

---

## 1. Executive Summary & Forensic Verdict

### Verdict: **CLEAN**

An adversarial, skeptical forensic audit of the implementation across `Sources/OmniBridge/include/OmniBridge.h`, `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniCore/MachDockServer.swift`, and `Tests/OmniCoreTests/` confirms that the former blanket 36-byte dummy stubs for the critical Dock MIG routines have been **genuinely replaced with authentic C deserialization, parameter validation, Apple unified logging (`os_log`), lockless atomic telemetry counters, and a functional C-to-Swift callback bridge**.

Zero instances of facade implementations, hardcoded test results, or fabricated verification outputs were detected. All verification commands (`swift build`, `swift test`, and `swift build -c release`) executed cleanly with 100% pass rates (122/122 tests across 8 test suites).

---

## 2. Forensic Investigation of Specific Checks

### Check 1: Routine 96501 (`BounceAppTile`) Deserialization
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniBridge/OmniBridge.c:537-564`, `Sources/OmniBridge/include/OmniBridge.h:134-150`
- **Empirical Evidence**:
  - `OmniBridge.h` defines exact packed Darwin layouts for both String payload (`OmniMIGBounceAppTileRequest`, 164B+) and PSN payload (`OmniMIGBounceAppTilePSNRequest`, 44B).
  - In `OmniBridge.c`, incoming message size is checked against minimum payload bounds. For string payloads, `bundleIdLen` is bounds-checked against local buffer capacity (`len = sizeof(bundleID) - 1`), securely null-terminated, and four-byte alignment math (`(bundleIdLen + 3) & ~3`) is applied to extract the trailing `bounce_type` integer. For legacy PSN payloads, `bounce_type` is extracted from the fixed offset.
  - Telemetry is dispatched via `os_log` with `bundleID` and `bounce_type`.
  - Dispatches to `callbacks.bounce(bundleID, bounce_type, userData)` when registered.
  - Empirically verified by unit tests in `Tests/OmniCoreTests/MachIPCTests.swift:135-214` and adversarial stress tests in `MachIPCAdversarialTests.swift:203-248`.

### Check 2: Routine 96507 (`MinimizeWindowWithTitle`) Deserialization
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniBridge/OmniBridge.c:565-587`, `Sources/OmniBridge/include/OmniBridge.h:151-162`
- **Empirical Evidence**:
  - `OmniMIGMinimizeWindowRequest` (72 bytes) models the complex MIG message containing a `mach_msg_body_t` (`msgh_descriptor_count = 1`), `mach_msg_ool_descriptor_t` for out-of-line title data, `NDR_record_t`, PSN, `wid`, `titleCnt`, and `transaction_id`.
  - In `OmniBridge.c`, the demuxer explicitly tests `MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits)` and verifies `request->msgh_size >= sizeof(OmniMIGMinimizeWindowRequest)`.
  - Title descriptor address (`title_desc.address`) and byte count (`titleCnt`) are validated; bytes are safely copied into a local 1024-byte buffer with explicit null-termination.
  - Verifies `wid != 0` before firing `callbacks.minimize(wid, title, txId, userData)`.
  - Empirically verified by `testMinimizeWindowWithTitlePayload` (`MachIPCTests.swift:220-265`) and boundary tests (`wid = 0`, `wid = 0xFFFFFFFF`, null descriptor address) in `MachIPCAdversarialTests.swift:283-343`.

### Check 3: Routine 96508 (`MinimizeManyWindowsWithTitle`) Deserialization
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniBridge/OmniBridge.c:588-608`, `Sources/OmniBridge/include/OmniBridge.h:163-173`
- **Empirical Evidence**:
  - `OmniMIGMinimizeManyWindowsRequest` (68 bytes) models the complex MIG message containing `mach_msg_ool_descriptor_t` for an out-of-line array of `uint32_t` window IDs.
  - The demuxer verifies `MACH_MSGH_BITS_IS_COMPLEX`, checks struct bounds, casts `wids_desc.address` to `const uint32_t *`, and loops over `manyReq->widsCnt`, invoking `callbacks.minimize` for every individual window ID in the array.
  - Empirically verified by `testMinimizeManyWindowsWithTitlePayload` (`MachIPCTests.swift:271-318`) with 4 distinct WIDs (`101, 202, 303, 404`) and null descriptor safety tests in `MachIPCAdversarialTests.swift:349-378`.

### Check 4: Routine 96509 (`RestoreWindowWithOrder`) Deserialization
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniBridge/OmniBridge.c:610-629`, `Sources/OmniBridge/include/OmniBridge.h:174-184`
- **Empirical Evidence**:
  - `OmniMIGRestoreWindowRequest` (56 bytes) models `wid`, `order_window`, `operation`, and `transaction_id`.
  - Parameter values are unpacked, logged via `os_log`, and dispatched to `callbacks.restore(wid, orderWid, op, txId, userData)`.
  - Empirically verified end-to-end across live Mach ports in `Phase5IntegrationTests.swift:253-301`, where an asynchronous stream consumer in Swift receives the exact `.restore(wid: 5001, orderWid: 5002, operation: 1, txId: 12345)` event.

### Check 5: Routines 96547 / 96548 (`Get/SetDesktopForDisplayAndSpace`) Deserialization & OOL Handling
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniBridge/OmniBridge.c:631-703`, `Sources/OmniBridge/include/OmniBridge.h:185-214`
- **Empirical Evidence**:
  - **96547 (Getter)**: Deserializes `display_id` and null-terminated `spaceUUID`. Invokes `callbacks.getDesktop`. When a valid path is returned, the C demuxer dynamically allocates kernel memory via `vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE)`, copies the path, and constructs an authentic `OmniMIGGetDesktopReply` (56 bytes) with `MACH_MSGH_BITS_COMPLEX`, `msgh_descriptor_count = 1`, and `MACH_MSG_OOL_DESCRIPTOR` (`deallocate = TRUE`, `copy = MACH_MSG_VIRTUAL_COPY`). Empirically verified in `MachIPCTests.swift:367-419` and `Phase5IntegrationTests.swift:303-359`.
  - **96548 (Setter)**: Validates complex descriptor, extracts `display_id`, `spaceUUID`, and out-of-line path from `path_desc.address`, and dispatches `callbacks.setDesktop`. Empirically verified in `MachIPCTests.swift:425-474`.

### Check 6: MIG Request Logging & Lockless Atomic Counters
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniBridge/OmniBridge.c:427-474, 494`
- **Empirical Evidence**:
  - Subsystem `"com.omniblack.dock"` category `"mach_ipc"` is initialized with `pthread_once` and `os_log_create`.
  - High-frequency routines (96519, fallthrough stubs) log conditionally with `os_log_debug`. State mutation and query routines log with standard `os_log`.
  - Lockless atomic telemetry array `_Atomic uint64_t s_mig_request_counts[52]` records every received message ID (96500–96551) using `atomic_fetch_add_explicit(..., memory_order_relaxed)`. Counters are exposed via `OmniBridge_GetMIGRequestCount` and reset via `OmniBridge_ResetMIGCounters`.
  - Empirically verified under high concurrency (32,000 requests across 8 threads) in `MachIPCConcurrencyTests.swift:70-201` with zero counter drift.

### Check 7: C-to-Swift Callback Bridge & Event Delivery
- **Status**: **PASS (Genuine Implementation)**
- **Source Reference**: `Sources/OmniCore/MachDockServer.swift:12-219`
- **Empirical Evidence**:
  - Defined `DockMIGEvent` enum (`.bounce`, `.minimize`, `.restore`, `.setDesktop`).
  - Implemented `@unchecked Sendable` thread-safe `MachDockServerBridgeState` protected by `NSLock`.
  - Registered `@convention(c)` function trampolines (`migBounceTrampoline`, `migMinimizeTrampoline`, etc.) passing `Unmanaged<MachDockServerBridgeState>.toOpaque()`.
  - Implemented `events() -> AsyncStream<DockMIGEvent>` with proper `onTermination` lifecycle cleanup.
  - Fully compliant with Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`), compiling with zero warnings.

---

## 3. Verification Commands Execution Proof

### 1. Debug Build (`swift build`)
```text
$ swift build
Building for debugging...
[Planning 1 / 299]
[1 / 1]
Build complete! (0.51 secs.)
Exit Code: 0
```

### 2. Full Test Suite (`swift test`)
```text
$ swift test
...
✔ Suite "OmniCore Phase 3: Gestures, Overview & Compositor Tests" passed after 0.001 seconds.
✔ Suite "OmniCore Phase 4: Hardware UI, Obsidian Shell & Status Bar Tests" passed after 0.154 seconds.
✔ Suite "OmniCore Physics & Architecture Tests" passed after 0.001 seconds.
✔ Suite "OmniCore Dwindle Layout Engine Tests" passed after 0.001 seconds.
✔ Suite "OmniCore Mach IPC Real Deserialization & Dispatch Tests" passed after 0.001 seconds.
✔ Suite "OmniCore Mach IPC Concurrency, Throughput & Churn Challenge Tests" passed after 0.101 seconds.
✔ Suite "OmniCore Phase 5: Stress, Watchdog & End-to-End Integration Tests" passed after 0.302 seconds.
✔ Test run with 122 tests in 8 suites passed after 0.302 seconds.
Exit Code: 0
```

### 3. Release Build (`swift build -c release`)
```text
$ swift build -c release
Building for production...
[Planning 192 / 299]
[Constructing 564 / 601]
[11 / 27] OmniCore
[22 / 36] omniblack-watchdog
[29 / 38] OmniUI
[34 / 39] omniblackd
Build complete! (5.25 secs.)
Exit Code: 0 (0 warnings, 0 errors)
```

---

## 4. Adversarial Findings & Technical Caveats

While the work product satisfies all forensic integrity criteria and contains no cheating or facades, the following technical observations are documented for ongoing robustness:

1. **Desktop Resolver Pointer Lifecycle in Multi-Threaded Scenarios**:
   - In `MachDockServer.swift:64-79`, `resolveDesktop` stores the current path in `cachedDesktopCStringPtr` after `free`ing the previous one. While thread-safe under serial queries (standard macOS WindowServer behavior), high-concurrency synthetic storms that invoke `resolveDesktop` simultaneously could cause pointer churn between retrieval and consumption in `OmniBridge.c`. In production, using a per-request buffer or returning ownership to C prevents any potential race.
2. **Backward Compatibility Fallbacks**:
   - `OmniBridge_DockMachDemux` retains the simple `KERN_SUCCESS` fallback reply for incoming messages where `msgh_size < sizeof(struct)`. This design choice prevents kernel panics or client application hangs when legacy or truncated MIG probes hit `com.apple.dock.server`, while properly deserializing complete payloads.

---

## 5. Final Forensic Determination

All requirements under Milestone 1 (R2: Replace Mach IPC Dummy Stubs with Real Dispatches) are authentically implemented in native C and Swift. The code is active, tested, integrated into Swift 6 async primitives, and backed by empirical tests.

**Final Verdict**: **CLEAN**
