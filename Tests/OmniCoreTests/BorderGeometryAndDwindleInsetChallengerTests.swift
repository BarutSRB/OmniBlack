import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

// MARK: - Suite 1: BorderGeometry Clearance & Fractional Backing Scales

@Suite("OmniCore Gen6 Challenger: Border Geometry Clearance & Fractional Backing Scales")
struct BorderGeometryClearanceChallengerTests {

    @Test("Clearance calculation across fractional backing scales (1x, 2x, 3x, 1.25x, 1.5x)")
    func testClearanceAcrossFractionalScales() {
        // 1x Display
        #expect(BorderGeometry.clearance(width: 1.0, scale: 1.0) == 1.0)
        #expect(BorderGeometry.clearance(width: 2.3, scale: 1.0) == 3.0) // ceil(2.3) = 3 -> 3.0
        #expect(BorderGeometry.clearance(width: 0.1, scale: 1.0) == 1.0)

        // 2x Display (Retina)
        #expect(BorderGeometry.clearance(width: 2.0, scale: 2.0) == 2.0)
        #expect(BorderGeometry.clearance(width: 2.3, scale: 2.0) == 2.5) // ceil(4.6) = 5 -> 2.5
        #expect(BorderGeometry.clearance(width: 1.1, scale: 2.0) == 1.5) // ceil(2.2) = 3 -> 1.5
        #expect(BorderGeometry.clearance(width: 0.5, scale: 2.0) == 0.5) // ceil(1.0) = 1 -> 0.5

        // 3x Display (Pro Retina)
        let c3_21 = BorderGeometry.clearance(width: 2.1, scale: 3.0)
        #expect(abs(c3_21 - (7.0 / 3.0)) < 1e-9) // ceil(6.3) = 7 -> 7/3
        let c3_10 = BorderGeometry.clearance(width: 1.0, scale: 3.0)
        #expect(abs(c3_10 - 1.0) < 1e-9) // ceil(3.0) = 3 -> 3/3 = 1.0
        let c3_02 = BorderGeometry.clearance(width: 0.2, scale: 3.0)
        #expect(abs(c3_02 - (1.0 / 3.0)) < 1e-9) // ceil(0.6) = 1 -> 1/3

        // 1.25x Display (125% fractional scale)
        let c125_10 = BorderGeometry.clearance(width: 1.0, scale: 1.25)
        #expect(abs(c125_10 - 1.6) < 1e-9) // ceil(1.25) = 2 -> 2/1.25 = 1.6
        let c125_20 = BorderGeometry.clearance(width: 2.0, scale: 1.25)
        #expect(abs(c125_20 - 2.4) < 1e-9) // ceil(2.5) = 3 -> 3/1.25 = 2.4
        let c125_25 = BorderGeometry.clearance(width: 2.5, scale: 1.25)
        #expect(abs(c125_25 - 3.2) < 1e-9) // ceil(3.125) = 4 -> 4/1.25 = 3.2

        // 1.5x Display (150% fractional scale)
        let c150_10 = BorderGeometry.clearance(width: 1.0, scale: 1.5)
        #expect(abs(c150_10 - (4.0 / 3.0)) < 1e-9) // ceil(1.5) = 2 -> 2/1.5 = 4/3
        let c150_20 = BorderGeometry.clearance(width: 2.0, scale: 1.5)
        #expect(abs(c150_20 - 2.0) < 1e-9) // ceil(3.0) = 3 -> 3/1.5 = 2.0
        let c150_21 = BorderGeometry.clearance(width: 2.1, scale: 1.5)
        #expect(abs(c150_21 - (8.0 / 3.0)) < 1e-9) // ceil(3.15) = 4 -> 4/1.5 = 8/3

        // 1.75x Display
        let c175_20 = BorderGeometry.clearance(width: 2.0, scale: 1.75)
        #expect(abs(c175_20 - (4.0 / 1.75)) < 1e-9) // ceil(3.5) = 4 -> 4/1.75

        // 2.5x Display
        let c250_11 = BorderGeometry.clearance(width: 1.1, scale: 2.5)
        #expect(abs(c250_11 - (3.0 / 2.5)) < 1e-9) // ceil(2.75) = 3 -> 3/2.5 = 1.2
    }

    @Test("Oracle: Clearance is always >= width, minimal, and physical pixel count is exactly integer")
    func testClearanceMathematicalOracle() {
        let scales: [CGFloat] = [1.0, 1.25, 1.3333333333, 1.5, 1.75, 2.0, 2.25, 2.5, 2.875, 3.0, 4.0]
        let testWidths: [CGFloat] = [0.01, 0.25, 0.5, 0.8, 1.0, 1.2, 1.5, 1.75, 2.0, 2.25, 2.5, 3.0, 3.333, 4.5, 7.8, 12.0]

        for s in scales {
            for w in testWidths {
                let c = BorderGeometry.clearance(width: w, scale: s)
                // Invariant 1: Clearance must be >= desired width
                #expect(c >= w, "Clearance \(c) must be >= width \(w) at scale \(s)")

                // Invariant 2: Physical pixel product (c * scale) must be an integer
                let physicalPixels = c * s
                #expect(abs(physicalPixels.rounded() - physicalPixels) < 1e-6,
                        "Physical pixels \(physicalPixels) not integer for w=\(w), s=\(s)")

                // Invariant 3: Minimal clearance (no wasted whole pixel)
                #expect(c - (1.0 / s) < w - 1e-9,
                        "Clearance \(c) not minimal for w=\(w), s=\(s)")
            }
        }
    }

    @Test("Clearance robustness: Zero, negative, NaN, and infinite inputs")
    func testClearanceAdversarialInputs() {
        // Zero width
        #expect(BorderGeometry.clearance(width: 0.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 0.0, scale: 1.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 0.0, scale: 1.25) == 0.0)

        // Negative width
        #expect(BorderGeometry.clearance(width: -0.0001, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -1.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -100.0, scale: 1.5) == 0.0)

        // Zero and negative scale
        #expect(BorderGeometry.clearance(width: 2.5, scale: 0.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: -1.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: -2.0) == 0.0)

        // NaN and Infinite inputs
        #expect(BorderGeometry.clearance(width: .nan, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.0, scale: .nan) == 0.0)
        #expect(BorderGeometry.clearance(width: .nan, scale: .nan) == 0.0)
        #expect(BorderGeometry.clearance(width: .infinity, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -.infinity, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.0, scale: .infinity) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.0, scale: -.infinity) == 0.0)
    }
}

// MARK: - Suite 2: Physical Pixel Snapping Adversarial Tests

@Suite("OmniCore Gen6 Challenger: Physical Pixel Snapping Adversarial Tests")
struct PixelSnappingChallengerTests {

    @Test("Pixel rounding on fractional scales (1.25x, 1.5x) preserves grid alignment")
    func testPixelRoundingFractionalScales() {
        let rect = CGRect(x: 10.3, y: 20.7, width: 300.2, height: 400.9)

        // 1.25x scale: grid step is 0.8 pt (1 / 1.25 = 0.8)
        let snapped125 = rect.roundedToPhysicalPixels(scale: 1.25)
        let x125 = snapped125.origin.x * 1.25
        let y125 = snapped125.origin.y * 1.25
        let maxX125 = snapped125.maxX * 1.25
        let maxY125 = snapped125.maxY * 1.25
        #expect(abs(x125.rounded() - x125) < 1e-6)
        #expect(abs(y125.rounded() - y125) < 1e-6)
        #expect(abs(maxX125.rounded() - maxX125) < 1e-6)
        #expect(abs(maxY125.rounded() - maxY125) < 1e-6)

        // 1.5x scale: grid step is 2/3 pt
        let snapped150 = rect.roundedToPhysicalPixels(scale: 1.5)
        let x150 = snapped150.origin.x * 1.5
        let y150 = snapped150.origin.y * 1.5
        let maxX150 = snapped150.maxX * 1.5
        let maxY150 = snapped150.maxY * 1.5
        #expect(abs(x150.rounded() - x150) < 1e-6)
        #expect(abs(y150.rounded() - y150) < 1e-6)
        #expect(abs(maxX150.rounded() - maxX150) < 1e-6)
        #expect(abs(maxY150.rounded() - maxY150) < 1e-6)
    }

    @Test("Pixel rounding on negative coordinates (multi-display secondary monitors)")
    func testNegativeCoordinatesPixelRounding() {
        let negRect = CGRect(x: -1920.333, y: -1080.667, width: 1920.333, height: 1080.667)

        for scale: CGFloat in [1.0, 1.25, 1.5, 2.0, 3.0] {
            let snapped = negRect.roundedToPhysicalPixels(scale: scale)
            #expect(snapped.width >= 0.0)
            #expect(snapped.height >= 0.0)

            let pxMinX = snapped.minX * scale
            let pxMinY = snapped.minY * scale
            let pxMaxX = snapped.maxX * scale
            let pxMaxY = snapped.maxY * scale
            #expect(abs(pxMinX.rounded() - pxMinX) < 1e-6)
            #expect(abs(pxMinY.rounded() - pxMinY) < 1e-6)
            #expect(abs(pxMaxX.rounded() - pxMaxX) < 1e-6)
            #expect(abs(pxMaxY.rounded() - pxMaxY) < 1e-6)
        }
    }

    @Test("Pixel rounding on degenerate, NaN, and inverted rects")
    func testDegenerateRectPixelRounding() {
        // Zero size
        let zeroRect = CGRect(x: 50.3, y: 75.8, width: 0, height: 0)
        let snappedZero = zeroRect.roundedToPhysicalPixels(scale: 2.0)
        #expect(snappedZero.width == 0.0)
        #expect(snappedZero.height == 0.0)

        // Negative size clamps to zero
        let negRect = CGRect(x: 100, y: 100, width: -50, height: -30)
        let snappedNeg = negRect.roundedToPhysicalPixels(scale: 2.0)
        #expect(snappedNeg.width >= 0.0)
        #expect(snappedNeg.height >= 0.0)

        // NaN and infinite scales safely return self
        let nanSnapped = zeroRect.roundedToPhysicalPixels(scale: .nan)
        #expect(nanSnapped == zeroRect)
        let zeroScaleSnapped = zeroRect.roundedToPhysicalPixels(scale: 0.0)
        #expect(zeroScaleSnapped == zeroRect)
    }
}

// MARK: - Suite 3: surfaceFrame and rimLayerFrame Boundary & Origin Invariants

@Suite("OmniCore Gen6 Challenger: surfaceFrame and rimLayerFrame Boundary & Origin Invariants")
struct BorderGeometryResolutionChallengerTests {

    @Test("Invariant Oracle: surfaceFrame and rimLayerFrame never clip boundaries or produce negative origins")
    func testSurfaceFrameAndRimLayerFrameNeverClippedNorNegative() {
        let scales: [CGFloat] = [1.0, 1.25, 1.33333333, 1.5, 1.75, 2.0, 2.5, 3.0]
        let rimWidths: [CGFloat] = [0.0, 0.5, 1.0, 1.25, 1.5, 2.0, 2.3, 2.5, 3.0, 4.0, 10.0]

        let testRects: [CGRect] = [
            // Standard centered window
            CGRect(x: 200, y: 200, width: 800, height: 600),
            // Multi-display negative coordinates
            CGRect(x: -1920, y: -1080, width: 1920, height: 1080),
            CGRect(x: -800.33, y: -400.75, width: 640.5, height: 480.25),
            // Window at exact (0, 0)
            CGRect(x: 0, y: 0, width: 1440, height: 900),
            // Fractional coordinates
            CGRect(x: 123.456, y: 789.012, width: 555.555, height: 333.333),
            // Very small window
            CGRect(x: 50, y: 50, width: 1, height: 1),
            // Zero-sized window
            CGRect(x: 100, y: 100, width: 0, height: 0),
            // Large 5K window
            CGRect(x: 0, y: 0, width: 5120, height: 2880),
        ]

        for scale in scales {
            for rimWidth in rimWidths {
                for rect in testRects {
                    let resolved = BorderGeometry.resolve(windowFrame: rect, rimWidth: rimWidth, scale: scale)
                    let snappedTarget = rect.roundedToPhysicalPixels(scale: scale)

                    // 1. surfaceFrame dimensions must be non-negative
                    #expect(resolved.surfaceFrame.width >= 0.0)
                    #expect(resolved.surfaceFrame.height >= 0.0)

                    // 2. rimLayerFrame origin in surface-local coordinates MUST NEVER BE NEGATIVE
                    #expect(resolved.rimLayerFrame.origin.x >= 0.0,
                            "rimLayerFrame.origin.x was negative: \(resolved.rimLayerFrame.origin.x) for rect \(rect), rimWidth \(rimWidth), scale \(scale)")
                    #expect(resolved.rimLayerFrame.origin.y >= 0.0,
                            "rimLayerFrame.origin.y was negative: \(resolved.rimLayerFrame.origin.y) for rect \(rect), rimWidth \(rimWidth), scale \(scale)")

                    // 3. rimLayerFrame must fit ENTIRELY inside surfaceFrame without boundary clipping
                    #expect(resolved.rimLayerFrame.maxX <= resolved.surfaceFrame.width + 1e-6,
                            "rimLayerFrame.maxX \(resolved.rimLayerFrame.maxX) exceeds surfaceFrame.width \(resolved.surfaceFrame.width)")
                    #expect(resolved.rimLayerFrame.maxY <= resolved.surfaceFrame.height + 1e-6,
                            "rimLayerFrame.maxY \(resolved.rimLayerFrame.maxY) exceeds surfaceFrame.height \(resolved.surfaceFrame.height)")

                    // 4. surfaceFrame must completely enclose target window
                    #expect(resolved.surfaceFrame.minX <= snappedTarget.minX + 1e-6)
                    #expect(resolved.surfaceFrame.minY <= snappedTarget.minY + 1e-6)
                    #expect(resolved.surfaceFrame.maxX >= snappedTarget.maxX - 1e-6)
                    #expect(resolved.surfaceFrame.maxY >= snappedTarget.maxY - 1e-6)

                    // 5. Perfect cancellation: surface origin + rimLayer local origin == snapped target origin
                    let reconstructedX = resolved.surfaceFrame.origin.x + resolved.rimLayerFrame.origin.x
                    let reconstructedY = resolved.surfaceFrame.origin.y + resolved.rimLayerFrame.origin.y
                    #expect(abs(reconstructedX - snappedTarget.origin.x) < 1e-6,
                            "Origin cancellation failed on X: \(reconstructedX) vs \(snappedTarget.origin.x)")
                    #expect(abs(reconstructedY - snappedTarget.origin.y) < 1e-6,
                            "Origin cancellation failed on Y: \(reconstructedY) vs \(snappedTarget.origin.y)")

                    // 6. Clearance symmetry: margins on all edges equal clearance
                    if rimWidth > 0 {
                        let leftMargin = snappedTarget.minX - resolved.surfaceFrame.minX
                        let topMargin = snappedTarget.minY - resolved.surfaceFrame.minY
                        let rightMargin = resolved.surfaceFrame.maxX - snappedTarget.maxX
                        let bottomMargin = resolved.surfaceFrame.maxY - snappedTarget.maxY
                        #expect(abs(leftMargin - resolved.clearance) < 1e-6)
                        #expect(abs(topMargin - resolved.clearance) < 1e-6)
                        #expect(abs(rightMargin - resolved.clearance) < 1e-6)
                        #expect(abs(bottomMargin - resolved.clearance) < 1e-6)
                    } else {
                        #expect(resolved.clearance == 0.0)
                        #expect(resolved.surfaceFrame == snappedTarget)
                        #expect(resolved.rimLayerFrame.origin == .zero)
                    }
                }
            }
        }
    }

    @Test("5,000-iteration randomized fuzzing harness: surfaceFrame and rimLayerFrame invariants")
    func testRandomizedBorderGeometryFuzzing() {
        var rng = UInt64(1337_2026_0919)
        func nextDouble(min: Double, max: Double) -> Double {
            rng ^= rng << 13
            rng ^= rng >> 7
            rng ^= rng << 17
            let unit = Double(rng & 0x001F_FFFF_FFFF_FFFF) / Double(0x001F_FFFF_FFFF_FFFF)
            return min + unit * (max - min)
        }

        let scales: [CGFloat] = [1.0, 1.25, 1.5, 2.0, 3.0]

        for _ in 0..<5000 {
            let x = nextDouble(min: -4000.0, max: 4000.0)
            let y = nextDouble(min: -4000.0, max: 4000.0)
            let w = nextDouble(min: 0.0, max: 3000.0)
            let h = nextDouble(min: 0.0, max: 2000.0)
            let rim = nextDouble(min: 0.0, max: 15.0)
            let s = scales[Int(rng % UInt64(scales.count))]

            let rect = CGRect(x: x, y: y, width: w, height: h)
            let resolved = BorderGeometry.resolve(windowFrame: rect, rimWidth: rim, scale: s)

            #expect(resolved.rimLayerFrame.origin.x >= 0.0)
            #expect(resolved.rimLayerFrame.origin.y >= 0.0)
            #expect(resolved.rimLayerFrame.maxX <= resolved.surfaceFrame.width + 1e-5)
            #expect(resolved.rimLayerFrame.maxY <= resolved.surfaceFrame.height + 1e-5)
            #expect(resolved.surfaceFrame.width >= 0.0)
            #expect(resolved.surfaceFrame.height >= 0.0)
        }
    }

    @Test("Adversarial zero and negative rim widths")
    func testZeroAndNegativeRimWidth() {
        let frame = CGRect(x: 150, y: 250, width: 500, height: 400)
        for negWidth: CGFloat in [0.0, -0.001, -1.0, -100.0] {
            let resolved = BorderGeometry.resolve(windowFrame: frame, rimWidth: negWidth, scale: 2.0)
            #expect(resolved.clearance == 0.0)
            #expect(resolved.surfaceFrame == frame.roundedToPhysicalPixels(scale: 2.0))
            #expect(resolved.rimLayerFrame.origin == .zero)
            #expect(resolved.rimLayerFrame.size == frame.roundedToPhysicalPixels(scale: 2.0).size)
        }
    }
}

// MARK: - Suite 4: Dwindle Layout Engine & Window Inset Exact Clearance Tests

@Suite("OmniCore Gen6 Challenger: Dwindle Window Insets Clearance & Overlap Tests")
struct DwindleWindowInsetsChallengerTests {

    @Test("Adjacent leaf rects leave exact clearance without overlap in 2-window split")
    func testTwoWindowAdjacentLeafClearance() {
        var settings = DwindleSettings.default
        settings.innerGap = 12.0
        settings.outerGaps = GapInsets(top: 10, left: 15, bottom: 20, right: 25)
        settings.windowInset = 4.0 // 4pt clearance on each edge

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 101, owningPID: 100, level: 0, bounds: .zero, title: "Left"))
        tree.insert(window: WindowInfo(id: 102, owningPID: 100, level: 0, bounds: .zero, title: "Right"))

        let tilingArea = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let solved = tree.solve(in: tilingArea)

        guard let r1 = solved[101], let r2 = solved[102] else {
            Issue.record("Failed to solve frames for windows 101 and 102")
            return
        }

        // 1. Zero overlap: Intersection must be empty/null
        #expect(r1.intersection(r2).isNull || r1.intersection(r2).isEmpty)

        // 2. Exact clearance between adjacent windows: innerGap + 2 * windowInset
        let expectedClearance = settings.innerGap + (2.0 * settings.windowInset) // 12 + 8 = 20
        let actualClearance = r2.minX - r1.maxX
        #expect(abs(actualClearance - expectedClearance) < 1e-5,
                "Expected clearance \(expectedClearance), got \(actualClearance)")

        // 3. Exact outer gap + windowInset clearance at boundaries
        let usableMinX = tilingArea.minX + settings.outerGaps.left // 15
        let usableMaxX = tilingArea.maxX - settings.outerGaps.right // 1920 - 25 = 1895
        let usableMinY = tilingArea.minY + settings.outerGaps.top // 10
        let usableMaxY = tilingArea.maxY - settings.outerGaps.bottom // 1080 - 20 = 1060

        #expect(abs((r1.minX - usableMinX) - settings.windowInset) < 1e-5)
        #expect(abs((usableMaxX - r2.maxX) - settings.windowInset) < 1e-5)
        #expect(abs((r1.minY - usableMinY) - settings.windowInset) < 1e-5)
        #expect(abs((usableMaxY - r1.maxY) - settings.windowInset) < 1e-5)

        // 4. If window 1 renders a border surface expanded outward by windowInset:
        // Its surface left edge touches usableMinX exactly (15.0), and right edge touches r1.maxX + windowInset.
        // Window 2's surface left edge is r2.minX - windowInset.
        // Distance between border surfaces = (r2.minX - windowInset) - (r1.maxX + windowInset) = innerGap (12.0)!
        let borderSurface1Right = r1.maxX + settings.windowInset
        let borderSurface2Left = r2.minX - settings.windowInset
        #expect(abs((borderSurface2Left - borderSurface1Right) - settings.innerGap) < 1e-5,
                "Border surfaces do not leave exact innerGap!")
    }

    @Test("Adjacent leaf rects in vertical split leave exact clearance")
    func testVerticalSplitClearance() {
        var settings = DwindleSettings.default
        settings.smartSplit = false
        settings.innerGap = 8.0
        settings.outerGaps = .zero
        settings.windowInset = 2.5

        let tree = DwindleTree(settings: settings)
        let rootLeaf = tree.insert(window: WindowInfo(id: 1, owningPID: 1, level: 0, bounds: .zero, title: "Top"))
        rootLeaf.preserveSplit = true
        rootLeaf.splitType = .vertical
        tree.insert(window: WindowInfo(id: 2, owningPID: 1, level: 0, bounds: .zero, title: "Bottom"))

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        guard let r1 = solved[1], let r2 = solved[2] else {
            Issue.record("Failed to solve frames")
            return
        }

        #expect(r1.intersection(r2).isNull || r1.intersection(r2).isEmpty)
        let verticalClearance = r2.minY - r1.maxY
        let expectedVertical = settings.innerGap + 2.0 * settings.windowInset // 8 + 5 = 13
        #expect(abs(verticalClearance - expectedVertical) < 1e-5)
    }

    @Test("Multi-window BSP tree (4, 8, 12 windows) has zero overlap and positive areas across all leaves")
    func testMultiWindowClearanceAndNoOverlap() {
        for windowCount in [3, 4, 6, 8, 12] {
            var settings = DwindleSettings.default
            settings.innerGap = 10.0
            settings.outerGap = 15.0
            settings.windowInset = 3.0

            let tree = DwindleTree(settings: settings)
            for i in 1...windowCount {
                tree.insert(window: WindowInfo(id: UInt32(i), owningPID: 1, level: 0, bounds: .zero, title: "W\(i)"))
            }

            let tilingArea = CGRect(x: 0, y: 0, width: 2560, height: 1440)
            let solved = tree.solve(in: tilingArea)

            #expect(solved.count == windowCount)

            let rects = Array(solved.values)
            for i in 0..<rects.count {
                let r_i = rects[i]
                #expect(r_i.width >= 1.0)
                #expect(r_i.height >= 1.0)

                for j in (i + 1)..<rects.count {
                    let r_j = rects[j]
                    let intersection = r_i.intersection(r_j)
                    #expect(intersection.isNull || intersection.isEmpty || intersection.width * intersection.height < 1e-5,
                            "Windows \(i) and \(j) overlapped: \(r_i) vs \(r_j)")
                }
            }
        }
    }

    @Test("Fullscreen windows remain un-inset and cover full tiling area")
    func testFullscreenWindowsRemainUninset() {
        var settings = DwindleSettings.default
        settings.innerGap = 12.0
        settings.outerGap = 20.0
        settings.windowInset = 5.0

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 1, level: 0, bounds: .zero, title: "W1"))
        tree.insert(window: WindowInfo(id: 2, owningPID: 1, level: 0, bounds: .zero, title: "W2"))
        tree.insert(window: WindowInfo(id: 3, owningPID: 1, level: 0, bounds: .zero, title: "W3"))

        let tilingArea = CGRect(x: 100, y: 100, width: 1920, height: 1080)

        // Toggle window 2 to fullscreen
        _ = tree.toggleFullscreen(windowID: 2)

        let solved = tree.solve(in: tilingArea)
        guard let rFullscreen = solved[2], let r1 = solved[1], let r3 = solved[3] else {
            Issue.record("Failed to solve frames")
            return
        }

        // Fullscreen window must match tilingArea EXACTLY (not inset by outerGap or windowInset)
        #expect(rFullscreen == tilingArea, "Fullscreen window was inset! Expected \(tilingArea), got \(rFullscreen)")

        // Background windows must retain valid, inset tiled frames
        #expect(r1.width > 0 && r1.height > 0)
        #expect(r3.width > 0 && r3.height > 0)
        #expect(r1 != tilingArea)
        #expect(r3 != tilingArea)

        // Untoggle fullscreen: window 2 returns to properly inset layout
        _ = tree.toggleFullscreen(windowID: 2)
        let unfullscreenSolved = tree.solve(in: tilingArea)
        guard let r2Normal = unfullscreenSolved[2] else {
            Issue.record("Failed to solve frame after untoggling fullscreen")
            return
        }
        #expect(r2Normal != tilingArea)
        #expect(r2Normal.width < tilingArea.width)
    }

    @Test("Single window layout modes with windowInset")
    func testSingleWindowModesWithWindowInset() {
        var settings = DwindleSettings.default
        settings.outerGap = 16.0
        settings.windowInset = 3.0

        let tilingArea = CGRect(x: 0, y: 0, width: 1200, height: 800)

        // Mode 1: Fullscreen toggled single window is un-inset
        let tree1 = DwindleTree(settings: settings)
        tree1.insert(window: WindowInfo(id: 1, owningPID: 1, level: 0, bounds: .zero, title: "W1"))
        _ = tree1.toggleFullscreen(windowID: 1)
        let solved1 = tree1.solve(in: tilingArea)
        #expect(solved1[1] == tilingArea)

        // Mode 2: Tiled single window respects outerGap AND windowInset
        settings.singleWindowMode = .tiled
        let tree2 = DwindleTree(settings: settings)
        tree2.insert(window: WindowInfo(id: 2, owningPID: 1, level: 0, bounds: .zero, title: "W2"))
        let solved2 = tree2.solve(in: tilingArea)
        let expectedX = 16.0 + 3.0 // outerGap + windowInset
        let expectedY = 16.0 + 3.0
        let expectedW = 1200.0 - 2.0 * (16.0 + 3.0)
        let expectedH = 800.0 - 2.0 * (16.0 + 3.0)
        #expect(abs((solved2[2]?.origin.x ?? 0) - expectedX) < 1e-5)
        #expect(abs((solved2[2]?.origin.y ?? 0) - expectedY) < 1e-5)
        #expect(abs((solved2[2]?.width ?? 0) - expectedW) < 1e-5)
        #expect(abs((solved2[2]?.height ?? 0) - expectedH) < 1e-5)

        // Mode 3: Fit single window is aspect-fit square with windowInset
        settings.singleWindowMode = .fit
        let tree3 = DwindleTree(settings: settings)
        tree3.insert(window: WindowInfo(id: 3, owningPID: 1, level: 0, bounds: .zero, title: "W3"))
        let solved3 = tree3.solve(in: tilingArea)
        guard let r3 = solved3[3] else {
            Issue.record("Failed to solve frame for fit mode")
            return
        }
        #expect(abs(r3.width - r3.height) < 1e-5) // Square
        #expect(r3.width > 0)
    }

    @Test("Tabbed container windows share the exact same inset rect")
    func testTabbedContainerWindowsShareInsetRect() {
        var settings = DwindleSettings.default
        settings.windowInset = 3.5
        settings.innerGap = 8.0

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 1, level: 0, bounds: .zero, title: "Tab1"))
        tree.insert(window: WindowInfo(id: 2, owningPID: 1, level: 0, bounds: .zero, title: "Tab2"))
        _ = tree.groupIntoTab(windowID: 2, targetID: 1)

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1000, height: 800))
        #expect(solved[1] != nil)
        #expect(solved[2] != nil)
        #expect(solved[1] == solved[2])
    }

    @Test("DwindleLayoutEngine dynamic setWindowInset across multiple workspaces")
    func testDwindleLayoutEngineSetWindowInsetDynamic() {
        let engine = DwindleLayoutEngine()
        let t1 = engine.tree(for: 1)
        let t2 = engine.tree(for: 2)

        t1.insert(window: WindowInfo(id: 10, owningPID: 1, level: 0, bounds: .zero, title: "W10"))
        t2.insert(window: WindowInfo(id: 20, owningPID: 1, level: 0, bounds: .zero, title: "W20"))

        // Update via rimWidth and scale: rimWidth 2.3 at 2.0x scale -> ceil(4.6)/2 = 2.5
        engine.setWindowInset(rimWidth: 2.3, backingScale: 2.0)
        #expect(engine.settings.windowInset == 2.5)
        #expect(t1.settings.windowInset == 2.5)
        #expect(t2.settings.windowInset == 2.5)

        // Verify newly created trees also inherit the inset
        let t3 = engine.tree(for: 3)
        #expect(t3.settings.windowInset == 2.5)

        // Negative inset clamped to zero safely
        engine.setWindowInset(-5.0)
        #expect(engine.settings.windowInset == 0.0)
        #expect(t1.settings.windowInset == 0.0)
    }

    @Test("500-iteration random layout operations stress harness: zero overlap and valid boundaries")
    func testRandomizedDwindleStressHarness() {
        var rng = UInt64(2026_0919_0700)
        func nextInt(max: Int) -> Int {
            rng ^= rng << 13
            rng ^= rng >> 7
            rng ^= rng << 17
            return Int(rng % UInt64(max))
        }

        var settings = DwindleSettings.default
        settings.innerGap = 8.0
        settings.outerGap = 10.0
        settings.windowInset = 3.0

        let tree = DwindleTree(settings: settings)
        var windowIDCounter: UInt32 = 1

        for _ in 0..<500 {
            let op = nextInt(max: 5)
            switch op {
            case 0: // Insert
                if windowIDCounter < 30 {
                    windowIDCounter += 1
                    tree.insert(window: WindowInfo(id: windowIDCounter, owningPID: 1, level: 0, bounds: .zero, title: "W\(windowIDCounter)"))
                }
            case 1: // Remove
                if windowIDCounter > 3 {
                    let targetID = UInt32(nextInt(max: Int(windowIDCounter)) + 1)
                    tree.remove(windowID: targetID)
                }
            case 2: // Update windowInset
                let insets: [CGFloat] = [0.0, 1.0, 2.5, 4.0, 6.0]
                tree.settings.windowInset = insets[nextInt(max: insets.count)]
            case 3: // Toggle fullscreen
                let targetID = UInt32(nextInt(max: Int(windowIDCounter)) + 1)
                _ = tree.toggleFullscreen(windowID: targetID)
            default: // Re-solve
                break
            }

            let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            for (_, rect) in solved {
                #expect(rect.width >= 1.0)
                #expect(rect.height >= 1.0)
                #expect(!rect.origin.x.isNaN)
                #expect(!rect.origin.y.isNaN)
            }
        }
    }

    @Test("Enormous windowInset exceeding tilingArea dimensions is clamped to safe minimum size")
    func testEnormousWindowInsetClamping() {
        var settings = DwindleSettings.default
        settings.windowInset = 1000.0 // Far exceeds 400x300 tiling area

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 1, level: 0, bounds: .zero, title: "W1"))
        tree.insert(window: WindowInfo(id: 2, owningPID: 1, level: 0, bounds: .zero, title: "W2"))

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 400, height: 300))
        guard let r1 = solved[1], let r2 = solved[2] else {
            Issue.record("Failed to solve frames")
            return
        }

        #expect(r1.width >= 1.0)
        #expect(r1.height >= 1.0)
        #expect(r2.width >= 1.0)
        #expect(r2.height >= 1.0)
    }

    @Test("Multi-display negative tilingArea preserves clearance and window insets")
    func testNegativeDisplayTilingArea() {
        var settings = DwindleSettings.default
        settings.outerGaps = GapInsets(all: 10.0)
        settings.innerGap = 12.0
        settings.windowInset = 3.0

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 1, level: 0, bounds: .zero, title: "Left"))
        tree.insert(window: WindowInfo(id: 2, owningPID: 1, level: 0, bounds: .zero, title: "Right"))

        let negArea = CGRect(x: -2560, y: -1440, width: 2560, height: 1440)
        let solved = tree.solve(in: negArea)

        guard let r1 = solved[1], let r2 = solved[2] else {
            Issue.record("Failed to solve frames")
            return
        }

        #expect(r1.intersection(r2).isNull || r1.intersection(r2).isEmpty)
        let clearance = r2.minX - r1.maxX
        #expect(abs(clearance - (12.0 + 6.0)) < 1e-5)
        #expect(abs(r1.minX - (-2560.0 + 10.0 + 3.0)) < 1e-5)
    }

    @Test("Deep tree 64-window dwindle layout scalability and no overlap")
    func testDeepTree64WindowLayout() {
        var settings = DwindleSettings.default
        settings.innerGap = 4.0
        settings.windowInset = 1.5

        let tree = DwindleTree(settings: settings)
        for i in 1...64 {
            tree.insert(window: WindowInfo(id: UInt32(i), owningPID: 1, level: 0, bounds: .zero, title: "W\(i)"))
        }

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 3840, height: 2160))
        #expect(solved.count == 64)

        let rects = Array(solved.values)
        for r in rects {
            #expect(r.width >= 1.0)
            #expect(r.height >= 1.0)
        }

        // Verify zero overlap among all 64 windows
        for i in 0..<rects.count {
            for j in (i + 1)..<rects.count {
                let inter = rects[i].intersection(rects[j])
                #expect(inter.isNull || inter.isEmpty || inter.width * inter.height < 1e-4)
            }
        }
    }
}
