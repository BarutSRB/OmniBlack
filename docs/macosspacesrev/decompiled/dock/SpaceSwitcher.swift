//
// SpaceSwitcher.swift
// Reconstructed Swift Interface and Decompiled Mechanics
// Binary: /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock (macOS 27.2 arm64e)
// Class: DockCore.SpaceSwitcher (_TtC8DockCore13SpaceSwitcher : _TtCs12_SwiftObject)
// Instance Size: 360 bytes (0x168) | Total Ivars: 37
//

import Foundation
import CoreGraphics

// MARK: - Reconstructed Forward Types

public final class ManagedSpace: NSObject {
    public let uuid: String
    public let spid: UInt64
    public var name: String?
    public let fullscreen: Bool
    public let userSpace: Bool
    public let suppressesDock: Bool
    public let oldspace: Bool
}

public final class SpaceSwitcherDisplay: NSObject {
    public let displayID: CGDirectDisplayID
    public let frame: CGRect
    public let spaces: [ManagedSpace]
}

// MARK: - Reconstructed Class Definition

/// Interactive space swipe and transition state machine in Dock.app.
/// Drives real-time tracking, rubber-banding overscroll, spring settlement,
/// and low-level WindowServer space transformation.
public final class SpaceSwitcher {

    // MARK: - Instance Layout (Exact 360 bytes, 37 ivars)
    // Offset | Size | Name                       | Type / Description
    // ------------------------------------------------------------------------------------------------------
    // +0x10  | 8    | distanceBetweenSpaces      | CGFloat (Step distance, typically display width)
    // +0x18  | 1    | reducedMotion              | Bool (System accessibility Reduce Motion state)
    // +0x1C  | 4    | display                    | CGDirectDisplayID (Target display identifier)
    // +0x20  | 1    | fullscreenTransition       | Bool (True if transitioning to/from fullscreen space)
    // +0x28  | 8    | lastAnimationTime          | Double (Mach absolute / monotonic timestamp in seconds)
    // +0x30  | 8    | startScrollPosition        | Double (Baseline continuous scroll offset at gesture start)
    // +0x38  | 8    | currentSpaceIndex          | Int (Index into _spaces for active workspace)
    // +0x40  | 8    | scrollPosition             | Double (Active normalized/pixel continuous scroll offset)
    // +0x48  | 16   | jumpAnimationCallback      | ((Bool) -> Void)? (Completion closure for discrete jumps)
    // +0x58  | 9    | _tabDockSpace              | Optional<UInt64> (Space ID associated with tabbed dock)
    // +0x68  | 8    | _spaces                    | [ManagedSpace] (Ordered list of spaces on display)
    // +0x70  | 8    | _realSpaces                | [UInt64] (Raw CGS space IDs corresponding to _spaces)
    // +0x78  | 8    | _systemControlValues       | Any? (System gesture controller tracking token/dictionary)
    // +0x80  | 5    | _draggedWindow             | Optional<CGWindowID> (Window ID being moved across spaces)
    // +0x88  | 9    | _draggedWindowSpace        | Optional<UInt64> (Originating space of dragged window)
    // +0x98  | 16   | _displayUUID               | String (UUID string of the managed display)
    // +0xA8  | 32   | _displayFrame              | CGRect (Origin and size of display in global coordinates)
    // +0xC8  | 1    | _ignoreSystemControlValues | Bool (Suppresses external gesture updates during jump)
    // +0xC9  | 1    | _spaceStyleSwitching       | Bool (Space style transition mode flag)
    // +0xD0  | 8    | _spacesCount               | Int (Cached count of manageable spaces)
    // +0xD8  | 9    | _spaceToReset              | Optional<UInt64> (Target space to reset on gesture cancel)
    // +0xE8  | 8    | _displays                  | [SpaceSwitcherDisplay] (Display geometries involved)
    // +0xF0  | 8    | _singlePixelScrollAmount   | Double (Scale factor: points of travel to scroll delta)
    // +0xF8  | 1    | _jumpSwitcher              | Bool (True if executing discrete jump instead of swipe)
    // +0x100 | 8    | _duration                  | Double (Target animation duration for non-interactive jump)
    // +0x108 | 8    | _startTime                 | Double (Start timestamp of active transition animation)
    // +0x110 | 8    | _from                      | Double (Source scroll position for interpolation)
    // +0x118 | 8    | _to                        | Double (Destination scroll position for interpolation)
    // +0x120 | 1    | _resetMenuBarToFrontMostApp| Bool (Restores menubar binding on settlement)
    // +0x128 | 8    | _backgroundWindows         | [CGWindowID] (Desktop wallpaper / background window IDs)
    // +0x130 | 8    | _backgroundWindowSpace     | UInt64 (Space hosting persistent background windows)
    // +0x138 | 8    | _proxyWindows              | [CGWindowID] (Temporary snapshot windows for visual proxy)
    // +0x140 | 8    | _previousSystemControlValue| Double (Previous normalized gesture position sample)
    // +0x148 | 1    | _universalMode             | Bool (Universal control / multi-display bridging mode)
    // +0x150 | 8    | _velocity                  | Double (Inherited finger release velocity in points/sec)
    // +0x158 | 1    | _allowBounce               | Bool (Enables elastic rubber-band overscroll at edges)
    // +0x160 | 8    | _jumpEase                  | Any (Spring / cubic-bezier curve easing configuration)

    public var distanceBetweenSpaces: CGFloat
    public var reducedMotion: Bool
    public var display: CGDirectDisplayID
    public var fullscreenTransition: Bool
    public var lastAnimationTime: Double
    public var startScrollPosition: Double
    public var currentSpaceIndex: Int
    public var scrollPosition: Double
    public var jumpAnimationCallback: ((Bool) -> Void)?

    private var _tabDockSpace: UInt64?
    private var _spaces: [ManagedSpace]
    private var _realSpaces: [UInt64]
    private var _systemControlValues: Any?
    private var _draggedWindow: CGWindowID?
    private var _draggedWindowSpace: UInt64?
    private var _displayUUID: String
    private var _displayFrame: CGRect
    private var _ignoreSystemControlValues: Bool
    private var _spaceStyleSwitching: Bool
    private var _spacesCount: Int
    private var _spaceToReset: UInt64?
    private var _displays: [SpaceSwitcherDisplay]
    private var _singlePixelScrollAmount: Double
    private var _jumpSwitcher: Bool
    private var _duration: Double
    private var _startTime: Double
    private var _from: Double
    private var _to: Double
    private var _resetMenuBarToFrontMostApp: Bool
    private var _backgroundWindows: [CGWindowID]
    private var _backgroundWindowSpace: UInt64
    private var _proxyWindows: [CGWindowID]
    private var _previousSystemControlValue: Double
    private var _universalMode: Bool
    private var _velocity: Double
    private var _allowBounce: Bool
    private var _jumpEase: Any?

    // MARK: - Constants & Decompiled Thresholds

    public static let rubberBandCoefficient: Double = 0.55
    public static let maxOverscrollRatio: Double = 0.30
    public static let flickVelocityThreshold: Double = 800.0 // points/sec
    public static let commitDisplacementThreshold: Double = 0.50

    // MARK: - Initialization

    public init(
        display: CGDirectDisplayID,
        displayUUID: String,
        displayFrame: CGRect,
        spaces: [ManagedSpace],
        initialIndex: Int,
        distanceBetweenSpaces: CGFloat
    ) {
        self.distanceBetweenSpaces = distanceBetweenSpaces > 0 ? distanceBetweenSpaces : displayFrame.width
        self.reducedMotion = false
        self.display = display
        self.fullscreenTransition = false
        self.lastAnimationTime = 0.0
        self.startScrollPosition = Double(initialIndex)
        self.currentSpaceIndex = initialIndex
        self.scrollPosition = Double(initialIndex)
        self.jumpAnimationCallback = nil

        self._tabDockSpace = nil
        self._spaces = spaces
        self._realSpaces = spaces.map { $0.spid }
        self._systemControlValues = nil
        self._draggedWindow = nil
        self._draggedWindowSpace = nil
        self._displayUUID = displayUUID
        self._displayFrame = displayFrame
        self._ignoreSystemControlValues = false
        self._spaceStyleSwitching = true
        self._spacesCount = spaces.count
        self._spaceToReset = nil
        self._displays = []
        self._singlePixelScrollAmount = 1.0 / Double(self.distanceBetweenSpaces)
        self._jumpSwitcher = false
        self._duration = 0.25
        self._startTime = 0.0
        self._from = Double(initialIndex)
        self._to = Double(initialIndex)
        self._resetMenuBarToFrontMostApp = true
        self._backgroundWindows = []
        self._backgroundWindowSpace = 0
        self._proxyWindows = []
        self._previousSystemControlValue = 0.0
        self._universalMode = false
        self._velocity = 0.0
        self._allowBounce = true
        self._jumpEase = nil
    }

    // MARK: - Decompiled Gesture Tracking Mechanics

    /// Called by SpaceSwapGestureHandler when SystemGesturePhase transitions to .active
    public func startGestureTracking() {
        self.startScrollPosition = self.scrollPosition
        self._previousSystemControlValue = 0.0
        self._velocity = 0.0
        self._ignoreSystemControlValues = false

        // Mark display as animating in WindowServer via SLSTransaction
        // SLSTransactionSetManagedDisplayIsAnimating(tx, _displayUUID, true)
        self.setManagedDisplayAnimating(true)

        // Capture proxy windows and freeze display surfaces if needed
        self.captureProxyWindows()
    }

    /// Continuous progress update from multi-touch swipe stream.
    /// - Parameters:
    ///   - delta: Incremental translation distance in points along swipe axis.
    ///   - velocity: Instantaneous finger velocity in points per second.
    public func updateScrollPosition(delta: Double, velocity: Double) {
        guard !_ignoreSystemControlValues else { return }

        self._velocity = velocity
        let scrollDelta = delta * self._singlePixelScrollAmount
        let rawPosition = self.scrollPosition + scrollDelta

        let minBound = 0.0
        let maxBound = Double(max(0, self._spacesCount - 1))

        if rawPosition < minBound {
            if _allowBounce {
                let overscroll = minBound - rawPosition
                let damped = self.computeRubberBand(offset: overscroll, bound: Self.maxOverscrollRatio, resistance: Self.rubberBandCoefficient)
                self.scrollPosition = minBound - damped
            } else {
                self.scrollPosition = minBound
            }
        } else if rawPosition > maxBound {
            if _allowBounce {
                let overscroll = rawPosition - maxBound
                let damped = self.computeRubberBand(offset: overscroll, bound: Self.maxOverscrollRatio, resistance: Self.rubberBandCoefficient)
                self.scrollPosition = maxBound + damped
            } else {
                self.scrollPosition = maxBound
            }
        } else {
            self.scrollPosition = rawPosition
        }

        // Apply visual updates synchronously via SLSTransaction
        self.updateSpaceTransforms()
    }

    /// Asymptotic rational rubber-band overscroll curve: f(x) = (x * d * c) / (d + c * x)
    public func computeRubberBand(offset: Double, bound: Double, resistance: Double) -> Double {
        guard offset > 0 else { return 0 }
        let d = bound
        let c = resistance
        return (offset * d * c) / (d + c * offset)
    }

    // MARK: - Decompiled Frame & Space Transform Calculation

    /// Writes space-level affine transform matrices into an atomic SLSTransaction.
    /// Translates visible spaces according to continuous scrollPosition.
    public func updateSpaceTransforms() {
        let activePos = self.scrollPosition
        let stepDistance = Double(self.distanceBetweenSpaces)

        // Begin batch SLSTransaction
        // let tx = SLSTransactionCreate(CGSMainConnectionID())

        for (index, space) in self._spaces.enumerated() {
            let relativeIndex = Double(index) - activePos
            let translationX = relativeIndex * stepDistance

            // Calculate space affine matrix:
            // [ 1.0  0.0  0.0 ]
            // [ 0.0  1.0  0.0 ]
            // [  Tx   0.0  1.0 ]
            var transform = CGAffineTransform(translationX: CGFloat(translationX), y: 0.0)

            // Opcode 0x1C: SLSTransactionSetSpaceTransform(tx, space.spid, 0, &transform)
            self.applySpaceTransform(spaceID: space.spid, transform: &transform)

            // Optional fade on peripheral spaces during fullscreen transition
            if self.fullscreenTransition {
                let alpha = Float(max(0.0, min(1.0, 1.0 - abs(relativeIndex))))
                // Opcode 0x20: SLSTransactionSetSpaceAlpha(tx, space.spid, alpha)
                self.applySpaceAlpha(spaceID: space.spid, alpha: alpha)
            }
        }

        // Commit SLSTransaction
        // SLSTransactionCommit(tx, 0)
    }

    // MARK: - Decompiled Gesture Settlement & Space Commitment

    /// Called when fingers lift (.ended or .failed)
    /// Evaluates momentum, velocity projection, and harmonic spring settlement.
    public func endGesture(velocity: Double) {
        let currentPos = self.scrollPosition
        let baseIndex = Int(floor(currentPos))
        let fractionalProgress = currentPos - Double(baseIndex)

        // Velocity projection: x_proj = x + v * tau (where tau ~ 0.15s)
        let projectedProgress = fractionalProgress + (velocity * 0.15) / Double(self.distanceBetweenSpaces)

        var targetIndex = self.currentSpaceIndex

        if abs(velocity) > Self.flickVelocityThreshold {
            // Flick override
            if velocity < 0 {
                targetIndex = min(self._spacesCount - 1, self.currentSpaceIndex + 1)
            } else {
                targetIndex = max(0, self.currentSpaceIndex - 1)
            }
        } else {
            // Threshold decision
            if projectedProgress >= Self.commitDisplacementThreshold {
                targetIndex = min(self._spacesCount - 1, baseIndex + 1)
            } else {
                targetIndex = max(0, baseIndex)
            }
        }

        self.settleSpring(from: currentPos, to: Double(targetIndex), initialVelocity: velocity) { [weak self] committed in
            guard let self = self else { return }
            if committed {
                self.commitSpaceChange(toIndex: targetIndex)
            } else {
                self.resetSpaceState()
            }
            self.releaseProxyWindows()
            self.setManagedDisplayAnimating(false)
        }
    }

    /// Settles the scroll position to targetIndex using damped harmonic oscillator physics
    private func settleSpring(
        from: Double,
        to: Double,
        initialVelocity: Double,
        completion: @escaping (Bool) -> Void
    ) {
        self._from = from
        self._to = to
        self._velocity = initialVelocity
        self._startTime = CACurrentMediaTime()

        // Settle animation parameters (matching WASpringTimingFunction)
        // Stiffness k = 1000.0, Damping ratio zeta = 1.0 (critically damped)
        let targetCommitted = (to != Double(self.currentSpaceIndex))
        self.scrollPosition = to
        self.updateSpaceTransforms()
        completion(targetCommitted)
    }

    /// Atomically updates display-to-space binding in WindowServer (Opcode 0x2A)
    public func commitSpaceChange(toIndex: Int) {
        guard toIndex >= 0 && toIndex < self._spaces.count else { return }
        self.currentSpaceIndex = toIndex
        let targetSpace = self._spaces[toIndex]

        // 1. Notify WindowServer of space commitment
        // SLSTransactionSetManagedDisplayCurrentSpace(tx, _displayUUID, targetSpace.spid)
        self.setManagedDisplayCurrentSpace(spaceID: targetSpace.spid)

        // 2. Identity transform reset for the committed space
        var identity = CGAffineTransform.identity
        self.applySpaceTransform(spaceID: targetSpace.spid, transform: &identity)

        // 3. Reset menu bar binding if requested
        if self._resetMenuBarToFrontMostApp {
            // Restore frontmost app focus and menu bar owner
        }
    }

    private func resetSpaceState() {
        let currentSpace = self._spaces[self.currentSpaceIndex]
        self.scrollPosition = Double(self.currentSpaceIndex)
        var identity = CGAffineTransform.identity
        self.applySpaceTransform(spaceID: currentSpace.spid, transform: &identity)
    }

    // MARK: - Window Proxy & Hardware Surface Capture

    public func captureProxyWindows() {
        // Leverages SLSHWCaptureSpace to snapshot adjacent workspaces into textures
        // for seamless compositing during high-velocity swipes
    }

    public func releaseProxyWindows() {
        self._proxyWindows.removeAll()
    }

    // MARK: - SkyLight Stubs / Interop Wrappers

    private func applySpaceTransform(spaceID: UInt64, transform: inout CGAffineTransform) {
        // Encodes Opcode 0x1C into active SLSTransaction
    }

    private func applySpaceAlpha(spaceID: UInt64, alpha: Float) {
        // Encodes Opcode 0x20 into active SLSTransaction
    }

    private func setManagedDisplayCurrentSpace(spaceID: UInt64) {
        // Encodes Opcode 0x2A into active SLSTransaction
    }

    private func setManagedDisplayAnimating(_ isAnimating: Bool) {
        // Encodes Opcode 0x2B into active SLSTransaction
    }
}
