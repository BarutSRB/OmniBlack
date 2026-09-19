import Foundation
import CoreGraphics

// MARK: - GapInsets

/// Insets defining display edge padding (outer gaps).
public struct GapInsets: Sendable, Equatable, Codable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public init(all: CGFloat) {
        self.top = all
        self.left = all
        self.bottom = all
        self.right = all
    }

    public static let zero = GapInsets(all: 0)
}

// MARK: - SingleWindowMode

/// Layout mode when only a single window occupies a workspace.
public enum SingleWindowMode: String, Sendable, Hashable, Equatable, Codable, CaseIterable {
    /// Window covers the entire tiling area without outer gaps.
    case fullscreen
    /// Window respects outer gaps like normal tiled windows.
    case tiled
    /// Window maintains an aspect-fit rectangle centered in the tiling area.
    case fit
}

// MARK: - DwindleSettings

/// Configuration knobs controlling BSP / Dwindle splitting and spacing.
public struct DwindleSettings: Sendable, Equatable, Codable {
    /// Default ratio for new splits (1.0 = equal 50/50 split).
    public var defaultSplitRatio: CGFloat
    /// Aspect ratio multiplier when deciding split orientation (width >= height * multiplier -> horizontal).
    public var splitWidthMultiplier: CGFloat
    /// Automatically select split orientation based on node aspect ratio.
    public var smartSplit: Bool
    /// Distance in points between adjacent tiled windows.
    public var innerGap: CGFloat
    /// Outer edge padding between tiled windows and display edges.
    public var outerGaps: GapInsets
    /// Behavior when only a single window is tiled on the display.
    public var singleWindowMode: SingleWindowMode
    /// Minimum allowed dimensions for a leaf tile.
    public var minWindowSize: CGSize

    /// Convenience accessor for uniform outer gap.
    public var outerGap: CGFloat {
        get { outerGaps.top }
        set { outerGaps = GapInsets(all: newValue) }
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGap: CGFloat = 8.0,
        singleWindowMode: SingleWindowMode = .fullscreen,
        minWindowSize: CGSize = CGSize(width: 50, height: 50)
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = GapInsets(all: outerGap)
        self.singleWindowMode = singleWindowMode
        self.minWindowSize = minWindowSize
    }

    public init(
        defaultSplitRatio: CGFloat = 1.0,
        splitWidthMultiplier: CGFloat = 1.0,
        smartSplit: Bool = true,
        innerGap: CGFloat = 8.0,
        outerGaps: GapInsets,
        singleWindowMode: SingleWindowMode = .fullscreen,
        minWindowSize: CGSize = CGSize(width: 50, height: 50)
    ) {
        self.defaultSplitRatio = defaultSplitRatio
        self.splitWidthMultiplier = splitWidthMultiplier
        self.smartSplit = smartSplit
        self.innerGap = innerGap
        self.outerGaps = outerGaps
        self.singleWindowMode = singleWindowMode
        self.minWindowSize = minWindowSize
    }

    /// Snappy default settings matching Hyprland dwindle defaults.
    public static let `default` = DwindleSettings()
}

// MARK: - DwindleTree

/// Thread-safe Binary Space Partitioning (BSP) tree implementing the Hyprland-style Dwindle layout algorithm.
public final class DwindleTree: @unchecked Sendable {
    private let lock = NSLock()

    /// Root node of the binary layout tree.
    public private(set) var root: DwindleNode?

    /// The currently focused window ID.
    public var focusedWindowID: WindowID? {
        didSet {
            guard let wid = focusedWindowID else { return }
            if let node = root?.findNode(for: wid) {
                if node.windowID != wid {
                    node.selectTab(windowID: wid)
                }
            }
        }
    }

    /// Active configuration settings.
    public var settings: DwindleSettings

    /// Cached tiling area bounds from the last solved layout pass.
    public private(set) var lastTilingArea: CGRect?

    public init(settings: DwindleSettings = .default) {
        self.settings = settings
        self.root = nil
        self.focusedWindowID = nil
        self.lastTilingArea = nil
    }

    // MARK: - Properties & Queries

    /// The total number of leaf windows currently managed in the tree.
    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return root?.collectLeaves().count ?? 0
    }

    /// Whether the tree contains zero managed windows.
    public var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return root == nil
    }

    /// Retrieves the leaf node for a window ID.
    public func node(for windowID: WindowID) -> DwindleNode? {
        lock.lock()
        defer { lock.unlock() }
        return root?.findNode(for: windowID)
    }

    /// Collects all window IDs currently in the tree.
    public func allWindowIDs() -> [WindowID] {
        lock.lock()
        defer { lock.unlock() }
        return root?.collectWindowIDs() ?? []
    }

    // MARK: - Tree Insertion

    /// Inserts a window into the layout tree.
    /// - Parameters:
    ///   - window: Information regarding the window to insert.
    ///   - target: Optional specific target window to split beside. If nil, splits the focused window.
    /// - Returns: The newly created leaf node.
    @discardableResult
    public func insert(window: WindowInfo, target: WindowID? = nil) -> DwindleNode {
        lock.lock()
        defer { lock.unlock() }
        return insertInternal(window: window, target: target)
    }

    private func insertInternal(window: WindowInfo, target: WindowID? = nil) -> DwindleNode {
        // If window already exists, activate focus and return its leaf
        if let existing = root?.findNode(for: window.id) {
            existing.windowInfo = window
            if !existing.isTabbed || existing.windowID == window.id {
                focusedWindowID = window.id
            }
            return existing
        }

        // Case 1: Empty tree -> window becomes root leaf
        guard let currentRoot = root else {
            let newLeaf = DwindleNode(window: window)
            if let lastArea = lastTilingArea {
                newLeaf.rect = lastArea
            } else if window.bounds != .zero {
                newLeaf.rect = window.bounds
            }
            self.root = newLeaf
            self.focusedWindowID = window.id
            return newLeaf
        }

        // Case 2: Tree has existing nodes -> find split target leaf
        let targetLeaf: DwindleNode
        if let targetID = target, let found = currentRoot.findNode(for: targetID) {
            targetLeaf = found
        } else if let focusedID = focusedWindowID, let found = currentRoot.findNode(for: focusedID) {
            targetLeaf = found
        } else {
            targetLeaf = currentRoot.findLastLeaf()
        }

        // Determine split orientation
        let splitType: SplitType
        if targetLeaf.preserveSplit, let existingType = targetLeaf.splitType ?? targetLeaf.parent?.splitType {
            splitType = existingType
        } else if settings.smartSplit {
            let evalRect = (targetLeaf.rect != .zero) ? targetLeaf.rect : (lastTilingArea ?? CGRect(x: 0, y: 0, width: 1920, height: 1080))
            if evalRect.width >= evalRect.height * settings.splitWidthMultiplier {
                splitType = .horizontal
            } else {
                splitType = .vertical
            }
        } else {
            splitType = .horizontal
        }

        // Create new container node and attach existing leaf and new leaf.
        // This preserves the exact identity, UUID, and properties of targetLeaf.
        let newParent = DwindleNode(
            splitType: splitType,
            splitRatio: settings.defaultSplitRatio,
            rect: targetLeaf.rect,
            preserveSplit: false
        )

        let newLeaf = DwindleNode(window: window, rect: targetLeaf.rect)

        if let parent = targetLeaf.parent {
            if parent.firstChild === targetLeaf {
                parent.firstChild = newParent
            } else {
                parent.secondChild = newParent
            }
            newParent.parent = parent
        } else {
            self.root = newParent
            newParent.parent = nil
        }

        newParent.firstChild = targetLeaf
        newParent.secondChild = newLeaf
        targetLeaf.parent = newParent
        newLeaf.parent = newParent

        // Partition rects immediately so subsequent inserts before solve() have accurate geometries
        let parentRect = targetLeaf.rect != .zero ? targetLeaf.rect : (lastTilingArea ?? CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let fraction = newParent.fraction
        let gap = settings.innerGap

        if splitType == .horizontal {
            let totalUsableWidth = max(0, parentRect.width - gap)
            let firstWidth = (totalUsableWidth * fraction).rounded()
            let secondWidth = max(0, totalUsableWidth - firstWidth)
            targetLeaf.rect = CGRect(x: parentRect.minX, y: parentRect.minY, width: max(1, firstWidth), height: max(1, parentRect.height))
            newLeaf.rect = CGRect(x: parentRect.minX + firstWidth + gap, y: parentRect.minY, width: max(1, secondWidth), height: max(1, parentRect.height))
        } else {
            let totalUsableHeight = max(0, parentRect.height - gap)
            let firstHeight = (totalUsableHeight * fraction).rounded()
            let secondHeight = max(0, totalUsableHeight - firstHeight)
            targetLeaf.rect = CGRect(x: parentRect.minX, y: parentRect.minY, width: max(1, parentRect.width), height: max(1, firstHeight))
            newLeaf.rect = CGRect(x: parentRect.minX, y: parentRect.minY + firstHeight + gap, width: max(1, parentRect.width), height: max(1, secondHeight))
        }

        self.focusedWindowID = window.id

        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }

        return newLeaf
    }

    // MARK: - Tree Removal & Collapse

    private func detachAndCollapseInternal(leaf targetLeaf: DwindleNode) {
        guard let parent = targetLeaf.parent else {
            self.root = nil
            self.focusedWindowID = nil
            return
        }

        guard let sibling = targetLeaf.sibling() else {
            targetLeaf.detach()
            return
        }

        targetLeaf.detach()
        sibling.detach()

        if let grandParent = parent.parent {
            if grandParent.firstChild === parent {
                grandParent.firstChild = sibling
            } else {
                grandParent.secondChild = sibling
            }
            sibling.parent = grandParent
        } else {
            sibling.parent = nil
            self.root = sibling
        }

        parent.parent = nil
        parent.firstChild = nil
        parent.secondChild = nil

        sibling.rect = parent.rect
    }

    /// Removes a window from the tree, promoting its sibling and collapsing the branch.
    /// If the window belongs to a tabbed container, removes only that tab while preserving the container.
    /// - Parameter windowID: The window ID to remove.
    /// - Returns: True if window was found and removed, false otherwise.
    @discardableResult
    public func remove(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let targetLeaf = root?.findNode(for: windowID) else {
            return false
        }

        // Case 1: Tabbed group with multiple windows -> remove tab only
        if targetLeaf.tabbedWindows.count > 1 {
            targetLeaf.removeTab(windowID: windowID)
            if focusedWindowID == windowID {
                focusedWindowID = targetLeaf.windowID
            }
            if let area = lastTilingArea {
                _ = solveInternal(in: area)
            }
            return true
        }

        // Case 2: Single window leaf -> collapse branch
        let sibling = targetLeaf.sibling()
        detachAndCollapseInternal(leaf: targetLeaf)

        if focusedWindowID == windowID {
            focusedWindowID = sibling?.findFirstLeaf().windowID ?? root?.findFirstLeaf().windowID
        }

        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }

        return true
    }

    // MARK: - Tabbed Window Containers

    /// Groups `windowID` into the same tabbed container as `targetID`.
    @discardableResult
    public func groupIntoTab(windowID: WindowID, targetID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard windowID != targetID,
              let nodeA = root?.findNode(for: windowID),
              let nodeB = root?.findNode(for: targetID) else {
            return false
        }

        if nodeA === nodeB {
            nodeA.selectTab(windowID: windowID)
            focusedWindowID = windowID
            return true
        }

        let infoToMove: WindowInfo
        if let found = nodeA.tabbedWindows.first(where: { $0.id == windowID }) {
            infoToMove = found
        } else if let winInfo = nodeA.windowInfo {
            infoToMove = winInfo
        } else {
            infoToMove = WindowInfo(id: windowID, owningPID: 0, level: 0, bounds: nodeA.rect, title: nil)
        }

        if nodeA.tabbedWindows.count > 1 {
            nodeA.removeTab(windowID: windowID)
        } else {
            detachAndCollapseInternal(leaf: nodeA)
        }

        nodeB.addTab(window: infoToMove, makeActive: true)
        focusedWindowID = windowID

        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return true
    }

    /// Groups `windowID` into a tab with its directional neighbor.
    @discardableResult
    public func groupInDirection(windowID: WindowID, direction: Direction) -> Bool {
        guard let neighbor = findNeighbor(from: windowID, direction: direction) else {
            return false
        }
        return groupIntoTab(windowID: windowID, targetID: neighbor)
    }

    /// Extracts a window from a tabbed container and reinserts it as an independent split leaf.
    @discardableResult
    public func ungroup(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let node = root?.findNode(for: windowID),
              node.tabbedWindows.count > 1 else {
            return false
        }

        let info = node.tabbedWindows.first(where: { $0.id == windowID }) ??
                   WindowInfo(id: windowID, owningPID: 0, level: 0, bounds: node.rect, title: nil)

        node.removeTab(windowID: windowID)

        let targetNeighbor = node.windowID
        _ = insertInternal(window: info, target: targetNeighbor)
        focusedWindowID = windowID

        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return true
    }

    /// Cycles the active tab in the container enclosing `windowID` (or currently focused window).
    @discardableResult
    public func cycleTab(windowID: WindowID? = nil, forward: Bool = true) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }

        let target = windowID ?? focusedWindowID
        guard let wid = target,
              let node = root?.findNode(for: wid) else {
            return nil
        }

        if let newActiveID = node.cycleTab(forward: forward) {
            focusedWindowID = newActiveID
            return newActiveID
        }
        return nil
    }

    /// Selects a specific tab by index in the container enclosing `windowID`.
    @discardableResult
    public func selectTab(windowID: WindowID, index: Int) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }

        guard let node = root?.findNode(for: windowID) else { return nil }
        if let newActiveID = node.selectTab(at: index) {
            focusedWindowID = newActiveID
            return newActiveID
        }
        return nil
    }

    /// Selects a specific tab by window ID in the container enclosing `windowID`.
    @discardableResult
    public func selectTab(windowID: WindowID, targetWindowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let node = root?.findNode(for: windowID) else { return false }
        if node.selectTab(windowID: targetWindowID) {
            focusedWindowID = targetWindowID
            return true
        }
        return false
    }

    /// Physically moves a window node in the layout tree hierarchy toward a directional neighbor.
    @discardableResult
    public func moveWindowInDirection(windowID: WindowID, direction: Direction) -> Bool {
        guard let neighbor = findNeighbor(from: windowID, direction: direction) else {
            return false
        }

        lock.lock()
        defer { lock.unlock() }

        guard let nodeA = root?.findNode(for: windowID),
              let _ = root?.findNode(for: neighbor) else {
            return false
        }

        let infoToMove: WindowInfo
        if let found = nodeA.tabbedWindows.first(where: { $0.id == windowID }) {
            infoToMove = found
        } else if let winInfo = nodeA.windowInfo {
            infoToMove = winInfo
        } else {
            infoToMove = WindowInfo(id: windowID, owningPID: 0, level: 0, bounds: nodeA.rect, title: nil)
        }

        if nodeA.tabbedWindows.count > 1 {
            nodeA.removeTab(windowID: windowID)
        } else {
            detachAndCollapseInternal(leaf: nodeA)
        }

        _ = insertInternal(window: infoToMove, target: neighbor)
        focusedWindowID = windowID

        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return true
    }

    /// Returns whether the container for `windowID` is currently a tabbed group.
    public func isTabbed(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return root?.findNode(for: windowID)?.isTabbed ?? false
    }

    /// Returns all window infos in the tab group for `windowID`.
    public func tabbedWindows(for windowID: WindowID) -> [WindowInfo]? {
        lock.lock()
        defer { lock.unlock() }
        return root?.findNode(for: windowID)?.tabbedWindows
    }

    /// Returns the active window ID in the tab group for `windowID`.
    public func activeTab(for windowID: WindowID) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }
        return root?.findNode(for: windowID)?.windowID
    }

    // MARK: - Swap

    /// Swaps the logical and visual positions of two windows in the tree.
    @discardableResult
    public func swap(windowA: WindowID, windowB: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard windowA != windowB,
              let nodeA = root?.findNode(for: windowA),
              let nodeB = root?.findNode(for: windowB) else {
            return false
        }

        let tempID = nodeA.windowID
        let tempInfo = nodeA.windowInfo
        let tempFullscreen = nodeA.isFullscreen
        let tempPseudo = nodeA.isPseudo

        nodeA.windowID = nodeB.windowID
        nodeA.windowInfo = nodeB.windowInfo
        nodeA.isFullscreen = nodeB.isFullscreen
        nodeA.isPseudo = nodeB.isPseudo

        nodeB.windowID = tempID
        nodeB.windowInfo = tempInfo
        nodeB.isFullscreen = tempFullscreen
        nodeB.isPseudo = tempPseudo

        if focusedWindowID == windowA {
            focusedWindowID = windowB
        } else if focusedWindowID == windowB {
            focusedWindowID = windowA
        }

        return true
    }

    // MARK: - Spatial Directional Navigation & Traversal

    /// Finds the closest geometric neighbor to `windowID` in the specified direction.
    public func findNeighbor(from windowID: WindowID, direction: Direction) -> WindowID? {
        lock.lock()
        defer { lock.unlock() }

        guard let current = root?.findNode(for: windowID) else { return nil }
        let allLeaves = root?.collectLeaves() ?? []
        guard allLeaves.count > 1 else { return nil }

        let sourceRect = current.rect
        var bestCandidate: WindowID? = nil
        var bestScore: Double = .greatestFiniteMagnitude

        let gapTolerance = max(settings.innerGap, 8.0) + 4.0

        for leaf in allLeaves where leaf !== current {
            guard let candidateWid = leaf.windowID else { continue }
            let candRect = leaf.rect

            if let score = calculateDirectionalScore(
                from: sourceRect,
                to: candRect,
                direction: direction,
                gapThreshold: gapTolerance
            ) {
                if score < bestScore {
                    bestScore = score
                    bestCandidate = candidateWid
                }
            }
        }

        return bestCandidate
    }

    /// Moves focus spatially in the given direction and returns the newly focused window ID.
    @discardableResult
    public func moveInDirection(windowID: WindowID, direction: Direction) -> WindowID? {
        if let neighbor = findNeighbor(from: windowID, direction: direction) {
            lock.lock()
            focusedWindowID = neighbor
            lock.unlock()
            return neighbor
        }
        return nil
    }

    /// Swaps the window with its spatial neighbor in the given direction.
    @discardableResult
    public func swapInDirection(windowID: WindowID, direction: Direction) -> Bool {
        guard let neighbor = findNeighbor(from: windowID, direction: direction) else {
            return false
        }
        return swap(windowA: windowID, windowB: neighbor)
    }

    private func calculateDirectionalScore(
        from source: CGRect,
        to candidate: CGRect,
        direction: Direction,
        gapThreshold: CGFloat
    ) -> Double? {
        switch direction {
        case .right:
            let edgeDistance = candidate.minX - source.maxX
            guard candidate.midX > source.midX, edgeDistance >= -gapThreshold else { return nil }
            let overlapStart = max(source.minY, candidate.minY)
            let overlapEnd = min(source.maxY, candidate.maxY)
            let overlap = max(0, overlapEnd - overlapStart)
            let dy = abs(candidate.midY - source.midY)
            let primaryDist = max(0, edgeDistance)
            if overlap > 0 {
                return Double(primaryDist) * 2.0 + Double(dy) - Double(overlap) * 0.5
            } else {
                return 100_000.0 + Double(primaryDist) + Double(dy) * 2.0
            }

        case .left:
            let edgeDistance = source.minX - candidate.maxX
            guard candidate.midX < source.midX, edgeDistance >= -gapThreshold else { return nil }
            let overlapStart = max(source.minY, candidate.minY)
            let overlapEnd = min(source.maxY, candidate.maxY)
            let overlap = max(0, overlapEnd - overlapStart)
            let dy = abs(candidate.midY - source.midY)
            let primaryDist = max(0, edgeDistance)
            if overlap > 0 {
                return Double(primaryDist) * 2.0 + Double(dy) - Double(overlap) * 0.5
            } else {
                return 100_000.0 + Double(primaryDist) + Double(dy) * 2.0
            }

        case .down:
            let edgeDistance = candidate.minY - source.maxY
            guard candidate.midY > source.midY, edgeDistance >= -gapThreshold else { return nil }
            let overlapStart = max(source.minX, candidate.minX)
            let overlapEnd = min(source.maxX, candidate.maxX)
            let overlap = max(0, overlapEnd - overlapStart)
            let dx = abs(candidate.midX - source.midX)
            let primaryDist = max(0, edgeDistance)
            if overlap > 0 {
                return Double(primaryDist) * 2.0 + Double(dx) - Double(overlap) * 0.5
            } else {
                return 100_000.0 + Double(primaryDist) + Double(dx) * 2.0
            }

        case .up:
            let edgeDistance = source.minY - candidate.maxY
            guard candidate.midY < source.midY, edgeDistance >= -gapThreshold else { return nil }
            let overlapStart = max(source.minX, candidate.minX)
            let overlapEnd = min(source.maxX, candidate.maxX)
            let overlap = max(0, overlapEnd - overlapStart)
            let dx = abs(candidate.midX - source.midX)
            let primaryDist = max(0, edgeDistance)
            if overlap > 0 {
                return Double(primaryDist) * 2.0 + Double(dx) - Double(overlap) * 0.5
            } else {
                return 100_000.0 + Double(primaryDist) + Double(dx) * 2.0
            }
        }
    }

    // MARK: - Split Ratio Adjustment

    /// Adjusts the split ratio for the container enclosing `windowID`.
    /// - Parameters:
    ///   - windowID: Window to resize.
    ///   - delta: Amount to change split ratio (+ grows window, - shrinks window).
    @discardableResult
    public func adjustSplitRatio(windowID: WindowID, delta: CGFloat) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let node = root?.findNode(for: windowID),
              let parent = node.parent else {
            return false
        }

        let signedDelta = node.isFirstChild ? delta : -delta
        parent.splitRatio = min(max(parent.splitRatio + signedDelta, 0.1), 1.9)
        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return true
    }

    /// Toggles the split orientation of the active split enclosing `windowID`.
    @discardableResult
    public func toggleSplit(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let node = root?.findNode(for: windowID) else {
            return false
        }

        if let parent = node.parent, let currentType = parent.splitType {
            parent.splitType = currentType.toggled
            if let area = lastTilingArea {
                _ = solveInternal(in: area)
            }
            return true
        } else {
            // Single-window root: set preference for next split
            let currentType = node.splitType ?? .horizontal
            node.splitType = currentType.toggled
            node.preserveSplit = true
            return true
        }
    }

    // MARK: - Window Mode Controls

    /// Sets or clears fullscreen state for a window.
    @discardableResult
    public func setFullscreen(windowID: WindowID, isFullscreen: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let node = root?.findNode(for: windowID) else { return false }
        node.isFullscreen = isFullscreen
        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return true
    }

    /// Toggles fullscreen state for a window.
    @discardableResult
    public func toggleFullscreen(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let node = root?.findNode(for: windowID) else { return false }
        node.isFullscreen.toggle()
        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return node.isFullscreen
    }

    /// Sets pseudo-tiled state for a window.
    @discardableResult
    public func setPseudo(windowID: WindowID, isPseudo: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let node = root?.findNode(for: windowID) else { return false }
        node.isPseudo = isPseudo
        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return true
    }

    /// Toggles pseudo-tiled state for a window.
    @discardableResult
    public func togglePseudo(windowID: WindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let node = root?.findNode(for: windowID) else { return false }
        node.isPseudo.toggle()
        if let area = lastTilingArea {
            _ = solveInternal(in: area)
        }
        return node.isPseudo
    }

    // MARK: - Layout Solver

    /// Solves the layout recursively within the specified display usable bounds.
    /// - Parameter tilingArea: The usable screen rectangle.
    /// - Returns: A mapping of WindowID to its solved frame rectangle.
    public func solve(in tilingArea: CGRect) -> [WindowID: CGRect] {
        lock.lock()
        defer { lock.unlock() }

        self.lastTilingArea = tilingArea
        return solveInternal(in: tilingArea)
    }

    private func solveInternal(in tilingArea: CGRect) -> [WindowID: CGRect] {
        guard let rootNode = root else { return [:] }

        let leaves = rootNode.collectLeaves()
        guard !leaves.isEmpty else { return [:] }

        // Single window handling
        if leaves.count == 1, let leaf = leaves.first {
            var singleRect: CGRect
            if leaf.isFullscreen {
                singleRect = tilingArea
            } else {
                switch settings.singleWindowMode {
                case .fullscreen:
                    singleRect = tilingArea
                case .tiled:
                    singleRect = insetRect(tilingArea, by: settings.outerGaps)
                case .fit:
                    let inset = insetRect(tilingArea, by: settings.outerGaps)
                    let side = min(inset.width, inset.height)
                    singleRect = CGRect(
                        x: inset.midX - side / 2,
                        y: inset.midY - side / 2,
                        width: side,
                        height: side
                    )
                }
            }
            if leaf.isPseudo, let naturalBounds = leaf.windowInfo?.bounds, naturalBounds.size.width > 0 && naturalBounds.size.height > 0 {
                let pWidth = max(1, min(singleRect.width, naturalBounds.width))
                let pHeight = max(1, min(singleRect.height, naturalBounds.height))
                singleRect = CGRect(
                    x: singleRect.midX - pWidth / 2,
                    y: singleRect.midY - pHeight / 2,
                    width: pWidth,
                    height: pHeight
                )
            }
            leaf.rect = singleRect
            var singleOut: [WindowID: CGRect] = [:]
            if !leaf.tabbedWindows.isEmpty {
                for tw in leaf.tabbedWindows {
                    singleOut[tw.id] = singleRect
                }
            } else if let wid = leaf.windowID {
                singleOut[wid] = singleRect
            }
            return singleOut
        }

        // Multi-window recursive layout:
        // Outer gaps inset the usable tiling area once at display boundary
        let usableArea = insetRect(tilingArea, by: settings.outerGaps)

        var output: [WindowID: CGRect] = [:]
        solveIterative(rootNode: rootNode, usableArea: usableArea, output: &output)

        // If a window is fullscreen, override its output frame to full tilingArea,
        // but preserve background windows' solved tiled rects.
        if let fullscreenLeaf = leaves.first(where: { $0.isFullscreen }) {
            fullscreenLeaf.rect = tilingArea
            if !fullscreenLeaf.tabbedWindows.isEmpty {
                for tw in fullscreenLeaf.tabbedWindows {
                    output[tw.id] = tilingArea
                }
            } else if let wid = fullscreenLeaf.windowID {
                output[wid] = tilingArea
            }
        }

        return output
    }

    private struct SolveItem {
        let node: DwindleNode
        let rect: CGRect
    }

    private func solveIterative(
        rootNode: DwindleNode,
        usableArea: CGRect,
        output: inout [WindowID: CGRect]
    ) {
        var stack: [SolveItem] = [SolveItem(node: rootNode, rect: usableArea)]
        var visited = Set<UUID>()

        while let item = stack.popLast() {
            let node = item.node
            let availableRect = item.rect

            guard visited.insert(node.id).inserted else { continue }

            if node.isLeaf {
                var targetRect = availableRect
                if node.isPseudo, let naturalBounds = node.windowInfo?.bounds, naturalBounds.size.width > 0 && naturalBounds.size.height > 0 {
                    let pWidth = max(1, min(availableRect.width, naturalBounds.width))
                    let pHeight = max(1, min(availableRect.height, naturalBounds.height))
                    targetRect = CGRect(
                        x: availableRect.midX - pWidth / 2,
                        y: availableRect.midY - pHeight / 2,
                        width: pWidth,
                        height: pHeight
                    )
                }
                targetRect.size.width = max(1, targetRect.size.width)
                targetRect.size.height = max(1, targetRect.size.height)
                node.rect = targetRect
                if !node.tabbedWindows.isEmpty {
                    for tw in node.tabbedWindows {
                        output[tw.id] = targetRect
                    }
                } else if let wid = node.windowID {
                    output[wid] = targetRect
                }
                continue
            }

            node.rect = availableRect
            guard let first = node.firstChild, let second = node.secondChild else { continue }

            let split = node.splitType ?? .horizontal
            let fraction = node.fraction
            let gap = settings.innerGap

            if split == .horizontal {
                let totalUsableWidth = max(0, availableRect.width - gap)
                let minW = min(settings.minWindowSize.width, max(0, totalUsableWidth / 2.0))
                var firstWidth = (totalUsableWidth * fraction).rounded()
                firstWidth = max(minW, min(firstWidth, max(0, totalUsableWidth - minW)))
                let secondWidth = max(0, totalUsableWidth - firstWidth)

                let r1 = CGRect(
                    x: availableRect.minX,
                    y: availableRect.minY,
                    width: max(1, firstWidth),
                    height: max(1, availableRect.height)
                )
                let r2 = CGRect(
                    x: availableRect.minX + firstWidth + gap,
                    y: availableRect.minY,
                    width: max(1, secondWidth),
                    height: max(1, availableRect.height)
                )

                stack.append(SolveItem(node: second, rect: r2))
                stack.append(SolveItem(node: first, rect: r1))
            } else {
                let totalUsableHeight = max(0, availableRect.height - gap)
                let minH = min(settings.minWindowSize.height, max(0, totalUsableHeight / 2.0))
                var firstHeight = (totalUsableHeight * fraction).rounded()
                firstHeight = max(minH, min(firstHeight, max(0, totalUsableHeight - minH)))
                let secondHeight = max(0, totalUsableHeight - firstHeight)

                let r1 = CGRect(
                    x: availableRect.minX,
                    y: availableRect.minY,
                    width: max(1, availableRect.width),
                    height: max(1, firstHeight)
                )
                let r2 = CGRect(
                    x: availableRect.minX,
                    y: availableRect.minY + firstHeight + gap,
                    width: max(1, availableRect.width),
                    height: max(1, secondHeight)
                )

                stack.append(SolveItem(node: second, rect: r2))
                stack.append(SolveItem(node: first, rect: r1))
            }
        }
    }

    private func insetRect(_ rect: CGRect, by insets: GapInsets) -> CGRect {
        let x = rect.minX + insets.left
        let y = rect.minY + insets.top
        let width = max(1, rect.width - insets.left - insets.right)
        let height = max(1, rect.height - insets.top - insets.bottom)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
