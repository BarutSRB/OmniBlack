import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Window Visual Transform Challenger & Adversarial Stress Suite", .serialized)
struct WindowVisualTransformChallengerTests: Sendable {

    // =========================================================================
    // MARK: - 1. Non-Zero Origin Resting Transform Invariant
    // =========================================================================

    @Test("Challenger: Resting transform for ANY non-zero origin NEVER returns .identity under .absolute semantics")
    func testRestingTransformNeverIdentityForNonZeroOrigin() {
        // Diverse set of non-zero coordinates: positive, negative, tiny, huge, fractional
        let testOrigins: [(x: CGFloat, y: CGFloat, desc: String)] = [
            (500.0, 300.0, "Standard positive offset"),
            (0.0001, 0.0, "Tiny positive X, zero Y"),
            (0.0, 0.0001, "Zero X, tiny positive Y"),
            (-0.0001, 0.0, "Tiny negative X, zero Y"),
            (0.0, -0.0001, "Zero X, tiny negative Y"),
            (-1920.0, 0.0, "Negative display X, zero Y"),
            (0.0, -1080.0, "Zero X, negative display Y"),
            (-1440.0, -900.0, "Both negative display coordinates"),
            (1e-12, 1e-12, "Near-zero epsilon coordinates"),
            (-1e-12, -1e-12, "Negative near-zero epsilon coordinates"),
            (100000.0, 50000.0, "Large coordinates"),
            (-100000.0, -50000.0, "Large negative coordinates"),
            (CGFloat(Double.leastNormalMagnitude), 0.0, "Least normal magnitude X"),
            (0.0, CGFloat(Double.leastNormalMagnitude), "Least normal magnitude Y"),
            (CGFloat(Double.leastNonzeroMagnitude), 0.0, "Subnormal least nonzero X"),
            (0.0, CGFloat(Double.leastNonzeroMagnitude), "Subnormal least nonzero Y"),
            (-CGFloat(Double.leastNonzeroMagnitude), 0.0, "Negative subnormal least nonzero X"),
            (0.0, -CGFloat(Double.leastNonzeroMagnitude), "Negative subnormal least nonzero Y")
        ]

        let testSizes: [CGSize] = [
            CGSize(width: 800, height: 600),
            CGSize(width: 1, height: 1),
            CGSize(width: 0.001, height: 0.001),
            CGSize(width: 10000, height: 5000),
            CGSize(width: 0, height: 0), // Degenerate size
            CGSize(width: -100, height: -100) // Negative degenerate size
        ]

        for (x, y, desc) in testOrigins {
            for size in testSizes {
                let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                let resting = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .absolute)

                // 1. MUST NEVER EQUAL .identity
                #expect(
                    resting != .identity,
                    "Resting transform returned .identity for non-zero origin (\(x), \(y)) with size \(size) [\(desc)]"
                )

                // 2. Either tx != 0 or ty != 0
                let hasNonZeroTranslation = (resting.tx != 0.0 || resting.ty != 0.0)
                #expect(
                    hasNonZeroTranslation,
                    "Resting transform has zero translation for non-zero origin (\(x), \(y)) [\(desc)]"
                )

                // 3. Elements must be finite numbers
                #expect(resting.a.isFinite && resting.d.isFinite && resting.tx.isFinite && resting.ty.isFinite)
                #expect(!resting.a.isNaN && !resting.d.isNaN && !resting.tx.isNaN && !resting.ty.isNaN)
            }
        }
    }

    @Test("Challenger: Resting transform for ANY physical rect is STRICTLY .identity under .relativeToFrame semantics")
    func testRestingTransformAlwaysIdentityUnderRelativeToFrame() {
        let testOrigins: [(x: CGFloat, y: CGFloat, desc: String)] = [
            (500.0, 300.0, "Standard positive offset"),
            (0.0001, 0.0, "Tiny positive X, zero Y"),
            (0.0, 0.0001, "Zero X, tiny positive Y"),
            (-0.0001, 0.0, "Tiny negative X, zero Y"),
            (0.0, -0.0001, "Zero X, tiny negative Y"),
            (-1920.0, 0.0, "Negative display X, zero Y"),
            (0.0, -1080.0, "Zero X, negative display Y"),
            (-1440.0, -900.0, "Both negative display coordinates"),
            (1e-12, 1e-12, "Near-zero epsilon coordinates"),
            (-1e-12, -1e-12, "Negative near-zero epsilon coordinates"),
            (100000.0, 50000.0, "Large coordinates"),
            (-100000.0, -50000.0, "Large negative coordinates")
        ]

        let testSizes: [CGSize] = [
            CGSize(width: 800, height: 600),
            CGSize(width: 1920, height: 1080),
            CGSize(width: 10000, height: 5000)
        ]

        for (x, y, desc) in testOrigins {
            for size in testSizes {
                let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                let resting = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .relativeToFrame)

                #expect(
                    resting == .identity,
                    "Resting transform was not .identity for origin (\(x), \(y)) with size \(size) [\(desc)]"
                )
                #expect(resting.tx == 0.0)
                #expect(resting.ty == 0.0)
                #expect(resting.a == 1.0)
                #expect(resting.d == 1.0)
            }
        }
    }

    @Test("Challenger: Resting transform at EXACT (0, 0) origin behavior")
    func testRestingTransformAtExactZeroOrigin() {
        let exactZeroRect = CGRect(x: 0.0, y: 0.0, width: 800.0, height: 600.0)
        let resting = WindowVisualTransform.restingTransform(forPhysicalRect: exactZeroRect, semantics: .absolute)

        // At exact (0, 0) with standard unscaled physical size, resting transform IS identity
        #expect(resting == .identity)
        #expect(resting.tx == 0.0)
        #expect(resting.ty == 0.0)
        #expect(resting.a == 1.0)
        #expect(resting.d == 1.0)

        // But with downscaled physical size at (0, 0), scale is applied, so NOT identity
        let downscaledResting = WindowVisualTransform.restingTransform(
            forPhysicalRect: exactZeroRect,
            physicalSize: CGSize(width: 400, height: 300),
            semantics: .absolute
        )
        #expect(downscaledResting != .identity)
        #expect(downscaledResting.a == 0.5)
        #expect(downscaledResting.d == 0.5)
        #expect(downscaledResting.tx == 0.0)
        #expect(downscaledResting.ty == 0.0)
    }

    // =========================================================================
    // MARK: - 2. Scale Concatenation Order (T * S) Mathematical Oracle
    // =========================================================================

    @Test("Challenger: Scale concatenation order strictly translation before scale (T * S)")
    func testScaleConcatenationOrderMathematicalOracle() {
        // Mathematical proof / oracle:
        // Let screen point be P = (x, y).
        // Under T * S:
        // P' = (P + T) * S = ((x + tx) * sx, (y + ty) * sy) = (x * sx + tx * sx, y * sy + ty * sy)
        // Under S * T:
        // P'' = P * S + T = (x * sx + tx, y * sy + ty)
        //
        // In WindowServer absolute semantics, a presented window at visual origin (vx, vy)
        // has tx = -vx, ty = -vy.
        // Screen origin (vx, vy) must map to surface (0, 0):
        // (vx + tx) * sx = (vx - vx) * sx = 0  <--- HOLDS ONLY UNDER T * S!
        // Under S * T:
        // vx * sx + tx = vx * sx - vx = vx * (sx - 1) != 0 whenever sx != 1 and vx != 0!

        let visualFrames: [CGRect] = [
            CGRect(x: 500, y: 300, width: 400, height: 300),
            CGRect(x: -800, y: 200, width: 600, height: 400),
            CGRect(x: 1200, y: -400, width: 800, height: 600),
            CGRect(x: -1500, y: -900, width: 1000, height: 750)
        ]

        let physicalSizes: [CGSize] = [
            CGSize(width: 800, height: 600),   // 2x scale down on screen (sx=2.0)
            CGSize(width: 200, height: 150),   // 0.5x scale (sx=0.5)
            CGSize(width: 400, height: 300),   // 1x scale (sx=1.0)
            CGSize(width: 1200, height: 600)   // non-uniform
        ]

        for visual in visualFrames {
            for physSize in physicalSizes {
                let physicalFrame = CGRect(origin: visual.origin, size: physSize)
                let transform = WindowVisualTransform.screenTransform(
                    forPresentedRect: visual,
                    physicalRect: physicalFrame,
                    physicalSize: physSize,
                    semantics: .absolute
                )

                let sx = physSize.width / visual.width
                let sy = physSize.height / visual.height

                // 1. Verify matrix components match T * S
                let expectedTx = -visual.origin.x * sx
                let expectedTy = -visual.origin.y * sy
                #expect(abs(transform.a - sx) < 1e-5)
                #expect(abs(transform.d - sy) < 1e-5)
                #expect(abs(transform.tx - expectedTx) < 1e-4)
                #expect(abs(transform.ty - expectedTy) < 1e-4)

                // 2. Map visual origin on screen -> MUST land on surface (0, 0)
                let screenOrigin = CGPoint(x: visual.origin.x, y: visual.origin.y)
                let surfaceOrigin = screenOrigin.applying(transform)
                #expect(abs(surfaceOrigin.x - 0.0) < 1e-5)
                #expect(abs(surfaceOrigin.y - 0.0) < 1e-5)

                // 3. Map far corner on screen -> MUST land on surface (physSize.width, physSize.height)
                let screenFarCorner = CGPoint(x: visual.maxX, y: visual.maxY)
                let surfaceFarCorner = screenFarCorner.applying(transform)
                #expect(abs(surfaceFarCorner.x - physSize.width) < 1e-4)
                #expect(abs(surfaceFarCorner.y - physSize.height) < 1e-4)

                // 4. Contrast against the WRONG order (S * T)
                // If it were S * T, tx would be -visual.origin.x (unscaled by sx)
                if abs(sx - 1.0) > 0.01 && abs(visual.origin.x) > 1.0 {
                    let wrongTx = -visual.origin.x
                    #expect(
                        abs(transform.tx - wrongTx) > 0.1,
                        "CRITICAL BUG: Transform used S * T order instead of T * S!"
                    )
                }
            }
        }
    }

    // =========================================================================
    // MARK: - 3. Extreme Negative Origins (Multi-Display Geometry)
    // =========================================================================

    @Test("Challenger: Extreme multi-display negative coordinate mapping")
    func testNegativeCoordinatesMultiDisplayStress() {
        // Typical complex multi-display setups:
        // Left display: x in [-3840, 0], y in [-1080, 1080]
        // Top display: x in [0, 2560], y in [-1440, 0]
        let multiDisplayWindows: [(visual: CGRect, physical: CGRect)] = [
            (
                CGRect(x: -3840, y: -2160, width: 1920, height: 1080),
                CGRect(x: -3840, y: -2160, width: 1920, height: 1080)
            ),
            (
                CGRect(x: -1920, y: 100, width: 800, height: 600),
                CGRect(x: -1920, y: 100, width: 800, height: 600)
            ),
            (
                CGRect(x: -500, y: -700, width: 1200, height: 900),
                CGRect(x: -500, y: -700, width: 1200, height: 900)
            ),
            (
                CGRect(x: -10000, y: -10000, width: 1920, height: 1080),
                CGRect(x: -10000, y: -10000, width: 1920, height: 1080)
            )
        ]

        for (visual, physical) in multiDisplayWindows {
            let resting = WindowVisualTransform.restingTransform(forPhysicalRect: physical, semantics: .absolute)

            // tx = -origin.x, ty = -origin.y
            #expect(resting.tx == -physical.origin.x)
            #expect(resting.ty == -physical.origin.y)
            #expect(resting != .identity)

            // Screen origin lands on (0, 0)
            let surfacePt = physical.origin.applying(resting)
            #expect(abs(surfacePt.x) < 1e-6)
            #expect(abs(surfacePt.y) < 1e-6)

            // Bidirectional roundtrip across negative coordinates
            let testScreenPoints = [
                physical.origin,
                CGPoint(x: physical.origin.x + 250, y: physical.origin.y + 350),
                CGPoint(x: physical.maxX, y: physical.maxY)
            ]

            for pt in testScreenPoints {
                let surf = WindowVisualTransform.screenToSurface(
                    point: pt,
                    presentedRect: visual,
                    physicalRect: physical,
                    semantics: .absolute
                )
                let backToScreen = WindowVisualTransform.surfaceToScreen(
                    point: surf,
                    presentedRect: visual,
                    physicalRect: physical,
                    semantics: .absolute
                )
                #expect(abs(backToScreen.x - pt.x) < 1e-4)
                #expect(abs(backToScreen.y - pt.y) < 1e-4)
            }
        }
    }

    // =========================================================================
    // MARK: - 4. Subnormal Numbers, Zero Dimensions & Division-by-Zero Protection
    // =========================================================================

    @Test("Challenger: Subnormal numbers and zero dimensions division-by-zero protection")
    func testSubnormalAndZeroDimensionProtection() {
        let subnormals: [CGFloat] = [
            CGFloat(Double.leastNonzeroMagnitude),
            CGFloat(Double.leastNormalMagnitude),
            1e-320, 1e-310, 1e-250, 1e-150, 1e-50, 1e-15,
            0.0, -0.0
        ]

        for subVal in subnormals {
            // 1. Presented rect with subnormal width/height
            let degenerateVisual = CGRect(x: 100, y: 100, width: subVal, height: subVal)
            let normalPhysical = CGRect(x: 100, y: 100, width: 800, height: 600)

            let tVisual = WindowVisualTransform.screenTransform(
                forPresentedRect: degenerateVisual,
                physicalRect: normalPhysical,
                semantics: .absolute
            )

            // Must NOT produce NaN or Infinity
            #expect(tVisual.a.isFinite && !tVisual.a.isNaN)
            #expect(tVisual.d.isFinite && !tVisual.d.isNaN)
            #expect(tVisual.tx.isFinite && !tVisual.tx.isNaN)
            #expect(tVisual.ty.isFinite && !tVisual.ty.isNaN)

            // Scale must be clamped to maximum allowable scale rather than exploding to infinity
            #expect(tVisual.a <= WindowVisualTransform.maximumScale)
            #expect(tVisual.d <= WindowVisualTransform.maximumScale)
            #expect(tVisual.a >= WindowVisualTransform.minimumScale)
            #expect(tVisual.d >= WindowVisualTransform.minimumScale)

            // Determinant must be positive and safe
            let det = tVisual.a * tVisual.d - tVisual.b * tVisual.c
            #expect(det >= WindowVisualTransform.minDeterminant)

            // Matrix must be invertible without NaN
            let inv = tVisual.inverted()
            #expect(inv.a.isFinite && !inv.a.isNaN)
            #expect(inv.d.isFinite && !inv.d.isNaN)
            #expect(inv.tx.isFinite && !inv.tx.isNaN)
            #expect(inv.ty.isFinite && !inv.ty.isNaN)

            // 2. Physical rect with subnormal width/height
            let degeneratePhysical = CGRect(x: 500, y: 300, width: subVal, height: subVal)
            let normalVisual = CGRect(x: 500, y: 300, width: 800, height: 600)

            let tPhysical = WindowVisualTransform.screenTransform(
                forPresentedRect: normalVisual,
                physicalRect: degeneratePhysical,
                semantics: .absolute
            )

            #expect(tPhysical.a.isFinite && !tPhysical.a.isNaN)
            #expect(tPhysical.d.isFinite && !tPhysical.d.isNaN)
            #expect(tPhysical.a >= WindowVisualTransform.minimumScale)
            #expect(tPhysical.d >= WindowVisualTransform.minimumScale)
        }
    }

    // =========================================================================
    // MARK: - 5. Colossal Scales & Aspect Ratios
    // =========================================================================

    @Test("Challenger: Colossal scales and extreme aspect ratio clamping")
    func testColossalScalesAndExtremeAspectRatios() {
        let extremeTestCases: [(visual: CGRect, physical: CGRect, desc: String)] = [
            (
                CGRect(x: 0, y: 0, width: 1e9, height: 1e9),
                CGRect(x: 0, y: 0, width: 100, height: 100),
                "Huge visual frame (tiny scale rawSX = 1e-7)"
            ),
            (
                CGRect(x: 0, y: 0, width: 1e-6, height: 1e-6),
                CGRect(x: 0, y: 0, width: 1000, height: 1000),
                "Micro visual frame (huge scale rawSX = 1e9)"
            ),
            (
                CGRect(x: 0, y: 0, width: 100000, height: 0.001),
                CGRect(x: 0, y: 0, width: 100, height: 1000),
                "Ultra-wide visual frame with near-zero height"
            ),
            (
                CGRect(x: 0, y: 0, width: 0.001, height: 100000),
                CGRect(x: 0, y: 0, width: 1000, height: 100),
                "Ultra-tall visual frame with near-zero width"
            )
        ]

        for (visual, physical, desc) in extremeTestCases {
            let transform = WindowVisualTransform.screenTransform(
                forPresentedRect: visual,
                physicalRect: physical,
                semantics: .absolute
            )

            // Scale must be clamped between minimumScale and maximumScale
            #expect(
                transform.a >= WindowVisualTransform.minimumScale && transform.a <= WindowVisualTransform.maximumScale,
                "Failed 'a' clamping for \(desc)"
            )
            #expect(
                transform.d >= WindowVisualTransform.minimumScale && transform.d <= WindowVisualTransform.maximumScale,
                "Failed 'd' clamping for \(desc)"
            )

            // Determinant must remain invertible
            let det = transform.a * transform.d - transform.b * transform.c
            #expect(det >= WindowVisualTransform.minDeterminant, "Singular matrix produced for \(desc)")

            let inv = transform.inverted()
            #expect(inv.a.isFinite && !inv.a.isNaN)
            #expect(inv.d.isFinite && !inv.d.isNaN)
        }
    }

    // =========================================================================
    // MARK: - 6. Randomized Fuzzing Stress Harness (5,000 Iterations)
    // =========================================================================

    @Test("Challenger: 5,000-iteration pseudo-random adversarial fuzzing stress harness")
    func testFuzzingStressHarness5000Iterations() {
        let extremeValues: [CGFloat] = [
            -1e15, -1e9, -100000.0, -1920.0, -500.0, -1.0, -0.01, -0.00001,
            -CGFloat(Double.leastNonzeroMagnitude),
            -0.0, 0.0,
            CGFloat(Double.leastNonzeroMagnitude),
            CGFloat(Double.leastNormalMagnitude),
            0.00001, 0.001, 0.5, 1.0, 100.0, 1920.0, 100000.0, 1e9, 1e15,
            CGFloat(Double.nan),
            CGFloat(Double.infinity),
            -CGFloat(Double.infinity)
        ]

        for i in 0..<5000 {
            let vx = extremeValues[(i * 3 + 1) % extremeValues.count]
            let vy = extremeValues[(i * 7 + 2) % extremeValues.count]
            let vw = extremeValues[(i * 11 + 4) % extremeValues.count]
            let vh = extremeValues[(i * 13 + 5) % extremeValues.count]

            let px = extremeValues[(i * 17 + 3) % extremeValues.count]
            let py = extremeValues[(i * 19 + 6) % extremeValues.count]
            let pw = extremeValues[(i * 23 + 1) % extremeValues.count]
            let ph = extremeValues[(i * 29 + 7) % extremeValues.count]

            let visual = CGRect(x: vx, y: vy, width: vw, height: vh)
            let physical = CGRect(x: px, y: py, width: pw, height: ph)

            // Test screenTransform
            let t = WindowVisualTransform.screenTransform(
                forPresentedRect: visual,
                physicalRect: physical,
                semantics: .absolute
            )

            #expect(!t.a.isNaN && !t.d.isNaN && !t.tx.isNaN && !t.ty.isNaN)
            #expect(t.a.isFinite && t.d.isFinite && t.tx.isFinite && t.ty.isFinite)
            #expect(t.a >= WindowVisualTransform.minimumScale)
            #expect(t.d >= WindowVisualTransform.minimumScale)
            #expect(t.a <= WindowVisualTransform.maximumScale)
            #expect(t.d <= WindowVisualTransform.maximumScale)

            let det = t.a * t.d - t.b * t.c
            #expect(det >= WindowVisualTransform.minDeterminant)

            let inv = t.inverted()
            #expect(!inv.a.isNaN && !inv.d.isNaN && !inv.tx.isNaN && !inv.ty.isNaN)
            #expect(inv.a.isFinite && inv.d.isFinite && inv.tx.isFinite && inv.ty.isFinite)

            // Test restingTransform
            let resting = WindowVisualTransform.restingTransform(forPhysicalRect: physical, semantics: .absolute)
            #expect(!resting.a.isNaN && !resting.d.isNaN && !resting.tx.isNaN && !resting.ty.isNaN)
            #expect(resting.a.isFinite && resting.d.isFinite && resting.tx.isFinite && resting.ty.isFinite)

            // If physical origin was finite and non-zero, resting MUST NOT be .identity
            if px.isFinite && py.isFinite && (px != 0.0 || py != 0.0) {
                #expect(resting != .identity)
            }
        }
    }
}
