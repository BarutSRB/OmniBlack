import Foundation
import CoreGraphics
import OmniBridge

// MARK: - LayoutEvent

/// System or user events that trigger layout engine updates and atomic compositor commits.
public enum LayoutEvent: Sendable, Equatable {
    /// A new window has been registered or opened.
    case windowCreated(WindowInfo, target: WindowID? = nil, workspaceID: UInt64 = 0)
    /// A managed window has been closed or unmapped.
    case windowDestroyed(WindowID, workspaceID: UInt64 = 0)
    /// Focus shifted to a different window.
    case windowFocused(WindowID, workspaceID: UInt64 = 0)
    /// Two windows are swapped in the layout tree.
    case windowSwapped(WindowID, WindowID, workspaceID: UInt64 = 0)
    /// Spatial directional navigation or traversal command.
    case directionalMove(WindowID, Direction, workspaceID: UInt64 = 0)
    /// Move a window node in the tree hierarchy in a direction.
    case moveWindow(WindowID, Direction, workspaceID: UInt64 = 0)
    /// Group window into a tab with a target window.
    case groupIntoTab(WindowID, WindowID, workspaceID: UInt64 = 0)
    /// Group window into a tab in a direction.
    case groupInDirection(WindowID, Direction, workspaceID: UInt64 = 0)
    /// Ungroup window from its tab group.
    case ungroupTab(WindowID, workspaceID: UInt64 = 0)
    /// Cycle active tab in a tabbed group.
    case cycleTab(WindowID?, forward: Bool, workspaceID: UInt64 = 0)
    /// Split ratio resize delta applied to active container.
    case ratioAdjusted(WindowID, delta: CGFloat, workspaceID: UInt64 = 0)
    /// Swaps the first and second children of the parent container and inverts ratio.
    case swapSplit(WindowID, workspaceID: UInt64 = 0)
    /// Rotates the parent container's split orientation (clockwise or counter-clockwise).
    case rotateSplit(WindowID, clockwise: Bool = true, workspaceID: UInt64 = 0)
    /// Moves the window leaf to a primary branch at the root of the tree.
    case moveToRoot(WindowID, workspaceID: UInt64 = 0)
    /// Preselects the split direction for the next window insertion.
    case preselect(Direction, WindowID? = nil, workspaceID: UInt64 = 0)
    /// Display usable screen geometry changed.
    case screenParametersChanged(displayID: CGDirectDisplayID, newBounds: CGRect, workspaceID: UInt64 = 0)
    /// Full relayout explicitly requested.
    case relayoutRequested(workspaceID: UInt64 = 0)
}

// MARK: - DwindleLayoutEngine

/// High-performance multi-workspace Dwindle BSP layout engine and event coordinator.
public final class DwindleLayoutEngine: @unchecked Sendable {
    private let lock = NSLock()

    /// Per-workspace BSP layout trees.
    private var workspaceTrees: [UInt64: DwindleTree] = [:]

    /// Display bounds cache indexed by display ID.
    private var displayAreas: [CGDirectDisplayID: CGRect] = [:]

    /// Mapping of display ID to currently active workspace ID.
    private var displayActiveWorkspaces: [CGDirectDisplayID: UInt64] = [:]

    /// Floating window IDs excluded from tiling partitions (dialogs, palettes, preferences).
    private var floatingWindows: Set<WindowID> = []

    /// Current cached positions of windows for animation continuity.
    private var lastKnownFrames: [WindowID: CGRect] = [:]

    /// Physical window sizes for hardware downscaling calculations.
    private var physicalWindowSizes: [WindowID: CGSize] = [:]

    /// Records or updates the physical/natural backing size of a window.
    public func setPhysicalSize(windowID: WindowID, size: CGSize) {
        lock.lock()
        defer { lock.unlock() }
        physicalWindowSizes[windowID] = size
    }

    /// Queries the recorded physical backing size of a window.
    public func physicalSize(for windowID: WindowID) -> CGSize? {
        lock.lock()
        defer { lock.unlock() }
        return physicalWindowSizes[windowID]
    }

    /// Global layout configuration settings.
    public var settings: DwindleSettings {
        didSet {
            lock.lock()
            for tree in workspaceTrees.values {
                tree.settings = settings
            }
            lock.unlock()
        }
    }

    public init(settings: DwindleSettings = .default) {
        self.settings = settings
    }

    // MARK: - Workspace Tree Management

    /// Obtains the DwindleTree for the designated workspace, creating it if necessary.
    public func tree(for workspaceID: UInt64 = 0) -> DwindleTree {
        lock.lock()
        defer { lock.unlock() }
        if let existing = workspaceTrees[workspaceID] {
            return existing
        }
        let newTree = DwindleTree(settings: settings)
        workspaceTrees[workspaceID] = newTree
        return newTree
    }

    /// Removes and tears down a workspace tree.
    public func removeWorkspace(workspaceID: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        workspaceTrees.removeValue(forKey: workspaceID)
    }

    /// Sets the windowInset across all workspace trees.
    public func setWindowInset(_ inset: CGFloat) {
        var updated = settings
        updated.windowInset = max(0, inset)
        self.settings = updated
    }

    /// Convenience to update windowInset using BorderGeometry clearance.
    public func setWindowInset(rimWidth: CGFloat, backingScale: CGFloat) {
        let clearance = BorderGeometry.clearance(width: rimWidth, scale: backingScale)
        setWindowInset(clearance)
    }

    /// Configures the display bounds for a given display.
    public func setDisplayArea(_ area: CGRect, for displayID: CGDirectDisplayID = 0) {
        lock.lock()
        defer { lock.unlock() }
        displayAreas[displayID] = area
    }

    /// Associates an active workspace with a display.
    public func setActiveWorkspace(_ workspaceID: UInt64, for displayID: CGDirectDisplayID = 0) {
        lock.lock()
        defer { lock.unlock() }
        displayActiveWorkspaces[displayID] = workspaceID
    }

    // MARK: - Floating Exclusions

    /// Marks a window as floating (excluded from tiling layout).
    public func setFloating(windowID: WindowID, isFloating: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if isFloating {
            floatingWindows.insert(windowID)
        } else {
            floatingWindows.remove(windowID)
        }
    }

    /// Returns whether a window is currently floating.
    public func isFloating(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return floatingWindows.contains(windowID)
    }

    /// Determines if a window should be automatically excluded based on macOS window levels and roles.
    public func shouldExcludeWindow(_ window: WindowInfo) -> Bool {
        // Floating windows, utility panels (level > 0), system palettes, popups
        if window.level != 0 {
            return true
        }
        return false
    }

    // MARK: - Primary Tree Operations

    /// Inserts a window into the layout tree for a given workspace.
    @discardableResult
    public func insert(
        window: WindowInfo,
        target: WindowID? = nil,
        workspaceID: UInt64 = 0
    ) -> DwindleNode? {
        if shouldExcludeWindow(window) || isFloating(windowID: window.id) {
            setFloating(windowID: window.id, isFloating: true)
            return nil
        }
        let t = tree(for: workspaceID)
        let leaf = t.insert(window: window, target: target)
        lock.lock()
        lastKnownFrames[window.id] = window.bounds
        physicalWindowSizes[window.id] = window.bounds.size
        lock.unlock()
        return leaf
    }

    /// Removes a window from its workspace layout tree, promoting siblings and collapsing branches.
    @discardableResult
    public func remove(windowID: WindowID, workspaceID: UInt64? = nil) -> Bool {
        if isFloating(windowID: windowID) {
            setFloating(windowID: windowID, isFloating: false)
            lock.lock()
            lastKnownFrames.removeValue(forKey: windowID)
            physicalWindowSizes.removeValue(forKey: windowID)
            lock.unlock()
            return true
        }

        if let wid = workspaceID {
            let t = tree(for: wid)
            let result = t.remove(windowID: windowID)
            lock.lock()
            lastKnownFrames.removeValue(forKey: windowID)
            physicalWindowSizes.removeValue(forKey: windowID)
            lock.unlock()
            return result
        }

        // Search across all workspace trees
        lock.lock()
        let trees = Array(workspaceTrees.values)
        lock.unlock()

        for t in trees {
            if t.node(for: windowID) != nil {
                let res = t.remove(windowID: windowID)
                lock.lock()
                lastKnownFrames.removeValue(forKey: windowID)
                physicalWindowSizes.removeValue(forKey: windowID)
                lock.unlock()
                return res
            }
        }
        return false
    }

    /// Swaps two windows within a workspace.
    @discardableResult
    public func swap(
        windowA: WindowID,
        windowB: WindowID,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.swap(windowA: windowA, windowB: windowB)
    }

    /// Traverses spatially in the given direction from `windowID`.
    @discardableResult
    public func moveInDirection(
        windowID: WindowID,
        direction: Direction,
        workspaceID: UInt64 = 0
    ) -> WindowID? {
        let t = tree(for: workspaceID)
        return t.moveInDirection(windowID: windowID, direction: direction)
    }

    /// Adjusts the split ratio for the container enclosing `windowID`.
    @discardableResult
    public func adjustSplitRatio(
        windowID: WindowID,
        delta: CGFloat,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.adjustSplitRatio(windowID: windowID, delta: delta)
    }

    /// Sets the absolute split ratio for the container enclosing `windowID`.
    @discardableResult
    public func setSplitRatio(
        windowID: WindowID,
        ratio: CGFloat,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.setSplitRatio(windowID: windowID, ratio: ratio)
    }

    /// Swaps the first and second children of the container enclosing `windowID` and inverts the split ratio.
    @discardableResult
    public func swapSplit(
        windowID: WindowID,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.swapSplit(windowID: windowID)
    }

    /// Rotates the split orientation of the container enclosing `windowID` (horizontal <-> vertical).
    @discardableResult
    public func rotateSplit(
        windowID: WindowID,
        clockwise: Bool = true,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.rotateSplit(windowID: windowID, clockwise: clockwise)
    }

    /// Moves the window leaf to a primary branch at the root of the tree.
    @discardableResult
    public func moveToRoot(
        windowID: WindowID,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.moveToRoot(windowID: windowID)
    }

    /// Preselects the split direction for the next window insertion.
    public func preselect(
        direction: Direction,
        windowID: WindowID? = nil,
        workspaceID: UInt64 = 0
    ) {
        let t = tree(for: workspaceID)
        t.preselect(direction: direction, windowID: windowID)
    }

    /// Queries the preselected direction.
    public func preselection(
        for windowID: WindowID? = nil,
        workspaceID: UInt64 = 0
    ) -> Direction? {
        let t = tree(for: workspaceID)
        return t.preselection(for: windowID)
    }

    /// Clears any active preselected split direction.
    public func clearPreselection(
        windowID: WindowID? = nil,
        workspaceID: UInt64 = 0
    ) {
        let t = tree(for: workspaceID)
        t.clearPreselection(windowID: windowID)
    }

    // MARK: - Tabbed Window Containers & Window Manipulation

    @discardableResult
    public func groupIntoTab(
        windowID: WindowID,
        targetID: WindowID,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.groupIntoTab(windowID: windowID, targetID: targetID)
    }

    @discardableResult
    public func groupInDirection(
        windowID: WindowID,
        direction: Direction,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.groupInDirection(windowID: windowID, direction: direction)
    }

    @discardableResult
    public func ungroup(
        windowID: WindowID,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.ungroup(windowID: windowID)
    }

    @discardableResult
    public func cycleTab(
        windowID: WindowID? = nil,
        forward: Bool = true,
        workspaceID: UInt64 = 0
    ) -> WindowID? {
        let t = tree(for: workspaceID)
        return t.cycleTab(windowID: windowID, forward: forward)
    }

    @discardableResult
    public func selectTab(
        windowID: WindowID,
        index: Int,
        workspaceID: UInt64 = 0
    ) -> WindowID? {
        let t = tree(for: workspaceID)
        return t.selectTab(windowID: windowID, index: index)
    }

    @discardableResult
    public func selectTab(
        windowID: WindowID,
        targetWindowID: WindowID,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.selectTab(windowID: windowID, targetWindowID: targetWindowID)
    }

    @discardableResult
    public func moveWindowInDirection(
        windowID: WindowID,
        direction: Direction,
        workspaceID: UInt64 = 0
    ) -> Bool {
        let t = tree(for: workspaceID)
        return t.moveWindowInDirection(windowID: windowID, direction: direction)
    }

    // MARK: - Layout Calculation

    /// Solves the layout for the specified workspace and tiling area bounds.
    public func solve(
        workspaceID: UInt64 = 0,
        tilingArea: CGRect
    ) -> [WindowID: CGRect] {
        let t = tree(for: workspaceID)
        return t.solve(in: tilingArea)
    }

    // MARK: - Compositor Integration

    /// Applies solved layout frames into spring physics animations without requiring a WindowServer transaction context.
    @discardableResult
    public func applyLayout(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0,
        tilingArea: CGRect,
        physicsEngine: HyprlandPhysicsEngine,
        animated: Bool = true
    ) -> [WindowID: CGRect] {
        let solved = solve(workspaceID: workspaceID, tilingArea: tilingArea)

        lock.lock()
        let previousFrames = lastKnownFrames
        for (wid, rect) in solved {
            lastKnownFrames[wid] = rect
        }
        lock.unlock()

        if animated {
            for (wid, targetRect) in solved {
                let current = previousFrames[wid] ?? targetRect
                physicsEngine.animateWindow(wid: wid, from: current, to: targetRect)
            }
        }

        return solved
    }

    /// Applies solved layout frames into an atomic WindowServer transaction.
    /// Handles tabbed window visibility atomically: active tab is raised, inactive tabs are ordered below/suppressed.
    /// - Parameters:
    ///   - workspaceID: Target workspace.
    ///   - displayID: Physical or virtual display identifier.
    ///   - tilingArea: Usable display screen rectangle.
    ///   - transaction: Active non-copyable WindowTransactionContext.
    ///   - physicsEngine: Optional Hyprland spring physics engine for animated interpolation.
    ///   - animated: If true and physicsEngine is provided, windows are retargeted via spring physics.
    /// - Returns: The dictionary of solved window frames.
    @discardableResult
    public func applyLayout(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0,
        tilingArea: CGRect,
        transaction: inout WindowTransactionContext,
        physicsEngine: HyprlandPhysicsEngine? = nil,
        animated: Bool = false
    ) -> [WindowID: CGRect] {
        let solved = solve(workspaceID: workspaceID, tilingArea: tilingArea)

        lock.lock()
        let previousFrames = lastKnownFrames
        for (wid, rect) in solved {
            lastKnownFrames[wid] = rect
        }
        lock.unlock()

        let currentTree = tree(for: workspaceID)
        let leaves = currentTree.root?.collectLeaves() ?? []

        lock.lock()
        let physSizes = physicalWindowSizes
        lock.unlock()

        for leaf in leaves {
            if leaf.isTabbed {
                let activeID = leaf.windowID
                for tw in leaf.tabbedWindows {
                    let targetRect = solved[tw.id] ?? leaf.rect
                    let physSize = physSizes[tw.id] ?? tw.bounds.size
                    if tw.id == activeID {
                        if animated, let physics = physicsEngine {
                            let current = previousFrames[tw.id] ?? targetRect
                            physics.animateWindow(wid: tw.id, from: current, to: targetRect)
                        } else {
                            transaction.setTile(wid: tw.id, targetBounds: targetRect, physicalSize: physSize)
                        }
                        transaction.setAlpha(wid: tw.id, alpha: 1.0)
                        transaction.order(wid: tw.id, mode: .above, relativeTo: 0)
                    } else {
                        transaction.setTile(wid: tw.id, targetBounds: targetRect, physicalSize: physSize)
                        transaction.setAlpha(wid: tw.id, alpha: 0.0)
                        if let activeWid = activeID {
                            transaction.order(wid: tw.id, mode: .below, relativeTo: activeWid)
                        }
                    }
                }
            } else if let wid = leaf.windowID, let targetRect = solved[wid] {
                let physSize = physSizes[wid] ?? leaf.windowInfo?.bounds.size ?? targetRect.size
                if animated, let physics = physicsEngine {
                    let current = previousFrames[wid] ?? targetRect
                    physics.animateWindow(wid: wid, from: current, to: targetRect)
                } else {
                    transaction.setTile(wid: wid, targetBounds: targetRect, physicalSize: physSize)
                }
                transaction.setAlpha(wid: wid, alpha: 1.0)
            }
        }

        return solved
    }

    /// Convenience overload resolving display usable area automatically.
    @discardableResult
    public func applyLayout(
        workspaceID: UInt64 = 0,
        displayID: CGDirectDisplayID = 0,
        transaction: inout WindowTransactionContext
    ) -> [WindowID: CGRect] {
        lock.lock()
        let area = displayAreas[displayID] ?? displayAreas.values.first ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lock.unlock()

        return applyLayout(
            workspaceID: workspaceID,
            displayID: displayID,
            tilingArea: area,
            transaction: &transaction,
            physicsEngine: nil,
            animated: false
        )
    }

    // MARK: - Event Dispatch & Processing

    /// Dispatches an incoming layout event, updating the layout tree and optionally committing transactions.
    @discardableResult
    public func dispatch(
        event: LayoutEvent,
        tilingArea: CGRect? = nil,
        connection: WindowServerConnection? = nil,
        physicsEngine: HyprlandPhysicsEngine? = nil,
        animated: Bool = false
    ) throws -> [WindowID: CGRect]? {
        let targetWorkspace: UInt64

        switch event {
        case let .windowCreated(window, target, ws):
            targetWorkspace = ws
            insert(window: window, target: target, workspaceID: ws)

        case let .windowDestroyed(wid, ws):
            targetWorkspace = ws
            remove(windowID: wid, workspaceID: ws)

        case let .windowFocused(wid, ws):
            targetWorkspace = ws
            tree(for: ws).focusedWindowID = wid

        case let .windowSwapped(wA, wB, ws):
            targetWorkspace = ws
            swap(windowA: wA, windowB: wB, workspaceID: ws)

        case let .directionalMove(wid, dir, ws):
            targetWorkspace = ws
            moveInDirection(windowID: wid, direction: dir, workspaceID: ws)

        case let .moveWindow(wid, dir, ws):
            targetWorkspace = ws
            moveWindowInDirection(windowID: wid, direction: dir, workspaceID: ws)

        case let .groupIntoTab(wA, wB, ws):
            targetWorkspace = ws
            groupIntoTab(windowID: wA, targetID: wB, workspaceID: ws)

        case let .groupInDirection(wid, dir, ws):
            targetWorkspace = ws
            groupInDirection(windowID: wid, direction: dir, workspaceID: ws)

        case let .ungroupTab(wid, ws):
            targetWorkspace = ws
            ungroup(windowID: wid, workspaceID: ws)

        case let .cycleTab(wid, fwd, ws):
            targetWorkspace = ws
            cycleTab(windowID: wid, forward: fwd, workspaceID: ws)

        case let .ratioAdjusted(wid, delta, ws):
            targetWorkspace = ws
            adjustSplitRatio(windowID: wid, delta: delta, workspaceID: ws)

        case let .swapSplit(wid, ws):
            targetWorkspace = ws
            swapSplit(windowID: wid, workspaceID: ws)

        case let .rotateSplit(wid, cw, ws):
            targetWorkspace = ws
            rotateSplit(windowID: wid, clockwise: cw, workspaceID: ws)

        case let .moveToRoot(wid, ws):
            targetWorkspace = ws
            moveToRoot(windowID: wid, workspaceID: ws)

        case let .preselect(dir, wid, ws):
            targetWorkspace = ws
            preselect(direction: dir, windowID: wid, workspaceID: ws)

        case let .screenParametersChanged(did, bounds, ws):
            targetWorkspace = ws
            setDisplayArea(bounds, for: did)

        case let .relayoutRequested(ws):
            targetWorkspace = ws
        }

        // Resolve display area dynamically
        let area: CGRect
        if let explicit = tilingArea {
            area = explicit
        } else {
            lock.lock()
            if let activeDid = displayActiveWorkspaces.first(where: { $0.value == targetWorkspace })?.key,
               let mappedArea = displayAreas[activeDid] {
                area = mappedArea
            } else if let firstArea = displayAreas[0] ?? displayAreas.values.first {
                area = firstArea
            } else {
                area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
            }
            lock.unlock()
        }

        let did: CGDirectDisplayID
        lock.lock()
        did = displayActiveWorkspaces.first(where: { $0.value == targetWorkspace })?.key ?? 0
        lock.unlock()

        if let conn = connection {
            return try conn.withTransaction(synchronous: false) { [self] context in
                self.applyLayout(
                    workspaceID: targetWorkspace,
                    displayID: did,
                    tilingArea: area,
                    transaction: &context,
                    physicsEngine: physicsEngine,
                    animated: animated
                )
            }
        } else {
            return solve(workspaceID: targetWorkspace, tilingArea: area)
        }
    }
}
