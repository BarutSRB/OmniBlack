# Blueprint: 20-Iteration Parallel Test Determinism & Kernel Guard Stress Harness

**Author**: `teamwork_preview_explorer_m6_r3_3` (Stress Reproduction & Harness Specialist)  
**Date**: 2026-09-18  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_3/`  
**Project Root**: `/Users/barut/OmniBlack`  
**Target Milestone**: M6 R3 - Parallel Test Determinism & Kernel EXC_GUARD Elimination  

---

## 1. Executive Summary & Empirical Reproduction

### 1.1 Problem Statement
During parallel test execution (`swift test --parallel`), test worker processes intermittently terminate with exit code `1` (or signal `9` / `137`). This failure has been traced to Darwin kernel guard exceptions (`EXC_GUARD AST`) triggered when invalid or already-destroyed Mach port names are passed to `mach_port_mod_refs` or `mach_port_deallocate`.

### 1.2 Dual-Suite Empirical Reproduction
Using the targeted dual-suite filter identified by Challenger 1:
```bash
swift test --filter "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"
```
A 10-iteration stress run was executed on macOS (Darwin 23.x / Apple Silicon).

#### Empirical Telemetry Table:
| Iteration | Runner Exit Code | Detected Kernel EXC_GUARD | Target Port | Status |
|:---:|:---:|:---:|:---:|:---:|
| 1 | 0 | None | N/A | **PASS** |
| 2 | 1 | `type=0x1 flavor=0x200` | `0x2c0f` | **FAIL (SIGKILL)** |
| 3 | 1 | `type=0x1 flavor=0x200` | `0x3003` | **FAIL (SIGKILL)** |
| 4 | 1 | `type=0x1 flavor=0x200` | `0x3e03` | **FAIL (SIGKILL)** |
| 5 | 1 | `type=0x1 flavor=0x200` | `0x3903` | **FAIL (SIGKILL)** |
| 6 | 1 | `type=0x1 flavor=0x200` | `0x3e03` | **FAIL (SIGKILL)** |
| 7 | 1 | `type=0x1 flavor=0x200` | `0x3e0b` | **FAIL (SIGKILL)** |
| 8 | 1 | `type=0x1 flavor=0x200` | `0x3e03` | **FAIL (SIGKILL)** |
| 9 | 1 | `type=0x1 flavor=0x200` | `0x3c03` | **FAIL (SIGKILL)** |
| 10 | 1 | `type=0x1 flavor=0x200` | `0x3e03` | **FAIL (SIGKILL)** |

- **Pass Rate**: **1/10 (10.0%)**
- **Failure Rate**: **9/10 (90.0%)**
- **Root Failure Mechanism**: 100% of failed iterations aborted due to Darwin kernel `EXC_GUARD AST` `SIGKILL` (signal 9) inside `swiftpm-testing-helper`.

### 1.3 Full Suite Parallel Reproduction (`swift test --parallel`)
Execution of the full parallel test suite reproduced the exact same fault:
```text
✔ Test "Watchdog: Budget Exhaustion Triggers Immediate Zero-Delay Dock Fallback" passed after 0.160 seconds.
◇ Test "Watchdog: Full Supervisor Loop Survives Consecutive Crashes with Backoff Until Exit" started.
Note: Some test targets reported failures:
  - OmniCoreTests (Swift Testing)
```
Kernel log query (`/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "swiftpm-testing-helper"'`):
```text
2026-09-18 09:49:50.296279-0400  localhost kernel[0]: ERROR: [swiftpm-testing-helper:14399] EXC_GUARD AST: type=0x1 flavor=0x200 target=0x16343 code=0x2000020000016343 subcode=0x0
2026-09-18 09:49:50.296284-0400  localhost kernel[0]: [swiftpm-testing-helper: killed] exiting with signal 9, force exiting the process
```

---

## 2. Root Cause & Micro-Architectural Analysis

### 2.1 XNU Mach Port Guard Semantics
On macOS 14 Sonoma and macOS 15 Sequoia, Darwin enforces strict Mach port guard exceptions:
- **`type = 0x1`**: `GUARD_TYPE_MACH_PORT` (Mach port guard exception).
- **`flavor = 0x200 (512)`**: `kGUARD_EXC_INVALID_NAME` (an invalid Mach port name was passed to a port right modification routine).
- When user-space calls `mach_port_mod_refs()` or `mach_port_deallocate()` with a name that is not currently allocated in the caller's IPC table (`mach_task_self()`), XNU places an asynchronous system trap (AST) on the thread. Upon trap dispatch before returning to user space, the kernel terminates the process with uncatchable `SIGKILL` (signal 9).

### 2.2 Vulnerable Code Paths Identified

#### 1. Blind Deallocation in `OmniBridge_DeallocateReceivePort` (`Sources/OmniBridge/OmniBridge.c:1137-1140`)
```c
kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
    if (port == MACH_PORT_NULL) return KERN_SUCCESS;
    return mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
}
```
- **Defect**: It does not verify that `port != MACH_PORT_DEAD`. More critically, it does not query `mach_port_type()` to confirm the name exists and possesses `MACH_PORT_TYPE_RECEIVE`. If `port` has already been destroyed, closed, or recycled, calling `mach_port_mod_refs` triggers `kGUARD_EXC_INVALID_NAME` and immediate kernel `SIGKILL`.

#### 2. Stale Snapshot & Destructive Cascade in `OmniBridge_RecoverMachPort` (`Sources/OmniBridge/OmniBridge.c:1088-1127`)
```c
    mach_port_type_t ptype = 0;
    kern_return_t kr = mach_port_type(mach_task_self(), target, &ptype);
    ...
    // 1. Deallocate receive right if present
    if (ptype & MACH_PORT_TYPE_RECEIVE) {
        mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
    }

    // 2. Deallocate send right if present (exhaust all urefs)
    if (ptype & MACH_PORT_TYPE_SEND) {
        mach_port_urefs_t srefs = 0;
        if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, &srefs) == KERN_SUCCESS && srefs > 0) {
            mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, -((mach_port_delta_t)srefs));
        } else {
            mach_port_deallocate(mach_task_self(), target);
        }
    }
```
- **Defect**: When a port's receive right is deallocated in Step 1, the port object is destroyed in Mach IPC space, invalidating the name or turning it into a dead name. Step 2 then uses the stale `ptype` snapshot without re-querying `mach_port_type()`. If `mach_port_get_refs()` returns `KERN_INVALID_NAME`, execution falls into the `else` block:
  `mach_port_deallocate(mach_task_self(), target);`
  Calling `mach_port_deallocate` on an invalid name immediately triggers `kGUARD_EXC_INVALID_NAME` and kernel `SIGKILL`.

#### 3. Concurrent Cross-Suite Mach Service Contention
In `WatchdogSupervisorBackoffTests` (`testFullSupervisorLoopCrashExhaustionWithBackoff`) and `WatchdogSupervisorAdversarialTests` (`testEmpiricalCancellationLatencyDistribution`):
- Both suites create `WatchdogSupervisor` instances targeting `DOCK_SERVICE_NAME` (`com.apple.dock.server`).
- Both execute `armMachPortMonitoring()` -> `OmniBridge_ProbeMachService()` -> `bootstrap_look_up()`.
- Both execute `FailSafeRecovery.cleanBootstrapNamespace()` / `recoverMachPort()` in `handleTermination()`.
- Both allocate and deallocate ephemeral notification ports (`allocateNotificationPort()`).
- Because all Swift Testing suites in `OmniCoreTests` share a single process (`swiftpm-testing-helper`), they share a single Mach task IPC table (`mach_task_self()`). Concurrent multi-threaded port creation, probe lookup, and teardown create severe TOCTOU race conditions where one thread invalidates a port name right before another thread operates on it.

---

## 3. The 20-Iteration Parallel Test Stress Harness Architecture

### 3.1 Design Requirements
To establish that the codebase has achieved 100% determinism and that all Mach port guard exceptions are eliminated, the verification harness must meet the following criteria:
1. **Full 20-Iteration Loop**: Execute 20 consecutive iterations of `swift test --parallel`.
2. **Deterministic Bar**: 20/20 iterations must exit with status `0`, passing all 245 unit and integration tests across all 19 test suites.
3. **Kernel Guard Telemetry Verification**: Each iteration must query `/usr/bin/log show` with a high-precision start timestamp to verify that **zero** `EXC_GUARD AST` events occur on `swiftpm-testing-helper`, `xctest`, or any test helper process.
4. **Automated Breakdown & Reporting**: Collect per-iteration duration, exit code, suite count, test count, and kernel guard event logs.
5. **Fast Fail & Diagnostics**: If any iteration fails or any `EXC_GUARD AST` is observed, immediately capture the process PID, type, flavor, target port, and system log context for rapid diagnosis.

### 3.2 System Architecture Diagram
```text
+-----------------------------------------------------------------------------+
|               20-Iteration Stress Harness (stress_runner.py)                |
+-----------------------------------------------------------------------------+
                                       |
                   +-------------------+-------------------+
                   | For iteration i in 1..20              |
                   +-------------------+-------------------+
                                       |
               +-----------------------+-----------------------+
               | 1. Record Start Timestamp (ISO-8601)          |
               +-----------------------+-----------------------+
                                       |
               +-----------------------+-----------------------+
               | 2. Spawn Subprocess: `swift test --parallel`  |
               +-----------------------+-----------------------+
                                       |
               +-----------------------+-----------------------+
               | 3. Capture Exit Code, Duration, Test Summary  |
               +-----------------------+-----------------------+
                                       |
               +-----------------------+-----------------------+
               | 4. Query Darwin Kernel Log:                   |
               |    /usr/bin/log show --start <t>              |
               |    --predicate 'process == "kernel" &&        |
               |    eventMessage CONTAINS[c] "EXC_GUARD"'      |
               +-----------------------+-----------------------+
                                       |
               +-----------------------+-----------------------+
               | 5. Regex Parse for:                           |
               |    - EXC_GUARD AST events                     |
               |    - type=0x1 flavor=0x200                    |
               |    - target=0x<port>                          |
               |    - Signal 9 force exit                      |
               +-----------------------+-----------------------+
                                       |
                   +-------------------+-------------------+
                   | Evaluation: Exit Code == 0 AND        |
                   |             Kernel Guards == 0        |
                   +-------------------+-------------------+
                       /                               \
                     YES                                NO
                     /                                   \
             [Mark PASS]                           [Mark FAIL]
                     \                                   /
                   +-------------------+-------------------+
                   | Aggregate Results & Output Markdown   |
                   +-------------------+-------------------+
```

---

## 4. Production-Grade Stress Harness Script

Below is the complete, self-contained Python stress harness script that implements this architecture:

```python
#!/usr/bin/env python3
"""
OmniBlack 20-Iteration Parallel Test Determinism & Kernel EXC_GUARD Stress Harness
Empirically assesses parallel swift test determinism and inspects Darwin kernel
logs for EXC_GUARD AST (Mach port right / name violation) termination events.
"""

import argparse
import datetime
import os
import re
import subprocess
import sys
import time
from typing import Dict, List, Optional, Tuple

PROJECT_ROOT = "/Users/barut/OmniBlack"
DEFAULT_ITERATIONS = 20

# Darwin log query predicate for kernel guard events and test runner terminations
LOG_PREDICATE = (
    'process == "kernel" && ('
    'eventMessage CONTAINS[c] "EXC_GUARD" || '
    'eventMessage CONTAINS[c] "swiftpm-testing-helper"'
    ')'
)

GUARD_REGEX = re.compile(
    r"ERROR:\s+\[(?P<proc>[^:]+):(?P<pid>\d+)\]\s+EXC_GUARD\s+AST:\s+"
    r"type=(?P<type>0x[0-9a-fA-F]+)\s+flavor=(?P<flavor>0x[0-9a-fA-F]+)\s+"
    r"target=(?P<target>0x[0-9a-fA-F]+)\s+code=(?P<code>0x[0-9a-fA-F]+)\s+"
    r"subcode=(?P<subcode>0x[0-9a-fA-F]+)"
)

KILLED_REGEX = re.compile(
    r"\[(?P<proc>[^:]+):\s*killed\]\s+exiting with signal 9,\s+force exiting the process"
)

TEST_SUMMARY_REGEX = re.compile(
    r"✔ Test run with (?P<tests>\d+) tests in (?P<suites>\d+) suites passed"
)


class IterationResult:
    def __init__(self, iteration: int):
        self.iteration = iteration
        self.start_time: str = ""
        self.end_time: str = ""
        self.duration_seconds: float = 0.0
        self.exit_code: int = -1
        self.tests_passed: int = 0
        self.suites_passed: int = 0
        self.guard_events: List[Dict[str, str]] = []
        self.killed_events: List[str] = []
        self.error_tail: str = ""

    @property
    def passed(self) -> bool:
        return self.exit_code == 0 and len(self.guard_events) == 0


def query_kernel_guard_events(start_timestamp: str) -> Tuple[List[Dict[str, str]], List[str]]:
    """Queries Darwin system logs for kernel EXC_GUARD events occurring since start_timestamp."""
    cmd = [
        "/usr/bin/log", "show",
        "--start", start_timestamp,
        "--predicate", LOG_PREDICATE,
        "--style", "syslog"
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
        raw_log = proc.stdout
    except subprocess.TimeoutExpired:
        return [], ["log_show_timeout"]
    except Exception as e:
        return [], [f"log_show_error: {e}"]

    guard_events = []
    for match in GUARD_REGEX.finditer(raw_log):
        guard_events.append(match.groupdict())

    killed_events = []
    for match in KILLED_REGEX.finditer(raw_log):
        killed_events.append(match.group("proc"))

    return guard_events, killed_events


def run_iteration(
    iteration: int,
    filter_pattern: Optional[str] = None,
    cwd: str = PROJECT_ROOT
) -> IterationResult:
    result = IterationResult(iteration)
    
    # Record high-precision start timestamp (ISO-8601 format for `log show`)
    now = datetime.datetime.now()
    start_str = now.strftime("%Y-%m-%d %H:%M:%S")
    result.start_time = start_str

    cmd = ["swift", "test", "--parallel"]
    if filter_pattern:
        cmd.extend(["--filter", filter_pattern])

    t_start = time.perf_counter()
    try:
        proc = subprocess.run(
            cmd,
            cwd=cwd,
            capture_output=True,
            text=True,
            timeout=180
        )
        t_end = time.perf_counter()
        result.duration_seconds = t_end - t_start
        result.exit_code = proc.returncode

        # Parse test metrics from stdout
        match = TEST_SUMMARY_REGEX.search(proc.stdout)
        if match:
            result.tests_passed = int(match.group("tests"))
            result.suites_passed = int(match.group("suites"))
        else:
            result.error_tail = (proc.stdout[-500:] if proc.stdout else "") + (proc.stderr[-500:] if proc.stderr else "")

    except subprocess.TimeoutExpired:
        result.duration_seconds = time.perf_counter() - t_start
        result.exit_code = 124
        result.error_tail = "Process timed out after 180 seconds."
    except Exception as e:
        result.duration_seconds = time.perf_counter() - t_start
        result.exit_code = 127
        result.error_tail = str(e)

    # Allow brief window for kernel syslog buffer commit
    time.sleep(0.3)

    # Query kernel logs
    guard_events, killed_events = query_kernel_guard_events(start_str)
    result.guard_events = guard_events
    result.killed_events = killed_events

    return result


def main():
    parser = argparse.ArgumentParser(description="OmniBlack Parallel Test Stress Harness")
    parser.add_argument(
        "-n", "--iterations",
        type=int,
        default=DEFAULT_ITERATIONS,
        help=f"Number of test iterations to execute (default: {DEFAULT_ITERATIONS})"
    )
    parser.add_argument(
        "--filter",
        type=str,
        default=None,
        help="Optional test filter regex (e.g. targeted dual-suite)"
    )
    parser.add_argument(
        "--fail-fast",
        action="store_true",
        help="Stop loop immediately upon the first failure"
    )
    args = parser.parse_args()

    print("=" * 80)
    print(f"OMNIBLACK PARALLEL TEST DETERMINISM & KERNEL GUARD STRESS HARNESS")
    print(f"Iterations Target : {args.iterations}")
    print(f"Filter Pattern    : {args.filter if args.filter else '<Full Parallel Suite>'}")
    print(f"Working Directory : {PROJECT_ROOT}")
    print(f"Kernel Checking   : ACTIVE (EXC_GUARD AST & SIGKILL Detection)")
    print("=" * 80)

    results: List[IterationResult] = []
    total_passed = 0
    total_guards = 0

    for i in range(1, args.iterations + 1):
        print(f"\n[Iteration {i:02d}/{args.iterations:02d}] Starting...", flush=True)
        res = run_iteration(i, filter_pattern=args.filter)
        results.append(res)

        guard_count = len(res.guard_events)
        total_guards += guard_count

        status_str = "PASS" if res.passed else "FAIL"
        if res.passed:
            total_passed += 1
            print(
                f"  -> [{status_str}] Exit: {res.exit_code} | "
                f"Tests: {res.tests_passed} | Suites: {res.suites_passed} | "
                f"Duration: {res.duration_seconds:.2f}s | Kernel Guards: 0",
                flush=True
            )
        else:
            print(
                f"  -> [{status_str}] Exit: {res.exit_code} | "
                f"Duration: {res.duration_seconds:.2f}s | Kernel Guards: {guard_count}",
                flush=True
            )
            for g in res.guard_events:
                print(
                    f"     [EXC_GUARD AST] proc={g.get('proc')} pid={g.get('pid')} "
                    f"type={g.get('type')} flavor={g.get('flavor')} target={g.get('target')}",
                    flush=True
                )
            if res.killed_events:
                print(f"     [KERNEL SIGKILL] Force killed: {', '.join(res.killed_events)}", flush=True)
            if res.error_tail:
                print(f"     [OUTPUT SNIPPET]\n{res.error_tail.strip()}", flush=True)

            if args.fail_fast:
                print(f"\n[FAIL-FAST] Terminating stress run at iteration {i} due to failure.")
                break

    # Summary Report
    print("\n" + "=" * 80)
    print("STRESS HARNESS AGGREGATE SUMMARY")
    print("=" * 80)
    total_executed = len(results)
    pass_rate = (total_passed / total_executed * 100.0) if total_executed > 0 else 0.0
    durations = [r.duration_seconds for r in results]
    min_dur = min(durations) if durations else 0.0
    max_dur = max(durations) if durations else 0.0
    avg_dur = (sum(durations) / len(durations)) if durations else 0.0

    print(f"Total Iterations Executed : {total_executed} / {args.iterations}")
    print(f"Total Iterations Passed   : {total_passed} / {total_executed} ({pass_rate:.1f}%)")
    print(f"Total Kernel Guard Traps  : {total_guards}")
    print(f"Execution Duration Stats  : Min: {min_dur:.2f}s | Max: {max_dur:.2f}s | Avg: {avg_dur:.2f}s")
    print("-" * 80)

    if total_passed == args.iterations and total_guards == 0:
        print("VERDICT: PASS (100% Deterministic Parallel Test Integrity Verified)")
        sys.exit(0)
    else:
        print("VERDICT: FAIL (Parallel Test Suite Suffers Flakiness or Kernel Aborts)")
        sys.exit(1)


if __name__ == "__main__":
    main()
```

---

## 5. Remediation Specification for Implementation Agent

To eliminate the `EXC_GUARD AST` kernel aborts and enable 20/20 clean passes under this harness, the implementing agent must apply the following concrete code remediations:

### 5.1 Harden `OmniBridge_DeallocateReceivePort` (`Sources/OmniBridge/OmniBridge.c:1137`)
**Before**:
```c
kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
    if (port == MACH_PORT_NULL) return KERN_SUCCESS;
    return mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
}
```

**Proposed Remediation**:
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
*Rationale*: Pre-checking `mach_port_type()` guarantees that `mach_port_mod_refs()` is never called on an invalid name or a name lacking a receive right, preventing the Darwin kernel from emitting `kGUARD_EXC_INVALID_NAME` and `SIGKILL`.

### 5.2 Harden `OmniBridge_RecoverMachPort` (`Sources/OmniBridge/OmniBridge.c:1088-1127`)
**Before**:
The function queries `ptype` once, then sequentially tries to deallocate `RECEIVE`, `SEND`, `SEND_ONCE`, and `DEAD_NAME` rights. If the receive right deallocation invalidates the port name, subsequent steps invoke `mach_port_deallocate` or `mach_port_mod_refs` on an already-invalid name.

**Proposed Remediation**:
Re-query `mach_port_type(mach_task_self(), target, &ptype)` before each deallocation block. If `kr != KERN_SUCCESS`, immediately return `KERN_SUCCESS`:
```c
    // 1. Deallocate receive right if present
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) return KERN_SUCCESS;
    if (ptype & MACH_PORT_TYPE_RECEIVE) {
        mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
    }

    // 2. Deallocate send right if present
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) return KERN_SUCCESS;
    if (ptype & MACH_PORT_TYPE_SEND) {
        mach_port_urefs_t srefs = 0;
        if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, &srefs) == KERN_SUCCESS && srefs > 0) {
            mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, -((mach_port_delta_t)srefs));
        } else {
            mach_port_deallocate(mach_task_self(), target);
        }
    }

    // 3. Deallocate send-once right if present
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) return KERN_SUCCESS;
    if (ptype & MACH_PORT_TYPE_SEND_ONCE) {
        mach_port_urefs_t sorefs = 0;
        if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND_ONCE, &sorefs) == KERN_SUCCESS && sorefs > 0) {
            mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND_ONCE, -((mach_port_delta_t)sorefs));
        } else {
            mach_port_deallocate(mach_task_self(), target);
        }
    }

    // 4. Deallocate dead-name right if present
    kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) return KERN_SUCCESS;
    if (ptype & MACH_PORT_TYPE_DEAD_NAME) {
        mach_port_urefs_t drefs = 0;
        if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, &drefs) == KERN_SUCCESS && drefs > 0) {
            mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, -((mach_port_delta_t)drefs));
        } else {
            mach_port_deallocate(mach_task_self(), target);
        }
    }
```

### 5.3 Idempotent Port Cleanup in `WatchdogSupervisor.swift`
In `Sources/OmniCore/WatchdogSupervisor.swift`:
Ensure `disarmMachPortMonitoring()` is idempotent and synchronized with `handleTermination()`. When a notification port is deallocated, atomically zero the reference so that concurrent teardowns or loop exits do not attempt redundant deallocations.

---

## 6. Independent Verification & Acceptance Workflow

To verify resolution following remediation:

1. **Dual-Suite Stress Verification**:
   ```bash
   python3 -c '
   import subprocess
   for i in range(1, 21):
       p = subprocess.run(["swift", "test", "--filter", "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"], capture_output=True, text=True)
       print(f"Iteration {i}: exit {p.returncode}")
       assert p.returncode == 0, f"Failed at iteration {i}"
   print("ALL 20 DUAL-SUITE ITERATIONS PASSED!")
   '
   ```
   *Expected Result*: 20/20 exit 0.

2. **Full Parallel 20-Iteration Verification**:
   Run the harness defined in Section 4:
   ```bash
   python3 <path_to_stress_harness>/stress_runner.py -n 20
   ```
   *Expected Result*:
   - Total Iterations Executed: 20 / 20
   - Total Iterations Passed: 20 / 20 (100.0%)
   - Total Kernel Guard Traps: 0
   - VERDICT: PASS

3. **Kernel Log Sanity Check**:
   ```bash
   /usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 5m
   ```
   *Expected Result*: Zero entries referencing `swiftpm-testing-helper` or `xctest`.
