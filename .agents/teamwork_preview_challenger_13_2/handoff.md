# Handoff Report: Empirical Challenge & Performance Stress Audit of Client View Layout Resizing Pipeline

## Verdict: REQUEST_CHANGES

---

## 1. Observation
1. **Raw Mach MIG Routine 860005 vs Standard AX Benchmark Telemetry**:
   - Running live on `System Settings` (PID: 36592, WID: 1787, initial bounds: 740.0 x 1050.0) over N=50 iterations:
     - **Mach MIG Fast-Path (Direct Token `0x2a`)**: Min: `0.001 ms`, Mean: `0.112 ms`, Median: `0.005 ms`, p95: `0.023 ms`, Throughput: `8,829.2 ops/sec`.
     - **Standard AX (Pre-cached `AXUIElementRef`)**: Min: `3.322 ms`, Mean: `5.562 ms`, Median: `5.351 ms`, p95: `7.936 ms`, Throughput: `179.7 ops/sec`.
     - **Standard AX (Uncached Lookup per call)**: Min: `5.998 ms`, Mean: `9.765 ms`, Median: `8.244 ms`, p95: `14.416 ms`, Throughput: `102.3 ops/sec`.
     - **Mach MIG Sync (Dynamic Lookup via AX)**: Min: `6.435 ms`, Mean: `10.803 ms`, Median: `12.346 ms`, p95: `15.207 ms`, Throughput: `92.5 ops/sec`.
     - **Mach MIG Async (Dynamic Lookup via AX)**: Min: `5.599 ms`, Mean: `11.060 ms`, Median: `11.455 ms`, p95: `16.317 ms`, Throughput: `90.4 ops/sec`.

2. **Mach Bootstrap Port Send Right Leak in `OmniBridge_ClientResize.c`**:
   - Location: `Sources/OmniBridge/OmniBridge_ClientResize.c:44-74`
   - Verbatim code:
     ```c
     kern_return_t OmniBridge_LookupClientAXPort(pid_t target_pid, mach_port_t *out_port) {
         if (target_pid <= 0 || !out_port) {
             return KERN_INVALID_ARGUMENT;
         }
         *out_port = MACH_PORT_NULL;

         mach_port_t bp = MACH_PORT_NULL;
         kern_return_t kr = task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp);
         if (kr != KERN_SUCCESS || bp == MACH_PORT_NULL) {
             return (kr != KERN_SUCCESS) ? kr : KERN_FAILURE;
         }
         ...
         // Function returns without deallocating bp!
     }
     ```
   - In `testAdversarial_MachPortLeakAndUrefAudit`:
     - 50 calls to uncached `resizeClientWindowDirect` resulted in a bootstrap port user reference delta of **+50 urefs** (1:1 leak ratio per call).

3. **Port Cache Bypass in `ClientResizePipeline.resizeAsyncFireAndForget`**:
   - Location: `Sources/OmniCore/ClientResizePipeline.swift:224-239`
   - Verbatim code:
     ```swift
     public nonisolated func resizeAsyncFireAndForget(
         pid: pid_t,
         windowID: UInt32,
         targetSize: CGSize
     ) {
         guard pid > 0, targetSize.width > 0, targetSize.height > 0 else { return }
         Task {
             _ = resizeClientWindowDirect(
                 pid: pid, // Dispatches with port: MACH_PORT_NULL!
                 windowID: windowID,
                 width: targetSize.width,
                 height: targetSize.height,
                 timeoutMs: 0
             )
         }
     }
     ```
   - `resizeAsyncFireAndForget` passes `port: MACH_PORT_NULL`, completely bypassing `ClientResizePipeline`'s internal actor port cache (`portCache`) and forcing an uncached lookup on every steady-state layout commit in `WindowTransaction.swift:145`.

4. **Concurrent Multi-Window Batch Resize Telemetry (`resizeBatch`)**:
   - Burst dispatch of 20 concurrent requests across live application windows completed in **2.53 ms - 4.68 ms**.
   - Concurrent cooperative scheduling probe recorded a max heartbeat gap of **14.54 ms** (target: < 200 ms), confirming zero thread pool starvation and non-blocking caller execution.
   - Repeated burst executions demonstrated steady-state leak freedom: `Delta: 0` Mach port descriptors.

5. **High-Rate Sequential Resize Stress Telemetry (N=100)**:
   - 100 rapid sequential resize events executed in **0.92 seconds** (109.2 ops/sec).
   - Zero crashes, zero deadlocks, zero hangs under error injection (invalid PIDs, invalid window IDs).
   - Active Mach port count before: 90, after: 90 (`Delta: 0`).

---

## 2. Logic Chain
1. *Observation 1* establishes that the raw Mach MIG Routine 860005 fast-path executes in **0.112 ms** at **8,829 ops/sec**, providing a **50x speedup** over cached Accessibility API calls and an **87x speedup** over uncached Accessibility calls.
2. *Observation 1* also demonstrates that when `window_id > 0`, `OmniBridge_SendClientResizeMachMsg` executes `OmniBridge_CopyWindowAXElement` on every invocation, enumerating the application's window list via public AX APIs solely to read token `{ 0x2a, 0, 0, 0, 0, 0, 0, 0 }`. This introduces a 10 ms penalty, making dynamic Mach MIG dispatch slower than pre-cached standard AX.
3. *Observation 2* directly proves that `OmniBridge_LookupClientAXPort` acquires a send right to `TASK_BOOTSTRAP_PORT` via `task_get_special_port()` without releasing it via `mach_port_deallocate(mach_task_self(), bp)`. Every uncached lookup leaks exactly 1 user reference right.
4. *Observation 3* demonstrates that `ClientResizePipeline.shared.resizeAsyncFireAndForget` bypasses the actor's port cache by calling `resizeClientWindowDirect` with `MACH_PORT_NULL`. Combined with *Observation 2*, every steady-state window tiling commit in `WindowTransaction.setTile` leaks a bootstrap port send right. After 65,535 layout commits, `MACH_PORT_UREFS_MAX` is exceeded, producing `KERN_UREFS_OVERFLOW` and disabling all Mach bootstrap lookups in the process.
5. *Observation 4* and *Observation 5* verify that concurrent batch execution and high-rate sequential execution are fast, non-blocking, and stable, with zero thread starvation.

---

## 3. Caveats
- Host GUI applications must have active WindowServer connections and be responsive to Mach IPC events.
- On multi-threaded concurrent burst tests, initial TaskGroup and MIG reply port initialization temporarily increases port count by ~12-16 ports as Darwin allocates per-thread reply ports; once initialized, steady-state burst operations exhibit zero port leaks.
- No other caveats.

---

## 4. Conclusion
The grouped/atomic multi-window resize pipeline is structurally sound, high-performing, and non-blocking, but contains two critical implementation defects that require remediation:
1. **Critical Resource Leak**: `OmniBridge_LookupClientAXPort` leaks a send right to `TASK_BOOTSTRAP_PORT` on every uncached call, aggravated by `resizeAsyncFireAndForget` bypassing the port cache.
2. **Sub-optimal Path**: Unconditional invocation of `OmniBridge_CopyWindowAXElement` in `OmniBridge_SendClientResizeMachMsg` degrades Mach MIG performance from 0.112 ms to 10.8 ms by re-enumerating AX windows on every call.

**Verdict: REQUEST_CHANGES**

### Actionable Remediation Steps:
1. In `Sources/OmniBridge/OmniBridge_ClientResize.c`:
   - Deallocate `bp` with `mach_port_deallocate(mach_task_self(), bp)` before all returns in `OmniBridge_LookupClientAXPort`, or use the global `bootstrap_port` symbol directly.
   - Avoid invoking `OmniBridge_CopyWindowAXElement` when the window token is already known or use default Cocoa token `0x2a` to achieve true 0.112 ms fast-path performance without invoking public AX APIs.
2. In `Sources/OmniCore/ClientResizePipeline.swift`:
   - In `resizeAsyncFireAndForget`, resolve the cached port asynchronously (`Task { let port = await self.portForPID(pid) ... }`) so fire-and-forget dispatches leverage the port cache.

---

## 5. Verification Method
To independently verify the benchmark results, stress stability, and leak findings:
1. Run the comprehensive benchmark and stress test suite:
   ```bash
   swift test --filter ClientResizeBenchmarkAndStressTests
   ```
   *Expected outcome*:
   - Benchmark table reports 0.112 ms mean latency for fast-path Mach MIG vs 5.56 ms for standard AX.
   - Batch stress test completes 20 concurrent requests in < 10 ms with < 50 ms max heartbeat gap.
   - 100 sequential events complete in < 1.5 seconds with Delta = 0 port leaks.
   - Adversarial audit empirically confirms the 1:1 bootstrap uref leak on uncached dispatches.
2. Inspect the detailed report:
   ```bash
   cat /Users/barut/OmniBlack/.agents/teamwork_preview_challenger_13_2/stress_report.md
   ```
