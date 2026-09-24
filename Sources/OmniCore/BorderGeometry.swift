import Foundation
import CoreGraphics

// MARK: - Pixel Snapping Extensions

extension CGRect {
    /// Returns a rectangle with coordinates aligned to the physical display pixel grid for the specified backing scale.
    ///
    /// Snaps both minimum and maximum bounds to avoid 1-pixel rounding drift at adjacent boundaries.
    public func roundedToPhysicalPixels(scale: CGFloat) -> CGRect {
        guard scale > 0,
              !scale.isNaN,
              !scale.isInfinite,
              !minX.isNaN,
              !minY.isNaN,
              !width.isNaN,
              !height.isNaN else {
            return self
        }
        let snappedMinX = (minX * scale).rounded() / scale
        let snappedMinY = (minY * scale).rounded() / scale
        let snappedMaxX = (maxX * scale).rounded() / scale
        let snappedMaxY = (maxY * scale).rounded() / scale
        return CGRect(
            x: snappedMinX,
            y: snappedMinY,
            width: max(0.0, snappedMaxX - snappedMinX),
            height: max(0.0, snappedMaxY - snappedMinY)
        )
    }
}

extension CGPoint {
    /// Returns a point aligned to the physical display pixel grid for the specified backing scale.
    public func roundedToPhysicalPixels(scale: CGFloat) -> CGPoint {
        guard scale > 0, !scale.isNaN, !scale.isInfinite, !x.isNaN, !y.isNaN else {
            return self
        }
        return CGPoint(
            x: (x * scale).rounded() / scale,
            y: (y * scale).rounded() / scale
        )
    }
}

extension CGSize {
    /// Returns a size aligned to the physical display pixel grid for the specified backing scale.
    public func roundedToPhysicalPixels(scale: CGFloat) -> CGSize {
        guard scale > 0, !scale.isNaN, !scale.isInfinite, !width.isNaN, !height.isNaN else {
            return self
        }
        return CGSize(
            width: max(0.0, (width * scale).rounded() / scale),
            height: max(0.0, (height * scale).rounded() / scale)
        )
    }
}

// MARK: - ResolvedBorderGeometry

/// Solved geometry for a hardware border overlay.
public struct ResolvedBorderGeometry: Sendable, Equatable, BitwiseCopyable {
    /// The physical-pixel-snapped screen frame of the border window surface, expanded to include clearance.
    public let surfaceFrame: CGRect

    /// The frame of the rimLayer in local view coordinates (relative to surfaceFrame origin).
    public let rimLayerFrame: CGRect

    /// Convenience alias for `rimLayerFrame` within local view bounds coordinates.
    public var rimBounds: CGRect { rimLayerFrame }

    /// The backing scale factor used for physical pixel rounding.
    public let backingScale: CGFloat

    /// The outward clearance margin in points reserved on each edge.
    public let clearance: CGFloat

    public init(
        surfaceFrame: CGRect,
        rimLayerFrame: CGRect,
        backingScale: CGFloat,
        clearance: CGFloat
    ) {
        self.surfaceFrame = surfaceFrame
        self.rimLayerFrame = rimLayerFrame
        self.backingScale = backingScale
        self.clearance = clearance
    }

    /// Zero-initialized identity border geometry.
    public static let zero = ResolvedBorderGeometry(
        surfaceFrame: .zero,
        rimLayerFrame: .zero,
        backingScale: 1.0,
        clearance: 0.0
    )
}

// MARK: - BorderGeometry Engine

/// Pure geometry engine for pixel-perfect, non-clipping window border layout.
public enum BorderGeometry {

    /// Calculates the outward clearance margin in points required to host a rim of `width`
    /// without surface clipping, rounded up to the nearest physical pixel.
    ///
    /// - Parameters:
    ///   - width: Desired border rim width in points.
    ///   - scale: Display backing scale factor (e.g. 2.0 for Retina, 1.0 for standard).
    /// - Returns: Physical-pixel-aligned clearance margin in points. Returns 0 if width <= 0 or scale <= 0.
    public static func clearance(width: CGFloat, scale: CGFloat) -> CGFloat {
        guard width > 0.0, scale > 0.0, !width.isNaN, !scale.isNaN, !width.isInfinite, !scale.isInfinite else {
            return 0.0
        }
        return (width * scale).rounded(.up) / scale
    }

    /// Resolves the complete border geometry for a target window frame, rim width, and display backing scale.
    ///
    /// Expands the surface frame outward by `clearance` on all edges so that the outer stroke
    /// of `rimLayer` is rendered entirely within the surface boundaries, preventing straight-edge clipping.
    ///
    /// - Parameters:
    ///   - windowFrame: Target window frame in screen coordinates.
    ///   - rimWidth: Border rim width in points.
    ///   - scale: Backing scale factor of the target display.
    /// - Returns: `ResolvedBorderGeometry` containing surfaceFrame, rimLayerFrame, backingScale, and clearance.
    public static func resolve(
        windowFrame: CGRect,
        rimWidth: CGFloat,
        scale: CGFloat
    ) -> ResolvedBorderGeometry {
        let safeScale = (scale > 0.0 && !scale.isNaN && !scale.isInfinite) ? scale : 1.0
        guard rimWidth > 0.0, !rimWidth.isNaN, !rimWidth.isInfinite else {
            let snapped = windowFrame.roundedToPhysicalPixels(scale: safeScale)
            return ResolvedBorderGeometry(
                surfaceFrame: snapped,
                rimLayerFrame: CGRect(origin: .zero, size: snapped.size),
                backingScale: safeScale,
                clearance: 0.0
            )
        }

        let c = clearance(width: rimWidth, scale: safeScale)
        let snappedTarget = windowFrame.roundedToPhysicalPixels(scale: safeScale)

        let surfaceOriginX = snappedTarget.minX - c
        let surfaceOriginY = snappedTarget.minY - c
        let surfaceWidth = snappedTarget.width + (2.0 * c)
        let surfaceHeight = snappedTarget.height + (2.0 * c)

        let surfaceFrame = CGRect(
            x: surfaceOriginX,
            y: surfaceOriginY,
            width: surfaceWidth,
            height: surfaceHeight
        ).roundedToPhysicalPixels(scale: safeScale)

        let rimOriginX = snappedTarget.minX - surfaceFrame.minX
        let rimOriginY = snappedTarget.minY - surfaceFrame.minY

        let rimLayerFrame = CGRect(
            x: rimOriginX,
            y: rimOriginY,
            width: snappedTarget.width,
            height: snappedTarget.height
        ).roundedToPhysicalPixels(scale: safeScale)

        return ResolvedBorderGeometry(
            surfaceFrame: surfaceFrame,
            rimLayerFrame: rimLayerFrame,
            backingScale: safeScale,
            clearance: c
        )
    }
}
