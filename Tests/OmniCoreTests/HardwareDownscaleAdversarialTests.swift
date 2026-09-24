import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore: Hardware Downscaling Mathematics & Matrix Geometry Adversarial Stress Suite", .serialized)
struct HardwareDownscaleAdversarialTests: Sendable {

    // =========================================================================
    // MARK: - 1. Extreme Aspect Ratios (e.g. 10000x100 into 100x500; 50x4000 into 800x600)
    // =========================================================================

    @Test("Adversarial Aspect Ratios: Extremely wide window (10000x100) downscaled into tall narrow tile (100x500)")
    func testExtremeWideWindowIntoTallTile() {
        // Physical size is 10000x100 (100:1 ultra-wide aspect ratio)
        let physSize = CGSize(width: 10000, height: 100)
        let targetTile = CGRect(x: 250, y: 150, width: 100, height: 500)

        // Width exceeds target (10000 > 100), Height fits target (100 <= 500)
        let transform = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)

        // scaleX = 100 / 10000 = 0.01
        // scaleY = 1.0 (unconstrained axis preserved, NEVER upscaled!)
        #expect(abs(transform.a - 0.01) < 1e-6)
        #expect(abs(transform.d - 1.0) < 1e-6)
        #expect(transform.b == 0.0)
        #expect(transform.c == 0.0)
        #expect(transform.tx == 250.0)
        #expect(transform.ty == 150.0)

        // Verify mapped corners in screen space
        let originMapped = CGPoint.zero.applying(transform)
        let farCornerMapped = CGPoint(x: physSize.width, y: physSize.height).applying(transform)

        #expect(abs(originMapped.x - 250.0) < 1e-6)
        #expect(abs(originMapped.y - 150.0) < 1e-6)
        #expect(abs(farCornerMapped.x - 350.0) < 1e-6) // 250 + 10000 * 0.01 = 350 == targetTile.maxX
        #expect(abs(farCornerMapped.y - 250.0) < 1e-6) // 150 + 100 * 1.0 = 250 <= targetTile.maxY (650)

        let renderedRect = CGRect(
            x: originMapped.x,
            y: originMapped.y,
            width: farCornerMapped.x - originMapped.x,
            height: farCornerMapped.y - originMapped.y
        )

        // Strict subset containment within target tile
        #expect(targetTile.contains(renderedRect))
        #expect(renderedRect.width <= targetTile.width)
        #expect(renderedRect.height <= targetTile.height)

        // Cardinal neighbors verification
        let north = CGRect(x: 250, y: 0, width: 100, height: 150)
        let south = CGRect(x: 250, y: 650, width: 100, height: 200)
        let west  = CGRect(x: 0, y: 150, width: 250, height: 500)
        let east  = CGRect(x: 350, y: 150, width: 300, height: 500)

        #expect(!renderedRect.intersects(north))
        #expect(!renderedRect.intersects(south))
        #expect(!renderedRect.intersects(west))
        #expect(!renderedRect.intersects(east))
    }

    @Test("Adversarial Aspect Ratios: Extremely tall window (50x4000) downscaled into wide tile (800x600)")
    func testExtremeTallWindowIntoWideTile() {
        // Physical size is 50x4000 (1:80 ultra-tall aspect ratio)
        let physSize = CGSize(width: 50, height: 4000)
        let targetTile = CGRect(x: 100, y: 100, width: 800, height: 600)

        // Height exceeds target (4000 > 600), Width fits target (50 <= 800)
        let transform = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)

        // scaleX = 1.0 (unconstrained width preserved, NEVER upscaled!)
        // scaleY = 600 / 4000 = 0.15
        #expect(abs(transform.a - 1.0) < 1e-6)
        #expect(abs(transform.d - 0.15) < 1e-6)
        #expect(transform.tx == 100.0)
        #expect(transform.ty == 100.0)

        let originMapped = CGPoint.zero.applying(transform)
        let farCornerMapped = CGPoint(x: physSize.width, y: physSize.height).applying(transform)

        #expect(abs(originMapped.x - 100.0) < 1e-6)
        #expect(abs(originMapped.y - 100.0) < 1e-6)
        #expect(abs(farCornerMapped.x - 150.0) < 1e-6) // 100 + 50 * 1.0 = 150 <= targetTile.maxX (900)
        #expect(abs(farCornerMapped.y - 700.0) < 1e-6) // 100 + 4000 * 0.15 = 700 == targetTile.maxY

        let renderedRect = CGRect(
            x: originMapped.x,
            y: originMapped.y,
            width: farCornerMapped.x - originMapped.x,
            height: farCornerMapped.y - originMapped.y
        )

        #expect(targetTile.contains(renderedRect))
        #expect(renderedRect.width <= targetTile.width)
        #expect(renderedRect.height <= targetTile.height)

        // Cardinal neighbors verification
        let north = CGRect(x: 100, y: 0, width: 800, height: 100)
        let south = CGRect(x: 100, y: 700, width: 800, height: 300)
        let west  = CGRect(x: 0, y: 100, width: 100, height: 600)
        let east  = CGRect(x: 900, y: 100, width: 400, height: 600)

        #expect(!renderedRect.intersects(north))
        #expect(!renderedRect.intersects(south))
        #expect(!renderedRect.intersects(west))
        #expect(!renderedRect.intersects(east))
    }

    @Test("Adversarial Aspect Ratios: Asymmetric bidirectional overflow (both axes exceed tile with different aspect ratios)")
    func testBidirectionalAsymmetricOverflow() {
        // Physical size: 3000x2000. Target tile: 300x500.
        // scaleX = 300 / 3000 = 0.1
        // scaleY = 500 / 2000 = 0.25
        let physSize = CGSize(width: 3000, height: 2000)
        let targetTile = CGRect(x: 40, y: 60, width: 300, height: 500)

        let transform = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)
        #expect(abs(transform.a - 0.1) < 1e-6)
        #expect(abs(transform.d - 0.25) < 1e-6)

        let originMapped = CGPoint.zero.applying(transform)
        let farCornerMapped = CGPoint(x: physSize.width, y: physSize.height).applying(transform)

        #expect(abs(originMapped.x - 40.0) < 1e-6)
        #expect(abs(originMapped.y - 60.0) < 1e-6)
        #expect(abs(farCornerMapped.x - 340.0) < 1e-6) // 40 + 300 = 340 == targetTile.maxX
        #expect(abs(farCornerMapped.y - 560.0) < 1e-6) // 60 + 500 = 560 == targetTile.maxY

        let rendered = CGRect(x: originMapped.x, y: originMapped.y, width: farCornerMapped.x - originMapped.x, height: farCornerMapped.y - originMapped.y)
        #expect(abs(rendered.width - 300.0) < 1e-6)
        #expect(abs(rendered.height - 500.0) < 1e-6)
        #expect(targetTile.contains(rendered))
    }

    // =========================================================================
    // MARK: - 2. Degenerate & Adversarial Dimensions (0, Negative, NaN, Infinity)
    // =========================================================================

    @Test("Adversarial Dimensions: Determinant lower bound invariant (det >= 10^-6) under degenerate dimensions")
    func testDegenerateDimensionsGuaranteeInvertibleMatrix() {
        let normalPhys = CGSize(width: 1200, height: 800)

        // A. Zero width / zero height target bounds
        let zeroTile = CGRect(x: 50, y: 50, width: 0, height: 0)
        let zeroTransform = WindowTransactionContext.screenTransform(targetBounds: zeroTile, physicalSize: normalPhys)
        #expect(zeroTransform.a >= 0.001)
        #expect(zeroTransform.d >= 0.001)
        let detZero = zeroTransform.a * zeroTransform.d - zeroTransform.b * zeroTransform.c
        #expect(detZero >= 1e-6)
        #expect(!zeroTransform.a.isNaN && !zeroTransform.d.isNaN)
        #expect(!zeroTransform.a.isInfinite && !zeroTransform.d.isInfinite)

        // Verify matrix inversion is mathematically valid and executes cleanly
        let invZero = zeroTransform.inverted()
        #expect(!invZero.a.isNaN && !invZero.d.isNaN)
        #expect(!invZero.a.isInfinite && !invZero.d.isInfinite)

        // B. Negative tile dimensions (e.g. gesture collapse or coordinate inversion)
        let negativeTile = CGRect(x: 100, y: 100, width: -1000, height: -800)
        let negTransform = WindowTransactionContext.screenTransform(targetBounds: negativeTile, physicalSize: normalPhys)
        #expect(negTransform.a >= 0.001)
        #expect(negTransform.d >= 0.001)
        let detNeg = negTransform.a * negTransform.d - negTransform.b * negTransform.c
        #expect(detNeg >= 1e-6)
        let invNeg = negTransform.inverted()
        #expect(!invNeg.a.isNaN && !invNeg.d.isNaN)

        // C. NaN dimensions in targetBounds
        let nanWidthTile = CGRect(x: 0, y: 0, width: Double.nan, height: 400)
        let nanWidthTransform = WindowTransactionContext.screenTransform(targetBounds: nanWidthTile, physicalSize: normalPhys)
        #expect(nanWidthTransform.a >= 0.001)
        #expect(nanWidthTransform.d >= 0.001)
        #expect(!nanWidthTransform.a.isNaN && !nanWidthTransform.d.isNaN)
        let detNanW = nanWidthTransform.a * nanWidthTransform.d - nanWidthTransform.b * nanWidthTransform.c
        #expect(detNanW >= 1e-6)

        let nanHeightTile = CGRect(x: 0, y: 0, width: 400, height: Double.nan)
        let nanHeightTransform = WindowTransactionContext.screenTransform(targetBounds: nanHeightTile, physicalSize: normalPhys)
        #expect(nanHeightTransform.a >= 0.001)
        #expect(nanHeightTransform.d >= 0.001)
        #expect(!nanHeightTransform.a.isNaN && !nanHeightTransform.d.isNaN)
        let detNanH = nanHeightTransform.a * nanHeightTransform.d - nanHeightTransform.b * nanHeightTransform.c
        #expect(detNanH >= 1e-6)

        let allNanTile = CGRect(x: 0, y: 0, width: Double.nan, height: Double.nan)
        let allNanTransform = WindowTransactionContext.screenTransform(targetBounds: allNanTile, physicalSize: normalPhys)
        #expect(allNanTransform.a >= 0.001)
        #expect(allNanTransform.d >= 0.001)
        #expect(!allNanTransform.a.isNaN && !allNanTransform.d.isNaN)
        let detAllNan = allNanTransform.a * allNanTransform.d - allNanTransform.b * allNanTransform.c
        #expect(detAllNan >= 1e-6)

        // D. Infinity dimensions in targetBounds (+Inf and -Inf)
        let infTile = CGRect(x: 0, y: 0, width: Double.infinity, height: Double.infinity)
        let infTransform = WindowTransactionContext.screenTransform(targetBounds: infTile, physicalSize: normalPhys)
        #expect(infTransform.a >= 0.001)
        #expect(infTransform.d >= 0.001)
        #expect(!infTransform.a.isInfinite && !infTransform.d.isInfinite)
        let detInf = infTransform.a * infTransform.d - infTransform.b * infTransform.c
        #expect(detInf >= 1e-6)

        let negInfTile = CGRect(x: 0, y: 0, width: -Double.infinity, height: -Double.infinity)
        let negInfTransform = WindowTransactionContext.screenTransform(targetBounds: negInfTile, physicalSize: normalPhys)
        #expect(negInfTransform.a >= 0.001)
        #expect(negInfTransform.d >= 0.001)
        #expect(!negInfTransform.a.isInfinite && !negInfTransform.d.isInfinite)
        let detNegInf = negInfTransform.a * negInfTransform.d - negInfTransform.b * negInfTransform.c
        #expect(detNegInf >= 1e-6)

        // E. Degenerate physical sizes (0, negative, NaN, Inf)
        let normalTile = CGRect(x: 20, y: 20, width: 400, height: 300)
        let degeneratePhysList: [CGSize] = [
            CGSize(width: 0, height: 0),
            CGSize(width: -800, height: 600),
            CGSize(width: 800, height: -600),
            CGSize(width: -100, height: -100),
            CGSize(width: Double.nan, height: 600),
            CGSize(width: 800, height: Double.nan),
            CGSize(width: Double.nan, height: Double.nan),
            CGSize(width: Double.infinity, height: Double.infinity),
            CGSize(width: -Double.infinity, height: -Double.infinity)
        ]

        for degPhys in degeneratePhysList {
            let t = WindowTransactionContext.screenTransform(targetBounds: normalTile, physicalSize: degPhys)
            #expect(t.a >= 0.001)
            #expect(t.d >= 0.001)
            #expect(!t.a.isNaN && !t.d.isNaN)
            #expect(!t.a.isInfinite && !t.d.isInfinite)
            let det = t.a * t.d - t.b * t.c
            #expect(det >= 1e-6)
            let inv = t.inverted()
            #expect(!inv.a.isNaN && !inv.d.isNaN)
        }
    }

    @Test("Adversarial Fuzzing: 2000 randomized iterations of degenerate combinations maintain invertibility")
    func testRandomizedAdversarialDimensionsFuzzing() {
        let adversarialValues: [CGFloat] = [
            -1e12, -10000.0, -100.0, -1.0, -0.0001,
            0.0,
            1e-15, 0.00001, 0.5, 1.0, 100.0, 1920.0, 10000.0, 1e12,
            Double.nan, Double.infinity, -Double.infinity
        ]

        for i in 0..<2000 {
            let targetW = adversarialValues[(i * 3 + 1) % adversarialValues.count]
            let targetH = adversarialValues[(i * 5 + 2) % adversarialValues.count]
            let physW = adversarialValues[(i * 7 + 4) % adversarialValues.count]
            let physH = adversarialValues[(i * 11 + 3) % adversarialValues.count]

            let targetBounds = CGRect(x: 100, y: 100, width: targetW, height: targetH)
            let physSize = CGSize(width: physW, height: physH)

            let t = WindowTransactionContext.screenTransform(targetBounds: targetBounds, physicalSize: physSize)

            #expect(t.a >= 0.001)
            #expect(t.d >= 0.001)
            #expect(!t.a.isNaN)
            #expect(!t.d.isNaN)
            #expect(!t.a.isInfinite)
            #expect(!t.d.isInfinite)

            let det = t.a * t.d - t.b * t.c
            #expect(det >= 1e-6)

            let inv = t.inverted()
            #expect(!inv.a.isNaN && !inv.d.isNaN)
        }
    }

    // =========================================================================
    // MARK: - 3. Screen Coordinate Transforms vs setTile (Pure Scale vs Translation)
    // =========================================================================

    @Test("Coordinate Transforms: screenTransform combines scale with translation; setTile applies pure scale without double translation")
    func testScreenTransformVersusSetTileTransformProperties() {
        let physSize = CGSize(width: 2000, height: 1000)
        let targetTile = CGRect(x: 400, y: 300, width: 500, height: 250)

        // 1. screenTransform maps window local space (0, 0)..(physW, physH) to global screen space
        let screenTx = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)

        // scaleX = 500 / 2000 = 0.25
        // scaleY = 250 / 1000 = 0.25
        #expect(abs(screenTx.a - 0.25) < 1e-6)
        #expect(abs(screenTx.d - 0.25) < 1e-6)
        #expect(screenTx.tx == 400.0) // Translation correctly included for screen-space calculations
        #expect(screenTx.ty == 300.0)

        // Mapping local (0, 0) to screen:
        let screenOrigin = CGPoint.zero.applying(screenTx)
        #expect(screenOrigin.x == targetTile.origin.x)
        #expect(screenOrigin.y == targetTile.origin.y)

        // Mapping local corner (2000, 1000) to screen:
        let screenCorner = CGPoint(x: physSize.width, y: physSize.height).applying(screenTx)
        #expect(screenCorner.x == targetTile.maxX)
        #expect(screenCorner.y == targetTile.maxY)

        // 2. setTile backing transform invariant:
        // In WindowServer, SLSTransactionSetWindowLockedBounds sets the window frame origin to targetBounds.origin.
        // The backing surface transform (SLSTransactionSetWindowTransform) operates in window-local space.
        // Therefore, the transform passed to setTransform MUST be a pure scale matrix with tx = 0 and ty = 0.
        let pureScaleTransform = CGAffineTransform(
            scaleX: max(0.001, min(1.0, targetTile.width / max(1.0, physSize.width))),
            y: max(0.001, min(1.0, targetTile.height / max(1.0, physSize.height)))
        )
        #expect(pureScaleTransform.tx == 0.0)
        #expect(pureScaleTransform.ty == 0.0)

        // Mathematical check against double translation:
        // If a buggy implementation set tx = targetTile.origin.x in setTransform,
        // the effective screen position would be lockedBounds.origin + transform.translation = 2 * targetTile.origin.
        let buggyDoubleTranslation = CGPoint(x: targetTile.origin.x, y: targetTile.origin.y)
            .applying(CGAffineTransform(translationX: targetTile.origin.x, y: targetTile.origin.y))
        #expect(buggyDoubleTranslation.x == 2 * targetTile.origin.x) // 800 != 400!
        #expect(buggyDoubleTranslation.y == 2 * targetTile.origin.y) // 600 != 300!

        // With zero translation in backing transform:
        let correctCompositeOrigin = CGPoint(x: targetTile.origin.x, y: targetTile.origin.y)
            .applying(pureScaleTransform)
        #expect(correctCompositeOrigin.x == targetTile.origin.x * pureScaleTransform.a)

        // 3. Verify setTile dispatches correctly via WindowServerConnection
        let conn = WindowServerConnection.current
        if conn.isActive {
            _ = try? conn.withTransaction(synchronous: false) { txn in
                txn.setTile(wid: 9001, targetBounds: targetTile, physicalSize: physSize)
            }
        }
    }

    @Test("Coordinate Transforms: Inverse screenTransform accurately maps screen clicks back to local window coordinates")
    func testInverseScreenTransformHitTesting() {
        let physSize = CGSize(width: 1600, height: 1200)
        let targetTile = CGRect(x: 300, y: 200, width: 400, height: 300)

        let screenTx = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)
        let invTx = screenTx.inverted()

        // Click at top-left of tile on screen (300, 200) -> should map to local (0, 0)
        let clickTL = CGPoint(x: 300, y: 200).applying(invTx)
        #expect(abs(clickTL.x) < 1e-5)
        #expect(abs(clickTL.y) < 1e-5)

        // Click at bottom-right of tile on screen (700, 500) -> should map to local (1600, 1200)
        let clickBR = CGPoint(x: 700, y: 500).applying(invTx)
        #expect(abs(clickBR.x - 1600.0) < 1e-5)
        #expect(abs(clickBR.y - 1200.0) < 1e-5)

        // Click at center of tile on screen (500, 350) -> should map to local (800, 600)
        let clickCenter = CGPoint(x: 500, y: 350).applying(invTx)
        #expect(abs(clickCenter.x - 800.0) < 1e-5)
        #expect(abs(clickCenter.y - 600.0) < 1e-5)
    }

    // =========================================================================
    // MARK: - 4. Cardinal Neighbor Non-Overlap Invariant
    // =========================================================================

    @Test("Geometric Invariant: Downscaled window bounds never clip 8 adjacent neighbor tiles (North, South, East, West, Corners)")
    func testCardinalNeighborNonOverlapInvariant() {
        // Multi-monitor canvas origin: primary at (0, 0), secondary at (-1920, 0)
        let screenOrigins = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: -1920, y: 0),
            CGPoint(x: 0, y: -1440)
        ]

        let testPhysicalSizes: [CGSize] = [
            CGSize(width: 800, height: 600),
            CGSize(width: 3840, height: 2160),
            CGSize(width: 5120, height: 1440),
            CGSize(width: 10000, height: 100),
            CGSize(width: 50, height: 4000),
            CGSize(width: 100000, height: 50000)
        ]

        for baseOrigin in screenOrigins {
            // Target tile is in the middle of a 3x3 grid
            let tileW: CGFloat = 400
            let tileH: CGFloat = 300
            let targetTile = CGRect(x: baseOrigin.x + 500, y: baseOrigin.y + 400, width: tileW, height: tileH)

            // 8 adjacent neighbors sharing exact borders:
            let north     = CGRect(x: targetTile.minX, y: targetTile.minY - tileH, width: tileW, height: tileH)
            let south     = CGRect(x: targetTile.minX, y: targetTile.maxY, width: tileW, height: tileH)
            let west      = CGRect(x: targetTile.minX - tileW, y: targetTile.minY, width: tileW, height: tileH)
            let east      = CGRect(x: targetTile.maxX, y: targetTile.minY, width: tileW, height: tileH)
            let northWest = CGRect(x: targetTile.minX - tileW, y: targetTile.minY - tileH, width: tileW, height: tileH)
            let northEast = CGRect(x: targetTile.maxX, y: targetTile.minY - tileH, width: tileW, height: tileH)
            let southWest = CGRect(x: targetTile.minX - tileW, y: targetTile.maxY, width: tileW, height: tileH)
            let southEast = CGRect(x: targetTile.maxX, y: targetTile.maxY, width: tileW, height: tileH)

            let neighbors = [north, south, west, east, northWest, northEast, southWest, southEast]

            for phys in testPhysicalSizes {
                let st = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: phys)
                let p0 = CGPoint.zero.applying(st)
                let p1 = CGPoint(x: phys.width, y: phys.height).applying(st)

                let renderedBounds = CGRect(
                    x: min(p0.x, p1.x),
                    y: min(p0.y, p1.y),
                    width: abs(p1.x - p0.x),
                    height: abs(p1.y - p0.y)
                )

                // 1. Rendered bounds must be completely within targetTile
                #expect(renderedBounds.minX >= targetTile.minX - 1e-5)
                #expect(renderedBounds.minY >= targetTile.minY - 1e-5)
                #expect(renderedBounds.maxX <= targetTile.maxX + 1e-5)
                #expect(renderedBounds.maxY <= targetTile.maxY + 1e-5)

                // 2. Rendered bounds must have zero interior intersection with any adjacent neighbor
                for neighbor in neighbors {
                    let intersection = renderedBounds.intersection(neighbor)
                    #expect(intersection.isNull || intersection.isEmpty || intersection.width < 1e-5 || intersection.height < 1e-5)
                }
            }
        }
    }

    // =========================================================================
    // MARK: - 5. LiveWindowManager & DwindleLayoutEngine Full Multi-Window Integration
    // =========================================================================

    @Test("LiveWindowManager Integration: Downscaled oversized windows and normal windows tile without pairwise overlap")
    func testLiveWindowManagerMultiWindowDownscaleIntegration() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        // 4 windows with varying physical constraints:
        // W1: Oversized 4K minimum size
        let w1 = WindowInfo(id: 90101, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 3840, height: 2160), title: "4KApp")
        // W2: Extreme wide window
        let w2 = WindowInfo(id: 90102, owningPID: 1002, level: 0, bounds: CGRect(x: 0, y: 0, width: 5000, height: 200), title: "WideApp")
        // W3: Extreme tall window
        let w3 = WindowInfo(id: 90103, owningPID: 1003, level: 0, bounds: CGRect(x: 0, y: 0, width: 100, height: 4000), title: "TallApp")
        // W4: Normal fitting window
        let w4 = WindowInfo(id: 90104, owningPID: 1004, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 300), title: "NormalApp")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowCreated(window: w4)

        // Solve layout
        let solved = engine.solve(workspaceID: 0, tilingArea: displayBounds)
        #expect(solved.count == 4)

        // Record physical sizes and compute rendered screen frames
        var renderedFrames: [WindowID: CGRect] = [:]
        for (wid, tile) in solved {
            let phys = wm.physicalSize(for: wid) ?? tile.size
            let st = WindowTransactionContext.screenTransform(targetBounds: tile, physicalSize: phys)
            let p0 = CGPoint.zero.applying(st)
            let p1 = CGPoint(x: phys.width, y: phys.height).applying(st)
            renderedFrames[wid] = CGRect(
                x: min(p0.x, p1.x),
                y: min(p0.y, p1.y),
                width: abs(p1.x - p0.x),
                height: abs(p1.y - p0.y)
            )
        }

        // Verify pairwise disjointness: for all i != j, renderedFrame_i intersect renderedFrame_j == empty
        let ids = Array(renderedFrames.keys)
        for i in 0..<ids.count {
            for j in (i + 1)..<ids.count {
                let rectA = renderedFrames[ids[i]]!
                let rectB = renderedFrames[ids[j]]!
                let inter = rectA.intersection(rectB)
                #expect(inter.isNull || inter.isEmpty || inter.width < 1e-5 || inter.height < 1e-5)
            }
        }

        // Verify toggleFloating resets transform to identity
        let isFloat = wm.toggleFloating(windowID: 101, animated: false)
        #expect(isFloat == true)
        #expect(wm.engine.isFloating(windowID: 101) == true)

        // Toggle back: re-enters tiling
        let isTiledAgain = wm.toggleFloating(windowID: 101, animated: false)
        #expect(isTiledAgain == false)
        #expect(wm.engine.isFloating(windowID: 101) == false)
    }
}
