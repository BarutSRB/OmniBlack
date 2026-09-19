import Foundation
import CoreGraphics

// =============================================================================
// MARK: - Overview Window Item
// =============================================================================

/// Represents a managed window participating in the Mission Control overview grid.
public struct OverviewWindowItem: Sendable, Equatable {
    public let windowID: UInt32
    public let closedFrame: CGRect
    public var openFrame: CGRect
    public let title: String
    public let appName: String

    public init(
        windowID: UInt32,
        closedFrame: CGRect,
        openFrame: CGRect = .zero,
        title: String = "",
        appName: String = ""
    ) {
        self.windowID = windowID
        self.closedFrame = closedFrame
        self.openFrame = openFrame
        self.title = title
        self.appName = appName
    }

    /// Interpolates linearly between closed (p = 0.0) and open (p = 1.0) frames.
    public func interpolatedFrame(progress: Double) -> CGRect {
        let p = CGFloat(progress)
        let x = closedFrame.origin.x + p * (openFrame.origin.x - closedFrame.origin.x)
        let y = closedFrame.origin.y + p * (openFrame.origin.y - closedFrame.origin.y)
        let w = closedFrame.size.width + p * (openFrame.size.width - closedFrame.size.width)
        let h = closedFrame.size.height + p * (openFrame.size.height - closedFrame.size.height)
        return CGRect(x: x, y: y, width: max(1.0, w), height: max(1.0, h))
    }
}

// =============================================================================
// MARK: - Overview Types & Enums
// =============================================================================

/// Direction alias for keyboard spatial navigation across overview grid tiles.
public typealias MoveDirection = Direction

/// Result of hit-testing a Quartz display coordinate point against overview elements.
public enum OverviewHitResult: Sendable, Equatable {
    case window(CGWindowID)
    case spacesBar
    case background
}

public typealias OverviewHitTestResult = OverviewHitResult

// =============================================================================
// MARK: - OverviewLayoutEngine
// =============================================================================

/// Computes optimal unoccluded spatial grid layouts for macOS Mission Control,
/// preserving native window aspect ratios, enforcing Spaces Bar clearance,
/// and driving dual-rate spring dynamics matching Apple's reverse-engineered specifications.
public final class OverviewLayoutEngine: @unchecked Sendable {
    private let lock = NSLock()

    // --- Configuration ---
    public let spacesBarHeight: CGFloat
    public let gridMargin: CGFloat
    public let cellSpacing: CGFloat
    public let maxSingleWindowScale: CGFloat

    // --- State ---
    private var windows: [UInt32: OverviewWindowItem] = [:]
    private var windowOrder: [UInt32] = []
    public private(set) var displayBounds: CGRect
    public let stateMachine: MissionControlStateMachine
    public private(set) var selectedWindowID: CGWindowID?
    public var onWillOpen: (@Sendable () -> Void)?

    // Spaces Bar independent rapid exit spring (T_response = 0.125s)
    private var spacesBarExitSpring: MissionControlSpring?
    private var spacesBarExitElapsed: Double = 0.0
    public private(set) var spacesBarProgress: Double = 0.0

    public init(
        displayBounds: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1080),
        spacesBarHeight: CGFloat = 80.0,
        gridMargin: CGFloat = 40.0,
        cellSpacing: CGFloat = 24.0,
        maxSingleWindowScale: CGFloat = 0.80
    ) {
        self.displayBounds = displayBounds
        self.spacesBarHeight = spacesBarHeight
        self.gridMargin = gridMargin
        self.cellSpacing = cellSpacing
        self.maxSingleWindowScale = maxSingleWindowScale
        self.stateMachine = MissionControlStateMachine()
    }

    // MARK: - Window Management & Grid Layout

    /// Updates the display bounds for overview calculation.
    public func setDisplayBounds(_ bounds: CGRect) {
        lock.lock()
        defer { lock.unlock() }
        self.displayBounds = bounds
        recalculateGridLocked()
    }

    /// Registers or updates a window with its desktop closed resting frame.
    public func registerWindow(
        windowID: UInt32,
        closedFrame: CGRect,
        title: String = "",
        appName: String = ""
    ) {
        lock.lock()
        defer { lock.unlock() }

        if windows[windowID] == nil {
            windowOrder.append(windowID)
            if selectedWindowID == nil {
                selectedWindowID = windowID
            }
        }
        windows[windowID] = OverviewWindowItem(
            windowID: windowID,
            closedFrame: closedFrame,
            openFrame: .zero,
            title: title,
            appName: appName
        )
        recalculateGridLocked()
    }

    /// Removes a window from overview management.
    public func unregisterWindow(windowID: UInt32) {
        lock.lock()
        defer { lock.unlock() }
        windows.removeValue(forKey: windowID)
        windowOrder.removeAll { $0 == windowID }
        if selectedWindowID == windowID {
            selectedWindowID = windowOrder.first
        }
        recalculateGridLocked()
    }

    /// Clears all registered windows.
    public func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        windows.removeAll()
        windowOrder.removeAll()
        selectedWindowID = nil
    }

    /// Returns the registered closed resting frame for a window.
    public func closedFrame(for windowID: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]?.closedFrame
    }

    /// Returns all registered window IDs in their layout order.
    public func allWindowIDs() -> [UInt32] {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder
    }

    /// Returns the solved open frame for a registered window.
    public func openFrame(for windowID: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]?.openFrame
    }

    /// Returns the current interpolated frame for a registered window.
    public func currentFrame(for windowID: UInt32) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]?.interpolatedFrame(progress: stateMachine.currentProgress)
    }

    /// Computes the active Spaces Bar frame based on its independent progress.
    public var spacesBarFrame: CGRect {
        lock.lock()
        defer { lock.unlock() }
        let currentH = spacesBarHeight * CGFloat(spacesBarProgress)
        return CGRect(
            x: displayBounds.origin.x,
            y: displayBounds.origin.y,
            width: displayBounds.size.width,
            height: max(0.0, currentH)
        )
    }

    // MARK: - Grid Calculation Algorithm

    /// Solves optimal row/column distribution and places windows preserving aspect ratio.
    private func recalculateGridLocked() {
        let count = windowOrder.count
        guard count > 0 else { return }

        // Usable area excludes top Spaces Bar and margins
        let usableOriginX = displayBounds.origin.x + gridMargin
        let usableOriginY = displayBounds.origin.y + spacesBarHeight + gridMargin
        let usableWidth = max(100.0, displayBounds.size.width - (2.0 * gridMargin))
        let usableHeight = max(100.0, displayBounds.size.height - spacesBarHeight - (2.0 * gridMargin))

        if count == 1 {
            let wid = windowOrder[0]
            guard var item = windows[wid] else { return }
            let aspect = item.closedFrame.size.width / max(1.0, item.closedFrame.size.height)
            let maxW = usableWidth * maxSingleWindowScale
            let maxH = usableHeight * maxSingleWindowScale

            var targetW = maxW
            var targetH = targetW / aspect
            if targetH > maxH {
                targetH = maxH
                targetW = targetH * aspect
            }

            let originX = usableOriginX + (usableWidth - targetW) / 2.0
            let originY = usableOriginY + (usableHeight - targetH) / 2.0
            item.openFrame = CGRect(x: originX, y: originY, width: targetW, height: targetH)
            windows[wid] = item
            return
        }

        // Determine optimal rows and columns
        let cols: Int
        let rows: Int
        switch count {
        case 2:
            cols = 2; rows = 1
        case 3:
            cols = 3; rows = 1
        case 4:
            cols = 2; rows = 2
        case 5, 6:
            cols = 3; rows = 2
        case 7, 8:
            cols = 4; rows = 2
        case 9:
            cols = 3; rows = 3
        case 10...12:
            cols = 4; rows = 3
        case 13...16:
            cols = 4; rows = 4
        default:
            cols = Int(ceil(sqrt(Double(count))))
            rows = Int(ceil(Double(count) / Double(cols)))
        }

        let effectiveCellSpacing: CGFloat
        if cols <= 4 {
            effectiveCellSpacing = cellSpacing
        } else {
            effectiveCellSpacing = max(8.0, cellSpacing * 4.0 / CGFloat(cols))
        }

        let totalColGaps = effectiveCellSpacing * CGFloat(max(0, cols - 1))
        let totalRowGaps = effectiveCellSpacing * CGFloat(max(0, rows - 1))
        let cellW = max(10.0, (usableWidth - totalColGaps) / CGFloat(cols))
        let cellH = max(10.0, (usableHeight - totalRowGaps) / CGFloat(rows))

        for (index, wid) in windowOrder.enumerated() {
            guard var item = windows[wid] else { continue }
            let r = index / cols
            let c = index % cols

            // If last row has fewer items, center them horizontally
            let itemsInThisRow: Int
            if r == rows - 1 && (count % cols != 0) {
                itemsInThisRow = count % cols
            } else {
                itemsInThisRow = cols
            }

            let rowWidth = CGFloat(itemsInThisRow) * cellW + CGFloat(max(0, itemsInThisRow - 1)) * effectiveCellSpacing
            let rowStartX = usableOriginX + (usableWidth - rowWidth) / 2.0

            let cellOriginX = rowStartX + CGFloat(c) * (cellW + effectiveCellSpacing)
            let cellOriginY = usableOriginY + CGFloat(r) * (cellH + effectiveCellSpacing)
            let cellRect = CGRect(x: cellOriginX, y: cellOriginY, width: cellW, height: cellH)

            // Aspect-fit window inside cellRect
            let aspect = item.closedFrame.size.width / max(1.0, item.closedFrame.size.height)
            var fitW = cellW
            var fitH = fitW / aspect
            if fitH > cellH {
                fitH = cellH
                fitW = fitH * aspect
            }

            // Center within cell
            let fitX = cellRect.origin.x + (cellRect.size.width - fitW) / 2.0
            let fitY = cellRect.origin.y + (cellRect.size.height - fitH) / 2.0

            item.openFrame = CGRect(x: fitX, y: fitY, width: fitW, height: fitH)
            windows[wid] = item
        }
    }

    // MARK: - State Machine Control & Gestures

    /// Toggles Mission Control overview state.
    public func toggleOverview(slowMotion: Bool = false) {
        lock.lock()
        let willClose = stateMachine.currentProgress >= 0.5
        lock.unlock()

        if !willClose {
            onWillOpen?()
        }

        lock.lock()
        defer { lock.unlock() }
        let isClosingNow = stateMachine.currentProgress >= 0.5
        stateMachine.triggerShortcut(slowMotion: slowMotion)

        if isClosingNow {
            // Initiate rapid Spaces Bar collapse (T_response = 0.125s)
            startSpacesBarExitSpringLocked()
        } else {
            spacesBarExitSpring = nil
            spacesBarProgress = stateMachine.currentProgress
        }
    }

    /// Opens Mission Control overview non-interactively.
    public func openOverview(slowMotion: Bool = false) {
        lock.lock()
        let willOpen = (stateMachine.state != .idleOpen)
        spacesBarExitSpring = nil
        lock.unlock()

        if willOpen {
            onWillOpen?()
        }

        lock.lock()
        defer { lock.unlock() }
        if stateMachine.state == .idleOpen { return }
        stateMachine.triggerShortcut(slowMotion: slowMotion)
    }

    /// Closes Mission Control overview non-interactively.
    public func closeOverview(slowMotion: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        if stateMachine.state == .idleClosed { return }
        stateMachine.triggerShortcut(slowMotion: slowMotion)
        startSpacesBarExitSpringLocked()
    }

    /// Multi-touch trackpad swipe began.
    public func gestureBegan() {
        lock.lock()
        let isAlreadyActive = stateMachine.isOverviewActive
        lock.unlock()

        if !isAlreadyActive {
            onWillOpen?()
        }

        lock.lock()
        defer { lock.unlock() }
        spacesBarExitSpring = nil
        stateMachine.gestureBegan()
    }

    /// Multi-touch trackpad swipe changed.
    public func gestureChanged(deltaY: Double, velocityY: Double) {
        lock.lock()
        defer { lock.unlock() }
        stateMachine.gestureChanged(deltaY: deltaY, velocityY: velocityY)
        spacesBarProgress = stateMachine.currentProgress
    }

    /// Multi-touch trackpad swipe ended.
    public func gestureEnded(releaseVelocityY: Double) {
        lock.lock()
        defer { lock.unlock() }
        let prevProgress = stateMachine.currentProgress
        stateMachine.gestureEnded(releaseVelocityY: releaseVelocityY)

        // If transitioning toward close, trigger the rapid exit spring for Spaces Bar
        if case .springAnimatingToClose = stateMachine.state {
            startSpacesBarExitSpringLocked(initialProgress: prevProgress)
        }
    }

    /// Multi-touch trackpad swipe cancelled.
    public func gestureCancelled() {
        lock.lock()
        defer { lock.unlock() }
        stateMachine.gestureCancelled()
        startSpacesBarExitSpringLocked()
    }

    private func startSpacesBarExitSpringLocked(initialProgress: Double? = nil) {
        let p0 = initialProgress ?? spacesBarProgress
        spacesBarExitElapsed = 0.0
        spacesBarExitSpring = MissionControlSpring(
            response: MissionControlConstants.spacesBarExitSpringResponse, // 0.125s
            dampingRatio: 1.0,
            initialVelocity: 0.0,
            startValue: p0,
            targetValue: 0.0
        )
    }

    // MARK: - Frame Advance Stepper

    /// Advances the animation by dt seconds (e.g. 1/120s) and returns current window frames.
    public func step(dt: Double) -> (frames: [UInt32: CGRect], spacesBarFrame: CGRect, isSettled: Bool) {
        lock.lock()
        defer { lock.unlock() }

        stateMachine.update(deltaTime: dt)

        // Handle independent rapid Spaces Bar exit spring
        if let sbSpring = spacesBarExitSpring {
            spacesBarExitElapsed += dt
            let eval = sbSpring.evaluate(at: spacesBarExitElapsed)
            spacesBarProgress = max(0.0, eval.position)
            if eval.position <= MissionControlConstants.scalarEpsilon {
                spacesBarProgress = 0.0
                spacesBarExitSpring = nil
            }
        } else {
            // Track main progress directly when opening or tracking
            spacesBarProgress = stateMachine.currentProgress
        }

        let p = stateMachine.currentProgress
        var currentFrames: [UInt32: CGRect] = [:]
        for (wid, item) in windows {
            currentFrames[wid] = item.interpolatedFrame(progress: p)
        }

        let isSettled = (stateMachine.state == .idleOpen || stateMachine.state == .idleClosed) &&
                        (spacesBarExitSpring == nil)

        let sbFrame = CGRect(
            x: displayBounds.origin.x,
            y: displayBounds.origin.y,
            width: displayBounds.size.width,
            height: max(0.0, spacesBarHeight * CGFloat(spacesBarProgress))
        )

        return (frames: currentFrames, spacesBarFrame: sbFrame, isSettled: isSettled)
    }

    /// Whether overview is actively displayed or animating.
    public var isOverviewActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        switch stateMachine.state {
        case .idleClosed:
            return false
        case .idleOpen, .springAnimatingToOpen:
            return true
        case .springAnimatingToClose:
            return stateMachine.currentProgress > 0.001
        case .gestureTracking, .rubberBanding, .interrupted:
            return true
        }
    }

    /// Current normalized overview progress [0.0, 1.0].
    public var currentProgress: Double {
        lock.lock()
        defer { lock.unlock() }
        return stateMachine.currentProgress
    }

    // MARK: - Interactive Selection, Hit-Testing & Queries

    /// Updates the currently selected window identifier.
    public func setSelectedWindowID(_ wid: CGWindowID?) {
        lock.lock()
        defer { lock.unlock() }
        selectedWindowID = wid
    }

    /// Performs hit-testing against overview elements in Quartz display coordinates (top-left origin).
    public func hitTest(at point: CGPoint) -> OverviewHitResult {
        lock.lock()
        defer { lock.unlock() }

        // 1. Check Spaces Bar region
        let currentH = spacesBarHeight * CGFloat(spacesBarProgress)
        let spacesRect = CGRect(
            x: displayBounds.origin.x,
            y: displayBounds.origin.y,
            width: displayBounds.size.width,
            height: max(0.0, currentH)
        )
        if currentH > 0.0 && spacesRect.contains(point) {
            return .spacesBar
        }

        // 2. Check window frames in reverse order (frontmost z-order first)
        let p = stateMachine.currentProgress
        for wid in windowOrder.reversed() {
            guard let item = windows[wid] else { continue }
            let frame = item.interpolatedFrame(progress: p)
            if frame.contains(point) {
                return .window(wid)
            }
        }

        return .background
    }

    /// Selects and returns the window at the specified Quartz point, updating `selectedWindowID`.
    @discardableResult
    public func selectWindow(at point: CGPoint) -> CGWindowID? {
        lock.lock()
        defer { lock.unlock() }

        let p = stateMachine.currentProgress
        for wid in windowOrder.reversed() {
            guard let item = windows[wid] else { continue }
            let frame = item.interpolatedFrame(progress: p)
            if frame.contains(point) {
                selectedWindowID = wid
                return wid
            }
        }
        return nil
    }

    /// Returns the window ID in the specified spatial direction from `currentWID`.
    public func windowInDirection(from currentWID: CGWindowID, direction: Direction, wrap: Bool = false) -> CGWindowID? {
        lock.lock()
        defer { lock.unlock() }
        return windowInDirectionLocked(from: currentWID, direction: direction, wrap: wrap)
    }

    private func windowInDirectionLocked(from currentWID: CGWindowID, direction: Direction, wrap: Bool = false) -> CGWindowID? {
        let count = windowOrder.count
        guard count > 1, let currentIndex = windowOrder.firstIndex(of: currentWID) else {
            return nil
        }

        let cols: Int
        let rows: Int
        switch count {
        case 2: cols = 2; rows = 1
        case 3: cols = 3; rows = 1
        case 4: cols = 2; rows = 2
        case 5, 6: cols = 3; rows = 2
        case 7, 8: cols = 4; rows = 2
        case 9: cols = 3; rows = 3
        case 10...12: cols = 4; rows = 3
        case 13...16: cols = 4; rows = 4
        default:
            cols = Int(ceil(sqrt(Double(count))))
            rows = Int(ceil(Double(count) / Double(cols)))
        }

        let r = currentIndex / cols
        let c = currentIndex % cols

        let itemsInThisRow: Int
        if r == rows - 1 && (count % cols != 0) {
            itemsInThisRow = count % cols
        } else {
            itemsInThisRow = cols
        }

        var targetIndex: Int?

        switch direction {
        case .left:
            if c > 0 {
                targetIndex = currentIndex - 1
            } else if wrap {
                targetIndex = r * cols + (itemsInThisRow - 1)
            }
        case .right:
            if c < itemsInThisRow - 1 && (currentIndex + 1) < count {
                targetIndex = currentIndex + 1
            } else if wrap {
                targetIndex = r * cols
            }
        case .up:
            if r > 0 {
                let target = (r - 1) * cols + c
                targetIndex = min(count - 1, target)
            } else if wrap {
                let targetBottom = (rows - 1) * cols + c
                targetIndex = min(count - 1, targetBottom)
            }
        case .down:
            if r < rows - 1 {
                let target = (r + 1) * cols + c
                targetIndex = min(count - 1, target)
            } else if wrap {
                targetIndex = c
            }
        }

        guard let idx = targetIndex, idx >= 0, idx < count else { return nil }
        return windowOrder[idx]
    }

    /// Moves the active selection in the specified spatial direction, updating `selectedWindowID`.
    @discardableResult
    public func navigateSelection(direction: MoveDirection, wrap: Bool = false) -> CGWindowID? {
        lock.lock()
        defer { lock.unlock() }
        guard !windowOrder.isEmpty else { return nil }
        guard let current = selectedWindowID ?? windowOrder.first else { return nil }

        if let next = windowInDirectionLocked(from: current, direction: direction, wrap: wrap) {
            selectedWindowID = next
            return next
        }
        return nil
    }

    /// Returns the OverviewWindowItem for a registered window if present.
    public func windowItem(for windowID: UInt32) -> OverviewWindowItem? {
        lock.lock()
        defer { lock.unlock() }
        return windows[windowID]
    }

    /// Returns all registered window items in layout order.
    public var allWindows: [OverviewWindowItem] {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder.compactMap { windows[$0] }
    }

    /// Returns the total count of registered windows.
    public var windowCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder.count
    }

    /// Returns all registered window IDs in layout order.
    public var registeredWindowIDs: [CGWindowID] {
        lock.lock()
        defer { lock.unlock() }
        return windowOrder
    }

    /// Returns all registered window IDs in layout order (compatibility alias).
    public var orderedWindowIDs: [CGWindowID] {
        registeredWindowIDs
    }

    /// Bulk populates the overview grid from an array of managed windows within the specified container rectangle.
    public func populate(windows managedList: [ManagedWindow], in containerRect: CGRect) {
        lock.lock()
        defer { lock.unlock() }

        self.displayBounds = containerRect
        self.windows.removeAll()
        self.windowOrder.removeAll()

        for w in managedList where w.decision.isManageable {
            let wid = w.id
            self.windowOrder.append(wid)
            self.windows[wid] = OverviewWindowItem(
                windowID: wid,
                closedFrame: w.info.bounds,
                openFrame: .zero,
                title: w.info.title ?? "",
                appName: w.ownerName
            )
        }

        self.selectedWindowID = self.windowOrder.first
        recalculateGridLocked()
    }
}
