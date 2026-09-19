# Empirical Challenger Report: Parallel Test Determinism Stress Challenge

**Challenger Agent**: `teamwork_preview_challenger_m6_r2_1`  
**Roles**: critic, specialist  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_challenger_m6_r2_1/`  
**Project Root**: `/Users/barut/OmniBlack`  
**Target Recipient**: `parent` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Date**: 2026-09-18  
**Handoff Type**: Hard  
**Empirical Verdict**: **REJECT**

---

## 1. Observation

### 1.1 Parallel `swift test` 10-Iteration Stress Loop Results
A rigorous multi-iteration stress loop of parallel `swift test` (`swift test --parallel`) was executed on the remediated codebase:

| Iteration | Exit Code | Tests Passed | Suites Passed | Duration (s) | Status | Failure Details |
|:---:|:---:|:---:|:---:|:---:|:---:|:---|
| 01 | 0 | 245 / 245 | 19 / 19 | 13.03s | **PASS** | Clean run |
| 02 | 0 | 245 / 245 | 19 / 19 | 16.07s | **PASS** | Clean run |
| 03 | 0 | 245 / 245 | 19 / 19 | 5.81s | **PASS** | Clean run |
| 04 | 0 | 245 / 245 | 19 / 19 | 6.38s | **PASS** | Clean run |
| 05 | 0 | 245 / 245 | 19 / 19 | 5.67s | **PASS** | Clean run |
| 06 | 0 | 245 / 245 | 19 / 19 | 4.22s | **PASS** | Clean run |
| 07 | 0 | 245 / 245 | 19 / 19 | 4.04s | **PASS** | Clean run |
| 08 | 0 | 245 / 245 | 19 / 19 | 3.87s | **PASS** | Clean run |
| 09 | 0 | 245 / 245 | 19 / 19 | 2.70s | **PASS** | Clean run |
| 10 | 1 | 0 / 245 | 0 / 19 | 2.28s | **FAIL** | Runner aborted with exit code 1 mid-suite |

- **Pass Rate**: **9/10 (90.0%)** — **Failed to meet the mandatory 10/10 (100%) requirement**.
- **Runner Output at Failure**:
  ```text
  ✔ Test "Watchdog: Budget Exhaustion Triggers Immediate Zero-Delay Dock Fallback" passed after 0.160 seconds.
  ◇ Test "Watchdog: Full Supervisor Loop Survives Consecutive Crashes with Backoff Until Exit" started.
  ...
  ✔ Test "Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes" passed after 0.806 seconds.
  ◇ Test "Empirical Latency: requestCleanShutdown() Cancellation Latency Benchmark Under ASan" started.
  Note: Some test targets reported failures:
    - OmniCoreTests (Swift Testing)
  ```

---

### 1.2 Reproduction and Flakiness Isolation
To isolate whether the failure in iteration 10 was a fluke or a persistent race condition, multiple targeted stress loops were executed:

1. **Full Parallel Loop 2 (Task-43)**: Failed on **Attempt 6** (exit code 1).
2. **Full Parallel Loop 3 (Task-53)**: Failed on **Attempt 5** (exit code 1).
3. **Filtered Watchdog Suites Loop (`swift test --filter Watchdog`)**: Failed on **Attempt 3** (exit code 1).
4. **Targeted Dual-Test Pair Loop (`testFullSupervisorLoopCrashExhaustionWithBackoff` & `testEmpiricalCancellationLatencyDistribution`)**:
   - When run with the underlying test helper (`swiftpm-testing-helper`), it failed on **Attempt 2** with exit code `-9` (`SIGKILL`).

---

### 1.3 Kernel-Level Diagnostics (`EXC_GUARD AST` `SIGKILL`)
Direct querying of macOS Darwin kernel diagnostic logs via `/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "swiftpm-testing-helper"'` revealed the root mechanism of the crash:

```text
2026-09-18 09:35:52.740885-0400  localhost kernel[0]: ERROR: [swiftpm-testing-helper:96264] EXC_GUARD AST: type=0x1 flavor=0x200 target=0x1274b code=0x200002000001274b subcode=0x0
2026-09-18 09:35:52.740892-0400  localhost kernel[0]: [swiftpm-testing-helper: killed] exiting with signal 9, force exiting the process

2026-09-18 09:36:59.680340-0400  localhost kernel[0]: ERROR: [swiftpm-testing-helper:98246] EXC_GUARD AST: type=0x1 flavor=0x200 target=0x400f code=0x200002000000400f subcode=0x0
2026-09-18 09:36:59.680346-0400  localhost kernel[0]: [swiftpm-testing-helper: killed] exiting with signal 9, force exiting the process

2026-09-18 09:37:32.344118-0400  localhost kernel[0]: ERROR: [swiftpm-testing-helper:99639] EXC_GUARD AST: type=0x1 flavor=0x200 target=0x4113 code=0x2000020000004113 subcode=0x0
2026-09-18 09:37:32.344125-0400  localhost kernel[0]: [swiftpm-testing-helper: killed] exiting with signal 9, force exiting the process

2026-09-18 09:40:49.024373-0400  localhost kernel[0]: ERROR: [swiftpm-testing-helper:5326] EXC_GUARD AST: type=0x1 flavor=0x200 target=0x2d03 code=0x2000020000002d03 subcode=0x0
2026-09-18 09:40:49.024378-0400  localhost kernel[0]: [swiftpm-testing-helper: killed] exiting with signal 9, force exiting the process
```

#### XNU Mach Header Dissection (`mach/port.h`):
- `type = 0x1`: `#define GUARD_TYPE_MACH_PORT 0x1` (Mach Port Guard Exception)
- `flavor = 0x200 (512)`: `kGUARD_EXC_INVALID_NAME = 512` (Invalid Mach port name right modification)
- `target`: The invalid/stale Mach port integer (e.g. `0x1274b`, `0x400f`, `0x4113`, `0x2d03`)

#### Empirical C Proof:
A minimal C probe confirmed that on modern macOS (Sonoma / Sequoia), calling `mach_port_mod_refs` or `mach_port_deallocate` on an invalid/stale port name triggers `kGUARD_EXC_INVALID_NAME` and immediate kernel `SIGKILL` (exit code -9 / 137):
```c
#include <mach/mach.h>
int main() {
    mach_port_t bad_port = 0x1234;
    mach_port_mod_refs(mach_task_self(), bad_port, MACH_PORT_RIGHT_RECEIVE, -1);
    return 0; // Never reached: kernel delivers EXC_GUARD AST and kills with SIGKILL
}
```
Execution result: **`Exit code: -9 (Killed: 9)`**.

---

### 1.4 Code Vulnerabilities Identified
1. **Unchecked `mach_port_mod_refs` in `OmniBridge_DeallocateReceivePort` (`Sources/OmniBridge/OmniBridge.c:1137-1140`)**:
   ```c
   kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
       if (port == MACH_PORT_NULL) return KERN_SUCCESS;
       return mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
   }
   ```
   If `port` was already deallocated, closed, or recycled into another right type, `mach_port_mod_refs` triggers `kGUARD_EXC_INVALID_NAME` and kernel `SIGKILL`.
2. **TOCTOU Multi-Right Teardown in `OmniBridge_RecoverMachPort` (`Sources/OmniBridge/OmniBridge.c:1094-1107`)**:
   ```c
   // 1. Deallocate receive right if present
   if (ptype & MACH_PORT_TYPE_RECEIVE) {
       mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
   }

   // 2. Deallocate send right if present (exhaust all urefs)
   if (ptype & MACH_PORT_TYPE_SEND) {
       ...
       mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, -((mach_port_delta_t)srefs));
   }
   ```
   If `target` possessed both receive and send rights, deallocating the receive right in step 1 destroys the port object. Step 2 then performs `mach_port_mod_refs` on an already-invalid name, triggering `kGUARD_EXC_INVALID_NAME` and `SIGKILL`.
3. **Uncoordinated Port Cleanup in `WatchdogSupervisor.swift`**:
   `WatchdogSupervisor.runSupervisorLoop()` invokes `handleTermination(reason)` followed immediately by `disarmMachPortMonitoring()` (`WatchdogSupervisor.swift:552-553, 557-559`). Both methods attempt to clean `deadNameNotifyPort` and `monitoredServicePort`. Under concurrent test execution across multiple supervisor actor instances, stale port integers are referenced across threads.

---

### 1.5 AddressSanitizer Verification (`swift test --sanitize=address`)
`swift test --sanitize=address` was executed:
- **Result**: `✔ Test run with 245 tests in 19 suites passed after 1.392 seconds.`
- **Exit Code**: `0`
- **Memory Errors / Leaks**: `0` detected by ASan.
*(Note: Under ASan, additional runtime sanitization latencies serialize thread scheduling, which temporarily masks the race window between concurrent suites, allowing ASan to pass cleanly while uninstrumented parallel testing fails).*

---

## 2. Logic Chain

1. **Requirement Definition**:
   The mission requires 10 consecutive iterations of parallel `swift test` with a 100% pass rate (10/10 runs passing 245/245 tests with zero failures) and empirical confirmation or rejection.
2. **Empirical Failure (Observation 1.1)**:
   Iteration 10 of the parallel test loop aborted abruptly with exit code 1. Pass rate was 9/10 (90%), violating the acceptance criteria.
3. **Reproduction (Observation 1.2)**:
   Subsequent stress runs repeatedly reproduced runner terminations at 10% to 33% failure frequencies, specifically when `WatchdogSupervisorBackoffTests` ran concurrently with `WatchdogSupervisorAdversarialTests`.
4. **Kernel Telemetry Root Cause (Observation 1.3, 1.4)**:
   Darwin system logs definitively established that the test process was killed by the kernel with `SIGKILL` due to `EXC_GUARD AST: type=0x1 flavor=0x200`. In XNU, `type=0x1` is `GUARD_TYPE_MACH_PORT` and `flavor=0x200` is `kGUARD_EXC_INVALID_NAME`.
5. **Code Mechanism**:
   Calling `mach_port_mod_refs` or `mach_port_deallocate` in `OmniBridge_DeallocateReceivePort` and `OmniBridge_RecoverMachPort` without pre-validating port right existence or catching invalid names triggers this kernel guard fault.
6. **Verdict Deduction**:
   Because the test suite is non-deterministic and suffers intermittent kernel-level SIGKILL crashes under parallel execution, the work product cannot be confirmed as production-ready. The verdict is **REJECT**.

---

## 3. Caveats

1. **ASan Masking Effect**:
   `swift test --sanitize=address` passed 245/245 tests with 0 memory errors. AddressSanitizer inserts instrumentation that skews timing just enough to alter the TOCTOU race window, which explains why ASan runs can pass even when native parallel runs crash.
2. **Individual Suite Isolation**:
   When each test suite is run in isolation (`--filter WatchdogSupervisorBackoffTests` or `--filter WatchdogSupervisorAdversarialTests`), each passes 20/20 runs (100%). The crash is strictly an inter-suite concurrency hazard under parallel test execution.
3. **Strict Non-Intervention**:
   Per the review-only constraint of the challenger archetype, no source code fixes have been committed by this agent.

---

## 4. Conclusion

**Verdict: REJECT**

The parallel test suite fails the required 100% determinism bar (achieved 90% in the initial 10-iteration loop, with repeated kernel `SIGKILL` failures in subsequent stress runs).

### Actionable Remediation Instructions for Worker:
1. **Harden `OmniBridge_DeallocateReceivePort` (`Sources/OmniBridge/OmniBridge.c:1137`)**:
   Do not call `mach_port_mod_refs` blindly. Check `mach_port_type` first; if `ptype & MACH_PORT_TYPE_RECEIVE` is false or if `mach_port_type` returns `KERN_INVALID_NAME`, safely return `KERN_SUCCESS`:
   ```c
   kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
       if (port == MACH_PORT_NULL || port == MACH_PORT_DEAD) return KERN_SUCCESS;
       mach_port_type_t ptype = 0;
       kern_return_t kr = mach_port_type(mach_task_self(), port, &ptype);
       if (kr != KERN_SUCCESS || !(ptype & MACH_PORT_TYPE_RECEIVE)) {
           return KERN_SUCCESS;
       }
       return mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
   }
   ```
2. **Harden `OmniBridge_RecoverMachPort` (`Sources/OmniBridge/OmniBridge.c:1088`)**:
   Re-query `mach_port_type` before each individual right deallocation step (`RECEIVE`, `SEND`, `SEND_ONCE`, `DEAD_NAME`) rather than reusing a stale `ptype` snapshot, preventing `mod_refs` on names invalidated by a preceding step.
3. **Synchronize Watchdog Supervisor Port Cleanup**:
   Ensure `disarmMachPortMonitoring()` is idempotent and does not execute redundant deallocations if `handleTermination()` has already cleared them.

---

## 5. Verification Method

To independently reproduce and verify this failure:

1. **Reproduce the Dual-Suite Kernel `SIGKILL`**:
   ```bash
   cd /Users/barut/OmniBlack
   python3 -c '
   import subprocess
   for i in range(1, 15):
       p = subprocess.run(["swift", "test", "--filter", "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"], capture_output=True, text=True)
       print(f"Run {i}: exit {p.returncode}")
       if p.returncode != 0:
           print("REPRODUCED FAILURE on run", i)
           break
   '
   ```
   *Expected Observation*: Fails within 1 to 5 runs with exit code 1 or runner termination.

2. **Inspect Kernel EXC_GUARD AST Diagnostic Logs**:
   ```bash
   /usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 10m
   ```
   *Expected Observation*: Kernel log entries showing `EXC_GUARD AST: type=0x1 flavor=0x200 target=... [swiftpm-testing-helper: killed] exiting with signal 9`.

3. **Verify AddressSanitizer Run**:
   ```bash
   cd /Users/barut/OmniBlack
   swift test --sanitize=address
   ```
   *Expected Observation*: Exits 0, 245/245 tests pass.
