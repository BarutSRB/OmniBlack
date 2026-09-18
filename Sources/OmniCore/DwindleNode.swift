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
    public var windowID: WindowID?
    /// Window metadata information if this is a leaf node.
    public var windowInfo: WindowInfo?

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

    // MARK: - Initializers

    /// Creates a leaf window node.
    public init(
        windowID: WindowID,
        windowInfo: WindowInfo? = nil,
        rect: CGRect = .zero,
        splitType: SplitType? = nil,
        preserveSplit: Bool = false,
        isFullscreen: Bool = false,
        isPseudo: Bool = false
    ) {
        self.id = UUID()
        self.windowID = windowID
        self.windowInfo = windowInfo
        self.rect = rect
        self.splitType = splitType
        self.splitRatio = 1.0
        self.preserveSplit = preserveSplit
        self.isFullscreen = isFullscreen
        self.isPseudo = isPseudo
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
        self.windowID = nil
        self.windowInfo = nil
        self.rect = rect
        self.splitType = splitType
        self.splitRatio = splitRatio
        self.preserveSplit = preserveSplit
        self.isFullscreen = false
        self.isPseudo = false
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

    /// Traverses down the leftmost branches to find the first leaf node.
    public func findFirstLeaf() -> DwindleNode {
        var curr = self
        while let first = curr.firstChild {
            curr = first
        }
        return curr
    }

    /// Traverses down the rightmost branches to find the last leaf node.
    public func findLastLeaf() -> DwindleNode {
        var curr = self
        while let second = curr.secondChild {
            curr = second
        }
        return curr
    }

    /// Finds a node containing the specified window ID in this subtree.
    public func findNode(for targetWid: WindowID) -> DwindleNode? {
        if isLeaf && windowID == targetWid {
            return self
        }
        if let match = firstChild?.findNode(for: targetWid) {
            return match
        }
        return secondChild?.findNode(for: targetWid)
    }

    /// Finds a node by its unique UUID in this subtree.
    public func findNode(by targetID: UUID) -> DwindleNode? {
        if id == targetID {
            return self
        }
        if let match = firstChild?.findNode(by: targetID) {
            return match
        }
        return secondChild?.findNode(by: targetID)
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
        collectLeavesRecursive(into: &result)
        return result
    }

    private func collectLeavesRecursive(into result: inout [DwindleNode]) {
        if isLeaf {
            result.append(self)
        } else {
            firstChild?.collectLeavesRecursive(into: &result)
            secondChild?.collectLeavesRecursive(into: &result)
        }
    }

    /// Collects all managed window IDs in this subtree.
    public func collectWindowIDs() -> [WindowID] {
        collectLeaves().compactMap(\.windowID)
    }

    // MARK: - Description

    public var description: String {
        if isLeaf {
            let widStr = windowID.map { "wid: \($0)" } ?? "empty"
            let titleStr = windowInfo?.title.map { " \"\($0)\"" } ?? ""
            return "LeafNode(\(widStr)\(titleStr), rect: \(rect))"
        } else {
            let splitStr = splitType.map { "\($0.rawValue)" } ?? "none"
            return "ContainerNode(split: .\(splitStr), ratio: \(String(format: "%.2f", splitRatio)), rect: \(rect))"
        }
    }
}
