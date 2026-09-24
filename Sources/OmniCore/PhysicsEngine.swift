import Foundation
import CoreGraphics

// MARK: - 1D Spring State

/// Represents the instantaneous physical state of a single dimensional coordinate.
public struct SpringState1D: Sendable, Equatable, BitwiseCopyable {
    public var current: Double
    public var target: Double
    public var velocity: Double

    public init(current: Double, target: Double, velocity: Double = 0.0) {
        self.current = current
        self.target = target
        self.velocity = velocity
    }

    /// Zero-initialized resting state oscillator.
    public static let zero = SpringState1D(current: 0.0, target: 0.0, velocity: 0.0)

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

        if isSettled(config: config) {
            current = target
            velocity = 0.0
        }
    }
}

// MARK: - 5D Window Physics Frame (x, y, width, height, alpha)

/// Second-order physics state tracking a window's global frame rectangle (x, y, w, h) and opacity (alpha).
public struct WindowPhysicsFrame: Sendable, Equatable, BitwiseCopyable {
    public var x: SpringState1D
    public var y: SpringState1D
    public var width: SpringState1D
    public var height: SpringState1D
    public var alpha: SpringState1D
    public var initialRect: CGRect

    public init(
        current: CGRect,
        target: CGRect,
        initialVelocity: CGVector = .zero,
        currentAlpha: Float = 1.0,
        targetAlpha: Float = 1.0,
        initialAlphaVelocity: Float = 0.0
    ) {
        self.initialRect = current
        self.x = SpringState1D(current: Double(current.origin.x), target: Double(target.origin.x), velocity: Double(initialVelocity.dx))
        self.y = SpringState1D(current: Double(current.origin.y), target: Double(target.origin.y), velocity: Double(initialVelocity.dy))
        self.width = SpringState1D(current: Double(current.size.width), target: Double(target.size.width))
        self.height = SpringState1D(current: Double(current.size.height), target: Double(target.size.height))
        self.alpha = SpringState1D(current: Double(currentAlpha), target: Double(targetAlpha), velocity: Double(initialAlphaVelocity))
    }

    /// Direct memberwise initializer from component 1D spring oscillators and initial frame rect.
    public init(
        x: SpringState1D,
        y: SpringState1D,
        width: SpringState1D,
        height: SpringState1D,
        alpha: SpringState1D,
        initialRect: CGRect
    ) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.alpha = alpha
        self.initialRect = initialRect
    }

    /// Zero-initialized resting frame oscillator.
    public static let zero = WindowPhysicsFrame(
        x: .zero,
        y: .zero,
        width: .zero,
        height: .zero,
        alpha: .zero,
        initialRect: .zero
    )

    /// The instantaneous frame rectangle clamped to positive dimensions.
    public var currentRect: CGRect {
        CGRect(x: x.current, y: y.current, width: max(1.0, width.current), height: max(1.0, height.current))
    }

    /// The target resting frame rectangle.
    public var targetRect: CGRect {
        CGRect(x: x.target, y: y.target, width: max(1.0, width.target), height: max(1.0, height.target))
    }

    /// The instantaneous opacity clamped to [0.0, 1.0].
    public var currentAlpha: Float {
        Float(max(0.0, min(1.0, alpha.current)))
    }

    /// The target opacity clamped to [0.0, 1.0].
    public var targetAlpha: Float {
        Float(max(0.0, min(1.0, alpha.target)))
    }

    /// Checks if all 5 oscillators have reached resting equilibrium.
    public func isSettled(config: SpringConfiguration) -> Bool {
        let spatialSettled = x.isSettled(config: config) &&
                             y.isSettled(config: config) &&
                             width.isSettled(config: config) &&
                             height.isSettled(config: config)
        // Fine-grained settling check for alpha to prevent premature fade cutoff
        let alphaSettled = abs(alpha.current - alpha.target) < 0.005 &&
                           abs(alpha.velocity) < 0.01
        return spatialSettled && alphaSettled
    }

    /// Retargets the spring to a new destination while preserving velocity for C1 continuity.
    public mutating func retarget(to newTarget: CGRect, targetAlpha: Float? = nil) {
        x.target = Double(newTarget.origin.x)
        y.target = Double(newTarget.origin.y)
        width.target = Double(newTarget.size.width)
        height.target = Double(newTarget.size.height)
        if let ta = targetAlpha {
            alpha.target = Double(ta)
        }
    }

    /// Advances the 5D frame physics by dt seconds.
    public mutating func step(dt: Double, config: SpringConfiguration) {
        x.step(dt: dt, config: config)
        y.step(dt: dt, config: config)
        width.step(dt: dt, config: config)
        height.step(dt: dt, config: config)
        alpha.step(dt: dt, config: config)
    }
}

// MARK: - HyprlandPhysicsEngine

/// Thread-safe coordinator for active window physics animations.
public final class HyprlandPhysicsEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var activeFrames: [UInt32: WindowPhysicsFrame] = [:]
    private var settleHandlers: [UInt32: [@Sendable (UInt32) -> Void]] = [:]
    public var configuration: SpringConfiguration

    /// Global settle callback invoked on any window settling: (wid, restingRect, restingAlpha)
    public var onWindowSettled: (@Sendable (UInt32, CGRect, Float) -> Void)?

    /// Hook fired whenever an animation starts, allowing CompositorAnimationLoop to wake on demand.
    public var onAnimationStarted: (@Sendable () -> Void)?

    public init(configuration: SpringConfiguration = .hyprlandSnappy) {
        self.configuration = configuration
    }

    // MARK: - Animation Registration

    /// Initiates a physical animation from current geometry/alpha to target geometry/alpha.
    /// Guarantees C1 velocity continuity when retargeting an active oscillator.
    public func animateWindow(
        wid: UInt32,
        from current: CGRect,
        to target: CGRect,
        initialVelocity: CGVector = .zero,
        fromAlpha: Float = 1.0,
        toAlpha: Float = 1.0,
        initialAlphaVelocity: Float = 0.0
    ) {
        lock.lock()
        var frame = WindowPhysicsFrame(
            current: current,
            target: target,
            initialVelocity: initialVelocity,
            currentAlpha: fromAlpha,
            targetAlpha: toAlpha,
            initialAlphaVelocity: initialAlphaVelocity
        )

        if let existing = activeFrames[wid] {
            // C1 continuity: inherit existing current position and velocity
            frame.initialRect = existing.initialRect
            frame.x.current = existing.x.current
            frame.y.current = existing.y.current
            frame.width.current = existing.width.current
            frame.height.current = existing.height.current
            frame.alpha.current = existing.alpha.current

            frame.x.velocity = (initialVelocity.dx != 0) ? Double(initialVelocity.dx) : existing.x.velocity
            frame.y.velocity = (initialVelocity.dy != 0) ? Double(initialVelocity.dy) : existing.y.velocity
            frame.width.velocity = existing.width.velocity
            frame.height.velocity = existing.height.velocity
            frame.alpha.velocity = (initialAlphaVelocity != 0) ? Double(initialAlphaVelocity) : existing.alpha.velocity
        }

        activeFrames[wid] = frame
        settleHandlers.removeValue(forKey: wid)
        let startNotifier = self.onAnimationStarted
        lock.unlock()

        startNotifier?()
    }

    /// Convenience animation for alpha channel only.
    public func animateAlpha(
        wid: UInt32,
        from currentAlpha: Float,
        to targetAlpha: Float,
        initialVelocity: Float = 0.0
    ) {
        lock.lock()
        if var existing = activeFrames[wid] {
            existing.alpha.current = Double(currentAlpha)
            existing.alpha.target = Double(targetAlpha)
            existing.alpha.velocity = Double(initialVelocity)
            activeFrames[wid] = existing
        } else {
            let dummyRect = CGRect.zero
            let frame = WindowPhysicsFrame(
                current: dummyRect,
                target: dummyRect,
                currentAlpha: currentAlpha,
                targetAlpha: targetAlpha,
                initialAlphaVelocity: initialVelocity
            )
            activeFrames[wid] = frame
        }
        let startNotifier = self.onAnimationStarted
        lock.unlock()

        startNotifier?()
    }

    // MARK: - Settle Hooks

    /// Registers a callback to execute when the specified window reaches equilibrium.
    /// If the window is not animating or already settled, the callback is fired immediately.
    public func onSettle(wid: UInt32, _ handler: @escaping @Sendable (UInt32) -> Void) {
        lock.lock()
        guard activeFrames[wid] != nil else {
            lock.unlock()
            handler(wid)
            return
        }
        var list = settleHandlers[wid] ?? []
        list.append(handler)
        settleHandlers[wid] = list
        lock.unlock()
    }

    // MARK: - Queries (Presented Geometry)

    public func presentedRect(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.currentRect
    }

    public func presentedRect(for wid: UInt32) -> CGRect? {
        presentedRect(wid: wid)
    }

    public func presentedAlpha(wid: UInt32) -> Float? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.currentAlpha
    }

    public func presentedAlpha(for wid: UInt32) -> Float? {
        presentedAlpha(wid: wid)
    }

    public func presentedFrame(wid: UInt32) -> (rect: CGRect, alpha: Float)? {
        lock.lock()
        defer { lock.unlock() }
        guard let frame = activeFrames[wid] else { return nil }
        return (rect: frame.currentRect, alpha: frame.currentAlpha)
    }

    public func initialRect(for wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.initialRect
    }

    public func targetRect(for wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.targetRect
    }

    public func targetAlpha(for wid: UInt32) -> Float? {
        lock.lock()
        defer { lock.unlock() }
        return activeFrames[wid]?.targetAlpha
    }

    public func isSettled(wid: UInt32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let frame = activeFrames[wid] else { return true }
        return frame.isSettled(config: configuration)
    }

    // MARK: - Cancellation & Snapping

    /// Cancels active animation for a window, returning the presented rect at interruption time.
    /// Pending settle callbacks for this window are removed without firing.
    @discardableResult
    public func cancelAnimation(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        settleHandlers.removeValue(forKey: wid)
        guard let frame = activeFrames.removeValue(forKey: wid) else { return nil }
        return frame.currentRect
    }

    /// Cancels all active animations across all windows, returning dictionary of interrupted rects.
    @discardableResult
    public func cancelAllAnimations() -> [UInt32: CGRect] {
        lock.lock()
        defer { lock.unlock() }
        settleHandlers.removeAll()
        var cancelled: [UInt32: CGRect] = [:]
        for (wid, frame) in activeFrames {
            cancelled[wid] = frame.currentRect
        }
        activeFrames.removeAll()
        return cancelled
    }

    /// Immediately cancels animation for a window, snapping to target.
    public func snapToTarget(wid: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        settleHandlers.removeValue(forKey: wid)
        guard let frame = activeFrames.removeValue(forKey: wid) else { return nil }
        return frame.targetRect
    }

    /// Checks whether any window is currently animating.
    public var hasActiveAnimations: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !activeFrames.isEmpty
    }

    // MARK: - Step Simulator Loop

    /// Steps all active window physics oscillators forward by dt seconds (e.g. 1/120s = 0.00833s).
    /// Returns dictionary of window IDs updated during this tick with their new presented rects.
    public func step(dt: Double) -> [UInt32: CGRect] {
        lock.lock()

        var updated: [UInt32: CGRect] = [:]
        var settledWindows: [(wid: UInt32, rect: CGRect, alpha: Float, handlers: [@Sendable (UInt32) -> Void])] = []

        for (wid, var frame) in activeFrames {
            frame.step(dt: dt, config: configuration)
            updated[wid] = frame.currentRect

            if frame.isSettled(config: configuration) {
                updated[wid] = frame.targetRect
                activeFrames.removeValue(forKey: wid)
                let handlers = settleHandlers.removeValue(forKey: wid) ?? []
                settledWindows.append((wid: wid, rect: frame.targetRect, alpha: frame.targetAlpha, handlers: handlers))
            } else {
                activeFrames[wid] = frame
            }
        }

        let globalSettle = self.onWindowSettled
        lock.unlock()

        // Critical: Invoke callbacks OUTSIDE the lock to avoid re-entrancy deadlocks
        for item in settledWindows {
            globalSettle?(item.wid, item.rect, item.alpha)
            for handler in item.handlers {
                handler(item.wid)
            }
        }

        return updated
    }
}
