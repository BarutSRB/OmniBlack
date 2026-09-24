import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Animation Curve & Physics Parameter Suite", .serialized)
struct AnimationCurveTests: Sendable {

    // =========================================================================
    // MARK: - 1. Cubic Bezier Boundaries & Monotonicity
    // =========================================================================

    @Test("Cubic Bezier: Boundary exactness at t = 0.0 and t = 1.0")
    func testCubicBezierBoundaries() {
        let presets: [CubicBezierConfig] = [
            .linear, .ease, .easeIn, .easeOut, .easeInOut, .overshoot, .hyprlandBezier
        ]

        for config in presets {
            let solver = CubicBezierSolver(config: config)
            #expect(solver.evaluate(at: 0.0) == 0.0)
            #expect(solver.evaluate(at: 1.0) == 1.0)
            // Out of range clamping
            #expect(solver.evaluate(at: -0.5) == 0.0)
            #expect(solver.evaluate(at: 1.5) == 1.0)
        }
    }

    @Test("Cubic Bezier: .linear evaluates to identity f(t) == t across [0, 1]")
    func testCubicBezierLinearIdentity() {
        let solver = CubicBezierSolver(config: .linear)
        for i in 0...100 {
            let t = Double(i) / 100.0
            let y = solver.evaluate(at: t)
            #expect(abs(y - t) < 1e-7)
        }
    }

    @Test("Cubic Bezier: Standard CSS curves are strictly monotonic on [0, 1]")
    func testCubicBezierMonotonicity() {
        let standardCurves: [CubicBezierConfig] = [
            .linear, .ease, .easeIn, .easeOut, .easeInOut
        ]

        for config in standardCurves {
            let solver = CubicBezierSolver(config: config)
            var previousY = -1.0
            for i in 0...1000 {
                let t = Double(i) / 1000.0
                let y = solver.evaluate(at: t)
                #expect(y >= previousY - 1e-9, "Curve decreased at t=\(t): y=\(y), prev=\(previousY)")
                previousY = y
            }
        }
    }

    // =========================================================================
    // MARK: - 2. Cubic Bezier Overshoot & Anticipation
    // =========================================================================

    @Test("Cubic Bezier: .overshoot curve peaks above 1.0 and settles to 1.0")
    func testCubicBezierPositiveOvershoot() {
        let solver = CubicBezierSolver(config: .overshoot)
        var maxObservedY = 0.0
        var maxObservedT = 0.0

        for i in 0...200 {
            let t = Double(i) / 200.0
            let y = solver.evaluate(at: t)
            if y > maxObservedY {
                maxObservedY = y
                maxObservedT = t
            }
        }

        // Overshoot curve must exceed 1.08 (iconic spring popin feel)
        #expect(maxObservedY > 1.08, "Peak overshoot was insufficient: \(maxObservedY)")
        #expect(maxObservedT > 0.4 && maxObservedT < 0.8)
        #expect(solver.evaluate(at: 1.0) == 1.0)
    }

    @Test("Cubic Bezier: Anticipate curve dips below 0.0 and settles to 1.0")
    func testCubicBezierNegativeAnticipation() {
        // Anticipate curve: P1 = (0.36, 0.0), P2 = (0.66, -0.56)
        let config = CubicBezierConfig(x1: 0.36, y1: 0.0, x2: 0.66, y2: -0.56)
        let solver = CubicBezierSolver(config: config)

        var minObservedY = 0.0
        for i in 0...200 {
            let t = Double(i) / 200.0
            let y = solver.evaluate(at: t)
            if y < minObservedY {
                minObservedY = y
            }
        }

        #expect(minObservedY < -0.05, "Did not anticipate below zero: \(minObservedY)")
        #expect(solver.evaluate(at: 1.0) == 1.0)
    }

    @Test("Cubic Bezier: .hyprlandBezier has gentle terminal overshoot")
    func testCubicBezierHyprlandDefault() {
        let solver = CubicBezierSolver(config: .hyprlandBezier)
        var maxObservedY = 0.0

        for i in 0...100 {
            let t = Double(i) / 100.0
            let y = solver.evaluate(at: t)
            if y > maxObservedY {
                maxObservedY = y
            }
        }

        // Hyprland bezier has y2 = 1.05, peaking slightly above 1.0
        #expect(maxObservedY > 1.001 && maxObservedY < 1.06)
        #expect(solver.evaluate(at: 1.0) == 1.0)
    }

    @Test("Cubic Bezier: Robust bisection fallback when derivative dx/du is zero")
    func testCubicBezierZeroDerivativeBisection() {
        // Extreme curve with flat derivative at u = 0.5: x1 = 1.0, x2 = 0.0
        let flatCurve = CubicBezierConfig(x1: 1.0, y1: 0.0, x2: 0.0, y2: 1.0)
        let solver = CubicBezierSolver(config: flatCurve)

        let uSolved = solver.solveU(forX: 0.5)
        #expect(abs(uSolved - 0.5) < 1e-5)
        #expect(abs(solver.sampleX(uSolved) - 0.5) < 1e-5)
        #expect(abs(solver.evaluate(at: 0.5) - 0.5) < 1e-5)
    }

    @Test("Cubic Bezier: Analytical velocity matches finite differences")
    func testCubicBezierVelocityAccuracy() {
        let solver = CubicBezierSolver(config: .easeInOut)
        let dt = 1e-5

        for i in 1...9 {
            let t = Double(i) / 10.0
            let vAnalytical = solver.velocity(at: t)
            let vFD = (solver.evaluate(at: t + dt) - solver.evaluate(at: t - dt)) / (2.0 * dt)
            #expect(abs(vAnalytical - vFD) < 1e-3, "Mismatch at t=\(t): analytical \(vAnalytical) vs finite diff \(vFD)")
        }
    }

    // =========================================================================
    // MARK: - 3. Spring Configuration Invariants & Formulas
    // =========================================================================

    @Test("SpringConfiguration: Preset values verify expected physical constants")
    func testSpringPresetsConstants() {
        // 1. .hyprlandSnappy
        let snappy = SpringConfiguration.hyprlandSnappy
        #expect(abs(snappy.dampingRatio - 0.82) < 1e-12)
        #expect(abs(snappy.angularFrequency - 34.0) < 1e-12)
        #expect(abs(snappy.stiffness - 1156.0) < 1e-12) // 34^2
        #expect(abs(snappy.damping - 55.76) < 1e-12)   // 2 * 0.82 * 34

        // 2. .hyprlandEasy
        let easy = SpringConfiguration.hyprlandEasy
        #expect(abs(easy.dampingRatio - 0.90) < 1e-12)
        #expect(abs(easy.angularFrequency - 26.0) < 1e-12)
        #expect(abs(easy.stiffness - 676.0) < 1e-12)   // 26^2
        #expect(abs(easy.damping - 46.80) < 1e-12)    // 2 * 0.9 * 26

        // 3. .criticallyDamped
        let cd = SpringConfiguration.criticallyDamped
        #expect(abs(cd.dampingRatio - 1.0) < 1e-12)
        #expect(abs(cd.angularFrequency - 28.0) < 1e-12)
        #expect(abs(cd.stiffness - 784.0) < 1e-12)     // 28^2
        #expect(abs(cd.damping - 56.0) < 1e-12)       // 2 * 1.0 * 28

        // 4. .missionControl
        let mc = SpringConfiguration.missionControl
        #expect(abs(mc.dampingRatio - 1.0) < 1e-12)
        #expect(abs(mc.angularFrequency - (8.0 * .pi)) < 1e-12)
        #expect(abs(mc.stiffness - (64.0 * .pi * .pi)) < 1e-6)
        #expect(abs(mc.damping - (16.0 * .pi)) < 1e-6)
    }

    @Test("SpringConfiguration: Bi-directional conversion round-trip")
    func testSpringFormulasRoundTrip() {
        // Construct via stiffness and damping
        let k = 500.0
        let c = 40.0
        let m = 2.0
        let config1 = SpringConfiguration(stiffness: k, damping: c, mass: m)

        let expectedOmega = sqrt(k / m) // sqrt(250) ≈ 15.811388
        let expectedZeta = c / (2.0 * m * expectedOmega) // 40 / (4 * 15.811388) ≈ 0.6324555

        #expect(abs(config1.angularFrequency - expectedOmega) < 1e-10)
        #expect(abs(config1.dampingRatio - expectedZeta) < 1e-10)

        // Construct via dampingRatio and angularFrequency
        let config2 = SpringConfiguration(dampingRatio: expectedZeta, angularFrequency: expectedOmega, mass: m)
        #expect(abs(config2.stiffness - k) < 1e-10)
        #expect(abs(config2.damping - c) < 1e-10)
    }

    @Test("SpringConfiguration: Mass scaling laws hold correctly")
    func testSpringMassScaling() {
        var spring = SpringConfiguration(stiffness: 1000.0, damping: 50.0, mass: 1.0)
        let initialOmega = spring.angularFrequency
        let initialZeta = spring.dampingRatio

        // Quadrupling mass from 1.0 to 4.0 should halve omega_n and halve zeta
        spring.mass = 4.0
        #expect(abs(spring.angularFrequency - (initialOmega / 2.0)) < 1e-10)
        #expect(abs(spring.dampingRatio - (initialZeta / 2.0)) < 1e-10)
    }

    // =========================================================================
    // MARK: - 4. AnimationCurve Enum & Concurrency
    // =========================================================================

    @Test("AnimationCurve: Equality and case discrimination")
    func testAnimationCurveEquality() {
        let c1 = AnimationCurve.hyprlandSnappy
        let c2 = AnimationCurve.spring(.hyprlandSnappy)
        let c3 = AnimationCurve.ease
        let c4 = AnimationCurve.bezier(.ease)

        #expect(c1 == c2)
        #expect(c3 == c4)
        #expect(c1 != c3)
        #expect(c1.isSpring)
        #expect(!c1.isBezier)
        #expect(c3.isBezier)
        #expect(!c3.isSpring)
    }

    @Test("Swift 6 Concurrency: AnimationCurve is Sendable across Task boundaries")
    func testAnimationCurveSendableConcurrency() async {
        let curve = AnimationCurve.hyprlandEasy

        let result = await Task { () -> Bool in
            guard case .spring(let config) = curve else { return false }
            return abs(config.dampingRatio - 0.90) < 1e-6
        }.value

        #expect(result)
    }
}
