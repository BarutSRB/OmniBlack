import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M2: Ribbon Swipe Coordinator Tests")
struct RibbonSwipeCoordinatorTests {

    // MARK: - 1. 1:1 Continuous Displacement Tracking

    @Test("Interactive tracking shifts currentOffset 1:1 with deltaX within bounds")
    func testContinuousDisplacementTracking() {
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 500.0,
            activeColumn: 1,
            snappingPoints: [0.0, 500.0, 1000.0],
            viewportWidth: 1000.0
        )

        coordinator.swipeBegan()
        #expect(coordinator.state == .tracking)
        #expect(coordinator.currentOffset == 500.0)

        coordinator.swipeChanged(deltaX: 50.0, velocityX: 200.0)
        #expect(coordinator.currentOffset == 550.0)

        coordinator.swipeChanged(deltaX: -120.0, velocityX: -300.0)
        #expect(coordinator.currentOffset == 430.0)
    }

    // MARK: - 2. Asymptotic Rational Rubber-Banding

    @Test("Rational rubber band exhibits zero at origin and initial slope c = 0.55")
    func testRationalRubberBandProperties() {
        let ceiling: Double = 300.0 // 0.30 * 1000
        let c: Double = 0.55

        // f(0) = 0
        let f0 = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 0.0, ceiling: ceiling, elasticity: c)
        #expect(f0 == 0.0)

        // Derivative near 0: f(dx)/dx ≈ c = 0.55
        let smallX: Double = 0.01
        let fSmall = RibbonSwipeCoordinator.rationalRubberBand(overscroll: smallX, ceiling: ceiling, elasticity: c)
        let slope = fSmall / smallX
        #expect(abs(slope - c) < 0.001)

        // Strictly concave diminishing returns
        let f100 = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 100.0, ceiling: ceiling, elasticity: c)
        let f200 = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 200.0, ceiling: ceiling, elasticity: c)
        let f300 = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 300.0, ceiling: ceiling, elasticity: c)

        #expect(f100 > 0.0)
        #expect(f200 > f100)
        #expect(f300 > f200)
        // Increments must decrease: (f200 - f100) < (f100 - f0)
        #expect((f200 - f100) < (f100 - f0))
        #expect((f300 - f200) < (f200 - f100))

        // Strictly bounded by ceiling d
        let fHuge = RibbonSwipeCoordinator.rationalRubberBand(overscroll: 1_000_000.0, ceiling: ceiling, elasticity: c)
        #expect(fHuge < ceiling)
        #expect(abs(fHuge - ceiling) < 1.0)
    }

    @Test("Inverse rational rubber band exactly inverts rubber band displacement")
    func testInverseRationalRubberBand() {
        let ceiling: Double = 300.0
        let c: Double = 0.55

        let testValues: [Double] = [5.0, 25.0, 80.0, 150.0, 250.0]
        for x in testValues {
            let y = RibbonSwipeCoordinator.rationalRubberBand(overscroll: x, ceiling: ceiling, elasticity: c)
            let xRecovered = RibbonSwipeCoordinator.inverseRationalRubberBand(displacement: y, ceiling: ceiling, elasticity: c)
            #expect(abs(x - xRecovered) < 0.001)
        }
    }

    // MARK: - 3. Inertial Momentum Projection

    @Test("projectMomentum applies viscous decay time constant tau = 0.3328s")
    func testInertialMomentumProjection() {
        let x0: Double = 500.0
        let v: Double = 600.0 // pt/s
        let tau = RibbonSwipeCoordinator.momentumTau

        let projected = RibbonSwipeCoordinator.projectMomentum(position: x0, velocity: v)
        let expected = x0 + v * tau
        #expect(abs(projected - expected) < 1e-6)
        #expect(projected > x0)

        // Negative velocity projects backwards
        let projectedNeg = RibbonSwipeCoordinator.projectMomentum(position: x0, velocity: -600.0)
        #expect(projectedNeg < x0)
    }

    // MARK: - 4. Boundary Snapping & Column Selection

    @Test("swipeEnded snaps to nearest column rest offset after momentum projection")
    func testBoundarySnappingSelection() {
        // Snapping points for 3 columns: Col 0 = 0, Col 1 = 500, Col 2 = 1000
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 450.0,
            activeColumn: 1,
            snappingPoints: [0.0, 500.0, 1000.0],
            viewportWidth: 1000.0
        )

        coordinator.swipeBegan()
        coordinator.swipeChanged(deltaX: 0.0, velocityX: 1000.0)
        // Release with high positive velocity:
        // x_proj = 450 + 1000 * 0.3328 ≈ 782.8
        // Closest to Col 2 (1000.0) vs Col 1 (500.0): |1000 - 782.8| = 217.2 < |500 - 782.8| = 282.8
        coordinator.swipeEnded(releaseVelocityX: 1000.0)

        #expect(coordinator.state == .settling)
        #expect(coordinator.targetColumnIndex == 2)
    }

    // MARK: - 5. Critically Damped Harmonic Oscillator & C1 Continuity

    @Test("Spring ODE guarantees exact C1 velocity continuity at release point t = 0")
    func testC1VelocityContinuityAtHandoff() {
        let y0: Double = 80.0
        let vRelease: Double = 450.0 // pt/s
        let omega0 = RibbonSwipeCoordinator.omega0

        let (posDelta0, vel0) = RibbonSwipeCoordinator.solveCriticallyDampedSpring(
            t: 0.0,
            y0: y0,
            v0: vRelease,
            omega0: omega0
        )

        // At t = 0: position delta must be exactly y0
        #expect(abs(posDelta0 - y0) < 1e-9)

        // At t = 0: instantaneous velocity must be IDENTICALLY vRelease (zero velocity jump)
        #expect(abs(vel0 - vRelease) < 1e-9)
    }

    @Test("Critically damped spring settles monotonically within maximum settle duration")
    func testSpringSimulationConvergence() {
        let coordinator = RibbonSwipeCoordinator(
            initialOffset: 0.0,
            activeColumn: 0,
            snappingPoints: [0.0, 600.0],
            viewportWidth: 1000.0
        )

        coordinator.swipeBegan()
        coordinator.swipeChanged(deltaX: 400.0, velocityX: 500.0)
        coordinator.swipeEnded(releaseVelocityX: 500.0)

        #expect(coordinator.state == .settling)
        #expect(coordinator.targetColumnIndex == 1)

        // Step simulation at 120Hz (dt = 1/120 ≈ 0.00833s)
        let dt: TimeInterval = 1.0 / 120.0
        var settled = false
        var iterations = 0
        let maxIterations = Int(0.400 / dt) // Up to 400ms

        while !settled && iterations < maxIterations {
            let res = coordinator.step(dt: dt)
            settled = res.isSettled
            iterations += 1
        }

        #expect(settled == true)
        #expect(coordinator.state == .idle)
        #expect(coordinator.activeColumnIndex == 1)
        #expect(coordinator.currentOffset == 600.0)
        #expect(iterations <= Int(RibbonSwipeCoordinator.maxSettleDuration / dt) + 2)
    }

    // MARK: - 6. MultiTouchGestureEngine Ribbon Routing

    @Test("MultiTouchGestureEngine routes horizontal swipes to RibbonSwipeCoordinator when enabled")
    func testMultiTouchGestureEngineRibbonRouting() {
        let ribbonCoord = RibbonSwipeCoordinator(
            initialOffset: 0.0,
            activeColumn: 0,
            snappingPoints: [0.0, 500.0],
            viewportWidth: 1000.0
        )

        let engine = MultiTouchGestureEngine(
            ribbonCoordinator: ribbonCoord,
            isRibbonModeEnabled: true,
            gatingHysteresis: 10.0
        )

        final class TestBox: @unchecked Sendable {
            var offset: Double = 0.0
            var col: Int = -1
        }
        let box = TestBox()
        engine.onRibbonOffsetChanged = { offset, col in
            box.offset = offset
            box.col = col
        }

        let now = ProcessInfo.processInfo.systemUptime
        engine.touchBegan(fingerCount: 3, timestamp: now)
        // Small movement below hysteresis (5pt)
        engine.touchMoved(dx: 5.0, dy: 0.0, vx: 50.0, vy: 0.0, fingerCount: 3, timestamp: now + 0.016)
        #expect(engine.activeMode == .none)

        // Movement passing hysteresis horizontally (+20pt)
        engine.touchMoved(dx: 20.0, dy: 0.0, vx: 200.0, vy: 0.0, fingerCount: 3, timestamp: now + 0.032)
        #expect(engine.activeMode == .horizontalRibbon)
        #expect(ribbonCoord.state == .tracking)
        #expect(box.offset == 20.0)

        // Touch ended
        engine.touchEnded(vx: 200.0, vy: 0.0, fingerCount: 3, timestamp: now + 0.048)
        #expect(ribbonCoord.state == .settling)
        #expect(engine.activeMode == .none)
    }
}
