# Fix Strategy: Defect 3 (Routine 96547 Bounds & Integer Wrap-Around) & Defect 4 (Desktop Resolver Use-After-Free Concurrency)

**Agent**: `teamwork_preview_explorer_m1_r2_2`  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m1_r2_2/`  
**Project Root**: `/Users/barut/OmniBlack`  
**Target Milestone**: Milestone 1 Iteration 2 (Mach IPC Memory Safety & Concurrency Hardening)  
**Date**: 2026-09-18  

---

## 1. Executive Summary

During the Milestone 1 gate review of the OmniBlack Mach IPC subsystem, two critical memory defects were identified in the handling of MIG routine 96547 (`GetDesktopForDisplayAndSpace`) and its associated Swift desktop path resolver:
1. **Defect 3 (High Severity — Memory Overread & Integer Wrap-Around)**: In `Sources/OmniBridge/OmniBridge.c:635–644`, the demuxer evaluates `spaceUUIDLen` on messages as small as 36 bytes (when 44 bytes are required to reach the offset), and performs `request->msgh_size >= (0x2C + ulen)`. When `ulen` is crafted near `UINT32_MAX` (e.g. `0xFFFFFFF0`), `0x2C + ulen` wraps around to `0x1C` (28 bytes), bypassing the size check and causing an out-of-bounds copy from stack or heap memory into `spaceUUID`.
2. **Defect 4 (High Severity — Concurrency Use-After-Free, CWE-416)**: In `Sources/OmniCore/MachDockServer.swift:18, 64–79`, `MachDockServerBridgeState` caches a single raw pointer `cachedDesktopCStringPtr` that is freed on subsequent calls to `resolveDesktop`. When two threads invoke `resolveDesktop` concurrently (or when the C responder thread is copying `path` while a second query arrives), the second query frees the pointer that the first thread is actively dereferencing in `OmniBridge.c:648–653`.

This document specifies the concrete, drop-in fix strategy, exact before/after code patches, memory ownership lifecycle, and empirical verification test harness to permanently resolve both defects while maintaining zero warnings under Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

---

## 2. Defect 3: Routine 96547 Memory Overread & Integer Wrap-Around

### 2.1 Vulnerability Analysis & Struct Offsets

In `Sources/OmniBridge/include/OmniBridge.h:186–193`:
```c
typedef struct {
    mach_msg_header_t          head;          /* 24 bytes (0x00..0x17) */
    NDR_record_t               ndr;           /*  8 bytes (0x18..0x1F) */
    uint32_t                   display_id;    /*  4 bytes (0x20..0x23) */
    mach_msg_type_number_t     spaceUUIDLen;  /*  4 bytes (0x24..0x27) */
    uint32_t                   unused_pad;    /*  4 bytes (0x28..0x2B) */
    char                       spaceUUID[256];/* Variable string (0x2C..) */
} OmniMIGGetDesktopRequest;
```

Exact byte offsets:
- `head`: 24 bytes (`0x00..0x17`)
- `ndr`: 8 bytes (`0x18..0x1F`)
- `display_id`: 4 bytes (`0x20..0x23`). Requires `request->msgh_size >= 0x24` (36 bytes).
- `spaceUUIDLen`: 4 bytes (`0x24..0x27`). Requires `request->msgh_size >= 0x28` (40 bytes).
- `unused_pad`: 4 bytes (`0x28..0x2B`).
- `spaceUUID`: begins at byte `0x2C` (44 bytes).

**Current Vulnerable Implementation (`Sources/OmniBridge/OmniBridge.c:635–644`)**:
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

**Flaws**:
1. `sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4` = `24 + 8 + 4 = 36` bytes (`0x24`).
   If `request->msgh_size` is 36 bytes (or 37..39 bytes), reading `getReq->spaceUUIDLen` dereferences bytes `0x24..0x27` (bytes 36..39), which are past the caller's message buffer.
2. In `request->msgh_size >= (0x2C + ulen)`, `0x2C + ulen` performs 32-bit unsigned addition. If an attacker passes `ulen = 0xFFFFFFF0`, `0x2C + 0xFFFFFFF0 = 0x0000001C` (28).
   Since `request->msgh_size >= 28` is true for any 36-byte message, line 640 clamps `ulen` to `sizeof(spaceUUID) - 1` (255) and executes `memcpy(spaceUUID, getReq->spaceUUID, 255)`, copying 255 bytes off the message end into `spaceUUID`.

### 2.2 Exact Patch Specification for Defect 3

To eliminate both the out-of-bounds field read and the wrap-around:
1. Check `request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + sizeof(uint32_t))` (`0x24` / 36 bytes) to safely extract `display_id`.
2. Check `request->msgh_size >= 0x2C` (44 bytes) before reading `spaceUUIDLen`. This guarantees that `spaceUUIDLen` (offset 0x24) and the padding preceding `spaceUUID` (offset 0x2C) are completely within the message bounds.
3. Compare `(request->msgh_size - 0x2C) >= ulen` using subtraction rather than addition. Because `request->msgh_size >= 0x2C` is already validated, `request->msgh_size - 0x2C` is mathematically guaranteed not to underflow (`>= 0`).
4. Comparing `(request->msgh_size - 0x2C) >= ulen` directly checks available payload bytes against `ulen` without addition, rendering integer wrap-around impossible.

#### C Patch Diff (`Sources/OmniBridge/OmniBridge.c:635–644`)

```diff
--- a/Sources/OmniBridge/OmniBridge.c
+++ b/Sources/OmniBridge/OmniBridge.c
@@ -635,11 +635,13 @@
-        if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + 4)) {
+        if (request->msgh_size >= (sizeof(mach_msg_header_t) + sizeof(NDR_record_t) + sizeof(uint32_t))) {
             OmniMIGGetDesktopRequest *getReq = (OmniMIGGetDesktopRequest *)request;
             display_id = getReq->display_id;
-            uint32_t ulen = getReq->spaceUUIDLen;
-            if (ulen > 0 && request->msgh_size >= (0x2C + ulen)) {
-                if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
-                memcpy(spaceUUID, getReq->spaceUUID, ulen);
-                spaceUUID[ulen] = '\0';
+            if (request->msgh_size >= 0x2C) {
+                uint32_t ulen = getReq->spaceUUIDLen;
+                if (ulen > 0 && (request->msgh_size - 0x2C) >= ulen) {
+                    if (ulen >= sizeof(spaceUUID)) ulen = sizeof(spaceUUID) - 1;
+                    memcpy(spaceUUID, getReq->spaceUUID, ulen);
+                    spaceUUID[ulen] = '\0';
+                }
             }
         }
```

---

## 3. Defect 4: Use-After-Free Concurrency Defect in Desktop Resolver

### 3.1 Vulnerability Analysis & Thread Race Condition

In `Sources/OmniCore/MachDockServer.swift:18, 64–79`:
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

**The Concurrency Defect**:
1. **Thread 1** calls `resolveDesktop(1, "UUID-A")`. It obtains `lock`, frees any prior pointer, calls `strdup`, stores pointer `P1` into `cachedDesktopCStringPtr`, releases `lock`, and returns `P1` to `OmniBridge.c:647`.
2. **Thread 1** in C enters line 648: `if (path && strlen(path) > 0)`. It prepares to allocate VM memory and copy from `P1`.
3. Concurrently, **Thread 2** calls `resolveDesktop(2, "UUID-B")`.
4. **Thread 2** obtains `lock`, enters lines 68–71, and calls `free(cachedDesktopCStringPtr)` — which immediately **frees `P1`**!
5. **Thread 1** now executes `strlen(P1)` or `memcpy(ool_addr, P1, ool_size)` on freed heap memory, triggering a Use-After-Free (CWE-416), memory corruption, or `SIGTRAP / EXC_BAD_ACCESS` in `libsystem_malloc`.

### 3.2 Exact Patch Specification for Defect 4

To eliminate the Use-After-Free defect, we implement a **Caller-Owned Memory Contract**:
1. **Eliminate Shared State**: Completely remove `cachedDesktopCStringPtr` from `MachDockServerBridgeState`. No pointer is cached across calls.
2. **Fresh Heap Allocation**: Each invocation of `resolveDesktop` creates an independent heap copy of the path using `strdup` within `path.withCString`.
3. **Lock Scope Minimization**: `resolveDesktop` only holds `lock` while reading the `desktopResolver` closure reference, avoiding lock contention during closure evaluation and heap allocation.
4. **Caller Takes Ownership & Frees**: The C caller (`OmniBridge_DockMachDemux` in `OmniBridge.c`) receives the newly allocated C string pointer, performs the OOL `memcpy`, and **immediately calls `free((void *)path)`** before returning. If `vm_allocate` fails, or if `path` is empty (`strlen == 0`), `free((void *)path)` is still guaranteed to be called.
5. **Clean Interface Documentation**: The contract is explicitly documented on `OmniMIGGetDesktopCallback` in `OmniBridge.h`.

#### 3.2.1 Swift Patch: `Sources/OmniCore/MachDockServer.swift`

```diff
--- a/Sources/OmniCore/MachDockServer.swift
+++ b/Sources/OmniCore/MachDockServer.swift
@@ -15,17 +15,9 @@
     private var continuations: [UUID: AsyncStream<DockMIGEvent>.Continuation] = [:]
     private var eventHandler: (@Sendable (DockMIGEvent) -> Void)?
     private var desktopResolver: (@Sendable (UInt32, String) -> String?)?
-    private var cachedDesktopCStringPtr: UnsafeMutablePointer<CChar>?
 
     init() {}
 
-    deinit {
-        if let ptr = cachedDesktopCStringPtr {
-            free(ptr)
-        }
-    }
-
     func addContinuation(_ continuation: AsyncStream<DockMIGEvent>.Continuation, id: UUID) {
@@ -64,16 +64,15 @@
     func resolveDesktop(displayID: UInt32, spaceUUID: String) -> UnsafePointer<CChar>? {
         lock.lock()
-        defer { lock.unlock() }
-
-        if let old = cachedDesktopCStringPtr {
-            free(old)
-            cachedDesktopCStringPtr = nil
-        }
+        let resolver = desktopResolver
+        lock.unlock()
 
-        guard let resolver = desktopResolver, let path = resolver(displayID, spaceUUID) else {
+        guard let resolver, let path = resolver(displayID, spaceUUID) else {
             return nil
         }
 
-        cachedDesktopCStringPtr = path.withCString { strdup($0) }
-        return cachedDesktopCStringPtr.map { UnsafePointer($0) }
+        return path.withCString { cString in
+            guard let dup = strdup(cString) else { return nil }
+            return UnsafePointer(dup)
+        }
     }
 
     func finishAll() {
@@ -82,10 +81,7 @@
         let activeContinuations = Array(continuations.values)
         continuations.removeAll()
         eventHandler = nil
-        if let old = cachedDesktopCStringPtr {
-            free(old)
-            cachedDesktopCStringPtr = nil
-        }
+        desktopResolver = nil
         lock.unlock()
 
         for continuation in activeContinuations {
```

#### 3.2.2 C Patch: `Sources/OmniBridge/OmniBridge.c:647–674`

```diff
--- a/Sources/OmniBridge/OmniBridge.c
+++ b/Sources/OmniBridge/OmniBridge.c
@@ -647,27 +647,33 @@
         const char *path = callbacks.getDesktop ? callbacks.getDesktop(display_id, spaceUUID, userData) : NULL;
-        if (path && strlen(path) > 0) {
-            vm_size_t ool_size = (vm_size_t)(strlen(path) + 1);
-            vm_address_t ool_addr = 0;
-            kern_return_t vkr = vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE);
-            if (vkr == KERN_SUCCESS && ool_addr != 0) {
-                memcpy((void *)ool_addr, path, ool_size);
-                OmniMIGGetDesktopReply *dReply = (OmniMIGGetDesktopReply *)reply;
-                dReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0) | MACH_MSGH_BITS_COMPLEX;
-                dReply->head.msgh_size = sizeof(OmniMIGGetDesktopReply);
-                dReply->head.msgh_remote_port = request->msgh_remote_port;
-                dReply->head.msgh_local_port = MACH_PORT_NULL;
-                dReply->head.msgh_id = msg_id + 100;
-                dReply->body.msgh_descriptor_count = 1;
-                dReply->path_desc.address = (void *)ool_addr;
-                dReply->path_desc.size = (mach_msg_size_t)ool_size;
-                dReply->path_desc.deallocate = TRUE;
-                dReply->path_desc.copy = MACH_MSG_VIRTUAL_COPY;
-                dReply->path_desc.pad1 = 0;
-                dReply->path_desc.type = MACH_MSG_OOL_DESCRIPTOR;
-                dReply->ndr = NDR_record;
-                dReply->pathCnt = (mach_msg_type_number_t)ool_size;
-                return TRUE;
+        if (path) {
+            size_t path_len = strlen(path);
+            if (path_len > 0) {
+                vm_size_t ool_size = (vm_size_t)(path_len + 1);
+                vm_address_t ool_addr = 0;
+                kern_return_t vkr = vm_allocate(mach_task_self(), &ool_addr, ool_size, VM_FLAGS_ANYWHERE);
+                if (vkr == KERN_SUCCESS && ool_addr != 0) {
+                    memcpy((void *)ool_addr, path, ool_size);
+                    free((void *)path);
+                    path = NULL;
+
+                    OmniMIGGetDesktopReply *dReply = (OmniMIGGetDesktopReply *)reply;
+                    dReply->head.msgh_bits = MACH_MSGH_BITS(MACH_MSGH_BITS_REMOTE(request->msgh_bits), 0) | MACH_MSGH_BITS_COMPLEX;
+                    dReply->head.msgh_size = sizeof(OmniMIGGetDesktopReply);
+                    dReply->head.msgh_remote_port = request->msgh_remote_port;
+                    dReply->head.msgh_local_port = MACH_PORT_NULL;
+                    dReply->head.msgh_id = msg_id + 100;
+                    dReply->body.msgh_descriptor_count = 1;
+                    dReply->path_desc.address = (void *)ool_addr;
+                    dReply->path_desc.size = (mach_msg_size_t)ool_size;
+                    dReply->path_desc.deallocate = TRUE;
+                    dReply->path_desc.copy = MACH_MSG_VIRTUAL_COPY;
+                    dReply->path_desc.pad1 = 0;
+                    dReply->path_desc.type = MACH_MSG_OOL_DESCRIPTOR;
+                    dReply->ndr = NDR_record;
+                    dReply->pathCnt = (mach_msg_type_number_t)ool_size;
+                    return TRUE;
+                }
             }
+            free((void *)path);
+            path = NULL;
         }
         SET_SIMPLE_REPLY(msg_id, KERN_SUCCESS);
         return TRUE;
```

#### 3.2.3 Header Documentation: `Sources/OmniBridge/include/OmniBridge.h`

```diff
--- a/Sources/OmniBridge/include/OmniBridge.h
+++ b/Sources/OmniBridge/include/OmniBridge.h
@@ -226,7 +226,13 @@
+/**
+ * Callback for routine 96547 (GetDesktopForDisplayAndSpace).
+ * The callback returns a freshly allocated, null-terminated C string (e.g. via strdup)
+ * or NULL if no desktop image is configured.
+ * The caller (OmniBridge_DockMachDemux) takes ownership and is responsible for calling free()
+ * on non-NULL returned pointers.
+ */
 typedef const char* (*OmniMIGGetDesktopCallback)(uint32_t displayId, const char *spaceUUID, void *userData);
```

---

## 4. Test Suite Harmonization & Hardening

Because the memory contract changes from "callee-retains-pointer" to "caller-frees-returned-pointer", test files that implemented `OmniMIGGetDesktopCallback` must be aligned to prevent double-free errors:

### 4.1 `Tests/OmniCoreTests/MachIPCTests.swift` & `MachIPCAdversarialTests.swift`
- In `CallbackRecorder` and `AdversarialRecorder`:
  Remove `lastResolvedDesktopCString` and `storeDesktopCString` (or remove `free(ptr)` in `clear()`).
- In `getDesktop` trampoline:
  Return `path.withCString { strdup($0).map { UnsafePointer($0) } }`. The demuxer in `OmniBridge.c` will now cleanly free this pointer immediately after copying.

### 4.2 `Tests/OmniCoreTests/MachIPCConcurrencyTests.swift`
- Update `testDesktopResolverSerialLifetime` (lines 440–460):
  Verify that resolving multiple desktops sequentially produces distinct non-freed pointers, and free each pointer using `free(UnsafeMutableRawPointer(mutating: ptr))`.
- Add a new concurrent multi-threaded stress test `testDesktopResolverConcurrentMultiThreadedLifetime`:
  Run 10 concurrent threads resolving 10,000 desktop queries in parallel. Validate that under AddressSanitizer and ThreadSanitizer, zero use-after-free, zero heap corruptions, and zero memory leaks occur.

### 4.3 Dedicated Adversarial Test for Routine 96547
Add to `MachIPCAdversarialTests.swift`:
1. `testRoutine96547TruncatedMessage`: Sends message sizes 24, 36, 40, and 43 bytes. Asserts no buffer overread occurs and `spaceUUIDLen` is never read when `msgh_size < 0x2C`.
2. `testRoutine96547IntegerOverflowWrapAround`: Sends `spaceUUIDLen = 0xFFFFFFF0` with `msgh_size = 44`. Asserts `(msgh_size - 0x2C) >= ulen` evaluates to false, completely preventing the integer wrap-around vulnerability.

---

## 5. Verification Matrix & Commands

| Defect | Issue | Proposed Fix | Verification Method |
|:---|:---|:---|:---|
| **Defect 3** | Routine 96547 reads `spaceUUIDLen` on 36B msg; integer wrap-around on `0x2C + ulen` | Require `msgh_size >= 0x2C` before reading `spaceUUIDLen`; use safe subtraction `(msgh_size - 0x2C) >= ulen` | `swift test --sanitize=address --filter MachIPCAdversarialTests` |
| **Defect 4** | `resolveDesktop` single-pointer cache causes CWE-416 UAF under concurrent calls | Remove cache; `strdup` on demand; `OmniBridge.c` takes ownership and calls `free((void *)path)` | `swift test --sanitize=address --filter MachIPCConcurrencyTests` |

### Required Command Line Verifications

```bash
# 1. Swift 6 Debug Build
swift build

# 2. Production Release Build (0 warnings)
swift build -c release

# 3. Complete Test Suite
swift test

# 4. AddressSanitizer Full Suite Run
swift test --sanitize=address --filter MachIPCAdversarialTests
swift test --sanitize=address --filter MachIPCConcurrencyTests
swift test --sanitize=address --filter MachIPCTests
```
