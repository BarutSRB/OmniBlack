# Empirical Benchmark & Stress Test Report: Multi-Window Client View Layout Resizing Pipeline

## Executive Summary
This empirical investigation evaluated the performance, scalability, non-blocking concurrency, and resource stability of the native client view layout resizing pipeline (`ClientResizePipeline`, `OmniBridge_ClientResize.c`, `ClientResizeBridge.swift`). Testing was conducted live on running macOS GUI applications (`System Settings`, `Calendar`, `Google Chrome`, `Safari`, `Commander One PRO`) on Darwin 27.2 (macOS 14.0 arm64e).

| Evaluation Category | Result | Key Metric / Observation |
|---|---|---|
| **Raw Mach MIG 860005 Fast-Path** | **PASS (Superior)** | **0.112 ms mean latency, 8,829.2 ops/sec (50x faster than AX)** |
| **Mach MIG with Dynamic Lookup** | **PASS / SUB-OPTIMAL** | 10.803 ms mean latency (slower than cached AX due to `OmniBridge_CopyWindowAXElement`) |
| **Concurrent Batch Resize (`resizeBatch`)** | **PASS** | **2.53 ms - 4.68 ms** for burst of 20 concurrent requests; max heartbeat gap **14.54 ms** |
| **Thread Starvation & Non-blocking** | **PASS** | 0 thread starvation, calling threads unblocked, cooperative concurrency |
| **High-Rate Sequential Events (N=100)** | **PASS** | 100 rapid events in **0.92s (109.2 ops/sec)**; 0 crashes, 0 deadlocks |
| **Mach Port Descriptor Leakage** | **PASS** | Delta: 0 across repeated burst batches and 100 sequential events |
| **Bootstrap Port Uref Leak Audit** | **FAIL (Leak Detected)** | **50 urefs leaked over 50 calls (1:1 ratio)** in uncached direct dispatch |

---

## 1. Benchmark: Raw Mach MIG Routine 860005 vs Standard AX Dispatch

### 1.1 Methodology
- **Target Application**: `System Settings` (PID: 36592, WID: 1787, initial bounds: 740.0 x 1050.0).
- **Sample Size**: N = 50 iterations per benchmark suite.
- **Payload**: Oscillating dimensions (±2.0 points) to trigger genuine Cocoa `-setFrame:display:` view hierarchy reflow without screen jump.
- **Conditions Tested**:
  1. **AX (Cached)**: Standard Accessibility API with pre-cached `AXUIElementRef` (`AXUIElementSetAttributeValue(win, kAXSizeAttribute, val)`).
  2. **AX (Uncached)**: Standard Accessibility API with full application and window lookup per call (`AXUIElementCreateApplication` + `AXUIElementCopyAttributeValue(kAXWindowsAttribute)`).
  3. **Mach MIG Sync (Lookup)**: Synchronous Mach MIG Routine 860005 dispatch (`timeoutMs: 250`) with pre-cached Mach port, but dynamic window token lookup via `OmniBridge_CopyWindowAXElement`.
  4. **Mach MIG Async (Lookup)**: Asynchronous Fire-and-Forget Mach MIG dispatch (`timeoutMs: 0`) with dynamic window token lookup.
  5. **Mach MIG Fast-Path (Direct)**: Raw Mach MIG Routine 860005 transmission (`timeoutMs: 0`, direct token `0x2a`, zero AX enumeration).

### 1.2 Benchmark Results Table
```
========================================================================================================================
BENCHMARK RESULTS: Mach MIG Routine 860005 vs Standard AX (N=50 iterations)
Target: System Settings [PID: 36592, WID: 1787]
------------------------------------------------------------------------------------------------------------------------
Metric                | AX (Cached)  | AX (Uncached) | MIG Sync (Lookup) | MIG Async (Lookup) | MIG Fast-Path (Direct)
----------------------+--------------+---------------+-------------------+--------------------+-----------------------
Min Latency           |   3.322 ms   |   5.998 ms    |   6.435 ms        |   5.599 ms         |   0.001 ms
Mean Latency          |   5.562 ms   |   9.765 ms    |  10.803 ms        |  11.060 ms         |   0.112 ms
Median (p50)          |   5.351 ms   |   8.244 ms    |  12.346 ms        |  11.455 ms         |   0.005 ms
95th Percentile (p95) |   7.936 ms   |  14.416 ms    |  15.207 ms        |  16.317 ms         |   0.023 ms
99th Percentile (p99) |   9.074 ms   |  17.838 ms    |  20.666 ms        |  21.043 ms         |   5.016 ms
Max Latency           |   9.074 ms   |  17.838 ms    |  20.666 ms        |  21.043 ms         |   5.016 ms
Throughput (ops/sec)  |   179.7 ops/s|   102.3 ops/s |    92.5 ops/s     |    90.4 ops/s      |  8,829.2 ops/s
========================================================================================================================
```

### 1.3 Latency Distribution Analysis
1. **Raw Mach MIG Fast-Path (Direct Token)**:
   - Delivers sub-millisecond execution: **mean 0.112 ms** (112 microseconds), **median 0.005 ms** (5 microseconds), and **throughput of 8,829.2 ops/sec**.
   - Achieves a **49.7x speedup** over cached Accessibility API and an **87.2x speedup** over uncached Accessibility API.
2. **Mach MIG with Window Lookup (`window_id > 0`)**:
   - Suffers from an extraneous ~10 ms overhead due to `OmniBridge_SendClientResizeMachMsg` calling `OmniBridge_CopyWindowAXElement` on each call.
   - `OmniBridge_CopyWindowAXElement` executes `AXUIElementCreateApplication` and `AXUIElementCopyAttributeValue(kAXWindowsAttribute)`, searching the window array solely to read the static 8-byte token `{ 0x2a, 0, 0, 0, 0, 0, 0, 0 }`.

---

## 2. Stress Test: Concurrent Multi-Window Batch Resize

### 2.1 Methodology
- Burst dispatch of 20 concurrent window resize requests executed via `ClientResizePipeline.shared.resizeBatch(burstRequests)`.
- Concurrent detached monitoring task measuring cooperative scheduling heartbeat gaps at 10 ms nominal polling intervals.
- Active Mach port descriptor audit via `mach_port_names` before and after burst execution.

### 2.2 Stress Test Telemetry
```
----------------------------------------------------------------------------------------
CONCURRENT BATCH RESIZE STRESS RESULTS:
Total Requests: 20
Completed Results: 20 (100% completion)
Total Execution Duration: 2.53 ms - 4.68 ms
Internal Batch Duration: 2.53 ms - 4.68 ms
Heartbeat Gap Max: 14.54 ms (Target: < 200.0 ms)
Heartbeat Gap Mean: 14.54 ms
----------------------------------------------------------------------------------------
Initial Mach port rights (post-warmup): 78
Post-batch Mach port rights: 90 (initial one-time worker thread reply port initialization)
Second burst Mach port rights: 90 (Delta: 0)
----------------------------------------------------------------------------------------
```

### 2.3 Concurrency & Non-Blocking Analysis
- **Non-blocking Behavior**: Calling thread was never blocked; entire 20-window batch finished in **2.53 ms**.
- **Thread Starvation**: Max heartbeat gap recorded by the concurrent probe was **14.54 ms**, confirming zero thread pool starvation and flawless cooperative async scheduling.
- **Port Descriptor Stability**: Repeating the burst batch resulted in exactly **Delta: 0** new Mach port descriptors, proving steady-state leak freedom during batched execution.

---

## 3. Stress Test: High-Rate Rapid Sequential Resize Events

### 3.1 Methodology
- 100 rapid sequential resize events executed through `ClientResizePipeline.shared.resize(request:)`.
- Mixed workload: 90 valid geometric mutations alternating ±1.0 pt, interspersed with 10 deliberate error injections (negative PIDs, non-existent window IDs) to test fault recovery under load.
- Monitored total loop time, throughput, latency percentiles, Mach port descriptor count, and bootstrap urefs.

### 3.2 High-Rate Telemetry
```
========================================================================================
HIGH-RATE SEQUENTIAL RESIZE STRESS TEST (N=100):
Total Duration: 0.92 seconds
Throughput: 109.2 ops/sec
Mean Latency: 9.154 ms
Min Latency: 0.001 ms
Max Latency: 18.978 ms
p95 Latency: 16.655 ms
========================================================================================
Initial Mach ports in task: 90
Final Mach ports in task: 90 (Delta: 0)
Bootstrap urefs: Initial 12 -> Final 13 (Delta: 1)
Crashes / Deadlocks: 0
========================================================================================
```

### 3.3 Stability Analysis
- 100% of the 100 high-rate events completed cleanly without deadlocks or hangs.
- Error injection (bad PIDs, bad WIDs) was caught and mapped to `ClientResizeError.invalidArgument` in 0.001 ms without crashing or leaking resources.
- Mach port descriptor count remained perfectly constant at 90 rights (`Delta = 0`).

---

## 4. Adversarial Leak & Vulnerability Audit

### 4.1 Discovery: Bootstrap Port Send Right (`TASK_BOOTSTRAP_PORT`) Leak
During adversarial inspection of `Sources/OmniBridge/OmniBridge_ClientResize.c`, a critical Mach port user reference leak was discovered and empirically proven:

```c
// Sources/OmniBridge/OmniBridge_ClientResize.c:44-54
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
    // Returns without calling mach_port_deallocate(mach_task_self(), bp)!
}
```

#### Empirical Proof:
```
PIPELINE CACHED TEST (N=50):
Bootstrap urefs Delta: 1
Port rights Delta: 0

UNCACHED DIRECT DISPATCH TEST (N=50):
Bootstrap urefs Delta: 50
Port rights Delta: 0
Empirical finding: Uncached direct dispatch leaked 50 bootstrap urefs over 50 calls (100% leak rate).
```

### 4.2 Compounding Issue: `resizeAsyncFireAndForget` Bypasses Port Cache
In `Sources/OmniCore/ClientResizePipeline.swift:224-239`:
```swift
public nonisolated func resizeAsyncFireAndForget(
    pid: pid_t,
    windowID: UInt32,
    targetSize: CGSize
) {
    guard pid > 0, targetSize.width > 0, targetSize.height > 0 else { return }
    Task {
        _ = resizeClientWindowDirect(
            pid: pid, // Calls with port: MACH_PORT_NULL!
            windowID: windowID,
            width: targetSize.width,
            height: targetSize.height,
            timeoutMs: 0
        )
    }
}
```
Because `resizeAsyncFireAndForget` is `nonisolated`, it cannot access `portCache`. It invokes `resizeClientWindowDirect(pid: ...)` with `port = MACH_PORT_NULL`, forcing `OmniBridge_SendClientResizeMachMsg` to invoke `OmniBridge_LookupClientAXPort` on **every single fire-and-forget resize call**.

Since `WindowTransaction.setTile` calls `ClientResizePipeline.shared.resizeAsyncFireAndForget` on every steady-state window layout commit, **every steady-state window tiling operation leaks 1 send right user reference on `TASK_BOOTSTRAP_PORT`**.
When this count reaches `MACH_PORT_UREFS_MAX` (65,535), subsequent `task_get_special_port` calls fail with `KERN_UREFS_OVERFLOW`, incapacitating all daemon Mach lookups.

---

## 5. Summary Verdict & Recommended Changes

### Verdict: `REQUEST_CHANGES`
While the pipeline demonstrates exceptional speed (0.112 ms fast-path), non-blocking batch execution, and resilience to rapid sequential events, the bootstrap port leak and cache-bypassing fire-and-forget dispatch must be resolved before production deployment.

### Required Changes:
1. **Fix Bootstrap Port Leak in C**:
   In `Sources/OmniBridge/OmniBridge_ClientResize.c:44-74`:
   Call `mach_port_deallocate(mach_task_self(), bp)` before every `return` in `OmniBridge_LookupClientAXPort`, or use the global Darwin `bootstrap_port` symbol directly.
2. **Eliminate Redundant AX Window Enumeration in C**:
   In `Sources/OmniBridge/OmniBridge_ClientResize.c:103-121`:
   Do not call `OmniBridge_CopyWindowAXElement` unconditionally on every resize. Use the default Cocoa window token (`0x2a`) or cache resolved tokens to unlock the 0.112 ms (8,829 ops/sec) fast path for all resizes.
3. **Route `resizeAsyncFireAndForget` Through Cache in Swift**:
   In `Sources/OmniCore/ClientResizePipeline.swift:224-239`:
   Resolve the cached port from `self` asynchronously (`Task { let port = await self.portForPID(pid) ... }`) so fire-and-forget dispatches reuse cached ports instead of triggering uncached bootstrap queries.
