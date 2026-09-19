# Handoff Report: Milestone 1 Round 2 Explorer — Fix Strategy for Defect 3 & Defect 4

**Agent**: `teamwork_preview_explorer_m1_r2_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/`  
**Recipient**: `42de128c-5478-4b64-beea-a1026b5d2e6e` (Parent Orchestrator)  
**Assigned Mission**: Formulate exact patch logic and fix strategy for Defect 3 (Routine 96547 out-of-bounds read and integer wrap-around in `OmniBridge.c`) and Defect 4 (Desktop resolver concurrency Use-After-Free in `MachDockServer.swift` and `OmniBridge.c`).  
**Timestamp**: 2026-09-18T11:07:00Z  

---

## 1. Observation

### 1.1 Direct Source Code Observations

1. **`Sources/OmniBridge/OmniBridge.c:631–674` (`DOCK_MSG_GET_DESKTOP_FOR_DISPLAY_AND_SPACE`)**:
   ```c
   631: if (msg_id == DOCK_MSG_GET_DESKTOP_FOR_DISPLAY_AND_SPACE) {
   632:     /* 96547: Routine GetDesktopForDisplayAndSpace */
   633:     uint32_t display_id = 0;
   634:     char spaceUUID[256] = {0};
   635:     if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4)) {
   636:         OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
   637:         display_id = getReq->display_id;
   638:         uint32_t ulen = getReq->spaceUUIDLen;
   639:         if (ulen > 0 && request->msgh_size >= (0x2C + ulen)) {
   640:             if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
   641:             memcpy(spaceUUID, getReq->spaceUUID, ulen);
   642:             spaceUUID[ulen] = '\0';
   643:         }
   644:     }
   645:     os_log(log, "MIG GetDesktopForDisplayAndSpace (96547): display=0x%x uuid=%{public}s", display_id, spaceUUID);
   646: 
   647:     const char *path = callbacks.getDesktop ? callbacks.getDesktop(display_id, spaceUUID, userData) : NULL;
   648:     if (path && strlen(path) > 0) {
   649:         vm_size_t ool_size = (vm_size_t)(strlen(path) + 1);
   650:         vm_address_t ool_addr = 0;
   651:         kern_return_t vkr = vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE);
   652:         if (vkr == KERN_SUCCESS && ool_addr != 0) {
   653:             memcpy((void *)ool_addr, path, ool_size);
   654:             OmniMIGGetDesktopReply *dReply = (OmniMIGGetDesktopReply *)reply;
   ...
   670:             return TRUE;
   671:         }
   672:     }
   673:     SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
   674:     return TRUE;
   675: }
   ```

2. **`Sources/OmniBridge/include/OmniBridge.h:186–193, 226`**:
   ```c
   186: typedef struct {
   187:     mach_msg_header_t          head;          /* 24 bytes (0x00..0x17) */
   188:     NDR_record_t               ndr;           /*  8 bytes (0x18..0x1F) */
   189:     uint32_t                   display_id;    /*  4 bytes (0x20..0x23) */
   190:     mach_msg_type_number_t     spaceUUIDLen;  /*  4 bytes (0x24..0x27) */
   191:     uint32_t                   unused_pad;    /*  4 bytes (0x28..0x2B) */
   192:     char                       spaceUUID[256];/* Variable string (0x2C..) */
   193: } OmniMIGGetDesktopRequest;
   ...
   226: typedef const char* (*OmniMIGGetDesktopCallback)(uint32_t displayId, const char *spaceUUID, void *userData);
   ```

3. **`Sources/OmniCore/MachDockServer.swift:18, 64–79` (`resolveDesktop`)**:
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

4. **Gate Review Reports**:
   - `teamwork_preview_reviewer_m1_1/handoff.md:180–188`:
     > "Line 636 checks `request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4)` = 36 bytes. Line 639 reads `getReq->spaceUUIDLen` which is at offset 0x24..0x27 (bytes 36..39). Reading 4 bytes at offset 36 from a 36-byte message is an out-of-bounds read. Line 640 checks `request->msgh_size >= (0x2C + ulen)`. If `ulen` is `0xFFFFFFF0`, `0x2C + ulen` wraps around to `0x1C` (28 bytes), which bypasses the size check and causes an out-of-bounds `memcpy` of 255 bytes."
     > "In `OmniCore/MachDockServer.swift:18, 64–79`: `MachDockServerBridgeState.resolveDesktop` maintains a single instance variable `cachedDesktopCStringPtr`... If two threads call `resolveDesktop` concurrently, the second call executes `free(old)` on the pointer the first thread is actively copying, resulting in heap corruption (CWE-416)."
   - `teamwork_preview_challenger_m1_2/handoff.md:46–77`:
     > Under multi-threaded stress testing, `resolveDesktop` produced corrupted strings and crashed:
     > `error: Process exited with unexpected signal code 5 (SIGTRAP / heap corruption detected by libsystem_malloc)`.

5. **Compiler & Test Baseline**:
   - `swift build`: Completed with exit code 0 and 0 warnings under `.swiftLanguageMode(.v6)`.
   - `swift test`: 122 tests passed in 0.297 seconds.

---

## 2. Logic Chain

1. **Logic Chain for Defect 3 (Routine 96547 Memory Overread & Integer Wrap-Around)**:
   - **Observation**: In `OmniMIGGetDesktopRequest`, `display_id` spans offsets `0x20..0x23` (bytes 32..35). `spaceUUIDLen` spans offsets `0x24..0x27` (bytes 36..39). `unused_pad` spans `0x28..0x2B` (bytes 40..43). `spaceUUID` begins at byte `0x2C` (44 bytes).
   - **Observation**: `OmniBridge.c:635` checked `request->msgh_size >= (24 + 8 + 4) = 36` bytes (`0x24`).
   - **Deduction 1**: For incoming messages with size between 36 and 43 bytes (e.g. `msgh_size = 36`), reading `getReq->spaceUUIDLen` dereferences 4 bytes starting at byte 36, which is strictly past the allocated boundary of a 36-byte message.
   - **Observation**: `OmniBridge.c:639` evaluated `if (ulen > 0 && request->msgh_size >= (0x2C + ulen))`.
   - **Deduction 2**: `0x2C + ulen` is a 32-bit unsigned addition. When `ulen` is greater than `0xFFFFFFD3` (such as `0xFFFFFFF0`), the addition wraps around to a small positive integer (e.g. `28`). Because `36 >= 28` is `true`, the check succeeds, clamping `ulen` to 255 and performing `memcpy(spaceUUID, getReq->spaceUUID, 255)`, which reads 255 bytes off the end of a 36-byte buffer.
   - **Solution Formulation**:
     - Check `request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + sizeof(uint32_t))` (36 bytes) to safely read `display_id`.
     - Check `request->msgh_size >= 0x2C` (44 bytes) before reading `spaceUUIDLen`. This guarantees that `spaceUUIDLen` and the prefix up to `spaceUUID` are entirely within message bounds.
     - Safely test payload availability with subtraction: `(request->msgh_size - 0x2C) >= ulen`. Because `request->msgh_size >= 0x2C` is pre-validated, the subtraction cannot underflow. Because no addition is performed, integer overflow/wrap-around cannot occur.

2. **Logic Chain for Defect 4 (Desktop Resolver Concurrency Use-After-Free)**:
   - **Observation**: `MachDockServerBridgeState` stored a single instance pointer `private var cachedDesktopCStringPtr: UnsafeMutablePointer<CChar>?`.
   - **Observation**: On each call to `resolveDesktop`, lines 68–71 executed `if let old = cachedDesktopCStringPtr { free(old) }` before invoking `strdup` for the new path.
   - **Observation**: In `OmniBridge.c:647–653`, `path` is received from `callbacks.getDesktop`. It is subsequently read during `strlen(path)` and `memcpy((void *)ool_addr, path, ool_size)`.
   - **Deduction 1**: When two threads query `resolveDesktop` concurrently, Thread 2 frees `cachedDesktopCStringPtr` while Thread 1 is in the middle of reading or copying from `path`. This produces a Use-After-Free (CWE-416) resulting in heap corruption or crash (`SIGTRAP` / `SIGSEGV`).
   - **Deduction 2**: Caching pointers inside `MachDockServerBridgeState` is fundamentally unsafe for concurrent calls.
   - **Solution Formulation**:
     - Establish a clean **Caller-Owned Memory Contract**:
       - `resolveDesktop` returns a freshly allocated C string via `strdup` on every invocation and stores nothing in bridge state.
       - Remove `cachedDesktopCStringPtr` from `MachDockServerBridgeState`, its `deinit`, and `finishAll()`.
       - Minimize lock contention: snapshot `desktopResolver` under lock, evaluate resolver closure and `strdup` outside the lock.
       - In `OmniBridge.c:647–674`, `OmniBridge_DockMachDemux` takes ownership of `path`. After `memcpy((void *)ool_addr, path, ool_size)`, it immediately calls `free((void *)path); path = NULL;`.
       - If `path_len == 0` or `vm_allocate` fails, it also calls `free((void *)path); path = NULL;`, preventing memory leaks on failure branches.

---

## 3. Caveats

1. **Scope Boundary**: This investigation is read-only and formulates the exact patch logic and test harness for Defect 3 and Defect 4 without applying edits to production source files.
2. **Routine 96548 Precaution**: In `OmniBridge.c:681`, routine 96548 (`SetDesktopForDisplayAndSpace`) checks `request->msgh_size >= 0x3C`. If `request->msgh_size == 0x3C` and `setReq->spaceUUIDLen > 0`, it similarly reads from `setReq->spaceUUID` at offset `0x3C`. Implementing `(request->msgh_size - 0x3C) >= ulen` should also be adopted by the implementer for complete symmetry.
3. **Test Suite Harmonization**: Existing test harnesses in `Tests/OmniCoreTests/MachIPCTests.swift` and `MachIPCAdversarialTests.swift` previously stored `lastResolvedDesktopCString` in test recorders. Under the new caller-frees contract, the tests must be updated so they do not attempt a secondary `free()` on the pointer freed by `OmniBridge.c`.

---

## 4. Conclusion

Both Defect 3 and Defect 4 have unambiguous root causes with clean, drop-in mathematical and architectural solutions:
- **Defect 3 Fix**:
  In `Sources/OmniBridge/OmniBridge.c:635–644`:
  ```c
  if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + sizeof(uint32_t))) {
      OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
      display_id = getReq->display_id;
      if (request->msgh_size >= 0x2C) {
          uint32_t ulen = getReq->spaceUUIDLen;
          if (ulen > 0 && (request->msgh_size - 0x2C) >= ulen) {
              if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
              memcpy(spaceUUID, getReq->spaceUUID, ulen);
              spaceUUID[ulen] = '\0';
          }
      }
  }
  ```
- **Defect 4 Fix**:
  In `Sources/OmniCore/MachDockServer.swift`: Remove `cachedDesktopCStringPtr`. Update `resolveDesktop`:
  ```swift
  func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
      lock.lock()
      let resolver = desktopResolver
      lock.unlock()

      guard let resolver, let path = resolver(displayID, spaceUUID) else {
          return nil
      }

      return path.withCString { cString in
          guard let dup = strdup(cString) else { return nil }
          return UnsafePointer(dup)
      }
  }
  ```
  In `Sources/OmniBridge/OmniBridge.c:647–674`:
  ```c
  const char *path = callbacks.getDesktop ? callbacks.getDesktop(display_id, spaceUUID, userData) : NULL;
  if (path) {
      size_t path_len = strlen(path);
      if (path_len > 0) {
          vm_size_t ool_size = (vm_size_t)(path_len + 1);
          vm_address_t ool_addr = 0;
          kern_return_t vkr = vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE);
          if (vkr == KERN_SUCCESS && ool_addr != 0) {
              memcpy((void *)ool_addr, path, ool_size);
              free((void *)path);
              path = NULL;

              OmniMIGGetDesktopReply *dReply = (OmniMIGGetDesktopReply *)reply;
              dReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0) | MACH_MSGH_BITS_COMPLEX;
              dReply->head.msgh_size = sizeof(OmniMIGGetDesktopReply);
              dReply->head.msgh_remote_port = request->msgh_remote_port;
              dReply->head.msgh_local_port = MACH_PORT_NULL;
              dReply->head.msgh_id = msg_id + 100;
              dReply->body.msgh_descriptor_count = 1;
              dReply->path_desc.address = (void *)ool_addr;
              dReply->path_desc.size = (mach_msg_size_t)ool_size;
              dReply->path_desc.deallocate = TRUE;
              dReply->path_desc.copy = MACH_MSG_VIRTUAL_COPY;
              dReply->path_desc.pad1 = 0;
              dReply->path_desc.type = MACH_MSG_OOL_DESCRIPTOR;
              dReply->ndr = NDR_record;
              dReply->pathCnt = (mach_msg_type_number_t)ool_size;
              return TRUE;
          }
      }
      free((void *)path);
      path = NULL;
  }
  SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
  return TRUE;
  ```

Complete strategy and diff specifications are recorded in:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/fix_strategy.md`.

---

## 5. Verification Method

To independently verify the defects and validate the proposed patches:

1. **Verify Truncated & Wrap-Around Payloads for Routine 96547**:
   Execute `swift test --filter MachIPCAdversarialTests` with:
   - Message size = 36 bytes (`0x24`): verify `spaceUUIDLen` is not read, returns simple reply.
   - Message size = 44 bytes (`0x2C`) with `spaceUUIDLen = 0xFFFFFFF0`: verify wrap-around is avoided and no memory is copied.
   - Message size = 58 bytes with valid `display_id = 1` and `spaceUUID = "UUID-123"`: verify successful OOL reply.

2. **Verify Multi-Thread Concurrency & Lifetime for `resolveDesktop`**:
   Execute `swift test --sanitize=address --filter MachIPCConcurrencyTests`:
   - Verify `testDesktopResolverSerialLifetime` resolves multiple paths, retaining both pointers until caller frees them.
   - Verify concurrent multi-threaded stress test (10 threads, 10,000 requests) completes with zero memory leaks, zero race conditions, and zero heap corruptions.

3. **Verify Clean Build with Zero Warnings**:
   ```bash
   swift build
   swift build -c release
   swift test
   ```
