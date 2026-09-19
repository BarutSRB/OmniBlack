# Watchdog Port Coordination & Lifecycle Architecture Plan

**Specialist**: `teamwork_preview_explorer_m6_r3_2`  
**Role**: Watchdog Port Coordination Specialist  
**Target Recipient**: `parent` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Target Files**:
- `Sources/OmniCore/WatchdogSupervisor.swift`
- `Sources/OmniBridge/OmniBridge.c`
**Date**: 2026-09-18  

---

## 1. Executive Summary & Problem Formulation

During parallel test execution (`swift test --parallel` and targeted dual-suite stress loops), the test runner `swiftpm-testing-helper` intermittently crashes with exit code 1 or exit code -9 (`SIGKILL`). 

Darwin kernel telemetry logs (`/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"'`) reveal:
```text
ERROR: [swiftpm-testing-helper:<pid>] EXC_GUARD AST: type=0x1 flavor=0x200 target=<port_name> code=0x20000200000<port_name> subcode=0x0
[swiftpm-testing-helper: killed] exiting with signal 9, force exiting the process
```

In XNU kernel semantics (`mach/port.h`):
- `type = 0x1`: `GUARD_TYPE_MACH_PORT` (Mach Port Guard Exception)
- `flavor = 0x200`: `kGUARD_EXC_INVALID_NAME` (512 — Invalid Mach port name right modification)
- `target`: The stale or already-invalidated Mach port name (e.g. `0x3b03` / `15107`).

Under live LLDB instrumentation, the failure mechanism was caught at the exact trap site:
```text
* thread #13, name = 'Task 280', stop reason = EXC_GUARD (code=2305845208236964611, subcode=0x0)
    frame #0: 0x0000000183b9fadc libsystem_kernel.dylib`_kernelrpc_mach_port_mod_refs_trap + 8
    frame #1: 0x0000000183ba0348 libsystem_kernel.dylib`mach_port_mod_refs + 40
    frame #2: 0x00000001054ca9a4 OmniCoreTests`OmniBridge_RecoverMachPort(serviceName=0x0, port=15107) at OmniBridge.c:1103:13
    frame #3: 0x0000000105548db0 OmniCoreTests`static FailSafeRecovery.recoverMachPort(serviceName=nil, port=15107) at WatchdogSupervisor.swift:123:16
    frame #4: 0x000000010554ea64 OmniCoreTests`WatchdogSupervisor.handleTermination(reason=abnormalExit) at WatchdogSupervisor.swift:448:30
    frame #5: 0x0000000105551408 OmniCoreTests`WatchdogSupervisor.runSupervisorLoop() at WatchdogSupervisor.swift:557:39

concurrent with:
  thread #14, name = 'Task 279':
    frame #9: OmniBridge_RecoverMachPort(serviceName="com.apple.dock.server", port=0) at OmniBridge.c:1069:28
    frame #8: bootstrap_look_up
```

This plan provides the complete, concrete design to coordinate Mach port lifecycles in `WatchdogSupervisor.swift` and `OmniBridge.c`, ensuring that all Mach port allocations, tracking, and deallocations are **atomic, idempotent, thread-safe, and never reference stale or invalidated port names**.

---

## 2. Root Cause Analysis

### 2.1 Double-Recovery of Stale Port in `WatchdogSupervisor.handleTermination`
In `Sources/OmniCore/WatchdogSupervisor.swift:438-450`:
```swift
// Step 0. Drain dead-name notifications and deallocate dead port names
if deadNameNotifyPort != 0 {
    if let deadPort = FailSafeRecovery.drainDeadNameNotification(notifyPort: deadNameNotifyPort, timeoutMs: 0) {
        FailSafeRecovery.recoverMachPort(nil, port: deadPort)
    }
    FailSafeRecovery.deallocateNotificationPort(deadNameNotifyPort)
    deadNameNotifyPort = 0
}

if monitoredServicePort != 0 {
    FailSafeRecovery.recoverMachPort(nil, port: monitoredServicePort)
    monitoredServicePort = 0
}
```
**Mechanism**:
1. When the monitored process dies, the kernel converts `monitoredServicePort` into a dead name and sends a `MACH_NOTIFY_DEAD_NAME` message to `deadNameNotifyPort`.
2. `drainDeadNameNotification` returns `deadPort`. Because `monitoredServicePort` was the monitored port, `deadPort == monitoredServicePort`.
3. `FailSafeRecovery.recoverMachPort(nil, port: deadPort)` deallocates all references to `deadPort`. The name is now invalid in `mach_task_self()`.
4. Then `if monitoredServicePort != 0` executes. `monitoredServicePort` was never checked against `deadPort` and still holds the dead port's number.
5. `FailSafeRecovery.recoverMachPort(nil, port: monitoredServicePort)` is called a **second time on the exact same port name**, which has already been destroyed!

### 2.2 TOCTOU and Process-Wide Send Right Wipeout in `OmniBridge_RecoverMachPort`
In `Sources/OmniBridge/OmniBridge.c:1099-1107`:
```c
if (ptype & MACH_PORT_TYPE_SEND) {
    mach_port_urefs_t srefs = 0;
    if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, &srefs) == KERN_SUCCESS && srefs > 0) {
        mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_SEND, -((mach_port_delta_t)srefs));
    } else {
        mach_port_deallocate(mach_task_self(), target);
    }
}
```
**Mechanism**:
1. In a multi-threaded process running parallel test suites or multiple supervisor actors, Mach port names are shared across the task (`mach_task_self()`).
2. When two supervisors probe `"com.apple.dock.server"` via `bootstrap_look_up`, the kernel increments `srefs` on the shared send right (e.g. `srefs = 2`).
3. Calling `mach_port_mod_refs(..., RIGHT_SEND, -srefs)` does not just release the 1 reference acquired by the caller; it drops **all references across the entire process**.
4. The second thread/actor is left holding a stale integer (`0x3b03`) that has been deallocated. When that second thread calls `mach_port_mod_refs` or checks `mach_port_get_refs`, the port name is invalid.
5. In modern Darwin XNU kernels, calling `mach_port_mod_refs` on an invalid port name triggers an immediate `EXC_GUARD AST` `kGUARD_EXC_INVALID_NAME` exception and forces `SIGKILL`.

### 2.3 Blind `mach_port_mod_refs` in `OmniBridge_DeallocateReceivePort`
In `Sources/OmniBridge/OmniBridge.c:1137-1140`:
```c
kern_return_t OmniBridge_DeallocateReceivePort(mach_port_t port) {
    if (port == MACH_PORT_NULL) return KERN_SUCCESS;
    return mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1);
}
```
**Mechanism**:
`mach_port_mod_refs` is called directly without verifying whether `port` actually possesses a `RECEIVE` right. If `port` is already deallocated, is `MACH_PORT_DEAD`, or was recycled into a different right type, the kernel raises `kGUARD_EXC_INVALID_NAME` and terminates the process with `SIGKILL`.

### 2.4 Uncoordinated Duplication: `handleTermination()` vs `disarmMachPortMonitoring()`
In `Sources/OmniCore/WatchdogSupervisor.swift`:
- `handleTermination()` contains its own ad-hoc teardown of `deadNameNotifyPort` and `monitoredServicePort`.
- `runSupervisorLoop()` repeatedly invokes `disarmMachPortMonitoring()` immediately after `handleTermination()` returns (lines 553, 559, 568, 576, 581).
- `requestCleanShutdown()` also calls `disarmMachPortMonitoring()`.
- Neither method performs an atomic snapshot-and-clear (`self.deadNameNotifyPort = 0`, `self.monitoredServicePort = 0`) before executing kernel deallocation traps.
- `disarmMachPortMonitoring()` does not drain pending dead name notifications, creating kernel dead-name reference leaks.

### 2.5 Cross-Actor Contention on System Dock in `dryRun` Mode
In test suites (`WatchdogSupervisorBackoffTests`, `WatchdogSupervisorAdversarialTests`), `config.dryRun` is set to `true` and `config.daemonPath` is `/bin/sh -c "exit 1"`.
- `/bin/sh` never checks into Mach bootstrap as `com.apple.dock.server`.
- `armMachPortMonitoring()` and `cleanBootstrapNamespace()` currently do not check `config.dryRun`.
- As a result, tests running dummy `/bin/sh` processes look up and manipulate the real system `com.apple.dock.server` send rights on the host macOS, causing cross-suite race conditions on the host Dock's Mach port table.

---

## 3. Concrete Architectural Remediation Plan

### 3.1 Unify Port Teardown in `WatchdogSupervisor.disarmMachPortMonitoring()`
Consolidate all port teardown logic into a single, atomic, idempotent method in `WatchdogSupervisor`:

```swift
/// Atomically and idempotently disarms Mach port monitoring, drains pending dead-name
/// notifications, and safely releases port rights without referencing stale port names.
@discardableResult
public func disarmMachPortMonitoring() -> Bool {
    // 1. Atomically snapshot and reset handles so subsequent or concurrent calls see 0
    let notifyPort = self.deadNameNotifyPort
    self.deadNameNotifyPort = 0

    let servicePort = self.monitoredServicePort
    self.monitoredServicePort = 0

    guard notifyPort != 0 || servicePort != 0 else {
        return false
    }

    // 2. Drain any pending dead-name notification before destroying receive right
    var drainedDeadPort: mach_port_t = 0
    if notifyPort != 0 {
        if let dead = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyPort, timeoutMs: 0) {
            drainedDeadPort = dead
        }
        FailSafeRecovery.deallocateNotificationPort(notifyPort)
    }

    // 3. If a dead port was drained from the notification, recover/clear it
    if drainedDeadPort != 0 {
        FailSafeRecovery.recoverMachPort(nil, port: drainedDeadPort)
    }

    // 4. Clean monitoredServicePort ONLY if it was not already cleaned as drainedDeadPort
    if servicePort != 0 && servicePort != drainedDeadPort {
        FailSafeRecovery.recoverMachPort(nil, port: servicePort)
    }

    return true
}
```

**Key Invariants Established**:
1. **Immediate Reset**: `self.deadNameNotifyPort` and `self.monitoredServicePort` are cleared to `0` at the very entry. Any subsequent call (from `runSupervisorLoop`, `requestCleanShutdown`, or re-entrancy) will see `0` and return `false` as a clean no-op.
2. **Deduplication**: `servicePort != drainedDeadPort` guarantees that `monitoredServicePort` is never recovered a second time if it was already cleaned as `drainedDeadPort`.
3. **No Leaks**: Notifications are always drained before the receive right is deallocated.

### 3.2 Rollback on Partial Failure in `armMachPortMonitoring()` and Respect `dryRun`
Update `armMachPortMonitoring()` to roll back any allocated notification port if subsequent steps fail:

```swift
@discardableResult
public func armMachPortMonitoring() -> Bool {
    // In dryRun mode, avoid probing or mutating system bootstrap services (e.g. host Dock)
    if config.dryRun {
        return true
    }

    // 1. Allocate notification port if not yet held
    if deadNameNotifyPort == 0 {
        deadNameNotifyPort = FailSafeRecovery.allocateNotificationPort()
        guard deadNameNotifyPort != 0 else { return false }
    }

    // 2. Look up daemon send right if not yet held
    if monitoredServicePort == 0 {
        var port: mach_port_t = 0
        let kr = OmniBridge_ProbeMachService(config.serviceName, &port)
        if kr == KERN_SUCCESS && port != 0 {
            monitoredServicePort = port
        } else {
            // Roll back allocated notification port on probe failure
            disarmMachPortMonitoring()
            return false
        }
    }

    // 3. Register for dead name notification
    let kr = FailSafeRecovery.requestDeadNameNotification(
        targetPort: monitoredServicePort,
        notifyPort: deadNameNotifyPort
    )
    guard kr == KERN_SUCCESS else {
        // Roll back on registration failure
        disarmMachPortMonitoring()
        return false
    }
    return true
}
```

### 3.3 Simplify `handleTermination()` and Delegate to `disarmMachPortMonitoring()`
Replace Step 0 in `handleTermination()` with a single call to `disarmMachPortMonitoring()`, and guard Step 1 against `dryRun`:

```swift
@discardableResult
public func handleTermination(_ reason: WatchdogTerminationReason) async -> Bool {
    // Step 0. Atomically disarm Mach port monitoring and drain dead-name notifications
    disarmMachPortMonitoring()

    // Step 1. Recover Mach Ports & Clean Bootstrap Namespace
    let machStatus: kern_return_t
    if !config.dryRun {
        machStatus = FailSafeRecovery.cleanBootstrapNamespace(config.serviceName)
    } else {
        machStatus = KERN_SUCCESS
    }
    recoveryHistory.append(.machPortsRecovered(success: machStatus == KERN_SUCCESS))

    if reason.isClean {
        recoveryHistory.append(.cleanExitAcknowledged)
        if config.restoreDockOnCleanExit {
            let restored = FailSafeRecovery.restoreAppleDock(scriptPath: config.dockScriptPath, dryRun: config.dryRun)
            recoveryHistory.append(.restoredDock(success: restored))
        }
        return false
    }
    ...
```

### 3.4 Hardening `OmniBridge.c` Against Kernel Guard Exceptions

#### 3.4.1 `OmniBridge_DeallocateReceivePort`
Pre-validate `mach_port_type` before issuing `mach_port_mod_refs`:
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

#### 3.4.2 `OmniBridge_RecoverMachPort`
1. Re-query `mach_port_type` before each individual right step.
2. For `MACH_PORT_TYPE_SEND`, use `mach_port_deallocate(mach_task_self(), target)` to drop 1 reference instead of wiping all `srefs` across concurrent threads.
3. For `MACH_PORT_TYPE_DEAD_NAME`, exhaust all dead-name references (`-drefs`) to eliminate kernel dead-name leaks.
4. If `target == MACH_PORT_DEAD` or `target == MACH_PORT_NULL`, return `KERN_SUCCESS` immediately.

```c
kern_return_t OmniBridge_RecoverMachPort(const char *serviceName, mach_port_t port) {
    mach_port_t target = port;

    mach_port_t current_bp = MACH_PORT_NULL;
    task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &current_bp);
    if (target == mach_task_self() || target == bootstrap_port || (current_bp != MACH_PORT_NULL && target == current_bp)) {
        if (current_bp != MACH_PORT_NULL && current_bp != bootstrap_port) {
            mach_port_deallocate(mach_task_self(), current_bp);
        }
        return KERN_SUCCESS;
    }

    // If no explicit port was passed, probe bootstrap for any lingering registration
    if (target == MACH_PORT_NULL && serviceName != NULL) {
        mach_port_t lookedUp = MACH_PORT_NULL;
        mach_port_t bp = (current_bp != MACH_PORT_NULL) ? current_bp : bootstrap_port;
        kern_return_t kr = bootstrap_look_up(bp, (char *)serviceName, &lookedUp);
        if (kr == KERN_SUCCESS && lookedUp != MACH_PORT_NULL) {
            target = lookedUp;
        } else {
            if (current_bp != MACH_PORT_NULL && current_bp != bootstrap_port) {
                mach_port_deallocate(mach_task_self(), current_bp);
            }
            return KERN_SUCCESS; // Clean: service is not registered in bootstrap
        }
    }

    if (current_bp != MACH_PORT_NULL && current_bp != bootstrap_port) {
        mach_port_deallocate(mach_task_self(), current_bp);
    }

    if (target == MACH_PORT_NULL || target == MACH_PORT_DEAD || target == mach_task_self() || target == bootstrap_port) {
        return KERN_SUCCESS;
    }

    mach_port_type_t ptype = 0;
    kern_return_t kr = mach_port_type(mach_task_self(), target, &ptype);
    if (kr != KERN_SUCCESS) {
        return (kr == KERN_INVALID_NAME) ? KERN_SUCCESS : kr;
    }

    // 1. Deallocate receive right if present
    if (ptype & MACH_PORT_TYPE_RECEIVE) {
        mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_RECEIVE, -1);
    }

    // 2. Deallocate send right if present (release our acquired reference)
    if (mach_port_type(mach_task_self(), target, &ptype) == KERN_SUCCESS && (ptype & MACH_PORT_TYPE_SEND)) {
        mach_port_deallocate(mach_task_self(), target);
    }

    // 3. Deallocate send-once right if present
    if (mach_port_type(mach_task_self(), target, &ptype) == KERN_SUCCESS && (ptype & MACH_PORT_TYPE_SEND_ONCE)) {
        mach_port_deallocate(mach_task_self(), target);
    }

    // 4. Deallocate dead-name right if present (exhaust all urefs to eliminate kernel leaks)
    if (mach_port_type(mach_task_self(), target, &ptype) == KERN_SUCCESS && (ptype & MACH_PORT_TYPE_DEAD_NAME)) {
        mach_port_urefs_t drefs = 0;
        if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, &drefs) == KERN_SUCCESS && drefs > 0) {
            mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, -((mach_port_delta_t)drefs));
        } else {
            mach_port_deallocate(mach_task_self(), target);
        }
    }

    return KERN_SUCCESS;
}
```

---

## 4. Verification & Validation Protocol

To independently verify these remediations:

1. **Dual-Test Reproduction Loop**:
   ```bash
   python3 -c '
   import subprocess
   for i in range(1, 20):
       p = subprocess.run(["swift", "test", "--filter", "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"], capture_output=True, text=True)
       print(f"Run {i}: exit {p.returncode}")
       assert p.returncode == 0, f"Failed on run {i}"
   '
   ```
   *Pass Criterion*: 20/20 runs exit 0 with zero crashes.

2. **Full Parallel 10-Iteration Stress Loop**:
   ```bash
   swift test --parallel
   ```
   *Pass Criterion*: 10 consecutive runs passing 245/245 tests (100% determinism).

3. **Kernel Guard AST Telemetry Check**:
   ```bash
   /usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 5m
   ```
   *Pass Criterion*: Zero `EXC_GUARD AST` entries for `swiftpm-testing-helper`.

4. **AddressSanitizer Validation**:
   ```bash
   swift test --sanitize=address
   ```
   *Pass Criterion*: 245/245 tests pass with 0 memory errors.
