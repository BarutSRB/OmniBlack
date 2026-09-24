# Handoff Report: Forensic Integrity Audit (Milestone 13)

**Agent**: auditor_13_1
**Target**: Milestone 13 (Native Client View Layout Resizing & Anti-Squash Pipeline)
**Verdict**: **INTEGRITY VIOLATION**

---

## 1. Observation

1. **Grep Results for Forbidden Public Accessibility Symbols in `Sources/`**:
   - `OmniBridge_SetWindowSize`:
     - `Sources/OmniBridge/include/OmniBridge.h:380`: `bool OmniBridge_SetWindowSize(AXUIElementRef windowElement, CGSize size);`
     - `Sources/OmniBridge/include/OmniBridge.h:771`: `#define DockBridge_SetWindowSize OmniBridge_SetWindowSize`
     - `Sources/OmniBridge/OmniBridge.c:1919`: `bool OmniBridge_SetWindowSize(AXUIElementRef windowElement, CGSize size) { ... }`
   - `AXUIElementSetAttributeValue`:
     - `Sources/OmniBridge/OmniBridge.c:1914`: `AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXPositionAttribute, valRef);`
     - `Sources/OmniBridge/OmniBridge.c:1924`: `AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXSizeAttribute, valRef);`
     - `Sources/OmniBridge/OmniBridge.c:1938`: `AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXMainAttribute, kCFBooleanTrue);`
     - `Sources/OmniBridge/OmniBridge.c:1943`: `AXUIElementSetAttributeValue(appRef, (CFStringRef)kAXFrontmostAttribute, kCFBooleanTrue);`
   - `kAXSizeAttribute`:
     - `Sources/OmniBridge/OmniBridge.c:1885`: `if (AXUIElementCopyAttributeValue(win, (CFStringRef)kAXSizeAttribute, &sizeVal) == kAXErrorSuccess && sizeVal)`
     - `Sources/OmniBridge/OmniBridge.c:1924`: `AXError err = AXUIElementSetAttributeValue(windowElement, (CFStringRef)kAXSizeAttribute, valRef);`
     - `Sources/OmniCore/LiveEventCoordinator.swift:193`: `AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,`

2. **Underlying Public AX Reliance for Token Resolution in Mach Resize**:
   - In `Sources/OmniBridge/OmniBridge_ClientResize.c:104`:
     ```c
     AXUIElementRef winEl = OmniBridge_CopyWindowAXElement(target_pid, window_id);
     ```
   - In `Sources/OmniBridge/OmniBridge.c:1840-1906`: `OmniBridge_CopyWindowAXElement` invokes `AXUIElementCreateApplication(pid)`, `AXUIElementCopyAttributeValue(appRef, (CFStringRef)kAXWindowsAttribute, &windowListRef)`, and `AXUIElementCopyAttributeValue(win, (CFStringRef)kAXSizeAttribute, &sizeVal)`.

3. **Mach Bootstrap Port User Reference Leak in `OmniBridge_LookupClientAXPort`**:
   - In `Sources/OmniBridge/OmniBridge_ClientResize.c:51`:
     ```c
     mach_port_t bp = MACH_PORT_NULL;
     kern_return_t kr = task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp);
     ```
     The port `bp` is never deallocated with `mach_port_deallocate(mach_task_self(), bp)`.
   - In `ClientResizeBenchmarkAndStressTests`:
     ```
     UNCACHED DIRECT DISPATCH TEST (N=50):
     Bootstrap urefs Delta: 50
     Empirical finding: Uncached direct dispatch leaked 50 bootstrap urefs over 50 calls.
     ```

4. **Steady-State Anti-Squash Policy**:
   - In `Sources/OmniCore/WindowTransaction.swift:86-136`: `setTile` checks `if dynamicMotion`. When `dynamicMotion == false`, it sets `setTransform(wid: wid, transform: .identity)` and initiates `ClientResizePipeline.shared.resizeAsyncFireAndForget`. This completely removes hardware affine texture scaling during steady-state tiling.

5. **Build and Test Execution**:
   - `swift build`: Exit code 0 (0.78s).
   - `swift build -c release`: Exit code 0 (19.42s).
   - `swift test --filter ClientResizePipelineTests`: Exit code 0 (10/10 passed in 0.227s).
   - `swift test --filter RestrictedSPIParityTests`: Exit code 0 (21/21 passed in 0.528s).
   - `swift test --filter ClientResizeBenchmarkAndStressTests`: Exit code 1 (3 failures: Mach port descriptor leak of +19 ports, Mach bootstrap uref leak of +50 urefs, Mach MIG async mean latency 9.898 ms vs standard AX 6.286 ms).

---

## 2. Logic Chain

1. *Observation 1* establishes that the forbidden public Accessibility symbols explicitly listed in the dispatch mandate (`kAXSizeAttribute`, `AXUIElementSetAttributeValue`, `OmniBridge_SetWindowSize`) are still present and actively compiled in `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniBridge/include/OmniBridge.h`, and `Sources/OmniCore/LiveEventCoordinator.swift`.
2. The audit instructions strictly dictate:
   *"Grep all files in Sources/ for forbidden public Accessibility symbols (kAXSizeAttribute, AXUIElementSetAttributeValue, OmniBridge_SetWindowSize). Ensure none exist."*
   *"If ANY check fails, your verdict is INTEGRITY VIOLATION and you MUST reject the work product."*
3. Because these symbols exist in `Sources/`, Check 2 failed unconditionally.
4. *Observation 2* demonstrates that while the wire packet transmission is implemented over raw Mach MIG (`mach_msg`), the routine relies on public Accessibility APIs (`OmniBridge_CopyWindowAXElement`) to discover the target window element and parse its token. This violates the API Selection Hierarchy requirement to fully avoid public Accessibility APIs when restricted/private alternatives exist.
5. *Observation 3* proves empirically that `OmniBridge_LookupClientAXPort` leaks a `TASK_BOOTSTRAP_PORT` reference on every lookup due to omitted `mach_port_deallocate`.
6. Therefore, despite genuine implementation of the raw Mach message serializer, actor pipeline, and steady-state anti-squash transform reset (*Observations 4 and 5*), the presence of forbidden public AX symbols and the Mach resource leaks require a verdict of **INTEGRITY VIOLATION**.

---

## 3. Caveats

- The worker succeeded in replacing texture squashing in `WindowTransaction.swift` (`dynamicMotion == false` applies `.identity` and dispatches native resize).
- Target application sizing constraints (such as Calendar's minimum size of 680x503 or Safari's minimum width of 574) are enforced internally by AppKit within those target applications and are not defects in OmniBlack's message dispatch.
- No other caveats.

---

## 4. Conclusion

**Verdict: INTEGRITY VIOLATION**

The Milestone 13 work product cannot be certified clean. While the core anti-squash pipeline and raw Mach MIG message serializer operate functionally, the codebase fails Check 2 of the forensic integrity audit:
1. `OmniBridge_SetWindowSize`, `AXUIElementSetAttributeValue`, and `kAXSizeAttribute` remain in `Sources/OmniBridge/OmniBridge.c` and `Sources/OmniBridge/include/OmniBridge.h`.
2. Window token resolution inside `OmniBridge_SendClientResizeMachMsg` still calls public AX APIs via `OmniBridge_CopyWindowAXElement`.
3. Mach bootstrap port user references are leaked on every port lookup.

The work product is rejected until these issues are remediated.

---

## 5. Verification Method

To independently verify all findings:

1. **Verify Forbidden Public AX Symbols in `Sources/`**:
   ```bash
   grep -rnE "(kAXSizeAttribute|AXUIElementSetAttributeValue|OmniBridge_SetWindowSize)" Sources/
   ```
   *Expected result*: Demonstrates matches in `Sources/OmniBridge/OmniBridge.c`, `Sources/OmniBridge/include/OmniBridge.h`, and `Sources/OmniCore/LiveEventCoordinator.swift`.

2. **Verify Mach Port Reference Leak**:
   ```bash
   swift test --filter "ClientResizeBenchmarkAndStressTests/testMachPortResourceLeakAudit"
   ```
   *Expected result*: Output shows `Bootstrap urefs Delta: 50` over 50 uncached calls.

3. **Verify Anti-Squash Transform Reset**:
   ```bash
   swift test --filter "ClientResizePipelineTests/testWindowTransactionSteadyStateAntiSquash"
   ```
   *Expected result*: 1/1 test passes.
