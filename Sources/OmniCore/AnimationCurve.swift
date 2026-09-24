import Foundation
import CoreGraphics

// =============================================================================
// MARK: - 1. Cubic Bezier Configuration & Presets
// =============================================================================

/// Configuration defining a cubic Bezier timing curve with control points P1 and P2.
/// P0 is fixed at (0, 0) and P3 is fixed at (1, 1).
/// x1 and x2 are clamped to [0, 1] to ensure monotonic progression through time.
/// y1 and y2 support values outside [0, 1] to allow overshoot and anticipation.
public struct CubicBezierConfig: Sendable, Equatable, Codable {
    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        // Clamp x coordinates to [0, 1] to guarantee time monotonicity
        self.x1 = min(1.0, max(0.0, x1))
        self.y1 = y1
        self.x2 = min(1.0, max(0.0, x2))
        self.y2 = y2
    }

    // --- Standard CSS / CoreAnimation Presets ---
    public static let linear = CubicBezierConfig(x1: 0.0, y1: 0.0, x2: 1.0, y2: 1.0)
    public static let ease = CubicBezierConfig(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1.0)
    public static let easeIn = CubicBezierConfig(x1: 0.42, y1: 0.0, x2: 1.0, y2: 1.0)
    public static let easeOut = CubicBezierConfig(x1: 0.0, y1: 0.0, x2: 0.58, y2: 1.0)
    public static let easeInOut = CubicBezierConfig(x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)

    // --- Hyprland & Overshoot Presets ---
    /// Snappy curve with distinct spring-like overshoot (peaks at ~1.10).
    public static let overshoot = CubicBezierConfig(x1: 0.34, y1: 1.56, x2: 0.64, y2: 1.0)
    /// Canonical Hyprland default bezier curve (bezier = myBezier, 0.05, 0.9, 0.1, 1.05).
    public static let hyprlandBezier = CubicBezierConfig(x1: 0.05, y1: 0.9, x2: 0.1, y2: 1.05)
}

// =============================================================================
// MARK: - 2. Cubic Bezier Solver (Newton-Raphson + Bisection)
// =============================================================================

/// Evaluates cubic Bezier curves using Newton-Raphson root finding on [0, 1]
/// with a bisection fallback for robustness near zero-derivative inflection points.
public struct CubicBezierSolver: Sendable {
    public let config: CubicBezierConfig

    // Polynomial coefficients for x(u) = ax*u^3 + bx*u^2 + cx*u
    private let ax: Double
    private let bx: Double
    private let cx: Double

    // Polynomial coefficients for y(u) = ay*u^3 + by*u^2 + cy*u
    private let ay: Double
    private let by: Double
    private let cy: Double

    public init(config: CubicBezierConfig) {
        self.config = config

        self.cx = 3.0 * config.x1
        self.bx = 3.0 * (config.x2 - config.x1) - self.cx
        self.ax = 1.0 - self.cx - self.bx

        self.cy = 3.0 * config.y1
        self.by = 3.0 * (config.y2 - config.y1) - self.cy
        self.ay = 1.0 - self.cy - self.by
    }

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.init(config: CubicBezierConfig(x1: x1, y1: y1, x2: x2, y2: y2))
    }

    /// Evaluates coordinate x at curve parameter u.
    public func sampleX(_ u: Double) -> Double {
        ((ax * u + bx) * u + cx) * u
    }

    /// Evaluates coordinate y at curve parameter u.
    public func sampleY(_ u: Double) -> Double {
        ((ay * u + by) * u + cy) * u
    }

    /// First derivative dx/du at curve parameter u.
    public func derivativeX(_ u: Double) -> Double {
        (3.0 * ax * u + 2.0 * bx) * u + cx
    }

    /// First derivative dy/du at curve parameter u.
    public func derivativeY(_ u: Double) -> Double {
        (3.0 * ay * u + 2.0 * by) * u + cy
    }

    /// Solves for curve parameter u in [0, 1] such that sampleX(u) == t.
    public func solveU(forX t: Double, epsilon: Double = 1e-7, maxIterations: Int = 16) -> Double {
        if t <= 0.0 { return 0.0 }
        if t >= 1.0 { return 1.0 }

        var uMin: Double = 0.0
        var uMax: Double = 1.0
        var u: Double = t // Initial estimate

        for _ in 0..<maxIterations {
            let currentX = sampleX(u)
            let error = currentX - t
            if abs(error) < epsilon {
                return u
            }

            // Update bracket
            if error > 0.0 {
                uMax = u
            } else {
                uMin = u
            }

            let dx = derivativeX(u)
            if abs(dx) > 1e-12 {
                let nextU = u - error / dx
                if nextU > uMin && nextU < uMax {
                    u = nextU
                    continue
                }
            }

            // Fallback to bisection
            u = 0.5 * (uMin + uMax)
        }
        return u
    }

    /// Evaluates curve value y(t) given normalized time t in [0, 1].
    /// Supports overshoot: return value can be < 0.0 or > 1.0.
    public func evaluate(at t: Double) -> Double {
        if t <= 0.0 { return 0.0 }
        if t >= 1.0 { return 1.0 }
        let u = solveU(forX: t)
        return sampleY(u)
    }

    /// Analytical instantaneous velocity (dy / dx) at normalized time t.
    public func velocity(at t: Double) -> Double {
        let clamped = min(1.0, max(0.0, t))
        let u = solveU(forX: clamped)
        let dx = derivativeX(u)
        guard abs(dx) > 1e-12 else { return 0.0 }
        return derivativeY(u) / dx
    }
}

// =============================================================================
// MARK: - 3. Spring Configuration & Presets
// =============================================================================

/// Configures second-order damped harmonic spring dynamics for window animations.
/// Exposes mass, stiffness, damping, dampingRatio, and angularFrequency with
/// exact bi-directional mathematical conversions.
public struct SpringConfiguration: Sendable, Equatable, Codable {
    /// Physical mass of the window oscillator (kg). Default is 1.0.
    public var mass: Double

    /// Spring stiffness constant (k, N/m). Governs oscillation speed.
    public var stiffness: Double

    /// Damping coefficient (c, N·s/m). Governs energy dissipation.
    public var damping: Double

    /// Settling velocity threshold below which spring is deemed stationary.
    public var velocityThreshold: Double

    /// Settling position threshold below which displacement is deemed zero.
    public var displacementThreshold: Double

    /// Undamped natural angular frequency (omega_n = sqrt(k / m), rad/s).
    public var angularFrequency: Double {
        get {
            guard mass > 0.0 else { return 0.0 }
            return sqrt(stiffness / mass)
        }
        set {
            let zeta = dampingRatio
            stiffness = mass * newValue * newValue
            damping = 2.0 * mass * zeta * newValue
        }
    }

    /// Damping ratio (zeta = c / (2 * sqrt(k * m))).
    /// - zeta = 1.0: Critically damped (fastest convergence with zero overshoot).
    /// - zeta < 1.0: Underdamped (spring bounce / overshoot, Hyprland feel).
    /// - zeta > 1.0: Overdamped (sluggish non-oscillatory approach).
    public var dampingRatio: Double {
        get {
            let w = angularFrequency
            guard mass > 0.0, w > 0.0 else { return 0.0 }
            return damping / (2.0 * mass * w)
        }
        set {
            let w = angularFrequency
            damping = 2.0 * mass * newValue * w
        }
    }

    /// Construct directly from physical parameters (stiffness, damping, mass).
    public init(
        stiffness: Double,
        damping: Double,
        mass: Double = 1.0,
        velocityThreshold: Double = 0.5,
        displacementThreshold: Double = 0.1
    ) {
        precondition(mass > 0.0, "Spring mass must be strictly positive.")
        precondition(stiffness > 0.0, "Spring stiffness must be strictly positive.")
        precondition(damping >= 0.0, "Spring damping must be non-negative.")
        self.mass = mass
        self.stiffness = stiffness
        self.damping = damping
        self.velocityThreshold = velocityThreshold
        self.displacementThreshold = displacementThreshold
    }

    /// Construct from modal parameters (dampingRatio, angularFrequency, mass).
    public init(
        dampingRatio: Double = 0.85,
        angularFrequency: Double = 32.0,
        mass: Double = 1.0,
        velocityThreshold: Double = 0.5,
        displacementThreshold: Double = 0.1
    ) {
        precondition(mass > 0.0, "Spring mass must be strictly positive.")
        precondition(angularFrequency > 0.0, "Angular frequency must be strictly positive.")
        precondition(dampingRatio >= 0.0, "Damping ratio must be non-negative.")
        self.mass = mass
        self.stiffness = mass * angularFrequency * angularFrequency
        self.damping = 2.0 * mass * dampingRatio * angularFrequency
        self.velocityThreshold = velocityThreshold
        self.displacementThreshold = displacementThreshold
    }

    // --- Standard Spring Presets ---

    /// Snappy, slightly bouncy spring matching Hyprland's iconic feel.
    /// zeta = 0.82, omega_n = 34.0 rad/s (k = 1156.0 N/m, c = 55.76 N·s/m).
    public static let hyprlandSnappy = SpringConfiguration(
        dampingRatio: 0.82,
        angularFrequency: 34.0,
        mass: 1.0,
        velocityThreshold: 0.5,
        displacementThreshold: 0.1
    )

    /// Gentle, smooth non-jarring spring approach.
    /// zeta = 0.90, omega_n = 26.0 rad/s (k = 676.0 N/m, c = 46.80 N·s/m).
    public static let hyprlandEasy = SpringConfiguration(
        dampingRatio: 0.90,
        angularFrequency: 26.0,
        mass: 1.0,
        velocityThreshold: 0.5,
        displacementThreshold: 0.1
    )

    /// Perfectly critically damped spring with zero overshoot.
    /// zeta = 1.0, omega_n = 28.0 rad/s (k = 784.0 N/m, c = 56.0 N·s/m).
    public static let criticallyDamped = SpringConfiguration(
        dampingRatio: 1.0,
        angularFrequency: 28.0,
        mass: 1.0,
        velocityThreshold: 0.2,
        displacementThreshold: 0.05
    )

    /// Canonical Apple Mission Control profile (response = 0.25s, zeta = 1.0).
    /// zeta = 1.0, omega_n = 8*pi ≈ 25.1327 rad/s (k = 64*pi^2 ≈ 631.65 N/m, c = 16*pi ≈ 50.27 N·s/m).
    public static let missionControl = SpringConfiguration(
        dampingRatio: 1.0,
        angularFrequency: (2.0 * .pi) / 0.25,
        mass: 1.0,
        velocityThreshold: 0.1,
        displacementThreshold: 0.05
    )
}

// =============================================================================
// MARK: - 4. Unified Animation Curve Enum
// =============================================================================

/// Unified animation curve enumeration supporting both physics-based springs
/// and parametric cubic Bezier curves under Swift 6 strict concurrency.
public enum AnimationCurve: Sendable, Equatable {
    case spring(SpringConfiguration)
    case bezier(CubicBezierConfig)

    public var isSpring: Bool {
        if case .spring = self { return true }
        return false
    }

    public var isBezier: Bool {
        if case .bezier = self { return true }
        return false
    }

    public var springConfiguration: SpringConfiguration? {
        if case .spring(let config) = self { return config }
        return nil
    }

    public var bezierConfiguration: CubicBezierConfig? {
        if case .bezier(let config) = self { return config }
        return nil
    }

    // --- Static Presets ---
    public static let hyprlandEasy = AnimationCurve.spring(.hyprlandEasy)
    public static let hyprlandSnappy = AnimationCurve.spring(.hyprlandSnappy)
    public static let criticallyDamped = AnimationCurve.spring(.criticallyDamped)
    public static let missionControl = AnimationCurve.spring(.missionControl)

    public static let linear = AnimationCurve.bezier(.linear)
    public static let ease = AnimationCurve.bezier(.ease)
    public static let easeIn = AnimationCurve.bezier(.easeIn)
    public static let easeOut = AnimationCurve.bezier(.easeOut)
    public static let easeInOut = AnimationCurve.bezier(.easeInOut)
    public static let overshoot = AnimationCurve.bezier(.overshoot)
    public static let hyprlandBezier = AnimationCurve.bezier(.hyprlandBezier)

    /// Evaluates curve progress given normalized time t in [0, 1] for Bezier curves,
    /// or returns nil if this curve is a continuous spring oscillator.
    public func evaluateBezier(at t: Double) -> Double? {
        guard case .bezier(let config) = self else { return nil }
        return CubicBezierSolver(config: config).evaluate(at: t)
    }
}
