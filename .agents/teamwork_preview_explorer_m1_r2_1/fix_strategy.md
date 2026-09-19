# Fix Strategy: Mach IPC Deserialization Hardening (Defect 1 & Defect 2)

**Author**: `teamwork_preview_explorer_m1_r2_1`  
**Date**: 2026-09-18  
**Target File**: `Sources/OmniBridge/OmniBridge.c` (Lines 537–609)  
**Parent Agent**: `42de128c-5478-4b64-beea-a1026b5d2e6e`  

---

## 1. Executive Summary

During Milestone 1 gate verification, AddressSanitizer and adversarial fuzzing uncovered two memory safety defects in `Sources/OmniBridge/OmniBridge.c`:
1. **Defect 1 (CRITICAL)**: Routine 96501 (`BounceAppTile`) triggers an AddressSanitizer `stack-buffer-overflow` (READ of size 1023 on a 44-byte stack allocation) when deserializing legacy Process Serial Number (`OmniMIGBounceAppTilePSNRequest`) payloads. This occurs because byte offset `0x24..0x27` is shared between `psn.lowLongOfPSN` and `bundleIdLen`. When `lowLongOfPSN > 0`, the demuxer misidentifies the message as a string request and executes `memcpy(bundleID, bReq->bundleId, 1023)` from byte 40 of a 44-byte buffer.
2. **Defect 2 (HIGH)**: Routines 96507 (`MinimizeWindowWithTitle`) and 96508 (`MinimizeManyWindowsWithTitle`) trust client-controlled count fields (`titleCnt`, `widsCnt`) instead of clamping against the Mach kernel-validated out-of-line memory descriptor size (`desc.size`), risking `EXC_BAD_ACCESS` / `SIGSEGV` on malformed payloads.

This document details the exact root causes, struct layout collisions, mathematical bounds proofs, and the drop-in C patch code to resolve both defects permanently.

---

## 2. Defect 1: AddressSanitizer Stack Buffer Overflow in Routine 96501 (BounceAppTile)

### 2.1 Root Cause & Memory Layout Analysis

Routine 96501 handles two distinct MIG request formats defined in `Sources/OmniBridge/include/OmniBridge.h`:

#### Structure 1: `OmniMIGBounceAppTilePSNRequest` (Fixed 44 Bytes)
```c
typedef struct {
    mach_msg_header_t          head;        /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;         /*  8 bytes (0x18..0x1F) */
    OmniMIGProcessSerialNumber psn;         /*  8 bytes (0x20..0x27) */
    int32_t                    bounce_type; /*  4 bytes (0x28..0x2B) */
} OmniMIGBounceAppTilePSNRequest;            /* Total: 44 bytes (0x2C) */
```
Where `OmniMIGProcessSerialNumber` is:
```c
typedef struct {
    uint32_t highLongOfPSN; /* 4 bytes (0x20..0x23) */
    uint32_t lowLongOfPSN;  /* 4 bytes (0x24..0x27) */
} OmniMIGProcessSerialNumber;
```

#### Structure 2: `OmniMIGBounceAppTileRequest` (Variable String Variant)
```c
typedef struct {
    mach_msg_header_t      head;           /* 24 bytes (0x00..0x17) */
    NDR_record_t           ndr;            /*  8 bytes (0x18..0x1F) */
    uint32_t               unused_pad;     /*  4 bytes (0x20..0x23) */
    mach_msg_type_number_t bundleIdLen;    /*  4 bytes (0x24..0x27) */
    char                   bundleId[1024]; /* Variable string starting at 0x28 */
} OmniMIGBounceAppTileRequest;
```
Following `bundleId`, 4-byte alignment padding and `bounce_type` (`int32_t`) are appended by the MIG caller:
$$\text{Total Size} = 0\text{x}28 + \text{aligned}(bundleIdLen) + 4$$

#### The Vulnerability Mechanism in `OmniBridge.c:541–556`:
```c
541: if (request->msgh_size >= sizeof(OmniMIGBounceAppTilePSNRequest)) {
542:     OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
543:     if (bReq->bundleIdLen > 0 && request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 8)) {
544:         uint32_t len = bReq->bundleIdLen;
545:         if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
546:         memcpy(bundleID, bReq->bundleId, len);
547:         bundleID[len] = '\0';
...
552:     } else {
553:         OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
554:         bounce_type = psnReq->bounce_type;
555:     }
556: }
```

1. **Type Confusion at Offset 0x24**:
   - Both structs place a 4-byte integer at offset `0x24..0x27`: in PSN requests it is `psn.lowLongOfPSN`; in string requests it is `bundleIdLen`.
   - In `testBounceAppTilePSNPayload`, a client constructs a 44-byte PSN message with `highLongOfPSN = 0x1234` and `lowLongOfPSN = 0x5678` (decimal 22,136).
   - Line 543 inspects `bReq->bundleIdLen` unconditionally. Because `22136 > 0` and `44 >= 40`, line 543 evaluates to **TRUE**.
2. **Missing Available Message Bounds Check**:
   - Line 545 clamps `len` only against `sizeof(bundleID) - 1` (1023).
   - The code **never** checks `len` against `request->msgh_size - 0x28` (which is only 4 bytes in a 44-byte message).
3. **Out-of-Bounds Read (ASan Abort)**:
   - Line 546 executes `memcpy(bundleID, bReq->bundleId, 1023)`.
   - `bReq->bundleId` starts at offset 40 (`0x28`).
   - The allocation is only 44 bytes on the stack. `memcpy` reads bytes 40 through 1063 (1019 bytes past the stack buffer).
   - AddressSanitizer halts execution immediately with `stack-buffer-overflow` / `SIGABRT`.

### 2.2 Fix Strategy for Defect 1

To eliminate this vulnerability completely:
1. **Accurate Payload Discrimination by Exact Message Size**:
   - An `OmniMIGBounceAppTilePSNRequest` is strictly fixed-size: `sizeof(OmniMIGBounceAppTilePSNRequest) == 44` bytes.
   - Any valid non-empty string request has `msgh_size >= 0x28 + 4 + 4 = 48` bytes (since bundle IDs are at least 1 byte, padded to 4 bytes, plus 4 bytes for `bounce_type`).
   - Even an empty string request (`bundleIdLen == 0`) with 4-byte `bounce_type` has `msgh_size == 44`, and extracting `bounce_type` from offset `0x28` while keeping `bundleID = ""` yields the exact same behavior as string parsing.
   - Therefore, the discriminator is:
     $$\text{If } msgh\_size == \text{sizeof}(OmniMIGBounceAppTilePSNRequest) \implies \text{PSN variant}$$
     $$\text{If } msgh\_size > \text{sizeof}(OmniMIGBounceAppTilePSNRequest) \implies \text{String variant}$$
2. **Zero Ingestion of `lowLongOfPSN` as `bundleIdLen`**:
   - In the `msgh_size == 44` branch, the request is cast exclusively to `OmniMIGBounceAppTilePSNRequest*`.
   - `bReq->bundleIdLen` is never read.
   - `psnReq->bounce_type` (offset `0x28..0x2B`) is read directly.
   - `bundleID` remains the empty string `""` initialized at line 539.
3. **Hard Clamping of `len` Against Message Residual**:
   - In the `msgh_size > 44` branch:
     $$max\_avail = request\to msgh\_size - 0\text{x}28$$
   - Clamp `len = bReq->bundleIdLen`:
     $$\text{if } (len > max\_avail) \quad len = max\_avail;$$
     $$\text{if } (len \ge \text{sizeof}(bundleID)) \quad len = \text{sizeof}(bundleID) - 1;$$
   - Only call `memcpy(bundleID, bReq->bundleId, len)` if $len > 0$.
   - Null-terminate at `bundleID[len] = '\0'`.
4. **Safe Integer Arithmetic for `bounce_type`**:
   - Guard against integer overflow in `(bReq->bundleIdLen + 3) & ~3`:
     ```c
     if (bReq->bundleIdLen <= max_avail) {
         uint32_t aligned_len = (bReq->bundleIdLen + 3) & ~3;
         if (aligned_len <= max_avail && (max_avail - aligned_len >= sizeof(int32_t))) {
             bounce_type = *(int32_t *)((uintptr_t)request + 0x28 + aligned_len);
         }
     }
     ```

---

## 3. Defect 2: OOL Memory Bounds Clamping in 96507 & 96508

### 3.1 Routine 96507 (`MinimizeWindowWithTitle`)

#### Current Code (`OmniBridge.c:570–580`):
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

#### Vulnerability Analysis:
- Mach OOL descriptors contain `minReq->title_desc.size`, which is validated and guaranteed by the Mach VM subsystem.
- The field `minReq->titleCnt` is an unverified user-supplied integer in the inline body.
- If a client supplies `titleCnt = 1000` but `title_desc.size = 16`, line 577 performs `memcpy(title, minReq->title_desc.address, 1000)`, reading 984 bytes past the mapped VM buffer.
- If the OOL buffer terminates at a page boundary, this triggers an immediate segmentation fault (`SIGSEGV` / `EXC_BAD_ACCESS`).

#### Fix Strategy:
Clamp `tlen` to `minReq->title_desc.size`:
```c
if (minReq->title_desc.address && minReq->title_desc.size > 0 && minReq->titleCnt > 0) {
    uint32_t max_title = (uint32_t)minReq->title_desc.size;
    uint32_t tlen = minReq->titleCnt < max_title ? (uint32_t)minReq->titleCnt : max_title;
    if (tlen >= sizeof(title)) {
        tlen = sizeof(title) - 1;
    }
    memcpy(title, minReq->title_desc.address, tlen);
    title[tlen] = '\0';
}
```

---

### 3.2 Routine 96508 (`MinimizeManyWindowsWithTitle`)

#### Current Code (`OmniBridge.c:592–603`):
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

#### Vulnerability Analysis:
- Line 595 assigns `count = manyReq->widsCnt`.
- Line 599 iterates `for (uint32_t i = 0; i < count; i++)`, accessing `wids[i]`.
- If an adversary sets `widsCnt = 100,000` but `wids_desc.size = 8` (only 2 `uint32_t` window IDs), the loop executes 100,000 iterations, reading out-of-bounds memory on iterations $i \ge 2$.
- This results in arbitrary memory disclosure to callback consumers or process crashes (`EXC_BAD_ACCESS`).

#### Fix Strategy:
Clamp `count` to `manyReq->wids_desc.size / sizeof(uint32_t)`:
```c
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
}
```

---

## 4. Exact C Patch Code

```diff
--- a/Sources/OmniBridge/OmniBridge.c
+++ b/Sources/OmniBridge/OmniBridge.c
@@ -538,19 +538,28 @@ boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t
         /* 96501: Routine BounceAppTile */
         char bundleID[1024] = {0};
         int32_t bounce_type = 1;
-        if (request->msgh_size >= sizeof(OmniMIGBounceAppTilePSNRequest)) {
+        if (request->msgh_size == sizeof(OmniMIGBounceAppTilePSNRequest)) {
+            /* Legacy PSN request: exact 44-byte payload */
+            OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
+            bounce_type = psnReq->bounce_type;
+            /* bundleID remains empty string "" */
+        } else if (request->msgh_size > sizeof(OmniMIGBounceAppTilePSNRequest)) {
+            /* String variant request: msgh_size > 44 bytes */
             OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
-            if (bReq->bundleIdLen > 0 && request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 8)) {
-                uint32_t len = bReq->bundleIdLen;
-                if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
+            uint32_t max_avail = (uint32_t)(request->msgh_size - 0x28);
+            uint32_t len = bReq->bundleIdLen;
+            if (len > max_avail) len = max_avail;
+            if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
+            if (len > 0) {
                 memcpy(bundleID, bReq->bundleId, len);
-                bundleID[len] = '\0';
+            }
+            bundleID[len] = '\0';
+            if (bReq->bundleIdLen <= max_avail) {
                 uint32_t aligned_len = (bReq->bundleIdLen + 3) & ~3;
-                if (0x28 + aligned_len + sizeof(int32_t) <= request->msgh_size) {
+                if (aligned_len <= max_avail && (max_avail - aligned_len >= sizeof(int32_t))) {
                     bounce_type = *(int32_t *)((uintptr_t)request + 0x28 + aligned_len);
                 }
-            } else {
-                OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
-                bounce_type = psnReq->bounce_type;
             }
         }
         os_log(log, "MIG BounceAppTile (96501): bundleID=%{public}s op=%d", bundleID, bounce_type);
@@ -571,8 +580,9 @@ boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t
             OmniMIGMinimizeWindowRequest *minReq = (OmniMIGMinimizeWindowRequest *)request;
             wid = minReq->wid;
             txId = (int32_t)minReq->transaction_id;
-            if (minReq->title_desc.address && minReq->titleCnt > 0) {
-                uint32_t tlen = minReq->titleCnt;
+            if (minReq->title_desc.address && minReq->title_desc.size > 0 && minReq->titleCnt > 0) {
+                uint32_t max_title = (uint32_t)minReq->title_desc.size;
+                uint32_t tlen = minReq->titleCnt < max_title ? (uint32_t)minReq->titleCnt : max_title;
                 if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
                 memcpy(title, minReq->title_desc.address, tlen);
                 title[tlen] = '\0';
@@ -592,7 +602,8 @@ boolean_t OmniBridge_DockMachDemux(mach_msg_header_t *request, mach_msg_header_t
         if (MACH_MSGH_BITS_IS_COMPLEX(request->msgh_bits) && request->msgh_size >= sizeof(OmniMIGMinimizeManyWindowsRequest)) {
             OmniMIGMinimizeManyWindowsRequest *manyReq = (OmniMIGMinimizeManyWindowsRequest *)request;
             txId = (int32_t)manyReq->transaction_id;
-            uint32_t count = manyReq->widsCnt;
+            uint32_t max_wids = (uint32_t)(manyReq->wids_desc.size / sizeof(uint32_t));
+            uint32_t count = manyReq->widsCnt < max_wids ? (uint32_t)manyReq->widsCnt : max_wids;
             const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
             os_log(log, "MIG MinimizeManyWindowsWithTitle (96508): count=%u txId=%d", count, txId);
             if (wids && callbacks.minimize) {
```

---

## 5. Test Verification Matrix

| Test ID | Test Name | Invariant Tested | Expected Result |
|---|---|---|---|
| T1 | `testBounceAppTilePSNPayload` under `--sanitize=address` | 44-byte PSN message with `lowLongOfPSN = 0x5678` | PASS with 0 ASan warnings or aborts; `bundleID == ""`, `op == 1` |
| T2 | `testBounceAppTilePayload` | Normal string message (`com.apple.Safari`, len 16) | PASS; `bundleID == "com.apple.Safari"`, `op == 2` |
| T3 | `testBounceAppTileEmptyBundleID` | 44-byte string message with `bundleIdLen == 0` | PASS; `bundleID == ""` |
| T4 | `testBounceAppTile200ByteBundleID` | 244-byte string message with `bundleIdLen == 200` | PASS; `bundleID` copied completely, `op == 3` |
| T5 | `testBounceAppTileExtremeOperationCodes` | Negative and boundary opcodes (`-1`, `Int32.min`) | PASS across all 4 boundary codes |
| T6 | `testMinimizeWindowWithTitlePayload` | Valid OOL title buffer | PASS; window minimized with full title string |
| T7 | `testMinimizeNullOOLDescriptorAddress` | Null descriptor with `titleCnt = 100` | PASS; zero crash, title is empty `""` |
| T8 | `testMinimizeManyBoundaryWIDs` | 5 window IDs in OOL buffer | PASS; dispatches 5 callbacks accurately |
| T9 | `testMinimizeManyNullDescriptor` | Null descriptor with `widsCnt = 500` | PASS; zero crash, 0 dispatches |
| T10 | Full `MachIPCAdversarialTests` | 13 boundary & random mutation tests | 100% PASS |
| T11 | Full `MachIPCConcurrencyTests` | 8 threads, 32,000 concurrent requests | 100% PASS |
| T12 | Release Build (`swift build -c release`) | Production compilation | 0 warnings, 0 errors |

---

## 6. Implementation Guidance for Developer / Implementer

1. Apply the exact unified diff from Section 4 to `Sources/OmniBridge/OmniBridge.c`.
2. Do not modify `OmniBridge.h` as the struct layouts are already correct.
3. Run `swift test --sanitize=address --filter testBounceAppTilePSNPayload` to confirm ASan resolution.
4. Run the full test suite `swift test` and adversarial suites to confirm 0 regressions.
