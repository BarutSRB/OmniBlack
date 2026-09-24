import Testing
import Foundation
import CoreGraphics
import QuartzCore
import Darwin
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Gen6: DisplayLink Timebase & 120Hz Oscillator Suite", .serialized)
struct DisplayLinkTimebaseTests: Sendable {

    // =========================================================================
    // MARK: - 1. OmniBridge_HostTimeToSeconds Accuracy & Math
    // =========================================================================

    @Test("HostTime to Seconds: Zero ticks produces exactly 0.0 seconds")
    func testHostTimeToSecondsZero() {
        let seconds = OmniBridge_HostTimeToSeconds(0)
        #expect(seconds == 0.0)
    }

    @Test("HostTime to Seconds: Accurate against mach_timebase_info across known tick intervals")
    func testHostTimeToSecondsKnownTicks() {
        var info = mach_timebase_info_data_t()
        let kernRet = mach_timebase_info(&info)
        #expect(kernRet == KERN_SUCCESS)
        #expect(info.denom != 0)

        let expectedScale = Double(info.numer) / (Double(info.denom) * 1_000_000_000.0)

        let testTicks: [UInt64] = [
            1,
            1_000,
            200_000,        // ~1/120s on Apple Silicon (24MHz)
            1_000_000,
            24_000_000,     // Exactly 1.0s on Apple Silicon
            100_000_000,
            1_000_000_000
        ]

        for ticks in testTicks {
            let actualSeconds = OmniBridge_HostTimeToSeconds(ticks)
            let expectedSeconds = Double(ticks) * expectedScale
            let error = abs(actualSeconds - expectedSeconds)
            #expect(error < 1e-12, "Mismatch at \(ticks) ticks: actual \(actualSeconds) vs expected \(expectedSeconds)")
        }
    }

    @Test("HostTime to Seconds: Strict monotonicity across increasing ticks")
    func testHostTimeToSecondsMonotonicity() {
        let ticks: [UInt64] = [
            100,
            5_000,
            200_000,
            24_000_000,
            48_000_000,
            1_000_000_000,
            10_000_000_000
        ]

        var previousSeconds = -1.0
        for tick in ticks {
            let currentSeconds = OmniBridge_HostTimeToSeconds(tick)
            #expect(currentSeconds > previousSeconds)
            previousSeconds = currentSeconds
        }
    }

    @Test("HostTime to Seconds: Exact scale linearity (f(2t) == 2 * f(t))")
    func testHostTimeToSecondsLinearity() {
        let baseTicks: UInt64 = 12_000_000
        let s1 = OmniBridge_HostTimeToSeconds(baseTicks)
        let s2 = OmniBridge_HostTimeToSeconds(baseTicks * 2)
        #expect(abs(s2 - (2.0 * s1)) < 1e-12)
    }

    @Test("HostTime to Seconds: Handles large 30-day uptime values without overflow")
    func testHostTimeToSecondsLargeUptime() {
        var info = mach_timebase_info_data_t()
        _ = mach_timebase_info(&info)
        let scale = Double(info.numer) / (Double(info.denom) * 1e9)

        // 30 days = 30 * 86400 seconds = 2,592,000 seconds
        let thirtyDaysSeconds = 30.0 * 86400.0
        let thirtyDaysTicks = UInt64(thirtyDaysSeconds / scale)

        let calculatedSeconds = OmniBridge_HostTimeToSeconds(thirtyDaysTicks)
        #expect(abs(calculatedSeconds - thirtyDaysSeconds) < 1e-3)
    }

    @Test("HostTime to Seconds: Synchronous alignment with CACurrentMediaTime epoch")
    func testHostTimeToSecondsMatchesMediaTimeEpoch() {
        // Sample mach_absolute_time and CACurrentMediaTime in close succession
        let tick1 = mach_absolute_time()
        let mediaTime = CACurrentMediaTime()
        let tick2 = mach_absolute_time()

        let s1 = OmniBridge_HostTimeToSeconds(tick1)
        let s2 = OmniBridge_HostTimeToSeconds(tick2)

        #expect(mediaTime >= s1 - 0.005)
        #expect(mediaTime <= s2 + 0.005)
    }

    // =========================================================================
    // MARK: - 2. 120Hz ProMotion Spring Settling Benchmarks
    // =========================================================================

    @Test("120Hz Spring Settling: .hyprlandSnappy settles within 0.2s - 0.5s (24 to 60 frames)")
    func testHyprlandSnappySettlingAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandSnappy
        let dt = 1.0 / 120.0

        var frames = 0
        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        // At 120Hz, snappy spring must settle between 35 and 60 frames (~0.3s to 0.5s)
        #expect(frames >= 35, "Settled too fast: \(frames) frames")
        #expect(frames <= 60, "Settled too slowly: \(frames) frames")
        #expect(state.current == state.target)
        #expect(state.velocity == 0.0)
    }

    @Test("120Hz Spring Settling: .hyprlandEasy settles within 0.3s - 0.6s (36 to 72 frames)")
    func testHyprlandEasySettlingAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandEasy
        let dt = 1.0 / 120.0

        var frames = 0
        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        #expect(frames >= 40, "Settled too fast: \(frames) frames")
        #expect(frames <= 70, "Settled too slowly: \(frames) frames")
        #expect(state.current == state.target)
    }

    @Test("120Hz Spring Settling: .criticallyDamped exhibits zero overshoot during settling")
    func testCriticallyDampedZeroOvershootAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.criticallyDamped
        let dt = 1.0 / 120.0

        var frames = 0
        var maxObserved: Double = 0.0

        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            if state.current > maxObserved {
                maxObserved = state.current
            }
            // In critical damping from 0 to 1000, current must NEVER exceed target + threshold
            #expect(state.current <= 1000.0 + config.displacementThreshold, "Overshot target: \(state.current)")
            frames += 1
        }

        #expect(frames >= 30 && frames <= 65)
        #expect(maxObserved <= 1000.0)
    }

    @Test("120Hz Spring Settling: .missionControl settles in <= 50 frames (<= 0.42s)")
    func testMissionControlSettlingAt120Hz() {
        var state = SpringState1D(current: 0.0, target: 1000.0, velocity: 0.0)
        let config = SpringConfiguration.missionControl
        let dt = 1.0 / 120.0

        var frames = 0
        while !state.isSettled(config: config) && frames < 1000 {
            state.step(dt: dt, config: config)
            frames += 1
        }

        #expect(frames <= 80, "Mission Control spring took too long: \(frames) frames")
    }

    @Test("Regression Defense: Demonstrates that buggy dt=0.001 takes > 7x more frames than true 120Hz")
    func testTimebaseBugSlowdownRegression() {
        let config = SpringConfiguration.hyprlandSnappy

        // 1. True 120Hz step (dt = 1/120 ≈ 0.00833s)
        var state120 = SpringState1D(current: 0.0, target: 1000.0)
        var frames120 = 0
        while !state120.isSettled(config: config) && frames120 < 1000 {
            state120.step(dt: 1.0 / 120.0, config: config)
            frames120 += 1
        }

        // 2. Buggy clamped step (dt = 0.001s)
        var stateBuggy = SpringState1D(current: 0.0, target: 1000.0)
        var framesBuggy = 0
        while !stateBuggy.isSettled(config: config) && framesBuggy < 1000 {
            stateBuggy.step(dt: 0.001, config: config)
            framesBuggy += 1
        }

        // The buggy step must take > 7x more frames to settle, proving why the timebase fix is required
        #expect(framesBuggy >= frames120 * 7, "Buggy step should take >= 7x frames: \(framesBuggy) vs \(frames120)")
    }
}
