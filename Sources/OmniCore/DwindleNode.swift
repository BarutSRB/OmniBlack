import Foundation
import CoreGraphics

// MARK: - DwindleNode

/// A binary tree node representing either a container split or an active leaf window in Dwindle BSP layout.
public final class DwindleNode: @unchecked Sendable, Identifiable, CustomStringConvertible {
    public let id: UUID
    public weak var parent: DwindleNode?
    public var firstChild: DwindleNode? {
        didSet { firstChild?.parent = self }
    }
    public var secondChild: DwindleNode? {
        didSet { secondChild?.parent = self }
    }

    /// Associated WindowServer window identifier if this is a leaf node.
    public var windowID: WindowID? {
        get {
            if !tabbedWindows.isEmpty {
                let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
                return tabbedWindows[idx].id
            }
            return _primaryWindowID
        }
        set {
            _primaryWindowID = newValue
        }
    }
    private var _primaryWindowID: WindowID?

    /// Window metadata information if this is a leaf node.
    public var windowInfo: WindowInfo? {
        get {
            if !tabbedWindows.isEmpty {
                let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
                return tabbedWindows[idx]
            }
            return _primaryWindowInfo
        }
        set {
            if let val = newValue {
                if tabbedWindows.isEmpty {
                    tabbedWindows = [val]
                    activeTabIndex = 0
                    _primaryWindowInfo = val
                    _primaryWindowID = val.id
                } else if let existingIndex = tabbedWindows.firstIndex(where: { $0.id == val.id }) {
                    tabbedWindows[existingIndex] = val
                    if existingIndex == activeTabIndex {
                        _primaryWindowInfo = val
                        _primaryWindowID = val.id
                    }
                } else {
                    let idx = min(max(activeTabIndex, 0), tabbedWindows.count - 1)
                    tabbedWindows[idx] = val
                    _primaryWindowInfo = val
                    _primaryWindowID = val.id
                }
            } else {
                _primaryWindowInfo = nil
                _primaryWindowID = nil
            }
        }
    }
    private var _primaryWindowInfo: WindowInfo?

    /// List of windows grouped into this tabbed container node.
    public var tabbedWindows: [WindowInfo] = []
    /// Index of the currently active tab window.
    public var activeTabIndex: Int = 0

    /// Whether this leaf node represents a tabbed group containing multiple windows.
    public var isTabbed: Bool {
        tabbedWindows.count > 1
    }

    /// All window IDs contained within this tabbed node.
    public var tabbedWindowIDs: [WindowID] {
        tabbedWindows.map(\.id)
    }

    /// Solved or allocated rectangular bounds for this node.
    public var rect: CGRect
    /// Split orientation if this is a container node (horizontal or vertical).
    public var splitType: SplitType?
    /// Split ratio (default 1.0 for equal 50/50 split; range 0.1 ... 1.9).
    public var splitRatio: CGFloat
    /// Whether this node preserves its split orientation across window insertions/removals.
    public var preserveSplit: Bool
    /// Fullscreen display state.
    public var isFullscreen: Bool
    /// Pseudo-tiled state (preserves natural aspect ratio or dimensions).
    public var isPseudo: Bool
    /// Preselected split direction for the next window insertion on this node.
    public var preselectedDirection: Direction?

    // MARK: - Initializers

    /// Creates a leaf window node.
    public init(
        windowID: WindowID,
        windowInfo: WindowInfo? = nil,
        rect: CGRect = .zero,
        splitType: SplitType? = nil,
        preserveSplit: Bool = false,
        isFullscreen: Bool = false,
        isPseudo: Bool = false,
        preselectedDirection: Direction? = nil
    ) {
        self.id = UUID()
        self._primaryWindowID = windowID
        self._primaryWindowInfo = windowInfo
        let info = windowInfo ?? WindowInfo(id: windowID, owningPID: 0, level: 0, bounds: rect, title: nil)
        self.tabbedWindows = [info]
        self.activeTabIndex = 0
        self.rect = rect
        self.splitType = splitType
        self.splitRatio = 1.0
        self.preserveSplit = preserveSplit
        self.isFullscreen = isFullscreen
        self.isPseudo = isPseudo
        self.preselectedDirection = preselectedDirection
    }

    /// Creates a container split node.
    public init(
        splitType: SplitType,
        splitRatio: CGFloat = 1.0,
        rect: CGRect = .zero,
        firstChild: DwindleNode? = nil,
        secondChild: DwindleNode? = nil,
        preserveSplit: Bool = false
    ) {
        self.id = UUID()
        self._primaryWindowID = nil
        self._primaryWindowInfo = nil
        self.tabbedWindows = []
        self.activeTabIndex = 0
        self.rect = rect
        self.splitType = splitType
        self.splitRatio = splitRatio
        self.preserveSplit = preserveSplit
        self.isFullscreen = false
        self.isPseudo = false
        self.preselectedDirection = nil
        if let firstChild {
            self.firstChild = firstChild
            firstChild.parent = self
        }
        if let secondChild {
            self.secondChild = secondChild
            secondChild.parent = self
        }
    }

    /// Convenience initializer for a window leaf.
    public convenience init(
        window: WindowInfo,
        rect: CGRect = .zero,
        splitType: SplitType? = nil,
        preserveSplit: Bool = false
    ) {
        self.init(
            windowID: window.id,
            windowInfo: window,
            rect: rect,
            splitType: splitType,
            preserveSplit: preserveSplit,
            isFullscreen: false,
            isPseudo: false
        )
    }

    // MARK: - Classification & Properties

    /// Whether this node is a leaf (contains a window).
    public var isLeaf: Bool {
        firstChild == nil && secondChild == nil
    }

    /// Whether this node is an internal split container.
    public var isContainer: Bool {
        !isLeaf
    }

    /// Computed fraction of available dimension allocated to `firstChild` (0.05 ... 0.95).
    /// With `splitRatio == 1.0`, fraction is exactly `0.5` (50% / 50%).
    public var fraction: CGFloat {
        get {
            let clamped = min(max(splitRatio, 0.1), 1.9)
            return min(max(clamped / 2.0, 0.05), 0.95)
        }
        set {
            splitRatio = min(max(newValue * 2.0, 0.1), 1.9)
        }
    }

    // MARK: - Tree Navigation

    /// Returns the other child of this node's parent.
    public func sibling() -> DwindleNode? {
        guard let p = parent else { return nil }
        if p.firstChild === self {
            return p.secondChild
        } else if p.secondChild === self {
            return p.firstChild
        }
        return nil
    }

    /// Returns true if this node is the firstChild of its parent.
    public var isFirstChild: Bool {
        parent?.firstChild === self
    }

    /// Returns true if this node is the secondChild of its parent.
    public var isSecondChild: Bool {
        parent?.secondChild === self
    }

    /// Traverses down branches to find the first leaf node.
    public func findFirstLeaf() -> DwindleNode {
        if isLeaf { return self }
        if let first = firstChild {
            return first.findFirstLeaf()
        }
        if let second = secondChild {
            return second.findFirstLeaf()
        }
        return self
    }

    /// Traverses down branches to find the last leaf node.
    public func findLastLeaf() -> DwindleNode {
        if isLeaf { return self }
        if let second = secondChild {
            return second.findLastLeaf()
        }
        if let first = firstChild {
            return first.findLastLeaf()
        }
        return self
    }

    // MARK: - Tab Operations

    /// Adds a window to this tabbed container, optionally selecting it.
    public func addTab(window: WindowInfo, makeActive: Bool = true) {
        if tabbedWindows.isEmpty {
            if let pInfo = _primaryWindowInfo {
                tabbedWindows.append(pInfo)
            } else if let pID = _primaryWindowID {
                tabbedWindows.append(WindowInfo(id: pID, owningPID: 0, level: 0, bounds: rect, title: nil))
            }
        }
        let targetIndex: Int
        if let existingIndex = tabbedWindows.firstIndex(where: { $0.id == window.id }) {
            tabbedWindows[existingIndex] = window
            targetIndex = existingIndex
        } else {
            tabbedWindows.append(window)
            targetIndex = tabbedWindows.count - 1
        }
        if makeActive {
            activeTabIndex = targetIndex
            _primaryWindowID = window.id
            _primaryWindowInfo = window
        }
    }

    /// Removes a window from this tabbed container. Returns true if the window was removed.
    @discardableResult
    public func removeTab(windowID: WindowID) -> Bool {
        guard let index = tabbedWindows.firstIndex(where: { $0.id == windowID }) else {
            if _primaryWindowID == windowID {
                _primaryWindowID = nil
                _primaryWindowInfo = nil
                return true
            }
            return false
        }
        tabbedWindows.remove(at: index)
        if tabbedWindows.isEmpty {
            _primaryWindowID = nil
            _primaryWindowInfo = nil
            activeTabIndex = 0
        } else {
            if index < activeTabIndex {
                activeTabIndex = max(0, activeTabIndex - 1)
            } else if activeTabIndex >= tabbedWindows.count {
                activeTabIndex = max(0, tabbedWindows.count - 1)
            }
            _primaryWindowID = tabbedWindows[activeTabIndex].id
            _primaryWindowInfo = tabbedWindows[activeTabIndex]
        }
        return true
    }

    /// Cycles the active tab forward or backward. Returns the newly active window ID.
    @discardableResult
    public func cycleTab(forward: Bool = true) -> WindowID? {
        guard tabbedWindows.count > 1 else { return windowID }
        if forward {
            activeTabIndex = (activeTabIndex + 1) % tabbedWindows.count
        } else {
            activeTabIndex = (activeTabIndex - 1 + tabbedWindows.count) % tabbedWindows.count
        }
        let active = tabbedWindows[activeTabIndex]
        _primaryWindowID = active.id
        _primaryWindowInfo = active
        return active.id
    }

    /// Selects a specific tab by index. Returns the newly active window ID if successful.
    @discardableResult
    public func selectTab(at index: Int) -> WindowID? {
        guard index >= 0 && index < tabbedWindows.count else { return nil }
        activeTabIndex = index
        let active = tabbedWindows[activeTabIndex]
        _primaryWindowID = active.id
        _primaryWindowInfo = active
        return active.id
    }

    /// Selects a specific tab by its window ID. Returns true if successful.
    @discardableResult
    public func selectTab(windowID: WindowID) -> Bool {
        guard let idx = tabbedWindows.firstIndex(where: { $0.id == windowID }) else { return false }
        activeTabIndex = idx
        _primaryWindowID = windowID
        _primaryWindowInfo = tabbedWindows[idx]
        return true
    }

    /// Checks if this node directly contains or tabs the specified window ID.
    public func contains(windowID: WindowID) -> Bool {
        if self.windowID == windowID { return true }
        return tabbedWindows.contains(where: { $0.id == windowID })
    }

    /// Finds a node containing the specified window ID in this subtree.
    public func findNode(for targetWid: WindowID) -> DwindleNode? {
        var stack: [DwindleNode] = [self]
        while let node = stack.popLast() {
            if node.isLeaf && node.contains(windowID: targetWid) {
                return node
            }
            if let second = node.secondChild {
                stack.append(second)
            }
            if let first = node.firstChild {
                stack.append(first)
            }
        }
        return nil
    }

    /// Finds a node by its unique UUID in this subtree.
    public func findNode(by targetID: UUID) -> DwindleNode? {
        var stack: [DwindleNode] = [self]
        while let node = stack.popLast() {
            if node.id == targetID {
                return node
            }
            if let second = node.secondChild {
                stack.append(second)
            }
            if let first = node.firstChild {
                stack.append(first)
            }
        }
        return nil
    }

    /// Detaches this node from its parent.
    public func detach() {
        guard let p = parent else { return }
        if p.firstChild === self {
            p.firstChild = nil
        }
        if p.secondChild === self {
            p.secondChild = nil
        }
        self.parent = nil
    }

    /// Collects all leaf nodes under this subtree in depth-first order.
    public func collectLeaves() -> [DwindleNode] {
        var result: [DwindleNode] = []
        var stack: [DwindleNode] = [self]
        while let node = stack.popLast() {
            if node.isLeaf {
                result.append(node)
            } else {
                if let second = node.secondChild {
                    stack.append(second)
                }
                if let first = node.firstChild {
                    stack.append(first)
                }
            }
        }
        return result
    }

    /// Collects all managed window IDs in this subtree.
    public func collectWindowIDs() -> [WindowID] {
        var ids: [WindowID] = []
        for leaf in collectLeaves() {
            if !leaf.tabbedWindows.isEmpty {
                for tw in leaf.tabbedWindows {
                    ids.append(tw.id)
                }
            } else if let wid = leaf.windowID {
                ids.append(wid)
            }
        }
        return ids
    }

    // MARK: - Description

    public var description: String {
        if isLeaf {
            let widStr = windowID.map { "wid: \($0)" } ?? "empty"
            let titleStr = windowInfo?.title.map { " \"\($0)\"" } ?? ""
            let tabStr = isTabbed ? " [Tabbed: \(tabbedWindows.count) windows, active: \(activeTabIndex)]" : ""
            return "LeafNode(\(widStr)\(titleStr)\(tabStr), rect: \(rect))"
        } else {
            let splitStr = splitType.map { "\($0.rawValue)" } ?? "none"
            return "ContainerNode(split: .\(splitStr), ratio: \(String(format: "%.2f", splitRatio)), rect: \(rect))"
        }
    }
}
