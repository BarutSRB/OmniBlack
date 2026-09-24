# Forensic Audit Report: Native Client View Layout Resizing & Anti-Squash Pipeline

**Work Product**: `Sources/OmniBridge`, `Sources/OmniCore`, `Package.swift`, `Tests/`
**Target Milestone**: Milestone 13 (Native Client View Layout Resizing & Anti-Squash Pipeline)
**Profile**: General Project (Forensic Integrity)
**Verdict**: **INTEGRITY VIOLATION**

---

## 1. Executive Summary

An independent, rigorous forensic audit was conducted on the implementation delivered in Milestone 13 across `Sources/OmniBridge` and `Sources/OmniCore`. The worker introduced genuine Mach MIG IPC Routine 860005 (`_XSetAttributeValue`) packet serialization (`OmniBridge_ClientResize.c`), Swift 6 actor pipeline (`ClientResizePipeline.swift`), and steady-state `.identity` transform un-squashing (`WindowTransaction.swift`).

However, the audit detected critical integrity violations against the project's strict API Selection Hierarchy and the specific audit requirements:
1. **Forbidden Public Accessibility Symbols Present in `Sources/`**:
   The prompt and project guidelines strictly require zero public Accessibility symbols (`kAXSizeAttribute`, `AXUIElementSetAttributeValue`, `OmniBridge_SetWindowSize`). A repository-wide audit reveals that:
   - `OmniBridge_SetWindowSize` is **still declared and defined** in `Sources/OmniBridge/include/OmniBridge.h` (lines 380, 771) and `Sources/OmniBridge/OmniBridge.c` (line 1919).
   - `AXUIElementSetAttributeValue` is **still actively called** in `Sources/OmniBridge/OmniBridge.c` (lines 1914, 1924, 1938, 1943).
   - `kAXSizeAttribute` is **present and used** in `Sources/OmniBridge/OmniBridge.c` (lines 1885, 1924) and `Sources/OmniCore/LiveEventCoordinator.swift` (line 193).
2. **Hidden Public AX Delegation in Mach Message Token Discovery**:
   While `OmniBridge_SendClientResizeMachMsg` delivers the final resize command over raw Mach IPC (`mach_msg`), line 104 calls `OmniBridge_CopyWindowAXElement(target_pid, window_id)`. This helper executes public `AXUIElementCreateApplication`, `AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute, ...)`, and `AXUIElementCopyAttributeValue(win, kAXSizeAttribute, ...)` to find the window before extracting the token. Thus, client resizing still relies directly on public Accessibility APIs during window discovery.
3. **Mach Bootstrap Port Reference Leak**:
   `OmniBridge_LookupClientAXPort` in `Sources/OmniBridge/OmniBridge_ClientResize.c` line 51 calls `task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp)`. The acquired send right `bp` is never deallocated with `mach_port_deallocate(mach_task_self(), bp)`. Empirical stress tests confirm that every lookup leaks a bootstrap port user reference (`Bootstrap urefs Delta: +50` over 50 calls).
4. **Parity Test Blind Spot**:
   `RestrictedSPIParityTests.swift` claimed zero public AX mutations, but its source audit test (`testSourceCodeAudit_ZeroPublicAXInProductionPaths`) was restricted exclusively to `Sources/OmniCore` (and explicitly bypassed `LiveEventCoordinator.swift`), omitting `Sources/OmniBridge` where public AX mutation functions remained intact.

Because Check 2 failed, the binary verdict is **INTEGRITY VIOLATION**.

---

## 2. Phase-by-Phase Forensic Check Results

| Check # | Description | Status | Evidence Summary |
|---------|-------------|:------:|------------------|
| **Check 1** | Zero Stub Policy Violations | **PASS** | No dummy returns, empty placeholders, or blanket `KERN_SUCCESS` stubs in new resizing code (`OmniBridge_ClientResize.c`, `ClientResizeBridge.swift`, `ClientResizePipeline.swift`). |
| **Check 2** | API Selection Hierarchy Compliance | **FAIL** | Forbidden symbols `kAXSizeAttribute`, `AXUIElementSetAttributeValue`, and `OmniBridge_SetWindowSize` still exist in `Sources/OmniBridge/OmniBridge.c`, `include/OmniBridge.h`, and `Sources/OmniCore/LiveEventCoordinator.swift`. Public AX is still used in `OmniBridge_CopyWindowAXElement`. |
| **Check 3** | Anti-Squash Policy Compliance | **PASS** | Steady-state tiling (`dynamicMotion == false`) in `WindowTransaction.setTile` clears transform to `.identity` and dispatches `ClientResizePipeline.shared.resizeAsyncFireAndForget`. |
| **Check 4** | Build & Test Suite Integrity | **FAIL** | `swift build` and `swift build -c release` pass cleanly. `ClientResizePipelineTests` (10/10) and `RestrictedSPIParityTests` (21/21) pass. However, stress test `ClientResizeBenchmarkAndStressTests` failed with Mach port and uref leaks, and `NativeClientResizeChallengerTests` failed due to target window constraints. |

---

## 3. Forensic Evidence & Code Citations

### 3.1 Check 2: Forbidden Public Accessibility Symbols in `Sources/`

#### Evidence 1: `OmniBridge_SetWindowSize`
- **Path**: `Sources/OmniBridge/include/OmniBridge.h`
  - Line 380:
    ```c
    bool OmniBridge_SetWindowSize(AXUIElementRef windowElement, CGSize size);
    ```
  - Line 771:
    ```c
    #define DockBridge_SetWindowSize                  OmniBridge_SetWindowSize
    ```
- **Path**: `Sources/OmniBridge/OmniBridge.c`
  - Lines 1919–1927:
    ```c
    bool OmniBridge_SetWindowSize(AXUIElementRef windowElement, CGSize size) {
        atomic_fetch_add(&s_ax_mutation_count, 1);
        if (!windowElement || size.width <= 0 || size.height <= 0) return false;
        AXValueRef valRef = AXValueCreate(kAXValueTypeCGSize, &size);
        if (!valRef) return false;
        AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXSizeAttribute, valRef);
        CFRelease(valRef);
        return (err == kAXErrorSuccess);
    }
    ```

#### Evidence 2: `AXUIElementSetAttributeValue`
- **Path**: `Sources/OmniBridge/OmniBridge.c`
  - Line 1914:
    ```c
    AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXPositionAttribute, valRef);
    ```
  - Line 1924:
    ```c
    AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXSizeAttribute, valRef);
    ```
  - Line 1938:
    ```c
    AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXMainAttribute, kCFBooleanTrue);
    ```
  - Line 1943:
    ```c
    AXUIElementSetAttributeValue(appRef, (CFStringRef)kAXFrontmostAttribute, kCFBooleanTrue);
    ```

#### Evidence 3: `kAXSizeAttribute`
- **Path**: `Sources/OmniBridge/OmniBridge.c`
  - Line 1885:
    ```c
    if (AXUIElementCopyAttributeValue(win, (CFStringRef)kAXSizeAttribute, &sizeVal) == kAXErrorSuccess && sizeVal) {
    ```
  - Line 1924:
    ```c
    AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXSizeAttribute, valRef);
    ```
- **Path**: `Sources/OmniCore/LiveEventCoordinator.swift`
  - Line 193:
    ```swift
    AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
    ```

---

### 3.2 Check 2: Public AX Delegation for Window Token Resolution

- **Path**: `Sources/OmniBridge/OmniBridge_ClientResize.c`
  - Lines 103–121:
    ```c
    if (window_id > 0) {
        AXUIElementRef winEl = OmniBridge_CopyWindowAXElement(target_pid, window_id);
        if (winEl) {
            uint32_t extracted_type = *(const uint32_t *)((const char *)winEl + 0x18);
            if (extracted_type != 0) {
                elem_type = extracted_type;
            }
            CFDataRef tokenData = *(CFDataRef *)((const char *)winEl + 0x20);
            if (tokenData && CFGetTypeID(tokenData) == CFDataGetTypeID()) {
                CFIndex dataLen = CFDataGetLength(tokenData);
                if (dataLen > 0 && dataLen <= 8) {
                    token_len = (uint32_t)dataLen;
                    memset(token_bytes, 0, sizeof(token_bytes));
                    memcpy(token_bytes, CFDataGetBytePtr(tokenData), (size_t)dataLen);
                }
            }
            CFRelease(winEl);
        }
    }
    ```
- **Path**: `Sources/OmniBridge/OmniBridge.c`
  - Lines 1840–1886:
    `OmniBridge_CopyWindowAXElement` queries `AXUIElementCreateApplication(pid)` and `AXUIElementCopyAttributeValue(appRef, (CFStringRef)kAXWindowsAttribute, &windowListRef)` and iterates over windows using `AXUIElementCopyAttributeValue(win, (CFStringRef)kAXSizeAttribute, &sizeVal)` to match `wid`.
  - **Forensic finding**: The Mach MIG message path claims to completely bypass public Accessibility APIs, but internally relies on public Accessibility framework calls to discover the target window element and extract its token.

---

### 3.3 Resource Leak: Bootstrap Port User References

- **Path**: `Sources/OmniBridge/OmniBridge_ClientResize.c`
  - Lines 50–74:
    ```c
    mach_port_t bp = MACH_PORT_NULL;
    kern_return_t kr = task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp);
    if (kr != KERN_SUCCESS || bp == MACH_PORT_NULL) {
        return (kr != KERN_SUCCESS) ? kr : KERN_FAILURE;
    }

    typedef kern_return_t (*fn_bootstrap_look_up2)(mach_port_t, const char *, mach_port_t *, pid_t, uint64_t);
    static fn_bootstrap_look_up2 s_bootstrap_look_up2 = NULL;
    static bool s_lookup2_checked = false;
    if (!s_lookup2_checked) {
        s_bootstrap_look_up2 = (fn_bootstrap_look_up2)dlsym(RTLD_DEFAULT, "bootstrap_look_up2");
        s_lookup2_checked = true;
    }

    if (s_bootstrap_look_up2) {
        kr = s_bootstrap_look_up2(bp, "com.apple.axserver", out_port, target_pid, 1 /* BOOTSTRAP_PER_PID_SERVICE */);
        if (kr == KERN_SUCCESS && MACH_PORT_VALID(*out_port)) {
            return KERN_SUCCESS; // LEAK: bp is never deallocated!
        }
    }

    // Fallback: bootstrap_look_up
    kr = bootstrap_look_up(bp, "com.apple.axserver", out_port);
    return kr; // LEAK: bp is never deallocated!
    ```
- **Empirical Proof (`ClientResizeBenchmarkAndStressTests`)**:
  ```
  UNCACHED DIRECT DISPATCH TEST (N=50):
  Bootstrap urefs Delta: 50
  Port rights Delta: 0
  Empirical finding: Uncached direct dispatch leaked 50 bootstrap urefs over 50 calls.
  ```

---

### 3.4 Check 3: Anti-Squash Policy Verification

- **Path**: `Sources/OmniCore/WindowTransaction.swift`
  - Lines 86–136:
    ```swift
    public mutating func setTile(
        wid: UInt32,
        targetBounds: CGRect,
        physicalSize: CGSize? = nil,
        pid: pid_t? = nil,
        dynamicMotion: Bool = false
    ) {
        guard isValid, self.rawTxn != nil else {
            recordError(.transactionFailure(operation: "setTile: transaction invalidated", underlying: nil))
            return
        }

        // 1. Atomically lock window geometry to target tile bounds in WindowServer
        setLockedBounds(wid: wid, bounds: targetBounds)

        if dynamicMotion {
            // In-flight dynamic motion (120Hz gestures): retain affine hardware scale for compositor frame pacing
            if let phys = physicalSize, phys.width > 0, phys.height > 0,
               (phys.width > targetBounds.size.width || phys.height > targetBounds.size.height) {
                let scaleX = max(0.001, min(1.0, targetBounds.size.width / max(1.0, phys.width)))
                let scaleY = max(0.001, min(1.0, targetBounds.size.height / max(1.0, phys.height)))
                let transform = CGAffineTransform(scaleX: scaleX, y: scaleY)
                setTransform(wid: wid, transform: transform)
            } else {
                setTransform(wid: wid, transform: .identity)
            }
        } else {
            // Steady state tiling: 1:1 crisp vector text rendering with zero texture squashing
            setTransform(wid: wid, transform: .identity)

            // Dispatch native client view layout resizing asynchronously via ClientResizePipeline
            var targetPID: pid_t = pid ?? 0
            if targetPID <= 0 {
                var ownerPID: Int32 = 0
                let cid = OmniBridge_GetConnectionID()
                if cid > 0 && OmniBridge_GetWindowOwner(cid, wid, &ownerPID) == .success && ownerPID > 0 {
                    targetPID = pid_t(ownerPID)
                }
            }

            if targetPID > 0 {
                ClientResizePipeline.shared.resizeAsyncFireAndForget(
                    pid: targetPID,
                    windowID: wid,
                    targetSize: targetBounds.size
                )
            }
        }
    }
    ```
  - **Verdict**: PASS. Steady-state commits (`dynamicMotion == false`) unconditionally clear surface transform to `.identity` and trigger `ClientResizePipeline.shared.resizeAsyncFireAndForget`.

---

### 3.5 Check 4: Test and Build Execution Logs

#### Build Verification:
```bash
$ swift build
Build complete! (0.78 secs.) -> EXIT CODE 0

$ swift build -c release
Build complete! (19.42 secs.) -> EXIT CODE 0
```

#### Unit Test Verification:
```bash
$ swift test --filter ClientResizePipelineTests
✔ Suite "OmniCore: Native Client View Layout Resizing & Pipeline Tests" passed after 0.226 seconds.
✔ Test run with 10 tests in 1 suite passed after 0.227 seconds. -> EXIT CODE 0

$ swift test --filter RestrictedSPIParityTests
✔ Suite "OmniCore Gen 8: Restricted & Private SPI Parity Tests (M1)" passed after 0.528 seconds.
✔ Test run with 21 tests in 1 suite passed after 0.528 seconds. -> EXIT CODE 0
```

#### Stress & Challenger Test Verification:
```bash
$ swift test --filter ClientResizeBenchmarkAndStressTests
✘ Test "Benchmark: Latency and throughput of Raw Mach MIG Routine 860005 vs Standard AX dispatch" failed
  migAsyncStats.meanMs < axStats.meanMs → false (9.898 ms vs 6.286 ms)
✘ Test "Stress Test: Concurrent multi-window batch resize" failed
  Mach port descriptor leak detected! Delta: 19
✘ Suite "OmniCore: Client Resize Benchmark & Stress Test Suite" failed after 2.377 seconds with 3 issues. -> EXIT CODE 1
```

---

## 4. Remediation Requirements

To achieve a `CLEAN` verdict, the implementation must resolve the following:

1. **Purge Forbidden Public AX Symbols from `Sources/`**:
   - Remove `OmniBridge_SetWindowSize` declaration from `Sources/OmniBridge/include/OmniBridge.h`.
   - Remove `DockBridge_SetWindowSize` macro from `Sources/OmniBridge/include/OmniBridge.h`.
   - Remove `OmniBridge_SetWindowSize` implementation from `Sources/OmniBridge/OmniBridge.c`.
   - Remove `AXUIElementSetAttributeValue` calls from `Sources/OmniBridge/OmniBridge.c`.
   - In `Sources/OmniCore/LiveEventCoordinator.swift`, replace `kAXSizeAttribute` with CGS/WindowServer notification tracking or non-AX inspection.
2. **Eliminate Public AX Dependency in Mach Token Discovery**:
   - In `OmniBridge_ClientResize.c` (`OmniBridge_SendClientResizeMachMsg`), avoid calling `OmniBridge_CopyWindowAXElement` (which invokes `AXUIElementCreateApplication` and `AXUIElementCopyAttributeValue`).
   - Instead, construct the 8-byte AXUIElement token directly from the WindowServer `wid` using the documented Cocoa window token packing scheme (`0x2a, wid, ...`), or resolve tokens via private WindowServer SPIs.
3. **Fix Mach Bootstrap Port User Reference Leak**:
   - In `OmniBridge_LookupClientAXPort` (`Sources/OmniBridge/OmniBridge_ClientResize.c`), ensure `mach_port_deallocate(mach_task_self(), bp)` is called immediately before returning on all code paths.
4. **Expand Parity Tests to Audit All of `Sources/`**:
   - Update `RestrictedSPIParityTests.testSourceCodeAudit_ZeroPublicAXInProductionPaths` to inspect `Sources/OmniBridge/` in addition to `Sources/OmniCore/`.
