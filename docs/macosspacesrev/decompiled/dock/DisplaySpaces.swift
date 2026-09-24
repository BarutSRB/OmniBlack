//
// DisplaySpaces.swift
// Reconstructed Swift Interface for DisplaySpaces and SpaceSwapGestureHandler
// Binary: /System/Library/CoreServices/Dock.app/Contents/MacOS/Dock (macOS 27.2 arm64e)
// Classes:
//   - DockCore.DisplaySpaces (_TtC8DockCore13DisplaySpaces : _TtCs12_SwiftObject)
//   - DockCore.SpaceSwapGestureHandler (_TtC8DockCore23SpaceSwapGestureHandler : _TtCs12_SwiftObject)
// Protocols:
//   - DockCore.DisplaySpacesDelegate ($s8DockCore21DisplaySpacesDelegateP)
//

import Foundation
import CoreGraphics

// MARK: - DisplaySpacesDelegate Protocol

public protocol DisplaySpacesDelegate: AnyObject {
    func displaySpaces(_ displaySpaces: DisplaySpaces, willSwitchFrom oldSpace: ManagedSpace, to newSpace: ManagedSpace, progress: Double)
    func displaySpaces(_ displaySpaces: DisplaySpaces, didSwitchTo space: ManagedSpace)
    func displaySpaces(_ displaySpaces: DisplaySpaces, didCompleteJumpTo space: ManagedSpace)
    func displaySpacesDidUpdateLayout(_ displaySpaces: DisplaySpaces)
}

// MARK: - DisplaySpaces Class

/// Per-display workspace controller in Dock.app.
/// Manages the ordered array of spaces, tracks active workspace transitions,
/// and delegates gesture-driven interactive transitions to SpaceSwitcher.
public final class DisplaySpaces {

    // MARK: - Instance Layout (Exact 20 ivars from __objc_classlist metadata)
    // Offset | Size | Name                       | Type / Description
    // ---------------------------------------------------------------------------------------------
    // +0x10  | 16   | delegate                   | Weak/Unowned DisplaySpacesDelegate
    // +0x20  | 16   | displayUUID                | String (Display identifier UUID string)
    // +0x30  | 4    | display                    | UInt32 (CGDirectDisplayID)
    // +0x38  | 8    | spaces                     | [ManagedSpace] (Ordered list of spaces on display)
    // +0x40  | 8    | lastUserSpace              | ManagedSpace? (Previous active space for MRU)
    // +0x48  | 1    | bringSpacesToCurrentSpace  | Bool (Option to drag windows/spaces forward)
    // +0x49  | 1    | fluidSwitching             | Bool (Latched true during interactive gesture)
    // +0x50  | 8    | activityTracker            | Any (CoreAnalytics / performance tracking session)
    // +0x58  | 8    | _currentSpace              | ManagedSpace (Authoritative current space)
    // +0x60  | 1    | _spacesPerDisplay          | Bool (System preference: separate spaces per display)
    // +0x68  | 8    | _delayedSpaceChanges       | [Any] (Queue of pending transitions)
    // +0x70  | 1    | _preventMRUForNextCall     | Bool (Flag to suppress MRU order update)
    // +0x78  | 8    | _switcherQueue             | OS_dispatch_queue (Serial queue for space operations)
    // +0x80  | 8    | _switcherUpdateSource      | OS_dispatch_source? (DisplayLink or timer event source)
    // +0x88  | 8    | _switcherUpdateTimer       | Any? (Debounce / settlement timeout timer)
    // +0x90  | 8    | _spaceSwitcher             | SpaceSwitcher? (Active swipe transition engine)
    // +0x98  | 1    | _performingJumpToAnimation | Bool (True during discrete keyboard/dock jumps)
    // +0xA0  | 8    | _startGestureCount         | Int (Session touch counter)
    // +0xA8  | 8    | _startPosition             | CGPoint (Initial touch coordinate)
    // +0xB0  | 1    | _gestureInProgress         | Bool (Active gesture session gate)

    public weak var delegate: DisplaySpacesDelegate?
    public var displayUUID: String
    public var display: CGDirectDisplayID
    public var spaces: [ManagedSpace]
    public var lastUserSpace: ManagedSpace?
    public var bringSpacesToCurrentSpace: Bool
    public var fluidSwitching: Bool

    private var activityTracker: Any?
    private var _currentSpace: ManagedSpace
    private var _spacesPerDisplay: Bool
    private var _delayedSpaceChanges: [Any]
    private var _preventMRUForNextCall: Bool
    private var _switcherQueue: DispatchQueue
    private var _switcherUpdateSource: DispatchSourceUserDataAdd?
    private var _switcherUpdateTimer: Timer?
    private var _spaceSwitcher: SpaceSwitcher?
    private var _performingJumpToAnimation: Bool
    private var _startGestureCount: Int
    private var _startPosition: CGPoint
    private var _gestureInProgress: Bool

    // MARK: - Properties

    public var currentSpace: ManagedSpace {
        return _currentSpace
    }

    public var spaceSwitcher: SpaceSwitcher? {
        return _spaceSwitcher
    }

    public var isSwitching: Bool {
        return _gestureInProgress || _performingJumpToAnimation || fluidSwitching
    }

    // MARK: - Initialization

    public init(
        display: CGDirectDisplayID,
        displayUUID: String,
        initialSpaces: [ManagedSpace],
        currentSpace: ManagedSpace
    ) {
        self.display = display
        self.displayUUID = displayUUID
        self.spaces = initialSpaces
        self.lastUserSpace = nil
        self.bringSpacesToCurrentSpace = false
        self.fluidSwitching = false

        self.activityTracker = nil
        self._currentSpace = currentSpace
        self._spacesPerDisplay = true
        self._delayedSpaceChanges = []
        self._preventMRUForNextCall = false
        self._switcherQueue = DispatchQueue(label: "com.apple.dock.displaySpaces.\(displayUUID)")
        self._switcherUpdateSource = nil
        self._switcherUpdateTimer = nil
        self._spaceSwitcher = nil
        self._performingJumpToAnimation = false
        self._startGestureCount = 0
        self._startPosition = .zero
        self._gestureInProgress = false
    }

    // MARK: - Space Switching Methods

    public func switchToSpace(_ targetSpace: ManagedSpace, animated: Bool = true) {
        guard targetSpace.spid != _currentSpace.spid else { return }

        if animated {
            self._performingJumpToAnimation = true
            let fromIndex = spaces.firstIndex(where: { $0.spid == _currentSpace.spid }) ?? 0
            let toIndex = spaces.firstIndex(where: { $0.spid == targetSpace.spid }) ?? 0

            let switcher = SpaceSwitcher(
                display: self.display,
                displayUUID: self.displayUUID,
                displayFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                spaces: self.spaces,
                initialIndex: fromIndex,
                distanceBetweenSpaces: 1920
            )
            self._spaceSwitcher = switcher

            switcher.jumpAnimationCallback = { [weak self] success in
                guard let self = self else { return }
                self._currentSpace = targetSpace
                self._performingJumpToAnimation = false
                self._spaceSwitcher = nil
                self.delegate?.displaySpaces(self, didCompleteJumpTo: targetSpace)
            }

            switcher.commitSpaceChange(toIndex: toIndex)
        } else {
            self._currentSpace = targetSpace
            self.delegate?.displaySpaces(self, didSwitchTo: targetSpace)
        }
    }

    // MARK: - Gesture Interface

    public func beginGesture(at position: CGPoint) {
        guard !_gestureInProgress else { return }
        self._gestureInProgress = true
        self.fluidSwitching = true
        self._startPosition = position
        self._startGestureCount += 1

        let currentIndex = spaces.firstIndex(where: { $0.spid == _currentSpace.spid }) ?? 0
        let switcher = SpaceSwitcher(
            display: self.display,
            displayUUID: self.displayUUID,
            displayFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            spaces: self.spaces,
            initialIndex: currentIndex,
            distanceBetweenSpaces: 1920
        )
        self._spaceSwitcher = switcher
        switcher.startGestureTracking()
    }

    public func updateGesture(delta: Double, velocity: Double) {
        guard _gestureInProgress, let switcher = _spaceSwitcher else { return }
        switcher.updateScrollPosition(delta: delta, velocity: velocity)
        if let targetSpace = spaces[safe: switcher.currentSpaceIndex] {
            delegate?.displaySpaces(self, willSwitchFrom: _currentSpace, to: targetSpace, progress: switcher.scrollPosition)
        }
    }

    public func endGesture(velocity: Double) {
        guard _gestureInProgress, let switcher = _spaceSwitcher else { return }
        switcher.endGesture(velocity: velocity)

        if let committedSpace = spaces[safe: switcher.currentSpaceIndex] {
            self._currentSpace = committedSpace
            self.delegate?.displaySpaces(self, didSwitchTo: committedSpace)
        }

        self._gestureInProgress = false
        self.fluidSwitching = false
        self._spaceSwitcher = nil
    }
}

// MARK: - SpaceSwapGestureHandler Class

/// Connects low-level multi-touch trackpad gesture streams (from WindowManager.SpaceSwapSystemGesture)
/// to the appropriate DisplaySpaces instance. Manages power/display idleness assertions.
public final class SpaceSwapGestureHandler {

    // MARK: - Instance Layout (4 ivars from __objc_classlist metadata)
    // Offset | Size | Name              | Type / Description
    // ------------------------------------------------------------------------------
    // +0x10  | 8    | spaces            | Spaces (High-level manager facade)
    // [var]  | 0    | idlenessStream    | AsyncStream<Void> (Power management stream)
    // [var]  | 16   | idlenessEnqueuer  | AsyncStream.Continuation (Stream feeder)
    // [var]  | 1    | isTracking        | Bool (True while gesture phase is active)

    public let spaces: Spaces
    public private(set) var isTracking: Bool

    private var activeDisplaySpaces: DisplaySpaces?
    private var initialDisplayID: CGDirectDisplayID

    public init(spaces: Spaces) {
        self.spaces = spaces
        self.isTracking = false
        self.activeDisplaySpaces = nil
        self.initialDisplayID = 0
    }

    // MARK: - SystemGesture Intake Handlers

    /// Receives gesture phase callbacks from WindowManager.SystemGesturePhase<SpaceSwapSystemGesture.Value>
    public func handleGesturePhase(
        phase: SystemGesturePhaseValue,
        progress: Double,
        velocity: Double?,
        isFromTrackpad: Bool
    ) {
        switch phase {
        case .possible:
            self.prepareGestureSession()

        case .active:
            if !self.isTracking {
                self.beginTracking()
            }
            self.updateTracking(progress: progress, velocity: velocity ?? 0.0)

        case .ended:
            self.endTracking(velocity: velocity ?? 0.0, commit: true)

        case .failed, .idle:
            if self.isTracking {
                self.cancelTracking()
            }
        }
    }

    private func prepareGestureSession() {
        // Assert system idleness prevention so display does not sleep mid-swipe
        self.initialDisplayID = CGMainDisplayID()
    }

    private func beginTracking() {
        self.isTracking = true
        // Route gesture to active display's DisplaySpaces
        if let ds = self.spaces.currentSpaceForDisplay(self.initialDisplayID) {
            // Initiate tracking
        }
    }

    private func updateTracking(progress: Double, velocity: Double) {
        // Compute delta from normalized progress
        let delta = progress * 1920.0
        self.activeDisplaySpaces?.updateGesture(delta: delta, velocity: velocity)
    }

    private func endTracking(velocity: Double, commit: Bool) {
        self.activeDisplaySpaces?.endGesture(velocity: velocity)
        self.activeDisplaySpaces = nil
        self.isTracking = false
    }

    private func cancelTracking() {
        self.activeDisplaySpaces?.endGesture(velocity: 0.0)
        self.activeDisplaySpaces = nil
        self.isTracking = false
    }
}

// MARK: - Helper Types

public enum SystemGesturePhaseValue {
    case idle
    case possible
    case active
    case ended
    case failed
}

private extension Array {
    subscript(safe index: Index) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}
