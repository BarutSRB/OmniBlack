import Foundation
import CoreGraphics

// MARK: - SpringConfiguration

/// Configures second-order damped harmonic spring dynamics for window animations.
public struct SpringConfiguration: Sendable, Equatable, Codable {
    /// Damping ratio (zeta).
    /// - zeta = 1.0: Critically damped (fastest convergence with zero overshoot).
    /// - zeta < 1.0: Underdamped (has spring bounce / overshoot, Hyprland feel).
    /// - zeta > 1.0: Overdamped (sluggish approach).
    public var dampingRatio: Double

    /// Natural undamped angular frequency (omega_n, rad/s).
    public var angularFrequency: Double

    /// Settling velocity threshold below which spring is deemed stationary.
    public var velocityThreshold: Double

    /// Settling position threshold below which displacement is deemed zero.
    public var displacementThreshold: Double

    public init(
        dampingRatio: Double = 0.85,
        angularFrequency: Double = 32.0,
        velocityThreshold: Double = 0.5,
        displacementThreshold: Double = 0.1
    ) {
        self.dampingRatio = dampingRatio
        self.angularFrequency = angularFrequency
        self.velocityThreshold = velocityThreshold
        self.displacementThreshold = displacementThreshold
    }

    /// Snappy, slightly bouncy spring matching Hyprland's iconic feel.
    public static let hyprlandSnappy = SpringConfiguration(
        dampingRatio: 0.82,
        angularFrequency: 34.0,
        velocityThreshold: 0.5,
        displacementThreshold: 0.1
    )

    /// Perfectly critically damped spring with zero overshoot.
    public static let criticallyDamped = SpringConfiguration(
        dampingRatio: 1.0,
        angularFrequency: 28.0,
        velocityThreshold: 0.2,
        displacementThreshold: 0.05
    )

    /// Ground-truth Apple Mission Control profile (response = 0.25s, zeta = 1.0).
    public static let missionControl = SpringConfiguration(
        dampingRatio: MissionControlConstants.exposeSpringDampingRatio,
        angularFrequency: (2.0 * .pi) / MissionControlConstants.exposeSpringResponse,
        velocityThreshold: 0.1,
        displacementThreshold: 0.05
    )
}

// MARK: - 1D Spring State

/// Represents the instantaneous physical state of a single dimensional coordinate.
public struct SpringState1D: Sendable, Equatable {
    public var current: Double
    public var target: Double
    public var velocity: Double

    public init(current: Double, target: Double, velocity: Double = 0.0) {
        self.current = current
        self.target = target
        self.velocity = velocity
    }

    /// Evaluates whether the oscillator has settled into equilibrium.
    public func isSettled(config: SpringConfiguration) -> Bool {
        abs(current - target) < config.displacementThreshold &&
        abs(velocity) < config.velocityThreshold
    }

    /// Advances the spring by delta time dt (seconds) using closed-form analytical integration.
    public mutating func step(dt: Double, config: SpringConfiguration) {
        guard !isSettled(config: config) else {
            current = target
            velocity = 0.0
            return
        }

        let x0 = current - target
        let v0 = velocity
        let zeta = config.dampingRatio
        let omega0 = config.angularFrequency

        if abs(zeta - 1.0) < 1e-4 {
            // Critically damped: zeta == 1
            let c1 = x0
            let c2 = v0 + omega0 * x0
            let e = exp(-omega0 * dt)
            current = target + (c1 + c2 * dt) * e
            velocity = (c2 - omega0 * (c1 + c2 * dt)) * e
        } else if zeta < 1.0 {
            // Underdamped: zeta < 1 (bouncy)
            let omegaD = omega0 * sqrt(1.0 - zeta * zeta)
            let e = exp(-zeta * omega0 * dt)
            let c1 = x0
            let c2 = (v0 + zeta * omega0 * x0) / omegaD
            let cosTerm = cos(omegaD * dt)
            let sinTerm = sin(omegaD * dt)
            current = target + e * (c1 * cosTerm + c2 * sinTerm)
            velocity = -zeta * omega0 * e * (c1 * cosTerm + c2 * sinTerm) +
                       e * (-c1 * omegaD * sinTerm + c2 * omegaD * cosTerm)
        } else {
            // Overdamped: zeta > 1
            let gamma = omega0 * sqrt(zeta * zeta - 1.0)
            let r1 = -zeta * omega0 + gamma
            let r2 = -zeta * omega0 - gamma
            let c2 = (v0 - r1 * x0) / (r2 - r1)
            let c1 = x0 - c2
            current = target + c1 * exp(r1 * dt) + c2 * exp(r2 * dt)
            velocity = c1 * r1 * exp(r1 * dt) + c2 * r2 * exp(r2 * dt)
        }
    }
}

// MARK: - 4D Rect Spring State (x, y, width, height)

/// Second-order physics state tracking a window's global frame rectangle (x, y, w, h).
public struct WindowPhysicsFrame: Sendable, Equatable {
    public var x: SpringState1D
    public var y: SpringState1D
    public var width: SpringState1D
    public var height: SpringState1D

    public init(current: CGRect, target: CGRect, initialVelocity: CGVector = .zero) {
        self.x = SpringState1D(current: Double(current.origin.x), target: Double(target.origin.x), velocity: Double(initialVelocity.dx))
        self.y = SpringState1D(current: Double(current.origin.y), target: Double(target.origin.y), velocity: Double(initialVelocity.dy))
        self.width = SpringState1D(current: Double(current.size.width), target: Double(target.size.width))
        self.height = SpringState1D(current: Double(current.size.height), target: Double(target.size.height))
    }

    /// The instantaneous frame rectangle.
    public var currentRect: CGRect {
        CGRect(x: x.current, y: y.current, width: max(1.0, width.current), height: max(1.0, height.current))
    }

    /// The target resting frame rectangle.
    public var targetRect: CGRect {
        CGRect(x: x.target, y: y.target, width: max(1.0, width.target), height: max(1.0, height.target))
    }

    /// Whether all dimensions have reached equilibrium.
    public func isSettled(config: SpringConfiguration) -> Bool {
        x.isSettled(config: config) &&
        y.isSettled(config: config) &&
        width.isSettled(config: config) &&
        height.isSettled(config: config)
    }

    /// Retargets the spring to a new destination while preserving velocity for C1 continuity.
    public mutating func retarget(to newTarget: CGRect) {
        x.target = Double(newTarget.origin.x)
        y.target = Double(newTarget.origin.y)
        width.target = Double(newTarget.size.width)
        height.target = Double(newTarget.size.height)
    }

    /// Advances the frame physics by dt seconds.
    public mutating func step(dt: Double, config: SpringConfiguration) {
        x.step(dt: dt, config: config)
        y.step(dt: dt, config: config)
        width.step(dt: dt, config: config)
        height.step(dt: dt, config: config)
    }
}

// MARK: - HyprlandPhysicsEngine

/// Thread-safe coordinator for active window physics animations.
public final class HyprlandPhysicsEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var activeFrames: [UInt32: WindowPhysicsFrame] = [:]
    public var configuration: SpringConfiguration

    public init(configuration: SpringConfiguration = .hyprlandSnappy) {
        self.configuration = configuration
    }

    /// Initiates a physical animation from current frame to target frame with optional initial velocity.
    public func animateWindow(
        wid: UInt32,
        from current: CGRect,
        to target: CGRect,
        initialVelocity: CGVector = .zero
    ) {
        lock.lock()
        defer { lock.unlock() }
        var frame = WindowPhysicsFrame(current: current, target: target, initialVelocity: initialVelocity)
        if let existing = activeFrames[wid] {
            // Zero-discontinuity handoff: preserve current animated position and velocity
            frame.x.current = existing.x.current
            frame.y.current = existing.y.current
            frame.width.current = existing.width.current
            frame.height.current = existing.height.current
            frame.x.velocity = (initialVelocity.dx != 0) ? Double(initialVelocity.dx) : existing.x.velocity
            frame.y.velocity = (initialVelocity.dy != 0) ? Double(initialVelocity.dy) : existing.y.velocity
            frame.width.velocity = existing.width.velocity
            frame.height.velocity = existing.height.velocity
        }
        activeFrames[wid] = frame
    }

    /// Steps all active window physics oscillators forward by dt seconds (e.g. 1/120s = 0.00833s).
    /// Returns dictionary of window IDs that updated this tick and their new bounds.
    public func step(dt: Double) -> [UInt32: CGRect] {
        lock.lock()
        defer { lock.unlock() }

        var updated: [UInt32: CGRect] = [:]
        var toRemove: [UInt32] = []

        for (wid, var frame) in activeFrames {
            frame.step(dt: dt, config: configuration)
            updated[wid] = frame.currentRect

            if frame.isSettled(config: configuration) {
                updated[wid] = frame.targetRect
                toRemove.append(wid)
            } else {
                activeFrames[wid] = frame
            }
        }

        for wid in toRemove {
            activeFrames.removeValue(forKey: wid)
        }

        return updated
    }

    /// Checks whether any window is currently animating.
    public var hasActiveAnimations: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !activeFrames.isEmpty
    }

    /// Immediately cancels animation for a window, snapping to target.
    public func snapToTarget(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        guard let frame = activeFrames.removeValue(forKey: wid) else { return nil }
        return frame.targetRect
    }
}
