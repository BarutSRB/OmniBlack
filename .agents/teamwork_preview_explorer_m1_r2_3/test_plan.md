# Milestone 1 Round 2: AddressSanitizer & Integration Verification Test Plan

**Document**: `test_plan.md`  
**Author**: `teamwork_preview_explorer_m1_r2_3` (Explorer: Investigation & Synthesis)  
**Target Milestone**: Milestone 1 (M1) — Mach IPC Real Handlers, Demux Telemetry & Memory Safety  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_3/`  
**Date**: 2026-09-18  

---

## 1. Executive Summary & Verification Objectives

During Gate Iteration 1 of Milestone 1, while the codebase compiled with 0 warnings under Swift 6 strict concurrency and passed the default non-sanitized test suite (122 tests), independent adversarial evaluation by `teamwork_preview_reviewer_m1_1`, `teamwork_preview_challenger_m1_1`, and `teamwork_preview_challenger_m1_2` revealed **four critical defects**:
1. **Critical Stack Buffer Overflow**: Routine 96501 (`BounceAppTile`) triggers an AddressSanitizer `stack-buffer-overflow` (READ of size 1023 on a 44-byte stack allocation) causing immediate process abort (`SIGABRT`).
2. **Untrusted OOL Descriptor Lengths**: Routines 96507 and 96508 blindly trust user-supplied length fields (`titleCnt`, `widsCnt`) instead of clamping against the Mach Out-Of-Line (OOL) descriptor size (`desc.size`), causing potential out-of-bounds page reads and heap over-reads.
3. **Out-of-Bounds Read & Integer Overflow**: Routine 96547 reads `spaceUUIDLen` from truncated 36-byte messages (before the field offset) and contains an unchecked integer addition vulnerability in `0x2C + ulen`.
4. **CWE-416 Use-After-Free & Concurrency Race**: `MachDockServerBridgeState.resolveDesktop` maintains a single shared C string pointer freed on each call, leading to memory corruption, `\C)|` scrambled strings, and `SIGTRAP` under concurrent multi-threaded queries.

### Round 2 Verification Objectives
1. **100% Pass Rate Under AddressSanitizer**: `swift test --sanitize=address` must complete with 0 errors, 0 memory leaks, and 0 redzone violations.
2. **Full Defect Regression Coverage**: Each of the four defects must have dedicated, deterministic regression tests validating correct boundary handling, length clamping, and buffer bounds.
3. **Zero Heap Corruption / SIGTRAP Concurrency Validation**: A multi-threaded concurrent test running 8–16 threads across 10,000+ operations must verify thread isolation for desktop wallpaper resolution without memory races or malloc traps.
4. **Swift 6 Strict Concurrency & Release Build**: Zero warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete` for both `swift build` and `swift build -c release`.

---

## 2. Root Cause Analysis of Identified Defects

### Defect 1: Stack Buffer Overflow in Routine 96501 (`BounceAppTile`)
- **Vulnerable Code**: `Sources/OmniBridge/OmniBridge.c:541–546`
  ```c
  if (request->msgh_size >= sizeof(OmniMIGBounceAppTilePSNRequest)) {
      OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
      if (bReq->bundleIdLen > 0 && request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 8)) {
          uint32_t len = bReq->bundleIdLen;
          if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
          memcpy(bundleID, bReq->bundleId, len);
          bundleID[len] = '\0';
          ...
      } else {
          OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
          bounce_type = psnReq->bounce_type;
      }
  }
  ```
- **Mechanism**:
  - `sizeof(OmniMIGBounceAppTilePSNRequest)` is 44 bytes. Offset `0x24..0x27` is `psn.lowLongOfPSN`.
  - In `OmniMIGBounceAppTileRequest`, offset `0x24..0x27` is `bundleIdLen`, and `bundleId` starts at offset `0x28` (byte 40).
  - When `testBounceAppTilePSNPayload` sends a 44-byte PSN message with `lowLongOfPSN = 0x5678` (22,136), `bReq->bundleIdLen > 0` evaluates to true (22136 > 0), and `request->msgh_size >= 40` evaluates to true (44 >= 40).
  - `len` is clamped to 1023 (`sizeof(bundleID) - 1`), but **never clamped against `request->msgh_size - 0x28`** (which is only 4 bytes).
  - `memcpy(bundleID, bReq->bundleId, 1023)` reads 1019 bytes past the end of the 44-byte stack allocation. AddressSanitizer detects redzone poisoning and aborts with `SIGABRT`.
- **Prescribed Implementation Fix**:
  ```c
  if (msg_id == DOCK_MSG_BOUNCE_APP_TILE) {
      char bundleID[1024] = {0};
      int32_t bounce_type = 1;
      if (request->msgh_size == sizeof(OmniMIGBounceAppTilePSNRequest)) {
          // Explicit PSN variant (44 bytes)
          OmniMIGBounceAppTilePSNRequest *psnReq = (OmniMIGBounceAppTilePSNRequest *)request;
          bounce_type = psnReq->bounce_type;
      } else if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 8)) {
          // String variant (must have at least header + NDR + pad + bundleIdLen)
          OmniMIGBounceAppTileRequest *bReq = (OmniMIGBounceAppTileRequest *)request;
          uint32_t max_avail = (request->msgh_size > 0x28) ? (request->msgh_size - 0x28) : 0;
          uint32_t len = bReq->bundleIdLen;
          if (len > max_avail) len = max_avail;
          if (len >= sizeof(bundleID)) len = sizeof(bundleID) - 1;
          if (len > 0) {
              memcpy(bundleID, bReq->bundleId, len);
          }
          bundleID[len] = '\0';
          uint32_t aligned_len = (bReq->bundleIdLen + 3) & ~3;
          if (0x28 + aligned_len + sizeof(int32_t) <= request->msgh_size) {
              bounce_type = *(int32_t *)((uintptr_t)request + 0x28 + aligned_len);
          }
      }
      ...
  }
  ```

---

### Defect 2: Untrusted OOL Memory Descriptor Lengths in Routines 96507 & 96508
- **Vulnerable Code**: `Sources/OmniBridge/OmniBridge.c:574–578, 595–601`
  - In 96507:
    ```c
    if (minReq->title_desc.address && minReq->titleCnt > 0) {
        uint32_t tlen = minReq->titleCnt;
        if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
        memcpy(title, minReq->title_desc.address, tlen);
        title[tlen] = '\0';
    }
    ```
  - In 96508:
    ```c
    uint32_t count = manyReq->widsCnt;
    const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
    if (wids && callbacks.minimize) {
        for (uint32_t i = 0; i < count; i++) {
            callbacks.minimize(wids[i], "", txId, userData);
        }
    }
    ```
- **Mechanism**:
  - Mach IPC guarantees memory safety through the kernel descriptor `desc.size`. The payload integers `titleCnt` and `widsCnt` are untrusted client-supplied values.
  - If a client supplies `titleCnt = 1000` but `title_desc.size = 16`, `memcpy` reads beyond the mapped memory page, triggering `EXC_BAD_ACCESS` / `SIGSEGV` or ASan `heap-buffer-overflow`.
  - If a client supplies `widsCnt = 1,000,000` but `wids_desc.size = 8` (2 window IDs), the loop iterates 1,000,000 times, dereferencing out-of-bounds memory.
- **Prescribed Implementation Fix**:
  - In 96507:
    ```c
    if (minReq->title_desc.address && minReq->titleCnt > 0) {
        uint32_t max_title = minReq->title_desc.size;
        uint32_t tlen = minReq->titleCnt < max_title ? minReq->titleCnt : max_title;
        if (tlen >= sizeof(title)) tlen = sizeof(title) - 1;
        memcpy(title, minReq->title_desc.address, tlen);
        title[tlen] = '\0';
    }
    ```
  - In 96508:
    ```c
    uint32_t max_wids = manyReq->wids_desc.size / sizeof(uint32_t);
    uint32_t count = manyReq->widsCnt < max_wids ? manyReq->widsCnt : max_wids;
    const uint32_t *wids = (const uint32_t *)manyReq->wids_desc.address;
    if (wids && callbacks.minimize) {
        for (uint32_t i = 0; i < count; i++) {
            callbacks.minimize(wids[i], "", txId, userData);
        }
    }
    ```

---

### Defect 3: Out-of-Bounds Read & Integer Overflow in Routine 96547
- **Vulnerable Code**: `Sources/OmniBridge/OmniBridge.c:636–644`
  ```c
  if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4)) {
      OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
      display_id = getReq->display_id;
      uint32_t ulen = getReq->spaceUUIDLen;
      if (ulen > 0 && request->msgh_size >= (0x2C + ulen)) {
          if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
          memcpy(spaceUUID, getReq->spaceUUID, ulen);
          spaceUUID[ulen] = '\0';
      }
  }
  ```
- **Mechanism**:
  - `sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4` is 36 bytes (`0x24`).
  - `spaceUUIDLen` is at byte offset `0x24..0x27` (bytes 36..39). Reading `spaceUUIDLen` on a 36-byte message is an out-of-bounds read of 4 bytes.
  - `0x2C + ulen` can overflow uint32 (e.g. `ulen = 0xFFFFFFF0` results in `0x1C` = 28), which satisfies `request->msgh_size >= 28` and invokes `memcpy` with a massive length.
- **Prescribed Implementation Fix**:
  ```c
  if (request->msgh_size >= 0x2C) {
      OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
      display_id = getReq->display_id;
      uint32_t ulen = getReq->spaceUUIDLen;
      if (ulen > 0 && (request->msgh_size - 0x2C) >= ulen) {
          if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
          memcpy(spaceUUID, getReq->spaceUUID, ulen);
          spaceUUID[ulen] = '\0';
      }
  }
  ```

---

### Defect 4: CWE-416 Use-After-Free in Desktop Resolver Under Concurrency
- **Vulnerable Code**: `Sources/OmniCore/MachDockServer.swift:18, 64–79`
  ```swift
  private var cachedDesktopCStringPtr: UnsafeMutablePointer<CChar>?
  ...
  func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
      lock.lock()
      defer { lock.unlock() }

      if let old = cachedDesktopCStringPtr {
          free(old)
          cachedDesktopCStringPtr = nil
      }

      guard let resolver = desktopResolver, let path = resolver(displayID, spaceUUID) else {
          return nil
      }

      cachedDesktopCStringPtr = path.withCString { strdup($0) }
      return cachedDesktopCStringPtr.map { UnsafePointer($0) }
  }
  ```
- **Mechanism**:
  - `cachedDesktopCStringPtr` is a single shared pointer on `MachDockServerBridgeState`.
  - When Thread A calls `resolveDesktop()`, it receives pointer `P1`.
  - In `OmniBridge.c:648–653`, Thread A executes:
    `const char *path = callbacks.getDesktop(display_id, spaceUUID, userData);`
    `memcpy((void *)ool_addr, path, ool_size);`
  - If Thread B calls `resolveDesktop()` before Thread A finishes `memcpy`, Thread B frees `P1`.
  - Thread A reads deallocated memory, resulting in CWE-416 Use-After-Free, corrupted string output, or `SIGTRAP` abort inside `libsystem_malloc`.
- **Prescribed Implementation Fix**:
  Use Thread-Local Storage (TLS) so each thread manages its own cached C string buffer, or manage dynamic buffer lifetimes with a thread-local dictionary / `pthread_key_t`.
  Example Swift implementation using `Thread.current.threadDictionary`:
  ```swift
  final class MachDockServerBridgeState: @unchecked Sendable {
      private let lock = NSLock()
      private var desktopResolver: (@Sendable (UInt32, String) -> String?)?

      func setDesktopResolver(_ resolver: (@Sendable (UInt32, String) -> String?)?) {
          lock.lock()
          defer { lock.unlock() }
          desktopResolver = resolver
      }

      func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
          lock.lock()
          let resolver = desktopResolver
          lock.unlock()

          guard let resolver, let path = resolver(displayID, spaceUUID) else {
              return nil
          }

          // Thread-local cleanup and caching
          let tlsKey = "OmniBlack.DesktopResolver.CString"
          let threadDict = Thread.current.threadDictionary
          if let prevPtrVal = threadDict[tlsKey] as? NSValue {
              let oldPtr = prevPtrVal.pointerValue.assumingMemoryBound(to: CChar.self)
              free(UnsafeMutablePointer(mutating: oldPtr))
              threadDict.removeObject(forKey: tlsKey)
          }

          let newPtr = path.withCString { strdup($0) }
          if let newPtr {
              threadDict[tlsKey] = NSValue(pointer: newPtr)
              return UnsafePointer(newPtr)
          }
          return nil
      }
      ...
  }
  ```
  *Alternative C/Swift pattern*:
  `OmniBridge_SetMIGCallbacks` or C callback returns an allocated buffer which `OmniBridge.c` frees immediately after `memcpy`:
  `if (path) { memcpy(...); free((void *)path); }`
  Both patterns completely eliminate the shared single pointer vulnerability.

---

## 3. AddressSanitizer Test Protocol

### Execution Configuration
AddressSanitizer must be run using SwiftPM's built-in ASan instrumentation:
```bash
swift test --sanitize=address
```

### ASan Diagnostic Invariants
1. **Zero Stack Buffer Overflows**: Redzones around stack variables in `OmniBridge_DockMachDemux` and test runner closures must remain unpoisoned.
2. **Zero Heap Buffer Overflows**: VM allocated out-of-line buffers (`vm_allocate`) and heap memory (`strdup`, `malloc`) must never be read past their allocated length.
3. **Zero Heap Use-After-Free**: AddressSanitizer's quarantine list detects any read or write to memory previously passed to `free()`. The desktop resolver test must pass with 0 quarantine hits.
4. **Clean Exit Code**: Process must exit with return code `0`. Any signal code 6 (`SIGABRT`), signal code 5 (`SIGTRAP`), or signal code 11 (`SIGSEGV`) constitutes a failure.

---

## 4. Defect Regression Test Suite Specification

### Regression Suite 1: Defect 1 (Routine 96501 PSN & String Payload Memory Bounds)
Target File: `Tests/OmniCoreTests/MachIPCTests.swift` and `MachIPCAdversarialTests.swift`

| Test ID | Test Name | Input Configuration | Expected Assertion | ASan Check |
|---|---|---|---|---|
| **REG-1.1** | `testBounceAppTilePSNPayloadAddressSanitizerSafety` | `OmniMIGBounceAppTilePSNRequest` (44 bytes), `lowLongOfPSN = 0x5678`, `highLongOfPSN = 0x1234`, `bounce_type = 1` | `handled == 1`, `rep.retCode == KERN_SUCCESS`, `recorder.bounces[0].bundleID == ""`, `recorder.bounces[0].op == 1` | 0 ASan stack-buffer-overflow (must NOT read past 44B) |
| **REG-1.2** | `testBounceAppTilePSNMaxBoundaryValues` | `lowLongOfPSN = 0xFFFFFFFF`, `highLongOfPSN = 0xFFFFFFFF`, `bounce_type = -1` | `handled == 1`, `rep.retCode == KERN_SUCCESS`, `recorder.bounces[0].op == -1` | No crash on all-1s bit pattern |
| **REG-1.3** | `testBounceAppTileStringPayloadClampedBounds` | `bundleIdLen = 2048` (exceeds buffer), payload size 48 bytes (only 8 bytes string available) | `handled == 1`, `recorder.bounces[0].bundleID` length == 8, null-terminated | String safely clamped to `request->msgh_size - 0x28` |
| **REG-1.4** | `testBounceAppTileStringPayloadNormal` | Standard 32-byte bundle ID `com.apple.Safari`, size matching | `recorder.bounces[0].bundleID == "com.apple.Safari"`, `op == 2` | Clean parse and dispatch |

---

### Regression Suite 2: Defect 2 (Routines 96507 & 96508 OOL Descriptor Bounds Clamping)
Target File: `Tests/OmniCoreTests/MachIPCAdversarialTests.swift`

| Test ID | Test Name | Input Configuration | Expected Assertion | ASan Check |
|---|---|---|---|---|
| **REG-2.1** | `testMinimizeWindowOOLTitleClampedToDescriptorSize` | `minReq->titleCnt = 2000`, `title_desc.size = 16`, `title_desc.address = "Safari Window\0"` | `recorder.minimizes[0].title == "Safari Window"` | `memcpy` reads exactly `min(titleCnt, title_desc.size)`, 0 heap-buffer-overflow |
| **REG-2.2** | `testMinimizeManyWindowsOOLWidsClampedToDescriptorSize` | `manyReq->widsCnt = 50000`, `wids_desc.size = 8` (holds exactly 2 uint32 IDs: `0x101`, `0x102`) | `recorder.minimizes.count == 2`, `wids = [0x101, 0x102]` | Loop terminates after 2 iterations, 0 out-of-bounds reads |
| **REG-2.3** | `testMinimizeWindowZeroSizeDescriptor` | `titleCnt = 100`, `title_desc.size = 0`, `title_desc.address = non-null` | `recorder.minimizes[0].title == ""` | Graceful zero-copy handling |
| **REG-2.4** | `testMinimizeWindowNullDescriptor` | `titleCnt = 100`, `title_desc.address = NULL`, `title_desc.size = 0` | `recorder.minimizes[0].title == ""`, `rep.retCode == KERN_SUCCESS` | No null pointer dereference |

---

### Regression Suite 3: Defect 3 (Routine 96547 Bounds & Integer Overflow Protection)
Target File: `Tests/OmniCoreTests/MachIPCAdversarialTests.swift`

| Test ID | Test Name | Input Configuration | Expected Assertion | ASan Check |
|---|---|---|---|---|
| **REG-3.1** | `testGetDesktopTruncatedHeader36Bytes` | `request.msgh_size = 36` (header 24 + ndr 8 + display_id 4; `spaceUUIDLen` omitted) | `handled == 1`, `rep.retCode == KERN_SUCCESS`, zero reads past byte 36 | 0 ASan stack/heap buffer overread |
| **REG-3.2** | `testGetDesktopIntegerOverflowUUIDLen` | `request.msgh_size = 44`, `spaceUUIDLen = 0xFFFFFFF0` | `handled == 1`, `rep.retCode == KERN_SUCCESS`, `spaceUUID == ""` | Safe subtraction prevents integer wrap-around |
| **REG-3.3** | `testGetDesktopValidUUIDAndReplyOOL` | `request.msgh_size = 0x2C + 36`, `spaceUUIDLen = 36`, valid UUID | Reply has `MACH_MSGH_BITS_COMPLEX`, `path_desc.address != nil`, path matches resolver | Clean allocation and copy |

---

### Regression Suite 4: Defect 4 (Multi-Threaded Desktop Resolver Concurrency & No-UAF)
Target File: `Tests/OmniCoreTests/MachIPCConcurrencyTests.swift`

| Test ID | Test Name | Input Configuration | Expected Assertion | Concurrency Invariant |
|---|---|---|---|---|
| **REG-4.1** | `testConcurrentDesktopResolverUnderHeavyMultiThreadedLoad` | 8 concurrent threads, 2,000 iterations per thread (16,000 total calls) to `resolveDesktop(displayID:spaceUUID:)` | 100% of returned paths match `"/System/Library/Wallpapers/Display_\(d)_\(u).heic"`, zero corrupt strings | Zero `SIGTRAP`, zero malloc aborts, zero CWE-416 UAF |
| **REG-4.2** | `testConcurrentMIGGetDesktopDemuxStress` | 8 concurrent sender threads dispatching routine 96547 into `OmniBridge_DockMachDemux` with live resolver | All replies return `KERN_SUCCESS`, `rep.pathCnt > 0`, all OOL buffers valid and uncorrupted | End-to-end C-to-Swift bridge concurrency safety |
| **REG-4.3** | `testDesktopResolverRapidReconfiguration` | 4 worker threads querying desktop paths while main thread repeatedly changes `setDesktopPathResolver` | Zero deadlocks, zero crashes, counters accurately tracked | Thread-safe closure replacement |

---

## 5. Multi-Threaded Concurrency Test Harness Specification

Here is the exact test implementation to be added to `Tests/OmniCoreTests/MachIPCConcurrencyTests.swift`:

```swift
@Test("Desktop Resolver: Concurrent Multi-Threaded Invocations Guard Against Use-After-Free and Heap Corruption")
func testConcurrentDesktopResolverUnderHeavyMultiThreadedLoad() async throws {
    let bridgeState = MachDockServerBridgeState()
    bridgeState.setDesktopResolver { displayId, spaceUUID in
        return "/System/Library/Wallpapers/Display_\(displayId)_\(spaceUUID).heic"
    }

    let threadCount = 8
    let iterationsPerThread = 2_000
    let totalOperations = threadCount * iterationsPerThread
    let successCount = ManagedAtomicCounter()
    let failureCount = ManagedAtomicCounter()

    await withTaskGroup(of: Void.self) { group in
        for threadId in 0..<threadCount {
            group.addTask {
                for i in 0..<iterationsPerThread {
                    let spaceUUID = "SPACE_\(threadId)_\(i)"
                    let expected = "/System/Library/Wallpapers/Display_\(threadId)_\(spaceUUID).heic"

                    if let ptr = bridgeState.resolveDesktop(displayID: UInt32(threadId), spaceUUID: spaceUUID) {
                        let actual = String(cString: ptr)
                        if actual == expected {
                            successCount.increment()
                        } else {
                            failureCount.increment()
                        }
                    } else {
                        failureCount.increment()
                    }
                }
            }
        }
    }

    #expect(failureCount.get() == 0, "Desktop resolver produced corrupted strings under concurrency!")
    #expect(successCount.get() == totalOperations, "Expected \(totalOperations) successful resolutions, got \(successCount.get())")
}
```

---

## 6. End-to-End Verification Matrix & Execution Steps

| Step | Command | Success Criteria | Required Result |
|---|---|---|---|
| **1. Debug Build** | `swift build` | Exit code 0, 0 compiler warnings under Swift 6 | PASS |
| **2. Release Build** | `swift build -c release` | Exit code 0, 0 warnings under `-strict-concurrency=complete` | PASS |
| **3. Standard Test Suite** | `swift test` | All 122+ tests pass in < 0.5s | 100% PASS |
| **4. AddressSanitizer Test** | `swift test --sanitize=address` | Exit code 0, 0 ASan errors, 0 `stack-buffer-overflow`, 0 `heap-use-after-free` | 100% PASS |
| **5. Filtered ASan PSN Test** | `swift test --sanitize=address --filter testBounceAppTilePSNPayload` | Test passes cleanly without signal code 6 | PASS |
| **6. Concurrency Stress Suite** | `swift test --filter MachIPCConcurrencyTests` | All concurrency tests pass, 0 `SIGTRAP`, 0 dropped counters | PASS |
| **7. Adversarial Boundary Suite** | `swift test --filter MachIPCAdversarialTests` | All boundary and fuzz tests pass | PASS |

---

## 7. Pass/Fail Gating Criteria for Round 2

A Milestone 1 implementation in Round 2 **PASSES** if and only if:
1. `swift test --sanitize=address` runs cleanly to completion with zero memory sanitizer diagnostic reports.
2. The 4 identified defects have active regression assertions verifying safe behavior on boundary conditions.
3. Multi-threaded execution of `testConcurrentDesktopResolverUnderHeavyMultiThreadedLoad` runs without crashes, deadlocks, heap corruption, or `SIGTRAP`.
4. Release compilation `swift build -c release` succeeds with zero warnings.
