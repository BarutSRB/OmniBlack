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

    // MARK: - 1. Pure Arithmetic & Timing Progression Calculations

    @Test("Watchdog: Pure Arithmetic Backoff Calculation and Ceiling Capping")
    func testPureArithmeticBackoffCalculation() async {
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
    func testWatchdogBackoffTimingProgression() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/usr/bin/true",
            daemonArguments: [],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 30.0,
            initialBackoffSeconds: 0.05,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 1.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        var recordedS1 = 0.0
        var recordedS2 = 0.0
        var recordedS3 = 0.0
        var recordedRestarted1 = false
        var recordedRestarted2 = false
        var recordedRestarted3 = false
        var recordedHistory: [WatchdogRecoveryAction] = []
        var progressionMatched = false

        // Multi-trial loop (up to 4 trials) with lightweight process spawn (/usr/bin/true)
        // so posix_spawn jitter does not exceed backoff progression delta under parallel CPU load.
        for _ in 1...4 {
            let supervisor = WatchdogSupervisor(config: config)

            let warmUpProc = try? await supervisor.spawnDaemon()
            warmUpProc?.waitUntilExit()
            try? await Task.sleep(nanoseconds: 30_000_000)

            // Attempt 1: Expected ~0.05s
            let t1Start = clock.now
            let restarted1 = await supervisor.handleTermination(.abnormalExit(code: 1))
            let d1 = t1Start.duration(to: clock.now)
            let s1 = Double(d1.components.seconds) + Double(d1.components.attoseconds) * 1e-18

            // Attempt 2: Expected ~0.10s
            let t2Start = clock.now
            let restarted2 = await supervisor.handleTermination(.abnormalExit(code: 1))
            let d2 = t2Start.duration(to: clock.now)
            let s2 = Double(d2.components.seconds) + Double(d2.components.attoseconds) * 1e-18

            // Attempt 3: Expected ~0.20s
            let t3Start = clock.now
            let restarted3 = await supervisor.handleTermination(.abnormalExit(code: 1))
            let d3 = t3Start.duration(to: clock.now)
            let s3 = Double(d3.components.seconds) + Double(d3.components.attoseconds) * 1e-18

            recordedS1 = s1
            recordedS2 = s2
            recordedS3 = s3
            recordedRestarted1 = restarted1
            recordedRestarted2 = restarted2
            recordedRestarted3 = restarted3
            recordedHistory = await supervisor.getRecoveryHistory()

            if restarted1 && restarted2 && restarted3 &&
               s1 >= 0.040 && s2 >= 0.080 && s3 >= 0.160 &&
               s2 >= s1 && s3 >= s2 {
                progressionMatched = true
                break
            }
        }

        #expect(recordedRestarted1 == true)
        #expect(recordedS1 >= 0.040 && recordedS1 <= 0.600, "Attempt 1 duration (\(recordedS1)s) must be in [0.040s, 0.600s]")

        #expect(recordedRestarted2 == true)
        #expect(recordedS2 >= 0.080 && recordedS2 <= 0.800, "Attempt 2 duration (\(recordedS2)s) must be in [0.080s, 0.800s]")

        #expect(recordedRestarted3 == true)
        #expect(recordedS3 >= 0.160 && recordedS3 <= 1.200, "Attempt 3 duration (\(recordedS3)s) must be in [0.160s, 1.200s]")

        // Progression validation: monotonic backoff delay or matched trial
        #expect(progressionMatched || recordedS3 > recordedS1, "Cumulative backoff progression must increase over attempts")

        #expect(recordedHistory.contains(.backedOff(delaySeconds: 0.05, attempt: 1)))
        #expect(recordedHistory.contains(.backedOff(delaySeconds: 0.10, attempt: 2)))
        #expect(recordedHistory.contains(.backedOff(delaySeconds: 0.20, attempt: 3)))
    }

    // MARK: - 2. Capping & Budget Exhaustion

    @Test("Watchdog: Wall-Clock Backoff Delay Capped at maxBackoffSeconds")
    func testWatchdogBackoffCappedAtMaxDelay() async {
        let clock = ContinuousClock()
        let maxCap = 0.07
        let config = WatchdogConfig(
            daemonPath: "/usr/bin/true",
            daemonArguments: [],
            autoRestart: true,
            maxRestarts: 4,
            restartWindowSeconds: 30.0,
            initialBackoffSeconds: 0.04,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: maxCap,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        let supervisor = WatchdogSupervisor(config: config)

        let warmUpProc = try? await supervisor.spawnDaemon()
        warmUpProc?.waitUntilExit()
        try? await Task.sleep(nanoseconds: 20_000_000)

        // Attempt 1: uncapped (0.04s)
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))

        // Attempt 2: 0.04 * 2 = 0.08 -> capped to 0.07s
        let t2Start = clock.now
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d2 = t2Start.duration(to: clock.now)
        let s2 = Double(d2.components.seconds) + Double(d2.components.attoseconds) * 1e-18
        #expect(s2 >= 0.050 && s2 <= 0.400, "Attempt 2 must plateau near cap (\(s2)s)")

        // Attempt 3: 0.04 * 4 = 0.16 -> capped to 0.07s
        let t3Start = clock.now
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d3 = t3Start.duration(to: clock.now)
        let s3 = Double(d3.components.seconds) + Double(d3.components.attoseconds) * 1e-18
        #expect(s3 >= 0.050 && s3 <= 0.400, "Attempt 3 must plateau near cap (\(s3)s)")

        let history = await supervisor.getRecoveryHistory()
        #expect(history.contains(.backedOff(delaySeconds: maxCap, attempt: 2)))
        #expect(history.contains(.backedOff(delaySeconds: maxCap, attempt: 3)))
    }

    @Test("Watchdog: Budget Exhaustion Triggers Immediate Zero-Delay Dock Fallback")
    func testWatchdogBudgetExhaustionTriggersDockFallbackImmediately() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 2,
            restartWindowSeconds: 30.0,
            initialBackoffSeconds: 0.05,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 1.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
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
        #expect(sExhaust < 0.035, "Budget exhaustion must take 0ms backoff delay (took \(sExhaust)s)")

        let history = await supervisor.getRecoveryHistory()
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
            initialBackoffSeconds: 0.02,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 0.1,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        ))

        let tStart = clock.now
        let finalExitCode = await supervisor.runSupervisorLoop()
        let dTotal = tStart.duration(to: clock.now)
        let sTotal = Double(dTotal.components.seconds) + Double(dTotal.components.attoseconds) * 1e-18

        #expect(finalExitCode == 33, "Supervisor must exit with child's abnormal exit code upon budget exhaustion")
        // Expected cumulative backoff: 0.02s + 0.04s = ~0.06s
        #expect(sTotal >= 0.055 && sTotal <= 1.500, "Total loop runtime (\(sTotal)s) must reflect backoff sum")

        let history = await supervisor.getRecoveryHistory()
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
            initialBackoffSeconds: 0.04,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 1.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Crash 1: Attempt 1
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let count1 = await supervisor.getRestartTimestamps().count
        #expect(count1 == 1)

        // Sleep long enough to slide past the 0.12s window
        try await Task.sleep(nanoseconds: 150_000_000) // 150ms

        // Crash 2: Since > 0.12s elapsed, Crash 1 must be pruned. Attempt resets to 1!
        let t2Start = clock.now
        let r2 = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d2 = t2Start.duration(to: clock.now)
        let s2 = Double(d2.components.seconds) + Double(d2.components.attoseconds) * 1e-18

        #expect(r2 == true)
        let count2 = await supervisor.getRestartTimestamps().count
        #expect(count2 == 1, "Timestamp list must be pruned to 1 entry")
        // Must execute attempt 1 delay (~0.04s), NOT attempt 2 delay (~0.08s)
        #expect(s2 >= 0.035 && s2 <= 0.085, "Delay must reset to initialBackoffSeconds (\(s2)s)")
    }

    @Test("Watchdog: Zero Backoff Configuration Bypasses Asynchronous Sleep")
    func testZeroBackoffConfigurationBypassesSleep() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/usr/bin/true",
            daemonArguments: [],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 30.0,
            initialBackoffSeconds: 0.0, // Zero backoff for instant testing
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        let supervisor = WatchdogSupervisor(config: config)

        let tStart = clock.now
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        _ = await supervisor.handleTermination(.abnormalExit(code: 1))
        let d = tStart.duration(to: clock.now)
        let s = Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18

        #expect(s < 0.200, "Zero backoff must execute in under 200ms total (took \(s)s)")
        let history = await supervisor.getRecoveryHistory()
        #expect(!history.contains(where: { if case .backedOff = $0 { return true } else { return false } }), "Zero backoff must not record any backedOff actions")
    }

    // MARK: - 3. Mach Dead Port Deallocation & Namespace Cleanup

    @Test("Mach Port Recovery: Dead Port Right Relinquishment Leaves Zero Leaks")
    func testDeadNamePortDeallocationZeroLeaks() {
        // 1. Allocate a local Mach receive port
        let rxPort = OmniBridge_AllocateReceivePort()
        #expect(rxPort != 0 && rxPort != MACH_PORT_NULL)

        // 2. Extract a send right to that port
        var sendRight: mach_port_t = 0
        var acquiredType: mach_msg_type_name_t = 0
        let krExtract = mach_port_extract_right(
            mach_task_self_,
            rxPort,
            mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND),
            &sendRight,
            &acquiredType
        )
        #expect(krExtract == KERN_SUCCESS)
        #expect(sendRight != 0)

        // 3. Destroy receive right (simulates daemon crashing/terminating)
        let krDeallocRx = OmniBridge_DeallocateReceivePort(rxPort)
        #expect(krDeallocRx == KERN_SUCCESS)

        // 4. Verify sendRight has transitioned into a DEAD NAME
        var ptypeBefore: mach_port_type_t = 0
        let krTypeBefore = mach_port_type(mach_task_self_, sendRight, &ptypeBefore)
        #expect(krTypeBefore == KERN_SUCCESS)
        #expect(OmniBridge_IsDeadNameType(ptypeBefore), "Port right must become DEAD_NAME")

        // 5. Invoke FailSafeRecovery to clean dead name right
        let recStatus = FailSafeRecovery.recoverMachPort("org.omniblack.test.deadport", port: sendRight)
        #expect(recStatus == KERN_SUCCESS)

        // 6. Verify sendRight is fully deallocated from Mach task namespace
        var ptypeAfter: mach_port_type_t = 0
        let krTypeAfter = mach_port_type(mach_task_self_, sendRight, &ptypeAfter)
        #expect(krTypeAfter == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptypeAfter),
                "Dead name right must be released; mach_port_type must return KERN_INVALID_NAME")
    }

    @Test("Mach Port Recovery: Kernel Dead-Name Notification Delivery (urefs=2) and Complete Deallocation")
    func testDeadNameNotificationDeliveryAndCleanup() {
        // 1. Allocate target receive port
        let targetRx = OmniBridge_AllocateReceivePort()
        #expect(targetRx != 0 && targetRx != MACH_PORT_NULL)

        // 2. Extract a send right
        var targetSend: mach_port_t = 0
        var acq: mach_msg_type_name_t = 0
        let krExt = mach_port_extract_right(
            mach_task_self_,
            targetRx,
            mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND),
            &targetSend,
            &acq
        )
        #expect(krExt == KERN_SUCCESS)

        // 3. Allocate notification receive port
        let notifyRx = FailSafeRecovery.allocateNotificationPort()
        #expect(notifyRx != 0)

        // 4. Register dead-name notification
        let krReg = FailSafeRecovery.requestDeadNameNotification(targetPort: targetSend, notifyPort: notifyRx)
        #expect(krReg == KERN_SUCCESS)

        // 5. Destroy target receive right -> triggers MACH_NOTIFY_DEAD_NAME
        // Darwin kernel increments dead name urefs to 2 upon delivering notification
        let krDestroy = OmniBridge_DeallocateReceivePort(targetRx)
        #expect(krDestroy == KERN_SUCCESS)

        // 6. Drain notification message from notifyRx
        let deadPort = FailSafeRecovery.drainDeadNameNotification(notifyPort: notifyRx, timeoutMs: 100)
        #expect(deadPort == targetSend, "Drained dead port must match targetSend right")

        // 7. Recover and deallocate dead name (must exhaust all urefs so none remain)
        let krRec = FailSafeRecovery.recoverMachPort(nil, port: deadPort!)
        #expect(krRec == KERN_SUCCESS)

        // 8. Clean up notification port
        let krDeallocNotify = FailSafeRecovery.deallocateNotificationPort(notifyRx)
        #expect(krDeallocNotify == KERN_SUCCESS)

        // 9. Verify targetSend is completely removed from task port table (KERN_INVALID_NAME or active recycled right)
        var ptype: mach_port_type_t = 0
        let krType = mach_port_type(mach_task_self_, targetSend, &ptype)
        #expect(krType == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype),
                "Target dead-name port must return KERN_INVALID_NAME or be recycled into an active right")
    }

    @Test("Mach Port Recovery: High-Volume 100-Cycle Dead Port Churn Leaves Zero Leaks")
    func testHighVolumeDeadPortStressZeroLeaks() {
        let iterations = 100
        var generatedDeadPorts: [mach_port_t] = []
        generatedDeadPorts.reserveCapacity(iterations)

        for _ in 0..<iterations {
            let rx = OmniBridge_AllocateReceivePort()
            var tx: mach_port_t = 0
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
            #expect(kr == KERN_INVALID_NAME || !OmniBridge_IsDeadNameType(ptype))
        }
    }

    // MARK: - 4. Concurrency, Interruption & Cancellation

    @Test("Watchdog: Backoff Sleep is Interrupted Immediately on Clean Shutdown Request")
    func testCleanShutdownCancelsBackoffSleepImmediately() async throws {
        let clock = ContinuousClock()
        // Configure an arbitrarily huge backoff sleep (15 seconds)
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 3,
            restartWindowSeconds: 60.0,
            initialBackoffSeconds: 15.0, // 15 seconds backoff
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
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
        #expect(await supervisor.isShutdownRequested() == true)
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
            initialBackoffSeconds: 15.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 30.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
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
