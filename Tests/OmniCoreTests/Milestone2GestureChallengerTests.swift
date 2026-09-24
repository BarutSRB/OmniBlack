import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

// =============================================================================
// MARK: - Milestone 2: RibbonSwipeCoordinator & 120Hz Gesture Kinematics Challenger
// =============================================================================

@Suite("OmniCore Milestone M2: Gesture Kinematics & Spring ODE Empirical Challenger", .serialized)
struct Milestone2GestureChallengerTests: Sendable {

    // MARK: - 1. 1:1 Displacement Fidelity During Interactive Dragging

    @Test("1:1 Displacement Fidelity: Coordinates track finger deltas identically without drift or lag")
    func testContinuousDisplacementOneToOneFidelityAndScrubbing() {
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 600.0,
            activeColumn: 1,
            snappingPoints: [0.0, 600.0, 1200.0, 1800.0],
            viewportWidth: 1920.0
        )

        coordinator.swipeBegan()
        #expect(coordinator.state == .tracking)
        #expect(coordinator.currentOffset == 600.0)

        // Micro-increments at 120Hz (simulating typical trackpad touch movement)
        let microDeltas: [Double] = [0.05, 0.12, 0.45, 1.2, 3.4, 7.8, 12.3, 24.5, -5.2, -18.4, 30.0]
        var expectedOffset = 600.0

        for delta in microDeltas {
            coordinator.swipeChanged(deltaX: delta, velocityX: delta * 120.0)
            expectedOffset += delta
            #expect(abs(coordinator.currentOffset - expectedOffset) < 1e-9,
                    "Fidelity violation: expected \(expectedOffset), got \(coordinator.currentOffset)")
        }

        // Rapid bidirectional scrubbing (100 oscillations)
        for i in 0..<100 {
            let scrubDelta = (i % 2 == 0) ? 15.75 : -15.75
            coordinator.swipeChanged(deltaX: scrubDelta, velocityX: scrubDelta * 120.0)
            expectedOffset += scrubDelta
            #expect(abs(coordinator.currentOffset - expectedOffset) < 1e-9)
        }

        // Long trajectory accumulation check (10,000 steps within valid bounds [0, 1800])
        let step = 0.05
        for _ in 0..<10_000 {
            coordinator.swipeChanged(deltaX: step, velocityX: 50.0)
            expectedOffset += step
        }
        #expect(abs(coordinator.currentOffset - expectedOffset) < 1e-7,
                "Accumulated drift over 10,000 steps must be within floating-point epsilon")
    }

    // MARK: - 2. Asymptotic Rational Rubber-Banding Limits

    @Test("Asymptotic Rubber-Banding: Absolute displacement never exceeds ceiling d = 0.30 * W_view under extreme drags")
    func testAsymptoticRationalRubberBandingExtremeBoundLimits() {
        let viewports: [Double] = [800.0, 1080.0, 1920.0, 2560.0, 3840.0, 5120.0, 6016.0]
        let extremeDeltas: [Double] = [
            10.0, 50.0, 100.0, 500.0, 1_000.0, 5_000.0,
            10_000.0, 50_000.0, 100_000.0, 500_000.0, 1_000_000.0, 1e9, 1e12
        ]

        for vw in viewports {
            let ceiling = 0.30 * vw
            let elasticity = RibbonSwipeCoordinator.rubberBandElasticity

            // Verify f(0) = 0
            let f0 = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 0.0, ceiling: ceiling, elasticity: elasticity)
            #expect(f0 == 0.0)

            // Verify initial derivative f'(0) ≈ elasticity (0.55)
            let smallDx = 1e-4
            let fSmall = RibbonSwipeCoordinator.rationalRubberBand(overscroll: smallDx, ceiling: ceiling, elasticity: elasticity)
            let initialSlope = fSmall / smallDx
            #expect(abs(initialSlope - elasticity) < 1e-3, "Initial slope must match elasticity \(elasticity)")

            var previousX = 0.0
            var previousF = 0.0
            var previousSecantSlope = Double.greatestFiniteMagnitude

            for delta in extremeDeltas {
                let fPos = RibbonSwipeCoordinator.rationalRubberBand(overscroll: delta, ceiling: ceiling, elasticity: elasticity)
                let fNeg = RibbonSwipeCoordinator.rationalRubberBand(overscroll: -delta, ceiling: ceiling, elasticity: elasticity)

                // Symmetrical property: f(-x) = -f(x)
                #expect(abs(fPos + fNeg) < 1e-9, "Rubber banding must be strictly odd: f(-x) = -f(x)")

                // Strict ceiling constraint: |f(x)| < d for all finite x
                #expect(fPos < ceiling, "Positive overscroll \(delta) produced \(fPos) exceeding ceiling \(ceiling)")
                #expect(fPos >= 0.0, "Positive overscroll must produce non-negative displacement")
                #expect(fNeg > -ceiling, "Negative overscroll -\(delta) produced \(fNeg) exceeding ceiling -\(ceiling)")

                // Strict monotonicity: f(x2) > f(x1) for x2 > x1
                #expect(fPos > previousF, "Monotonicity violated at delta \(delta)")

                // Strict concavity (diminishing returns): secant slope [f(x2) - f(x1)] / (x2 - x1) strictly decreases
                let dx = delta - previousX
                let secantSlope = (fPos - previousF) / dx
                #expect(secantSlope < previousSecantSlope,
                        "Concavity violated: secant slope failed to decrease at delta \(delta): \(secantSlope) >= \(previousSecantSlope)")

                previousSecantSlope = secantSlope
                previousX = delta
                previousF = fPos
            }

            // Verify extreme asymptotic limit at 1e12 pt
            let fExtreme = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 1e12, ceiling: ceiling, elasticity: elasticity)
            #expect(ceiling - fExtreme < 0.001, "At 1e12 pt, f(x) must converge asymptotically to ceiling d")
            #expect(fExtreme < ceiling, "f(x) must strictly never equal or exceed ceiling")
        }

        // Live coordinator boundary challenge with 100,000 pt drag
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 0.0,
            activeColumn: 0,
            snappingPoints: [0.0, 1000.0],
            viewportWidth: 1920.0
        )
        let maxCeiling = 0.30 * 1920.0 // 576.0 pt

        // Swipe left into negative overscroll
        coordinator.swipeBegan()
        coordinator.swipeChanged(deltaX: -100_000.0, velocityX: -5000.0)
        #expect(coordinator.currentOffset > -maxCeiling,
                "Coordinator negative offset \(coordinator.currentOffset) exceeded asymptotic ceiling -\(maxCeiling)")
        #expect(coordinator.currentOffset < 0.0)

        // Swipe right into positive overscroll past 1000.0
        coordinator.swipeBegan(initialOffset: 1000.0, activeColumn: 1)
        coordinator.swipeChanged(deltaX: 100_000.0, velocityX: 5000.0)
        #expect(coordinator.currentOffset < 1000.0 + maxCeiling,
                "Coordinator positive offset \(coordinator.currentOffset) exceeded asymptotic ceiling \(1000.0 + maxCeiling)")
        #expect(coordinator.currentOffset > 1000.0)
    }

    // MARK: - 3. Inverse Rubber-Band Function Accuracy

    @Test("Inverse Rubber-Band: f^-1(f(x)) identically inverts overscroll for catch-and-drag interruption")
    func testInverseRubberBandFunctionAccuracyAndEdgeCases() {
        let ceiling = 576.0 // 0.30 * 1920
        let elasticity = RibbonSwipeCoordinator.rubberBandElasticity

        let testValues: [Double] = [
            0.001, 0.01, 0.1, 1.0, 5.0, 25.0, 100.0, 250.0,
            500.0, 1_000.0, 5_000.0, 20_000.0, 100_000.0
        ]

        for x in testValues {
            // Forward then inverse for positive overscroll
            let yPos = RibbonSwipeCoordinator.rationalRubberBand(overscroll: x, ceiling: ceiling, elasticity: elasticity)
            let xRecoveredPos = RibbonSwipeCoordinator.inverseRationalRubberBand(displacement: yPos, ceiling: ceiling, elasticity: elasticity)
            let relErrorPos = abs(x - xRecoveredPos) / x
            #expect(relErrorPos < 1e-4, "Positive inversion error too large for x=\(x): recovered=\(xRecoveredPos)")

            // Forward then inverse for negative overscroll
            let yNeg = RibbonSwipeCoordinator.rationalRubberBand(overscroll: -x, ceiling: ceiling, elasticity: elasticity)
            let xRecoveredNeg = RibbonSwipeCoordinator.inverseRationalRubberBand(displacement: yNeg, ceiling: ceiling, elasticity: elasticity)
            let relErrorNeg = abs(-x - xRecoveredNeg) / x
            #expect(relErrorNeg < 1e-4, "Negative inversion error too large for x=-\(x): recovered=\(xRecoveredNeg)")
        }

        // Dual inverse-first roundtrip: f(f^-1(y)) ≈ y for y in [0.01 * d, 0.99 * d]
        let fractions: [Double] = [0.01, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.99]
        for frac in fractions {
            let y = frac * ceiling
            let xFromY = RibbonSwipeCoordinator.inverseRationalRubberBand(displacement: y, ceiling: ceiling, elasticity: elasticity)
            let yRecovered = RibbonSwipeCoordinator.rationalRubberBand(overscroll: xFromY, ceiling: ceiling, elasticity: elasticity)
            #expect(abs(y - yRecovered) < 1e-3, "Inverse-first roundtrip mismatch for y=\(y): recovered=\(yRecovered)")
        }

        // Out-of-bounds safety: y >= ceiling must clamp smoothly without division by zero or NaN
        let outOfBoundsY = [ceiling, ceiling * 1.05, ceiling * 2.0, 1e6]
        for y in outOfBoundsY {
            let xClamped = RibbonSwipeCoordinator.inverseRationalRubberBand(displacement: y, ceiling: ceiling, elasticity: elasticity)
            #expect(!xClamped.isNaN, "Clamped inverse must not produce NaN")
            #expect(!xClamped.isInfinite, "Clamped inverse must not produce Infinity")
            #expect(xClamped > 0.0, "Clamped inverse must be strictly positive")
        }
    }

    // MARK: - 4. Momentum Projection Accuracy

    @Test("Momentum Projection: Inertial trajectory satisfies x_proj = x + v * tau (tau ≈ 0.3328s)")
    func testMomentumProjectionTrajectoryAccuracy() {
        let tau = RibbonSwipeCoordinator.momentumTau
        let expectedTau = 1.0 / 3.004505
        #expect(abs(tau - expectedTau) < 1e-7)

        let initialPositions: [Double] = [0.0, 250.0, 500.0, 1000.0, 2400.0]
        let velocities: [Double] = [-10000.0, -4000.0, -1200.0, -300.0, 0.0, 300.0, 1200.0, 4000.0, 10000.0]

        for pos in initialPositions {
            for v in velocities {
                let projected = RibbonSwipeCoordinator.projectMomentum(position: pos, velocity: v, tau: tau)
                let expected = pos + v * tau
                #expect(abs(projected - expected) < 1e-9, "Momentum projection failed for pos=\(pos), v=\(v)")

                if v == 0.0 {
                    #expect(projected == pos, "Zero velocity must yield identical projected position")
                } else if v > 0.0 {
                    #expect(projected > pos, "Positive velocity must project forward")
                } else {
                    #expect(projected < pos, "Negative velocity must project backward")
                }
            }
        }

        // Snapping selection under momentum projection
        let snappingPoints = [0.0, 600.0, 1200.0, 1800.0]
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 200.0,
            activeColumn: 0,
            snappingPoints: snappingPoints,
            viewportWidth: 1920.0
        )

        // Case A: Slow release at 200 pt (v = 100 pt/s)
        // x_proj = 200 + 100 * 0.332834 = 233.28 -> closest to 0 (dist 233.28 vs 366.72 to 600)
        coordinator.swipeBegan(initialOffset: 200.0)
        coordinator.swipeEnded(releaseVelocityX: 100.0)
        #expect(coordinator.targetColumnIndex == 0)

        // Case B: Moderate flick at 200 pt (v = 1000 pt/s)
        // x_proj = 200 + 1000 * 0.332834 = 532.83 -> closest to 600 (col 1)
        coordinator.swipeBegan(initialOffset: 200.0)
        coordinator.swipeEnded(releaseVelocityX: 1000.0)
        #expect(coordinator.targetColumnIndex == 1)

        // Case C: Strong flick at 200 pt (v = 2500 pt/s)
        // x_proj = 200 + 2500 * 0.332834 = 1032.08 -> closest to 1200 (col 2)
        coordinator.swipeBegan(initialOffset: 200.0)
        coordinator.swipeEnded(releaseVelocityX: 2500.0)
        #expect(coordinator.targetColumnIndex == 2)

        // Case D: Extreme flick (v = 100,000 pt/s) -> clamps to terminal column (col 3)
        coordinator.swipeBegan(initialOffset: 200.0)
        coordinator.swipeEnded(releaseVelocityX: 100_000.0)
        #expect(coordinator.targetColumnIndex == 3)

        // Case E: Extreme backward flick (v = -100,000 pt/s) -> clamps to first column (col 0)
        coordinator.swipeBegan(initialOffset: 1200.0)
        coordinator.swipeEnded(releaseVelocityX: -100_000.0)
        #expect(coordinator.targetColumnIndex == 0)
    }

    // MARK: - 5. C1 Velocity Continuity at Release Handoff

    @Test("C1 Velocity Continuity: Spring initial velocity identically matches finger release velocity (v_spring(0) == v_release)")
    func testC1VelocityContinuityAtSpringReleaseHandoff() {
        let omega0 = RibbonSwipeCoordinator.omega0

        let initialOffsets: [Double] = [-2000.0, -500.0, -50.0, 0.0, 50.0, 500.0, 2000.0]
        let releaseVelocities: [Double] = [-10000.0, -2500.0, -450.0, 0.0, 450.0, 2500.0, 10000.0]

        for y0 in initialOffsets {
            for vRelease in releaseVelocities {
                let (posDelta0, vel0) = RibbonSwipeCoordinator.solveCriticallyDampedSpring(
                    t: 0.0,
                    y0: y0,
                    v0: vRelease,
                    omega0: omega0
                )

                // C0 continuity: position delta at t=0 is exactly y0
                #expect(abs(posDelta0 - y0) < 1e-12, "C0 position discontinuity at t=0 for y0=\(y0), v=\(vRelease)")

                // C1 continuity: instantaneous velocity at t=0 matches vRelease within float precision
                #expect(abs(vel0 - vRelease) < 1e-11, "C1 velocity discontinuity at t=0 for y0=\(y0), v=\(vRelease)")

                // Centered numerical differentiation check: [x(dt) - x(-dt)] / (2*dt) -> vRelease as dt -> 0
                // Centered differences cancel O(dt) acceleration terms, leaving O(dt^2) error
                let dt = 1e-5
                let (posDeltaPlus, _) = RibbonSwipeCoordinator.solveCriticallyDampedSpring(
                    t: dt,
                    y0: y0,
                    v0: vRelease,
                    omega0: omega0
                )
                let (posDeltaMinus, _) = RibbonSwipeCoordinator.solveCriticallyDampedSpring(
                    t: -dt,
                    y0: y0,
                    v0: vRelease,
                    omega0: omega0
                )
                let numericalVelocity = (posDeltaPlus - posDeltaMinus) / (2.0 * dt)
                let error = abs(numericalVelocity - vRelease)
                #expect(error < 1e-2 * max(1.0, abs(vRelease)),
                        "Centered derivative failed to match vRelease: numerical=\(numericalVelocity), analytical=\(vRelease)")
            }
        }
    }

    // MARK: - 6. Settle Guarantees & Monotonic Convergence

    @Test("Settle Guarantees: Spring settles to target snap offset within 375ms across all velocity and position conditions")
    func testCriticallyDampedSpringSettleGuaranteesAndNoOvershoot() {
        let snappingPoints = [0.0, 600.0, 1200.0]
        let dt120: TimeInterval = 1.0 / 120.0 // 8.333 ms

        struct TestCase {
            let startOffset: Double
            let swipeDelta: Double
            let releaseVelocity: Double
            let expectedTargetIndex: Int
        }

        let cases: [TestCase] = [
            // A. Small drag, zero velocity release (quasi-static)
            TestCase(startOffset: 0.0, swipeDelta: 350.0, releaseVelocity: 0.0, expectedTargetIndex: 1),
            // B. High-velocity forward flick from Col 0 past Col 1 toward Col 2
            TestCase(startOffset: 0.0, swipeDelta: 400.0, releaseVelocity: 2500.0, expectedTargetIndex: 2),
            // C. Reverse flick against drag direction
            TestCase(startOffset: 0.0, swipeDelta: 500.0, releaseVelocity: -1800.0, expectedTargetIndex: 0),
            // D. Sub-pixel micro drag
            TestCase(startOffset: 600.0, swipeDelta: 0.5, releaseVelocity: 2.0, expectedTargetIndex: 1),
            // E1. Boundary rubber-band rebound with high forward velocity projecting into Col 1
            // x_release ≈ -186.13, x_proj = -186.13 + 1500 * 0.332834 ≈ 313.12 -> closer to 600 (Col 1)
            TestCase(startOffset: 0.0, swipeDelta: -500.0, releaseVelocity: 1500.0, expectedTargetIndex: 1),
            // E2. Boundary rubber-band rebound with low forward velocity staying in Col 0
            // x_release ≈ -186.13, x_proj = -186.13 + 400 * 0.332834 ≈ -53.0 -> closer to 0 (Col 0)
            TestCase(startOffset: 0.0, swipeDelta: -500.0, releaseVelocity: 400.0, expectedTargetIndex: 0),
            // F. Boundary rubber-band rebound released with leftward velocity (rebounding back into Col 0)
            TestCase(startOffset: 0.0, swipeDelta: -500.0, releaseVelocity: -1500.0, expectedTargetIndex: 0)
        ]

        for (idx, tc) in cases.enumerated() {
            let coordinator = RibbonSwipeCoordinator(
                initialOffset: tc.startOffset,
                activeColumn: 0,
                snappingPoints: snappingPoints,
                viewportWidth: 1920.0
            )

            coordinator.swipeBegan(initialOffset: tc.startOffset)
            coordinator.swipeChanged(deltaX: tc.swipeDelta, velocityX: tc.releaseVelocity)
            coordinator.swipeEnded(releaseVelocityX: tc.releaseVelocity)

            #expect(coordinator.state == .settling, "Case \(idx): coordinator must be in settling state")
            #expect(coordinator.targetColumnIndex == tc.expectedTargetIndex,
                    "Case \(idx): target column expected \(tc.expectedTargetIndex), got \(coordinator.targetColumnIndex)")

            let targetSnap = snappingPoints[tc.expectedTargetIndex]
            var elapsedTime: TimeInterval = 0.0
            var settled = false

            // Step at 120Hz
            while !settled && elapsedTime < 0.500 {
                let res = coordinator.step(dt: dt120)
                settled = res.isSettled
                elapsedTime += dt120
            }

            #expect(settled == true, "Case \(idx): spring must settle within max duration")
            #expect(elapsedTime <= RibbonSwipeCoordinator.maxSettleDuration + 2.0 * dt120,
                    "Case \(idx): settling time \(elapsedTime)s exceeded maxSettleDuration \(RibbonSwipeCoordinator.maxSettleDuration)s")
            #expect(coordinator.state == .idle, "Case \(idx): coordinator state must return to idle")
            #expect(coordinator.activeColumnIndex == tc.expectedTargetIndex, "Case \(idx): active column mismatch")
            #expect(abs(coordinator.currentOffset - targetSnap) < 1e-9,
                    "Case \(idx): final offset \(coordinator.currentOffset) must match snap point \(targetSnap)")
            #expect(coordinator.currentVelocity == 0.0, "Case \(idx): final velocity must be 0.0")
        }
    }

    @Test("Variable Frame Rate Resilience: Spring settles accurately under 60Hz, 120Hz, 240Hz, and frame drops")
    func testVariableFrameRateSpringSettlement() {
        let snappingPoints = [0.0, 800.0]
        let frameDelays: [[TimeInterval]] = [
            // Constant 60Hz
            Array(repeating: 1.0 / 60.0, count: 30),
            // Constant 240Hz
            Array(repeating: 1.0 / 240.0, count: 100),
            // Jittered / frame-drop simulation (occasional 33ms or 50ms hitch)
            [0.008, 0.008, 0.033, 0.008, 0.050, 0.008, 0.016, 0.008, 0.008, 0.040, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008, 0.008]
        ]

        for (profileIdx, delays) in frameDelays.enumerated() {
            let coordinator = RibbonSwipeCoordinator(
                initialOffset: 0.0,
                activeColumn: 0,
                snappingPoints: snappingPoints,
                viewportWidth: 1920.0
            )

            coordinator.swipeBegan()
            coordinator.swipeChanged(deltaX: 500.0, velocityX: 800.0)
            coordinator.swipeEnded(releaseVelocityX: 800.0)

            #expect(coordinator.state == .settling)
            #expect(coordinator.targetColumnIndex == 1)

            var settled = false
            var totalTime = 0.0

            for dt in delays {
                let res = coordinator.step(dt: dt)
                totalTime += dt
                if res.isSettled {
                    settled = true
                    break
                }
            }

            if !settled {
                // If not yet settled by sequence, complete with remaining standard steps
                while !settled && totalTime < 0.400 {
                    let dt = 1.0 / 120.0
                    let res = coordinator.step(dt: dt)
                    settled = res.isSettled
                    totalTime += dt
                }
            }

            #expect(settled == true, "Profile \(profileIdx): failed to settle")
            #expect(totalTime <= RibbonSwipeCoordinator.maxSettleDuration + 0.02,
                    "Profile \(profileIdx): settlement time \(totalTime) exceeded cutoff")
            #expect(coordinator.currentOffset == 800.0)
            #expect(coordinator.state == .idle)
        }
    }

    // MARK: - 7. Interactive Interruption & Catch-and-Drag Continuity

    @Test("Catch-and-Drag: In-flight settling animation can be interrupted without visual teleportation")
    func testInteractiveInterruptionCatchAndDragContinuity() {
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 0.0,
            activeColumn: 0,
            snappingPoints: [0.0, 1000.0],
            viewportWidth: 1920.0
        )

        // Begin swipe and release to trigger spring
        coordinator.swipeBegan()
        coordinator.swipeChanged(deltaX: 700.0, velocityX: 600.0)
        coordinator.swipeEnded(releaseVelocityX: 600.0)
        #expect(coordinator.state == .settling)

        // Step spring for ~100ms (12 ticks at 120Hz)
        let dt = 1.0 / 120.0
        for _ in 0..<12 {
            _ = coordinator.step(dt: dt)
        }

        // Interrupt in-flight!
        let inFlightOffset = coordinator.currentOffset
        #expect(inFlightOffset > 0.0 && inFlightOffset < 1000.0)

        // User touches trackpad again (catch)
        coordinator.swipeBegan(initialOffset: inFlightOffset)
        #expect(coordinator.state == .tracking)
        #expect(abs(coordinator.currentOffset - inFlightOffset) < 1e-9,
                "Visual position jumped on catch-and-drag touch down!")

        // Continue dragging smoothly
        coordinator.swipeChanged(deltaX: 50.0, velocityX: 300.0)
        #expect(abs(coordinator.currentOffset - (inFlightOffset + 50.0)) < 1e-9,
                "Displacement continuity broken after catch-and-drag interruption")
    }
}
