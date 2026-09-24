import Foundation
import CoreGraphics

// =============================================================================
// MARK: - Workspace Swipe State
// =============================================================================

public enum WorkspaceSwipeState: Sendable, Equatable {
    /// At rest on an active workspace.
    case idle(workspace: Int)

    /// Interactive 1:1 finger tracking in progress.
    case tracking(currentWorkspace: Int, targetWorkspace: Int, offsetPoints: Double, velocity: Double)

    /// Free-running spring animation settling to a workspace.
    case settling(fromOffset: Double, targetOffset: Double, destinationWorkspace: Int, spring: MissionControlSpring, elapsed: Double)
}

// =============================================================================
// MARK: - WorkspaceSwipeCoordinator
// =============================================================================

/// Coordinates continuous, interactive horizontal trackpad gestures across workspaces
/// with 1:1 displacement tracking, boundary rubber-banding, momentum projection,
/// and critically damped spring transitions.
public final class WorkspaceSwipeCoordinator: @unchecked Sendable {
    private let lock = NSLock()

    // --- Configuration ---
    public let displayWidth: Double
    public let minWorkspace: Int
    public let maxWorkspace: Int
    public let rubberBandFilter: MissionControlRubberBandFilter
    public let flickVelocityThreshold: Double
    public let momentumTimeWindow: Double

    // --- State ---
    public private(set) var activeWorkspace: Int
    public private(set) var state: WorkspaceSwipeState
    public private(set) var currentOffset: Double = 0.0

    /// Callback invoked when the spring finishes settling to a workspace.
    public var onSettled: (@Sendable (Int) -> Void)? = nil

    // Internal gesture accumulation
    private var cumulativeDeltaX: Double = 0.0
    private var isGated: Bool = false
    private let gatingHysteresis: Double = 10.0

    public init(
        initialWorkspace: Int = 1,
        minWorkspace: Int = 1,
        maxWorkspace: Int = 10,
        displayWidth: Double = 1920.0,
        flickVelocityThreshold: Double = 150.0,
        momentumTimeWindow: Double = 0.150
    ) {
        self.activeWorkspace = initialWorkspace
        self.minWorkspace = minWorkspace
        self.maxWorkspace = maxWorkspace
        self.displayWidth = max(100.0, displayWidth)
        self.flickVelocityThreshold = flickVelocityThreshold
        self.momentumTimeWindow = momentumTimeWindow
        self.state = .idle(workspace: initialWorkspace)
        self.rubberBandFilter = MissionControlRubberBandFilter(travelDistance: displayWidth)
    }

    // MARK: - Gesture Ingestion

    /// Horizontal swipe gesture began.
    public func swipeBegan() {
        lock.lock()
        defer { lock.unlock() }

        cumulativeDeltaX = 0.0
        isGated = false

        switch state {
        case .settling(_, _, _, let spring, let elapsed):
            // Interrupted in-flight: sample instantaneous position and velocity
            let instantaneous = spring.evaluate(at: elapsed)
            currentOffset = instantaneous.position
            let v = instantaneous.velocity
            isGated = true // In motion already
            let targetWS = determineTargetWorkspaceLocked(offset: currentOffset)
            state = .tracking(currentWorkspace: activeWorkspace, targetWorkspace: targetWS, offsetPoints: currentOffset, velocity: v)

        case .idle(let ws):
            activeWorkspace = ws
            currentOffset = 0.0
            state = .tracking(currentWorkspace: ws, targetWorkspace: ws, offsetPoints: 0.0, velocity: 0.0)

        case .tracking:
            break
        }
    }

    /// Horizontal swipe displacement updated.
    /// - Parameters:
    ///   - deltaX: Incremental displacement in points (positive = swipe right / previous workspace, negative = swipe left / next workspace).
    ///   - velocityX: Instantaneous velocity in points/second.
    public func swipeChanged(deltaX: Double, velocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        cumulativeDeltaX += deltaX

        if !isGated {
            if abs(cumulativeDeltaX) >= gatingHysteresis {
                isGated = true
            } else {
                return
            }
        }

        var rawOffset = currentOffset + deltaX

        // Boundary resistance checks:
        // Swiping right (rawOffset > 0) when at minWorkspace -> boundary
        if activeWorkspace == minWorkspace && rawOffset > 0 {
            let resistedProgress = rubberBandFilter.resist(overshoot: rawOffset / displayWidth)
            rawOffset = resistedProgress * displayWidth
        }
        // Swiping left (rawOffset < 0) when at maxWorkspace -> boundary
        else if activeWorkspace == maxWorkspace && rawOffset < 0 {
            let resistedProgress = rubberBandFilter.resist(overshoot: -rawOffset / displayWidth)
            rawOffset = -resistedProgress * displayWidth
        }

        currentOffset = rawOffset
        let targetWS = determineTargetWorkspaceLocked(offset: rawOffset)
        state = .tracking(currentWorkspace: activeWorkspace, targetWorkspace: targetWS, offsetPoints: rawOffset, velocity: velocityX)
    }

    /// Horizontal swipe ended with release velocity.
    /// - Parameter releaseVelocityX: Velocity in points/second upon finger release.
    public func swipeEnded(releaseVelocityX: Double) {
        lock.lock()
        defer { lock.unlock() }

        isGated = false
        let v0 = releaseVelocityX
        let x0 = currentOffset

        // Evaluate projected resting position
        let projectedX = x0 + v0 * momentumTimeWindow
        let threshold = displayWidth * 0.50

        var destWS = activeWorkspace
        var targetOffset = 0.0

        // Swiping right -> want to go to previous workspace (activeWorkspace - 1)
        if activeWorkspace > minWorkspace && (v0 >= flickVelocityThreshold || projectedX >= threshold) {
            destWS = activeWorkspace - 1
            targetOffset = displayWidth
        }
        // Swiping left -> want to go to next workspace (activeWorkspace + 1)
        else if activeWorkspace < maxWorkspace && (v0 <= -flickVelocityThreshold || projectedX <= -threshold) {
            destWS = activeWorkspace + 1
            targetOffset = -displayWidth
        } else {
            // Snap back to current workspace
            destWS = activeWorkspace
            targetOffset = 0.0
        }

        let spring = MissionControlSpring(
            response: MissionControlConstants.exposeSpringResponse,
            dampingRatio: 1.0,
            initialVelocity: v0,
            startValue: x0,
            targetValue: targetOffset
        )

        state = .settling(fromOffset: x0, targetOffset: targetOffset, destinationWorkspace: destWS, spring: spring, elapsed: 0.0)
    }

    /// Swipe cancelled by system.
    public func swipeCancelled() {
        lock.lock()
        defer { lock.unlock() }

        isGated = false
        let spring = MissionControlSpring(
            response: MissionControlConstants.exposeSpringResponse,
            dampingRatio: 1.0,
            initialVelocity: 0.0,
            startValue: currentOffset,
            targetValue: 0.0
        )
        state = .settling(fromOffset: currentOffset, targetOffset: 0.0, destinationWorkspace: activeWorkspace, spring: spring, elapsed: 0.0)
    }

    // MARK: - Frame Stepper

    /// Advances the transition physics by dt seconds.
    public func step(dt: Double) -> (offset: Double, activeWorkspace: Int, targetWorkspace: Int, isSettled: Bool) {
        var callback: (@Sendable (Int) -> Void)? = nil
        var settledWorkspace: Int = 0

        let result: (offset: Double, activeWorkspace: Int, targetWorkspace: Int, isSettled: Bool) = {
            lock.lock()
            defer { lock.unlock() }

            switch state {
            case .settling(let fromOffset, let targetOffset, let destWS, let spring, let elapsed):
                let newElapsed = elapsed + dt
                let eval = spring.evaluate(at: newElapsed)
                currentOffset = eval.position

                // Convergence check
                if abs(eval.position - targetOffset) < MissionControlConstants.geometricEpsilon &&
                   abs(eval.velocity) < MissionControlConstants.flickVelocityThreshold * 0.1 {
                    currentOffset = 0.0
                    activeWorkspace = destWS
                    state = .idle(workspace: destWS)
                    settledWorkspace = destWS
                    callback = self.onSettled
                    return (offset: 0.0, activeWorkspace: destWS, targetWorkspace: destWS, isSettled: true)
                } else {
                    state = .settling(fromOffset: fromOffset, targetOffset: targetOffset, destinationWorkspace: destWS, spring: spring, elapsed: newElapsed)
                    let targetWS = determineTargetWorkspaceLocked(offset: currentOffset)
                    return (offset: currentOffset, activeWorkspace: activeWorkspace, targetWorkspace: targetWS, isSettled: false)
                }

            case .tracking(_, let targetWS, let offset, _):
                return (offset: offset, activeWorkspace: activeWorkspace, targetWorkspace: targetWS, isSettled: false)

            case .idle(let ws):
                return (offset: 0.0, activeWorkspace: ws, targetWorkspace: ws, isSettled: true)
            }
        }()

        if let cb = callback {
            cb(settledWorkspace)
        }
        return result
    }

    private func determineTargetWorkspaceLocked(offset: Double) -> Int {
        if offset > 0 {
            return max(minWorkspace, activeWorkspace - 1)
        } else if offset < 0 {
            return min(maxWorkspace, activeWorkspace + 1)
        } else {
            return activeWorkspace
        }
    }

    /// Computes the horizontal transform offset for windows on a given workspace.
    public func horizontalOffset(for workspace: Int) -> Double {
        lock.lock()
        defer { lock.unlock() }

        if workspace == activeWorkspace {
            return currentOffset
        } else if workspace == activeWorkspace - 1 {
            return currentOffset - displayWidth
        } else if workspace == activeWorkspace + 1 {
            return currentOffset + displayWidth
        } else {
            let diff = Double(workspace - activeWorkspace)
            return currentOffset + diff * displayWidth
        }
    }
}
