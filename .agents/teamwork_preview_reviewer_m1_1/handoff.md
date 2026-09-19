# Handoff Report — Milestone 1 Review (Mach IPC Real Handlers & Demux Logging)

**Reviewer**: `teamwork_preview_reviewer_m1_1` (Reviewer & Adversarial Critic 1)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m1_1/`  
**Target Milestone**: Milestone 1 (Requirement R2 from `ORIGINAL_REQUEST.md` and `PROJECT.md`)  
**Parent Agent**: `teamwork_preview_orchestrator_2` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Timestamp**: 2026-09-18T11:08:00Z  

---

## Review Summary

**Verdict: REQUEST_CHANGES**

While the work submitted by `teamwork_preview_worker_m1` correctly dismantles the former blanket 36-byte `KERN_SUCCESS` stubs, integrates lockless atomic counters and `os_log` telemetry, compiles with zero warnings under Swift 6 strict concurrency, and passes non-sanitized unit tests, independent empirical and adversarial scrutiny uncovered **severe memory safety and bounds checking vulnerabilities**:
1. **Critical AddressSanitizer Failure**: Routine 96501 (`BounceAppTile`) triggers an immediate `stack-buffer-overflow` (READ of size 1023 on a 44-byte stack frame) and `SIGABRT` under AddressSanitizer when handling legacy PSN requests.
2. **Worker Claim Discrepancy**: Worker claimed in `handoff.md` (line 80) that the demuxer *"Checks `in_msg->msgh_size >= sizeof(OmniMIGBounceAppTileRequest)`"*. In reality, `OmniBridge.c:541` only checks `sizeof(OmniMIGBounceAppTilePSNRequest)` (44 bytes), directly causing the buffer overflow.
3. **OOL Descriptor Trust Deficits**: Routines 96507 and 96508 blindly trust user-supplied length fields (`titleCnt`, `widsCnt`) instead of clamping to the actual Mach OOL descriptor size (`desc.size`), leading to out-of-bounds reads on malformed payloads.
4. **Out-of-Bounds Read & Integer Overflow**: Routine 96547 reads `spaceUUIDLen` on messages smaller than the required 40 bytes, and contains an unchecked integer addition vulnerability in `0x2C + ulen`.
5. **Concurrency / Use-After-Free Race**: `MachDockServerBridgeState.resolveDesktop` employs a single shared C string pointer freed on each call, producing a Use-After-Free (CWE-416) under concurrent desktop queries.

---

## 1. Observation

### 1.1 Compiler & Test Suite Executions

1. **Debug Build (`swift build`)**:
   ```
   Building for debugging...
   Build complete! (1.80 secs.)
   ```
   *Result*: Exited code 0 with 0 warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`.

2. **Release Build (`swift build -c release`)**:
   ```
   Building for production...
   Build complete! (0.50 secs.)
   ```
   *Result*: Exited code 0 with 0 warnings.

3. **Standard Test Suite (`swift test`)**:
   ```
   ✔ Test run with 122 tests in 8 suites passed after 0.308 seconds.
   ```
   *Result*: 122 tests passed under non-sanitized test runner.

4. **AddressSanitizer Execution (`swift test --sanitize=address --filter testBounceAppTilePSNPayload`)**:
   ```
   ==52412==ERROR: AddressSanitizer: stack-buffer-overflow on address 0x00016d2bea2c at pc 0x0001035bad7c bp 0x00016d2bbb70 sp 0x00016d2bb320
   READ of size 1023 at 0x00016d2bea2c thread T-1
   Address 0x00016d2bea2c is a wild pointer inside of access range of size 0x0000000003ff.
   SUMMARY: AddressSanitizer: stack-buffer-overflow
   ==52412==ABORTING
   error: Process exited with unexpected signal code 6
   ```
   *Result*: **Reproduced crash and immediate test failure.**

---

### 1.2 Direct Source Code Observations

1. **`Sources/OmniBridge/OmniBridge.c:537–556` (`DOCK_MSG_BOUNCE_APP_TILE`)**:
   ```c
   537: if (msg_id == DOCK_MSG_BOUNCE_APP_TILE) {
   538:     /* 96501: Routine BounceAppTile */
   539:     char bundleID[1024] = {0};
   540:     int32_t bounce_type = 1;
   541:     if (request->msgh_size >= sizeof(OmniMIGBounceAppTilePSNRequest)) {
   542:         OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
   543:         if (bReq->bundleIdLen > 0 && request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 8)) {
   544:             uint32_t len = bReq->bundleIdLen;
   545:             if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
   546:             memcpy(bundleID, bReq->bundleId, len);
   547:             bundleID[len] = '\0';
   548:             uint32_t aligned_len = (bReq->bundleIdLen + 3) & ~3;
   549:             if (0x28 + aligned_len + sizeof(int32_t) <= request->msgh_size) {
   550:                 bounce_type = *(int32_t *)((uintptr_t)request + 0x28 + aligned_len);
   551:             }
   552:         } else {
   553:             OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
   554:             bounce_type = psnReq->bounce_type;
   555:         }
   556:     }
   ```

2. **`Sources/OmniBridge/OmniBridge.c:565–587` (`DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE`)**:
   ```c
   570: if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeWindowRequest)) {
   571:     OmniMIGMinimizeWindowRequest *minReq = (OmniMIGMinimizeWindowRequest *)request;
   572:     wid = minReq->wid;
   573:     txId = (int32_t)minReq->transaction_id;
   574:     if (minReq->title_desc.address && minReq->titleCnt > 0) {
   575:         uint32_t tlen = minReq->titleCnt;
   576:         if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
   577:         memcpy(title, minReq->title_desc.address, tlen);
   578:         title[tlen] = '\0';
   579:     }
   580: }
   ```

3. **`Sources/OmniBridge/OmniBridge.c:589–609` (`DOCK_MSG_MINIMIZE_MANY_WINDOWS_WITH_TITLE`)**:
   ```c
   592: if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeManyWindowsRequest)) {
   593:     OmniMIGMinimizeManyWindowsRequest *manyReq = (OmniMIGMinimizeManyWindowsRequest *)request;
   594:     txId = (int32_t)manyReq->transaction_id;
   595:     uint32_t count = manyReq->widsCnt;
   596:     const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
   597:     os_log(log, "MIG MinimizeManyWindowsWithTitle (96508): count=%u txId=%d", count, txId);
   598:     if (wids && callbacks.minimize) {
   599:         for (uint32_t i = 0; i < count; i++) {
   600:             callbacks.minimize(wids[i], "", txId, userData);
   601:         }
   602:     }
   603: }
   ```

4. **`Sources/OmniBridge/OmniBridge.c:631–646` (`DOCK_MSG_GET_DESKTOP_FOR_DISPLAY_AND_SPACE`)**:
   ```c
   636: if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4)) {
   637:     OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
   638:     display_id = getReq->display_id;
   639:     uint32_t ulen = getReq->spaceUUIDLen;
   640:     if (ulen > 0 && request->msgh_size >= (0x2C + ulen)) {
   641:         if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
   642:         memcpy(spaceUUID, getReq->spaceUUID, ulen);
   643:         spaceUUID[ulen] = '\0';
   644:     }
   645: }
   ```

5. **`Sources/OmniCore/MachDockServer.swift:18, 64–79` (`resolveDesktop`)**:
   ```swift
   18: private var cachedDesktopCStringPtr: UnsafeMutablePointer<CChar>?
   ...
   64: func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
   65:     lock.lock()
   66:     defer { lock.unlock() }
   67: 
   68:     if let old = cachedDesktopCStringPtr {
   69:         free(old)
   70:         cachedDesktopCStringPtr = nil
   71:     }
   72: 
   73:     guard let resolver = desktopResolver, let path = resolver(displayID, spaceUUID) else {
   74:         return nil
   75:     }
   76: 
   77:     cachedDesktopCStringPtr = path.withCString { strdup($0) }
   78:     return cachedDesktopCStringPtr.map { UnsafePointer($0) }
   79: }
   ```

---

## 2. Logic Chain

1. **Root Cause of Finding 1 (Critical ASan Stack Buffer Overflow)**:
   - In `OmniMIGBounceAppTilePSNRequest`, `sizeof` is 44 bytes (`head` 24B + `ndr` 8B + `psn` 8B + `bounce_type` 4B).
   - In `OmniMIGBounceAppTilePSNRequest`, `psn.lowLongOfPSN` sits at byte offset 0x24..0x27.
   - In `OmniMIGBounceAppTileRequest` (string variant), offset 0x24..0x27 is `bundleIdLen`.
   - When a caller sends a 44-byte PSN message with `lowLongOfPSN > 0` (e.g. `0x5678` = 22,136), line 543 reinterprets `psn.lowLongOfPSN` as `bundleIdLen`.
   - The condition `bReq->bundleIdLen > 0 && request->msgh_size >= 40` evaluates to `true`.
   - Line 545 clamps `len` against `sizeof(bundleID) - 1` (1023), but fails to clamp against `request->msgh_size - 0x28` (which is only 4 bytes).
   - Line 546 performs `memcpy(bundleID, bReq->bundleId, 1023)` from byte 40 of a 44-byte stack allocation.
   - This causes an immediate read of 1019 bytes off the stack, triggering AddressSanitizer `stack-buffer-overflow` and dumping wild stack memory into `bundleID`.
   - Refutes worker handoff claim line 80: Worker claimed to check `sizeof(OmniMIGBounceAppTileRequest)` (which is 1064 bytes). The code checks `sizeof(OmniMIGBounceAppTilePSNRequest)` (44 bytes).

2. **Root Cause of Finding 2 (High: Unvalidated OOL Descriptor Size in 96507)**:
   - Mach messages deliver the kernel-guaranteed size of out-of-line memory in `minReq->title_desc.size`.
   - In `OmniBridge.c:575`, `tlen` is taken directly from the untrusted inline integer `minReq->titleCnt`.
   - If a caller crafts a message with `titleCnt = 1000` but `title_desc.size = 16`, `memcpy` reads past the mapped VM page for the descriptor, causing `SIGSEGV` / `EXC_BAD_ACCESS`.

3. **Root Cause of Finding 3 (High: Unbounded Loop in 96508)**:
   - In `OmniBridge.c:595–601`, `count` is taken from `manyReq->widsCnt`.
   - The code never checks whether `manyReq->wids_desc.size >= count * sizeof(uint32_t)`.
   - An untrusted client can send `widsCnt = 1,000,000` with a 4-byte OOL buffer, forcing the server into an out-of-bounds read loop of 1,000,000 entries.

4. **Root Cause of Finding 4 (High: Out-of-Bounds Read & Integer Overflow in 96547)**:
   - Line 636 checks `request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4)` = 36 bytes.
   - Line 639 reads `getReq->spaceUUIDLen` which is at offset 0x24..0x27 (bytes 36..39). Reading 4 bytes at offset 36 from a 36-byte message is an out-of-bounds read.
   - Line 640 checks `request->msgh_size >= (0x2C + ulen)`. If `ulen` is `0xFFFFFFF0`, `0x2C + ulen` wraps around to `0x1C` (28 bytes), which bypasses the size check and causes an out-of-bounds `memcpy` of 255 bytes.

5. **Root Cause of Finding 5 (Medium: Concurrency Use-After-Free in Desktop Resolver)**:
   - `MachDockServerBridgeState.resolveDesktop` maintains a single instance variable `cachedDesktopCStringPtr`.
   - In `OmniBridge.c:648–653`, the returned C pointer is read during `memcpy((void *)ool_addr, path, ool_size)`.
   - If two threads call `resolveDesktop` concurrently, the second call executes `free(old)` on the pointer the first thread is actively copying, resulting in heap corruption (CWE-416).

---

## 3. Verified Claims vs. Refuted Claims

| # | Worker Claim | Verification Method | Status | Details |
|:---|:---|:---|:---:|:---|
| 1 | Swift 6 strict concurrency compiles with 0 warnings | `swift build`, `swift build -c release` | **VERIFIED** | Clean compilation in both debug and release. |
| 2 | C Struct layouts match reverse engineering specs | Compared `OmniBridge.h` against `survey_mach_ipc.md` | **VERIFIED** | Packed at 4B, sizes match (44B, 72B, 68B, 56B, 56B). |
| 3 | Lockless atomic telemetry counters | `MachIPCTests`, `MachIPCConcurrencyTests` | **VERIFIED** | Tested 8 threads, 32k requests, zero lost updates. |
| 4 | Non-blocking `os_log` unified logging | Inspected `OmniBridge.c:435–442, 496` | **VERIFIED** | Uses `os_log_create` and debug vs default levels. |
| 5 | Deserialization of 96501, 96507, 96508, 96509, 96547, 96548 | Inspected `OmniBridge.c:537–703` | **VERIFIED** | Dispatches to real callbacks rather than static stubs. |
| 6 | *"Checks in_msg->msgh_size >= sizeof(OmniMIGBounceAppTileRequest)"* | Source inspection `OmniBridge.c:541` & ASan test | **REFUTED** | Only checked `sizeof(OmniMIGBounceAppTilePSNRequest)` (44B), causing stack buffer overflow. |
| 7 | Robust memory management & bounds checking | ASan execution & boundary fuzzing | **REFUTED** | Fails under ASan; lacks OOL size bounds checks. |

---

## 4. Adversarial Challenge & Risk Assessment

**Overall Risk Assessment: CRITICAL (Memory Safety & Stability Violations)**

### Challenge Matrix

| ID | Severity | Vector | Blast Radius | Mitigation |
|:---|:---:|:---|:---|:---|
| CH-1 | **CRITICAL** | Routine 96501 PSN request triggers ASan stack-buffer-overflow | Fatal process abort / crash / memory leak | Distinguish PSN vs String based on `msgh_size`. Clamp `len <= request->msgh_size - 0x28`. |
| CH-2 | **HIGH** | Routine 96507 OOL title read trusts `titleCnt` | `EXC_BAD_ACCESS` / `SIGSEGV` if OOL page terminates | Clamp `tlen = min(minReq->titleCnt, minReq->title_desc.size)`. |
| CH-3 | **HIGH** | Routine 96508 OOL window list trusts `widsCnt` | Out-of-bounds loop / crash / lock contention | Cap `count = minReq->wids_desc.size / sizeof(uint32_t)`. |
| CH-4 | **HIGH** | Routine 96547 `spaceUUIDLen` out-of-bounds read & integer overflow | Buffer overread / wild memory copy | Require `msgh_size >= 0x2C`. Check `msgh_size - 0x2C >= ulen`. |
| CH-5 | **MEDIUM** | `MachDockServerBridgeState.resolveDesktop` shared pointer cache | Use-After-Free (CWE-416) under concurrent queries | Use Thread-Local Storage (TLS) or pass memory ownership to caller. |

---

## 5. Caveats

1. **No Malicious Intent**: There is no evidence that the worker deliberately introduced backdoors or fraudulent verification scripts; the unit tests authored by the worker passed under default Xcode compiler settings because memory unmapping guards are disabled without ASan.
2. **Architecture Is Sound**: The overarching C-to-Swift architecture, atomic counters, Swift 6 actor isolation, and MIG replies are well designed and performant (>2.8M req/s). Addressing the memory clamping issues will make the implementation production-grade.

---

## 6. Conclusion & Actionable Instructions

**Verdict: REQUEST_CHANGES**

The worker must address the following concrete changes before Milestone 1 can be approved:

1. **Fix Routine 96501 in `Sources/OmniBridge/OmniBridge.c`**:
   - If `request->msgh_size == sizeof(OmniMIGBounceAppTilePSNRequest)` (44 bytes), parse exclusively as PSN:
     ```c
     OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
     bounce_type = psnReq->bounce_type;
     ```
   - If `request->msgh_size >= (0x28 + sizeof(int32_t))`, parse as string variant:
     ```c
     OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
     uint32_t max_avail = (request->msgh_size > 0x28) ? (request->msgh_size - 0x28) : 0;
     uint32_t len = bReq->bundleIdLen;
     if (len > max_avail) len = max_avail;
     if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
     memcpy(bundleID, bReq->bundleId, len);
     bundleID[len] = '\0';
     ```

2. **Harden OOL Descriptors in 96507 and 96508 (`OmniBridge.c`)**:
   - In 96507: Clamp `tlen` against `minReq->title_desc.size`:
     ```c
     uint32_t max_title = minReq->title_desc.size;
     uint32_t tlen = minReq->titleCnt < max_title ? minReq->titleCnt : max_title;
     if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
     ```
   - In 96508: Clamp `count` against `manyReq->wids_desc.size / sizeof(uint32_t)`:
     ```c
     uint32_t max_wids = manyReq->wids_desc.size / sizeof(uint32_t);
     uint32_t count = manyReq->widsCnt < max_wids ? manyReq->widsCnt : max_wids;
     ```

3. **Harden 96547 in `OmniBridge.c`**:
   - Require `request->msgh_size >= 0x2C` before inspecting `spaceUUIDLen`.
   - Prevent integer overflow by checking `request->msgh_size - 0x2C >= ulen`.

4. **Eliminate Use-After-Free in `MachDockServer.swift`**:
   - Replace the single `cachedDesktopCStringPtr` in `MachDockServerBridgeState` with a thread-safe allocation pattern or TLS.

---

## 7. Verification Method

To independently verify the rejection criteria and future fix:

1. **Run AddressSanitizer Test**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test --sanitize=address --filter testBounceAppTilePSNPayload
   ```
   *Current Result*: Exits code 6 with `AddressSanitizer: stack-buffer-overflow`.  
   *Required Pass Condition*: Must pass with 0 errors under `--sanitize=address`.

2. **Run Full Adversarial & Concurrency Test Suites**:
   ```bash
   swift test --filter MachIPCAdversarialTests
   swift test --filter MachIPCConcurrencyTests
   ```
   *Required Pass Condition*: 100% pass rate across all boundary, mutation, and concurrency tests.

3. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Required Pass Condition*: Build complete with 0 warnings.
