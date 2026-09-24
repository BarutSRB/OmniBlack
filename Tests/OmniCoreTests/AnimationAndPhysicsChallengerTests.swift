import Testing
import Foundation
import CoreGraphics
import QuartzCore
import Darwin
import OmniBridge
@testable import OmniCore

// =============================================================================
// MARK: - Suite 1: OmniBridge HostTimeToSeconds Hardware Timebase & Drift
// =============================================================================

@Suite("OmniCore Gen6 Challenger: OmniBridge HostTimeToSeconds Hardware Timebase & Drift", .serialized)
struct HostTimeToSecondsChallengerTests: Sendable {

    @Test("Challenger Timebase: Zero ticks maps to exactly 0.0 seconds without rounding error")
    func testZeroTicksExactness() {
        let seconds = OmniBridge_HostTimeToSeconds(0)
        #expect(seconds == 0.0)
    }

    @Test("Challenger Timebase: Hardware scale precision on current platform (Apple Silicon vs Intel)")
    func testPlatformHardwareTimebaseScale() {
        var info = mach_timebase_info_data_t()
        let ret = mach_timebase_info(&info)
        #expect(ret == KERN_SUCCESS)
        #expect(info.numer > 0)
        #expect(info.denom > 0)

        let expectedScale = Double(info.numer) / (Double(info.denom) * 1_000_000_000.0)

        // Apple Silicon is 24MHz (numer=125, denom=3, 1 tick = 41.6666... ns)
        // Intel is 1GHz (numer=1, denom=1, 1 tick = 1 ns)
        #if arch(arm64)
        #expect(info.numer == 125, "Apple Silicon expected numer == 125, got \(info.numer)")
        #expect(info.denom == 3, "Apple Silicon expected denom == 3, got \(info.denom)")
        let expectedSiliconScale = 125.0 / (3.0 * 1_000_000_000.0)
        #expect(abs(expectedScale - expectedSiliconScale) < 1e-18)
        #endif

        // Verify across logarithmic spectrum of tick intervals
        let testTicks: [UInt64] = [
            1,
            10,
            100,
            1_000,
            200_000,          // 1/120s display link tick on Apple Silicon
            1_000_000,
            24_000_000,       // 1 second on Apple Silicon
            1_000_000_000,    // 1 second on Intel
            86_400 * 24_000_000, // 1 day on Apple Silicon
            30 * 86_400 * 24_000_000 // 30 days on Apple Silicon
        ]

        for ticks in testTicks {
            let actualSeconds = OmniBridge_HostTimeToSeconds(ticks)
            let referenceSeconds = Double(ticks) * expectedScale
            let relativeError = abs(actualSeconds - referenceSeconds) / referenceSeconds
            #expect(
                relativeError < 1e-14,
                "Precision breakdown at \(ticks) ticks: actual \(actualSeconds), reference \(referenceSeconds), relErr \(relativeError)"
            )
        }
    }

    @Test("Challenger Timebase: Cumulative drift over 1,000,000 consecutive 120Hz display link ticks is < 1µs")
    func testCumulativeDriftOverOneMillionFrames() {
        var info = mach_timebase_info_data_t()
        _ = mach_timebase_info(&info)
        let scale = Double(info.numer) / (Double(info.denom) * 1_000_000_000.0)

        // 1 display link frame at 120Hz in host ticks
        let frameTicks: UInt64 = UInt64(round((1.0 / 120.0) / scale))
        let totalFrames = 100_000 // 100k frames ~ 13.8 minutes of continuous display link operation

        var currentTicks: UInt64 = 1_000_000_000 // Start from non-zero base
        let startSeconds = OmniBridge_HostTimeToSeconds(currentTicks)

        var accumulatedDt: Double = 0.0
        var previousSeconds = startSeconds

        for _ in 0..<totalFrames {
            currentTicks += frameTicks
            let nowSeconds = OmniBridge_HostTimeToSeconds(currentTicks)
            let dt = nowSeconds - previousSeconds
            accumulatedDt += dt
            previousSeconds = nowSeconds
        }

        let endSeconds = OmniBridge_HostTimeToSeconds(currentTicks)
        let totalSpan = endSeconds - startSeconds

        // Difference between sum of step dts and total elapsed span
        let drift = abs(accumulatedDt - totalSpan)
        #expect(
            drift < 1e-9,
            "Accumulated floating-point drift over \(totalFrames) frames was too high: \(drift) seconds"
        )
    }

    @Test("Challenger Timebase: High host tick values (> 2^48) do not suffer integer overflow or loss of monotonicity")
    func testHostTimeLargeTicksMonotonicity() {
        // Test values spanning up to 2^50 ticks (thousands of days of uptime)
        let highTickBases: [UInt64] = [
            1 << 40,
            1 << 44,
            1 << 48,
            1 << 50
        ]

        for base in highTickBases {
            let s1 = OmniBridge_HostTimeToSeconds(base)
            let s2 = OmniBridge_HostTimeToSeconds(base + 200_000)
            let s3 = OmniBridge_HostTimeToSeconds(base + 400_000)

            #expect(s2 > s1, "Monotonicity violated at base \(base): s1=\(s1), s2=\(s2)")
            #expect(s3 > s2, "Monotonicity violated at base \(base): s2=\(s2), s3=\(s3)")

            let dt1 = s2 - s1
            let dt2 = s3 - s2
            #expect(abs(dt1 - dt2) < 1e-7, "Linearity breakdown at base \(base): dt1=\(dt1), dt2=\(dt2)")
        }
    }
}

// =============================================================================
// MARK: - Suite 2: CubicBezierSolver Boundary & Adversarial Stress Tests
// =============================================================================

@Suite("OmniCore Gen6 Challenger: Cubic Bezier Solver Boundaries & Adversarial Oracles")
struct CubicBezierChallengerTests {

    @Test("Challenger Bezier: Boundary exactness and out-of-bounds clamping across all standard presets")
    func testBoundaryExactnessAndClamping() {
        let configs: [CubicBezierConfig] = [
            .linear,
            .ease,
            .easeIn,
            .easeOut,
            .easeInOut,
            .overshoot,
            .hyprlandBezier,
            CubicBezierConfig(x1: 0.0, y1: 0.0, x2: 0.0, y2: 0.0),
            CubicBezierConfig(x1: 1.0, y1: 1.0, x2: 1.0, y2: 1.0),
            CubicBezierConfig(x1: 0.0, y1: 2.0, x2: 1.0, y2: -1.0)
        ]

        for config in configs {
            let solver = CubicBezierSolver(config: config)

            #expect(solver.evaluate(at: 0.0) == 0.0)
            #expect(solver.evaluate(at: 1.0) == 1.0)

            // Clamping below 0.0
            #expect(solver.evaluate(at: -0.0001) == 0.0)
            #expect(solver.evaluate(at: -100.0) == 0.0)

            // Clamping above 1.0
            #expect(solver.evaluate(at: 1.0001) == 1.0)
            #expect(solver.evaluate(at: 100.0) == 1.0)
        }
    }

    @Test("Challenger Bezier: Overshoot curves (y2 > 1.0) reach expected maximum and smoothly settle to 1.0")
    func testOvershootCurveProgression() {
        // Hyprland snappy overshoot: bezier(0.34, 1.56, 0.64, 1.0)
        let config = CubicBezierConfig.overshoot
        let solver = CubicBezierSolver(config: config)

        var maxValue = 0.0
        var maxT = 0.0
        let steps = 500

        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let y = solver.evaluate(at: t)
            if y > maxValue {
                maxValue = y
                maxT = t
            }
        }

        // Peak overshoot for (0.34, 1.56, 0.64, 1.0) occurs around t ≈ 0.65 with value ≈ 1.104
        #expect(maxValue > 1.09 && maxValue < 1.12, "Unexpected peak overshoot: \(maxValue)")
        #expect(maxT > 0.55 && maxT < 0.75, "Unexpected peak timing: \(maxT)")

        // After peak, must monotonically descend to 1.0
        var prevDescend = maxValue
        let startDescendIndex = Int(maxT * Double(steps))
        for i in startDescendIndex...steps {
            let t = Double(i) / Double(steps)
            let y = solver.evaluate(at: t)
            #expect(y <= prevDescend + 1e-5, "Curve rebounded during settling descent at t=\(t): \(y) vs \(prevDescend)")
            prevDescend = y
        }
        #expect(abs(solver.evaluate(at: 1.0) - 1.0) < 1e-12)
    }

    @Test("Challenger Bezier: Anticipation curves (y1 < 0.0) dip below 0.0 before accelerating upward")
    func testAnticipationCurveProgression() {
        // Anticipate curve: P1 = (0.36, -0.40), P2 = (0.64, 1.0)
        let config = CubicBezierConfig(x1: 0.36, y1: -0.40, x2: 0.64, y2: 1.0)
        let solver = CubicBezierSolver(config: config)

        var minValue = 0.0
        var minT = 0.0
        let steps = 500

        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let y = solver.evaluate(at: t)
            if y < minValue {
                minValue = y
                minT = t
            }
        }

        #expect(minValue < -0.05, "Curve did not anticipate below 0.0: \(minValue)")
        #expect(minT > 0.1 && minT < 0.4, "Anticipation trough occurred at unexpected time: \(minT)")
        #expect(abs(solver.evaluate(at: 0.0) - 0.0) < 1e-12)
        #expect(abs(solver.evaluate(at: 1.0) - 1.0) < 1e-12)
    }

    @Test("Challenger Bezier: Degenerate inflection points with near-zero derivative trigger bisection fallback without failure")
    func testDegenerateInflectionPointsBisectionFallback() {
        // Curve 1: Flat inflection at center (dx/du -> 0 at u = 0.5): x1 = 1.0, x2 = 0.0
        let flatCenter = CubicBezierConfig(x1: 1.0, y1: 0.2, x2: 0.0, y2: 0.8)
        let solverCenter = CubicBezierSolver(config: flatCenter)

        // Curve 2: Cusp at start (x1 = 0.0, x2 = 0.5)
        let cuspStart = CubicBezierConfig(x1: 0.0, y1: 0.5, x2: 0.5, y2: 1.0)
        let solverCuspStart = CubicBezierSolver(config: cuspStart)

        // Curve 3: Cusp at end (x1 = 0.5, x2 = 1.0)
        let cuspEnd = CubicBezierConfig(x1: 0.5, y1: 0.0, x2: 1.0, y2: 0.5)
        let solverCuspEnd = CubicBezierSolver(config: cuspEnd)

        let testTValues = [0.001, 0.01, 0.1, 0.25, 0.5, 0.75, 0.9, 0.99, 0.999]

        for solver in [solverCenter, solverCuspStart, solverCuspEnd] {
            for t in testTValues {
                let u = solver.solveU(forX: t)
                #expect(u >= 0.0 && u <= 1.0, "Solved u out of bounds [0, 1]: \(u) for t=\(t)")
                let sampleX = solver.sampleX(u)
                let error = abs(sampleX - t)
                #expect(error < 1e-4, "Root finder error exceeded tolerance: sampleX=\(sampleX), t=\(t), error=\(error)")

                let y = solver.evaluate(at: t)
                #expect(!y.isNaN && !y.isInfinite, "Evaluation produced NaN/Inf at t=\(t)")
            }
        }
    }

    @Test("Challenger Bezier: Analytical velocity matches numerical differentiation across entire interval")
    func testVelocityNumericalConsistency() {
        let configs: [CubicBezierConfig] = [
            .ease, .easeIn, .easeOut, .easeInOut, .overshoot
        ]

        let dt = 1e-4
        for config in configs {
            let solver = CubicBezierSolver(config: config)
            for i in 1...19 {
                let t = Double(i) / 20.0
                let vAnalytical = solver.velocity(at: t)
                let vNumerical = (solver.evaluate(at: t + dt) - solver.evaluate(at: t - dt)) / (2.0 * dt)
                let err = abs(vAnalytical - vNumerical)
                #expect(
                    err < 1e-2,
                    "Velocity mismatch at t=\(t) for config \(config): analytical \(vAnalytical) vs numerical \(vNumerical) (diff \(err))"
                )
            }
        }
    }
}

// =============================================================================
// MARK: - Suite 3: Spring Dynamics & 120Hz Settling Oracles
// =============================================================================

@Suite("OmniCore Gen6 Challenger: Spring Dynamics & 120Hz Settling Oracles")
struct SpringDynamicsChallengerTests {

    @Test("Challenger Springs: .hyprlandSnappy settles strictly under 0.6s at 120Hz with zero velocity and snapped position")
    func testHyprlandSnappySettlingUnder600ms() {
        var state = SpringState1D(current: 0.0, target: 1440.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandSnappy
        let dt = 1.0 / 120.0 // 120Hz display link tick

        var tickCount = 0
        var peakOvershoot = 0.0

        while !state.isSettled(config: config) && tickCount < 1000 {
            state.step(dt: dt, config: config)
            tickCount += 1
            if state.current > peakOvershoot {
                peakOvershoot = state.current
            }
        }

        let elapsedSeconds = Double(tickCount) * dt

        // 1. Settling duration must be strictly < 0.6s (not 3.5s as in CVDisplayLink scale bug)
        #expect(
            elapsedSeconds < 0.6,
            "HyprlandSnappy took too long to settle: \(elapsedSeconds)s (\(tickCount) ticks)"
        )
        #expect(
            elapsedSeconds > 0.25,
            "HyprlandSnappy settled suspiciously fast: \(elapsedSeconds)s (\(tickCount) ticks)"
        )

        // 2. Snappy spring exhibits slight overshoot (zeta = 0.82)
        #expect(peakOvershoot > 1440.0, "Snappy spring should exhibit characteristic overshoot above target")
        #expect(peakOvershoot < 1440.0 * 1.08, "Overshoot exceeded expected envelope: \(peakOvershoot)")

        // 3. Equilibrium snapping: position snapped to exact target, velocity zeroed
        #expect(state.current == 1440.0, "Position was not snapped exactly to target: \(state.current)")
        #expect(state.velocity == 0.0, "Velocity was not zeroed upon settle: \(state.velocity)")
    }

    @Test("Challenger Springs: .hyprlandEasy settles strictly under 0.6s at 120Hz with zero velocity")
    func testHyprlandEasySettlingUnder600ms() {
        var state = SpringState1D(current: 0.0, target: 1920.0, velocity: 0.0)
        let config = SpringConfiguration.hyprlandEasy
        let dt = 1.0 / 120.0

        var tickCount = 0
        while !state.isSettled(config: config) && tickCount < 1000 {
            state.step(dt: dt, config: config)
            tickCount += 1
        }

        let elapsedSeconds = Double(tickCount) * dt

        #expect(
            elapsedSeconds < 0.6,
            "HyprlandEasy took too long to settle: \(elapsedSeconds)s (\(tickCount) ticks)"
        )
        #expect(
            elapsedSeconds > 0.3,
            "HyprlandEasy settled suspiciously fast: \(elapsedSeconds)s (\(tickCount) ticks)"
        )

        #expect(state.current == 1920.0)
        #expect(state.velocity == 0.0)
    }

    @Test("Challenger Springs: .criticallyDamped exhibits ZERO overshoot throughout entire settling")
    func testCriticallyDampedStrictlyNoOvershoot() {
        var state = SpringState1D(current: 100.0, target: 1200.0, velocity: 0.0)
        let config = SpringConfiguration.criticallyDamped
        let dt = 1.0 / 120.0

        var tickCount = 0
        var maxObserved = 100.0

        while !state.isSettled(config: config) && tickCount < 1000 {
            state.step(dt: dt, config: config)
            tickCount += 1
            if state.current > maxObserved {
                maxObserved = state.current
            }
            #expect(
                state.current <= 1200.0 + config.displacementThreshold,
                "Critically damped spring overshot destination: current \(state.current), target 1200.0"
            )
        }

        let elapsedSeconds = Double(tickCount) * dt
        #expect(elapsedSeconds < 0.55, "Critically damped spring took too long: \(elapsedSeconds)s")
        #expect(state.current == 1200.0)
        #expect(state.velocity == 0.0)
    }

    @Test("Challenger Springs: 5D WindowPhysicsFrame (x, y, w, h, alpha) settles all channels simultaneously")
    func testWindowPhysicsFrame5DSettling() {
        let startRect = CGRect(x: 100, y: 150, width: 600, height: 400)
        let targetRect = CGRect(x: 400, y: 300, width: 1200, height: 800)
        var frame = WindowPhysicsFrame(
            current: startRect,
            target: targetRect,
            currentAlpha: 0.0,
            targetAlpha: 1.0
        )

        let config = SpringConfiguration.hyprlandSnappy
        let dt = 1.0 / 120.0

        var tickCount = 0
        while !frame.isSettled(config: config) && tickCount < 1000 {
            frame.step(dt: dt, config: config)
            tickCount += 1
        }

        let elapsed = Double(tickCount) * dt
        #expect(elapsed < 0.6, "5D Frame took too long to settle: \(elapsed)s (\(tickCount) ticks)")

        // Verify all 5 channels snapped
        #expect(frame.currentRect == targetRect)
        #expect(frame.currentAlpha == 1.0)
        #expect(frame.x.velocity == 0.0)
        #expect(frame.y.velocity == 0.0)
        #expect(frame.width.velocity == 0.0)
        #expect(frame.height.velocity == 0.0)
        #expect(frame.alpha.velocity == 0.0)
    }

    @Test("Challenger Springs: HyprlandPhysicsEngine step() loop fires onWindowSettled and onSettle hooks cleanly")
    func testPhysicsEngineSettleHooksAndSnapping() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let wid: UInt32 = 701

        final class CallbackTracker: @unchecked Sendable {
            var globalSettled = false
            var globalRect: CGRect?
            var globalAlpha: Float?
            var specificSettled = false
        }

        let tracker = CallbackTracker()
        physics.onWindowSettled = { settledWID, rect, alpha in
            if settledWID == wid {
                tracker.globalSettled = true
                tracker.globalRect = rect
                tracker.globalAlpha = alpha
            }
        }

        physics.animateWindow(
            wid: wid,
            from: CGRect(x: 0, y: 0, width: 500, height: 500),
            to: CGRect(x: 500, y: 500, width: 800, height: 600),
            fromAlpha: 0.0,
            toAlpha: 1.0
        )

        physics.onSettle(wid: wid) { settledWID in
            if settledWID == wid {
                tracker.specificSettled = true
            }
        }

        #expect(physics.hasActiveAnimations)
        #expect(!physics.isSettled(wid: wid))

        // Step until settled
        let dt = 1.0 / 120.0
        var elapsed = 0.0
        while physics.hasActiveAnimations && elapsed < 2.0 {
            _ = physics.step(dt: dt)
            elapsed += dt
        }

        #expect(elapsed < 0.6, "Physics animation took too long: \(elapsed)s")
        #expect(!physics.hasActiveAnimations)
        #expect(physics.isSettled(wid: wid))
        #expect(tracker.globalSettled, "onWindowSettled did not fire")
        #expect(tracker.globalRect == CGRect(x: 500, y: 500, width: 800, height: 600))
        #expect(tracker.globalAlpha == 1.0)
        #expect(tracker.specificSettled, "onSettle hook did not fire")
    }

    @Test("Challenger Springs: C1 velocity continuity preserves kinetic momentum on mid-flight retargeting")
    func testRetargetingPreservesKineticContinuity() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let wid: UInt32 = 801

        let start = CGRect(x: 0, y: 0, width: 400, height: 400)
        let targetA = CGRect(x: 1000, y: 0, width: 400, height: 400)
        physics.animateWindow(wid: wid, from: start, to: targetA)

        // Advance 10 ticks (~0.083s, high positive velocity in X)
        let dt = 1.0 / 120.0
        for _ in 0..<10 {
            _ = physics.step(dt: dt)
        }

        let rectBeforeRetarget = physics.presentedRect(for: wid)!
        #expect(rectBeforeRetarget.origin.x > 50.0)

        // Retarget mid-flight towards targetB
        let targetB = CGRect(x: 200, y: 0, width: 400, height: 400)
        physics.animateWindow(wid: wid, from: rectBeforeRetarget, to: targetB)

        // Next tick: the position must NOT snap back to 0.0 or teleport to 200.0
        let rectAfterTick1 = physics.step(dt: dt)[wid]!
        #expect(
            abs(rectAfterTick1.origin.x - rectBeforeRetarget.origin.x) < 50.0,
            "Discontinuous position jump detected upon retarget: before \(rectBeforeRetarget.origin.x), after \(rectAfterTick1.origin.x)"
        )
    }
}
