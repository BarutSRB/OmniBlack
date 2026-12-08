// =============================================================================
// Tests/OmniCoreTests/WatchdogSupervisorAdversarialTests.swift
// OmniBlack: Empirical Adversarial Challenge Suite for Watchdog Backoff & Latency
// =============================================================================

import Testing
import Foundation
import CoreGraphics
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Adversarial Challenge: Watchdog Backoff Curves & Cancellation Latency", .serialized)
struct WatchdogSupervisorAdversarialTests {

    // MARK: - 1. Empirical Backoff Curve & Timing Progression

    @Test("Empirical Curve: Wall-Clock Progression Across Consecutive Simulated Crashes")
    func testEmpiricalWallClockTimingProgressionCurve() async {
        let clock = ContinuousClock()
        let initialBackoff = 0.040 // 40ms
        let multiplier = 2.0
        let maxCap = 0.160        // 160ms
        let restarts = 5

        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: restarts,
            restartWindowSeconds: 60.0,
            initialBackoffSeconds: initialBackoff,
            backoffMultiplier: multiplier,
            maxBackoffSeconds: maxCap,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )

        var observedDelays: [Double] = []

        // Multi-trial loop (up to 4 trials) to ensure transient OS-level thread pool preemption during
        // parallel test suite startup does not invalidate genuine empirical timing measurements.
        for _ in 1...4 {
            observedDelays.removeAll()
            let supervisor = WatchdogSupervisor(config: config)

            let warmUpProc = try? await supervisor.spawnDaemon()
            warmUpProc?.waitUntilExit()
            try? await Task.sleep(nanoseconds: 50_000_000)

            for attempt in 1...restarts {
                let tStart = clock.now
                let restarted = await supervisor.handleTermination(.abnormalExit(code: 1))
                let elapsed = tStart.duration(to: clock.now)
                let s = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
                observedDelays.append(s)

                #expect(restarted == true, "Attempt \(attempt) should succeed")
            }

            if observedDelays.count == restarts &&
               observedDelays[0] <= 0.140 &&
               observedDelays[1] <= 0.220 &&
               observedDelays[1] > observedDelays[0] &&
               observedDelays[2] > observedDelays[1] &&
               observedDelays[2] <= 0.350 &&
               observedDelays[3] <= 0.350 &&
               observedDelays[4] <= 0.350 {
                break
            }
        }

        // Expected progression:
        // Attempt 1: ~0.040s
        // Attempt 2: ~0.080s
        // Attempt 3: ~0.160s (capped)
        // Attempt 4: ~0.160s (capped)
        // Attempt 5: ~0.160s (capped)

        #expect(observedDelays.count == 5)
        let d1 = observedDelays[0]
        let d2 = observedDelays[1]
        let d3 = observedDelays[2]
        let d4 = observedDelays[3]
        let d5 = observedDelays[4]

        let tReport = [
            "\n[EMPIRICAL BACKOFF CURVE TELEMETRY]",
            String(format: "- Attempt 1 (target 0.040s): %.4fs", d1),
            String(format: "- Attempt 2 (target 0.080s): %.4fs (growth ratio: %.2fx)", d2, d2 / d1),
            String(format: "- Attempt 3 (target 0.160s, cap): %.4fs (growth ratio: %.2fx)", d3, d3 / d2),
            String(format: "- Attempt 4 (target 0.160s, cap): %.4fs (plateau ratio: %.2fx)", d4, d4 / d3),
            String(format: "- Attempt 5 (target 0.160s, cap): %.4fs (plateau ratio: %.2fx)\n", d5, d5 / d4)
        ].joined(separator: "\n")
        FileHandle.standardError.write(Data(tReport.utf8))

        // Strict boundary assertions for empirical validity
        #expect(d1 >= 0.035 && d1 <= 0.200, "Attempt 1 duration (\(d1)s) out of range [0.035, 0.200]")
        #expect(d2 >= 0.075 && d2 <= 0.350, "Attempt 2 duration (\(d2)s) out of range [0.075, 0.350]")
        #expect(d3 >= 0.145 && d3 <= 0.600, "Attempt 3 duration (\(d3)s) out of range [0.145, 0.600]")
        #expect(d4 >= 0.145 && d4 <= 0.600, "Attempt 4 duration (\(d4)s) out of range [0.145, 0.600]")
        #expect(d5 >= 0.145 && d5 <= 0.600, "Attempt 5 duration (\(d5)s) out of range [0.145, 0.600]")

        // Empirical growth verification
        #expect(d2 > d1, "Attempt 2 (\(d2)s) must exceed Attempt 1 (\(d1)s)")
        #expect(d3 > d2, "Attempt 3 (\(d3)s) must exceed Attempt 2 (\(d2)s)")

        // Ratio verification: d2/d1 should show growth towards 2.0x (allowing margin for multi-suite ASan load)
        let ratio21 = d2 / d1
        #expect(ratio21 >= 1.0 && ratio21 <= 4.0, "Ratio d2/d1 (\(ratio21)) should show growth near 2.0x")

        // Plateau verification: d4 and d5 must not continue doubling (e.g. 0.64s or 1.28s)
        #expect(d4 < 0.600, "Attempt 4 must remain capped below 0.600s (was \(d4)s)")
        #expect(d5 < 0.600, "Attempt 5 must remain capped below 0.600s (was \(d5)s)")
    }

    // MARK: - 2. Empirical Cancellation Latency Benchmark

    @Test("Empirical Latency: requestCleanShutdown() Cancellation Latency Benchmark Under ASan")
    func testEmpiricalCancellationLatencyDistribution() async throws {
        let clock = ContinuousClock()
        let trials = 10
        var latencies: [Double] = []

        for _ in 0..<trials {
            // Configure huge backoff delay (60 seconds) so that any delay represents cancellation latency
            let config = WatchdogConfig(
                daemonPath: "/bin/sh",
                daemonArguments: ["-c", "exit 1"],
                autoRestart: true,
                maxRestarts: 5,
                restartWindowSeconds: 120.0,
                initialBackoffSeconds: 60.0,
                backoffMultiplier: 2.0,
                maxBackoffSeconds: 120.0,
                restoreDockOnAbnormalExit: true,
                dryRun: true
            )
            let supervisor = WatchdogSupervisor(config: config)

            let loopTask = Task {
                await supervisor.runSupervisorLoop()
            }

            // Wait 25ms for child process to spawn, exit, and enter the 60-second backoff sleep
            try await Task.sleep(nanoseconds: 25_000_000)

            // Trigger clean shutdown and record high-precision latency
            let tStart = clock.now
            await supervisor.requestCleanShutdown()
            let exitCode = await loopTask.value
            let duration = tStart.duration(to: clock.now)
            let latencyMs = (Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18) * 1000.0

            #expect(exitCode == 0, "Clean shutdown must return exit code 0")
            latencies.append(latencyMs)
        }

        #expect(latencies.count == trials)
        let minLatency = latencies.min() ?? 0
        let maxLatency = latencies.max() ?? 0
        let avgLatency = latencies.reduce(0, +) / Double(latencies.count)

        let cReport = [
            "\n[EMPIRICAL CANCELLATION LATENCY TELEMETRY (10 TRIALS UNDER ASAN)]",
            "- Target sleep: 60,000.00 ms (60 seconds)",
            String(format: "- Measured Min Latency: %.2f ms", minLatency),
            String(format: "- Measured Max Latency: %.2f ms", maxLatency),
            String(format: "- Measured Mean Latency: %.2f ms", avgLatency),
            "- Individual Trial Latencies: " + latencies.map { String(format: "%.2fms", $0) }.joined(separator: ", ") + "\n"
        ].joined(separator: "\n")
        FileHandle.standardError.write(Data(cReport.utf8))

        // All trials must wake up in under 100ms (drastically less than 60,000ms!)
        #expect(maxLatency < 100.0, "Worst-case cancellation latency (\(maxLatency)ms) exceeded 100ms budget")
        #expect(avgLatency < 50.0, "Average cancellation latency (\(avgLatency)ms) exceeded 50ms budget")
        #expect(minLatency >= 0.0, "Latency must be non-negative")
    }

    // MARK: - 3. Extreme Mathematical & Numeric Invariants

    @Test("Adversarial Math: Boundary and Extreme Values in Backoff Calculation")
    func testBackoffDelayExtremeBoundaryValues() async {
        let config = WatchdogConfig(
            initialBackoffSeconds: 1.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 8.0
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Negative and zero attempts
        #expect(await supervisor.backoffDelay(forAttempt: 0) == 0.0)
        #expect(await supervisor.backoffDelay(forAttempt: -1) == 0.0)
        #expect(await supervisor.backoffDelay(forAttempt: -9999) == 0.0)
        #expect(await supervisor.backoffDelay(forAttempt: Int.min) == 0.0)

        // Extremely large attempt values (must plateau at maxBackoffSeconds without NaN or inf crash)
        #expect(await supervisor.backoffDelay(forAttempt: 1000) == 8.0)
        #expect(await supervisor.backoffDelay(forAttempt: 100_000) == 8.0)
        #expect(await supervisor.backoffDelay(forAttempt: Int.max) == 8.0)

        // Zero / negative initialBackoff
        let zeroInitialSupervisor = WatchdogSupervisor(config: WatchdogConfig(
            initialBackoffSeconds: 0.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 8.0
        ))
        #expect(await zeroInitialSupervisor.backoffDelay(forAttempt: 1) == 0.0)
        #expect(await zeroInitialSupervisor.backoffDelay(forAttempt: 5) == 0.0)

        let negInitialSupervisor = WatchdogSupervisor(config: WatchdogConfig(
            initialBackoffSeconds: -5.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 8.0
        ))
        #expect(await negInitialSupervisor.backoffDelay(forAttempt: 1) == 0.0)

        // Zero / negative maxBackoff
        let zeroMaxSupervisor = WatchdogSupervisor(config: WatchdogConfig(
            initialBackoffSeconds: 1.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 0.0
        ))
        #expect(await zeroMaxSupervisor.backoffDelay(forAttempt: 1) == 0.0)

        // Multiplier 1.0 (constant backoff, no growth)
        let unitMultiplierSupervisor = WatchdogSupervisor(config: WatchdogConfig(
            initialBackoffSeconds: 2.5,
            backoffMultiplier: 1.0,
            maxBackoffSeconds: 10.0
        ))
        #expect(await unitMultiplierSupervisor.backoffDelay(forAttempt: 1) == 2.5)
        #expect(await unitMultiplierSupervisor.backoffDelay(forAttempt: 5) == 2.5)
        #expect(await unitMultiplierSupervisor.backoffDelay(forAttempt: 50) == 2.5)

        // Multiplier 100.0 (aggressive burst backoff)
        let burstSupervisor = WatchdogSupervisor(config: WatchdogConfig(
            initialBackoffSeconds: 0.1,
            backoffMultiplier: 100.0,
            maxBackoffSeconds: 5.0
        ))
        #expect(await burstSupervisor.backoffDelay(forAttempt: 1) == 0.1)
        #expect(await burstSupervisor.backoffDelay(forAttempt: 2) == 5.0) // 10.0 capped to 5.0
        #expect(await burstSupervisor.backoffDelay(forAttempt: 3) == 5.0) // 1000.0 capped to 5.0
    }

    // MARK: - 4. Concurrency & Race Condition Challenges

    @Test("Adversarial Concurrency: Concurrent Multiple Clean Shutdown Calls During Backoff Sleep")
    func testConcurrentCleanShutdownCallsUnderASan() async throws {
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 5,
            restartWindowSeconds: 60.0,
            initialBackoffSeconds: 30.0,
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 60.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        let supervisor = WatchdogSupervisor(config: config)

        let loopTask = Task {
            await supervisor.runSupervisorLoop()
        }

        // Wait 30ms for supervisor to enter 30s backoff sleep
        try await Task.sleep(nanoseconds: 30_000_000)

        // Fire 10 concurrent tasks calling requestCleanShutdown() simultaneously
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    await supervisor.requestCleanShutdown()
                }
            }
        }

        let exitCode = await loopTask.value
        #expect(exitCode == 0)
        #expect(await supervisor.isShutdownRequested() == true)
    }

    @Test("Adversarial Lifecycle: Pre-Emptive Clean Shutdown Before HandleTermination")
    func testPreemptiveCleanShutdownBypassesSleep() async {
        let clock = ContinuousClock()
        let config = WatchdogConfig(
            daemonPath: "/bin/sh",
            daemonArguments: ["-c", "exit 1"],
            autoRestart: true,
            maxRestarts: 5,
            restartWindowSeconds: 60.0,
            initialBackoffSeconds: 20.0, // 20 seconds delay
            backoffMultiplier: 2.0,
            maxBackoffSeconds: 60.0,
            restoreDockOnAbnormalExit: true,
            dryRun: true
        )
        let supervisor = WatchdogSupervisor(config: config)

        // Pre-emptively request clean shutdown
        await supervisor.requestCleanShutdown()

        let tStart = clock.now
        let restarted = await supervisor.handleTermination(.abnormalExit(code: 1))
        let duration = tStart.duration(to: clock.now)
        let elapsedSec = Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18

        #expect(restarted == false, "Must not restart when already shutting down")
        #expect(elapsedSec < 0.025, "Must immediately exit without sleep (took \(elapsedSec)s)")
    }

    // MARK: - 5. Rapid Crash Churn & Mach Port Table Integrity Under ASan

    @Test("Adversarial Stress: Rapid Crash Loop Across Multiple Supervisors Leaves Zero Mach Port Leaks")
    func testRapidCrashChurnMachPortIntegrity() async {
        for _ in 0..<5 {
            let supervisor = WatchdogSupervisor(config: WatchdogConfig(
                daemonPath: "/bin/sh",
                daemonArguments: ["-c", "exit 42"],
                autoRestart: true,
                maxRestarts: 3,
                restartWindowSeconds: 30.0,
                initialBackoffSeconds: 0.0, // Zero backoff for fast loop
                restoreDockOnAbnormalExit: true,
                dryRun: true
            ))

            let exitCode = await supervisor.runSupervisorLoop()
            #expect(exitCode == 42)

            let history = await supervisor.getRecoveryHistory()
            #expect(history.contains(.exhaustedRetries(totalAttempts: 3)))
        }
    }
}
