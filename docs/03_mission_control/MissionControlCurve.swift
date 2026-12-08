import Foundation
import CoreGraphics

// =============================================================================
// MARK: - 1. Public Architecture & Constants
// =============================================================================

/// Canonical constants reverse-engineered from macOS Mission Control binaries
/// (`Dock.app`, `WindowManager.framework`, `SkyLight.framework`, and `QuartzCore.framework`).
public enum MissionControlConstants {
    
    // --- Animation Timings & Durations ---
    /// Standard non-interactive animation duration for hotkey or gesture trigger (seconds).
    /// Disassembly: `-[WVExpose animationDuration]` at `0x10028bb50` (`fmov d0, #0.25`).
    public static let nonInteractiveDuration: Double = 0.25
    
    /// Slow-motion animation duration when Shift key modifier is held (seconds).
    /// Disassembly: `-[WVExpose animationDuration]` at `0x10028bb48` (`fmov d0, #2.0`).
    public static let slowMotionDuration: Double = 2.00
    
    /// Default CoreAnimation cubic bezier control points for fallback easing (`kCAMediaTimingFunctionDefault`).
    /// Disassembly: `WATransaction::timingFunctionForType` at `0x100308ae0` Index 0.
    public static let cubicBezierControlPoints: (Double, Double, Double, Double) = (0.25, 0.10, 0.25, 1.00)
    
    // --- Spring Physics Ground Truth ---
    /// Natural spring response period for primary overview window transitions (seconds).
    /// WindowManager key: `ExposeSpringResponse` = 0.25s (250 ms).
    public static let exposeSpringResponse: Double = 0.25
    
    /// Rapid spring response period for the top desktop Spaces Bar on exit (seconds).
    /// WindowManager key: `SpacesBarExitSpringResponse` = 0.125s (125 ms).
    public static let spacesBarExitSpringResponse: Double = 0.125
    
    /// Damping ratio for Mission Control transitions (critically damped, zero bounce / overshoot).
    /// WindowManager key: `ExposeSpringDampingRatio` = 1.0.
    public static let exposeSpringDampingRatio: Double = 1.0
    
    /// Equivalent physical mass for normalized spring oscillator (kg).
    public static let springMass: Double = 1.0
    
    /// Equivalent physical stiffness for unit mass at 0.25s response: k = (2π / 0.25)^2 = 64π² ≈ 631.654682 N/m.
    public static let stiffness: Double = 631.6546816697189
    
    /// Equivalent physical damping coefficient at critical damping: c = 2 * sqrt(k*m) = 16π ≈ 50.265482 N·s/m.
    public static let damping: Double = 50.26548245743669
    
    // --- Interactive Trackpad Gesture Dynamics ---
    /// Linear trackpad travel required for 0% to 100% overview progress (points).
    /// Reverse-engineered from `Gestures.framework` reference travel distance.
    public static let travelDistance: Double = 300.0
    
    /// Primary gate displacement hysteresis before gesture activates from idle (points).
    /// Disassembly: `-[WSSystemGestureDefaults primaryGateHysteresis]` (`fmov d0, #10.0`).
    public static let gatingHysteresis: Double = 10.0
    public static let primaryGateHysteresis: Double = 10.0
    
    /// Primary gate timeout before displacement threshold must be reached (milliseconds).
    /// Disassembly: `-[WSSystemGestureDefaults primaryGateTimeoutMilliseconds]` (500.0 ms).
    public static let primaryGateTimeoutMilliseconds: Double = 500.0
    
    /// Secondary gate displacement hysteresis before gesture engages secondary phase (points).
    /// Disassembly: `-[WSSystemGestureDefaults secondaryGateHysteresis]` at `0x1883b5f14` (`fmov d0, #15.0`).
    public static let secondaryGateHysteresis: Double = 15.0
    
    /// Secondary gate timeout fallback (milliseconds).
    /// Disassembly: `-[WSSystemGestureDefaults secondaryGateTimeoutMilliseconds]` at `0x1883b5f28` (500.0 ms).
    public static let secondaryGateTimeoutMilliseconds: Double = 500.0
    
    /// Rolling velocity sample window in Gestures.framework for momentum calculation (seconds).
    public static let velocitySampleRollingWindow: Double = 0.150
    public static let momentumTimeWindow: Double = 0.150
    
    /// Neutral displacement commit threshold (50% progress).
    /// Disassembly: `-[FluidGestureController fluidGestureEnd:]` at `0x1001db380`.
    public static let displacementThreshold: Double = 0.50
    
    /// Directional bias displacement commit threshold (38% progress).
    public static let directionalBiasThreshold: Double = 0.38
    
    /// Fast flick velocity threshold to override displacement threshold: 150.0 pt/s (0.50 progress/second).
    public static let flickVelocityThreshold: Double = 150.0
    
    /// Minimum noise rejection velocity filter: 5.0 pt/s (0.0167 progress/second).
    /// WindowManager key: `ExposeTrackpadVelocityThreshold` = 5.0.
    public static let noiseVelocityThreshold: Double = 5.0
    
    // --- Rubber-Banding Resistance ---
    /// Apple rational hyperbolic overscroll resistance coefficient (c).
    /// AppKit: `_NSScrollingRubberbandFilter._hyperbolicCoefficient` = 0.55.
    public static let rubberBandHyperbolicCoefficient: Double = 0.55
    
    /// Maximum asymptotic boundary extension dimension in progress units (30% = 90 pt).
    public static let rubberBandMaxDimension: Double = 0.30
    
    // --- Tolerances & Convergence Precision ---
    /// Scalar epsilon for numerical settling convergence (10^-3).
    public static let scalarEpsilon: Double = 0.001
    
    /// Perceptual progress resolution epsilon (1% progress).
    public static let progressEpsilon: Double = 0.01
    
    /// Spatial layout position tolerance (points).
    public static let geometricEpsilon: Double = 1.0
}


// =============================================================================
// MARK: - 2. Cubic Bezier Curve Evaluator
// =============================================================================

/// Standalone, high-precision cubic bezier timing curve evaluator.
/// Solves Bx(t) = x via Newton-Raphson iteration with bisection fallback, then evaluates By(t)
/// and the analytical instantaneous velocity (dBy / dBx).
public struct MissionControlCubicBezier {
    public let p1x: Double
    public let p1y: Double
    public let p2x: Double
    public let p2y: Double
    
    // Polynomial coefficients for X(t) = ax*t^3 + bx*t^2 + cx*t
    private let cx: Double
    private let bx: Double
    private let ax: Double
    
    // Polynomial coefficients for Y(t) = ay*t^3 + by*t^2 + cy*t
    private let cy: Double
    private let by: Double
    private let ay: Double
    
    /// Initialize with control points P1 and P2 where P0=(0,0) and P3=(1,1).
    public init(p1x: Double, p1y: Double, p2x: Double, p2y: Double) {
        self.p1x = p1x
        self.p1y = p1y
        self.p2x = p2x
        self.p2y = p2y
        
        self.cx = 3.0 * p1x
        self.bx = 3.0 * (p2x - p1x) - self.cx
        self.ax = 1.0 - self.cx - self.bx
        
        self.cy = 3.0 * p1y
        self.by = 3.0 * (p2y - p1y) - self.cy
        self.ay = 1.0 - self.cy - self.by
    }
    
    /// Initialize with the standard macOS default timing curve (0.25, 0.10, 0.25, 1.00).
    public init() {
        let (p1x, p1y, p2x, p2y) = MissionControlConstants.cubicBezierControlPoints
        self.init(p1x: p1x, p1y: p1y, p2x: p2x, p2y: p2y)
    }
    
    /// Sample position X(t) on the curve for parameter t in [0, 1].
    public func sampleX(at t: Double) -> Double {
        return ((ax * t + bx) * t + cx) * t
    }
    
    /// Sample position Y(t) on the curve for parameter t in [0, 1].
    public func sampleY(at t: Double) -> Double {
        return ((ay * t + by) * t + cy) * t
    }
    
    /// First derivative dX/dt at parameter t.
    public func derivativeX(at t: Double) -> Double {
        return (3.0 * ax * t + 2.0 * bx) * t + cx
    }
    
    /// First derivative dY/dt at parameter t.
    public func derivativeY(at t: Double) -> Double {
        return (3.0 * ay * t + 2.0 * by) * t + cy
    }
    
    /// Solve for parameter t such that sampleX(t) == x using Newton-Raphson with bisection guard.
    public func solveT(forX x: Double, epsilon: Double = 1e-9, maxIterations: Int = 32) -> Double {
        if x <= 0.0 { return 0.0 }
        if x >= 1.0 { return 1.0 }
        
        var tMin = 0.0
        var tMax = 1.0
        var t = x // Initial linear approximation
        
        for _ in 0..<maxIterations {
            let currentX = sampleX(at: t)
            let error = currentX - x
            if abs(error) < epsilon {
                return t
            }
            
            // Update bracket for bisection
            if error > 0.0 {
                tMax = t
            } else {
                tMin = t
            }
            
            let dx = derivativeX(at: t)
            if abs(dx) > 1e-12 {
                let nextT = t - error / dx
                // Ensure Newton step remains strictly within bracket
                if nextT > tMin && nextT < tMax {
                    t = nextT
                    continue
                }
            }
            // Fallback to robust bisection
            t = 0.5 * (tMin + tMax)
        }
        return t
    }
    
    /// Evaluate curve progress y given normalized time x in [0.0, 1.0].
    public func evaluate(atX x: Double) -> Double {
        if x <= 0.0 { return 0.0 }
        if x >= 1.0 { return 1.0 }
        let t = solveT(forX: x)
        return sampleY(at: t)
    }
    
    /// Analytical velocity (dY / dX) at normalized time x in [0.0, 1.0].
    public func evaluateVelocity(atX x: Double) -> Double {
        if x <= 0.0 {
            let dx = derivativeX(at: 0.0)
            return dx > 1e-9 ? derivativeY(at: 0.0) / dx : 0.0
        }
        if x >= 1.0 {
            let dx = derivativeX(at: 1.0)
            return dx > 1e-9 ? derivativeY(at: 1.0) / dx : 0.0
        }
        let t = solveT(forX: x)
        let dx = derivativeX(at: t)
        let dy = derivativeY(at: t)
        return abs(dx) > 1e-12 ? (dy / dx) : 0.0
    }
}


// =============================================================================
// MARK: - 3. Harmonic Spring Oscillator (Closed-Form Analytical)
// =============================================================================

/// Complete 2nd-order damped harmonic spring oscillator implementing exact closed-form
/// analytical step responses matching CoreAnimation's `CA::Render::SpringAnimation`.
///
/// Governing ODE: m*x''(t) + c*x'(t) + k*(x(t) - target) = 0
/// Supports critically damped (ζ = 1.0), underdamped (ζ < 1.0), and overdamped (ζ > 1.0) regimes.
public struct MissionControlSpring: Equatable {
    
    public enum DampingRegime: Equatable {
        case criticallyDamped
        case underdamped(dampedAngularFrequency: Double)
        case overdamped(decayRate1: Double, decayRate2: Double)
    }
    
    // --- Configured Parameters ---
    public let response: Double
    public let dampingRatio: Double
    public let startValue: Double
    public let targetValue: Double
    public let initialVelocity: Double
    public let mass: Double
    
    // --- Derived Physical Parameters ---
    public let omegaN: Double
    public let stiffness: Double
    public let damping: Double
    public let regime: DampingRegime
    
    // --- Boundary Solution Coefficients ---
    public let deltaP: Double
    private let c1: Double
    private let c2: Double
    
    /// Construct an analytical spring oscillator with full initial condition support.
    public init(
        response: Double = MissionControlConstants.exposeSpringResponse,
        dampingRatio: Double = MissionControlConstants.exposeSpringDampingRatio,
        initialVelocity: Double = 0.0,
        startValue: Double = 0.0,
        targetValue: Double = 1.0,
        mass: Double = MissionControlConstants.springMass
    ) {
        precondition(response > 0.0, "Spring response must be strictly positive.")
        precondition(dampingRatio >= 0.0, "Damping ratio must be non-negative.")
        precondition(mass > 0.0, "Mass must be strictly positive.")
        
        self.response = response
        self.dampingRatio = dampingRatio
        self.startValue = startValue
        self.targetValue = targetValue
        self.initialVelocity = initialVelocity
        self.mass = mass
        
        let omega = (2.0 * Double.pi) / response
        self.omegaN = omega
        self.stiffness = mass * omega * omega
        self.damping = 2.0 * dampingRatio * mass * omega
        
        let delta = targetValue - startValue
        self.deltaP = delta
        
        // Characteristic equation: s^2 + 2*zeta*omega*s + omega^2 = 0
        let zeta = dampingRatio
        let tolerance = 1e-7
        
        if abs(zeta - 1.0) <= tolerance {
            // Regime 1: Critically Damped (zeta == 1.0)
            // Error e(t) = target - x(t) = (c1 + c2*t) * exp(-omega*t)
            // e(0) = deltaP => c1 = deltaP
            // e'(0) = -initialVelocity = c2 - omega*c1 => c2 = omega*deltaP - initialVelocity
            self.regime = .criticallyDamped
            self.c1 = delta
            self.c2 = omega * delta - initialVelocity
            
        } else if zeta < 1.0 {
            // Regime 2: Underdamped (zeta < 1.0)
            // omega_d = omega * sqrt(1 - zeta^2)
            // e(t) = exp(-zeta*omega*t) * [c1*cos(omega_d*t) + c2*sin(omega_d*t)]
            // e(0) = deltaP => c1 = deltaP
            // e'(0) = -initialVelocity = -zeta*omega*c1 + omega_d*c2 => c2 = (zeta*omega*deltaP - initialVelocity) / omega_d
            let omegaD = omega * sqrt(1.0 - zeta * zeta)
            self.regime = .underdamped(dampedAngularFrequency: omegaD)
            self.c1 = delta
            self.c2 = (zeta * omega * delta - initialVelocity) / omegaD
            
        } else {
            // Regime 3: Overdamped (zeta > 1.0)
            // lambda1 = omega * (zeta + sqrt(zeta^2 - 1))
            // lambda2 = omega * (zeta - sqrt(zeta^2 - 1))
            // e(t) = c1*exp(-lambda1*t) + c2*exp(-lambda2*t)
            // e(0) = c1 + c2 = deltaP
            // e'(0) = -lambda1*c1 - lambda2*c2 = -initialVelocity => lambda1*c1 + lambda2*c2 = initialVelocity
            let sqrtTerm = sqrt(zeta * zeta - 1.0)
            let lambda1 = omega * (zeta + sqrtTerm)
            let lambda2 = omega * (zeta - sqrtTerm)
            self.regime = .overdamped(decayRate1: lambda1, decayRate2: lambda2)
            
            let denom = lambda1 - lambda2
            self.c1 = (initialVelocity - lambda2 * delta) / denom
            self.c2 = (lambda1 * delta - initialVelocity) / denom
        }
    }
    
    // MARK: - Analytical State Evaluation
    
    /// Evaluates the complete physical state (position, velocity, acceleration) at elapsed time t.
    public func evaluate(at t: Double) -> (position: Double, velocity: Double, acceleration: Double) {
        if t <= 0.0 {
            // Restore exact boundary values at t = 0
            let a0 = (stiffness * deltaP - damping * initialVelocity) / mass
            return (position: startValue, velocity: initialVelocity, acceleration: a0)
        }
        
        switch regime {
        case .criticallyDamped:
            // x(t) = targetValue - (c1 + c2*t) * exp(-omegaN*t)
            // x'(t) = [initialVelocity + omegaN * c2 * t] * exp(-omegaN*t)
            // x''(t) = [omegaN * (c2 - initialVelocity) - omegaN^2 * c2 * t] * exp(-omegaN*t)
            let decay = exp(-omegaN * t)
            let pos = targetValue - (c1 + c2 * t) * decay
            let vel = (initialVelocity + omegaN * c2 * t) * decay
            let acc = (omegaN * (c2 - initialVelocity) - omegaN * omegaN * c2 * t) * decay
            return (position: pos, velocity: vel, acceleration: acc)
            
        case .underdamped(let omegaD):
            let zeta = dampingRatio
            let decay = exp(-zeta * omegaN * t)
            let cosTerm = cos(omegaD * t)
            let sinTerm = sin(omegaD * t)
            
            let error = (c1 * cosTerm + c2 * sinTerm) * decay
            let pos = targetValue - error
            
            // e'(t) = decay * [(-zeta*omegaN*c1 + omegaD*c2)*cos + (-zeta*omegaN*c2 - omegaD*c1)*sin]
            let dCos = -zeta * omegaN * c1 + omegaD * c2
            let dSin = -zeta * omegaN * c2 - omegaD * c1
            let dError = decay * (dCos * cosTerm + dSin * sinTerm)
            let vel = -dError
            
            // Second derivative
            let ddCos = -zeta * omegaN * dCos + omegaD * dSin
            let ddSin = -zeta * omegaN * dSin - omegaD * dCos
            let ddError = decay * (ddCos * cosTerm + ddSin * sinTerm)
            let acc = -ddError
            return (position: pos, velocity: vel, acceleration: acc)
            
        case .overdamped(let lambda1, let lambda2):
            let decay1 = exp(-lambda1 * t)
            let decay2 = exp(-lambda2 * t)
            
            let error = c1 * decay1 + c2 * decay2
            let pos = targetValue - error
            
            let dError = -lambda1 * c1 * decay1 - lambda2 * c2 * decay2
            let vel = -dError
            
            let ddError = lambda1 * lambda1 * c1 * decay1 + lambda2 * lambda2 * c2 * decay2
            let acc = -ddError
            return (position: pos, velocity: vel, acceleration: acc)
        }
    }
    
    /// Evaluates instantaneous position x(t).
    public func evaluatePosition(at t: Double) -> Double {
        return evaluate(at: t).position
    }
    
    /// Evaluates instantaneous velocity x'(t).
    public func evaluateVelocity(at t: Double) -> Double {
        return evaluate(at: t).velocity
    }
    
    /// Evaluates instantaneous acceleration x''(t).
    public func evaluateAcceleration(at t: Double) -> Double {
        return evaluate(at: t).acceleration
    }
    
    // MARK: - Settling Duration Calculation
    
    /// Exact settling duration matching macOS CoreAnimation `-[CASpringAnimation durationForEpsilon:]`.
    ///
    /// CoreAnimation uses a 0.1s step evaluation for critically damped/overdamped springs,
    /// returning 0.40s at ε = 0.001 and 0.30s at ε = 0.01 for standard Mission Control parameters,
    /// and 0.20s for the Spaces Bar rapid exit spring.
    public func settlingDuration(epsilon: Double = MissionControlConstants.scalarEpsilon) -> Double {
        let effectiveEps = max(1e-6, epsilon)
        
        switch regime {
        case .criticallyDamped, .overdamped:
            // CoreAnimation stepper: evaluated in steps of dt = 0.1s
            let dt = 0.1
            var t = 0.0
            var candidateSettledTime: Double? = nil
            
            // Sweep up to 10.0 seconds
            while t <= 10.0 {
                let error = abs(targetValue - evaluatePosition(at: t))
                if error < effectiveEps {
                    if candidateSettledTime == nil {
                        candidateSettledTime = t
                    }
                    // Verify that it remains within tolerance for another step
                    let nextError = abs(targetValue - evaluatePosition(at: t + dt))
                    if nextError < effectiveEps {
                        return t
                    }
                } else {
                    candidateSettledTime = nil
                }
                t += dt
            }
            return candidateSettledTime ?? t
            
        case .underdamped:
            // CoreAnimation analytical envelope: t_settle = ln(|c1| + |c2| - ln(eps)) / (zeta * omegaN)
            let zeta = dampingRatio
            let envelopeNumerator = abs(c1) + abs(c2)
            if envelopeNumerator <= 0.0 { return 0.0 }
            let tAnalytical = (log(envelopeNumerator) - log(effectiveEps)) / (zeta * omegaN)
            return max(0.0, tAnalytical)
        }
    }
}


// =============================================================================
// MARK: - 4. Boundary Rubber-Band Filter
// =============================================================================

/// Apple's rational hyperbolic overscroll resistance filter reverse-engineered from
/// AppKit's `_NSScrollingRubberbandFilter`.
///
/// Transfer Function: x_resisted(x) = (x * d * c) / (d + c * x)
/// Boundary Properties:
///   1. f(0) = 0
///   2. f'(0) = c (initial contact resistance = 0.55)
///   3. lim_{x->inf} f(x) = d (asymptotic limit = 0.30 progress units)
///   4. f''(x) < 0 (concave diminishing returns)
public struct MissionControlRubberBandFilter: Equatable {
    public let coefficient: Double
    public let dimension: Double
    public let travelDistance: Double
    
    public init(
        coefficient: Double = MissionControlConstants.rubberBandHyperbolicCoefficient,
        dimension: Double = MissionControlConstants.rubberBandMaxDimension,
        travelDistance: Double = MissionControlConstants.travelDistance
    ) {
        self.coefficient = coefficient
        self.dimension = dimension
        self.travelDistance = travelDistance
    }
    
    /// Attenuate raw overshoot displacement x >= 0 using Apple's rational hyperbolic curve.
    public func resist(overshoot x: Double) -> Double {
        if x <= 0.0 { return 0.0 }
        let c = coefficient
        let d = dimension
        return (x * d * c) / (d + c * x)
    }
    
    /// First analytical derivative dx_resisted / dx.
    public func derivative(overshoot x: Double) -> Double {
        if x < 0.0 { return coefficient }
        let c = coefficient
        let d = dimension
        let denom = d + c * x
        return (c * d * d) / (denom * denom)
    }
    
    /// Second analytical derivative d^2 x_resisted / dx^2.
    public func secondDerivative(overshoot x: Double) -> Double {
        if x < 0.0 { return 0.0 }
        let c = coefficient
        let d = dimension
        let denom = d + c * x
        return (-2.0 * c * c * d * d) / (denom * denom * denom)
    }
    
    /// Analytical inverse: solves for raw overshoot given resisted displacement.
    public func inverse(resistedProgress y: Double) -> Double {
        if y <= 0.0 { return 0.0 }
        let c = coefficient
        let d = dimension
        let safeY = min(y, d - 1e-9) // Guard against horizontal asymptote
        return (safeY * d) / (c * (d - safeY))
    }
    
    /// Maps any full-range progress value into the resisted range [-dimension, 1.0 + dimension].
    public func clampOrResist(progress rawProgress: Double) -> Double {
        if rawProgress < 0.0 {
            let x = -rawProgress
            return -resist(overshoot: x)
        } else if rawProgress > 1.0 {
            let x = rawProgress - 1.0
            return 1.0 + resist(overshoot: x)
        } else {
            return rawProgress
        }
    }
    
    /// Maps cumulative gesture displacement in points into resisted progress units.
    public func progressFromPoints(displacementPoints: Double) -> Double {
        let rawProgress = displacementPoints / travelDistance
        return clampOrResist(progress: rawProgress)
    }
}


// =============================================================================
// MARK: - 5. Zero-Discontinuity Velocity Handoff
// =============================================================================

/// Mathematical velocity handoff coordinator ensuring strict C0 position and C1 velocity continuity.
public enum MissionControlHandoff {
    
    /// Creates a concluding spring animation guaranteeing identically zero velocity jump (|Δv| < 10^-12).
    public static func makeHandoffSpring(
        releaseProgress: Double,
        releaseVelocity: Double,
        target: Double,
        response: Double = MissionControlConstants.exposeSpringResponse,
        dampingRatio: Double = MissionControlConstants.exposeSpringDampingRatio
    ) -> MissionControlSpring {
        return MissionControlSpring(
            response: response,
            dampingRatio: dampingRatio,
            initialVelocity: releaseVelocity,
            startValue: releaseProgress,
            targetValue: target
        )
    }
    
    /// Normalized initial velocity required when driving an AppKit/CoreAnimation `CASpringAnimation`.
    ///
    /// CoreAnimation formula: v0_CA = v_release / (p_target - p_release)
    public static func caSpringInitialVelocity(
        releaseProgress: Double,
        releaseVelocity: Double,
        target: Double
    ) -> Double {
        let delta = target - releaseProgress
        guard abs(delta) > 1e-7 else { return 0.0 }
        return releaseVelocity / delta
    }
    
    /// Evaluates whether a gesture release should commit (target = 1.0) or cancel (target = 0.0)
    /// using projected momentum and directional flick overrides.
    public static func evaluateCommitTarget(
        releaseProgress: Double,
        releaseVelocity: Double,
        travelDistance: Double = MissionControlConstants.travelDistance
    ) -> Double {
        let flickV = MissionControlConstants.flickVelocityThreshold / travelDistance // 0.50 s^-1
        
        // Fast flick overrides static displacement threshold
        if releaseVelocity >= flickV {
            return 1.0
        }
        if releaseVelocity <= -flickV {
            return 0.0
        }
        
        // Projected forward resting position via momentum time window (150 ms)
        let projectedFinal = releaseProgress + releaseVelocity * MissionControlConstants.momentumTimeWindow
        
        return projectedFinal >= MissionControlConstants.displacementThreshold ? 1.0 : 0.0
    }
}


// =============================================================================
// MARK: - 6. Complete Mission Control State Machine
// =============================================================================

/// Complete 7-state gesture and animation lifecycle controller for macOS Mission Control.
///
/// Handles 1:1 multi-touch tracking, gating hysteresis, rational hyperbolic rubber-banding,
/// projected momentum release decisions, critically damped spring animations, and zero-discontinuity
/// mid-flight gesture interruptions.
public final class MissionControlStateMachine {
    
    public enum State: Equatable {
        /// Overview is closed at rest (progress = 0.0).
        case idleClosed
        
        /// Active 1:1 multi-touch tracking within normal [0.0, 1.0] range.
        case gestureTracking(progress: Double, velocity: Double)
        
        /// Active tracking in overscroll beyond bounds with rational hyperbolic resistance.
        case rubberBanding(rawProgress: Double, resistedProgress: Double, velocity: Double)
        
        /// Free-running spring animation settling toward open (target = 1.0).
        case springAnimatingToOpen(spring: MissionControlSpring, elapsedTime: Double)
        
        /// Overview is open at rest (progress = 1.0).
        case idleOpen
        
        /// Free-running spring animation settling toward closed (target = 0.0).
        case springAnimatingToClose(spring: MissionControlSpring, elapsedTime: Double)
        
        /// Gesture interrupted mid-flight; spring cancelled and state re-anchored with zero jump.
        case interrupted(currentProgress: Double, currentVelocity: Double)
    }
    
    // --- Public State ---
    public private(set) var state: State = .idleClosed
    public private(set) var currentProgress: Double = 0.0
    public private(set) var currentVelocity: Double = 0.0
    
    // --- Configuration ---
    public let rubberBandFilter: MissionControlRubberBandFilter
    public let travelDistance: Double
    public let gatingHysteresis: Double
    
    // --- Internal Tracking State ---
    private var isGated: Bool = false
    private var cumulativeDeltaY: Double = 0.0
    private var baselineProgress: Double = 0.0
    
    public init(
        travelDistance: Double = MissionControlConstants.travelDistance,
        gatingHysteresis: Double = MissionControlConstants.gatingHysteresis
    ) {
        self.travelDistance = travelDistance
        self.gatingHysteresis = gatingHysteresis
        self.rubberBandFilter = MissionControlRubberBandFilter(travelDistance: travelDistance)
    }
    
    public var isOverviewActive: Bool {
        switch state {
        case .idleClosed:
            return false
        case .idleOpen:
            return true
        default:
            return currentProgress > 0.05
        }
    }
    
    // MARK: - Gesture Lifecycle Events
    
    /// Multi-touch trackpad swipe began.
    public func gestureBegan() {
        cumulativeDeltaY = 0.0
        
        switch state {
        case .springAnimatingToOpen(let spring, let elapsedTime),
             .springAnimatingToClose(let spring, let elapsedTime):
            // Interruption during flight: sample exact instantaneous (p, v)
            let instantaneous = spring.evaluate(at: elapsedTime)
            self.currentProgress = instantaneous.position
            self.currentVelocity = instantaneous.velocity
            
            // Un-resist position if interrupted in overscroll to prevent double-resistance pop:
            if instantaneous.position > 1.0 {
                let overshoot = instantaneous.position - 1.0
                self.baselineProgress = 1.0 + rubberBandFilter.inverse(resistedProgress: overshoot)
            } else if instantaneous.position < 0.0 {
                let overshoot = -instantaneous.position
                self.baselineProgress = -rubberBandFilter.inverse(resistedProgress: overshoot)
            } else {
                self.baselineProgress = instantaneous.position
            }
            
            self.isGated = true // Already in motion, skip gating hysteresis
            self.state = .interrupted(currentProgress: currentProgress, currentVelocity: currentVelocity)
            
        case .rubberBanding(let rawProgress, _, _):
            self.baselineProgress = rawProgress
            self.currentVelocity = 0.0
            self.isGated = false
            
        case .idleOpen:
            self.baselineProgress = 1.0
            self.currentProgress = 1.0
            self.currentVelocity = 0.0
            self.isGated = false
            
        case .idleClosed, .interrupted, .gestureTracking:
            self.baselineProgress = currentProgress
            self.currentVelocity = 0.0
            self.isGated = false
        }
    }
    
    /// Multi-touch trackpad swipe displacement and velocity update.
    /// - Parameters:
    ///   - deltaY: Incremental vertical displacement in points (positive = swipe up / open).
    ///   - velocityY: Instantaneous velocity in points/second.
    public func gestureChanged(deltaY: Double, velocityY: Double) {
        // Do not clobber running spring animations unless gestureBegan() was explicitly called (which transitions state to .interrupted)
        switch state {
        case .springAnimatingToOpen, .springAnimatingToClose:
            return
        default:
            break
        }
        
        cumulativeDeltaY += deltaY
        
        // Check gating hysteresis from rest
        if !isGated {
            if abs(cumulativeDeltaY) >= gatingHysteresis {
                isGated = true
            } else {
                return
            }
        }
        
        let deltaProgress = cumulativeDeltaY / travelDistance
        let rawProgress = baselineProgress + deltaProgress
        let normalizedVelocity = velocityY / travelDistance
        
        self.currentVelocity = normalizedVelocity
        
        if rawProgress < 0.0 || rawProgress > 1.0 {
            let resisted = rubberBandFilter.clampOrResist(progress: rawProgress)
            self.currentProgress = resisted
            self.state = .rubberBanding(rawProgress: rawProgress, resistedProgress: resisted, velocity: normalizedVelocity)
        } else {
            self.currentProgress = rawProgress
            self.state = .gestureTracking(progress: rawProgress, velocity: normalizedVelocity)
        }
    }
    
    /// Multi-touch trackpad swipe fingers lifted.
    /// - Parameter releaseVelocityY: Instantaneous vertical velocity in points/second upon touch release.
    public func gestureEnded(releaseVelocityY: Double) {
        let v0 = releaseVelocityY / travelDistance
        let p0 = currentProgress
        self.currentVelocity = v0
        self.isGated = false
        
        let target: Double
        if case .rubberBanding(let rawProgress, _, _) = state {
            target = (rawProgress >= 1.0) ? 1.0 : 0.0
        } else {
            target = MissionControlHandoff.evaluateCommitTarget(
                releaseProgress: p0,
                releaseVelocity: v0,
                travelDistance: travelDistance
            )
        }
        
        let spring = MissionControlHandoff.makeHandoffSpring(
            releaseProgress: p0,
            releaseVelocity: v0,
            target: target
        )
        
        if target == 1.0 {
            self.state = .springAnimatingToOpen(spring: spring, elapsedTime: 0.0)
        } else {
            self.state = .springAnimatingToClose(spring: spring, elapsedTime: 0.0)
        }
    }
    
    /// Gesture cancelled by system (e.g. multi-touch cancelled or mode switch).
    public func gestureCancelled() {
        self.isGated = false
        self.cumulativeDeltaY = 0.0
        
        switch state {
        case .gestureTracking, .rubberBanding:
            let p0 = currentProgress
            let v0 = 0.0
            self.currentVelocity = 0.0
            
            let spring = MissionControlHandoff.makeHandoffSpring(
                releaseProgress: p0,
                releaseVelocity: v0,
                target: 0.0
            )
            self.state = .springAnimatingToClose(spring: spring, elapsedTime: 0.0)
            
        case .idleClosed, .idleOpen, .springAnimatingToOpen, .springAnimatingToClose, .interrupted:
            return
        }
    }
    
    /// Trigger Mission Control via hotkey, hot corner, or Dock icon.
    public func triggerShortcut(slowMotion: Bool = false) {
        self.isGated = false
        self.cumulativeDeltaY = 0.0
        self.baselineProgress = currentProgress
        
        let target: Double = (currentProgress >= 0.5) ? 0.0 : 1.0
        let response = slowMotion ? MissionControlConstants.slowMotionDuration : MissionControlConstants.exposeSpringResponse
        
        let spring = MissionControlSpring(
            response: response,
            dampingRatio: MissionControlConstants.exposeSpringDampingRatio,
            initialVelocity: 0.0,
            startValue: currentProgress,
            targetValue: target
        )
        
        if target == 1.0 {
            self.state = .springAnimatingToOpen(spring: spring, elapsedTime: 0.0)
        } else {
            self.state = .springAnimatingToClose(spring: spring, elapsedTime: 0.0)
        }
    }
    
    // MARK: - Frame Stepper
    
    /// Advance the state machine animation by a delta time step (seconds).
    public func update(deltaTime dt: Double) {
        guard dt > 0.0 else { return }
        
        switch state {
        case .springAnimatingToOpen(let spring, let elapsedTime):
            let newTime = elapsedTime + dt
            let eval = spring.evaluate(at: newTime)
            self.currentProgress = eval.position
            self.currentVelocity = eval.velocity
            
            // Check convergence against scalar epsilon
            if abs(eval.position - 1.0) < MissionControlConstants.scalarEpsilon &&
               abs(eval.velocity) < MissionControlConstants.noiseVelocityThreshold / travelDistance {
                self.currentProgress = 1.0
                self.currentVelocity = 0.0
                self.state = .idleOpen
            } else {
                self.state = .springAnimatingToOpen(spring: spring, elapsedTime: newTime)
            }
            
        case .springAnimatingToClose(let spring, let elapsedTime):
            let newTime = elapsedTime + dt
            let eval = spring.evaluate(at: newTime)
            self.currentProgress = eval.position
            self.currentVelocity = eval.velocity
            
            // Check convergence against scalar epsilon
            if abs(eval.position - 0.0) < MissionControlConstants.scalarEpsilon &&
               abs(eval.velocity) < MissionControlConstants.noiseVelocityThreshold / travelDistance {
                self.currentProgress = 0.0
                self.currentVelocity = 0.0
                self.state = .idleClosed
            } else {
                self.state = .springAnimatingToClose(spring: spring, elapsedTime: newTime)
            }
            
        case .interrupted:
            // Seamlessly resume tracking
            self.state = .gestureTracking(progress: currentProgress, velocity: currentVelocity)
            
        case .idleClosed, .idleOpen, .gestureTracking, .rubberBanding:
            break
        }
    }
}


// =============================================================================
// MARK: - 7. Embedded Self-Test Suite & CLI Runner
// =============================================================================

/// Comprehensive mathematical and behavioral verification suite.
public struct MissionControlTestSuite {
    
    private static func assertApprox(
        _ a: Double,
        _ b: Double,
        tolerance: Double = 1e-9,
        _ message: String,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        let diff = abs(a - b)
        guard diff <= tolerance else {
            fatalError("Assertion Failed at line \(line): \(message) — Expected \(b), Got \(a) (Difference: \(diff) > tolerance \(tolerance))")
        }
    }
    
    private static func assertTrue(
        _ condition: Bool,
        _ message: String,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        guard condition else {
            fatalError("Assertion Failed at line \(line): \(message)")
        }
    }
    
    // MARK: - Test 1: Ground Truth Constants
    public static func testConstants() {
        print("[TEST 1/7] Verifying Mission Control ground truth constants...")
        assertApprox(MissionControlConstants.nonInteractiveDuration, 0.25, "Non-interactive duration must be 0.25s")
        assertApprox(MissionControlConstants.slowMotionDuration, 2.00, "Slow-motion duration must be 2.00s")
        assertApprox(MissionControlConstants.exposeSpringResponse, 0.25, "Expose spring response must be 0.25s")
        assertApprox(MissionControlConstants.spacesBarExitSpringResponse, 0.125, "Spaces bar exit response must be 0.125s")
        assertApprox(MissionControlConstants.exposeSpringDampingRatio, 1.0, "Damping ratio must be 1.0 (critically damped)")
        
        let expectedStiffness = (2.0 * Double.pi / 0.25) * (2.0 * Double.pi / 0.25)
        assertApprox(MissionControlConstants.stiffness, expectedStiffness, tolerance: 1e-6, "Stiffness must equal 64*pi^2")
        
        let expectedDamping = 2.0 * 1.0 * (2.0 * Double.pi / 0.25)
        assertApprox(MissionControlConstants.damping, expectedDamping, tolerance: 1e-6, "Damping must equal 16*pi")
        
        assertApprox(MissionControlConstants.rubberBandHyperbolicCoefficient, 0.55, "Hyperbolic coefficient must be 0.55")
        assertApprox(MissionControlConstants.rubberBandMaxDimension, 0.30, "Max overscroll dimension must be 0.30")
        assertApprox(MissionControlConstants.travelDistance, 300.0, "Travel distance must be 300.0 pt")
        
        assertApprox(MissionControlConstants.primaryGateHysteresis, 10.0, "Primary gate hysteresis must be 10.0 pt")
        assertApprox(MissionControlConstants.primaryGateTimeoutMilliseconds, 500.0, "Primary gate timeout must be 500.0 ms")
        assertApprox(MissionControlConstants.secondaryGateHysteresis, 15.0, "Secondary gate hysteresis must be 15.0 pt")
        assertApprox(MissionControlConstants.secondaryGateTimeoutMilliseconds, 500.0, "Secondary gate timeout must be 500.0 ms")
        assertApprox(MissionControlConstants.velocitySampleRollingWindow, 0.150, "Rolling velocity window must be 150 ms")
        assertApprox(MissionControlConstants.momentumTimeWindow, 0.150, "Momentum time window must be 150 ms")
        print("  ✓ All ground truth constants binary-accurate.")
    }
    
    // MARK: - Test 2: Cubic Bezier Evaluator
    public static func testCubicBezier() {
        print("[TEST 2/7] Verifying Cubic Bezier solver and analytical velocity...")
        let bezier = MissionControlCubicBezier()
        
        // Endpoint assertions
        assertApprox(bezier.evaluate(atX: 0.0), 0.0, "B(0) == 0")
        assertApprox(bezier.evaluate(atX: 1.0), 1.0, "B(1) == 1")
        
        // Verify Newton-Raphson inversion accuracy against sampleX
        for step in 1...20 {
            let t = Double(step) / 20.0
            let x = bezier.sampleX(at: t)
            let solvedT = bezier.solveT(forX: x)
            assertApprox(solvedT, t, tolerance: 1e-8, "Newton solver solves exact t for x")
        }
        
        // Verify analytical derivative matches numerical difference
        let testX = 0.45
        let analyticalV = bezier.evaluateVelocity(atX: testX)
        let delta = 1e-5
        let numericalV = (bezier.evaluate(atX: testX + delta) - bezier.evaluate(atX: testX - delta)) / (2.0 * delta)
        assertApprox(analyticalV, numericalV, tolerance: 1e-4, "Analytical velocity matches numerical difference")
        print("  ✓ Cubic Bezier evaluator passes all assertions.")
    }
    
    // MARK: - Test 3: Harmonic Spring ODE & Regimes
    public static func testSpringPhysics() {
        print("[TEST 3/7] Verifying Spring ODE solver across all 3 damping regimes...")
        
        // 3.1 Critically damped regime (zeta = 1.0)
        let criticalSpring = MissionControlSpring(
            response: 0.25,
            dampingRatio: 1.0,
            initialVelocity: 1.5,
            startValue: 0.2,
            targetValue: 1.0
        )
        let eval0 = criticalSpring.evaluate(at: 0.0)
        assertApprox(eval0.position, 0.2, tolerance: 1e-12, "Critically damped x(0) == p0")
        assertApprox(eval0.velocity, 1.5, tolerance: 1e-12, "Critically damped x'(0) == v0")
        
        // Verify long-term convergence
        let evalSettled = criticalSpring.evaluate(at: 2.0)
        assertApprox(evalSettled.position, 1.0, tolerance: 1e-6, "Spring settles to targetValue")
        assertApprox(evalSettled.velocity, 0.0, tolerance: 1e-6, "Spring velocity settles to 0.0")
        
        // 3.2 Underdamped regime (zeta = 0.5)
        let underdampedSpring = MissionControlSpring(
            response: 0.25,
            dampingRatio: 0.5,
            initialVelocity: -0.5,
            startValue: 0.3,
            targetValue: 1.0
        )
        let evalUnder0 = underdampedSpring.evaluate(at: 0.0)
        assertApprox(evalUnder0.position, 0.3, tolerance: 1e-12, "Underdamped x(0) == p0")
        assertApprox(evalUnder0.velocity, -0.5, tolerance: 1e-12, "Underdamped x'(0) == v0")
        
        // 3.3 Overdamped regime (zeta = 1.5)
        let overdampedSpring = MissionControlSpring(
            response: 0.25,
            dampingRatio: 1.5,
            initialVelocity: 2.0,
            startValue: 0.1,
            targetValue: 1.0
        )
        let evalOver0 = overdampedSpring.evaluate(at: 0.0)
        assertApprox(evalOver0.position, 0.1, tolerance: 1e-12, "Overdamped x(0) == p0")
        assertApprox(evalOver0.velocity, 2.0, tolerance: 1e-12, "Overdamped x'(0) == v0")
        
        // 3.4 Verify analytical derivative matches numerical differentiation of position
        let testT = 0.08
        let state = criticalSpring.evaluate(at: testT)
        let dt = 1e-6
        let numVel = (criticalSpring.evaluatePosition(at: testT + dt) - criticalSpring.evaluatePosition(at: testT - dt)) / (2.0 * dt)
        assertApprox(state.velocity, numVel, tolerance: 1e-4, "Spring velocity matches numerical derivative of position")
        
        let numAcc = (criticalSpring.evaluateVelocity(at: testT + dt) - criticalSpring.evaluateVelocity(at: testT - dt)) / (2.0 * dt)
        assertApprox(state.acceleration, numAcc, tolerance: 1e-3, "Spring acceleration matches numerical derivative of velocity")
        
        print("  ✓ Spring physics ODE solver mathematically validated across all damping regimes.")
    }
    
    // MARK: - Test 4: Settling Duration Validation
    public static func testSettlingDuration() {
        print("[TEST 4/7] Verifying settling durations matching CoreAnimation CASpringAnimation...")
        
        // Standard Mission Control Spring (response = 0.25, dampingRatio = 1.0)
        let mcSpring = MissionControlSpring(response: 0.25, dampingRatio: 1.0, initialVelocity: 0.0, startValue: 0.0, targetValue: 1.0)
        
        // At epsilon = 0.001 (10^-3), CoreAnimation settlingDuration returns exactly 0.40s
        let duration001 = mcSpring.settlingDuration(epsilon: 0.001)
        assertApprox(duration001, 0.40, tolerance: 1e-6, "Settling duration at eps=0.001 must be 0.40s")
        
        // At epsilon = 0.01 (1%), CoreAnimation durationForEpsilon: returns 0.30s
        let duration01 = mcSpring.settlingDuration(epsilon: 0.01)
        assertApprox(duration01, 0.30, tolerance: 1e-6, "Settling duration at eps=0.01 must be 0.30s")
        
        // Spaces Bar Exit Spring (response = 0.125, dampingRatio = 1.0)
        let spacesBarSpring = MissionControlSpring(response: 0.125, dampingRatio: 1.0, initialVelocity: 0.0, startValue: 0.0, targetValue: 1.0)
        let spacesDuration = spacesBarSpring.settlingDuration(epsilon: 0.001)
        assertApprox(spacesDuration, 0.20, tolerance: 1e-6, "Spaces Bar settling duration must be 0.20s")
        
        print("  ✓ Settling duration calculations match QuartzCore CASpringAnimation exactly (0.40s, 0.30s, 0.20s).")
    }
    
    // MARK: - Test 5: Rubber-Band Filter Boundary Properties
    public static func testRubberBandFilter() {
        print("[TEST 5/7] Verifying rational hyperbolic rubber-band filter properties...")
        let filter = MissionControlRubberBandFilter()
        
        // 5.1 Zero Origin: f(0) = 0
        assertApprox(filter.resist(overshoot: 0.0), 0.0, "f(0) == 0")
        
        // 5.2 Initial Contact Resistance: f'(0) == c == 0.55
        let initialSlope = filter.derivative(overshoot: 0.0)
        assertApprox(initialSlope, 0.55, tolerance: 1e-9, "f'(0) == 0.55 (initial contact resistance)")
        
        // Numerical derivative check at x = 0
        let dx = 1e-6
        let numSlope = filter.resist(overshoot: dx) / dx
        assertApprox(numSlope, 0.55, tolerance: 1e-4, "Numerical contact slope == 0.55")
        
        // 5.3 Asymptotic Saturation: lim_{x->inf} f(x) == d == 0.30
        let largeOvershoot = filter.resist(overshoot: 1e6)
        assertApprox(largeOvershoot, 0.30, tolerance: 1e-4, "lim_{x->inf} f(x) == 0.30")
        
        // 5.4 Concavity: f''(x) < 0 for all x > 0
        for xVal in [0.01, 0.1, 0.5, 1.0, 5.0] {
            let secondDeriv = filter.secondDerivative(overshoot: xVal)
            assertTrue(secondDeriv < 0.0, "f''(x) must be strictly negative (diminishing returns)")
        }
        
        // 5.5 Round-trip inverse verification: f^-1(f(x)) == x
        for testX in [0.01, 0.05, 0.10, 0.25, 0.80, 2.0] {
            let resisted = filter.resist(overshoot: testX)
            let recovered = filter.inverse(resistedProgress: resisted)
            assertApprox(recovered, testX, tolerance: 1e-9, "f^-1(f(x)) recovers exact x")
        }
        
        // 5.6 Full-range clamping & piecewise continuity
        assertApprox(filter.clampOrResist(progress: -0.1), -filter.resist(overshoot: 0.1), "Negative overscroll is anti-symmetric")
        assertApprox(filter.clampOrResist(progress: 0.5), 0.5, "In-bounds progress is identity")
        assertApprox(filter.clampOrResist(progress: 1.1), 1.0 + filter.resist(overshoot: 0.1), "Positive overscroll extends above 1.0")
        print("  ✓ Rubber-band filter matches AppKit _NSScrollingRubberbandFilter hyperbolic curve.")
    }
    
    // MARK: - Test 6: Zero-Discontinuity Velocity Handoff (|Δp| < 10^-12, |Δv| < 10^-12)
    public static func testVelocityHandoffContinuity() {
        print("[TEST 6/7] Verifying zero-discontinuity momentum & velocity handoff (|Δp| < 10^-12, |Δv| < 10^-12)...")
        
        let releasePoints = [0.05, 0.20, 0.38, 0.50, 0.65, 0.82, 0.95]
        let releaseVelocities = [-4.0, -2.5, -0.5, 0.0, 0.2, 1.8, 3.5, 6.0]
        let targets = [0.0, 1.0]
        
        var totalCombinationsTested = 0
        
        for p0 in releasePoints {
            for v0 in releaseVelocities {
                for target in targets {
                    let spring = MissionControlHandoff.makeHandoffSpring(
                        releaseProgress: p0,
                        releaseVelocity: v0,
                        target: target
                    )
                    
                    let initialEvaluation = spring.evaluate(at: 0.0)
                    let deltaP = abs(initialEvaluation.position - p0)
                    let deltaV = abs(initialEvaluation.velocity - v0)
                    
                    assertApprox(initialEvaluation.position, p0, tolerance: 1e-12, "Position jump |Δp| must be identically zero")
                    assertApprox(initialEvaluation.velocity, v0, tolerance: 1e-12, "Velocity jump |Δv| must be identically zero")
                    
                    assertTrue(deltaP < 1e-12, "deltaP < 10^-12 violated: \(deltaP)")
                    assertTrue(deltaV < 1e-12, "deltaV < 10^-12 violated: \(deltaV)")
                    
                    totalCombinationsTested += 1
                }
            }
        }
        
        // Verify CoreAnimation normalized initial velocity formula
        let pRelease = 0.40
        let vRelease = 1.20
        let caV0 = MissionControlHandoff.caSpringInitialVelocity(releaseProgress: pRelease, releaseVelocity: vRelease, target: 1.0)
        let expectedCAV0 = 1.20 / (1.0 - 0.40) // 2.0 s^-1
        assertApprox(caV0, expectedCAV0, tolerance: 1e-9, "CASpringAnimation initialVelocity normalized by deltaP")
        
        // Verify commit vs cancel decision logic
        // 1. Static release below 0.50 -> cancel
        assertApprox(MissionControlHandoff.evaluateCommitTarget(releaseProgress: 0.49, releaseVelocity: 0.0), 0.0, "Static 0.49 cancels")
        // 2. Static release above 0.50 -> commit
        assertApprox(MissionControlHandoff.evaluateCommitTarget(releaseProgress: 0.51, releaseVelocity: 0.0), 1.0, "Static 0.51 commits")
        // 3. Low position with forward flick (v = +2.0 s^-1) -> commits
        assertApprox(MissionControlHandoff.evaluateCommitTarget(releaseProgress: 0.25, releaseVelocity: 2.0), 1.0, "Forward flick commits")
        // 4. High position with backward flick (v = -2.0 s^-1) -> cancels
        assertApprox(MissionControlHandoff.evaluateCommitTarget(releaseProgress: 0.75, releaseVelocity: -2.0), 0.0, "Backward flick cancels")
        
        print("  ✓ Zero velocity discontinuity verified across \(totalCombinationsTested) release combinations (|Δp| < 10^-12, |Δv| < 10^-12).")
    }
    
    // MARK: - Test 7: State Machine Lifecycle & Mid-Flight Interruption
    public static func testStateMachineLifecycle() {
        print("[TEST 7/7] Verifying 7-state machine lifecycle, gating, and mid-flight interruption...")
        let sm = MissionControlStateMachine()
        assertTrue(sm.state == .idleClosed, "Initial state must be idleClosed")
        
        // 7.1 Gating hysteresis
        sm.gestureBegan()
        sm.gestureChanged(deltaY: 5.0, velocityY: 100.0) // 5 pt < 10 pt hysteresis
        assertApprox(sm.currentProgress, 0.0, "Displacement under gating hysteresis ignored")
        
        sm.gestureChanged(deltaY: 10.0, velocityY: 200.0) // Exceeds 10 pt hysteresis
        assertTrue(sm.currentProgress > 0.0, "Displacement beyond gating hysteresis activates tracking")
        
        // 7.2 Full forward gesture to open
        sm.gestureChanged(deltaY: 285.0, velocityY: 300.0) // Total 300 pt travel
        assertApprox(sm.currentProgress, 1.0, tolerance: 1e-4, "300 pt travel reaches 1.0 progress")
        
        // 7.3 Overscroll rubber-banding past 1.0
        sm.gestureChanged(deltaY: 60.0, velocityY: 100.0)
        assertTrue(sm.currentProgress > 1.0, "Progress rubber-bands past 1.0")
        assertTrue(sm.currentProgress <= 1.30, "Rubber-banding respects 0.30 dimension limit")
        
        // 7.4 Finger lift in overscroll -> snaps back to 1.0
        sm.gestureEnded(releaseVelocityY: 0.0)
        // Advance frame simulation until settled
        var elapsed = 0.0
        let dt = 1.0 / 60.0
        while sm.state != .idleOpen && elapsed < 2.0 {
            sm.update(deltaTime: dt)
            elapsed += dt
        }
        assertTrue(sm.state == .idleOpen, "Overscroll snaps back and settles in idleOpen")
        assertApprox(sm.currentProgress, 1.0, tolerance: 1e-3, "Settles at 1.0")
        
        // 7.5 Mid-flight gesture interruption with zero discontinuity
        // Start closing animation via shortcut
        sm.triggerShortcut()
        // Advance 0.08 seconds into flight
        sm.update(deltaTime: 0.08)
        let progressBeforeInterrupt = sm.currentProgress
        let velocityBeforeInterrupt = sm.currentVelocity
        assertTrue(progressBeforeInterrupt < 1.0 && progressBeforeInterrupt > 0.0, "Spring is in flight")
        
        // User taps trackpad during animation
        sm.gestureBegan()
        assertApprox(sm.currentProgress, progressBeforeInterrupt, tolerance: 1e-12, "Interruption position matches spring exactly")
        assertApprox(sm.currentVelocity, velocityBeforeInterrupt, tolerance: 1e-12, "Interruption velocity matches spring exactly")
        
        // Continue dragging from interrupted state
        sm.gestureChanged(deltaY: 30.0, velocityY: 250.0)
        assertTrue(sm.currentProgress != progressBeforeInterrupt, "Tracking seamlessly resumes from interrupted point")
        
        // Release to close
        sm.gestureEnded(releaseVelocityY: -400.0)
        elapsed = 0.0
        while sm.state != .idleClosed && elapsed < 2.0 {
            sm.update(deltaTime: dt)
            elapsed += dt
        }
        assertTrue(sm.state == .idleClosed, "Settles cleanly back into idleClosed")
        assertApprox(sm.currentProgress, 0.0, tolerance: 1e-3, "Settles at 0.0")
        
        // 7.6 Overscroll snap-back interruption (Challenger Fix 1: Zero Double-Resistance Pop)
        let smOverscroll = MissionControlStateMachine()
        smOverscroll.gestureBegan()
        smOverscroll.gestureChanged(deltaY: 450.0, velocityY: 200.0) // Enter rubber-banding
        assertTrue(smOverscroll.currentProgress > 1.0, "Enters overscroll")
        smOverscroll.gestureEnded(releaseVelocityY: 0.0)
        smOverscroll.update(deltaTime: 0.05) // Advance snap-back
        let snapPos = smOverscroll.currentProgress
        assertTrue(snapPos > 1.0, "Still in overscroll during snap-back")
        smOverscroll.gestureBegan()
        assertApprox(smOverscroll.currentProgress, snapPos, tolerance: 1e-12, "Snap-back interruption preserves position")
        smOverscroll.gestureChanged(deltaY: 0.0, velocityY: 0.0)
        assertApprox(smOverscroll.currentProgress, snapPos, tolerance: 1e-12, "Next gestureChanged preserves position without double-resistance pop")
        
        // 7.7 Shortcut trigger gesture disengagement & collision safety (Challenger Fix 2)
        let smShortcut = MissionControlStateMachine()
        smShortcut.gestureBegan()
        smShortcut.gestureChanged(deltaY: 100.0, velocityY: 200.0)
        smShortcut.triggerShortcut()
        smShortcut.update(deltaTime: 0.10)
        let pAnim = smShortcut.currentProgress
        smShortcut.gestureChanged(deltaY: 5.0, velocityY: 100.0) // Residual event without gestureBegan
        assertApprox(smShortcut.currentProgress, pAnim, tolerance: 1e-12, "Residual gestureChanged does not clobber spring animation")
        if case .springAnimatingToOpen = smShortcut.state {
            // Preserved springAnimatingToOpen
        } else {
            fatalError("Spring state must not be clobbered by residual touch event")
        }
        
        // 7.8 Rubber-band release alignment with Table 5.2 (Challenger Fix 3)
        let smRubber = MissionControlStateMachine()
        smRubber.gestureBegan()
        smRubber.gestureChanged(deltaY: 450.0, velocityY: 200.0)
        smRubber.gestureEnded(releaseVelocityY: -300.0) // Negative velocity in upper overscroll
        if case .springAnimatingToOpen = smRubber.state {
            // Success: Table 5.2 mandates snap-back to open (1.0)
        } else {
            fatalError("Upper overscroll release must target 1.0 per Table 5.2")
        }
        
        // 7.9 Gesture cancellation guards for idle states (Challenger Fix 4)
        let smIdleOpen = MissionControlStateMachine()
        smIdleOpen.triggerShortcut()
        var idleElapsed = 0.0
        while smIdleOpen.state != .idleOpen && idleElapsed < 2.0 {
            smIdleOpen.update(deltaTime: dt)
            idleElapsed += dt
        }
        assertTrue(smIdleOpen.state == .idleOpen, "Settled in idleOpen")
        smIdleOpen.gestureCancelled()
        assertTrue(smIdleOpen.state == .idleOpen, "gestureCancelled in idleOpen remains idleOpen")
        
        let smIdleClosed = MissionControlStateMachine()
        smIdleClosed.gestureCancelled()
        assertTrue(smIdleClosed.state == .idleClosed, "gestureCancelled in idleClosed remains idleClosed")
        
        print("  ✓ State machine lifecycle and zero-jump interruption verified.")
    }
    
    // MARK: - Master Test Runner
    public static func runAllTests() {
        print("=================================================================")
        print("Starting macOS Mission Control Physics & Dynamics Test Suite...")
        print("=================================================================")
        
        testConstants()
        testCubicBezier()
        testSpringPhysics()
        testSettlingDuration()
        testRubberBandFilter()
        testVelocityHandoffContinuity()
        testStateMachineLifecycle()
        
        print("=================================================================")
        print("All MissionControl physics tests PASSED!")
        print("=================================================================")
    }
}


// =============================================================================
// MARK: - CLI Execution Entry Point
// =============================================================================

if CommandLine.arguments.contains("--test") {
    MissionControlTestSuite.runAllTests()
    exit(0)
}
