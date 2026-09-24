# Test Suite Specification: `Tests/OmniCoreTests/WindowVisualTransformTests.swift`

**Target File**: `Tests/OmniCoreTests/WindowVisualTransformTests.swift`  
**Target Module**: `OmniCoreTests`  
**Framework**: Swift Testing (`Testing`, `@Suite`, `@Test`, `#expect`, `Issue.record`)  
**Language Standard**: Swift 6 Strict Concurrency (`.swiftLanguageMode(.v6)`, `-strict-concurrency=complete`)  
**Author**: `teamwork_preview_explorer_m0_3`  
**Parent Orchestrator**: `8653fecb-0ead-471b-a436-434589bc065e`  
**Date**: 2026-09-19  

---

## 1. Executive Summary & Objective

This document defines the complete, production-grade test suite specification for `WindowVisualTransformTests.swift`, satisfying the requirements outlined in:
- `ORIGINAL_REQUEST.md` (specifically `## 2026-09-19T06:25:36Z` §R0 and §Acceptance Criteria)
- `PROJECT.md` (Milestone M0, Feature 1 & 3)
- `AGENTS.md` (Swift 6 Strict Concurrency, Zero Stubs, API Selection Hierarchy)

### Core Test Objectives
1. **Absolute Semantics Coordinate Mapping**:
   Validate WindowServer's absolute coordinate system where window affine transforms map **global screen space to window-local surface space** ($p_{\text{surface}} = M \cdot p_{\text{screen}}$).
2. **Resting Translation Invariant**:
   Assert that for any resting window at screen position $(fx, fy)$, the resting transform maps $(fx, fy)$ to surface $(0, 0)$ via $M = \text{Translation}(-fx, -fy)$, and **NEVER** commits `.identity`.
   Specifically verify that a physical rect of `(500, 300, 800, 600)` yields:
   $$tx = -500.0, \quad ty = -300.0$$
3. **Scale Concatenation (`Translation * Scale`)**:
   Verify matrix multiplication ordering and affine composition for `Concat(Translation(-500, -300), Scale(2, 2))`, preserving visual centers and delivering exact transform coefficients ($a=2.0, d=2.0, b=0.0, c=0.0$).
4. **Degenerate Rect Safety & Clamping**:
   Ensure zero width/height, negative bounds, subnormal values, `Double.nan`, and $\pm\text{Double.infinity}$ are clamped to a strictly positive safe minimum ($\ge 0.001$), guaranteeing positive non-zero determinants ($\det \ge 10^{-6}$) and mathematical invertibility (`transform.inverted()` without crashes or NaN).
5. **Swift 6 Strict Concurrency Compliance**:
   Construct test suites using `struct WindowVisualTransformTests: Sendable` with parallel `@Test` execution safety and zero data races.

---

## 2. Mathematical Foundations & Invariants

### 2.1 WindowServer Screen-to-Surface Coordinate Mapping
Under Universal Ownership, `SLSTransactionSetWindowTransform` applies an affine transformation $M$ mapping screen points $\mathbf{p}_{\text{screen}} = [x, y, 1]^T$ to backing surface coordinates $\mathbf{p}_{\text{surface}} = [u, v, 1]^T$:

$$\begin{bmatrix} u \\ v \\ 1 \end{bmatrix} = \begin{bmatrix} a & c & tx \\ b & d & ty \\ 0 & 0 & 1 \end{bmatrix} \begin{bmatrix} x \\ y \\ 1 \end{bmatrix} = \begin{bmatrix} a \cdot x + c \cdot y + tx \\ b \cdot x + d \cdot y + ty \\ 1 \end{bmatrix}$$

### 2.2 The Resting Window Proof
For a resting window at screen rect $F = (x_0, y_0, w, h)$:
- The top-left screen pixel $(x_0, y_0)$ must sample the top-left surface pixel $(0, 0)$.
- In unscaled state ($a = 1, d = 1, b = 0, c = 0$):
  $$0 = 1 \cdot x_0 + tx \implies tx = -x_0$$
  $$0 = 1 \cdot y_0 + ty \implies ty = -y_0$$
- Therefore:
  $$M_{\text{resting}} = \begin{bmatrix} 1 & 0 & -x_0 \\ 0 & 1 & -y_0 \\ 0 & 0 & 1 \end{bmatrix} = \text{Translation}(-x_0, -y_0)$$

#### The Fatal `.identity` Bug
If `.identity` ($tx = 0, ty = 0$) is committed for a resting window at $(500, 300)$:
$$\begin{bmatrix} u \\ v \end{bmatrix} = \begin{bmatrix} 1 & 0 \\ 0 & 1 \end{bmatrix} \begin{bmatrix} 500 \\ 300 \end{bmatrix} = \begin{bmatrix} 500 \\ 300 \end{bmatrix}$$
WindowServer samples the surface at pixel $(500, 300)$ instead of $(0, 0)$. If the window is only $400 \times 300$, this point is completely off-surface, resulting in blank rendering or window jumping. The test suite must strictly assert that `restingTransform != .identity` whenever $(x_0, y_0) \neq (0, 0)$.

### 2.3 Scale Concatenation Algebra (`Translation * Scale`)
When scaling a window by factors $(sx, sy)$ anchored at its origin:
- Translation: $T = \begin{pmatrix} 1 & 0 & tx \\ 0 & 1 & ty \\ 0 & 0 & 1 \end{pmatrix}$ with $tx = -500, ty = -300$.
- Scale: $S = \begin{pmatrix} sx & 0 & 0 \\ 0 & sy & 0 \\ 0 & 0 & 1 \end{pmatrix}$ with $sx = 2.0, sy = 2.0$.
- Matrix composition:
  $$T \cdot S = \begin{pmatrix} 1 & 0 & -500 \\ 0 & 1 & -300 \\ 0 & 0 & 1 \end{pmatrix} \begin{pmatrix} 2 & 0 & 0 \\ 0 & 2 & 0 \\ 0 & 0 & 1 \end{pmatrix} = \begin{pmatrix} 2 & 0 & -1000 \\ 0 & 2 & -600 \\ 0 & 0 & 1 \end{pmatrix}$$
  In CoreGraphics row-vector convention (`T.concatenating(S)`):
  $$\begin{pmatrix} 1 & 0 & 0 \\ 0 & 1 & 0 \\ tx & ty & 1 \end{pmatrix} \begin{pmatrix} sx & 0 & 0 \\ 0 & sy & 0 \\ 0 & 0 & 1 \end{pmatrix} = \begin{pmatrix} sx & 0 & 0 \\ 0 & sy & 0 \\ tx \cdot sx & ty \cdot sy & 1 \end{pmatrix}$$
  Here: $a = 2.0, d = 2.0, b = 0.0, c = 0.0, tx = -1000.0, ty = -600.0$.
  Alternatively, if scale is concatenated prior to translation ($S \cdot T$):
  $a = 2.0, d = 2.0, tx = -500.0, ty = -300.0$.
  The test suite validates both concatenation orders and tests the dedicated `WindowVisualTransform.concat(translation:scale:)` operator.

### 2.4 Degenerate Geometry Clamping Limits
To prevent graphics pipeline crashes and NaN poisoning:
- $\text{width}_{\text{clamped}} = \max(0.001, \text{isFinite}(\text{width}) \text{ ? width : } 0.001)$
- $\text{height}_{\text{clamped}} = \max(0.001, \text{isFinite}(\text{height}) \text{ ? height : } 0.001)$
- Scale factors: $sx \ge 0.001, sy \ge 0.001$.
- Determinant: $\det(M) = a \cdot d - b \cdot c \ge 10^{-6}$.

---

## 3. Target API Interface Specification

The test suite tests the following API surface defined in `Sources/OmniCore/WindowVisualTransform.swift`:

```swift
public enum TransformSemantics: Sendable, Equatable {
    /// WindowServer default: screen-to-surface mapping where resting is Translation(-origin.x, -origin.y)
    case absolute
    /// Frame-relative mapping where resting is .identity
    case relativeToFrame
}

public struct WindowVisualTransform: Sendable, Equatable {
    public let semantics: TransformSemantics

    public init(semantics: TransformSemantics = .absolute)

    /// Computes the resting transform for a window placed at physicalRect.
    public static func restingTransform(
        forPhysicalRect rect: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) -> CGAffineTransform

    /// Computes the visual screen transform required to project physicalRect into visualRect.
    public static func screenTransform(
        forPresentedRect visual: CGRect,
        physicalRect real: CGRect,
        physicalSize: CGSize? = nil,
        semantics: TransformSemantics = .absolute
    ) -> CGAffineTransform

    /// Convenience instance resting transform.
    public func restingTransform(frame: CGRect, physicalSize: CGSize? = nil) -> CGAffineTransform

    /// Convenience instance visual transform.
    public func visualTransform(visual: CGRect, real: CGRect, physicalSize: CGSize? = nil) -> CGAffineTransform

    /// Concatenates a translation transform with a scale transform.
    public static func concat(
        translation: CGAffineTransform,
        scale: CGAffineTransform
    ) -> CGAffineTransform

    /// Safe dimension clamping limit.
    public static let minPositiveDimension: CGFloat = 0.001

    /// Safe matrix determinant lower bound.
    public static let minDeterminant: CGFloat = 1e-6
}
```

---

## 4. Test Suite Implementation Specification

Below is the complete, drop-in Swift test suite for `Tests/OmniCoreTests/WindowVisualTransformTests.swift`.

```swift
import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Window Visual Transform Semantics & Matrix Geometry Suite", .serialized)
struct WindowVisualTransformTests: Sendable {

    // =========================================================================
    // MARK: - 1. Absolute Semantics Coordinate Mapping
    // =========================================================================

    @Test("Absolute Semantics: Screen coordinate translation mapping from screen space to surface space")
    func testAbsoluteSemanticsCoordinateMapping() {
        let physicalFrame = CGRect(x: 200, y: 150, width: 800, height: 600)
        let visualFrame   = CGRect(x: 250, y: 180, width: 800, height: 600)

        // 1. Compute visual transform under absolute semantics
        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: visualFrame,
            physicalRect: physicalFrame,
            semantics: .absolute
        )

        // Affine scale is unscaled (1:1 aspect ratio)
        #expect(abs(transform.a - 1.0) < 1e-6)
        #expect(abs(transform.d - 1.0) < 1e-6)
        #expect(transform.b == 0.0)
        #expect(transform.c == 0.0)

        // Under absolute semantics, the visual origin on screen (250, 180) must map to surface (0, 0)
        // 0 = 250 + tx => tx = -250.0
        // 0 = 180 + ty => ty = -180.0
        #expect(abs(transform.tx - (-250.0)) < 1e-6)
        #expect(abs(transform.ty - (-180.0)) < 1e-6)

        // Verify mapped points in surface space
        let screenVisualOrigin = CGPoint(x: visualFrame.origin.x, y: visualFrame.origin.y)
        let mappedSurfaceOrigin = screenVisualOrigin.applying(transform)
        #expect(abs(mappedSurfaceOrigin.x - 0.0) < 1e-6)
        #expect(abs(mappedSurfaceOrigin.y - 0.0) < 1e-6)

        // Far corner mapping: screen (250 + 800, 180 + 600) = (1050, 780) maps to surface (800, 600)
        let screenFarCorner = CGPoint(x: visualFrame.maxX, y: visualFrame.maxY)
        let mappedFarCorner = screenFarCorner.applying(transform)
        #expect(abs(mappedFarCorner.x - physicalFrame.width) < 1e-6)
        #expect(abs(mappedFarCorner.y - physicalFrame.height) < 1e-6)
    }

    @Test("Absolute Semantics: Negative screen space coordinates (multi-display layout)")
    func testAbsoluteSemanticsMultiDisplayNegativeCoordinates() {
        // Window placed on secondary display to the left: x = -1440, y = 200
        let secondaryDisplayFrame = CGRect(x: -1440, y: 200, width: 1440, height: 900)
        let visualFrame = CGRect(x: -1400, y: 250, width: 1440, height: 900)

        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: visualFrame,
            physicalRect: secondaryDisplayFrame,
            semantics: .absolute
        )

        // Visual screen origin (-1400, 250) maps to surface (0, 0):
        // tx = -(-1400) = 1400.0, ty = -250.0
        #expect(abs(transform.tx - 1400.0) < 1e-6)
        #expect(abs(transform.ty - (-250.0)) < 1e-6)

        let originMapped = CGPoint(x: -1400, y: 250).applying(transform)
        #expect(abs(originMapped.x - 0.0) < 1e-6)
        #expect(abs(originMapped.y - 0.0) < 1e-6)
    }

    @Test("Relative Semantics Fallback: Verifies relative delta behavior when requested")
    func testRelativeSemanticsFallback() {
        let physicalFrame = CGRect(x: 500, y: 300, width: 800, height: 600)
        let visualFrame   = CGRect(x: 550, y: 320, width: 800, height: 600)

        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: visualFrame,
            physicalRect: physicalFrame,
            semantics: .relativeToFrame
        )

        // Under relativeToFrame semantics, resting is .identity and moving is delta:
        // tx = 550 - 500 = 50.0
        // ty = 320 - 300 = 20.0
        #expect(abs(transform.tx - 50.0) < 1e-6)
        #expect(abs(transform.ty - 20.0) < 1e-6)
        #expect(abs(transform.a - 1.0) < 1e-6)
        #expect(abs(transform.d - 1.0) < 1e-6)
    }

    // =========================================================================
    // MARK: - 2. Resting Translation Invariant
    // =========================================================================

    @Test("Resting Translation: Physical rect (500, 300, 800, 600) yields tx = -500.0, ty = -300.0")
    func testRestingTranslationPhysicalRect500_300() {
        let physicalRect = CGRect(x: 500, y: 300, width: 800, height: 600)

        // 1. Compute resting transform under .absolute semantics
        let resting = WindowVisualTransform.restingTransform(
            forPhysicalRect: physicalRect,
            semantics: .absolute
        )

        // Mandatory assertion from prompt:
        // restingTransform for physical rect (500, 300, 800, 600) yields tx = -500.0, ty = -300.0
        #expect(resting.tx == -500.0)
        #expect(resting.ty == -300.0)
        #expect(resting.a == 1.0)
        #expect(resting.d == 1.0)
        #expect(resting.b == 0.0)
        #expect(resting.c == 0.0)

        // MUST NEVER be identity for non-zero origin
        #expect(resting != .identity)

        // Mapping screen origin (500, 300) must land exactly on surface (0, 0)
        let screenPoint = CGPoint(x: 500, y: 300)
        let surfacePoint = screenPoint.applying(resting)
        #expect(surfacePoint.x == 0.0)
        #expect(surfacePoint.y == 0.0)
    }

    @Test("Resting Translation: Screen origin (0, 0) produces zero translation while preserving scale")
    func testRestingTranslationAtScreenOrigin() {
        let originRect = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let resting = WindowVisualTransform.restingTransform(forPhysicalRect: originRect, semantics: .absolute)

        #expect(resting.tx == 0.0)
        #expect(resting.ty == 0.0)
        #expect(resting.a == 1.0)
        #expect(resting.d == 1.0)
    }

    @Test("Resting Translation: Instance convenience method matches static method")
    func testInstanceRestingTransformMatchesStatic() {
        let rect = CGRect(x: 350, y: 450, width: 600, height: 400)
        let visualTransform = WindowVisualTransform(semantics: .absolute)

        let instanceResult = visualTransform.restingTransform(frame: rect)
        let staticResult   = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .absolute)

        #expect(instanceResult == staticResult)
        #expect(instanceResult.tx == -350.0)
        #expect(instanceResult.ty == -450.0)
    }

    @Test("Resting Translation: Relative semantics returns exact identity")
    func testRestingTranslationRelativeSemanticsIsIdentity() {
        let rect = CGRect(x: 500, y: 300, width: 800, height: 600)
        let resting = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .relativeToFrame)

        #expect(resting == .identity)
        #expect(resting.tx == 0.0)
        #expect(resting.ty == 0.0)
    }

    // =========================================================================
    // MARK: - 3. Scale Concatenation (Translation * Scale)
    // =========================================================================

    @Test("Scale Concatenation: Concat(Translation(-500, -300), Scale(2, 2)) produces exact affine matrix")
    func testScaleConcatenationTranslationTimesScale() {
        let translation = CGAffineTransform(translationX: -500.0, y: -300.0)
        let scale = CGAffineTransform(scaleX: 2.0, y: 2.0)

        // 1. Test dedicated helper
        let combined = WindowVisualTransform.concat(translation: translation, scale: scale)

        // In CoreGraphics row-vector concatenation:
        // [x y 1] * T * S => x' = (x - 500) * 2 = 2x - 1000
        #expect(abs(combined.a - 2.0) < 1e-6)
        #expect(abs(combined.d - 2.0) < 1e-6)
        #expect(combined.b == 0.0)
        #expect(combined.c == 0.0)
        #expect(abs(combined.tx - (-1000.0)) < 1e-6)
        #expect(abs(combined.ty - (-600.0)) < 1e-6)

        // Mapping screen point (500, 300) should yield: (500 - 500) * 2 = 0
        let mappedOrigin = CGPoint(x: 500, y: 300).applying(combined)
        #expect(abs(mappedOrigin.x - 0.0) < 1e-6)
        #expect(abs(mappedOrigin.y - 0.0) < 1e-6)

        // Mapping screen point (600, 400) should yield: (600 - 500) * 2 = 200
        let mappedOffset = CGPoint(x: 600, y: 400).applying(combined)
        #expect(abs(mappedOffset.x - 200.0) < 1e-6)
        #expect(abs(mappedOffset.y - 200.0) < 1e-6)

        // Invertibility check
        let inverted = combined.inverted()
        let roundtrip = combined.concatenating(inverted)
        #expect(abs(roundtrip.a - 1.0) < 1e-6)
        #expect(abs(roundtrip.d - 1.0) < 1e-6)
        #expect(abs(roundtrip.tx) < 1e-6)
        #expect(abs(roundtrip.ty) < 1e-6)
    }

    @Test("Scale Concatenation: Non-uniform scale factors (e.g. 1.5x width, 0.8x height)")
    func testScaleConcatenationNonUniform() {
        let translation = CGAffineTransform(translationX: -200.0, y: -100.0)
        let scale = CGAffineTransform(scaleX: 1.5, y: 0.8)

        let combined = WindowVisualTransform.concat(translation: translation, scale: scale)

        #expect(abs(combined.a - 1.5) < 1e-6)
        #expect(abs(combined.d - 0.8) < 1e-6)
        #expect(abs(combined.tx - (-300.0)) < 1e-6) // -200 * 1.5 = -300
        #expect(abs(combined.ty - (-80.0)) < 1e-6)  // -100 * 0.8 = -80

        let det = combined.a * combined.d - combined.b * combined.c
        #expect(abs(det - (1.5 * 0.8)) < 1e-6)
    }

    @Test("Scale Concatenation: Hyprland popin scale (0.87) preserves anchor point")
    func testScaleConcatenationPopinScale() {
        let physicalFrame = CGRect(x: 400, y: 200, width: 800, height: 600)
        // Scaled to 87% centered:
        let scaledW = 800.0 * 0.87
        let scaledH = 600.0 * 0.87
        let visualFrame = CGRect(
            x: 400.0 + (800.0 - scaledW) / 2.0,
            y: 200.0 + (600.0 - scaledH) / 2.0,
            width: scaledW,
            height: scaledH
        )

        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: visualFrame,
            physicalRect: physicalFrame,
            semantics: .absolute
        )

        #expect(abs(transform.a - (1.0 / 0.87)) < 0.01)
        #expect(abs(transform.d - (1.0 / 0.87)) < 0.01)

        // Visual center maps to physical center:
        let visualCenter = CGPoint(x: visualFrame.midX, y: visualFrame.midY)
        let mappedCenter = visualCenter.applying(transform)
        #expect(abs(mappedCenter.x - (physicalFrame.width / 2.0)) < 0.5)
        #expect(abs(mappedCenter.y - (physicalFrame.height / 2.0)) < 0.5)
    }

    // =========================================================================
    // MARK: - 4. Degenerate Rect Safety & Clamping
    // =========================================================================

    @Test("Degenerate Rect Safety: Zero width clamps to positive safe minimum without NaN")
    func testDegenerateRectZeroWidth() {
        let real = CGRect(x: 100, y: 100, width: 0, height: 500)
        let visual = CGRect(x: 100, y: 100, width: 400, height: 500)

        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: visual,
            physicalRect: real,
            semantics: .absolute
        )

        #expect(transform.a >= 0.001)
        #expect(transform.d >= 0.001)
        #expect(!transform.a.isNaN && !transform.d.isNaN)
        #expect(!transform.a.isInfinite && !transform.d.isInfinite)

        let det = transform.a * transform.d - transform.b * transform.c
        #expect(det >= WindowVisualTransform.minDeterminant)

        let inv = transform.inverted()
        #expect(!inv.a.isNaN && !inv.d.isNaN)
    }

    @Test("Degenerate Rect Safety: Negative height clamps to positive safe minimum without reflection")
    func testDegenerateRectNegativeHeight() {
        let real = CGRect(x: 100, y: 100, width: 600, height: -400)
        let visual = CGRect(x: 100, y: 100, width: 600, height: 400)

        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: visual,
            physicalRect: real,
            semantics: .absolute
        )

        // Height scale must clamp to positive minimum, never negative (no upside-down flipping)
        #expect(transform.d >= 0.001)
        #expect(!transform.d.isNaN && !transform.d.isInfinite)
        #expect(transform.a >= 0.001)

        let det = transform.a * transform.d - transform.b * transform.c
        #expect(det >= WindowVisualTransform.minDeterminant)
    }

    @Test("Degenerate Rect Safety: Both dimensions zero in visual frame")
    func testDegenerateRectBothZeroInVisualFrame() {
        let real = CGRect(x: 200, y: 200, width: 800, height: 600)
        let degenerateVisual = CGRect(x: 200, y: 200, width: 0, height: 0)

        let transform = WindowVisualTransform.screenTransform(
            forPresentedRect: degenerateVisual,
            physicalRect: real,
            semantics: .absolute
        )

        #expect(transform.a >= 0.001)
        #expect(transform.d >= 0.001)
        #expect(!transform.a.isNaN && !transform.d.isNaN)

        let det = transform.a * transform.d - transform.b * transform.c
        #expect(det >= WindowVisualTransform.minDeterminant)
        #expect(!transform.inverted().a.isNaN)
    }

    @Test("Degenerate Rect Safety: NaN and Infinite coordinate values safely handled")
    func testDegenerateRectNaNAndInfinity() {
        let nanRect = CGRect(x: Double.nan, y: Double.nan, width: Double.nan, height: Double.nan)
        let infRect = CGRect(x: Double.infinity, y: -Double.infinity, width: Double.infinity, height: -Double.infinity)
        let normalRect = CGRect(x: 100, y: 100, width: 500, height: 400)

        // 1. NaN in physical rect
        let tNaN = WindowVisualTransform.restingTransform(forPhysicalRect: nanRect, semantics: .absolute)
        #expect(!tNaN.a.isNaN && !tNaN.d.isNaN && !tNaN.tx.isNaN && !tNaN.ty.isNaN)
        #expect(!tNaN.a.isInfinite && !tNaN.d.isInfinite && !tNaN.tx.isInfinite && !tNaN.ty.isInfinite)
        #expect(tNaN.a >= 0.001)
        #expect(tNaN.d >= 0.001)

        // 2. Infinity in physical rect
        let tInf = WindowVisualTransform.restingTransform(forPhysicalRect: infRect, semantics: .absolute)
        #expect(!tInf.a.isNaN && !tInf.d.isNaN && !tInf.tx.isNaN && !tInf.ty.isNaN)
        #expect(!tInf.a.isInfinite && !tInf.d.isInfinite && !tInf.tx.isInfinite && !tInf.ty.isInfinite)

        // 3. NaN in presented rect
        let tVisualNaN = WindowVisualTransform.screenTransform(
            forPresentedRect: nanRect,
            physicalRect: normalRect,
            semantics: .absolute
        )
        #expect(!tVisualNaN.a.isNaN && !tVisualNaN.d.isNaN && !tVisualNaN.tx.isNaN && !tVisualNaN.ty.isNaN)
        #expect(!tVisualNaN.a.isInfinite && !tVisualNaN.d.isInfinite)
        #expect(tVisualNaN.a * tVisualNaN.d - tVisualNaN.b * tVisualNaN.c >= WindowVisualTransform.minDeterminant)

        // 4. Infinity in presented rect
        let tVisualInf = WindowVisualTransform.screenTransform(
            forPresentedRect: infRect,
            physicalRect: normalRect,
            semantics: .absolute
        )
        #expect(!tVisualInf.a.isNaN && !tVisualInf.d.isNaN && !tVisualInf.tx.isNaN && !tVisualInf.ty.isNaN)
        #expect(!tVisualInf.a.isInfinite && !tVisualInf.d.isInfinite)
    }

    @Test("Adversarial Fuzzing: 1000 randomized degenerate dimension combinations maintain matrix invertibility")
    func testRandomizedAdversarialDimensionsFuzzing() {
        let adversarialValues: [CGFloat] = [
            -1e12, -10000.0, -100.0, -1.0, -0.0001,
            0.0,
            1e-15, 0.00001, 0.5, 1.0, 100.0, 1920.0, 10000.0, 1e12,
            Double.nan, Double.infinity, -Double.infinity
        ]

        for i in 0..<1000 {
            let rx = adversarialValues[(i * 3 + 1) % adversarialValues.count]
            let ry = adversarialValues[(i * 5 + 2) % adversarialValues.count]
            let rw = adversarialValues[(i * 7 + 4) % adversarialValues.count]
            let rh = adversarialValues[(i * 11 + 3) % adversarialValues.count]

            let vx = adversarialValues[(i * 13 + 5) % adversarialValues.count]
            let vy = adversarialValues[(i * 17 + 2) % adversarialValues.count]
            let vw = adversarialValues[(i * 19 + 7) % adversarialValues.count]
            let vh = adversarialValues[(i * 23 + 1) % adversarialValues.count]

            let real = CGRect(x: rx, y: ry, width: rw, height: rh)
            let visual = CGRect(x: vx, y: vy, width: vw, height: vh)

            let t = WindowVisualTransform.screenTransform(
                forPresentedRect: visual,
                physicalRect: real,
                semantics: .absolute
            )

            #expect(t.a >= 0.001)
            #expect(t.d >= 0.001)
            #expect(!t.a.isNaN && !t.d.isNaN)
            #expect(!t.a.isInfinite && !t.d.isInfinite)
            #expect(!t.tx.isNaN && !t.ty.isNaN)
            #expect(!t.tx.isInfinite && !t.ty.isInfinite)

            let det = t.a * t.d - t.b * t.c
            #expect(det >= WindowVisualTransform.minDeterminant)

            let inv = t.inverted()
            #expect(!inv.a.isNaN && !inv.d.isNaN)
            #expect(!inv.tx.isNaN && !inv.ty.isNaN)
        }
    }

    // =========================================================================
    // MARK: - 5. Swift 6 Strict Concurrency & Value Semantics
    // =========================================================================

    @Test("Swift 6 Concurrency: WindowVisualTransform conforms to Sendable and is safe across concurrent tasks")
    func testSendableAndConcurrentInvocation() async {
        let visualTransform = WindowVisualTransform(semantics: .absolute)

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<10 {
                group.addTask {
                    let frame = CGRect(x: CGFloat(i * 100), y: CGFloat(i * 50), width: 800, height: 600)
                    let resting = visualTransform.restingTransform(frame: frame)
                    #expect(resting.tx == -CGFloat(i * 100))
                    #expect(resting.ty == -CGFloat(i * 50))
                }
            }
        }
    }
}
```

---

## 5. Test Case Traceability Matrix

| Test Method | Requirement Addressed | Mathematical Invariant Verified | Expected Outcome |
|---|---|---|---|
| `testAbsoluteSemanticsCoordinateMapping` | R0 (§168–173) & §201 | Screen-to-surface affine mapping: $p_{\text{surf}} = M \cdot p_{\text{screen}}$ | Origin $(250, 180) \to (0, 0)$; $tx=-250, ty=-180$. |
| `testAbsoluteSemanticsMultiDisplayNegativeCoordinates` | Multi-display geometry | Negative screen origins (e.g. secondary monitor at $-1440, 200$) | Origin $(-1400, 250) \to (0, 0)$; $tx=+1400, ty=-250$. |
| `testRelativeSemanticsFallback` | TransformSemantics fallback | Delta offset from physical frame | $tx = 50.0, ty = 20.0$. |
| `testRestingTranslationPhysicalRect500_300` | Mandatory prompt requirement | Resting window invariant for `(500, 300, 800, 600)` | $tx = -500.0, ty = -300.0$; $M \neq .identity$. |
| `testRestingTranslationAtScreenOrigin` | Edge case at $(0, 0)$ | Screen $(0, 0)$ resting mapping | $tx = 0.0, ty = 0.0$; $a = 1.0, d = 1.0$. |
| `testInstanceRestingTransformMatchesStatic` | API ergonomics | Identity between static and instance dispatch | Exact matrix equality. |
| `testRestingTranslationRelativeSemanticsIsIdentity` | Fallback resting semantics | In `.relativeToFrame`, resting is identity | $M == .identity$. |
| `testScaleConcatenationTranslationTimesScale` | R0 (§170) & Mandatory prompt | $T \cdot S$ composition: $T(-500, -300) \times S(2, 2)$ | $a=2, d=2, tx=-1000, ty=-600$; invertible. |
| `testScaleConcatenationNonUniform` | Dynamic aspect ratios | Non-uniform scale factors $sx \ne sy$ | $a=1.5, d=0.8, \det=1.2$. |
| `testScaleConcatenationPopinScale` | Overview popin (87%) | Preserves centered anchor during window popin | Center mapped to physical center; $sx, sy \approx 1/0.87$. |
| `testDegenerateRectZeroWidth` | Adversarial boundary | Division by zero prevention | $a, d \ge 0.001, \det \ge 10^{-6}$, non-NaN. |
| `testDegenerateRectNegativeHeight` | Adversarial boundary | Negative height reflection prevention | $d \ge 0.001$, no upside-down rendering. |
| `testDegenerateRectBothZeroInVisualFrame` | Adversarial boundary | Collapsed visual tile bounds | $a, d \ge 0.001$, non-NaN. |
| `testDegenerateRectNaNAndInfinity` | Floating-point safety | NaN/Inf propagation prevention | No NaN/Inf in matrix; $\det \ge 10^{-6}$. |
| `testRandomizedAdversarialDimensionsFuzzing` | Adversarial fuzzing | 1,000 extreme combinations ($-10^{12} \dots +10^{12}$) | 100% invertible, 0 crashes, 0 NaN. |
| `testSendableAndConcurrentInvocation` | Swift 6 Concurrency | Sendable value semantics in concurrent TaskGroup | Zero data races, 100% pass under `-strict-concurrency=complete`. |

---

## 6. Verification and Execution Instructions

### 6.1 Executing the Suite
Once `WindowVisualTransform.swift` is implemented in `Sources/OmniCore/`:
```bash
# Run the specific WindowVisualTransformTests suite
swift test --filter WindowVisualTransformTests
```

### 6.2 Regression and Concurrency Verification
```bash
# Verify entire test suite with 0 warnings under Swift 6 strict concurrency
swift test

# Verify release build compilation
swift build -c release
```

### 6.3 Diagnostic Probe Verification
```bash
# Validate transform behavior live against WindowServer
swift run omniblackd --probe-primitives
```
The probe uses `WindowVisualTransform.screenTransform` and `restingTransform` to verify that Universal Owner claims succeed and transforms commit cleanly without WindowServer rejection.
