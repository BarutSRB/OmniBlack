# Architecture & Implementation Specification: M1 Border Geometry, Hosting, and Atomic Ordering

**Author**: `teamwork_preview_explorer_m1_gen6_1`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Scope**: Sources/OmniCore/BorderGeometry.swift, Sources/OmniUI/HardwareBorderView.swift, Sources/OmniUI/HardwareBorderWindow.swift  
**Target Milestone**: M1 (Features 4, 5, 6, 7)  
**Date**: 2026-09-19  

---

## 1. Executive Summary

In previous revisions of OmniBlack, hardware-accelerated borders suffered from two critical visual defects:
1. **Ring Surface Clipping on Straight Edges**: The private SkyLight `CALayer.rimColor` / `CALayer.rimWidth` / `CALayer.cornerRadii` SPI draws an outer stroke centered or outside the layer's geometric boundary. Because `HardwareBorderWindow` was sized identically to the target application window (`frame = targetFrame`), the outer portion of the rim extended outside the backing surface bounds `[0, 0, width, height]` and was clipped by WindowServer at straight edges.
2. **Visual Lag and Detachment ("Gliding")**: Geometry updates in `HardwareBorderWindow` used `NSAnimationContext.runAnimationGroup` with `animator().setFrame()`. This introduced asynchronous AppKit frame interpolation that lagged behind the target window during live window resizing, window server transactions, and workspace animations. Furthermore, border z-ordering relied on standard AppKit `order(_:relativeTo:)` without synchronizing the WindowServer system level, causing the border to float above popups or be masked by foreign surfaces.

### M1 Architectural Solution
This specification establishes a mathematically exact, zero-clipping, lag-free border architecture:
1. **Pure Geometry Engine (`BorderGeometry.swift`)**:
   - `clearance(width:scale:) = ceil(w * s) / s` calculates the exact clearance required in points to accommodate the rim stroke snapped to the physical display pixel grid.
   - `CGRect.roundedToPhysicalPixels(scale:)` snaps bounding coordinates to pixel boundaries, eliminating subpixel shimmer and gaps.
   - `resolve(windowFrame:rimWidth:scale:)` computes the expanded `surfaceFrame` (outset by clearance) and the centered `rimLayerFrame` in layer-local coordinates.
2. **Dedicated `rimLayer` Hosting (`HardwareBorderView.swift`)**:
   - Isolates the rim stroke onto a dedicated `rimLayer` sublayer with `cornerCurve = .continuous` (Apple continuous squircle curvature).
   - Root `layer` acts as an unclipped, completely transparent container (`masksToBounds = false`, `backgroundColor = .clear`).
   - The rim stroke sits safely within the expanded `surfaceFrame`, completely eliminating surface clipping.
   - Smooth color fade using `CABasicAnimation` without implicit CALayer action leaks.
3. **Synchronous Floating Panel (`HardwareBorderWindow.swift`)**:
   - Migrates `HardwareBorderWindow` from `NSWindow` to a lightweight `NSPanel` (`[.borderless, .nonactivatingPanel]`, `isFloatingPanel = true`).
   - Tracks both logical `windowFrame` and physical `surfaceFrame`. Positions the window synchronously (`frame = surfaceFrame`) with zero `NSAnimationContext` glide.
   - Implements `reorder(mode:targetWindowID:)` via `SLSTransactionSetWindowSystemLevel` and `SLSTransactionOrderWindow` to position the border atomically below (or above) the target window at the target's exact WindowServer system level.
   - Locks target-border movement groups via `CGSAddWindowToWindowMovementGroup`.

---

## 2. Component 1: `Sources/OmniCore/BorderGeometry.swift`

### 2.1 Theoretical Foundation & Mathematical Derivations

#### 2.1.1 Clearance Function
When a stroke of width $w > 0$ points is drawn along or outside a layer's perimeter on a screen with backing scale $s > 0$ (where $s = 2.0$ for Retina displays, $s = 1.0$ for standard displays), the stroke extends outward by up to $w$ points. To prevent fractional display pixel distortion, the outward clearance margin $c(w, s)$ must correspond to an integer number of physical display pixels:

$$c(w, s) = \begin{cases} 0 & \text{if } w \le 0 \text{ or } s \le 0 \text{ or } w.\text{isNaN} \text{ or } s.\text{isNaN} \\ \frac{\lceil w \cdot s \rceil}{s} & \text{otherwise} \end{cases}$$

**Numerical Verification**:
- Retina ($s = 2.0$), $w = 2.5\text{ pt}$:  
  $\lceil 2.5 \times 2.0 \rceil / 2.0 = \lceil 5.0 \rceil / 2.0 = 5.0 / 2.0 = 2.5\text{ pt}$ (5 physical pixels).
- Retina ($s = 2.0$), $w = 2.3\text{ pt}$:  
  $\lceil 2.3 \times 2.0 \rceil / 2.0 = \lceil 4.6 \rceil / 2.0 = 5.0 / 2.0 = 2.5\text{ pt}$ (5 physical pixels).
- Non-Retina ($s = 1.0$), $w = 2.3\text{ pt}$:  
  $\lceil 2.3 \times 1.0 \rceil / 1.0 = \lceil 2.3 \rceil / 1.0 = 3.0 / 1.0 = 3.0\text{ pt}$ (3 physical pixels).
- Zero width ($w = 0.0\text{ pt}$):  
  $c(0.0, 2.0) = 0.0\text{ pt}$.
- Negative / invalid width ($w = -1.0\text{ pt}$):  
  $c(-1.0, 2.0) = 0.0\text{ pt}$.

#### 2.1.2 Physical Pixel Rounding (`roundedToPhysicalPixels`)
Rounding only the `origin` and `size` independently can cause rounding skew where adjacent tiles disagree on their shared boundary. Snapping both the minimum and maximum boundaries ($\text{minX}$, $\text{maxX}$, $\text{minY}$, $\text{maxY}$) guarantees that all outer coordinates align identically:

$$\text{snap}(v, s) = \frac{\text{round}(v \cdot s)}{s}$$
$$\text{minX}' = \text{snap}(\text{minX}, s), \quad \text{maxX}' = \text{snap}(\text{maxX}, s)$$
$$\text{minY}' = \text{snap}(\text{minY}, s), \quad \text{maxY}' = \text{snap}(\text{maxY}, s)$$
$$\text{width}' = \max(0, \text{maxX}' - \text{minX}'), \quad \text{height}' = \max(0, \text{maxY}' - \text{minY}')$$

#### 2.1.3 Geometry Resolution & Exact Alignment Invariant
Given target window frame $W$ in screen coordinates, rim width $w$, and backing scale $s$:
1. Compute clearance $c = c(w, s)$.
2. Snap target window frame: $W' = W.\text{roundedToPhysicalPixels}(s)$.
3. Outset screen surface frame for the hosting window:
   $$S = \text{CGRect}(x: W'.\text{minX} - c, \; y: W'.\text{minY} - c, \; \text{width}: W'.\text{width} + 2c, \; \text{height}: W'.\text{height} + 2c).\text{roundedToPhysicalPixels}(s)$$
4. Compute layer-local frame for `rimLayer`:
   $$R = \text{CGRect}(x: W'.\text{minX} - S.\text{minX}, \; y: W'.\text{minY} - S.\text{minY}, \; \text{width}: W'.\text{width}, \; \text{height}: W'.\text{height}).\text{roundedToPhysicalPixels}(s)$$

**Exact Coordinate Cancellation Proof**:
Notice that when $S$ and $R$ are positioned:
$$\text{Absolute Screen Position of } rimLayer = S.\text{origin} + R.\text{origin} = S.\text{origin} + (W'.\text{origin} - S.\text{origin}) = W'.\text{origin}$$
$$\text{Size of } rimLayer = W'.\text{size}$$
The rim layer aligns with the target window with zero subpixel jitter. Furthermore, because $R.\text{origin} = (c, c)$ and $S.\text{size} = W'.\text{size} + (2c, 2c)$, the rim layer is surrounded on all four sides by a margin of exactly $c$ points. The outer stroke (width $w \le c$) is completely enveloped within the surface frame $S$.

### 2.2 Complete Implementation: `Sources/OmniCore/BorderGeometry.swift`

```swift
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
public struct ResolvedBorderGeometry: Sendable, Equatable {
    /// The physical-pixel-snapped screen frame of the border window surface, expanded to include clearance.
    public let surfaceFrame: CGRect

    /// The frame of the rimLayer in local view coordinates (relative to surfaceFrame origin).
    public let rimLayerFrame: CGRect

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
```

---

## 3. Component 2: `Sources/OmniUI/HardwareBorderView.swift`

### 3.1 Architectural Redesign

1. **Extraction of `HardwareBorderWindow`**:
   `HardwareBorderWindow` is decoupled from `HardwareBorderView.swift` and placed into its own dedicated source file `Sources/OmniUI/HardwareBorderWindow.swift`. `HardwareBorderView.swift` focuses strictly on the view layer and styling transitions.

2. **Dedicated `rimLayer` Sublayer**:
   - The view's root layer (`self.layer`) acts purely as a non-clipping, transparent container:
     - `self.wantsLayer = true`
     - `layer.masksToBounds = false`
     - `layer.backgroundColor = .clear`
     - `layer.borderWidth = 0.0`
   - A dedicated sublayer `public let rimLayer: CALayer = CALayer()` is instantiated and hosted inside `layer`:
     - `rimLayer.masksToBounds = false`
     - `rimLayer.cornerCurve = .continuous`
     - When `omniwm_layer_border_available()` is active, `rimLayer.rimColor`, `rimLayer.rimWidth`, and `rimLayer.rimOpacity` are configured on `rimLayer`.
     - When running in fallback mode, `rimLayer.borderColor`, `rimLayer.borderWidth`, and `rimLayer.opacity` are configured on `rimLayer`.
   - **Zero Clipping Guarantee**: Because `rimLayer.frame` is inset by `clearance` inside the expanded `surfaceFrame`, the outer rim stroke drawn by CoreAnimation remains strictly inside the view bounds.

3. **Smooth Color Transition Animations**:
   - `applyStyles(animated: Bool)` uses `CABasicAnimation` for color and opacity fades (duration 0.15s, `.easeOut`).
   - Implicit CALayer actions during frame updates are disabled via `CATransaction.setDisableActions(true)`, ensuring crisp, lag-free repositioning without ghosting.

### 3.2 Complete Implementation: `Sources/OmniUI/HardwareBorderView.swift`

```swift
import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - BorderFocusState

/// The focus and visual styling state of a hardware border.
public enum BorderFocusState: Sendable, Equatable {
    /// Target window is actively focused and user-interactive (emerald green rim).
    case focused
    /// Target window is inactive / background (dark slate rim).
    case unfocused
    /// Custom specified border color and opacity.
    case custom(color: CGColor, opacity: Float)
}

// MARK: - HardwareBorderView

/// Custom layer-backed view that hosts a dedicated `rimLayer` for hardware-accelerated window borders.
///
/// Ensures zero edge clipping by positioning the `rimLayer` within an expanded `surfaceFrame`.
@MainActor
public final class HardwareBorderView: NSView {

    // Default visual theme colors
    public static let defaultFocusedColor = CGColor(srgbRed: 51.0 / 255.0, green: 209.0 / 255.0, blue: 122.0 / 255.0, alpha: 1.0) // Emerald Green #33D17A
    public static let defaultUnfocusedColor = CGColor(srgbRed: 30.0 / 255.0, green: 30.0 / 255.0, blue: 46.0 / 255.0, alpha: 0.8) // Dark Slate #1E1E2E
    public static let defaultRimWidth: CGFloat = 2.5
    public static let defaultCornerRadius: CGFloat = 10.0

    /// Dedicated sublayer that renders the private `CALayer.rimColor` or fallback border stroke.
    public let rimLayer: CALayer = CALayer()

    private var _focusState: BorderFocusState = .focused
    public private(set) var currentResolvedGeometry: ResolvedBorderGeometry?

    public var focusState: BorderFocusState {
        get { _focusState }
        set { updateFocusState(newValue, animated: false) }
    }

    public var focusedColor: CGColor = HardwareBorderView.defaultFocusedColor {
        didSet { applyStyles(animated: false) }
    }

    public var unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor {
        didSet { applyStyles(animated: false) }
    }

    public var rimWidth: CGFloat = HardwareBorderView.defaultRimWidth {
        didSet { applyStyles(animated: false) }
    }

    public var cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius {
        didSet { applyStyles(animated: false) }
    }

    public var cornerRadii: CACornerRadii? = nil {
        didSet { applyStyles(animated: false) }
    }

    public var borderWidth: CGFloat {
        get { rimWidth }
        set { rimWidth = newValue }
    }

    public var activeColor: CGColor {
        get { focusedColor }
        set { focusedColor = newValue }
    }

    public init(
        frame: CGRect,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor,
        focusState: BorderFocusState = .focused
    ) {
        self.cornerRadius = cornerRadius
        self.rimWidth = rimWidth
        self.focusedColor = focusedColor
        self.unfocusedColor = unfocusedColor
        self._focusState = focusState

        super.init(frame: frame)

        self.wantsLayer = true
        guard let root = self.layer else { return }
        root.masksToBounds = false
        root.backgroundColor = .clear

        rimLayer.masksToBounds = false
        rimLayer.cornerCurve = .continuous
        rimLayer.frame = bounds
        root.addSublayer(rimLayer)

        applyStyles(animated: false)
    }

    public required init?(coder: NSCoder) {
        self._focusState = .focused
        super.init(coder: coder)
        self.wantsLayer = true
        guard let root = self.layer else { return }
        root.masksToBounds = false
        root.backgroundColor = .clear

        rimLayer.masksToBounds = false
        rimLayer.cornerCurve = .continuous
        rimLayer.frame = bounds
        root.addSublayer(rimLayer)

        applyStyles(animated: false)
    }

    /// Updates the view and rimLayer frames using pre-solved `ResolvedBorderGeometry`.
    public func updateGeometry(resolved: ResolvedBorderGeometry) {
        self.currentResolvedGeometry = resolved

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.frame = CGRect(origin: .zero, size: resolved.surfaceFrame.size)
        self.rimLayer.frame = resolved.rimLayerFrame
        CATransaction.commit()
    }

    /// Smoothly updates the focus state with optional animation.
    public func updateFocusState(_ newState: BorderFocusState, animated: Bool = false) {
        let changed = (_focusState != newState)
        _focusState = newState
        if changed || animated {
            applyStyles(animated: animated)
        }
    }

    /// Applies rim or border properties to the dedicated `rimLayer`.
    public func applyStyles(animated: Bool = false) {
        let targetColor: CGColor
        let targetOpacity: Float

        switch focusState {
        case .focused:
            targetColor = focusedColor
            targetOpacity = 1.0
        case .unfocused:
            targetColor = unfocusedColor
            targetOpacity = 0.75
        case .custom(let color, let opacity):
            targetColor = color
            targetOpacity = opacity
        }

        let isHardwareAvailable = omniwm_layer_border_available()

        if animated {
            if isHardwareAvailable {
                let colorAnim = CABasicAnimation(keyPath: "rimColor")
                colorAnim.fromValue = rimLayer.presentation()?.rimColor ?? rimLayer.rimColor
                colorAnim.toValue = targetColor
                colorAnim.duration = 0.15
                colorAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                rimLayer.add(colorAnim, forKey: "rimColorAnimation")

                let opacityAnim = CABasicAnimation(keyPath: "rimOpacity")
                opacityAnim.fromValue = rimLayer.presentation()?.rimOpacity ?? rimLayer.rimOpacity
                opacityAnim.toValue = targetOpacity
                opacityAnim.duration = 0.15
                opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                rimLayer.add(opacityAnim, forKey: "rimOpacityAnimation")
            } else {
                let colorAnim = CABasicAnimation(keyPath: "borderColor")
                colorAnim.fromValue = rimLayer.presentation()?.borderColor ?? rimLayer.borderColor
                colorAnim.toValue = targetColor
                colorAnim.duration = 0.15
                colorAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                rimLayer.add(colorAnim, forKey: "borderColorAnimation")

                let opacityAnim = CABasicAnimation(keyPath: "opacity")
                opacityAnim.fromValue = rimLayer.presentation()?.opacity ?? rimLayer.opacity
                opacityAnim.toValue = targetOpacity
                opacityAnim.duration = 0.15
                opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                rimLayer.add(opacityAnim, forKey: "opacityAnimation")
            }
        } else {
            rimLayer.removeAnimation(forKey: "rimColorAnimation")
            rimLayer.removeAnimation(forKey: "rimOpacityAnimation")
            rimLayer.removeAnimation(forKey: "borderColorAnimation")
            rimLayer.removeAnimation(forKey: "opacityAnimation")
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if isHardwareAvailable {
            rimLayer.rimColor = targetColor
            rimLayer.rimWidth = Double(rimWidth)
            rimLayer.rimOpacity = targetOpacity
            if let customRadii = cornerRadii {
                rimLayer.cornerRadii = customRadii
            } else {
                rimLayer.cornerRadii = CACornerRadii(
                    topLeft: CGSize(width: cornerRadius, height: cornerRadius),
                    topRight: CGSize(width: cornerRadius, height: cornerRadius),
                    bottomRight: CGSize(width: cornerRadius, height: cornerRadius),
                    bottomLeft: CGSize(width: cornerRadius, height: cornerRadius)
                )
            }
            rimLayer.cornerCurve = .continuous
        } else {
            rimLayer.borderColor = targetColor
            rimLayer.borderWidth = rimWidth
            rimLayer.opacity = targetOpacity
            rimLayer.cornerRadius = cornerRadius
            rimLayer.cornerCurve = .continuous
        }

        CATransaction.commit()
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if currentResolvedGeometry == nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rimLayer.frame = bounds
            CATransaction.commit()
        }
    }
}

// MARK: - CGColor Hex Extension

extension CGColor {
    /// Parses a 6-digit or 8-digit hex color string (e.g. "#33D17A" or "33D17AFF").
    public static func parseHex(_ hexString: String, defaultAlpha: CGFloat = 1.0) -> CGColor? {
        var str = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.hasPrefix("#") {
            str.removeFirst()
        }
        guard str.count == 6 || str.count == 8 else { return nil }

        var rgbValue: UInt64 = 0
        guard Scanner(string: str).scanHexInt64(&rgbValue) else { return nil }

        if str.count == 6 {
            let r = CGFloat((rgbValue & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((rgbValue & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(rgbValue & 0x0000FF) / 255.0
            return CGColor(srgbRed: r, green: g, blue: b, alpha: defaultAlpha)
        } else {
            let r = CGFloat((rgbValue & 0xFF000000) >> 24) / 255.0
            let g = CGFloat((rgbValue & 0x00FF0000) >> 16) / 255.0
            let b = CGFloat((rgbValue & 0x0000FF00) >> 8) / 255.0
            let a = CGFloat(rgbValue & 0x000000FF) / 255.0
            return CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
    }
}
```

---

## 4. Component 3: `Sources/OmniUI/HardwareBorderWindow.swift`

### 4.1 Architectural Redesign

1. **Subclassing `NSPanel`**:
   `HardwareBorderWindow` subclasses `NSPanel` rather than `NSWindow`:
   - Style mask: `[.borderless, .nonactivatingPanel]`.
   - Attributes: `isFloatingPanel = true`, `becomesKeyOnlyIfNeeded = false`, `canBecomeKey = false`, `canBecomeMain = false`.
   - Level: `CGWindowLevelForKey(.floatingWindow)` default.
   - Collection behavior: `[.canJoinAllSpaces, .stationary, .ignoresCycle]`.
   - Interaction: `ignoresMouseEvents = true`, `hasShadow = false`, `isOpaque = false`, `backgroundColor = .clear`.

2. **Dual-Frame Representation**:
   - `windowFrame`: The logical frame of the target application window in screen coordinates.
   - `surfaceFrame`: The actual screen frame of the border window surface, outset by `clearance` on all four edges.
   - `backingScale`: The current screen backing scale factor.
   - Window placement: `self.setFrame(resolved.surfaceFrame, display: true)`.

3. **Eliminating `NSAnimationContext` Glide**:
   - All frame positioning (`updateFrame`) is immediate and synchronous (`setFrame(resolved.surfaceFrame, display: true)`).
   - Removed `NSAnimationContext.runAnimationGroup` and `animator().setFrame()`. Per-tick animations are driven either by WindowServer affine transforms (M2) or atomic geometry commits. Frame glide is eliminated.

4. **Atomic Reordering via `SLSTransactionOrderWindow`**:
   - `reorder(mode:targetWindowID:)` synchronizes the border window's WindowServer system level to match the target window via `OmniBridge_GetWindowLevel` and `txn.setSystemLevel(wid: borderWID, level: targetLevel)`.
   - Commits `txn.orderWindow(wid: borderWID, mode: mode, relativeTo: targetWindowID)` within an atomic `WindowServerConnection.current.withTransaction`.
   - Ordering `.below` places the border behind the target window so application contents never overlap the stroke, while the clearance margin reveals the exterior rim.
   - Ordering `.above` places the border on top when configured.

5. **WindowServer Movement Group Locking**:
   - On `attach`, registers `OmniBridge_AddWindowToWindowMovementGroup(connectionID, targetWID, borderWID)`. When the user drags the target window, WindowServer moves the border window in lockstep.
   - On `detach`, unregisters `OmniBridge_RemoveWindowFromWindowMovementGroup` and orders out.

### 4.2 Complete Implementation: `Sources/OmniUI/HardwareBorderWindow.swift`

```swift
import AppKit
import QuartzCore
import OmniBridge
import OmniCore

// MARK: - HardwareBorderWindow

/// A lightweight, non-activating floating border panel that renders hardware-accelerated
/// borders around active windows using `CALayer.rimColor` or CoreAnimation fallback.
///
/// Stores both the target `windowFrame` and the expanded `surfaceFrame`, and positions
/// synchronously without AppKit animation context glide.
@MainActor
public final class HardwareBorderWindow: NSPanel {

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public let borderView: HardwareBorderView
    public private(set) var targetWindowID: UInt32 = 0
    public var isAttached: Bool { targetWindowID != 0 }
    public var connectionID: Int32

    /// The logical bounding box of the target application window being bordered.
    public private(set) var windowFrame: CGRect = .zero

    /// The physical-pixel-snapped screen frame of this panel, expanded by clearance to prevent clipping.
    public private(set) var surfaceFrame: CGRect = .zero

    /// The backing scale factor of the screen hosting the border.
    public private(set) var backingScale: CGFloat = 2.0

    public var focusState: BorderFocusState {
        get { borderView.focusState }
        set { borderView.updateFocusState(newValue) }
    }

    public var borderWidth: CGFloat {
        get { borderView.rimWidth }
        set {
            borderView.rimWidth = newValue
            if isAttached && windowFrame != .zero {
                updateFrame(windowFrame, animated: false)
            }
        }
    }

    public var cornerRadius: CGFloat {
        get { borderView.cornerRadius }
        set {
            borderView.cornerRadius = newValue
            borderView.applyStyles(animated: false)
        }
    }

    public var cornerRadii: CACornerRadii? {
        get { borderView.cornerRadii }
        set {
            borderView.cornerRadii = newValue
            borderView.applyStyles(animated: false)
        }
    }

    public var activeColor: CGColor {
        get { borderView.focusedColor }
        set { borderView.focusedColor = newValue }
    }

    public init(
        frame: CGRect = .zero,
        connectionID: Int32 = WindowServerConnection.current.connectionID,
        cornerRadius: CGFloat = HardwareBorderView.defaultCornerRadius,
        rimWidth: CGFloat = HardwareBorderView.defaultRimWidth,
        focusedColor: CGColor = HardwareBorderView.defaultFocusedColor,
        unfocusedColor: CGColor = HardwareBorderView.defaultUnfocusedColor
    ) {
        self.connectionID = connectionID
        let scale = Self.backingScale(for: frame)
        let resolved = BorderGeometry.resolve(windowFrame: frame, rimWidth: rimWidth, scale: scale)

        self.windowFrame = frame
        self.surfaceFrame = resolved.surfaceFrame
        self.backingScale = scale

        let content = HardwareBorderView(
            frame: CGRect(origin: .zero, size: resolved.surfaceFrame.size),
            cornerRadius: cornerRadius,
            rimWidth: rimWidth,
            focusedColor: focusedColor,
            unfocusedColor: unfocusedColor
        )
        content.updateGeometry(resolved: resolved)
        self.borderView = content

        super.init(
            contentRect: resolved.surfaceFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.isReleasedWhenClosed = false
        self.level = NSWindow.Level(Int(CGWindowLevelForKey(.floatingWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        self.contentView = content
    }

    /// Attaches and binds this border window to the target window.
    ///
    /// Links the border to the target window via `CGSAddWindowToWindowMovementGroup`
    /// and orders it atomically in WindowServer at the target's system level.
    public func attach(
        to targetWID: UInt32,
        frame: CGRect,
        focusState: BorderFocusState = .focused,
        animated: Bool = false,
        orderMode: WindowOrderMode = .below
    ) {
        if isAttached && targetWindowID != targetWID {
            detach()
        }

        self.targetWindowID = targetWID
        updateFrame(frame, animated: animated)
        self.borderView.updateFocusState(focusState, animated: animated)

        // Atomically synchronize system level and order relative to target window
        reorder(mode: orderMode, targetWindowID: targetWID)

        // Lock movement group in WindowServer
        let borderWID = UInt32(self.windowNumber)
        if connectionID > 0 && targetWID > 0 && borderWID > 0 {
            _ = OmniBridge_AddWindowToWindowMovementGroup(connectionID, targetWID, borderWID)
        }
    }

    /// Detaches the border from the target window and hides it.
    public func detach() {
        let borderWID = UInt32(self.windowNumber)
        let oldTarget = targetWindowID
        self.targetWindowID = 0

        if connectionID > 0 && oldTarget > 0 && borderWID > 0 {
            _ = OmniBridge_RemoveWindowFromWindowMovementGroup(connectionID, oldTarget, borderWID)
        }

        self.orderOut(nil)
    }

    /// Updates the target window frame and synchronously repositions the border surface without AppKit glide.
    public func updateFrame(_ newFrame: CGRect, animated: Bool = false) {
        let scale = Self.backingScale(for: newFrame)
        let resolved = BorderGeometry.resolve(windowFrame: newFrame, rimWidth: borderWidth, scale: scale)

        self.windowFrame = newFrame
        self.surfaceFrame = resolved.surfaceFrame
        self.backingScale = scale

        // Synchronous immediate geometry update — NO NSAnimationContext glide
        self.setFrame(resolved.surfaceFrame, display: true)
        self.borderView.updateGeometry(resolved: resolved)

        if animated {
            self.borderView.applyStyles(animated: true)
        }
    }

    /// Orders the border window relative to the target window at the target's exact WindowServer system level.
    ///
    /// Uses `SLSTransactionSetWindowSystemLevel` and `SLSTransactionOrderWindow` for atomic ordering.
    public func reorder(mode: WindowOrderMode = .below, targetWindowID: UInt32? = nil) {
        let target = targetWindowID ?? self.targetWindowID
        guard target > 0 else {
            if mode == .out {
                self.orderOut(nil)
            } else {
                self.orderFront(nil)
            }
            return
        }

        let borderWID = UInt32(self.windowNumber)
        guard borderWID > 0 else { return }

        // 1. Fetch target window's system level from WindowServer
        var targetLevel: Int32 = 0
        let err = OmniBridge_GetWindowLevel(connectionID, target, &targetLevel)
        if err == .success {
            // 2. Commit atomic level and ordering in WindowServer transaction
            _ = try? WindowServerConnection.current.withTransaction { txn in
                txn.setSystemLevel(wid: borderWID, level: targetLevel)
                txn.orderWindow(wid: borderWID, mode: mode, relativeTo: target)
            }
        } else {
            // Fallback to standard AppKit ordering
            if mode == .above {
                self.order(.above, relativeTo: Int(target))
            } else if mode == .below {
                self.order(.below, relativeTo: Int(target))
            } else {
                self.orderOut(nil)
            }
        }
    }

    /// Updates the focus styling of the border.
    public func setFocusState(_ state: BorderFocusState, animated: Bool = false) {
        borderView.updateFocusState(state, animated: animated)
    }

    /// Determines the display backing scale factor for the screen containing the center of `frame`.
    public static func backingScale(for frame: CGRect) -> CGFloat {
        guard frame.width > 0, frame.height > 0 else {
            return NSScreen.main?.backingScaleFactor ?? 2.0
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return screen.backingScaleFactor
        }
        return NSScreen.main?.backingScaleFactor ?? 2.0
    }
}
```

---

## 5. Integration with `HardwareBorderManager` & Downstream Milestones

### 5.1 Updates to `HardwareBorderManager.swift`
1. **Screen Backing Scale Tracking**:
   `HardwareBorderManager` uses `HardwareBorderWindow.backingScale(for: targetFrame)` to dynamically compute the backing scale factor of the screen containing the window's center.
2. **Order Mode Configuration**:
   Exposes `public var orderMode: WindowOrderMode = .below` (configurable via TOML `[borders] order = "below" | "above"`).
3. **Focus Lifecycle**:
   When `focusWindow(id:frame:animated:)` is called:
   - Sets `border.attach(to: wid, frame: targetFrame, focusState: .focused, animated: animated, orderMode: orderMode)`.
   - On window frame updates: calls `border.updateFrame(frame, animated: animated)`.
   - On unfocus / fullscreen: calls `unfocusActiveWindow()` which triggers `activeBorderWindow?.orderOut(nil)`.

### 5.2 Interaction with Dwindle Layout Engine (`DwindleSettings.windowInset`)
In `DwindleSettings`, `windowInset: CGFloat` is set to `BorderGeometry.clearance(width: rimWidth, scale: scale)`.
When `DwindleTree.solve()` runs, leaf rectangles are inset by `windowInset` (except fullscreen toggled windows). This ensures that adjacent tiled windows reserve exactly enough gap for the outer rim stroke, preventing adjacent borders from overlapping neighboring windows.

### 5.3 Display Link Lockstep Preparation (M2)
In M2, when a window animates, `CompositorAnimationLoop.step` will batch the target window's affine transform and the border window's affine transform into a single `SLSTransaction`. Because `HardwareBorderWindow` has zero `NSAnimationContext` glide, the border and window geometry stay in lockstep without AppKit per-tick intervention.

---

## 6. Comprehensive Test Specifications

### 6.1 New Test Suite: `Tests/OmniCoreTests/BorderGeometryTests.swift`

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("BorderGeometry Tests")
struct BorderGeometryTests {

    @Test("Clearance Calculation for Retina, Standard, and 3x Displays")
    func testClearanceCalculation() {
        // Retina (scale = 2.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 2.0) == 2.5) // 5 px -> 2.5 pt
        #expect(BorderGeometry.clearance(width: 2.3, scale: 2.0) == 2.5) // ceil(4.6) = 5 -> 2.5 pt
        #expect(BorderGeometry.clearance(width: 2.0, scale: 2.0) == 2.0) // 4 px -> 2.0 pt
        #expect(BorderGeometry.clearance(width: 1.1, scale: 2.0) == 1.5) // ceil(2.2) = 3 -> 1.5 pt

        // Standard Display (scale = 1.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 1.0) == 3.0) // ceil(2.5) = 3 -> 3.0 pt
        #expect(BorderGeometry.clearance(width: 2.0, scale: 1.0) == 2.0) // 2 px -> 2.0 pt
        #expect(BorderGeometry.clearance(width: 0.5, scale: 1.0) == 1.0) // ceil(0.5) = 1 -> 1.0 pt

        // 3x Display (scale = 3.0)
        #expect(BorderGeometry.clearance(width: 2.1, scale: 3.0) == (7.0 / 3.0)) // ceil(6.3) = 7 -> 7/3 pt
    }

    @Test("Clearance Boundary and Degenerate Values")
    func testClearanceDegenerateValues() {
        #expect(BorderGeometry.clearance(width: 0.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -2.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 0.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: -2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: .nan, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.0, scale: .nan) == 0.0)
        #expect(BorderGeometry.clearance(width: .infinity, scale: 2.0) == 0.0)
    }

    @Test("Physical Pixel Rounding Snaps Edges Accurately")
    func testPixelRounding() {
        let rect = CGRect(x: 100.25, y: 150.75, width: 400.33, height: 300.66)
        let snappedRetina = rect.roundedToPhysicalPixels(scale: 2.0)

        // On scale 2.0, step is 0.5 pt
        #expect(snappedRetina.minX == 100.5) // round(200.5) = 201 -> 100.5
        #expect(snappedRetina.minY == 151.0) // round(301.5) = 302 -> 151.0
        #expect(snappedRetina.maxX == 500.5) // maxX was 500.58 -> round(1001.16) = 1001 -> 500.5
        #expect(snappedRetina.width == 400.0)
    }

    @Test("Resolve Outsets Surface Frame by Clearance and Centers Rim Layer")
    func testResolveGeometry() {
        let windowFrame = CGRect(x: 200, y: 200, width: 800, height: 600)
        let rimWidth: CGFloat = 2.5
        let scale: CGFloat = 2.0

        let resolved = BorderGeometry.resolve(windowFrame: windowFrame, rimWidth: rimWidth, scale: scale)

        // Clearance should be 2.5 pt
        #expect(resolved.clearance == 2.5)
        #expect(resolved.backingScale == 2.0)

        // Surface frame outset by 2.5 on all sides: origin (197.5, 197.5), size (805, 605)
        #expect(resolved.surfaceFrame.origin.x == 197.5)
        #expect(resolved.surfaceFrame.origin.y == 197.5)
        #expect(resolved.surfaceFrame.width == 805.0)
        #expect(resolved.surfaceFrame.height == 605.0)

        // rimLayerFrame in view-local coordinates: origin (2.5, 2.5), size (800, 600)
        #expect(resolved.rimLayerFrame.origin.x == 2.5)
        #expect(resolved.rimLayerFrame.origin.y == 2.5)
        #expect(resolved.rimLayerFrame.width == 800.0)
        #expect(resolved.rimLayerFrame.height == 600.0)

        // Exact Cancellation: surface origin + rimLayer origin == target window origin
        #expect(resolved.surfaceFrame.origin.x + resolved.rimLayerFrame.origin.x == windowFrame.origin.x)
        #expect(resolved.surfaceFrame.origin.y + resolved.rimLayerFrame.origin.y == windowFrame.origin.y)
    }

    @Test("Resolve with Zero Rim Width Collapses to Target Window Frame")
    func testResolveZeroRimWidth() {
        let windowFrame = CGRect(x: 100, y: 100, width: 400, height: 300)
        let resolved = BorderGeometry.resolve(windowFrame: windowFrame, rimWidth: 0.0, scale: 2.0)

        #expect(resolved.clearance == 0.0)
        #expect(resolved.surfaceFrame == windowFrame)
        #expect(resolved.rimLayerFrame.origin == .zero)
        #expect(resolved.rimLayerFrame.size == windowFrame.size)
    }
}
```

### 6.2 Modifications to Existing Test Suites

#### Updates to `Tests/OmniCoreTests/Phase4Tests.swift`:
1. `testHardwareBorderViewLayerProperties`:
   - Inspect `view.rimLayer.cornerCurve == .continuous`.
   - If `omniwm_layer_border_available()`, verify `view.rimLayer.rimWidth == 3.0` and `view.rimLayer.rimOpacity == 1.0`.
   - Verify `view.layer?.masksToBounds == false` and `view.layer?.backgroundColor == .clear`.
2. `testHardwareBorderWindowAttributes`:
   - Verify `window is NSPanel`.
   - Verify `window.windowFrame == rect`.
   - Verify `window.surfaceFrame == expectedSurfaceFrame`.
   - Verify `window.frame == expectedSurfaceFrame`.
3. `testHardwareBorderWindowAttachDetach`:
   - After `window.attach(to: 1001, frame: rect, focusState: .focused)`:
     Verify `window.windowFrame == rect` and `window.surfaceFrame == expectedSurfaceFrame`.

#### Updates to `Tests/OmniCoreTests/SingleBorderConcurrencyAndLeakStressTests.swift`:
- Where tests assert `manager.activeBorderWindow?.frame == validFrame`, assert against the logical window frame:
  `#expect(manager.activeBorderWindow?.windowFrame == validFrame)`.

---

## 7. Verification Matrix & Acceptance Criteria

| Invariant / Requirement | Verification Method | Pass Criteria |
|---|---|---|
| **Zero Clipping at Straight Edges** | Mathematical resolution test | `surfaceFrame.width == windowFrame.width + 2 * clearance` and `rimLayerFrame.origin == (clearance, clearance)`. Rim stroke is 100% inside surface bounds. |
| **Continuous Corner Curvature** | `HardwareBorderView` test | `rimLayer.cornerCurve == .continuous`. |
| **Zero Animation Glide** | `HardwareBorderWindow.updateFrame` inspection | Direct synchronous `setFrame` call; zero `NSAnimationContext` or `animator()` invocations. |
| **Atomic Reordering** | `HardwareBorderWindow.reorder` execution | Batches `setSystemLevel` and `orderWindow` via `WindowServerConnection.current.withTransaction`. |
| **Pixel Grid Alignment** | `BorderGeometryTests` | Snapped coordinates have zero subpixel drift on 1x, 2x, and 3x scale displays. |
| **Swift 6 Concurrency** | Compiler check | `swift build` and `swift test` pass with zero warnings under `.swiftLanguageMode(.v6)` and `-strict-concurrency=complete`. |
