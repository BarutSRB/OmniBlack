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
    case horizontalRibbon
}

public enum SystemGestureEventSource: UInt32, Sendable {
    case trackpad = 0
    case magicMouse = 1
    case touchScreen = 2
}

/// Reconstructed macOS 27.2 WindowManager.SystemGestureContext primitive.
/// Replaces legacy TimeScheduler pattern for makeGesture(context:).
public struct SystemGestureContext: Sendable {
    public var timestamp: TimeInterval
    public var eventSource: SystemGestureEventSource
    public var fingerCount: Int
    public var screenBounds: CGRect
    public var activeSpaceID: UInt64

    public init(
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        eventSource: SystemGestureEventSource = .trackpad,
        fingerCount: Int = 3,
        screenBounds: CGRect = .zero,
        activeSpaceID: UInt64 = 0
    ) {
        self.timestamp = timestamp
        self.eventSource = eventSource
        self.fingerCount = fingerCount
        self.screenBounds = screenBounds
        self.activeSpaceID = activeSpaceID
    }
}

/// Legacy time scheduler protocol previously utilized in WindowManager.framework.
/// Deprecated in macOS 27.2 in favor of `SystemGestureContext`.
@available(*, deprecated, renamed: "SystemGestureContext", message: "TimeScheduler is deprecated in macOS 27.2. Use SystemGestureContext instead.")
public protocol TimeScheduler: Sendable {
    var currentTime: TimeInterval { get }
}

/// Default implementation of legacy `TimeScheduler` for backwards compatibility.
@available(*, deprecated, message: "Use SystemGestureContext instead.")
public struct DefaultTimeScheduler: TimeScheduler {
    public init() {}
    public var currentTime: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

/// Controller for unified modal gesture hysteresis and touch hotzone padding preferences.
/// Discovered in macOS 27.2 WindowManager.framework.
public final class SystemGesturePreferencesController: @unchecked Sendable {
    private let lock = NSLock()
    private var _config: GestureConfig

    public init(config: GestureConfig = GestureConfig()) {
        self._config = config
    }

    public var config: GestureConfig {
        lock.lock()
        defer { lock.unlock() }
        return _config
    }

    public func updateConfig(_ newConfig: GestureConfig) {
        lock.lock()
        defer { lock.unlock() }
        self._config = newConfig
    }

    public var gestureHysteresis: Double {
        lock.lock()
        defer { lock.unlock() }
        return _config.gestureHysteresis
    }

    public var tilingTouchHotzonePadding: Double {
        lock.lock()
        defer { lock.unlock() }
        return _config.tilingTouchHotzonePadding
    }

    public var hotEdgeSpaceSwitchTouchPadding: Double {
        lock.lock()
        defer { lock.unlock() }
        return _config.hotEdgeSpaceSwitchTouchPadding
    }

    public var missionControlTopZoneTouchPadding: Double {
        lock.lock()
        defer { lock.unlock() }
        return _config.missionControlTopZoneTouchPadding
    }

    /// Evaluates whether a touch coordinate falls within the top zone for Mission Control.
    public func isInMissionControlTopZone(point: CGPoint, screenHeight: Double) -> Bool {
        guard screenHeight > 0, point.y >= 0, point.y <= screenHeight else { return false }
        lock.lock()
        defer { lock.unlock() }
        let pad = max(0.0, _config.missionControlTopZoneTouchPadding)
        return point.y >= (screenHeight - pad)
    }

    /// Evaluates whether a touch coordinate falls within the hot edge padding for space switching.
    public func isInHotEdgeSpaceSwitchZone(point: CGPoint, screenWidth: Double) -> Bool {
        guard screenWidth > 0, point.x >= 0, point.x <= screenWidth else { return false }
        lock.lock()
        defer { lock.unlock() }
        let pad = max(0.0, _config.hotEdgeSpaceSwitchTouchPadding)
        return point.x <= pad || point.x >= (screenWidth - pad)
    }

    /// Evaluates whether a touch coordinate falls within the window tiling edge hotzone.
    public func isInTilingTouchHotzone(point: CGPoint, windowBounds: CGRect) -> Bool {
        guard !windowBounds.isNull, !windowBounds.isEmpty, !windowBounds.isInfinite else { return false }
        lock.lock()
        defer { lock.unlock() }
        let pad = max(0.0, _config.tilingTouchHotzonePadding)
        let outer = windowBounds.insetBy(dx: -pad, dy: -pad)
        guard outer.contains(point) else { return false }
        let effectiveDx = min(pad, windowBounds.width / 2.0)
        let effectiveDy = min(pad, windowBounds.height / 2.0)
        let inner = windowBounds.insetBy(dx: effectiveDx, dy: effectiveDy)
        return !inner.contains(point)
    }
}

// =============================================================================
// MARK: - MultiTouchGestureEngine
// =============================================================================

/// Ingests, gates, and routes 3-finger and 4-finger multi-touch trackpad gestures
/// to either the Mission Control overview grid, horizontal workspace sliding,
/// or continuous Niri ribbon horizontal scrolling.
public final class MultiTouchGestureEngine: @unchecked Sendable {
    private let lock = NSLock()

    // --- Subsystems ---
    public let overviewEngine: OverviewLayoutEngine
    public let workspaceCoordinator: WorkspaceSwipeCoordinator
    public let ribbonCoordinator: RibbonSwipeCoordinator

    // --- Configuration ---
    public var isRibbonModeEnabled: Bool
    public let preferencesController: SystemGesturePreferencesController
    public var gatingHysteresis: Double {
        return preferencesController.gestureHysteresis
    }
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
    public var onRibbonOffsetChanged: (@Sendable (Double, Int) -> Void)?

    // Data Providers
    public var ribbonDataProvider: (@Sendable () -> (activeColumn: Int, snappingPoints: [Double], viewportWidth: Double)?)?

    public init(
        overviewEngine: OverviewLayoutEngine = OverviewLayoutEngine(),
        workspaceCoordinator: WorkspaceSwipeCoordinator = WorkspaceSwipeCoordinator(),
        ribbonCoordinator: RibbonSwipeCoordinator = RibbonSwipeCoordinator(),
        isRibbonModeEnabled: Bool = false,
        preferencesController: SystemGesturePreferencesController = SystemGesturePreferencesController(),
        gatingHysteresis: Double? = nil,
        gatingTimeout: TimeInterval = 0.500 // 500 ms
    ) {
        self.overviewEngine = overviewEngine
        self.workspaceCoordinator = workspaceCoordinator
        self.ribbonCoordinator = ribbonCoordinator
        self.isRibbonModeEnabled = isRibbonModeEnabled
        if let h = gatingHysteresis {
            var cfg = preferencesController.config
            cfg.gestureHysteresis = h
            preferencesController.updateConfig(cfg)
        }
        self.preferencesController = preferencesController
        self.gatingTimeout = gatingTimeout
    }

    /// Ingests a new gesture context adhering to macOS 27.2 WindowManager.SystemGestureContext.
    public func makeGesture(context: SystemGestureContext) {
        touchBegan(fingerCount: context.fingerCount, timestamp: context.timestamp)
    }

    /// Legacy gesture ingestion entry point.
    /// Deprecated in macOS 27.2 in favor of `makeGesture(context:)`.
    @available(*, deprecated, message: "Use makeGesture(context:) with SystemGestureContext instead.")
    public func makeGesture(timeScheduler: (any TimeScheduler)? = nil) {
        let t = timeScheduler?.currentTime ?? ProcessInfo.processInfo.systemUptime
        touchBegan(fingerCount: 3, timestamp: t)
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
            } else if isRibbonModeEnabled {
                activeMode = .horizontalRibbon
                if let data = ribbonDataProvider?() {
                    ribbonCoordinator.swipeBegan(
                        activeColumn: data.activeColumn,
                        snappingPoints: data.snappingPoints,
                        viewportWidth: data.viewportWidth
                    )
                } else {
                    ribbonCoordinator.swipeBegan()
                }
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

        case .horizontalRibbon:
            ribbonCoordinator.swipeChanged(deltaX: dx, velocityX: vx)
            let offset = ribbonCoordinator.currentOffset
            let col = ribbonCoordinator.activeColumnIndex
            onRibbonOffsetChanged?(offset, col)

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

        case .horizontalRibbon:
            ribbonCoordinator.swipeEnded(releaseVelocityX: vx)
            let offset = ribbonCoordinator.currentOffset
            let col = ribbonCoordinator.activeColumnIndex
            onRibbonOffsetChanged?(offset, col)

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
        case .horizontalRibbon:
            ribbonCoordinator.swipeCancelled()
        case .none:
            break
        }

        isGated = false
        activeMode = .none
    }

    // MARK: - Simulation API (for Tests)

    #if DEBUG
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
    #endif
}
