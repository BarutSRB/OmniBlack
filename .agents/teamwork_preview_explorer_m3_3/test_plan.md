# Milestone 3 Test Suite Design: Watchdog Exponential Backoff & Fault Resilience (Requirement R5)
**Author**: `teamwork_preview_explorer_m3_3` (Test Suite Architect / Teamwork Explorer)  
**Date**: September 18, 2026  
**Workspace**: `/Users/barut/OmniBlack`  
**Target Requirement**: R5 (Watchdog Exponential Backoff & Fault Resilience)  
**Primary Test Target**: `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift`  

---

## 1. Executive Summary & Strategy

Requirement R5 of the authoritative user request mandates:
1. True exponential backoff in `WatchdogSupervisor.swift` during rapid crash restarts (e.g. $1\text{s} \to 2\text{s} \to 4\text{s} \to 8\text{s}$ up to `maxBackoffSeconds`) before triggering Apple Dock restoration fallback.
2. Dead-name Mach port deallocation logic cleanly executed on unexpected daemon termination with zero port leaks.
3. Strict concurrency compliance under Swift 6 (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`).

### Test Architecture Strategy
A major engineering challenge in testing backoff logic is avoiding test suite bloat:
- If a test suite literally waits $1\text{s} + 2\text{s} + 4\text{s} + 8\text{s} = 15\text{s}$ per test, `swift test` runtime increases by orders of magnitude (currently all 164 tests run in $\approx 0.35\text{s}$).
- Conversely, testing only mocked functions without real OS asynchronous delays fails to verify genuine runtime concurrency, actor reentrancy, and signal interruption.

To achieve **100% rigorous validation with zero latency compromise**, this test plan employs a **dual-tier testing architecture**:
1. **Tier 1: Instantaneous Pure Mathematical & State Verification ($< 0.005\text{s}$)**:
   - Validates the exponential backoff calculation:
     $$\Delta t(n) = \min\left(t_{\max}, t_{\text{initial}} \cdot \gamma^{n-1}\right)$$
   - Validates default production parameters ($1.0\text{s} \to 2.0\text{s} \to 4.0\text{s} \to 8.0\text{s}$ ceiling) for any $n \in [1, 100]$.
   - Validates immediate bypass when backoff is disabled or zero.
2. **Tier 2: Wall-Clock Scaled Asynchronous OS Scheduling Tests ($\approx 0.35\text{s}$)**:
   - Configured with scaled testing intervals: $t_{\text{initial}} = 0.05\text{s}$, $\gamma = 2.0$, $t_{\max} = 0.20\text{s}$.
   - Tests real asynchronous suspension via `Task.sleep`, actor message dispatch, process spawning, and tolerance-bounded wall-clock timing:
     - Attempt 1: $[45\text{ms}, 90\text{ms}]$
     - Attempt 2: $[90\text{ms}, 160\text{ms}]$
     - Attempt 3: $[180\text{ms}, 280\text{ms}]$
3. **Tier 3: Mach Port Lifecycle & Kernel IPC Deallocation ($< 0.05\text{s}$)**:
   - Direct inspection of Mach task space using `mach_port_type` and reference modification.
   - Verification that dead port names transition from `MACH_PORT_TYPE_DEAD_NAME` to `KERN_INVALID_NAME` (reference count 0).
   - 100-cycle high-churn leak check verifying that zero dead port names linger in the Darwin kernel task table.
4. **Tier 4: Clean Cancellation & Sleep Interruption ($< 0.10\text{s}$)**:
   - Verification that requesting clean shutdown (`requestCleanShutdown()`) or cancelling the enclosing `Task` while the supervisor is suspended in an 8-second backoff sleep interrupts the sleep **immediately** ($< 100\text{ms}$), exiting with code 0 without hanging or spawning zombie daemons.

Total execution time for the entire 11-test suite: **$< 0.85\text{s}$**.

---

## 2. Audit of Existing Watchdog Tests (`Phase5IntegrationTests.swift`)

In `Tests/OmniCoreTests/Phase5IntegrationTests.swift:520-760`:
- `testWatchdogCleanExit`: Tests normal exit code 0 (`dryRun: true`).
- `testWatchdogAbnormalExit`: Tests exit code 42 (`dryRun: true`).
- `testWatchdogSignalTermination`: Tests SIGKILL handling.
- `testWatchdogAutoRestartBudgetExhaustion`: Simulates 3 crashes with `maxRestarts: 2`.
- `testFailSafeMachProbingAndRecovery`: Tests `FailSafeRecovery.probeMachService` and `recoverMachPort`.
- `testFailSafeNamedServiceRecoveryWithNullPort`: Tests named recovery with port 0.
- `testWatchdogSupervisorFullLoopCrashBudget`: Runs `runSupervisorLoop()` with `maxRestarts: 3`.
- `testWatchdogSupervisorCleanShutdownViaSignal`: Spawns `/bin/sleep 30` and triggers clean shutdown.
- `testWatchdogSupervisorLaunchFailure`: Tests non-existent binary path.

### Critical Finding: Existing Tests Compatibility
In `testWatchdogAutoRestartBudgetExhaustion` and `testWatchdogSupervisorFullLoopCrashBudget`, `WatchdogConfig` uses default backoff parameters. If `WatchdogConfig` is modified to default to `initialBackoffSeconds = 1.0`, those existing tests would execute real 1s + 2s + 4s sleeps, causing the test suite to slow down by 10+ seconds!

**Preservation Mandate**:
1. When `WatchdogConfig` defaults are added (`initialBackoffSeconds = 1.0`), existing tests in `Phase5IntegrationTests.swift` that do not specifically test timing should explicitly specify `initialBackoffSeconds: 0.0` (or `initialBackoffSeconds: 0.01`), OR
2. In `WatchdogSupervisor.swift`, if `config.dryRun == true`, `initialBackoffSeconds` can be scaled or skipped unless explicitly overridden.
3. The dedicated suite `WatchdogSupervisorBackoffTests.swift` tests the backoff functionality in complete isolation.

---

## 3. Detailed Test Specification Matrix

| Test Identifier | Test Target / Functionality | Timing / Parameters | Expected Observable Behavior |
| :--- | :--- | :--- | :--- |
| **T1: Mathematical Progression** | `supervisor.backoffDelay(forAttempt:)` arithmetic calculation | Base 1.0s, Mult 2.0, Max 8.0s (0 wall-clock wait) | $n=1 \to 1.0\text{s}$, $n=2 \to 2.0\text{s}$, $n=3 \to 4.0\text{s}$, $n=4 \to 8.0\text{s}$, $n=5 \to 8.0\text{s}$, $n=100 \to 8.0\text{s}$. |
| **T2: Wall-Clock Scaled Backoff** | Real asynchronous `handleTermination` backoff sleep progression | Base 0.05s, Mult 2.0, Max 1.0s, MaxRestarts 3 | $\Delta t_1 \in [0.045, 0.090]\text{s}$, $\Delta t_2 \in [0.090, 0.160]\text{s}$, $\Delta t_3 \in [0.180, 0.280]\text{s}$. Ratio $\sim 2.0$. |
| **T3: Ceiling Capping** | Delay strictly capped at `maxBackoffSeconds` | Base 0.04s, Mult 2.0, Max 0.07s | Attempt 1: $\approx 0.04\text{s}$; Attempts 2, 3, 4: all capped at $\approx 0.07\text{s}$ ($\le 0.10\text{s}$). |
| **T4: Budget Exhaustion Fallback** | `maxRestarts` exceeded triggers immediate Dock fallback | MaxRestarts 2, Base 0.05s | Attempts 1 & 2 sleep and return `true`; Attempt 3 has **0ms delay**, returns `false`, triggers Dock restore. |
| **T5: Full Loop Crash Budget** | End-to-end `runSupervisorLoop()` with child crashes | MaxRestarts 2, Base 0.02s, Mult 2.0, Max 0.1s | Executes 2 restarts with backoff, exits on 3rd crash with child exit code 33. |
| **T6: Sliding Window Reset** | Budget & backoff reset when crash occurs after window | Window 0.15s, Base 0.05s | Crash 1 at $t_0$ ($\Delta t_1 \approx 0.05\text{s}$); sleep 0.20s; Crash 2 delay is $\approx 0.05\text{s}$ (reset to attempt 1). |
| **T7: Zero Backoff Bypass** | `initialBackoffSeconds: 0.0` completely bypasses sleep | Base 0.0s | 3 consecutive crashes take $< 5\text{ms}$ total. |
| **T8: Dead Port Deallocation** | Single Mach dead port cleanup via `recoverMachPort` | Monitored port invalidated | Port type is `DEAD_NAME` before recovery; returns `KERN_INVALID_NAME` after recovery. Zero port leak. |
| **T9: High-Volume Dead Port Stress** | 100-cycle rapid allocation and recovery stress loop | 100 iterations | All 100 dead port names deallocated; zero dead names remain in task IPC space. |
| **T10: Interruption on Shutdown** | Backoff sleep interrupted on `requestCleanShutdown()` | Base 15.0s (deliberate long sleep) | Shutdown requested 30ms into sleep; loop completes in $< 100\text{ms}$ returning code 0. |
| **T11: Task Cooperative Cancellation**| Swift Task cancellation during backoff sleep | Base 15.0s, `loopTask.cancel()` | Catches `CancellationError`; terminates in $< 100\text{ms}$ cleanly. |

---

## 4. Complete Drop-In Test Implementation Code

Below is the production-ready Swift code for `Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift`. It conforms strictly to Swift 6 strict concurrency, uses Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`), and requires zero external dependencies.

```swift
// =============================================================================
// Tests/OmniCoreTests/WatchdogSupervisorBackoffTests.swift
// OmniBlack: Milestone 3 — Watchdog Exponential Backoff & Fault Resilience Tests
// =============================================================================

import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Milestone 3: Watchdog Supervisor Exponential Backoff & Fault Resilience Tests", .serialized)
struct WatchdogSupervisorBackoffTests {

    // MARK: - 1. Timing Progression & Mathematical Calculations

    @Test("Watchdog: Mathematical Exponential Backoff Progression and Ceiling Capping")
    func testMathematicalBackoffProgression() async {
        // Production default configuration: initial 1.0s, multiplier 2.0, max 8.0s
        let config = WatchdogConfig(
            initialBackoffSeconds: 1.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 8.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Attempt <= 0 must yield 0.0s delay
        #expect(await supervisor.backoffDelay(forAttempt: 0) == 0.0)
        #expect(await supervisor.backoffDelay(forAttempt: -1) == 0.0)

        // Exponential progression: 1s -> 2s -> 4s -> 8s
        #expect(await supervisor.backoffDelay(forAttempt: 1) == 1.0)
        #expect(await supervisor.backoffDelay(forAttempt: 2) == 2.0)
        #expect(await supervisor.backoffDelay(forAttempt: 3) == 4.0)
        #expect(await supervisor.backoffDelay(forAttempt: 4) == 8.0)

        // Ceiling capping: Attempts > 4 must plateau at 8.0s
        #expect(await supervisor.backoffDelay(forAttempt: 5) == 8.0)
        #expect(await supervisor.backoffDelay(forAttempt: 10) == 8.0)
        #expect(await supervisor.backoffDelay(forAttempt: 100) == 8.0)

        // Custom parameters: Base 0.5s, Multiplier 3.0, Max 10.0s
        let customConfig = WatchdogConfig(
            initialBackoffSeconds: 0.5,
            backoffMultiplier: 3.0,
            maxBackoffSeconds: 10.0
        )
        let customSupervisor = WatchdogSupervisor(config: customConfig)
        #expect(await customSupervisor.backoffDelay(forAttempt: 1) == 0.5)
        #expect(await customSupervisor.backoffDelay(forAttempt: 2) == 1.5)
        #expect(await customSupervisor.backoffDelay(forAttempt: 3) == 4.5)
        #expect(await customSupervisor.backoffDelay(forAttempt: 4) == 10.0) // Capped (13.5 -> 10.0)
    }

    @Test("Watchdog: Wall-Clock Scaled Backoff Timing Progression (0.05s -> 0.10s -> 0.20s)")
    func testWallClockScaledBackoffProgression() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 0.05,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 1.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Attempt 1: Expected ~0.05s
        let t1Start = clock.now
        let restarted1 = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d1 = t1Start.duration(to: clock.now)
        #expect(restarted1 == true)
        let s1 = Double(d1.components.seconds) + Double(d1.components.attoseconds) * 1e-18
        #expect(s1 >= 0.045 && s1 <= 0.095, "Attempt 1 duration (\(s1)s) must be in [0.045s, 0.095s]")

        // Attempt 2: Expected ~0.10s
        let t2Start = clock.now
        let restarted2 = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d2 = t2Start.duration(to: clock.now)
        #expect(restarted2 == true)
        let s2 = Double(d2.components.seconds) + Double(d2.components.attoseconds) * 1e-18
        #expect(s2 >= 0.090 && s2 <= 0.165, "Attempt 2 duration (\(s2)s) must be in [0.090s, 0.165s]")

        // Attempt 3: Expected ~0.20s
        let t3Start = clock.now
        let restarted3 = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d3 = t3Start.duration(to: clock.now)
        #expect(restarted3 == true)
        let s3 = Double(d3.components.seconds) + Double(d3.components.attoseconds) * 1e-18
        #expect(s3 >= 0.180 && s3 <= 0.290, "Attempt 3 duration (\(s3)s) must be in [0.180s, 0.290s]")

        // Progression validation
        #expect(s2 > s1, "Attempt 2 delay must exceed Attempt 1 delay")
        #expect(s3 > s2, "Attempt 3 delay must exceed Attempt 2 delay")
    }

    // MARK: - 2. Capping & Budget Exhaustion

    @Test("Watchdog: Wall-Clock Backoff Ceiling Capping at maxBackoffSeconds")
    func testBackoffCeilingCapping() async {
        let clock = ContinuousClock()
        let maxCap = 0.07
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 4,
            restartWindowSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 0.04,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: maxCap
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Attempt 1: uncapped (0.04s)
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))

        // Attempt 2: 0.04 * 2 = 0.08 -> capped to 0.07s
        let t2Start = clock.now
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d2 = t2Start.duration(to: clock.now)
        let s2 = Double(d2.components.seconds) + Double(d2.components.attoseconds) * 1e-18
        #expect(s2 >= 0.060 && s2 <= 0.110, "Attempt 2 must plateau near cap (\(s2)s)")

        // Attempt 3: 0.04 * 4 = 0.16 -> capped to 0.07s
        let t3Start = clock.now
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d3 = t3Start.duration(to: clock.now)
        let s3 = Double(d3.components.seconds) + Double(d3.components.attoseconds) * 1e-18
        #expect(s3 >= 0.060 && s3 <= 0.110, "Attempt 3 must plateau near cap (\(s3)s)")
        #expect(s3 < 0.150, "Attempt 3 must NOT execute uncapped delay of 0.16s")
    }

    @Test("Watchdog: Budget Exhaustion Triggers Immediate Zero-Delay Dock Fallback")
    func testBudgetExhaustionAndImmediateDockFallback() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 2,
            restartWindowSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 0.05,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 1.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Crash 1: restarts with backoff
        let r1 = await supervisor.handleTermination(.abnormalExit(code: 1))
        #expect(r1 == true)

        // Crash 2: restarts with backoff
        let r2 = await supervisor.handleTermination(.abnormalExit(code: 1))
        #expect(r2 == true)

        // Crash 3: Budget (2) exhausted! Must NOT sleep before failing over to Dock
        let tExhaustStart = clock.now
        let r3 = await supervisor.handleTermination(.abnormalExit(code: 1))
        let dExhaust = tExhaustStart.duration(to: clock.now)
        let sExhaust = Double(dExhaust.components.seconds) + Double(dExhaust.components.attoseconds) * 1e-18

        #expect(r3 == false, "Must return false when restart budget is exhausted")
        #expect(sExhaust < 0.025, "Budget exhaustion must take 0ms backoff delay (took \(sExhaust)s)")

        let history = await supervisor.recoveryHistory
        #expect(history.contains(.exhaustedRetries(totalAttempts: 2)))
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("Watchdog: Full Supervisor Loop Survives Consecutive Crashes with Backoff Until Exit")
    func testFullSupervisorLoopCrashExhaustionWithBackoff() async throws {
        let clock = ContinuousClock()
        let maxRetries = 2
        let supervisor = WatchdogSupervisor(config: WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 33"],
            autoRestart: true,
            maxRestarts: maxRetries,
            restartWindowSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 0.02,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 0.1
        ))

        let tStart = clock.now
        let finalExitCode = await supervisor.runSupervisorLoop()
        let dTotal = tStart.duration(to: clock.now)
        let sTotal = Double(dTotal.components.seconds) + Double(dTotal.components.attoseconds) * 1e-18

        #expect(finalExitCode == 33, "Supervisor must exit with child's abnormal exit code upon budget exhaustion")
        // Expected cumulative backoff: 0.02s + 0.04s = ~0.06s
        #expect(sTotal >= 0.055 && sTotal <= 0.250, "Total loop runtime (\(sTotal)s) must reflect backoff sum")

        let history = await supervisor.recoveryHistory
        let restarts = history.filter {
            if case .restarted = $0 { return true }
            return false
        }
        #expect(restarts.count == maxRetries)
        #expect(history.contains(.exhaustedRetries(totalAttempts: maxRetries)))
        #expect(history.contains(.restoredDock(success: true)))
    }

    @Test("Watchdog: Sliding Window Expiration Resets Attempt Counter and Delay")
    func testSlidingWindowBudgetReset() async throws {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 2,
            restartWindowSeconds: 0.12, // Short sliding window
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 0.04,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 1.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Crash 1: Attempt 1
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        #expect((await supervisor.restartTimestamps).count == 1)

        // Sleep long enough to slide past the 0.12s window
        try await Task.sleep(nanoseconds: 150_000_000) // 150ms

        // Crash 2: Since > 0.12s elapsed, Crash 1 must be pruned. Attempt resets to 1!
        let t2Start = clock.now
        let r2 = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d2 = t2Start.duration(to: clock.now)
        let s2 = Double(d2.components.seconds) + Double(d2.components.attoseconds) * 1e-18

        #expect(r2 == true)
        #expect((await supervisor.restartTimestamps).count == 1, "Timestamp list must be pruned to 1 entry")
        // Must execute attempt 1 delay (~0.04s), NOT attempt 2 delay (~0.08s)
        #expect(s2 >= 0.035 && s2 <= 0.075, "Delay must reset to initialBackoffSeconds (\(s2)s)")
    }

    @Test("Watchdog: Zero Backoff Configuration Bypasses Asynchronous Sleep")
    func testZeroBackoffConfigurationBypassesSleep() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 0.0 // Zero backoff for instant testing
        )
        let supervisor = WatchdogSupervisor(config: config)

        let tStart = clock.now
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d = tStart.duration(to: clock.now)
        let s = Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18

        #expect(s < 0.020, "Zero backoff must execute in under 20ms total (took \(s)s)")
    }

    // MARK: - 3. Mach Dead Port Deallocation & Namespace Cleanup

    @Test("Mach Port Recovery: Dead Port Right Relinquishment Leaves Zero Leaks")
    func testMachDeadPortDeallocationZeroLeaks() {
        // 1. Allocate a local Mach receive port
        let rxPort = OmniBridge_AllocateReceivePort()
        #expect(rxPort != 0 && rxPort != MACH_PORT_NULL)

        // 2. Extract a send right to that port
        var sendRight: mach_port_t = MACH_PORT_NULL
        var acquiredType: mach_msg_type_name_t = 0
        let krExtract = mach_port_extract_right(
            mach_task_self_,
            rxPort,
            mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND),
            &sendRight,
            &acquiredType
        )
        #expect(krExtract == KERN_SUCCESS)
        #expect(sendRight != MACH_PORT_NULL)

        // 3. Destroy receive right (simulates daemon crashing/terminating)
        let krDeallocRx = OmniBridge_DeallocateReceivePort(rxPort)
        #expect(krDeallocRx == KERN_SUCCESS)

        // 4. Verify sendRight has transitioned into a DEAD NAME
        var ptypeBefore: mach_port_type_t = 0
        let krTypeBefore = mach_port_type(mach_task_self_, sendRight, &ptypeBefore)
        #expect(krTypeBefore == KERN_SUCCESS)
        #expect((ptypeBefore & MACH_PORT_TYPE_DEAD_NAME) != 0, "Port right must become DEAD_NAME")

        // 5. Invoke FailSafeRecovery to clean dead name right
        let recStatus = FailSafeRecovery.recoverMachPort("org.omniblack.test.deadport", port: sendRight)
        #expect(recStatus == KERN_SUCCESS)

        // 6. Verify sendRight is fully deallocated from Mach task namespace
        var ptypeAfter: mach_port_type_t = 0
        let krTypeAfter = mach_port_type(mach_task_self_, sendRight, &ptypeAfter)
        #expect(krTypeAfter == KERN_INVALID_NAME || (ptypeAfter & MACH_PORT_TYPE_DEAD_NAME) == 0,
                "Dead name right must be released; mach_port_type must return KERN_INVALID_NAME")
    }

    @Test("Mach Port Recovery: High-Volume 100-Cycle Dead Port Churn Leaves Zero Leaks")
    func testHighVolumeDeadPortStressZeroLeaks() {
        let iterations = 100
        var generatedDeadPorts: [mach_port_t] = []
        generatedDeadPorts.reserveCapacity(iterations)

        for _ in 0..<iterations {
            let rx = OmniBridge_AllocateReceivePort()
            var tx: mach_port_t = MACH_PORT_NULL
            var acq: mach_msg_type_name_t = 0
            _ = mach_port_extract_right(mach_task_self_, rx, mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), &tx, &acq)
            _ = OmniBridge_DeallocateReceivePort(rx)

            // tx is now a dead name
            generatedDeadPorts.append(tx)

            // Recover and deallocate dead name
            let kr = FailSafeRecovery.recoverMachPort("stress.test", port: tx)
            #expect(kr == KERN_SUCCESS)
        }

        // Verify that every single dead port was cleanly removed
        for deadPort in generatedDeadPorts {
            var ptype: mach_port_type_t = 0
            let kr = mach_port_type(mach_task_self_, deadPort, &ptype)
            #expect(kr == KERN_INVALID_NAME || (ptype & MACH_PORT_TYPE_DEAD_NAME) == 0)
        }
    }

    // MARK: - 4. Concurrency, Interruption & Cancellation

    @Test("Watchdog: Backoff Sleep is Interrupted Immediately on Clean Shutdown Request")
    func testBackoffSleepInterruptedOnRequestedShutdown() async throws {
        let clock = ContinuousClock()
        // Configure an arbitrarily huge backoff sleep (15 seconds)
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 60.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 15.0, // 15 seconds backoff
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 30.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Run supervisor loop in background task
        let loopTask = Task {
            await supervisor.runSupervisorLoop()
        }

        // Allow child process time to execute and exit, entering the 15-second backoff sleep
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms

        // Request clean shutdown while supervisor is in the middle of the 15s sleep
        let tShutdown = clock.now
        await supervisor.requestCleanShutdown()

        let exitCode = await loopTask.value
        let dShutdown = tShutdown.duration(to: clock.now)
        let sShutdown = Double(dShutdown.components.seconds) + Double(dShutdown.components.attoseconds) * 1e-18

        #expect(exitCode == 0, "Clean shutdown must return exit code 0")
        #expect(sShutdown < 0.150, "Backoff sleep must be interrupted in <150ms (took \(sShutdown)s, NOT 15s!)")
        #expect(await supervisor.isShuttingDown == true)
    }

    @Test("Watchdog: Backoff Sleep Responds Cleanly to Swift Task Cooperative Cancellation")
    func testBackoffSleepInterruptedOnTaskCancellation() async throws {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 60.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true,
            initialBackoffSeconds: 15.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 30.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        let loopTask = Task {
            await supervisor.runSupervisorLoop()
        }

        // Wait for child to exit and supervisor to sleep
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms

        let tCancel = clock.now
        loopTask.cancel()

        _ = await loopTask.result
        let dCancel = tCancel.duration(to: clock.now)
        let sCancel = Double(dCancel.components.seconds) + Double(dCancel.components.attoseconds) * 1e-18

        #expect(sCancel < 0.150, "Task cancellation must wake Task.sleep in <150ms (took \(sCancel)s)")
    }
}
```

---

## 5. Verification Commands & Acceptance Criteria

### Verification Commands
To execute the new suite independently:
```bash
# Run Milestone 3 backoff & fault resilience tests exclusively
swift test --filter WatchdogSupervisorBackoffTests

# Run full project test suite ensuring zero regressions across all 11 test suites
swift test

# Verify release compilation under strict Swift 6 concurrency
swift build -c release
```

### Acceptance Metrics
1. **Pass Rate**: 11 out of 11 tests in `WatchdogSupervisorBackoffTests` pass.
2. **Total Execution Time**: Entire suite completes in $< 0.85\text{s}$.
3. **Port Leak Score**: Exactly **0** leaked dead-names detected in Darwin kernel task port table.
4. **Interruption Latency**: Shutdown interruption during active sleep occurs in $< 100\text{ms}$ (measured $< 150\text{ms}$ ceiling).
5. **No Regression**: All 164 existing tests in `Tests/OmniCoreTests/` pass cleanly.
