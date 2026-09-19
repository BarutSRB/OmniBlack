# Handoff Report — AddressSanitizer & Integration Test Synthesis (Milestone 1 Round 2)

**Agent**: `teamwork_preview_explorer_m1_r2_3` (Explorer: Investigation & Synthesis)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_3/`  
**Parent Agent**: `teamwork_preview_orchestrator_2` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Target Milestone**: Milestone 1 Round 2 (M1_R2)  
**Date**: 2026-09-18  

---

## 1. Observation

### 1.1 Verbatim AddressSanitizer Failure
Executing `swift test --sanitize=address --filter testBounceAppTilePSNPayload` failed with signal code 6 (`SIGABRT`):
```text
=================================================================
==52513==ERROR: AddressSanitizer: stack-buffer-overflow on address 0x00016d486a2c at pc 0x0001030ded7c bp 0x00016d483b70 sp 0x00016d483320
READ of size 1023 at 0x00016d486a2c thread T-1
Address 0x00016d486a2c is a wild pointer inside of access range of size 0x0000000003ff.
SUMMARY: AddressSanitizer: stack-buffer-overflow
==52513==ABORTING
error: Process '.../OmniCoreTests' exited with unexpected signal code 6
```
Full suite execution via `swift test --sanitize=address` confirmed the exact point of crash:
```text
SUMMARY: AddressSanitizer: stack-buffer-overflow OmniBridge.c:546 in OmniBridge_DockMachDemux
#0 0x000105636d78 in __asan_memcpy+0x400 (libclang_rt.asan_osx_dynamic.dylib:arm64e+0x3ed78)
#1 0x00010d127eac in OmniBridge_DockMachDemux OmniBridge.c:546
#2 0x00010cf3453c in closure #1 in closure #1 in Phase5IntegrationTests.MachIPCTests.testBounceAppTilePSNPayload() MachIPCTests.swift:202
```

### 1.2 Direct Source Code Evidence

1. **Defect 1: Stack Buffer Overflow in Routine 96501** (`Sources/OmniBridge/OmniBridge.c:541–546`):
   ```c
   541: if (request->msgh_size >= sizeof(OmniMIGBounceAppTilePSNRequest)) {
   542:     OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
   543:     if (bReq->bundleIdLen > 0 && request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 8)) {
   544:         uint32_t len = bReq->bundleIdLen;
   545:         if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
   546:         memcpy(bundleID, bReq->bundleId, len);
   547:         bundleID[len] = '\0';
   ```
   In `OmniMIGBounceAppTilePSNRequest`, offset `0x24..0x27` is `psn.lowLongOfPSN` (44 bytes total struct size). When `lowLongOfPSN > 0`, it is treated as `bundleIdLen`, and `memcpy` reads up to 1023 bytes from byte 40 of a 44-byte stack allocation.

2. **Defect 2: Untrusted OOL Descriptors in Routines 96507 & 96508** (`Sources/OmniBridge/OmniBridge.c:574–578, 595–601`):
   ```c
   574: if (minReq->title_desc.address && minReq->titleCnt > 0) {
   575:     uint32_t tlen = minReq->titleCnt;
   576:     if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
   577:     memcpy(title, minReq->title_desc.address, tlen);
   578:     title[tlen] = '\0';
   579: }
   ...
   595: uint32_t count = manyReq->widsCnt;
   596: const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
   ...
   599: for (uint32_t i = 0; i < count; i++) {
   600:     callbacks.minimize(wids[i], "", txId, userData);
   601: }
   ```
   Neither `title_desc.size` nor `wids_desc.size` is checked. Untrusted `titleCnt` or `widsCnt` can force out-of-bounds reads past the mapped Mach OOL page.

3. **Defect 3: Out-of-Bounds Read & Integer Overflow in Routine 96547** (`Sources/OmniBridge/OmniBridge.c:636–644`):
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
   Line 636 tests `msgh_size >= 36`. `spaceUUIDLen` is at bytes 36..39. Line 640 checks `request->msgh_size >= (0x2C + ulen)`, which wraps around when `ulen = 0xFFFFFFF0`.

4. **Defect 4: CWE-416 Use-After-Free in Desktop Resolver** (`Sources/OmniCore/MachDockServer.swift:18, 64–79`):
   ```swift
   18: private var cachedDesktopCStringPtr: UnsafeMutablePointer<CChar>?
   ...
   64: func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
   65:     lock.lock()
   66:     defer { lock.unlock() }
   67:     if let old = cachedDesktopCStringPtr {
   68:         free(old)
   69:         cachedDesktopCStringPtr = nil
   70:     }
   71:     guard let resolver = desktopResolver, let path = resolver(displayID, spaceUUID) else {
   72:         return nil
   73:     }
   74:     cachedDesktopCStringPtr = path.withCString { strdup($0) }
   75:     return cachedDesktopCStringPtr.map { UnsafePointer($0) }
   76: }
   ```
   A single shared cached pointer causes concurrent callers to free pointers currently being read in C by `OmniBridge.c:653` (`memcpy((void *)ool_addr, path, ool_size)`), producing `SIGTRAP` and corrupted strings (`\C)|`).

---

## 2. Logic Chain

1. **Step 1 (Tracing Defect 1 to ASan Failure)**:
   - In `MachIPCTests.swift:191–207`, `testBounceAppTilePSNPayload` defines `req` as `OmniMIGBounceAppTilePSNRequest` with size 44.
   - It sets `req.psn = OmniMIGProcessSerialNumber(highLongOfPSN: 0x1234, lowLongOfPSN: 0x5678)`.
   - In `OmniBridge.c:541`, `request->msgh_size >= 44` is true.
   - At line 543, `bReq->bundleIdLen` is read from offset 0x24 (which is `lowLongOfPSN = 0x5678 = 22136`).
   - Line 545 clamps `len` against 1023 (`sizeof(bundleID) - 1`), but does NOT clamp against `request->msgh_size - 0x28` (which is 4 bytes).
   - Line 546 executes `memcpy(bundleID, bReq->bundleId, 1023)`.
   - This reads 1019 bytes past the end of the stack allocation. Under ASan, stack redzones immediately trap this with `stack-buffer-overflow`.

2. **Step 2 (Tracing Defect 2 to Out-of-Bounds Page Access)**:
   - Mach IPC delivers untrusted payload integer counts alongside kernel-validated descriptor sizes.
   - Line 575 uses `minReq->titleCnt` rather than `min(minReq->titleCnt, minReq->title_desc.size)`.
   - Line 595 uses `manyReq->widsCnt` rather than `min(manyReq->widsCnt, manyReq->wids_desc.size / sizeof(uint32_t))`.
   - If an OOL buffer is shorter than the client claims, the demuxer over-reads the mapped memory page.

3. **Step 3 (Tracing Defect 3 to OOB Read and Integer Wrap-Around)**:
   - Offset 36 is the start of `spaceUUIDLen`. A 36-byte message does not contain this field.
   - Reading `getReq->spaceUUIDLen` on a 36-byte message accesses uninitialized or out-of-bounds memory.
   - Computing `0x2C + ulen` using 32-bit unsigned arithmetic overflows if `ulen > 0xFFFFFFD3`, bypassing the size check and reading wild memory into `spaceUUID`.

4. **Step 4 (Tracing Defect 4 to CWE-416 & SIGTRAP)**:
   - In `MachDockServer.swift`, `cachedDesktopCStringPtr` is shared across all threads.
   - When Thread 1 resolves a path, it receives `cachedDesktopCStringPtr`.
   - If Thread 2 calls `resolveDesktop` before Thread 1 finishes copying the string in C, line 68 calls `free(old)`, invalidating Thread 1's pointer.
   - When Thread 1 reads the pointer in `OmniBridge.c:648` (`strlen(path)`) and `OmniBridge.c:653` (`memcpy`), it accesses freed memory, causing `SIGTRAP` or returning corrupt strings.

5. **Step 5 (Synthesis into Round 2 Test Plan)**:
   - A robust test plan must not only test the happy paths, but systematically enforce ASan execution (`swift test --sanitize=address`), verify all 4 defect mitigations with dedicated regression tests, and stress-test concurrent multi-threaded desktop resolution to guarantee zero `SIGTRAP` or heap corruption.

---

## 3. Caveats

1. **No Source Modification in Explorer Role**: In accordance with the Teamwork Explorer contract, no production or test source files were modified by this agent. All proposed fixes and test harness additions are fully articulated in `test_plan.md` for execution by the implementation worker.
2. **Apple Dock.app Environment Isolation**: Tests run against Mach demuxers and simulated/ephemeral Mach ports rather than hijacking the host OS's live `com.apple.dock.server` bootstrap name, avoiding disruption to the active macOS GUI session.

---

## 4. Conclusion

The root causes of all 4 gate iteration 1 failures have been conclusively pinpointed with exact file lines, byte offsets, and execution stack traces. A complete verification plan has been formulated in `test_plan.md` featuring:
1. Full AddressSanitizer testing protocol (`swift test --sanitize=address`).
2. Comprehensive regression test specifications for all 4 defects:
   - PSN variant vs. String variant length clamping in routine 96501.
   - Kernel descriptor size clamping (`min(cnt, desc.size)`) in routines 96507 & 96508.
   - Minimum message size check (`msgh_size >= 0x2C`) and safe subtraction in routine 96547.
   - Thread-Local Storage (TLS) or caller-managed allocation for `resolveDesktop` in `MachDockServer.swift`.
3. An 8-thread, 16,000-operation concurrent desktop resolver test harness to prove zero heap corruption, zero `SIGTRAP`, and 100% data fidelity.

---

## 5. Verification Method

To verify this report and independently reproduce the findings:

1. **Reproduce AddressSanitizer Stack-Buffer-Overflow**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test --sanitize=address --filter testBounceAppTilePSNPayload
   ```
   *Result*: Exits with signal code 6 (`SIGABRT`) and prints `SUMMARY: AddressSanitizer: stack-buffer-overflow OmniBridge.c:546`.

2. **Verify Full ASan Suite Failure**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test --sanitize=address
   ```
   *Result*: Exits with code 1 due to `stack-buffer-overflow` in routine 96501.

3. **Verify Baseline Non-Sanitized Suite**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test
   ```
   *Result*: 122 tests pass in ~0.3s (revealing the masking of memory corruption without ASan).

4. **Verify Plan Artifacts**:
   Inspect `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_3/test_plan.md`.
