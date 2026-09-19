# Explorer Handoff Report: Mach Port Parallel Test Race Condition Remediation

**Explorer**: `teamwork_preview_explorer_m6_r2_1`  
**Roles**: Mach Port Test Race Remediation Specialist, Teamwork Explorer  
**Working Directory**: `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/`  
**Target Recipient**: `parent` (`42de128c-5478-4b64-beea-a1026b5d2e6e`)  
**Date**: 2026-09-18  
**Handoff Type**: Hard  

---

## 1. Observation

### 1.1 Reproducing the Failure
Executing a 5-iteration parallel test loop (`python3 -c '...'` running `swift test` across all 19 test suites concurrently):
```
Run 1: PASS (exit code 0)
Run 2: FAIL (exit code 1)
Run 3: PASS (exit code 0)
Run 4: FAIL (exit code 1)
  ✘ Test "Mach IPC Stress: 100-Cycle Rapid Dead-Name Notification Creation and Recovery (Zero Leaks)" recorded an issue at MachPortDeadNameStressTests.swift:131:17: Expectation failed: kr == KERN_INVALID_NAME
  ↳ kr == KERN_INVALID_NAME → false
  ↳   kr → 0
  ↳   KERN_INVALID_NAME → 15
  ✘ Test "Mach IPC Stress: 100-Cycle Rapid Dead-Name Notification Creation and Recovery (Zero Leaks)" recorded an issue at MachPortDeadNameStressTests.swift:140:17: Expectation failed: kr == KERN_INVALID_NAME
  ↳ kr == KERN_INVALID_NAME → false
  ↳   kr → 0
  ↳   KERN_INVALID_NAME → 15
Run 5: PASS (exit code 0)
```
- Total runs: 5
- Failures: 2 (40%–60% non-deterministic failure rate)
- Failure locations:
  - `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift:131:17`
  - `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift:140:17`
- In both failure points, `kr == 0` (`KERN_SUCCESS`) while `KERN_INVALID_NAME == 15`.

### 1.2 Inspection of Lines 121–143 in `MachPortDeadNameStressTests.swift`
Direct view of lines 121–143:
```swift
121:         // 10. Post-stress kernel namespace leak verification
122:         let finalPorts = getActiveTaskPorts()
123: 
124:         // Verify none of the 100 targetSend ports linger as dead names
125:         for deadPort in targetSendPorts {
126:             if let activeType = finalPorts[deadPort] {
127:                 #expect(!OmniBridge_IsDeadNameType(activeType), "Target port \(deadPort) lingering as DEAD_NAME!")
128:             } else {
129:                 var ptype: mach_port_type_t = 0
130:                 let kr = mach_port_type(mach_task_self_, deadPort, &ptype)
131:                 #expect(kr == KERN_INVALID_NAME)
132:             }
133:         }
134:         for notifyPort in notifyReceivePorts {
135:             if let activeType = finalPorts[notifyPort] {
136:                 #expect(!OmniBridge_IsDeadNameType(activeType), "Notify port \(notifyPort) lingering as DEAD_NAME!")
137:             } else {
138:                 var ptype: mach_port_type_t = 0
139:                 let kr = mach_port_type(mach_task_self_, notifyPort, &ptype)
140:                 #expect(kr == KERN_INVALID_NAME)
141:             }
142:         }
143:     }
```

### 1.3 Inspection of Lines 295–302 in `MachPortDeadNameStressTests.swift`
Direct view of lines 295–302 (`testConcurrent100CycleDeadNameCreationAndRecovery`):
```swift
295:         // Verify none of the completed ports linger as DEAD_NAME in the task namespace
296:         let finalPorts = getActiveTaskPorts()
297:         for port in completedCycles {
298:             if let activeType = finalPorts[port] {
299:                 #expect(!OmniBridge_IsDeadNameType(activeType), "Port \(port) lingering as DEAD_NAME")
300:             }
301:         }
302:     }
```

### 1.4 Inspection of Patch Application
Running `git apply --check /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/mach_port_race_remediation.patch`:
- Exit code: 0 (applies cleanly with zero rejected hunks).

---

## 2. Logic Chain

1. **Premise 1 (Kernel Freelist Recycling)**:
   In Darwin/XNU Mach IPC, when a port right is deallocated or recovered to 0 references (as done in lines 97 and 101 of each iteration), the 32-bit integer name is returned to the `is_table` freelist of `mach_task_self_`. When another thread in the same process requests a port right (e.g. `mach_port_allocate`), the kernel immediately recycles names from this freelist.

2. **Premise 2 (Atomic Snapshot Semantics)**:
   `getActiveTaskPorts()` (lines 16–46) calls `mach_port_names(mach_task_self_, ...)`. This system call atomically dumps all active port names and types held by the task at time $t_0$.
   - If a port name is NOT in `finalPorts`, it did not exist in the task at $t_0$. It was completely deallocated.
   - If a port name IS in `finalPorts`, it was present in the task at $t_0$.

3. **Premise 3 (TOCTOU Race Window)**:
   When `deadPort` is not in `finalPorts`, the execution enters the `else` block (line 128 / 137). As the loop executes across 200 total ports, several milliseconds elapse. During this interval, concurrent test suites running on other worker threads allocate new Mach ports. The XNU kernel reassigns the recycled integer name `deadPort` to a newly allocated port.
   When line 130 or 139 executes at $t_1 > t_0$, calling `mach_port_type(mach_task_self_, deadPort, &ptype)`, the port is now valid.
   Therefore, `mach_port_type` returns `KERN_SUCCESS` (`kr == 0`), causing `#expect(kr == KERN_INVALID_NAME)` (`0 == 15`) to fail.

4. **Premise 4 (Consistency with Existing Codebase)**:
   In lines 296–301 (`testConcurrent100CycleDeadNameCreationAndRecovery`), the author did NOT include an `else` branch. It merely checks `if let activeType = finalPorts[port] { #expect(!OmniBridge_IsDeadNameType(activeType)) }`.
   Absence from the atomic `finalPorts` snapshot is sufficient proof of deallocation.
   Presence in `finalPorts` verifies that if the integer name was recycled, it does not linger with type `DEAD_NAME`.

5. **Deduction & Action**:
   Removing lines 128–132 and lines 137–141 eliminates the secondary syscall on already-absent port names, closing the TOCTOU window completely while maintaining 100% leak detection rigor.

---

## 3. Caveats

1. **Test 2 Observation (`test100PortBurstDeadNameFloodingOnSharedNotifyPort`)**:
   Lines 194–204 in test 2 check `mach_port_type(mach_task_self_, sendRight, &ptype) == KERN_INVALID_NAME` directly for 100 ports without `getActiveTaskPorts()`. Although test 2 did not trigger during our 5-iteration reproduction (it ran cleanly in 100% of runs), we documented a defense-in-depth recommendation in `port_race_fix_plan.md` to harden it with `kr == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype)` if desired.
2. **Worker Role Adherence**:
   As an explorer, this investigation is read-only. The source code in `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift` was NOT modified directly. The concrete remediation plan is saved in `port_race_fix_plan.md` and the machine-applicable patch is saved in `mach_port_race_remediation.patch` for the implementer/worker to apply.

---

## 4. Conclusion

The intermittent test failure in `MachPortDeadNameStressTests.swift:131, 140` is a deterministic consequence of calling `mach_port_type` on deallocated port names after taking an atomic `getActiveTaskPorts()` snapshot during concurrent multi-threaded test execution.

**Actionable Plan**:
Apply the patch in `/Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/mach_port_race_remediation.patch` to remove the racy `else` branches in lines 128–132 and 137–141, aligning the test with lines 296–301.

---

## 5. Verification Method

1. **Apply the Patch**:
   ```bash
   git apply /Users/barut/OmniBlack/.agents/teamwork_preview_explorer_m6_r2_1/mach_port_race_remediation.patch
   ```

2. **Verify 5-Iteration Parallel Stability**:
   ```bash
   python3 -c '
   import subprocess
   for i in range(5):
       res = subprocess.run(["swift", "test"], capture_output=True, text=True)
       status = "PASS" if res.returncode == 0 else "FAIL"
       print(f"Run {i+1}: {status} (exit code {res.returncode})")
   '
   ```
   *Expected Result*: All 5 runs pass with exit code 0 (`PASS`).

3. **Verify Release Build**:
   ```bash
   swift build -c release -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Clean build with 0 warnings, 0 errors.

4. **Invalidation Condition**:
   If any run in the 5-iteration test loop fails on exit code 1 with expectation failure in `MachPortDeadNameStressTests`, the fix would be invalidated.
