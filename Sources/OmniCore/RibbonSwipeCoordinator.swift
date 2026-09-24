import Foundation
import CoreGraphics

// =============================================================================
// MARK: - RibbonSwipeState
// =============================================================================

/// State of the continuous horizontal ribbon swipe coordinator.
public enum RibbonSwipeState: Sendable, Hashable, Equatable {
    case idle
    case tracking
    case settling
}

// =============================================================================
// MARK: - RibbonSwipeCoordinator
// =============================================================================

/// Coordinates continuous 120Hz trackpad gesture scrolling for Niri ribbons.
/// Provides 1:1 interactive displacement, asymptotic rational rubber-banding at boundaries,
/// inertial momentum projection, boundary snapping, and critically damped harmonic oscillator
/// spring physics with exact C1 velocity continuity.
public final class RibbonSwipeCoordinator: @unchecked Sendable {
    private let lock = NSLock()

    // MARK: - Constants & Physical Parameters

    /// Viscous decay constant: k_decay = 1000 * ln(0.997) ≈ -3.0045 s^-1
    public static let decayConstant: Double = 3.004505

    /// Inertial momentum time constant: tau = 1 / |k_decay| ≈ 0.332834 s
    public static let momentumTau: Double = 1.0 / 3.004505

    /// Rational rubber-band resistance coefficient: c = 0.55
    public static let rubberBandElasticity: Double = 0.55

    /// Natural undamped angular frequency: omega_0 = sqrt(k / m) = sqrt(1000.0) ≈ 31.6227766 s^-1
    public static let omega0: Double = 31.622776601683793

    /// Position settlement threshold in points.
    public static let positionEpsilon: Double = 1e-4

    /// Velocity settlement threshold in points per second.
    public static let velocityEpsilon: Double = 0.01

    /// Maximum analytical settling duration cutoff in seconds.
    public static let maxSettleDuration: Double = 0.375

    // MARK: - Properties

    /// Current swipe state (.idle, .tracking, or .settling).
    public private(set) var state: RibbonSwipeState = .idle

    /// Current visual camera/ribbon offset.
    public private(set) var currentOffset: Double = 0.0

    /// Current instantaneous velocity (pt/s).
    public private(set) var currentVelocity: Double = 0.0

    /// Currently active column index.
    public private(set) var activeColumnIndex: Int = 0

    /// Target snapped column index when settling.
    public private(set) var targetColumnIndex: Int = 0

    /// Rest offsets for each column in ribbon space.
    public private(set) var snappingPoints: [Double] = [0.0]

    /// Display viewport width for rubber-band bounds calculation.
    public private(set) var viewportWidth: Double = 1920.0

    /// Callback invoked when a swipe gesture begins.
    public var onSwipeStarted: (@Sendable () -> Void)? = nil

    /// Callback invoked when the spring finishes settling to a column index.
    public var onSettled: (@Sendable (Int) -> Void)? = nil

    /// Maximum rubber-band ceiling: d = 0.30 * W_view.
    public var rubberBandCeiling: Double {
        0.30 * viewportWidth
    }

    // MARK: - Internal Spring State

    private var initialTrackingOffset: Double = 0.0
    private var rawTrackingDisplacement: Double = 0.0
    private var springInitialOffset: Double = 0.0
    private var springTargetSnap: Double = 0.0
    private var springInitialVelocity: Double = 0.0
    private var springElapsedTime: Double = 0.0
    private var springA: Double = 0.0

    public init(
        initialOffset: Double = 0.0,
        activeColumn: Int = 0,
        snappingPoints: [Double] = [0.0],
        viewportWidth: Double = 1920.0
    ) {
        self.currentOffset = initialOffset
        self.activeColumnIndex = activeColumn
        self.targetColumnIndex = activeColumn
        self.snappingPoints = snappingPoints.isEmpty ? [0.0] : snappingPoints
        self.viewportWidth = max(100.0, viewportWidth)
    }

    // MARK: - Mathematical Primitives

    /// Computes Apple asymptotic rational rubber-band displacement:
    /// f(x) = (x * d * c) / (d + c * x)
    public static func rationalRubberBand(
        overscroll: Double,
        ceiling: Double,
        elasticity: Double = RibbonSwipeCoordinator.rubberBandElasticity
    ) -> Double {
        let absX = abs(overscroll)
        guard absX > 0.0, ceiling > 0.0 else { return 0.0 }
        let f = (absX * ceiling * elasticity) / (ceiling + elasticity * absX)
        return overscroll < 0.0 ? -f : f
    }

    /// Inverse rational rubber-band function for catch-and-drag gesture interruption:
    /// x = (y * d) / (c * (d - y))
    public static func inverseRationalRubberBand(
        displacement: Double,
        ceiling: Double,
        elasticity: Double = RibbonSwipeCoordinator.rubberBandElasticity
    ) -> Double {
        let absY = abs(displacement)
        guard absY > 0.0, ceiling > 0.0 else { return 0.0 }
        let clampedY = min(absY, ceiling * 0.999)
        let x = (clampedY * ceiling) / (elasticity * (ceiling - clampedY))
        return displacement < 0.0 ? -x : x
    }

    /// Inertial momentum projection at release:
    /// x_proj = x_release + v_release * tau
    public static func projectMomentum(
        position: Double,
        velocity: Double,
        tau: Double = RibbonSwipeCoordinator.momentumTau
    ) -> Double {
        position + velocity * tau
    }

    /// Closed-form solution to the critically damped harmonic oscillator ODE:
    /// x(t) = S* + e^(-omega0 * t) * (y0 + A * t)
    /// v(t) = e^(-omega0 * t) * (A - omega0 * (y0 + A * t))
    public static func solveCriticallyDampedSpring(
        t: Double,
        y0: Double,
        v0: Double,
        omega0: Double = RibbonSwipeCoordinator.omega0
    ) -> (position: Double, velocity: Double) {
        let A = v0 + omega0 * y0
        let decay = exp(-omega0 * t)
        let posDelta = decay * (y0 + A * t)
        let vel = decay * (A - omega0 * (y0 + A * t))
        return (position: posDelta, velocity: vel)
    }

    // MARK: - Gesture Lifecycle

    /// Invoked when multi-touch fingers touch down and pass gating hysteresis.
    public func swipeBegan(
        initialOffset: Double? = nil,
        activeColumn: Int? = nil,
        snappingPoints: [Double]? = nil,
        viewportWidth: Double? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }

        if let pts = snappingPoints, !pts.isEmpty {
            self.snappingPoints = pts
        }
        if let col = activeColumn {
            self.activeColumnIndex = max(0, min(self.snappingPoints.count - 1, col))
            self.targetColumnIndex = self.activeColumnIndex
        }
        if let vw = viewportWidth {
            self.viewportWidth = max(100.0, vw)
        }
        if let initOff = initialOffset {
            self.currentOffset = initOff
        } else if let _ = activeColumn, self.activeColumnIndex < self.snappingPoints.count {
            self.currentOffset = self.snappingPoints[self.activeColumnIndex]
        }

        self.initialTrackingOffset = currentOffset
        self.rawTrackingDisplacement = 0.0
        self.currentVelocity = 0.0
        self.state = .tracking

        let starter = self.onSwipeStarted
        starter?()
    }

    /// Invoked continuously at up to 120Hz as fingers move on the trackpad.
    /// - Parameters:
    ///   - deltaX: Incremental horizontal movement in points.
    ///   - velocityX: Filtered instantaneous velocity in pt/s.
    public func swipeChanged(deltaX: Double, velocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        guard state == .tracking else { return }

        rawTrackingDisplacement += deltaX
        currentVelocity = velocityX

        let minBound = snappingPoints.min() ?? 0.0
        let maxBound = snappingPoints.max() ?? 0.0

        let candidateOffset = initialTrackingOffset + rawTrackingDisplacement

        if candidateOffset < minBound {
            let overscroll = candidateOffset - minBound
            let rubberBanded = Self.rationalRubberBand(overscroll: overscroll, ceiling: rubberBandCeiling)
            currentOffset = minBound + rubberBanded
        } else if candidateOffset > maxBound {
            let overscroll = candidateOffset - maxBound
            let rubberBanded = Self.rationalRubberBand(overscroll: overscroll, ceiling: rubberBandCeiling)
            currentOffset = maxBound + rubberBanded
        } else {
            currentOffset = candidateOffset
        }
    }

    /// Invoked when fingers lift off the trackpad, launching the spring settlement.
    public func swipeEnded(releaseVelocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        guard state == .tracking else { return }

        let vRelease = releaseVelocityX
        let xRelease = currentOffset
        let xProj = Self.projectMomentum(position: xRelease, velocity: vRelease)

        // Find closest snapping point to projected stop position
        var bestIdx = 0
        var bestDist = Double.greatestFiniteMagnitude

        for (idx, pt) in snappingPoints.enumerated() {
            let dist = abs(pt - xProj)
            if dist < bestDist {
                bestDist = dist
                bestIdx = idx
            }
        }

        self.targetColumnIndex = bestIdx
        self.springTargetSnap = snappingPoints[bestIdx]
        self.springInitialOffset = xRelease - self.springTargetSnap
        self.springInitialVelocity = vRelease
        self.springA = vRelease + Self.omega0 * self.springInitialOffset
        self.springElapsedTime = 0.0
        self.state = .settling
    }

    /// Invoked if gesture is cancelled. Snaps back immediately to the nearest column.
    public func swipeCancelled() {
        lock.lock()
        defer { lock.unlock() }

        let snapIdx = max(0, min(snappingPoints.count - 1, activeColumnIndex))
        targetColumnIndex = snapIdx
        springTargetSnap = snappingPoints[snapIdx]
        springInitialOffset = currentOffset - springTargetSnap
        springInitialVelocity = 0.0
        springA = Self.omega0 * springInitialOffset
        springElapsedTime = 0.0
        state = .settling
    }

    /// Steps the physics simulation forward by dt seconds (called from the 120Hz display link loop).
    /// - Parameter dt: Elapsed time delta in seconds (typically ~0.00833s at 120Hz).
    /// - Returns: Tuple of updated visual offset and whether the spring has fully settled.
    public func step(dt: TimeInterval) -> (offset: Double, isSettled: Bool) {
        var callback: (@Sendable (Int) -> Void)?
        var settledCol = 0

        let result: (offset: Double, isSettled: Bool) = {
            lock.lock()
            defer { lock.unlock() }

            switch state {
            case .idle:
                return (offset: currentOffset, isSettled: true)

            case .tracking:
                return (offset: currentOffset, isSettled: false)

            case .settling:
                springElapsedTime += max(0.0, dt)
                let t = springElapsedTime

                let (posDelta, vel) = Self.solveCriticallyDampedSpring(
                    t: t,
                    y0: springInitialOffset,
                    v0: springInitialVelocity,
                    omega0: Self.omega0
                )

                currentOffset = springTargetSnap + posDelta
                currentVelocity = vel

                let isPositionSettled = abs(posDelta) < Self.positionEpsilon
                let isVelocitySettled = abs(vel) < Self.velocityEpsilon
                let isTimeout = t >= Self.maxSettleDuration

                if (isPositionSettled && isVelocitySettled) || isTimeout {
                    currentOffset = springTargetSnap
                    currentVelocity = 0.0
                    activeColumnIndex = targetColumnIndex
                    state = .idle
                    settledCol = targetColumnIndex
                    callback = self.onSettled
                    return (offset: springTargetSnap, isSettled: true)
                } else {
                    return (offset: currentOffset, isSettled: false)
                }
            }
        }()

        callback?(settledCol)
        return result
    }

    /// Resets the current visual offset and velocity (typically called after model updates on settlement).
    public func resetOffset(_ offset: Double = 0.0) {
        lock.lock()
        defer { lock.unlock() }
        currentOffset = offset
        currentVelocity = 0.0
    }
}
