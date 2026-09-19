# Handoff Report — Fix Strategy for Defect 1 & Defect 2 (Milestone 1 Gate Resolution)

**Agent**: `teamwork_preview_explorer_m1_r2_1`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_1/`  
**Recipient / Parent Agent**: `42de128c-5478-4b64-beea-a1026b5d2e6e` (`teamwork_preview_orchestrator_2`)  
**Mission**: Formulate concrete fix strategy and exact C patch code for Defect 1 (ASan Stack Buffer Overflow in 96501) and Defect 2 (OOL Memory Bounds Clamping in 96507 & 96508).  
**Timestamp**: 2026-09-18T11:06:20Z  

---

## 1. Observation

### 1.1 Empirical ASan Crash Reproduction
Executing `swift test --sanitize=address --filter testBounceAppTilePSNPayload` from `/Users/barut/OmniBlack` reproduced the exact AddressSanitizer stack buffer overflow:
```
==52595==ERROR: AddressSanitizer: stack-buffer-overflow on address 0x00016f2faa2c at pc 0x00010175ed7c bp 0x00016f2f7b70 sp 0x00016f2f7320
READ of size 1023 at 0x00016f2faa2c thread T-1
    <empty stack>

Address 0x00016f2faa2c is a wild pointer inside of access range of size 0x0000000003ff.
SUMMARY: AddressSanitizer: stack-buffer-overflow
==52595==ABORTING
error: Process '.../OmniCoreTests.xctest/Contents/MacOS/OmniCoreTests' exited with unexpected signal code 6
```
This confirms that the non-sanitized test run passes solely because stack memory layout guards are absent, but the code actively overreads stack memory under ASan.

### 1.2 Observed Implementation in `Sources/OmniBridge/OmniBridge.c`

1. **Lines 537–556 (`DOCK_MSG_BOUNCE_APP_TILE` - 96501)**:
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

2. **Lines 565–587 (`DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE` - 96507)**:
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

3. **Lines 589–609 (`DOCK_MSG_MINIMIZE_MANY_WINDOWS_WITH_TITLE` - 96508)**:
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

### 1.3 Observed Struct Layouts in `Sources/OmniBridge/include/OmniBridge.h`
- `OmniMIGBounceAppTilePSNRequest`: 44 bytes (`head` 24B + `ndr` 8B + `psn` 8B [high: 0x20..0x23, low: 0x24..0x27] + `bounce_type` 4B [0x28..0x2B]).
- `OmniMIGBounceAppTileRequest`: `head` 24B + `ndr` 8B + `unused_pad` 4B (0x20..0x23) + `bundleIdLen` 4B (0x24..0x27) + `bundleId` (0x28..).

---

## 2. Logic Chain

### 2.1 Logic Chain for Defect 1 (ASan Crash in 96501)
1. In `testBounceAppTilePSNPayload` (`Tests/OmniCoreTests/MachIPCTests.swift:187–214`), `req` is instantiated on the stack as `OmniMIGBounceAppTilePSNRequest` with size 44 bytes, `lowLongOfPSN = 0x5678` (22136), and `bounce_type = 1`.
2. In `OmniBridge.c:541`, `request->msgh_size >= sizeof(OmniMIGBounceAppTilePSNRequest)` (44 >= 44) evaluates to `true`.
3. In `OmniBridge.c:542–543`, `request` is cast to `OmniMIGBounceAppTileRequest*`. At offset `0x24`, `bReq->bundleIdLen` reads `psn.lowLongOfPSN` (22136).
4. `bReq->bundleIdLen > 0 && request->msgh_size >= 40` evaluates to `true` (22136 > 0 and 44 >= 40).
5. Line 545 clamps `len` against `sizeof(bundleID) - 1` (1023), but fails to clamp against `request->msgh_size - 0x28` (which is only 4 bytes).
6. Line 546 executes `memcpy(bundleID, bReq->bundleId, 1023)`. Since `bReq` has only 4 bytes remaining from offset 0x28, `memcpy` reads 1019 bytes off the stack, triggering the ASan `stack-buffer-overflow` (Observation 1.1).
7. **Resolution Inferences**:
   - Because `sizeof(OmniMIGBounceAppTilePSNRequest)` is strictly 44 bytes, any PSN message is exactly 44 bytes.
   - Any valid string request with a bundle ID has size at least $0\text{x}28 + 4 + 4 = 48$ bytes.
   - Checking `request->msgh_size == sizeof(OmniMIGBounceAppTilePSNRequest)` guarantees the message is parsed strictly as `OmniMIGBounceAppTilePSNRequest`, reading `psnReq->bounce_type` at 0x28 and leaving `bundleID = ""`. `bReq->bundleIdLen` is never read from `lowLongOfPSN`.
   - For `request->msgh_size > sizeof(OmniMIGBounceAppTilePSNRequest)`, checking `max_avail = request->msgh_size - 0x28` and clamping `len = min(bReq->bundleIdLen, max_avail)` guarantees `memcpy` never copies more bytes than `request->msgh_size - 0x28`.

### 2.2 Logic Chain for Defect 2 (OOL Clamping in 96507 & 96508)
1. In routine 96507 (`OmniBridge.c:574–577`), `tlen` is taken directly from the untrusted inline integer `minReq->titleCnt`. If `titleCnt > minReq->title_desc.size`, `memcpy` reads past the mapped out-of-line memory, resulting in `EXC_BAD_ACCESS` if traversing past a page boundary.
2. Clamping `tlen = min(minReq->titleCnt, (uint32_t)minReq->title_desc.size)` guarantees `memcpy` never reads outside the kernel-allocated OOL buffer.
3. In routine 96508 (`OmniBridge.c:595–601`), `count` is assigned directly from `manyReq->widsCnt`. If `widsCnt > manyReq->wids_desc.size / sizeof(uint32_t)`, the loop iterates past the end of the `uint32_t` array.
4. Clamping `count = min(manyReq->widsCnt, (uint32_t)(manyReq->wids_desc.size / sizeof(uint32_t)))` guarantees the loop strictly stays within the allocated OOL buffer.

---

## 3. Caveats

1. **Scope Boundary**: This report focuses on the two required defects (Defect 1 & Defect 2). The concurrency race in `MachDockServer.swift` (`cachedDesktopCStringPtr`) noted in challenger reports is documented in `fix_strategy.md` for context, but implementation must follow the orchestrator's milestone sequencing.
2. **Read-Only Explorer Discipline**: In accordance with the Teamwork explorer persona, no source code files in `Sources/` were modified directly during this analysis. All deliverables reside exclusively in `.agents/teamwork_preview_explorer_m1_r2_1/`.

---

## 4. Conclusion

The exact C patch code formulated below completely resolves both Defect 1 and Defect 2:

```c
    if (msg_id == DOCK_MSG_BOUNCE_APP_TILE) {
        /* 96501: Routine BounceAppTile */
        char bundleID[1024] = {0};
        int32_t bounce_type = 1;
        if (request->msgh_size == sizeof(OmniMIGBounceAppTilePSNRequest)) {
            /* Legacy PSN request: exact 44-byte payload */
            OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
            bounce_type = psnReq->bounce_type;
            /* bundleID remains empty string "" */
        } else if (request->msgh_size > sizeof(OmniMIGBounceAppTilePSNRequest)) {
            /* String variant request: msgh_size > 44 bytes */
            OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
            uint32_t max_avail = (uint32_t)(request->msgh_size - 0x28);
            uint32_t len = bReq->bundleIdLen;
            if (len > max_avail) len = max_avail;
            if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
            if (len > 0) {
                memcpy(bundleID, bReq->bundleId, len);
            }
            bundleID[len] = '\0';
            if (bReq->bundleIdLen <= max_avail) {
                uint32_t aligned_len = (bReq->bundleIdLen + 3) & ~3;
                if (aligned_len <= max_avail && (max_avail - aligned_len >= sizeof(int32_t))) {
                    bounce_type = *(int32_t *)((uintptr_t)request + 0x28 + aligned_len);
                }
            }
        }
        os_log(log, "MIG BounceAppTile (96501): bundleID=%{public}s op=%d", bundleID, bounce_type);
        if (callbacks.bounce) {
            callbacks.bounce(bundleID, bounce_type, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_MINIMIZE_WINDOW_WITH_TITLE) {
        /* 96507: Routine MinimizeWindowWithTitle */
        uint32_t wid = 0;
        char title[1024] = {0};
        int32_t txId = 0;
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeWindowRequest)) {
            OmniMIGMinimizeWindowRequest *minReq = (OmniMIGMinimizeWindowRequest *)request;
            wid = minReq->wid;
            txId = (int32_t)minReq->transaction_id;
            if (minReq->title_desc.address && minReq->title_desc.size > 0 && minReq->titleCnt > 0) {
                uint32_t max_title = (uint32_t)minReq->title_desc.size;
                uint32_t tlen = minReq->titleCnt < max_title ? (uint32_t)minReq->titleCnt : max_title;
                if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
                memcpy(title, minReq->title_desc.address, tlen);
                title[tlen] = '\0';
            }
        }
        os_log(log, "MIG MinimizeWindowWithTitle (96507): wid=0x%x title=%{public}s txId=%d", wid, title, txId);
        if (callbacks.minimize && wid != 0) {
            callbacks.minimize(wid, title, txId, userData);
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }

    if (msg_id == DOCK_MSG_MINIMIZE_MANY_WINDOWS_WITH_TITLE) {
        /* 96508: Routine MinimizeManyWindowsWithTitle */
        int32_t txId = 0;
        if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeManyWindowsRequest)) {
            OmniMIGMinimizeManyWindowsRequest *manyReq = (OmniMIGMinimizeManyWindowsRequest *)request;
            txId = (int32_t)manyReq->transaction_id;
            uint32_t max_wids = (uint32_t)(manyReq->wids_desc.size / sizeof(uint32_t));
            uint32_t count = manyReq->widsCnt < max_wids ? (uint32_t)manyReq->widsCnt : max_wids;
            const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
            os_log(log, "MIG MinimizeManyWindowsWithTitle (96508): count=%u txId=%d", count, txId);
            if (wids && callbacks.minimize) {
                for (uint32_t i = 0; i < count; i++) {
                    callbacks.minimize(wids[i], "", txId, userData);
                }
            }
        } else {
            os_log(log, "MIG MinimizeManyWindowsWithTitle (96508)");
        }
        SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
        return TRUE;
    }
```

The unified diff is available at `.agents/teamwork_preview_explorer_m1_r2_1/patch_m1_defects.patch`.

---

## 5. Verification Method

Once the worker applies the patch, verify with the following commands:

1. **Verify AddressSanitizer Resolution**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test --sanitize=address --filter testBounceAppTilePSNPayload
   ```
   *Expected Output*: PASS with 0 ASan errors, 0 aborts.
2. **Verify Adversarial Boundaries**:
   ```bash
   swift test --filter MachIPCAdversarialTests
   ```
   *Expected Output*: 13 tests passed.
3. **Verify Standard Test Suite**:
   ```bash
   swift test
   ```
   *Expected Output*: 122 tests passed.
4. **Verify Release Build**:
   ```bash
   swift build -c release
   ```
   *Expected Output*: Build complete with 0 warnings, 0 errors.
