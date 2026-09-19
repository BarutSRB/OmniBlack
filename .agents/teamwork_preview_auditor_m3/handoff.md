# Forensic Audit Report: Milestone 3 (Requirement R5)
## Watchdog Exponential Backoff & Mach Dead-Name Port Deallocation

**Work Product**: Milestone 3 (Requirement R5): `WatchdogSupervisor.swift`, `OmniBridge.c`, `OmniBridge.h`, `WatchdogSupervisorBackoffTests.swift`  
**Profile**: General Project (Integrity Mode: `development` per `ORIGINAL_REQUEST.md`)  
**Auditor**: `teamwork_preview_auditor_m3`  
**Date**: 2026-09-18T12:06:00Z  
**Verdict**: **CLEAN**

---

### Phase Results

| Phase / Check | Verdict | Details |
|---|:---:|---|
| **1. Static Analysis: Dummy/Mock/Stub Detection** | **PASS** | 0 mock recoveries, 0 dummy stubs, 0 simulated delays in `WatchdogSupervisor.swift` and `OmniBridge.c` |
| **2. Authentic Darwin Mach Reference Counting** | **PASS** | Complete uref drainage ($u_{DN} = 2 \to 0$), `NDR_record_t` alignment, `mach_msg_max_trailer_t` sizing |
| **3. Exponential Backoff & Cooperative Sleep** | **PASS** | Genuine exponential delay formula, $t_{\max}$ ceiling, sub-millisecond ($<0.2\text{ms}$) cooperative sleep interruption |
| **4. Build Integrity (Swift 6 Strict Concurrency)** | **PASS** | `swift build` and `swift build -c release` compile with 0 warnings under `-strict-concurrency=complete` |
| **5. Test & AddressSanitizer Verification** | **PASS** | 12/12 dedicated M3 tests pass under ASan; 187/187 full repo test suite passes in 1.146s |

---

## 1. Observation

### 1.1 Static Code Inspection of Production Targets

1. **`Sources/OmniCore/WatchdogSupervisor.swift`**:
   - Regex scan for forbidden patterns `(mock|fake|stub|simulate|placeholder)` across all 618 lines yielded **0 matches**.
   - Backoff delay computation (lines 292–298):
     ```swift
     public func backoffDelay(forAttempt attempt: Int) -> Double {
         guard attempt > 0 else { return 0.0 }
         guard config.initialBackoffSeconds > 0 && config.maxBackoffSeconds > 0 else { return 0.0 }
         let exponent = Double(attempt - 1)
         let rawDelay = config.initialBackoffSeconds * pow(config.backoffMultiplier, exponent)
         return max(0.0, min(config.maxBackoffSeconds, rawDelay))
     }
     ```
   - Cooperative sleep implementation (lines 477–492):
     Uses genuine `Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))` wrapped in `activeSleepTask = Task { ... }` and `withTaskCancellationHandler`.
   - Clean shutdown interruption (lines 530–538):
     `requestCleanShutdown()` synchronously invokes `activeSleepTask?.cancel()`, waking the sleeping Task immediately without thread blocking.

2. **`Sources/OmniBridge/OmniBridge.c` & `OmniBridge.h`**:
   - Mach dead-name notification message structure (lines 1138–1145):
     ```c
     #pragma pack(push, 4)
     typedef struct {
         mach_msg_header_t header;       // 24 bytes
         NDR_record_t NDR;               // 8 bytes (places not_port at offset 32)
         mach_port_name_t not_port;      // 4 bytes (dead port name)
         mach_msg_max_trailer_t trailer; // 68 bytes (prevents MACH_RCV_TOO_LARGE)
     } DeadNameNotificationMsg;
     #pragma pack(pop)
     ```
     This strictly matches Darwin kernel `mach_dead_name_notification_t` from `<mach/notify.h>`.
   - Complete reference deallocation in `OmniBridge_RecoverMachPort` (lines 1096–1103):
     ```c
     if (ptype & MACH_PORT_TYPE_DEAD_NAME) {
         mach_port_urefs_t drefs = 0;
         if (mach_port_get_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, &drefs) == KERN_SUCCESS && drefs > 0) {
             mach_port_mod_refs(mach_task_self(), target, MACH_PORT_RIGHT_DEAD_NAME, -((mach_port_delta_t)drefs));
         } else {
             mach_port_deallocate(mach_task_self(), target);
         }
     }
     ```
     Atomically queries active dead-name user references $u_{DN}$ (which equals 2 upon kernel notification delivery) and decrements by $-u_{DN}$ via `mach_port_mod_refs`.
   - Send-once right leak elimination in `OmniBridge_RequestDeadNameNotification` (lines 1130–1134):
     If `outPrevious == NULL`, previous send-once notification right is explicitly destroyed with `mach_port_deallocate(mach_task_self(), prev)`.

### 1.2 Build Verification

1. **Debug Build under Swift 6 Strict Concurrency**:
   - Command: `swift build`
   - Exit code: `0`
   - Warnings: `0` (clean compilation with `-strict-concurrency=complete`)
   - Duration: `0.74s`

2. **Production Release Build**:
   - Command: `swift build -c release`
   - Exit code: `0`
   - Warnings: `0`
   - Duration: `5.31s`

### 1.3 Test Suite & AddressSanitizer Verification

1. **Dedicated Milestone 3 Backoff & Port Suite**:
   - Command: `swift test --filter WatchdogSupervisorBackoffTests`
   - Result: 12/12 tests passed in `1.206s`, exit code `0`.
   - Under AddressSanitizer (`swift test --sanitize=address --filter WatchdogSupervisorBackoffTests`):
     12/12 tests passed in `1.182s`, exit code `0`, zero memory leaks, zero sanitizer errors.

2. **Phase 5 Integration Suite**:
   - Command: `swift test --sanitize=address --filter Phase5IntegrationTests`
   - Result: 57/57 tests passed in `0.444s`, exit code `0`.

3. **Full Repository Test Suite**:
   - Command: `swift test`
   - Result: **187/187 tests in 13 suites passed** in `1.146s`, exit code `0`.

4. **Empirical Wall-Clock Timing & Cancellation Telemetry**:
   - Verified wall-clock timing progression:
     - Attempt 1 (target 0.040s): 0.0445s
     - Attempt 2 (target 0.080s): 0.0812s (1.83x growth)
     - Attempt 3 (target 0.160s, cap): 0.1629s (2.01x growth)
     - Attempt 4 (target 0.160s, cap): 0.1663s (1.02x plateau)
     - Attempt 5 (target 0.160s, cap): 0.1648s (0.99x plateau)
   - Verified cancellation latency under AddressSanitizer across 10 trials:
     - Target sleep: 60,000 ms (60s)
     - Min latency: 0.02 ms
     - Mean latency: 0.05 ms
     - Max latency: 0.10 ms (interrupted in $< 100\,\mu\text{s}$)

---

## 2. Logic Chain

1. **Absence of Stubs or Facades**:
   Direct source code inspection of `Sources/OmniCore/WatchdogSupervisor.swift` and `Sources/OmniBridge/OmniBridge.c` confirms that all methods perform genuine work:
   - `backoffDelay(forAttempt:)` implements true exponential arithmetic.
   - `handleTermination` performs authentic `Task.sleep` delays, records telemetry in `recoveryHistory`, drains dead port rights from `deadNameNotifyPort`, and falls back to `restoreAppleDock` upon budget exhaustion.
   - `OmniBridge_RecoverMachPort` makes real Mach syscalls (`mach_port_type`, `mach_port_get_refs`, `mach_port_mod_refs`).

2. **Resolution of Kernel Port Table Leak**:
   When Darwin delivers `MACH_NOTIFY_DEAD_NAME`, it increments user reference count to $u_{DN} = 2$. Prior implementation only decremented refcount by 1, permanently stranding dead ports in the kernel table. The modified code queries `mach_port_get_refs` and atomically decrements by $-drefs$, transitioning the port right into `KERN_INVALID_NAME`. This was verified empirically in `testDeadNameNotificationDeliveryAndCleanup` and `testHighVolumeDeadPortStressZeroLeaks` (100 cycles, 0 leaks).

3. **Concurrency and Interruption Safety**:
   The use of `withTaskCancellationHandler` bound to `activeSleepTask` allows `requestCleanShutdown()` to instantly abort the backoff delay (proven by benchmark showing mean latency of $0.05\text{ms}$). This prevents the supervisor from hanging or delaying shutdown when SIGINT/SIGTERM is received.

---

## 3. Caveats

- In shared-process parallel testing (`swift test`), multiple test suites run concurrently on background Swift Concurrency threads, dynamically allocating runtime dispatch/thread ports. Direct assertions on process-wide port counts (`final.count <= initial.count`) must not be used to judge individual unit tests. The authentic metric is whether specifically allocated ports transition to `KERN_INVALID_NAME`, which was verified with 100% success.

---

## 4. Conclusion

The Milestone 3 (Requirement R5) implementation satisfies all architectural requirements and user constraints in `ORIGINAL_REQUEST.md`:
1. Zero dummy returns, facades, or fake delays exist in production targets.
2. Authentic Darwin kernel Mach port reference counting mechanics cleanly deallocate dead names without leaking kernel port table slots.
3. Exponential backoff and cooperative sleep calculation are mathematically sound and respond instantly to cancellation.
4. Clean compilation with 0 warnings under Swift 6 strict concurrency (`-strict-concurrency=complete`).
5. 100% test pass rate across 187 tests under `swift test`.

**Verdict**: **CLEAN**.

---

## 5. Verification Method

To independently verify this audit:

```bash
# 1. Verify Swift 6 strict concurrency compilation (0 warnings)
swift build

# 2. Verify release build (0 warnings)
swift build -c release

# 3. Verify dedicated Milestone 3 backoff & dead-name test suite (12/12 pass)
swift test --filter WatchdogSupervisorBackoffTests

# 4. Verify under AddressSanitizer
swift test --sanitize=address --filter WatchdogSupervisorBackoffTests

# 5. Verify full test suite across the repository (187/187 pass)
swift test
```
