import Foundation
import CoreGraphics

// MARK: - TransformSemantics

/// Specifies the coordinate space mapping convention used by the compositor.
@frozen
public enum TransformSemantics: Sendable, Equatable, Hashable, CaseIterable, CustomStringConvertible {
    /// Native macOS WindowServer compositor semantics:
    /// Maps global screen coordinates to window-local surface coordinates (Screen -> Surface).
    /// Resting transform is Translation(-frame.origin.x, -frame.origin.y).
    case absolute

    /// Localized or virtualized frame-relative semantics:
    /// Maps window-local surface coordinates to offsets relative to the window's physical frame (Surface -> Frame).
    /// Resting transform is strictly .identity (or downscale ratio for oversized windows).
    case relativeToFrame

    public var description: String {
        switch self {
        case .absolute: return "absolute"
        case .relativeToFrame: return "relativeToFrame"
        }
    }

    public var isAbsolute: Bool { self == .absolute }
    public var isRelativeToFrame: Bool { self == .relativeToFrame }
}

// MARK: - WindowVisualTransform

/// Mathematical coordinate transformer and affine matrix generator for WindowServer window presentations.
/// Strictly immutable, Sendable, and thread-safe under Swift 6 strict concurrency checks.
public struct WindowVisualTransform: Sendable, Equatable {

    // MARK: - Constants

    /// Minimum allowable dimension for width and height in standard layout calculations.
    public static let minimumDimension: CGFloat = 1.0

    /// Safe positive dimension lower bound protecting against division-by-zero singularities.
    public static let minPositiveDimension: CGFloat = 0.001

    /// Minimum allowable affine scale factor to prevent matrix collapse.
    public static let minimumScale: CGFloat = 0.001

    /// Maximum allowable affine scale factor to prevent floating-point overflow.
    public static let maximumScale: CGFloat = 1000.0

    /// Minimum safe matrix determinant ensuring matrix invertibility.
    public static let minDeterminant: CGFloat = 1e-6

    // MARK: - Properties

    /// The coordinate semantics governing transform calculations.
    public let semantics: TransformSemantics

    // MARK: - Initialization

    /// Initializes a transformer with the specified semantics (defaults to `.relativeToFrame`).
    public init(semantics: TransformSemantics = .relativeToFrame) {
        self.semantics = semantics
    }

    // MARK: - Safety Clamping Helpers

    /// Clamps a rectangle to guarantee finite origins and strictly positive dimensions.
    public static func safeRect(_ rect: CGRect, minimumDimension: CGFloat = minPositiveDimension) -> CGRect {
        let minDim = max(1e-6, minimumDimension)
        let x = rect.origin.x.isFinite ? rect.origin.x : 0.0
        let y = rect.origin.y.isFinite ? rect.origin.y : 0.0
        let w = (rect.size.width.isFinite && rect.size.width >= minDim) ? rect.size.width : minDim
        let h = (rect.size.height.isFinite && rect.size.height >= minDim) ? rect.size.height : minDim
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Clamps a size to guarantee strictly positive dimensions.
    public static func safeSize(_ size: CGSize, minimumDimension: CGFloat = minPositiveDimension) -> CGSize {
        let minDim = max(1e-6, minimumDimension)
        let w = (size.width.isFinite && size.width >= minDim) ? size.width : minDim
        let h = (size.height.isFinite && size.height >= minDim) ? size.height : minDim
        return CGSize(width: w, height: h)
    }

    /// Clamps scale factors to stay within `[minScale, maxScale]`.
    public static func safeScale(
        scaleX: CGFloat,
        scaleY: CGFloat,
        minScale: CGFloat = minimumScale,
        maxScale: CGFloat = maximumScale
    ) -> (x: CGFloat, y: CGFloat) {
        let sx = scaleX.isFinite ? max(minScale, min(maxScale, scaleX)) : 1.0
        let sy = scaleY.isFinite ? max(minScale, min(maxScale, scaleY)) : 1.0
        return (sx, sy)
    }

    // MARK: - Concat Formulation

    /// Concatenates translation and scale in the mathematically correct order for the given semantics.
    ///
    /// - For `.absolute`: Applies translation to window origin first, then scales screen-to-surface ($T \times S$).
    /// - For `.relativeToFrame`: Applies scale to surface first, then translates relative to frame ($S \times T$).
    public static func concat(
        translation: CGPoint,
        scale: CGSize,
        semantics: TransformSemantics = .relativeToFrame
    ) -> CGAffineTransform {
        let (sx, sy) = safeScale(scaleX: scale.width, scaleY: scale.height)
        let tx = translation.x.isFinite ? translation.x : 0.0
        let ty = translation.y.isFinite ? translation.y : 0.0

        switch semantics {
        case .absolute:
            // Absolute (Screen -> Surface):
            // (x - x_v) * sx = x * sx - x_v * sx
            return CGAffineTransform(translationX: tx, y: ty)
                .concatenating(CGAffineTransform(scaleX: sx, y: sy))

        case .relativeToFrame:
            // Relative (Surface -> Frame):
            // u * sx + dx
            return CGAffineTransform(scaleX: sx, y: sy)
                .concatenating(CGAffineTransform(translationX: tx, y: ty))
        }
    }

    /// Overload accepting individual scalar components.
    public static func concat(
        translationX tx: CGFloat,
        y ty: CGFloat,
        scaleX sx: CGFloat,
        y sy: CGFloat,
        semantics: TransformSemantics = .relativeToFrame
    ) -> CGAffineTransform {
        concat(translation: CGPoint(x: tx, y: ty), scale: CGSize(width: sx, height: sy), semantics: semantics)
    }

    /// Concatenates an existing translation transform with an existing scale transform.
    /// In CoreGraphics row-vector convention, `translation.concatenating(scale)` produces $T \times S$.
    public static func concat(
        translation: CGAffineTransform,
        scale: CGAffineTransform
    ) -> CGAffineTransform {
        let combined = translation.concatenating(scale)
        // Verify determinant satisfies minDeterminant
        let det = combined.a * combined.d - combined.b * combined.c
        if abs(det) < minDeterminant {
            let (safeA, safeD) = safeScale(scaleX: combined.a, scaleY: combined.d)
            return CGAffineTransform(a: safeA, b: combined.b, c: combined.c, d: safeD, tx: combined.tx, ty: combined.ty)
        }
        return combined
    }

    // MARK: - Core Static API

    /// Computes the affine transform for a window presented at `presentedRect` given its physical frame and backing size.
    public static func screenTransform(
        forPresentedRect presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) -> CGAffineTransform {
        let safePresented = safeRect(presentedRect)
        let safePhysical = safeRect(physicalRect)
        let backingSize = safeSize(physicalSize ?? safePhysical.size)

        switch semantics {
        case .absolute:
            // Scale ratio: surface pixels per presented screen point (Screen -> Surface)
            let rawSX = backingSize.width / safePresented.width
            let rawSY = backingSize.height / safePresented.height
            let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

            return concat(
                translation: CGPoint(x: -safePresented.origin.x, y: -safePresented.origin.y),
                scale: CGSize(width: sx, height: sy),
                semantics: .absolute
            )

        case .relativeToFrame:
            // Scale ratio: presented screen points per surface pixel (Surface -> Frame)
            let rawSX = safePresented.width / backingSize.width
            let rawSY = safePresented.height / backingSize.height
            let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

            let dx = safePresented.origin.x - safePhysical.origin.x
            let dy = safePresented.origin.y - safePhysical.origin.y

            if abs(dx) < 1e-6 && abs(dy) < 1e-6 && abs(sx - 1.0) < 1e-6 && abs(sy - 1.0) < 1e-6 {
                return .identity
            }

            return concat(
                translation: CGPoint(x: dx, y: dy),
                scale: CGSize(width: sx, height: sy),
                semantics: .relativeToFrame
            )
        }
    }

    /// Computes the resting transform for a window at rest at `physicalRect`.
    ///
    /// Under `.relativeToFrame`, this is strictly `CGAffineTransform.identity` for normal-sized windows.
    public static func restingTransform(
        forPhysicalRect physicalRect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) -> CGAffineTransform {
        if semantics == .relativeToFrame {
            let safePhysical = safeRect(physicalRect)
            let backingSize = safeSize(physicalSize ?? safePhysical.size)
            if abs(backingSize.width - safePhysical.width) < 1e-6 && abs(backingSize.height - safePhysical.height) < 1e-6 {
                return .identity
            }
        }
        return screenTransform(
            forPresentedRect: physicalRect,
            physicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: semantics
        )
    }

    // MARK: - Instance Ergonomics

    public func screenTransform(
        forPresentedRect presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGAffineTransform {
        Self.screenTransform(
            forPresentedRect: presentedRect,
            physicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: self.semantics
        )
    }

    public func restingTransform(
        forPhysicalRect physicalRect: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGAffineTransform {
        Self.restingTransform(
            forPhysicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: self.semantics
        )
    }

    /// Convenience alias matching survey report nomenclature (`visual` vs `real`).
    public func visualTransform(
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGAffineTransform {
        screenTransform(forPresentedRect: visual, physicalRect: real, physicalSize: physicalSize)
    }

    /// Convenience alias matching survey report nomenclature (`frame`).
    public func restingTransform(
        frame: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGAffineTransform {
        restingTransform(forPhysicalRect: frame, physicalSize: physicalSize)
    }

    // MARK: - Coordinate Projection Utilities

    /// Maps a global screen coordinate to the corresponding point on the window's backing surface.
    public static func screenToSurface(
        point: CGPoint,
        presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) -> CGPoint {
        let tx = screenTransform(
            forPresentedRect: presentedRect,
            physicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: semantics
        )
        switch semantics {
        case .absolute:
            // Transform directly maps screen -> surface
            return point.applying(tx)
        case .relativeToFrame:
            // For relative, point is relative to physical origin, then inverted
            let safePhys = safeRect(physicalRect)
            let relPoint = CGPoint(x: point.x - safePhys.origin.x, y: point.y - safePhys.origin.y)
            let inv = tx.inverted()
            return relPoint.applying(inv)
        }
    }

    /// Maps a point on the window's backing surface to the corresponding global screen coordinate.
    public static func surfaceToScreen(
        point: CGPoint,
        presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) -> CGPoint {
        let tx = screenTransform(
            forPresentedRect: presentedRect,
            physicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: semantics
        )
        switch semantics {
        case .absolute:
            let inv = tx.inverted()
            return point.applying(inv)
        case .relativeToFrame:
            let safePhys = safeRect(physicalRect)
            let relPoint = point.applying(tx)
            return CGPoint(x: safePhys.origin.x + relPoint.x, y: safePhys.origin.y + relPoint.y)
        }
    }

    public func screenToSurface(
        point: CGPoint,
        presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGPoint {
        Self.screenToSurface(
            point: point,
            presentedRect: presentedRect,
            physicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: self.semantics
        )
    }

    public func surfaceToScreen(
        point: CGPoint,
        presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil
    ) -> CGPoint {
        Self.surfaceToScreen(
            point: point,
            presentedRect: presentedRect,
            physicalRect: physicalRect,
            physicalSize: physicalSize,
            semantics: self.semantics
        )
    }
}

// MARK: - WindowTransactionContext Extensions

extension WindowTransactionContext {

    /// Sets the in-flight visual transform to present a window at `visual` given its physical frame `real`.
    public mutating func setVisualFrame(
        wid: UInt32,
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) {
        let tx = WindowVisualTransform.screenTransform(
            forPresentedRect: visual,
            physicalRect: real,
            physicalSize: physicalSize,
            semantics: semantics
        )
        setTransform(wid: wid, transform: tx)
    }

    /// Sets the resting frame of a window: atomically locks bounds to `frame` and commits
    /// the resting coordinate transform (Translation(-x, -y)).
    public mutating func setRestingFrame(
        wid: UInt32,
        frame: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .relativeToFrame
    ) {
        setLockedBounds(wid: wid, bounds: frame)
        let tx = WindowVisualTransform.restingTransform(
            forPhysicalRect: frame,
            physicalSize: physicalSize,
            semantics: semantics
        )
        setTransform(wid: wid, transform: tx)
    }
}
