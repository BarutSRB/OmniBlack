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
    // MARK: - 5. Coordinate Conversions
    // =========================================================================

    @Test("Bidirectional Coordinate Conversion: Screen to Surface and Surface to Screen")
    func testBidirectionalCoordinateConversion() {
        let physicalFrame = CGRect(x: 300, y: 200, width: 800, height: 600)
        let visualFrame = CGRect(x: 350, y: 250, width: 400, height: 300) // 2x scaled down on screen

        let screenPoint = CGPoint(x: 350 + 100, y: 250 + 150)
        let surfacePoint = WindowVisualTransform.screenToSurface(
            point: screenPoint,
            presentedRect: visualFrame,
            physicalRect: physicalFrame,
            semantics: .absolute
        )

        // Screen center (relative to visual frame) is (100, 150).
        // Since visual frame is half physical dimensions, surface point should be (200, 300).
        #expect(abs(surfacePoint.x - 200.0) < 1e-4)
        #expect(abs(surfacePoint.y - 300.0) < 1e-4)

        // Convert back from surface to screen
        let roundtripScreenPoint = WindowVisualTransform.surfaceToScreen(
            point: surfacePoint,
            presentedRect: visualFrame,
            physicalRect: physicalFrame,
            semantics: .absolute
        )
        #expect(abs(roundtripScreenPoint.x - screenPoint.x) < 1e-4)
        #expect(abs(roundtripScreenPoint.y - screenPoint.y) < 1e-4)
    }

    // =========================================================================
    // MARK: - 6. Swift 6 Strict Concurrency & Value Semantics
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

    // =========================================================================
    // MARK: - 7. Challenger: Randomized Bounding Boxes Invariant Stress Harness
    // =========================================================================

    private struct DeterministicRNG {
        var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func nextDouble(min: Double, max: Double) -> Double {
            let normalized = Double(next()) / Double(UInt64.max)
            return min + normalized * (max - min)
        }
    }

    @Test("Challenger Invariant: Resting transform under 10,000 randomized bounding boxes preserves screen-to-surface mapping and invertibility")
    func testRestingTransformInvariantRandomizedBoundingBoxes() {
        var rng = DeterministicRNG(seed: 0xCAFE_BABE_DEAD_BEEF)

        for _ in 0..<10_000 {
            // Generate diverse ranges: negative, zero, positive, fractional, large
            let x = rng.nextDouble(min: -10_000.0, max: 10_000.0)
            let y = rng.nextDouble(min: -10_000.0, max: 10_000.0)
            let w = rng.nextDouble(min: 0.1, max: 8_000.0)
            let h = rng.nextDouble(min: 0.1, max: 8_000.0)

            let physicalRect = CGRect(x: x, y: y, width: w, height: h)

            // 1. Absolute semantics resting transform
            let resting = WindowVisualTransform.restingTransform(forPhysicalRect: physicalRect, semantics: .absolute)

            // Invariant A: Determinant must be safe and positive (invertible matrix)
            let det = resting.a * resting.d - resting.b * resting.c
            #expect(det >= WindowVisualTransform.minDeterminant)
            #expect(resting.a.isFinite && resting.d.isFinite && resting.tx.isFinite && resting.ty.isFinite)

            // Invariant B: Screen origin must map to surface (0, 0)
            let screenOrigin = CGPoint(x: physicalRect.origin.x, y: physicalRect.origin.y)
            let mappedSurfaceOrigin = screenOrigin.applying(resting)
            #expect(abs(mappedSurfaceOrigin.x) < 1e-4)
            #expect(abs(mappedSurfaceOrigin.y) < 1e-4)

            // Invariant C: Screen max corner must map to surface (w, h)
            let screenMaxCorner = CGPoint(x: physicalRect.maxX, y: physicalRect.maxY)
            let mappedMaxCorner = screenMaxCorner.applying(resting)
            #expect(abs(mappedMaxCorner.x - physicalRect.width) < 1e-4)
            #expect(abs(mappedMaxCorner.y - physicalRect.height) < 1e-4)

            // Invariant D: Any non-zero origin must never equal .identity
            if abs(x) > 1e-6 || abs(y) > 1e-6 {
                #expect(resting != .identity)
            }

            // Invariant E: Invertibility roundtrip
            let inv = resting.inverted()
            let roundtrip = resting.concatenating(inv)
            #expect(abs(roundtrip.a - 1.0) < 1e-4)
            #expect(abs(roundtrip.d - 1.0) < 1e-4)
            #expect(abs(roundtrip.tx) < 1e-4)
            #expect(abs(roundtrip.ty) < 1e-4)
        }
    }
}
