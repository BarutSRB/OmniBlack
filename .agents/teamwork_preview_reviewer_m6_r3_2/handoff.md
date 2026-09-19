# Milestone 6 Iteration 3: Independent Review & Adversarial Verification Report

**Reviewer / Critic**: `teamwork_preview_reviewer_m6_r3_2`  
**Roles**: reviewer, critic  
**Target Recipient**: `parent` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_reviewer_m6_r3_2/`  
**Date**: 2026-09-18  
**Verdict**: **APPROVE**

---

## 1. Observation

### 1.1 Source Code Verification of Mach Port Teardown Lifecycle
1. **Atomic Snapshot-and-Reset in `WatchdogSupervisor.disarmMachPortMonitoring()`**:
   - Location: `Sources/OmniCore/WatchdogSupervisor.swift:342-374`
   ```swift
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
   ```
   Observed that the actor state is zeroed synchronously before any kernel IPC trap is executed. Concurrent or repeated invocations evaluate the guard and return `false` as an immediate no-op.

2. **Dead-Name Draining & Deduplicated Cleanup**:
   - Location: `Sources/OmniCore/WatchdogSupervisor.swift:354-372`
   ```swift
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
   ```
   Observed that dead names are drained via `timeoutMs: 0` before the notification receive port is destroyed. If `drainedDeadPort == servicePort`, step 4 skips deallocation, preventing double-free of Mach port names.

3. **Safe Deallocation Traps in `OmniBridge.c`**:
   - Location: `Sources/OmniBridge/OmniBridge.c:1088-1136` (`OmniBridge_RecoverMachPort`) and `1145-1159` (`OmniBridge_DeallocateReceivePort`):
   - Fast-path checks for `MACH_PORT_NULL` and `MACH_PORT_DEAD`.
   - `mach_port_type` is queried before each right type step. If `mach_port_type` returns `KERN_INVALID_NAME`, it returns `KERN_SUCCESS` immediately.
   - For `MACH_PORT_TYPE_SEND`, calls `mach_port_deallocate(mach_task_self(), target)` to release only the local reference rather than wiping process-wide send rights with `-srefs`.
   - For `MACH_PORT_TYPE_DEAD_NAME`, extracts `drefs` and executes `mach_port_mod_refs(..., -drefs)` to completely exhaust dead-name references.
   - In `OmniBridge_DeallocateReceivePort`, verifies `ptype & MACH_PORT_TYPE_RECEIVE` prior to calling `mach_port_mod_refs`, and swallows `KERN_INVALID_NAME` or `KERN_INVALID_RIGHT`.

4. **`dryRun` Host Isolation**:
   - Location: `Sources/OmniCore/WatchdogSupervisor.swift:304-306`:
   ```swift
   if config.dryRun {
       return true
   }
   ```
   - Location: `Sources/OmniCore/WatchdogSupervisor.swift:478-483`:
   ```swift
   let machStatus: kern_return_t
   if !config.dryRun {
       machStatus = FailSafeRecovery.cleanBootstrapNamespace(config.serviceName)
   } else {
       machStatus = KERN_SUCCESS
   }
   ```
   - Location: `Sources/OmniCore/WatchdogSupervisor.swift:164-166`:
   ```swift
   public static func restoreAppleDock(scriptPath: String? = nil, dryRun: Bool = false) -> Bool {
       if dryRun {
           return true
       }
   ```
   Observed that tests executing with `dryRun: true` cannot probe, register, deallocate, or overwrite system Dock bootstrap entries on the host macOS.

### 1.2 Packaging & Codesign Pipeline Verification
1. **Pipeline Execution**:
   - Command: `./scripts/build_and_sign.sh --release`
   - Result: Exited 0 with all 5 stages completed:
     - Stage 1: Pre-Flight Verification (`plutil -lint entitlements.plist`) -> Passed.
     - Stage 2: Compiling Binaries (`swift build -c release`) -> Passed in 7.50s.
     - Stage 3: Embedding Entitlements & Codesigning -> Both `omniblackd` and `omniblack-watchdog` signed with options `runtime` and `entitlements.plist`.
     - Stage 4: Cryptographic & Entitlement Verification -> Passed.
     - Stage 5: Executable Sanity Check (`--version`) -> Both returned `0.1.0`.
2. **Codesign Deep & Strict Verification**:
   - Command: `codesign --verify --deep --strict --verbose=4 .build/out/Products/Release/omniblackd`
   - Result:
     ```text
     .build/out/Products/Release/omniblackd: valid on disk
     .build/out/Products/Release/omniblackd: satisfies its Designated Requirement
     ```
   - Command: `codesign --verify --deep --strict --verbose=4 .build/out/Products/Release/omniblack-watchdog`
   - Result:
     ```text
     .build/out/Products/Release/omniblack-watchdog: valid on disk
     .build/out/Products/Release/omniblack-watchdog: satisfies its Designated Requirement
     ```
3. **Entitlements Inspection**:
   - Command: `codesign -d --entitlements :- .build/out/Products/Release/omniblackd`
   - Output confirmed:
     ```xml
     <dict>
         <key>com.apple.private.SkyLight.displaycontrol</key><true/>
         <key>com.apple.private.SkyLight.screencapturedirect</key><true/>
         <key>com.apple.private.SkyLight.systemgestures</key><true/>
         <key>com.apple.private.skylight.universal-owner</key><true/>
     </dict>
     ```
   - Same verified for `.build/out/Products/Release/omniblack-watchdog`.

### 1.3 Compilation and Strict Concurrency Verification
- `swift build -Xswiftc -warnings-as-errors`: Exited 0 (0 warnings, 0 errors).
- `swift build -c release -Xswiftc -warnings-as-errors`: Exited 0 (0 warnings, 0 errors).
- Swift 6 strict concurrency (`.swiftLanguageMode(.v6)`) fully satisfied.

### 1.4 Test Suite & Kernel Guard Verification
- `swift test`: 245/245 tests in 19 suites passed.
- `swift test --parallel`: 245/245 tests in 19 suites passed.
- 10-Iteration Dual-Suite Stress Verification (`testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution`): 10/10 iterations passed (100% determinism).
- Darwin kernel guard log telemetry (`/usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "type=0x1"' --style syslog --last 10m`): Zero `type=0x1` (Mach port guard) exceptions observed.

---

## 2. Logic Chain

1. **Root Cause Resolution**:
   - The fatal `EXC_GUARD AST` (`type=0x1 flavor=0x200`, `kGUARD_EXC_INVALID_NAME`) exceptions observed in earlier iterations were triggered by deallocating already-freed port names and wiping out shared process-wide send rights.
   - Grounded in observations in Section 1.1, the atomic snapshot-and-reset in `disarmMachPortMonitoring()`, the deduplication check (`servicePort != drainedDeadPort`), and the re-validation of `mach_port_type` in `OmniBridge_RecoverMachPort` prevent invoking deallocation traps on dead or invalidated names.
2. **Host Protection & Re-entrancy Safety**:
   - Because `WatchdogSupervisor` is an actor, synchronous methods run to completion without interleaving.
   - Setting `deadNameNotifyPort = 0` and `monitoredServicePort = 0` at entry ensures that re-entrant teardown paths (e.g. from `runSupervisorLoop` or `handleTermination`) exit immediately on the guard check.
   - Guarding bootstrap lookups and cleanup behind `!config.dryRun` prevents test suites from mutating or contending for the host macOS `com.apple.dock.server` service.
3. **Packaging & Security Invariants**:
   - `build_and_sign.sh` correctly resolves products via `swift build -c release --show-bin-path`.
   - The hardened runtime option (`--options runtime`) and private SkyLight entitlement injection (`com.apple.private.skylight.universal-owner`, `com.apple.private.SkyLight.systemgestures`, `com.apple.private.SkyLight.screencapturedirect`, `com.apple.private.SkyLight.displaycontrol`) are strictly verified on the output binaries.
4. **Zero Stub & Integrity Conformance**:
   - An exhaustive search across `Sources/` revealed zero placeholder stubs, zero `TODO`/`FIXME` comments, and zero simulated logic in production paths. All C and Swift routines perform real Mach, WindowServer, and SkyLight operations.

---

## 3. Caveats

- **Virtual Memory Guard Notifications under ASan**: During AddressSanitizer execution, Darwin kernel logs record virtual memory notifications (`GUARD_TYPE_VIRT_MEMORY`, `type=0x5 flavor=0x1`). These are expected ASan shadow-memory management artifacts and do not constitute Mach port guard exceptions (`type=0x1`).
- **Signing Identity in Local Development**: The default signing identity is `"-"` (ad-hoc). In production deployment to SIP-enforced systems requiring Apple internal roots, an identity with appropriate provisioning profile or Apple certificate authority must be provided as the argument to `build_and_sign.sh`.
- No other caveats.

---

## 4. Conclusion

The implementation for Milestone 6 Iteration 3 is robust, fully conforms to the architectural specifications in `PLAN.md` and `ORIGINAL_REQUEST.md`, satisfies Swift 6 strict concurrency with zero warnings, and completely resolves all Mach port kernel guard exceptions. The packaging and codesigning script produces verified, hardened binaries with proper entitlements.

**Verdict: APPROVE**

---

## 5. Verification Method

To independently verify these findings:

1. **Compilation**:
   ```bash
   swift build -c release -Xswiftc -warnings-as-errors
   ```
2. **Packaging & Codesigning**:
   ```bash
   ./scripts/build_and_sign.sh --release
   codesign --verify --deep --strict --verbose=4 .build/out/Products/Release/omniblackd
   codesign -d --entitlements :- .build/out/Products/Release/omniblackd
   ```
3. **Parallel Test Suite & Stress Testing**:
   ```bash
   swift test --parallel
   python3 -c '
   import subprocess
   for i in range(1, 11):
       p = subprocess.run(["swift", "test", "--filter", "testFullSupervisorLoopCrashExhaustionWithBackoff|testEmpiricalCancellationLatencyDistribution"], capture_output=True, text=True)
       assert p.returncode == 0, f"Failed at iteration {i}"
   print("ALL 10 DUAL-SUITE ITERATIONS PASSED!")
   '
   ```
4. **Kernel Telemetry Audit**:
   ```bash
   /usr/bin/log show --predicate 'process == "kernel" && eventMessage CONTAINS[c] "type=0x1"' --style syslog --last 5m
   ```

### Invalidation Conditions
- Any occurrence of `EXC_GUARD AST: type=0x1` in Darwin kernel logs.
- Any codesign verification failure on `.build/out/Products/Release/omniblackd`.
- Any compiler warning under `-Xswiftc -warnings-as-errors`.
