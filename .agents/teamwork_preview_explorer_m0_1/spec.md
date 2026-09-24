# Technical Specification: `Sources/OmniCore/WindowVisualTransform.swift`

**Target Milestone:** M0 — Diagnostic Probes & Transform Semantics Validation  
**Feature:** WindowVisualTransform (Feature 1, PROJECT.md §R0)  
**Author:** teamwork_preview_explorer_m0_1  
**Date:** 2026-09-19  
**Parent Orchestrator:** 8653fecb-0ead-471b-a436-434589bc065e  

---

## 1. Executive Summary & Problem Background

In macOS window management, OmniBlack acts as a compositor coordinator and Universal Owner via private `SkyLight.framework` SPIs (`SLSTransactionSetWindowTransform`, `SLSTransactionSetWindowLockedBounds`). Managed application windows belong to foreign processes, and their physical geometry (as reported by AppKit and Accessibility / AX) is distinct from their visually presented geometry on the display compositor.

During previous milestones, a critical bug caused windows to jump or clip to screen origin `(0, 0)` upon layout settlement:
- In macOS WindowServer's default compositor path (`SLSTransactionSetWindowTransform`), the 2D affine transform matrix $M$ maps **Global Screen Coordinates to Window-Local Surface Coordinates** ($\mathbf{p}_{\text{surface}} = M \cdot \mathbf{p}_{\text{screen}}$).
- Prior implementations assumed that an unscaled, resting window should receive `CGAffineTransform.identity`.
- Committing `.identity` ($tx=0, ty=0$) forces global screen coordinate $(0, 0)$ to sample backing surface $(0, 0)$. A resting window at screen position $(800, 400)$ is then sampled at surface offset $(800, 400)$, which lies completely outside the window's backing store, causing black surfaces, clipping, or snapping to the top-left of the display.
- For a resting window with screen frame origin $(x_p, y_p)$, the resting transform **must always** be $\text{Translation}(-x_p, -y_p)$. It must **never** be `.identity`.

`WindowVisualTransform` encapsulates all coordinate transformations, supports both `.absolute` (native WindowServer) and `.relativeToFrame` (virtualized/fallback) semantics, implements safe degenerate rect handling, and guarantees 100% Swift 6 strict concurrency compliance.

---

## 2. Coordinate Spaces & Mathematical Derivations

### 2.1 Coordinate Systems Definition

1. **Global Screen Space ($S$)**:
   - Origin $(0, 0)$ is at the top-left of the primary display.
   - Points are denoted $\mathbf{p}_{\text{screen}} = (x_s, y_s, 1)^T$.
   - The window's physical frame on screen is $F_{\text{phys}} = (x_p, y_p, w_p, h_p)$.
   - The window's visually presented frame on screen is $F_{\text{pres}} = (x_v, y_v, w_v, h_v)$.

2. **Window Surface Space ($L$)**:
   - Origin $(0, 0)$ is at the top-left of the backing store texture.
   - Points are denoted $\mathbf{p}_{\text{surface}} = (u, v, 1)^T$.
   - Dimensions are $W_{\text{surf}} \times H_{\text{surf}}$ (typically equal to $w_p \times h_p$, or specified by `physicalSize` for oversized windows constrained by `kAXMinimumWindowSize`).
   - Valid texture domain: $0 \le u \le W_{\text{surf}}$, $0 \le v \le H_{\text{surf}}$.

3. **Frame-Relative Space ($R$)**:
   - Origin $(0, 0)$ is at the top-left of the window's physical frame on screen.
   - Points represent displacements relative to $(x_p, y_p)$.

---

### 2.2 Mathematical Derivation: Absolute Semantics (`.absolute`)

WindowServer renders each pixel on screen by sampling the surface according to:
$$\begin{bmatrix} u \\ v \\ 1 \end{bmatrix} = M_{\text{abs}} \begin{bmatrix} x_s \\ y_s \\ 1 \end{bmatrix}$$

where $M_{\text{abs}}$ in CoreGraphics affine form is:
$$\begin{bmatrix} x' & y' & 1 \end{bmatrix} = \begin{bmatrix} x & y & 1 \end{bmatrix} \begin{bmatrix} a & b & 0 \\ c & d & 0 \\ tx & ty & 1 \end{bmatrix}$$
$$u = a \cdot x_s + c \cdot y_s + tx, \quad v = b \cdot x_s + d \cdot y_s + ty$$

#### A. In-Flight Visual Transform
Given presented rect $F_{\text{pres}} = (x_v, y_v, w_v, h_v)$ and surface dimensions $(W_{\text{surf}}, H_{\text{surf}})$:
- The top-left presented screen coordinate $(x_v, y_v)$ must sample the surface top-left $(0, 0)$:
  $$u(x_v, y_v) = 0 \implies a \cdot x_v + tx = 0 \implies tx = -a \cdot x_v$$
  $$v(x_v, y_v) = 0 \implies d \cdot y_v + ty = 0 \implies ty = -d \cdot y_v$$
- The bottom-right presented screen coordinate $(x_v + w_v, y_v + h_v)$ must sample the surface bottom-right $(W_{\text{surf}}, H_{\text{surf}})$:
  $$u(x_v + w_v, y_v) = W_{\text{surf}} \implies a \cdot (x_v + w_v) + tx = W_{\text{surf}} \implies a \cdot w_v = W_{\text{surf}} \implies a = \frac{W_{\text{surf}}}{w_v}$$
  $$v(x_v, y_v + h_v) = H_{\text{surf}} \implies d \cdot (y_v + h_v) + ty = H_{\text{surf}} \implies d \cdot h_v = H_{\text{surf}} \implies d = \frac{H_{\text{surf}}}{h_v}$$

With zero rotation ($b = 0, c = 0$), let the scale ratios be:
$$s_x = \frac{W_{\text{surf}}}{w_v}, \quad s_y = \frac{H_{\text{surf}}}{h_v}$$

Then:
$$tx = -s_x \cdot x_v, \quad ty = -s_y \cdot y_v$$

In matrix form:
$$M_{\text{abs}} = \begin{bmatrix} s_x & 0 & -s_x \cdot x_v \\ 0 & s_y & -s_y \cdot y_v \\ 0 & 0 & 1 \end{bmatrix}$$

Notice that in CoreGraphics, this is factored as:
$$M_{\text{abs}} = \text{Translation}(-x_v, -y_v) \times \text{Scale}(s_x, s_y)$$
In Swift `CGAffineTransform`:
```swift
CGAffineTransform(translationX: -x_v, y: -y_v)
    .concatenating(CGAffineTransform(scaleX: sx, y: sy))
```

#### B. Resting Window Invariant
At rest, $F_{\text{pres}} = F_{\text{phys}} = (x_p, y_p, w_p, h_p)$.
If the window is not oversized ($W_{\text{surf}} = w_p, H_{\text{surf}} = h_p$):
$$s_x = \frac{w_p}{w_p} = 1.0, \quad s_y = \frac{h_p}{h_p} = 1.0$$
$$tx = -1.0 \cdot x_p = -x_p, \quad ty = -1.0 \cdot y_p = -y_p$$

$$M_{\text{resting, abs}} = \begin{bmatrix} 1 & 0 & -x_p \\ 0 & 1 & -y_p \\ 0 & 0 & 1 \end{bmatrix} = \text{Translation}(-x_p, -y_p)$$

If the window is oversized ($W_{\text{surf}} > w_p$ or $H_{\text{surf}} > h_p$):
$$s_x = \frac{W_{\text{surf}}}{w_p}, \quad s_y = \frac{H_{\text{surf}}}{h_p}$$
$$M_{\text{resting, abs}} = \text{Translation}(-x_p, -y_p) \times \text{Scale}(s_x, s_y)$$

**Fundamental Invariant:** In `.absolute` semantics, $M_{\text{resting, abs}}$ **NEVER** equals `CGAffineTransform.identity` for any window whose origin is non-zero ($x_p \ne 0 \lor y_p \ne 0$).

---

### 2.3 Mathematical Derivation: Relative Semantics (`.relativeToFrame`)

In `.relativeToFrame` semantics, the host compositor implicitly offsets rendering by the physical frame origin $(x_p, y_p)$. The affine transform maps surface coordinates to local offsets within the frame:
$$\mathbf{p}_{\text{frame}} = M_{\text{rel}} \cdot \mathbf{p}_{\text{surface}}$$

#### A. In-Flight Visual Transform
- Relative translation:
  $$dx = x_v - x_p, \quad dy = y_v - y_p$$
- Scale from backing store to presented size:
  $$s_x = \frac{w_v}{W_{\text{surf}}}, \quad s_y = \frac{h_v}{H_{\text{surf}}}$$

Surface coordinates are scaled first, then translated by $(dx, dy)$:
$$M_{\text{rel}} = \text{Scale}(s_x, s_y) \times \text{Translation}(dx, dy)$$
In Swift `CGAffineTransform`:
```swift
CGAffineTransform(scaleX: sx, y: sy)
    .concatenating(CGAffineTransform(translationX: dx, y: dy))
```

#### B. Resting Window
At rest, $x_v = x_p \implies dx = 0$, $y_v = y_p \implies dy = 0$.
If unscaled ($W_{\text{surf}} = w_p, H_{\text{surf}} = h_p$):
$$s_x = 1.0, \quad s_y = 1.0$$
$$M_{\text{resting, rel}} = \text{Scale}(1, 1) \times \text{Translation}(0, 0) = \mathbf{I} = \text{CGAffineTransform.identity}$$

If oversized ($W_{\text{surf}} > w_p$):
$$s_x = \frac{w_p}{W_{\text{surf}}}, \quad s_y = \frac{h_p}{H_{\text{surf}}}$$
$$M_{\text{resting, rel}} = \text{CGAffineTransform(scaleX: sx, y: sy)}$$

---

### 2.4 Mathematical Formulation of `concat(translation:scale:)`

Matrix multiplication is non-commutative ($A \times B \ne B \times A$).

#### In `.absolute` Semantics:
1. First, translate screen coordinates to the window origin: $(x_s, y_s) \to (x_s - x_v, y_s - y_v)$.
2. Second, scale by $(s_x, s_y)$: $(x_s - x_v, y_s - y_v) \to (s_x(x_s - x_v), s_y(y_s - y_v))$.

Matrix product:
$$\begin{bmatrix} 1 & 0 & tx \\ 0 & 1 & ty \\ 0 & 0 & 1 \end{bmatrix} \begin{bmatrix} sx & 0 & 0 \\ 0 & sy & 0 \\ 0 & 0 & 1 \end{bmatrix} = \begin{bmatrix} sx & 0 & sx \cdot tx \\ 0 & sy & sy \cdot ty \\ 0 & 0 & 1 \end{bmatrix}$$
where $tx = -x_v, ty = -y_v$.
Resulting in $tx_{\text{final}} = -sx \cdot x_v$ and $ty_{\text{final}} = -sy \cdot y_v$.

**Error Mode if Reversed ($S \times T$):**
$$\begin{bmatrix} sx & 0 & 0 \\ 0 & sy & 0 \\ 0 & 0 & 1 \end{bmatrix} \begin{bmatrix} 1 & 0 & tx \\ 0 & 1 & ty \\ 0 & 0 & 1 \end{bmatrix} = \begin{bmatrix} sx & 0 & tx \\ 0 & sy & ty \\ 0 & 0 & 1 \end{bmatrix}$$
Applying this to $x_v$ yields:
$$x' = sx \cdot x_v - x_v = (sx - 1) x_v \ne 0$$
This causes the window to drift across the screen proportional to its absolute distance from the display origin whenever $sx \ne 1.0$!

#### In `.relativeToFrame` Semantics:
1. Scale surface coordinates: $(u, v) \to (sx \cdot u, sy \cdot v)$.
2. Translate by frame offset: $(sx \cdot u, sy \cdot v) \to (sx \cdot u + dx, sy \cdot v + dy)$.
$$\text{Scale}(sx, sy) \times \text{Translation}(dx, dy)$$

---

### 2.5 Degenerate Rect Clamping Formulation

During window creation, workspace transitions, tab cycling, or animations, windows may momentarily possess:
- Zero width/height: `CGRect.zero`
- Negative dimensions: `width < 0` or `height < 0` (e.g. from margin/inset over-subtraction)
- Non-finite components: `NaN`, `+infinity`, `-infinity`

Unchecked division by zero (`physW / presented.width`) produces `+infinity` or `NaN`, which causes `SLSTransactionSetWindowTransform` to fail or freeze the WindowServer connection.

#### Clamping Invariants:
1. **Minimum Dimension**: $\delta_{\min} = 1.0$ pt (or physical pixel).
   $$\text{safeWidth} = \begin{cases} \text{width} & \text{if } \text{width.isFinite} \land \text{width} \ge \delta_{\min} \\ \delta_{\min} & \text{otherwise} \end{cases}$$
2. **Safe Origin**:
   $$\text{safeOriginX} = \text{x.isFinite} ? x : 0.0, \quad \text{safeOriginY} = \text{y.isFinite} ? y : 0.0$$
3. **Scale Clamping**:
   $$s_{\min} = 0.001, \quad s_{\max} = 1000.0$$
   $$\text{safeScale}(s) = \begin{cases} \max(s_{\min}, \min(s_{\max}, s)) & \text{if } s\text{.isFinite} \\ 1.0 & \text{otherwise} \end{cases}$$

---

## 3. Exact Swift 6 Type Specification

```swift
import Foundation
import CoreGraphics

// MARK: - TransformSemantics

/// Specifies the coordinate space mapping convention used by the compositor.
@frozen
public enum TransformSemantics: Sendable, Equatable, Hashable, CaseIterable, CustomStringConvertible {
    /// Native macOS WindowServer compositor semantics:
    /// Maps global screen coordinates to window-local surface coordinates (Screen -> Surface).
    /// Resting transform is Translation(-frame.origin.x, -frame.origin.y) and NEVER .identity.
    case absolute

    /// Localized or virtualized frame-relative semantics:
    /// Maps window-local surface coordinates to offsets relative to the window's physical frame (Surface -> Frame).
    /// Resting transform is .identity (or downscale ratio for oversized windows).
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
/// Strictly immutable and thread-safe under Swift 6 strict concurrency checks.
public struct WindowVisualTransform: Sendable, Equatable {

    // MARK: - Constants

    /// Minimum allowable dimension for width and height to prevent division-by-zero singularities.
    public static let minimumDimension: CGFloat = 1.0

    /// Minimum allowable affine scale factor to prevent matrix collapse.
    public static let minimumScale: CGFloat = 0.001

    /// Maximum allowable affine scale factor to prevent floating-point overflow.
    public static let maximumScale: CGFloat = 1000.0

    // MARK: - Properties

    /// The coordinate semantics governing transform calculations.
    public let semantics: TransformSemantics

    // MARK: - Initialization

    /// Initializes a transformer with the specified semantics (defaults to `.absolute`).
    public init(semantics: TransformSemantics = .absolute) {
        self.semantics = semantics
    }

    // MARK: - Safety Clamping Helpers

    /// Clamps a rectangle to guarantee finite origins and strictly positive dimensions.
    public static func safeRect(_ rect: CGRect, minimumDimension: CGFloat = minimumDimension) -> CGRect {
        let minDim = max(1e-6, minimumDimension)
        let x = rect.origin.x.isFinite ? rect.origin.x : 0.0
        let y = rect.origin.y.isFinite ? rect.origin.y : 0.0
        let w = (rect.size.width.isFinite && rect.size.width >= minDim) ? rect.size.width : minDim
        let h = (rect.size.height.isFinite && rect.size.height >= minDim) ? rect.size.height : minDim
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Clamps a size to guarantee strictly positive dimensions.
    public static func safeSize(_ size: CGSize, minimumDimension: CGFloat = minimumDimension) -> CGSize {
        let minDim = max(1e-6, minimumDimension)
        let w = (size.width.isFinite && size.width >= minDim) ? size.width : minDim
        let h = (size.height.isFinite && size.height >= minDim) ? size.height : minDim
        return CGSize(width: w, height: h)
    }

    /// Clamps scale factors to stay within `[minimumScale, maximumScale]`.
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
        semantics: TransformSemantics = .absolute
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
        semantics: TransformSemantics = .absolute
    ) -> CGAffineTransform {
        concat(translation: CGPoint(x: tx, y: ty), scale: CGSize(width: sx, height: sy), semantics: semantics)
    }

    // MARK: - Core Static API

    /// Computes the affine transform for a window presented at `presentedRect` given its physical frame and backing size.
    public static func screenTransform(
        forPresentedRect presentedRect: CGRect,
        physicalRect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) -> CGAffineTransform {
        let safePresented = safeRect(presentedRect)
        let safePhysical = safeRect(physicalRect)
        let backingSize = safeSize(physicalSize ?? safePhysical.size)

        switch semantics {
        case .absolute:
            // Scale ratio: surface pixels per presented screen point
            let rawSX = backingSize.width / safePresented.width
            let rawSY = backingSize.height / safePresented.height
            let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

            return concat(
                translation: CGPoint(x: -safePresented.origin.x, y: -safePresented.origin.y),
                scale: CGSize(width: sx, height: sy),
                semantics: .absolute
            )

        case .relativeToFrame:
            // Scale ratio: presented screen points per surface pixel
            let rawSX = safePresented.width / backingSize.width
            let rawSY = safePresented.height / backingSize.height
            let (sx, sy) = safeScale(scaleX: rawSX, scaleY: rawSY)

            let dx = safePresented.origin.x - safePhysical.origin.x
            let dy = safePresented.origin.y - safePhysical.origin.y

            return concat(
                translation: CGPoint(x: dx, y: dy),
                scale: CGSize(width: sx, height: sy),
                semantics: .relativeToFrame
            )
        }
    }

    /// Computes the resting transform for a window at rest at `physicalRect`.
    ///
    /// In `.absolute` semantics, this maps the screen origin to the window-local surface origin:
    /// `Translation(-physicalRect.origin.x, -physicalRect.origin.y)` and NEVER `.identity`.
    public static func restingTransform(
        forPhysicalRect physicalRect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) -> CGAffineTransform {
        // Resting transform is equivalent to screenTransform where presentedRect == physicalRect
        screenTransform(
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
        semantics: TransformSemantics = .absolute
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
        semantics: TransformSemantics = .absolute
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
}
```

---

## 4. Integration Blueprint Across Modules

### 4.1 WindowTransactionContext Integration (`Sources/OmniCore/WindowTransaction.swift`)

Extend `WindowTransactionContext` to replace legacy `.identity` calls with `WindowVisualTransform`:

```swift
extension WindowTransactionContext {

    /// Sets the in-flight visual transform to present a window at `visual` given its physical frame `real`.
    public mutating func setVisualFrame(
        wid: UInt32,
        visual: CGRect,
        real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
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
        semantics: TransformSemantics = .absolute
    ) {
        setLockedBounds(wid: wid, bounds: frame)
        let tx = WindowVisualTransform.restingTransform(
            forPhysicalRect: frame,
            physicalSize: physicalSize,
            semantics: semantics
        )
        setTransform(wid: wid, transform: tx)
    }

    /// Refactored setTile: locks bounds to targetBounds and applies resting transform
    /// with hardware downscale if physicalSize exceeds bounds.
    public mutating func setTile(
        wid: UInt32,
        targetBounds: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) {
        setRestingFrame(wid: wid, frame: targetBounds, physicalSize: physicalSize, semantics: semantics)
    }
}
```

---

### 4.2 Compositor Display Link Loop (`Sources/OmniCore/CompositorAnimationLoop.swift`)

In `CompositorAnimationLoop.step(dt:)`:
1. Calculate live `visualRect` for each in-flight window from `physicsEngine`.
2. Retrieve the target physical frame `realRect = realFrames[wid] ?? visualRect`.
3. In a single `SLSTransaction`:
   - Commit `txn.setVisualFrame(wid: wid, visual: visualRect, real: realRect, physicalSize: sizes[wid])`.
   - If the window is focused, calculate the hardware border surface frame via `BorderGeometry.resolve(windowFrame: visualRect, ...)` and commit `txn.setVisualFrame(wid: borderWID, visual: borderVisualRect, real: borderRealRect)` in the same batch.
4. When a window's animation settles:
   - Commit `txn.setRestingFrame(wid: wid, frame: targetRect, physicalSize: sizes[wid])`.

---

### 4.3 Zero-Snap Layout Pipeline (`Sources/OmniCore/LiveWindowManager.swift`)

Eliminate the unconditional snap in `LiveWindowManager.swift:1272`:
1. **Stage 1 (Pre-commit Visual Frame)**:
   Before triggering the AX frame write, commit:
   `txn.setVisualFrame(wid: wid, visual: currentRect, real: targetRect)`.
   WindowServer immediately maps the new physical frame back to where the window currently appears, preventing any frame 0 jump.
2. **Stage 2 (Single AX Write)**:
   Invoke `applyPhysicalFrame(wid: wid, pid: pid, targetBounds: targetRect)`.
3. **Stage 3 (Register Spring Goal)**:
   `physicsEngine.animateWindow(wid, from: currentRect, to: targetRect)`. Do **not** commit `setTile(final)`.
4. **Stage 4 (120Hz Animation)**:
   `CompositorAnimationLoop` ticks and updates `setVisualFrame`.
5. **Stage 5 (Settle Finalization)**:
   On settlement hook: `txn.setRestingFrame(wid: wid, frame: targetRect)`.
6. **Daemon Lifecycle**:
   Implement `commitRestingGeometry()` during startup and shutdown to ensure all managed windows have clean resting transforms applied.

---

### 4.4 Diagnostic Probe CLI (`omniblackd --probe-primitives`)

Implement in `Sources/omniblackd/main.swift`:
1. Authenticate with WindowServer and claim Universal Owner status.
2. Select target window (or create an `NSPanel` at `(500, 300, 400, 300)`).
3. **Probe 1**: Apply `WindowVisualTransform.restingTransform(forPhysicalRect: frame, semantics: .absolute)`:
   - Transform is `Translation(-500, -300)`.
   - Verify window renders perfectly at screen location `(500, 300)`.
4. **Probe 2**: Apply `WindowVisualTransform.concat(translation: CGPoint(x: -500, y: -300), scale: CGSize(width: 2, height: 2), semantics: .absolute)`:
   - Verify window scales by $2\times$ anchored at `(500, 300)`.
5. **Probe 3**: Reset to resting transform.

---

## 5. Comprehensive Unit Test Plan: `WindowVisualTransformTests`

Create `Tests/OmniCoreTests/WindowVisualTransformTests.swift`:

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore: WindowVisualTransform Unit Tests", .serialized)
struct WindowVisualTransformTests: Sendable {

    // MARK: - Test 1: Absolute Semantics Resting Transform
    @Test("Absolute semantics resting transform must produce Translation(-x, -y) and NEVER .identity")
    func testAbsoluteRestingTransformNeverIdentity() {
        let frame = CGRect(x: 500, y: 300, width: 800, height: 600)
        let tx = WindowVisualTransform.restingTransform(forPhysicalRect: frame, semantics: .absolute)

        #expect(tx != .identity)
        #expect(abs(tx.a - 1.0) < 1e-6)
        #expect(abs(tx.d - 1.0) < 1e-6)
        #expect(abs(tx.b) < 1e-6)
        #expect(abs(tx.c) < 1e-6)
        #expect(abs(tx.tx - (-500.0)) < 1e-6)
        #expect(abs(tx.ty - (-300.0)) < 1e-6)

        // Coordinate verification: Screen (500, 300) must map to surface (0, 0)
        let surfaceOrigin = CGPoint(x: 500, y: 300).applying(tx)
        #expect(abs(surfaceOrigin.x) < 1e-6)
        #expect(abs(surfaceOrigin.y) < 1e-6)

        // Bottom right (1300, 900) must map to surface (800, 600)
        let surfaceBR = CGPoint(x: 1300, y: 900).applying(tx)
        #expect(abs(surfaceBR.x - 800.0) < 1e-6)
        #expect(abs(surfaceBR.y - 600.0) < 1e-6)
    }

    // MARK: - Test 2: Relative Semantics Resting Transform
    @Test("Relative to frame semantics resting transform must produce .identity")
    func testRelativeRestingTransformIsIdentity() {
        let frame = CGRect(x: 500, y: 300, width: 800, height: 600)
        let tx = WindowVisualTransform.restingTransform(forPhysicalRect: frame, semantics: .relativeToFrame)

        #expect(tx == .identity)
        #expect(tx.tx == 0.0)
        #expect(tx.ty == 0.0)
    }

    // MARK: - Test 3: Absolute Semantics In-Flight Presentation Mapping
    @Test("Absolute semantics in-flight transform correctly scales and translates")
    func testAbsoluteInFlightTransform() {
        let physical = CGRect(x: 800, y: 400, width: 600, height: 400)
        let presented = CGRect(x: 200, y: 100, width: 300, height: 200)

        // Presented is half size on screen -> surface pixels per screen point = 600/300 = 2.0
        let tx = WindowVisualTransform.screenTransform(
            forPresentedRect: presented,
            physicalRect: physical,
            semantics: .absolute
        )

        #expect(abs(tx.a - 2.0) < 1e-6)
        #expect(abs(tx.d - 2.0) < 1e-6)
        #expect(abs(tx.tx - (-400.0)) < 1e-6) // -sx * x_v = -2.0 * 200 = -400
        #expect(abs(tx.ty - (-200.0)) < 1e-6) // -sy * y_v = -2.0 * 100 = -200

        // Screen top-left (200, 100) -> Surface (0, 0)
        let surfTL = CGPoint(x: 200, y: 100).applying(tx)
        #expect(abs(surfTL.x) < 1e-6)
        #expect(abs(surfTL.y) < 1e-6)

        // Screen bottom-right (500, 300) -> Surface (600, 400)
        let surfBR = CGPoint(x: 500, y: 300).applying(tx)
        #expect(abs(surfBR.x - 600.0) < 1e-6)
        #expect(abs(surfBR.y - 400.0) < 1e-6)
    }

    // MARK: - Test 4: Concat Order Invariant
    @Test("Concat order matches semantics multiplication order")
    func testConcatOrderInvariant() {
        let translation = CGPoint(x: -200, y: -100)
        let scale = CGSize(width: 2.0, height: 2.0)

        let absTx = WindowVisualTransform.concat(translation: translation, scale: scale, semantics: .absolute)
        #expect(abs(absTx.a - 2.0) < 1e-6)
        #expect(abs(absTx.d - 2.0) < 1e-6)
        #expect(abs(absTx.tx - (-400.0)) < 1e-6)
        #expect(abs(absTx.ty - (-200.0)) < 1e-6)

        let relTx = WindowVisualTransform.concat(translation: translation, scale: scale, semantics: .relativeToFrame)
        #expect(abs(relTx.a - 2.0) < 1e-6)
        #expect(abs(relTx.d - 2.0) < 1e-6)
        #expect(abs(relTx.tx - (-200.0)) < 1e-6)
        #expect(abs(relTx.ty - (-100.0)) < 1e-6)
    }

    // MARK: - Test 5: Degenerate Rect Safety Clamping
    @Test("Degenerate rects with zero, negative, NaN or Infinite dimensions are clamped safely")
    func testDegenerateRectSafety() {
        let zeroRect = CGRect.zero
        let negativeRect = CGRect(x: -100, y: -50, width: -500, height: -300)
        let nanRect = CGRect(x: CGFloat.nan, y: CGFloat.infinity, width: CGFloat.nan, height: 0)

        let txZero = WindowVisualTransform.screenTransform(forPresentedRect: zeroRect, physicalRect: zeroRect)
        #expect(!txZero.a.isNaN && !txZero.a.isInfinite && txZero.a > 0)
        #expect(!txZero.d.isNaN && !txZero.d.isInfinite && txZero.d > 0)
        #expect(!txZero.tx.isNaN && !txZero.tx.isInfinite)
        #expect(!txZero.ty.isNaN && !txZero.ty.isInfinite)

        let txNeg = WindowVisualTransform.screenTransform(forPresentedRect: negativeRect, physicalRect: negativeRect)
        #expect(!txNeg.a.isNaN && !txNeg.a.isInfinite && txNeg.a > 0)
        #expect(!txNeg.d.isNaN && !txNeg.d.isInfinite && txNeg.d > 0)

        let txNan = WindowVisualTransform.screenTransform(forPresentedRect: nanRect, physicalRect: nanRect)
        #expect(!txNan.a.isNaN && !txNan.a.isInfinite)
        #expect(!txNan.d.isNaN && !txNan.d.isInfinite)
    }

    // MARK: - Test 6: Oversized Window Hardware Downscaling
    @Test("Oversized window with physicalSize scales backing store to tile bounds")
    func testOversizedWindowHardwareDownscaling() {
        let physicalSize = CGSize(width: 3840, height: 2160)
        let tile = CGRect(x: 100, y: 100, width: 1920, height: 1080)

        let tx = WindowVisualTransform.restingTransform(
            forPhysicalRect: tile,
            physicalSize: physicalSize,
            semantics: .absolute
        )

        // sx = 3840 / 1920 = 2.0, sy = 2160 / 1080 = 2.0
        #expect(abs(tx.a - 2.0) < 1e-6)
        #expect(abs(tx.d - 2.0) < 1e-6)
        #expect(abs(tx.tx - (-200.0)) < 1e-6) // -2.0 * 100
        #expect(abs(tx.ty - (-200.0)) < 1e-6)

        // Screen (100, 100) -> Surface (0, 0)
        let origin = CGPoint(x: 100, y: 100).applying(tx)
        #expect(abs(origin.x) < 1e-6)
        #expect(abs(origin.y) < 1e-6)

        // Screen (2020, 1180) -> Surface (3840, 2160)
        let br = CGPoint(x: 2020, y: 1180).applying(tx)
        #expect(abs(br.x - 3840.0) < 1e-6)
        #expect(abs(br.y - 2160.0) < 1e-6)
    }

    // MARK: - Test 7: Swift 6 Concurrency & Sendable Value Types
    @Test("WindowVisualTransform conforms to Sendable and is strictly immutable")
    func testSendableConcurrency() async {
        let transform = WindowVisualTransform(semantics: .absolute)
        let frame = CGRect(x: 100, y: 200, width: 300, height: 400)

        let task = Task.detached { () -> CGAffineTransform in
            transform.restingTransform(forPhysicalRect: frame)
        }
        let result = await task.value
        #expect(result.tx == -100.0)
        #expect(result.ty == -200.0)
    }
}
```

---

## 6. Implementation Verification Matrix

| Acceptance Criterion | Verification Method | Target File & Line | Expected Result |
|---|---|---|---|
| **Absolute Semantics Resting Transform** | Unit Test 1 | `WindowVisualTransformTests.swift` | `tx == -origin.x, ty == -origin.y`, never `.identity` |
| **Relative Semantics Resting Transform** | Unit Test 2 | `WindowVisualTransformTests.swift` | `tx == 0, ty == 0`, is `.identity` |
| **In-Flight Coordinate Mapping** | Unit Test 3 | `WindowVisualTransformTests.swift` | $p_{\text{screen}} = (x_v, y_v) \to (0, 0)$, $p_{\text{screen}} = (x_v+w_v, y_v+h_v) \to (W_s, H_s)$ |
| **Concat Order Invariant** | Unit Test 4 | `WindowVisualTransformTests.swift` | $T \times S$ for `.absolute`, $S \times T$ for `.relative` |
| **Degenerate Rect Clamping** | Unit Test 5 | `WindowVisualTransformTests.swift` | Zero, negative, and NaN rects produce finite matrices with dimension $\ge 1.0$ |
| **Hardware Downscale Invariant** | Unit Test 6 | `WindowVisualTransformTests.swift` | Oversized window scales backing store smoothly into tile frame |
| **Swift 6 Concurrency** | Unit Test 7 & `swift build` | `Package.swift` (`.v6`, complete checks) | 0 warnings, 0 errors, full Sendable isolation |
| **WindowServer Probe Validation** | `omniblackd --probe-primitives` | CLI execution on hardware | Universal Owner claimed, `Translation(-500, -300)` verified |
