//
// SystemGesture_Descriptors.swift
// Reconstructed Swift Interface for macOS System Gestures and Direction Constraints
// Frameworks:
//   - /System/Library/PrivateFrameworks/WindowManager.framework (macOS 27.2 arm64e)
//   - /System/Library/PrivateFrameworks/Gestures.framework (macOS 27.2 arm64e)
//

import Foundation
import CoreGraphics

// MARK: - Gestures.framework Direction & Constraint Primitives

public enum TranslationDirection: UInt32, Sendable {
    case left  = 0
    case right = 1
    case up    = 2
    case down  = 3
}

public struct Angle2D: Equatable, Sendable {
    public var radians: Double
    public init(radians: Double) { self.radians = radians }
    public init(degrees: Double) { self.radians = degrees * .pi / 180.0 }
}

public struct DirectionConstraint: Equatable, Sendable {
    public var direction: TranslationDirection
    public var tolerance: Angle2D

    public init(_ direction: TranslationDirection, tolerance: Angle2D) {
        self.direction = direction
        self.tolerance = tolerance
    }
}

// Key Discovery: Gestures.framework explicitly exposes both .horizontal and .vertical
extension Array where Element == DirectionConstraint {
    /// Array containing horizontal constraints ([.left, .right] with default angle tolerance)
    /// Used by native macOS SpaceSwapSystemGesture for horizontal desktop switching
    public static var horizontal: [DirectionConstraint] {
        return [
            DirectionConstraint(.left, tolerance: Angle2D(degrees: 30.0)),
            DirectionConstraint(.right, tolerance: Angle2D(degrees: 30.0))
        ]
    }

    /// Array containing vertical constraints ([.up, .down] with default angle tolerance)
    /// Used by native ExposeSystemGesture (Mission Control / App Exposé), and targetable by OmniWM!
    public static var vertical: [DirectionConstraint] {
        return [
            DirectionConstraint(.up, tolerance: Angle2D(degrees: 30.0)),
            DirectionConstraint(.down, tolerance: Angle2D(degrees: 30.0))
        ]
    }
}

// MARK: - Gestures.PanComponent (Low-Level Gesture Recognition Primitive)

public struct PanComponent {
    public var hysteresis: Double
    public var pointCount: ClosedRange<Int>
    public var maximumSeparationDistance: Double
    public var pointCountTimeout: Double
    public var directionConstraints: [DirectionConstraint]
    public var failOnExceedingMaximumPointCount: Bool

    public init(
        hysteresis: Double = 10.0,
        pointCount: ClosedRange<Int> = 3...4,
        maximumSeparationDistance: Double = 150.0,
        pointCountTimeout: Double = 0.25,
        directionConstraints: [DirectionConstraint] = .horizontal,
        failOnExceedingMaximumPointCount: Bool = true
    ) {
        self.hysteresis = hysteresis
        self.pointCount = pointCount
        self.maximumSeparationDistance = maximumSeparationDistance
        self.pointCountTimeout = pointCountTimeout
        self.directionConstraints = directionConstraints
        self.failOnExceedingMaximumPointCount = failOnExceedingMaximumPointCount
    }
}

// MARK: - WindowManager.SystemGesturePhase

public enum SystemGesturePhase<Value: Sendable>: Sendable {
    case idle
    case possible
    case active(Value)
    case blocked(Value)
    case ended(Value)
    case failed
}

public enum SystemGestureEventSource: UInt32, Sendable {
    case trackpad = 0
    case magicMouse = 1
    case touchScreen = 2
}

// MARK: - WindowManager.SpaceSwapSystemGesture (Horizontal Desktop Swipe)

/// Encapsulates native horizontal 3/4-finger desktop switching gesture recognition.
public struct SpaceSwapSystemGesture {

    public struct Configuration: Hashable, Equatable, CustomStringConvertible {
        public var eventSource: SystemGestureEventSource
        public var minimumPointCount: Int?        // 3 or 4 fingers
        public var displayWidth: CGFloat?         // Screen width for 0.0..1.0 normalization

        public init(
            eventSource: SystemGestureEventSource = .trackpad,
            minimumPointCount: Int? = 3,
            displayWidth: CGFloat? = 1920.0
        ) {
            self.eventSource = eventSource
            self.minimumPointCount = minimumPointCount
            self.displayWidth = displayWidth
        }

        public var description: String {
            return "SpaceSwapSystemGesture.Configuration(source: \(eventSource), points: \(String(describing: minimumPointCount)), width: \(String(describing: displayWidth)))"
        }
    }

    public struct Value: Sendable {
        public var isFromTrackpad: Bool
        public var progress: Double               // Normalized continuous progress (0.0 to 1.0)
        public var velocity: Double?              // Instantaneous finger velocity in points/sec

        public init(isFromTrackpad: Bool, progress: Double, velocity: Double?) {
            self.isFromTrackpad = isFromTrackpad
            self.progress = progress
            self.velocity = velocity
        }
    }

    public let configuration: Configuration
    public let updateHandler: (SystemGesturePhase<Value>) -> Void

    public init(
        configuration: Configuration,
        updateHandler: @escaping (SystemGesturePhase<Value>) -> Void
    ) {
        self.configuration = configuration
        self.updateHandler = updateHandler
    }
}

// MARK: - WindowManager.ExposeSystemGesture (Vertical System Swipes)

/// Encapsulates native vertical 3/4-finger swipe gestures:
///   - Swipe UP: Mission Control (.missionControlEnter)
///   - Swipe DOWN: App Exposé (.appExposeEnter)
public struct ExposeSystemGesture {

    public struct Configuration: Hashable, Equatable, CustomStringConvertible {
        public enum Direction: UInt32, Hashable, CustomStringConvertible {
            case missionControlEnter = 0
            case missionControlExit  = 1
            case appExposeEnter       = 2
            case appExposeExit        = 3

            public var description: String {
                switch self {
                case .missionControlEnter: return "missionControlEnter"
                case .missionControlExit:  return "missionControlExit"
                case .appExposeEnter:      return "appExposeEnter"
                case .appExposeExit:       return "appExposeExit"
                }
            }
        }

        public var eventSource: SystemGestureEventSource
        public var direction: Direction
        public var minimumPointCount: Int?
        public var displayPointsPerInch: CGSize?

        public init(
            eventSource: SystemGestureEventSource = .trackpad,
            direction: Direction,
            minimumPointCount: Int? = 3,
            displayPointsPerInch: CGSize? = CGSize(width: 110, height: 110)
        ) {
            self.eventSource = eventSource
            self.direction = direction
            self.minimumPointCount = minimumPointCount
            self.displayPointsPerInch = displayPointsPerInch
        }

        public var description: String {
            return "ExposeSystemGesture.Configuration(direction: \(direction), points: \(String(describing: minimumPointCount)))"
        }
    }

    public struct Value: Sendable {
        public var isFromTrackpad: Bool
        public var progress: Double
        public var velocity: Double?
    }

    public let configuration: Configuration
    public let updateHandler: (SystemGesturePhase<Value>) -> Void

    public init(
        configuration: Configuration,
        updateHandler: @escaping (SystemGesturePhase<Value>) -> Void
    ) {
        self.configuration = configuration
        self.updateHandler = updateHandler
    }
}

// MARK: - WindowManager.SystemGestureContext (macOS 27.2 Replacement for TimeScheduler)

/// Replaces legacy TimeScheduler pattern in WindowManager.framework.
/// Passed into `makeGesture(context:)` across all system gesture handlers.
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

// MARK: - WindowManager.SystemGesturePreferencesController

/// Unified controller for gesture gating hysteresis and touch hotzone padding preferences.
public final class SystemGesturePreferencesController: @unchecked Sendable {
    public var tilingTouchHotzonePadding: Double        // Default: 16.0 pt
    public var hotEdgeSpaceSwitchTouchPadding: Double   // Default: 12.0 pt
    public var missionControlTopZoneTouchPadding: Double// Default: 20.0 pt (clamped 16.0..32.0)
    public var gestureHysteresis: Double                // Default: 10.0 pt

    public init(
        tilingTouchHotzonePadding: Double = 16.0,
        hotEdgeSpaceSwitchTouchPadding: Double = 12.0,
        missionControlTopZoneTouchPadding: Double = 20.0,
        gestureHysteresis: Double = 10.0
    ) {
        self.tilingTouchHotzonePadding = tilingTouchHotzonePadding
        self.hotEdgeSpaceSwitchTouchPadding = hotEdgeSpaceSwitchTouchPadding
        self.missionControlTopZoneTouchPadding = missionControlTopZoneTouchPadding
        self.gestureHysteresis = gestureHysteresis
    }
}

// MARK: - Architectural Implications for OmniBlack Gestures
//
// 1. Orthogonal Gesture Separation:
//    - macOS binds horizontal swipes (.horizontal) to SpaceSwapSystemGesture -> SpaceSwitcher.
//    - OmniBlack binds vertical swipes (.vertical) to OverviewLayoutEngine (Mission Control grid)
//      and horizontal swipes to WorkspaceSwipeCoordinator or RibbonSwipeCoordinator.
//
// 2. WindowManager.SystemGestureContext Migration:
//    - Deprecated `TimeScheduler` replaced with `WindowManager.SystemGestureContext`
//      in `makeGesture(context:)`.
//
// 3. Touch Hotzone Padding Preferences:
//    - Hardware hotzones are configurable via `[gestures]` in `config.toml` and managed by
//      `SystemGesturePreferencesController`.

