# Handoff Report: Watchdog Port Lifecycle Coordination

**Agent**: `teamwork_preview_explorer_m6_r3_2`  
**Role**: Watchdog Port Coordination Specialist  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_2/`  
**Target Recipient**: `parent` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Date**: 2026-09-18  
**Handoff Type**: Hard  

---

## 1. Observation

### 1.1 Parallel Test Crash Reproduction
Executing the dual-test filter reproducing Challenger 1's reported failure:
```bash
python3 -c '
import subprocess
p = subprocess.run(["swift", "test", "--filter", "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"], capture_output=True, text=True)
print("Exit code:", p.returncode)
'
```
**Result**: The test failed on **Run 1** with **Exit code 1**.

### 1.2 Darwin Kernel EXC_GUARD AST Diagnostic Telemetry
Querying Darwin kernel logs via:
```bash
/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 2m
```
Direct output:
```text
2026-09-18 09:44:56.436239-0400 localhost kernel[0]: ERROR: [swiftpm-testing-helper:9416] EXC_GUARD AST: type=0x1 flavor=0x200 target=0x3c03 code=0x2000020000003c03 subcode=0x0
```
- `type = 0x1`: `GUARD_TYPE_MACH_PORT` (Mach Port Guard Exception)
- `flavor = 0x200`: `kGUARD_EXC_INVALID_NAME` (512 — Invalid Mach port name right modification)
- `target = 0x3c03`: Invalidated Mach port name

### 1.3 LLDB Trap-Site Stack Trace
Direct execution of `swiftpm-testing-helper` under LLDB captured the exact fault point:
```text
* thread #13, name = 'Task 280', queue = 'com.apple.root.default-qos.cooperative', stop reason = EXC_GUARD (code=2305845208236964611, subcode=0x0)
    frame #0: 0x0000000183b9fadc libsystem_kernel.dylib`_kernelrpc_mach_port_mod_refs_trap + 8
    frame #1: 0x0000000183ba0348 libsystem_kernel.dylib`mach_port_mod_refs + 40
    frame #2: 0x00000001054ca9a4 OmniCoreTests`OmniBridge_RecoverMachPort(serviceName=0x0000000000000000, port=15107) at OmniBridge.c:1103:13
    frame #3: 0x0000000105548db0 OmniCoreTests`static FailSafeRecovery.recoverMachPort(serviceName=nil, port=15107) at WatchdogSupervisor.swift:123:16
    frame #4: 0x000000010554ea64 OmniCoreTests`WatchdogSupervisor.handleTermination(reason=abnormalExit) at WatchdogSupervisor.swift:448:30
    frame #5: 0x0000000105551408 OmniCoreTests`WatchdogSupervisor.runSupervisorLoop() at WatchdogSupervisor.swift:557:39
    frame #6: 0x0000000105484790 OmniCoreTests`closure #1 in WatchdogSupervisorAdversarialTests.testEmpiricalCancellationLatencyDistribution at WatchdogSupervisorAdversarialTests.swift:126:34
```
Simultaneously, Thread 14 was executing:
```text
  thread #14, name = '[Swift Testing] test "Watchdog: Full Supervisor Loop Survives Consecutive Crashes with Backoff Until Exit" - running (Task 279)':
    frame #0: 0x0000000183b9fc20 libsystem_kernel.dylib`mach_msg2_trap + 8
    frame #7: 0x00000001838a62fc libxpc.dylib`bootstrap_look_up3 + 324
    frame #8: 0x00000001838ae6e4 libxpc.dylib`bootstrap_look_up + 52
    frame #9: 0x00000001054ca7b4 OmniCoreTests`OmniBridge_RecoverMachPort(serviceName="com.apple.dock.server", port=0) at OmniBridge.c:1069:28
```

### 1.4 Code Inspections
1. **`WatchdogSupervisor.swift:438-450`**:
   `handleTermination` drains dead name notification on `deadNameNotifyPort`, recovering `deadPort` (which equals `monitoredServicePort`). Then lines 447-450 attempt to recover `monitoredServicePort` again on the already-destroyed name.
2. **`WatchdogSupervisor.swift:552-581`**:
   `runSupervisorLoop()` calls `disarmMachPortMonitoring()` repeatedly after `handleTermination` has already run.
3. **`WatchdogSupervisor.swift:302-326`**:
   `armMachPortMonitoring()` allocates `deadNameNotifyPort` in step 1, but if `OmniBridge_ProbeMachService` or `requestDeadNameNotification` fails, it returns `false` without freeing `deadNameNotifyPort`, leaking receive rights.
4. **`OmniBridge.c:1099-1107`**:
   `OmniBridge_RecoverMachPort` queries `srefs` on send rights and invokes `mach_port_mod_refs(..., -srefs)`, destroying all user references in `mach_task_self()` across all threads, invalidating send rights held by other concurrent supervisors.
5. **`OmniBridge.c:1137-1140`**:
   `OmniBridge_DeallocateReceivePort` calls `mach_port_mod_refs` without validating port type or validity.

---

## 2. Logic Chain

1. In macOS Darwin XNU, Mach port rights within a process are task-wide (`mach_task_self()`). Under Swift Testing parallel execution, multiple test suites run concurrently within a single test runner process (`swiftpm-testing-helper`).
2. Calling `mach_port_mod_refs` on an invalid port name triggers a Mach port guard exception (`kGUARD_EXC_INVALID_NAME = 512`) in the XNU kernel, which immediately delivers `EXC_GUARD AST` and terminates the process with `SIGKILL`.
3. In `OmniBridge_RecoverMachPort`:
   - Step 2 calls `mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, -srefs)`. This exhausts all user references across the entire task rather than decrementing by 1 (`mach_port_deallocate`).
   - When Thread 14 executed `OmniBridge_RecoverMachPort("com.apple.dock.server", 0)`, it wiped out all user references to port `15107`.
   - Thread 13 was concurrently executing `OmniBridge_RecoverMachPort(nil, 15107)`. It called `mach_port_mod_refs` on an already-invalidated name, triggering the kernel guard trap and aborting the test runner.
4. In `WatchdogSupervisor.swift`:
   - `handleTermination` deallocated `deadPort` and then immediately attempted to deallocate `monitoredServicePort` (which was the exact same port number), performing a double-recovery on an invalid name.
   - `disarmMachPortMonitoring` and `handleTermination` maintained duplicated, non-idempotent teardown routines that did not atomically reset port variables to `0` prior to kernel calls.
   - In `dryRun` mode, `armMachPortMonitoring` and `cleanBootstrapNamespace` probed and modified the host macOS system's `com.apple.dock.server`, creating cross-suite contention.
5. Therefore, resolving the flakiness requires:
   - Atomic and idempotent port snapshot-and-reset (`deadNameNotifyPort = 0`, `monitoredServicePort = 0`) before executing kernel traps in `disarmMachPortMonitoring`.
   - Deduplicating `monitoredServicePort` against `drainedDeadPort`.
   - Respecting `config.dryRun` in `armMachPortMonitoring` and `cleanBootstrapNamespace`.
   - Hardening `OmniBridge.c` to pre-validate `mach_port_type` and use non-destructive `mach_port_deallocate` for send rights.

---

## 3. Caveats

1. **Test Environment Isolation**:
   In production, `omniblackd` runs as a dedicated daemon process. In unit and adversarial test suites, multiple `WatchdogSupervisor` actors run concurrently within a single process. Port management must be completely thread-safe across multiple actor instances sharing `mach_task_self()`.
2. **Apple Dock Protection**:
   `com.apple.dock.server` is an active system service on macOS. Watchdog tests operating with `dryRun: true` must never probe, modify, or destroy send rights to the host's Apple Dock.

---

## 4. Conclusion

The non-deterministic `SIGKILL` failures during parallel testing are caused by TOCTOU invalid-port modifications in `OmniBridge.c` combined with non-idempotent, uncoordinated port tracking in `WatchdogSupervisor.swift`.

The comprehensive architecture plan has been written to:
`/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_2/watchdog_port_coordination.md`

### Summary of Required Changes:
1. **`WatchdogSupervisor.swift`**:
   - Consolidate all port teardown into `disarmMachPortMonitoring()` with atomic snapshot-and-reset to 0.
   - Deduplicate `monitoredServicePort` against `drainedDeadPort`.
   - Roll back on partial failure in `armMachPortMonitoring()`.
   - Respect `config.dryRun` in `armMachPortMonitoring()` and `cleanBootstrapNamespace()`.
   - Update `handleTermination()` to delegate Step 0 directly to `disarmMachPortMonitoring()`.
2. **`OmniBridge.c`**:
   - Pre-check `mach_port_type` and verify `MACH_PORT_TYPE_RECEIVE` in `OmniBridge_DeallocateReceivePort`.
   - In `OmniBridge_RecoverMachPort`, re-query `mach_port_type` before each step and use `mach_port_deallocate()` for `MACH_PORT_TYPE_SEND`.

---

## 5. Verification Method

To verify the remediation after implementation:

1. **Reproduce Dual-Suite Stress Loop (Must pass 20/20 runs)**:
   ```bash
   python3 -c '
   import subprocess
   for i in range(1, 21):
       p = subprocess.run(["swift", "test", "--filter", "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"], capture_output=True, text=True)
       print(f"Run {i}: exit {p.returncode}")
       assert p.returncode == 0, f"Failed on run {i}"
   print("20/20 RUNS PASSED CLEANLY")
   '
   ```
2. **Parallel Test Stress Loop (Must achieve 10/10 100% pass rate)**:
   ```bash
   for i in {1..10}; do
       swift test --parallel || { echo "Failed at iteration $i"; exit 1; }
   done
   ```
3. **Kernel Log Audit (Zero EXC_GUARD AST events)**:
   ```bash
   /usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 5m
   ```
4. **AddressSanitizer Validation**:
   ```bash
   swift test --sanitize=address
   ```
