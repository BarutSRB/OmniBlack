import Foundation
import CoreGraphics

// =============================================================================
// MARK: - NiriWindowNode
// =============================================================================

/// Represents a managed window node within a Niri column layout.
/// Tracks sizing bounds, optional fixed height, and relative weight for vertical distribution.
public struct NiriWindowNode: Sendable, Hashable, Equatable, Codable, Identifiable {
    /// 32-bit WindowServer window identifier.
    public let id: WindowID

    /// Optional minimum height in points.
    public var minHeight: CGFloat?

    /// Optional maximum height in points.
    public var maxHeight: CGFloat?

    /// Optional fixed height in points. When specified, Pass 1 allocates this height.
    public var fixedHeight: CGFloat?

    /// Relative weight used for Pass 2 auto-height distribution (default: 1.0).
    public var weight: Double

    public init(
        id: WindowID,
        minHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        fixedHeight: CGFloat? = nil,
        weight: Double = 1.0
    ) {
        self.id = id
        self.minHeight = minHeight.map { max(1.0, $0) }
        self.maxHeight = maxHeight.map { max(1.0, $0) }
        self.fixedHeight = fixedHeight.map { max(1.0, $0) }
        self.weight = max(0.0001, weight)
    }
}
