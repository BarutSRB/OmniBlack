# Remediation Plan: Mach Port Test TOCTOU Race Condition

**Target File**: `Tests/OmniCoreTests/MachPortDeadNameStressTests.swift`  
**Target Lines**: Lines 124–142  
**Author**: `teamwork_preview_explorer_m6_r2_1`  
**Date**: 2026-09-18  

---

## 1. Executive Summary

During Milestone 6 testing, `swift test` exhibited an intermittent 60% failure rate under parallel multi-suite execution. The failure occurred exclusively in `MachPortDeadNameStressTests.swift:131, 140` with verbatim failure:
```
Expectation failed: kr == KERN_INVALID_NAME
↳ kr == KERN_INVALID_NAME → false
↳   kr → 0
↳   KERN_INVALID_NAME → 15
```

This failure is caused by a textbook **Time-of-Check to Time-of-Use (TOCTOU)** race condition between the atomic snapshot taken by `getActiveTaskPorts()` and subsequent `mach_port_type()` syscalls in the `else` branches of lines 128–132 and 137–141. Under parallel test execution, other test suites allocate Mach ports from the Darwin XNU kernel freelist, recycling recently deallocated integer port names.

Removing the redundant and racy `else` branches brings lines 124–142 into exact architectural consistency with lines 296–301 in the same file, eliminating the race condition entirely while preserving full leak-detection rigor.

---

## 2. Root Cause Analysis (XNU Kernel & Concurrency Mechanics)

### 2.1 XNU Mach IPC Space & Freelists
In macOS (Darwin/XNU), a process's Mach port namespace is managed via `ipc_space` table entries (`ipc_entry_t`). When a Mach port is deallocated via `mach_port_deallocate`, `mach_port_mod_refs`, or `OmniBridge_RecoverMachPort`:
1. The reference count drops to zero.
2. The port name (a 32-bit integer `mach_port_name_t`) is returned to the `is_table` freelist (`ie_bits` marked free, linked into the task's free entry list).
3. Any subsequent Mach port allocation (`mach_port_allocate`, `mach_port_extract_right`, `bootstrap_check_in`, etc.) within that task immediately pops an entry from the head of this freelist to reuse the integer name.

### 2.2 The TOCTOU Window in Lines 121–142
In `test100CycleSequentialDeadNameNotificationAndRecovery`:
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
```

1. **At timestamp $t_0$ (Line 122)**:
   `getActiveTaskPorts()` calls `mach_port_names(mach_task_self_, ...)`. This is an atomic kernel system call that queries the active `ipc_entry` table and returns a dictionary snapshot of all active ports and their right types currently held by the task.
   - If `deadPort` was properly deallocated, `finalPorts[deadPort]` is `nil`.
   - The test enters the `else` branch (lines 128, 137).

2. **Between $t_0$ and $t_1$ (Race Window)**:
   The loop iterates through 100 `targetSendPorts` and 100 `notifyReceivePorts` (200 iterations total).
   Concurrently, 18 other test suites (`MachIPCConcurrencyTests`, `MachIPCTests`, `WatchdogSupervisorBackoffTests`, `SpaceManagerTests`) are running on other threads in the same process.
   These suites call `OmniBridge_AllocateReceivePort()`, `mach_port_allocate()`, etc.
   The XNU kernel allocates recycled port names from the freelist. If it recycles one of the integer names from `targetSendPorts` or `notifyReceivePorts`, that integer name is now a valid Mach port in the task table!

3. **At timestamp $t_1$ (Lines 130, 139)**:
   The test calls `mach_port_type(mach_task_self_, deadPort, &ptype)`.
   Because the kernel has recycled `deadPort` into an active port, `mach_port_type` returns `KERN_SUCCESS` (`kr == 0`).
   Line 131 asserts `#expect(kr == KERN_INVALID_NAME)` (`0 == 15`), which fails!

---

## 3. Pattern Consistency Analysis: Lines 296–301

In the same file (`Tests/OmniCoreTests/MachPortDeadNameStressTests.swift`), lines 295–302 implement the post-stress port table verification for `testConcurrent100CycleDeadNameCreationAndRecovery`:

```swift
295:         // Verify none of the completed ports linger as DEAD_NAME in the task namespace
296:         let finalPorts = getActiveTaskPorts()
297:         for port in completedCycles {
298:             if let activeType = finalPorts[port] {
299:                 #expect(!OmniBridge_IsDeadNameType(activeType), "Port \(port) lingering as DEAD_NAME")
300:             }
301:         }
```

### Why Lines 296–301 are Structurally Immune to TOCTOU:
1. **Single Source of Truth**: The snapshot `finalPorts` is taken atomically at one instant.
2. **Absence Equals Deallocated**: If `finalPorts[port]` is `nil`, the port was not present in the task's IPC table at the time of the snapshot. It was already deallocated. No subsequent kernel syscall is performed.
3. **Presence Checks for Dead-Name Leak**: If `finalPorts[port]` is present, it means the name exists in the table (either because it leaked or because another thread already recycled it). Checking `!OmniBridge_IsDeadNameType(activeType)` verifies that it is NOT a leaked dead-name right. If another thread recycled it, its type is `MACH_PORT_TYPE_RECEIVE` or `MACH_PORT_TYPE_SEND`, which passes. If our test failed to clean it up, its type is `MACH_PORT_TYPE_DEAD_NAME`, which fails with an informative assertion.
4. **Zero Additional Syscalls**: By avoiding any post-snapshot `mach_port_type()` calls, there is zero possibility of observing state transitions that occurred after the snapshot.

---

## 4. Rigor Preservation (Zero-Leak Guarantee)

Does removing the `else` branch reduce test rigor?
**No. In fact, it strictly increases correctness.**

1. **Step 9 inside the loop already verified invalidation**:
   In lines 104–119 of the same test, each individual port's invalidation is asserted immediately upon deallocation on every single iteration:
   ```swift
   var targetType: mach_port_type_t = 0
   let krTargetType = mach_port_type(mach_task_self_, targetSend, &targetType)
   #expect(krTargetType == KERN_INVALID_NAME, ...)
   ```
2. **Step 10 is a namespace leak sweep**:
   The purpose of Step 10 is to verify that after all 100 cycles complete, no ports linger as `DEAD_NAME` in the task namespace.
3. **Absence from `mach_port_names` is authoritative**:
   In Mach IPC, `mach_port_names` enumerates 100% of the port names held by the task. If a port name is not in the array returned by `mach_port_names`, it is not in the task's IPC table. Testing `mach_port_type` after confirming absence from `mach_port_names` was completely redundant and introduced the race window.

---

## 5. Concrete Remediation Diff Patch

### Patch Target
`Tests/OmniCoreTests/MachPortDeadNameStressTests.swift`

### Unified Diff

```diff
--- a/Tests/OmniCoreTests/MachPortDeadNameStressTests.swift
+++ b/Tests/OmniCoreTests/MachPortDeadNameStressTests.swift
@@ -125,18 +125,10 @@
         for deadPort in targetSendPorts {
             if let activeType = finalPorts[deadPort] {
                 #expect(!OmniBridge_IsDeadNameType(activeType), "Target port \(deadPort) lingering as DEAD_NAME!")
-            } else {
-                var ptype: mach_port_type_t = 0
-                let kr = mach_port_type(mach_task_self_, deadPort, &ptype)
-                #expect(kr == KERN_INVALID_NAME)
             }
         }
         for notifyPort in notifyReceivePorts {
             if let activeType = finalPorts[notifyPort] {
                 #expect(!OmniBridge_IsDeadNameType(activeType), "Notify port \(notifyPort) lingering as DEAD_NAME!")
-            } else {
-                var ptype: mach_port_type_t = 0
-                let kr = mach_port_type(mach_task_self_, notifyPort, &ptype)
-                #expect(kr == KERN_INVALID_NAME)
             }
         }
```

### Before vs After Code Comparison

#### Before (`MachPortDeadNameStressTests.swift:124–143`):
```swift
        // Verify none of the 100 targetSend ports linger as dead names
        for deadPort in targetSendPorts {
            if let activeType = finalPorts[deadPort] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Target port \(deadPort) lingering as DEAD_NAME!")
            } else {
                var ptype: mach_port_type_t = 0
                let kr = mach_port_type(mach_task_self_, deadPort, &ptype)
                #expect(kr == KERN_INVALID_NAME)
            }
        }
        for notifyPort in notifyReceivePorts {
            if let activeType = finalPorts[notifyPort] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Notify port \(notifyPort) lingering as DEAD_NAME!")
            } else {
                var ptype: mach_port_type_t = 0
                let kr = mach_port_type(mach_task_self_, notifyPort, &ptype)
                #expect(kr == KERN_INVALID_NAME)
            }
        }
```

#### After (`MachPortDeadNameStressTests.swift:124–135`):
```swift
        // Verify none of the 100 targetSend ports linger as dead names
        for deadPort in targetSendPorts {
            if let activeType = finalPorts[deadPort] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Target port \(deadPort) lingering as DEAD_NAME!")
            }
        }
        for notifyPort in notifyReceivePorts {
            if let activeType = finalPorts[notifyPort] {
                #expect(!OmniBridge_IsDeadNameType(activeType), "Notify port \(notifyPort) lingering as DEAD_NAME!")
            }
        }
```

---

## 6. Proactive Defense-in-Depth Observation (Test 2)

As an additional observation, in `test100PortBurstDeadNameFloodingOnSharedNotifyPort()` (lines 194–199):
```swift
        // 4. Verify all 100 ports transitioned to KERN_INVALID_NAME
        for sendRight in targetSendPorts {
            var ptype: mach_port_type_t = 0
            let kr = mach_port_type(mach_task_self_, sendRight, &ptype)
            #expect(kr == KERN_INVALID_NAME, "Port \(sendRight) must be KERN_INVALID_NAME")
        }
```
While this test did not fail during the 5-iteration reproduction (because it runs in a single short burst), it could theoretically experience a similar race under high concurrent load if another suite allocates a port during the loop. If desired, it can be hardened similarly using `kr == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype)` (as in `WatchdogSupervisorBackoffTests.swift:399`) or via `getActiveTaskPorts()`. However, the critical defect that caused the 60% failure reported by Reviewer 1 is exclusively the `else` branch in lines 128–132 and 137–141.

---

## 7. Verification Procedure

To verify this fix once applied:

1. **Multi-Iteration Parallel Stress Test (5x consecutive)**:
   ```bash
   python3 -c '
   import subprocess
   for i in range(5):
       res = subprocess.run(["swift", "test"], capture_output=True, text=True)
       status = "PASS" if res.returncode == 0 else "FAIL"
       print(f"Run {i+1}: {status} (exit code {res.returncode})")
   '
   ```
   *Expected Result*: 5 out of 5 runs PASS (exit code 0).

2. **Isolated Suite Run**:
   ```bash
   swift test --filter MachPortDeadNameStressTests
   ```
   *Expected Result*: All 5 tests pass in < 0.05s.

3. **Release Build & Strict Concurrency Verification**:
   ```bash
   swift build -c release -Xswiftc -warnings-as-errors
   ```
   *Expected Result*: Clean build with 0 warnings, 0 errors.
