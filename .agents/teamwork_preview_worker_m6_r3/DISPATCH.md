# Task Assignment: teamwork_preview_worker_m6_r3

## Mission
Eliminate the Darwin XNU kernel `EXC_GUARD AST` (`kGUARD_EXC_INVALID_NAME` = 512, exit code 1 / 137 `SIGKILL`) race condition in `Sources/OmniBridge/OmniBridge.c` and `Sources/OmniCore/WatchdogSupervisor.swift`. Ensure 100% test determinism across repeated parallel test runs and stress loops with zero kernel guard traps.

## Authoritative Inputs & Blueprints
You must read and strictly implement the fixes documented in:
1. `/Users/barut/OmniBlack/.agents/ORIGINAL_REQUEST.md` (authoritative request)
2. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.patch` (and `omnibridge_guard_fix.md`)
3. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_2/watchdog_port_coordination.md`
4. `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_3/stress_harness_blueprint.md` (and `handoff.md`)

## Mandatory Integrity Warning
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

## Detailed Work Instructions

### 1. Fix `Sources/OmniBridge/OmniBridge.c`
Apply the patch from `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_1/omnibridge_guard_fix.patch`:
- In `OmniBridge_DeallocateReceivePort`:
  - Check `port == MACH_PORT_NULL || port == MACH_PORT_DEAD` -> return `KERN_SUCCESS`.
  - Non-destructive query `mach_port_type(mach_task_self(), port, &ptype)`. If `kr != KERN_SUCCESS` or `!(ptype & MACH_PORT_TYPE_RECEIVE)`, return `KERN_SUCCESS`.
  - Execute `mach_port_mod_refs(mach_task_self(), port, MACH_PORT_RIGHT_RECEIVE, -1)`. If `kr == KERN_INVALID_NAME || kr == KERN_INVALID_RIGHT`, treat as `KERN_SUCCESS`.
- In `OmniBridge_RecoverMachPort`:
  - Check `target == MACH_PORT_NULL || target == MACH_PORT_DEAD || target == mach_task_self() || target == bootstrap_port` -> return `KERN_SUCCESS`.
  - In each step (RECEIVE, SEND, SEND_ONCE, DEAD_NAME), re-query `mach_port_type(mach_task_self(), target, &ptype)`. If `kr != KERN_SUCCESS`, return `(kr == KERN_INVALID_NAME) ? KERN_SUCCESS : kr`.
  - For `ptype & MACH_PORT_TYPE_SEND`: call `mach_port_deallocate(mach_task_self(), target)` instead of calling `mach_port_mod_refs(..., -srefs)` which wipes task-wide references.
  - For `ptype & MACH_PORT_TYPE_DEAD_NAME`: exhaust all dead name urefs (`-drefs`).
- In `OmniBridge_StartDockServer` and `OmniBridge_StopDockServer`:
  - Replace raw `mach_port_mod_refs` calls with `OmniBridge_DeallocateReceivePort` / `OmniBridge_RecoverMachPort`.
- In `OmniBridge_ProbeMachService`:
  - Remove redundant `mach_port_deallocate` after `mach_port_type` failure.

### 2. Fix `Sources/OmniCore/WatchdogSupervisor.swift`
Implement the port coordination architecture from `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r3_2/watchdog_port_coordination.md`:
- In `disarmMachPortMonitoring()`:
  - Atomically snapshot and reset handles:
    ```swift
    let notifyPort = self.deadNameNotifyPort
    self.deadNameNotifyPort = 0
    let servicePort = self.monitoredServicePort
    self.monitoredServicePort = 0
    ```
  - Drain pending dead-name notifications before deallocating `notifyPort`:
    ```swift
    var drainedDeadPort: mach_port_t = 0
    if notifyPort != 0 {
        if let dead = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyPort, timeoutMs: 0) {
            drainedDeadPort = dead
        }
        FailSafeRecovery.deallocateNotificationPort(notifyPort)
    }
    if drainedDeadPort != 0 {
        FailSafeRecovery.recoverMachPort(nil, port: drainedDeadPort)
    }
    if servicePort != 0 && servicePort != drainedDeadPort {
        FailSafeRecovery.recoverMachPort(nil, port: servicePort)
    }
    ```
- In `handleTermination(_:)`:
  - Call `disarmMachPortMonitoring()` directly in Step 0.
  - In Step 1, if `config.dryRun` is true, avoid mutating system bootstrap namespace (`com.apple.dock.server`).
- In `armMachPortMonitoring()`:
  - If `config.dryRun` is true, return `true` immediately without touching host Dock.
  - Roll back via `disarmMachPortMonitoring()` on partial failure.

### 3. Comprehensive Verification Requirements
- `swift build` (0 warnings, 0 errors under Swift 6 strict concurrency).
- `swift build -c release -Xswiftc -warnings-as-errors` (0 warnings, 0 errors).
- Execute 20 consecutive iterations of the dual-suite stress filter:
  `swift test --filter "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"`
  Verify 20/20 runs exit 0 with 0 crashes.
- Inspect kernel log:
  `/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "EXC_GUARD"' --style syslog --last 5m`
  Verify zero `EXC_GUARD AST` entries for `swiftpm-testing-helper`.
- Execute 10 consecutive iterations of parallel tests:
  `swift test --parallel`
  Verify 10/10 runs pass 245/245 tests (100% determinism).
- Execute AddressSanitizer test:
  `swift test --sanitize=address`
  Verify 245/245 tests pass with 0 memory violations and 0 leaks.

Deliver full results in `/Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/handoff.md`.

## 2026-09-18T13:51:55Z
You are teamwork_preview_worker_m6_r3.
Your working directory is: /Users/barut/OmniBlack/.agents/teamwork_preview_worker_m6_r3/
The project root is: /Users/barut/OmniBlack

Mission: Milestone 6 Iteration 3 Implementation & Full Stress Verification:
1. Review explorer findings and blueprints.
2. Implement C Kernel Guard Fix in Sources/OmniBridge/OmniBridge.c.
3. Implement Swift Port Coordination in Sources/OmniCore/WatchdogSupervisor.swift.
4. Execute Full Verification (swift build, swift build -c release, 20 iterations dual-suite stress, kernel log check, 10 iterations swift test --parallel, swift test --sanitize=address).
5. Write complete handoff report to handoff.md and send message to parent.

