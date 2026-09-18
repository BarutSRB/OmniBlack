import Foundation
import CoreGraphics

// =============================================================================
// MARK: - Gesture Types & Enums
// =============================================================================

public enum GestureDirection: String, Sendable, CaseIterable {
    case swipeUp = "swipe-up"
    case swipeDown = "swipe-down"
    case swipeLeft = "swipe-left"
    case swipeRight = "swipe-right"
}

public enum ActiveGestureMode: Sendable, Equatable {
    case none
    case verticalOverview
    case horizontalWorkspace
}

// =============================================================================
// MARK: - MultiTouchGestureEngine
// =============================================================================

/// Ingests, gates, and routes 3-finger and 4-finger multi-touch trackpad gestures
/// to either the Mission Control overview grid or horizontal workspace sliding.
public final class MultiTouchGestureEngine: @unchecked Sendable {
    private let lock = NSLock()

    // --- Subsystems ---
    public let overviewEngine: OverviewLayoutEngine
    public let workspaceCoordinator: WorkspaceSwipeCoordinator

    // --- Configuration ---
    public let gatingHysteresis: Double
    public let gatingTimeout: TimeInterval

    // --- Active Tracking State ---
    public private(set) var activeMode: ActiveGestureMode = .none
    private var touchStartTime: TimeInterval = 0.0
    private var accumulatedDx: Double = 0.0
    private var accumulatedDy: Double = 0.0
    private var isGated: Bool = false

    // Callbacks for live notifications
    public var onOverviewProgressChanged: (@Sendable (Double) -> Void)?
    public var onWorkspaceOffsetChanged: (@Sendable (Double, Int) -> Void)?

    public init(
        overviewEngine: OverviewLayoutEngine = OverviewLayoutEngine(),
        workspaceCoordinator: WorkspaceSwipeCoordinator = WorkspaceSwipeCoordinator(),
        gatingHysteresis: Double = MissionControlConstants.gatingHysteresis, // 10.0 pt
        gatingTimeout: TimeInterval = 0.500 // 500 ms
    ) {
        self.overviewEngine = overviewEngine
        self.workspaceCoordinator = workspaceCoordinator
        self.gatingHysteresis = gatingHysteresis
        self.gatingTimeout = gatingTimeout
    }

    // MARK: - Raw Ingestion Pipeline

    /// Invoked when a multi-touch swipe begins (e.g. 3 or 4 fingers touch trackpad).
    public func touchBegan(fingerCount: Int = 3, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.lock()
        defer { lock.unlock() }

        guard fingerCount >= 3 else { return }

        touchStartTime = timestamp
        accumulatedDx = 0.0
        accumulatedDy = 0.0
        isGated = false
        activeMode = .none
    }

    /// Invoked when fingers move on the trackpad.
    /// - Parameters:
    ///   - dx: Horizontal delta in points.
    ///   - dy: Vertical delta in points.
    ///   - vx: Instantaneous horizontal velocity (pt/s).
    ///   - vy: Instantaneous vertical velocity (pt/s).
    ///   - fingerCount: Number of concurrent touches.
    ///   - timestamp: Event timestamp.
    public func touchMoved(
        dx: Double,
        dy: Double,
        vx: Double = 0.0,
        vy: Double = 0.0,
        fingerCount: Int = 3,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        lock.lock()
        defer { lock.unlock() }

        guard fingerCount >= 3 else { return }

        accumulatedDx += dx
        accumulatedDy += dy

        // Gating Check
        if !isGated {
            let elapsed = timestamp - touchStartTime
            if elapsed > gatingTimeout {
                // Timeout exceeded before passing hysteresis
                return
            }

            let totalTravel = hypot(accumulatedDx, accumulatedDy)
            if totalTravel < gatingHysteresis {
                return
            }

            // Gating passed! Determine dominant direction
            isGated = true
            if abs(accumulatedDy) >= abs(accumulatedDx) {
                activeMode = .verticalOverview
                overviewEngine.gestureBegan()
            } else {
                activeMode = .horizontalWorkspace
                workspaceCoordinator.swipeBegan()
            }
        }

        // Dispatch to active mode
        switch activeMode {
        case .verticalOverview:
            overviewEngine.gestureChanged(deltaY: dy, velocityY: vy)
            let progress = overviewEngine.currentProgress
            onOverviewProgressChanged?(progress)

        case .horizontalWorkspace:
            workspaceCoordinator.swipeChanged(deltaX: dx, velocityX: vx)
            let offset = workspaceCoordinator.currentOffset
            let ws = workspaceCoordinator.activeWorkspace
            onWorkspaceOffsetChanged?(offset, ws)

        case .none:
            break
        }
    }

    /// Invoked when touches are lifted from the trackpad.
    public func touchEnded(
        vx: Double = 0.0,
        vy: Double = 0.0,
        fingerCount: Int = 3,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        lock.lock()
        defer { lock.unlock() }

        switch activeMode {
        case .verticalOverview:
            overviewEngine.gestureEnded(releaseVelocityY: vy)
            let progress = overviewEngine.currentProgress
            onOverviewProgressChanged?(progress)

        case .horizontalWorkspace:
            workspaceCoordinator.swipeEnded(releaseVelocityX: vx)
            let offset = workspaceCoordinator.currentOffset
            let ws = workspaceCoordinator.activeWorkspace
            onWorkspaceOffsetChanged?(offset, ws)

        case .none:
            break
        }

        isGated = false
        activeMode = .none
    }

    /// Invoked when a gesture is cancelled by the system.
    public func touchCancelled() {
        lock.lock()
        defer { lock.unlock() }

        switch activeMode {
        case .verticalOverview:
            overviewEngine.gestureCancelled()
        case .horizontalWorkspace:
            workspaceCoordinator.swipeCancelled()
        case .none:
            break
        }

        isGated = false
        activeMode = .none
    }

    // MARK: - Simulation API (for Tests and CLI)

    /// Simulates a full swipe gesture over a specified distance and velocity.
    public func simulateGesture(
        direction: GestureDirection,
        distance: Double,
        velocity: Double = 200.0,
        steps: Int = 10
    ) {
        touchBegan()

        let stepDist = distance / Double(max(1, steps))
        let stepVx: Double
        let stepVy: Double
        let dx: Double
        let dy: Double

        switch direction {
        case .swipeUp:
            dx = 0; dy = stepDist
            stepVx = 0; stepVy = velocity
        case .swipeDown:
            dx = 0; dy = -stepDist
            stepVx = 0; stepVy = -velocity
        case .swipeRight:
            dx = stepDist; dy = 0
            stepVx = velocity; stepVy = 0
        case .swipeLeft:
            dx = -stepDist; dy = 0
            stepVx = -velocity; stepVy = 0
        }

        var t = ProcessInfo.processInfo.systemUptime
        for _ in 0..<steps {
            t += 0.016
            touchMoved(dx: dx, dy: dy, vx: stepVx, vy: stepVy, timestamp: t)
        }

        touchEnded(vx: stepVx, vy: stepVy, timestamp: t + 0.016)
    }
}
