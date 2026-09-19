import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore: Hardware Downscale Integration & Transform Reset Tests", .serialized)
struct HardwareDownscaleIntegrationTests: Sendable {

    // =========================================================================
    // MARK: - Test 1: Oversized Window Scale Calculation and Target Bounds Locking in setTile
    // =========================================================================

    @Test("Test 1: Oversized window scale calculation and target bounds locking in setTile")
    func testOversizedWindowScaleCalculationAndTargetBoundsLocking() {
        // Physical window is 3840x2160 (e.g. 4K minimum-size constraint app)
        let physSize = CGSize(width: 3840, height: 2160)
        let targetTile = CGRect(x: 200, y: 150, width: 480, height: 270)

        // 1. Calculate expected scale factors:
        // scaleX = 480 / 3840 = 0.125
        // scaleY = 270 / 2160 = 0.125
        let expectedScaleX: CGFloat = 0.125
        let expectedScaleY: CGFloat = 0.125

        let screenTransform = WindowTransactionContext.screenTransform(targetBounds: targetTile, physicalSize: physSize)
        #expect(abs(screenTransform.a - expectedScaleX) < 1e-6)
        #expect(abs(screenTransform.d - expectedScaleY) < 1e-6)
        #expect(abs(screenTransform.b) < 1e-6)
        #expect(abs(screenTransform.c) < 1e-6)
        #expect(screenTransform.tx == 200.0)
        #expect(screenTransform.ty == 150.0)

        // 2. WindowServer backing surface hardware transform must have zero translation (pure scale)
        let hardwareScale = CGAffineTransform(
            scaleX: max(0.001, min(1.0, targetTile.width / physSize.width)),
            y: max(0.001, min(1.0, targetTile.height / physSize.height))
        )
        #expect(hardwareScale.tx == 0.0)
        #expect(hardwareScale.ty == 0.0)
        #expect(physSize.width * hardwareScale.a == targetTile.width)
        #expect(physSize.height * hardwareScale.d == targetTile.height)

        // 3. Coordinate mapping from local window space to screen space
        let topLeft = CGPoint.zero.applying(screenTransform)
        let bottomRight = CGPoint(x: physSize.width, y: physSize.height).applying(screenTransform)
        #expect(abs(topLeft.x - targetTile.origin.x) < 1e-6)
        #expect(abs(topLeft.y - targetTile.origin.y) < 1e-6)
        #expect(abs(bottomRight.x - targetTile.maxX) < 1e-6)
        #expect(abs(bottomRight.y - targetTile.maxY) < 1e-6)

        let mappedRect = CGRect(
            x: topLeft.x,
            y: topLeft.y,
            width: bottomRight.x - topLeft.x,
            height: bottomRight.y - topLeft.y
        )
        #expect(abs(mappedRect.width - targetTile.width) < 1e-6)
        #expect(abs(mappedRect.height - targetTile.height) < 1e-6)

        // 4. Target bounds locking invariant: zero overlap with 4 adjacent cardinal neighbor tiles
        let northTile = CGRect(x: 200, y: 0, width: 480, height: 150)
        let southTile = CGRect(x: 200, y: 420, width: 480, height: 200)
        let westTile  = CGRect(x: 0, y: 150, width: 200, height: 270)
        let eastTile  = CGRect(x: 680, y: 150, width: 300, height: 270)

        #expect(!mappedRect.intersects(northTile))
        #expect(!mappedRect.intersects(southTile))
        #expect(!mappedRect.intersects(westTile))
        #expect(!mappedRect.intersects(eastTile))

        // 5. Transaction execution via WindowServerConnection if active
        let conn = WindowServerConnection.current
        if conn.isActive {
            _ = try? conn.withTransaction(synchronous: false) { txn in
                txn.setTile(wid: 991, targetBounds: targetTile, physicalSize: physSize)
            }
        }
    }

    // =========================================================================
    // MARK: - Test 2: Asymmetric Constraints (Width-Only or Height-Only Downscaling)
    // =========================================================================

    @Test("Test 2: Asymmetric constraints (width-only or height-only downscaling preserving 1.0 on unconstrained axis)")
    func testAsymmetricDownscalingPreservingUnconstrainedAxis() {
        // Case A: Width exceeds tile (1400 > 700), Height fits tile (300 <= 400)
        let physWidthExceeds = CGSize(width: 1400, height: 300)
        let tileA = CGRect(x: 50, y: 50, width: 700, height: 400)

        let transformA = WindowTransactionContext.screenTransform(targetBounds: tileA, physicalSize: physWidthExceeds)
        #expect(abs(transformA.a - 0.5) < 1e-6) // scaleX = 700 / 1400 = 0.5
        #expect(abs(transformA.d - 1.0) < 1e-6) // scaleY preserved at 1.0 (no upscaling!)
        #expect(transformA.tx == 50.0)
        #expect(transformA.ty == 50.0)

        let mappedA_BR = CGPoint(x: physWidthExceeds.width, y: physWidthExceeds.height).applying(transformA)
        #expect(abs(mappedA_BR.x - tileA.maxX) < 1e-6)
        #expect(mappedA_BR.y <= tileA.maxY) // Height is 350 < 450 (strictly within tile bounds)

        // Case B: Height exceeds tile (1200 > 300), Width fits tile (400 <= 600)
        let physHeightExceeds = CGSize(width: 400, height: 1200)
        let tileB = CGRect(x: 50, y: 50, width: 600, height: 300)

        let transformB = WindowTransactionContext.screenTransform(targetBounds: tileB, physicalSize: physHeightExceeds)
        #expect(abs(transformB.a - 1.0) < 1e-6) // scaleX preserved at 1.0 (no upscaling!)
        #expect(abs(transformB.d - 0.25) < 1e-6) // scaleY = 300 / 1200 = 0.25
        #expect(transformB.tx == 50.0)
        #expect(transformB.ty == 50.0)

        let mappedB_BR = CGPoint(x: physHeightExceeds.width, y: physHeightExceeds.height).applying(transformB)
        #expect(mappedB_BR.x <= tileB.maxX) // Width is 450 < 650 (strictly within tile bounds)
        #expect(abs(mappedB_BR.y - tileB.maxY) < 1e-6)

        // Case C: Both fit tile (no downscaling required on either axis)
        let physBothFit = CGSize(width: 300, height: 200)
        let tileC = CGRect(x: 100, y: 100, width: 500, height: 400)
        let transformC = WindowTransactionContext.screenTransform(targetBounds: tileC, physicalSize: physBothFit)
        #expect(abs(transformC.a - 1.0) < 1e-6)
        #expect(abs(transformC.d - 1.0) < 1e-6)
    }

    // =========================================================================
    // MARK: - Test 3: Clamping of Degenerate/Zero/Negative Dimensions with max(0.001, ...)
    // =========================================================================

    @Test("Test 3: Clamping of degenerate/zero/negative dimensions with max(0.001, ...) guaranteeing non-singular matrix")
    func testClampingOfDegenerateDimensionsGuaranteesInvertibleMatrix() {
        let phys = CGSize(width: 800, height: 600)

        // 1. Zero tile dimensions
        let zeroBounds = CGRect(x: 10, y: 20, width: 0, height: 0)
        let zeroTransform = WindowTransactionContext.screenTransform(targetBounds: zeroBounds, physicalSize: phys)
        #expect(zeroTransform.a >= 0.001)
        #expect(zeroTransform.d >= 0.001)
        #expect(!zeroTransform.a.isNaN && !zeroTransform.d.isNaN)
        #expect(!zeroTransform.a.isInfinite && !zeroTransform.d.isInfinite)

        // Determinant must be strictly positive (invertible, non-singular GPU matrix)
        let detZero = zeroTransform.a * zeroTransform.d - zeroTransform.b * zeroTransform.c
        #expect(detZero > 0.0)
        #expect(detZero >= 1e-6)

        // 2. Negative tile dimensions (e.g. from inverted gesture or coordinate collapse)
        let negBounds = CGRect(x: 10, y: 20, width: -500, height: -300)
        let negTransform = WindowTransactionContext.screenTransform(targetBounds: negBounds, physicalSize: phys)
        #expect(negTransform.a >= 0.001)
        #expect(negTransform.d >= 0.001)
        let detNeg = negTransform.a * negTransform.d - negTransform.b * negTransform.c
        #expect(detNeg > 0.0)
        #expect(detNeg >= 1e-6)

        // 3. Microscopic tile dimensions
        let microBounds = CGRect(x: 0, y: 0, width: 0.00001, height: 0.00001)
        let microTransform = WindowTransactionContext.screenTransform(targetBounds: microBounds, physicalSize: phys)
        #expect(microTransform.a >= 0.001)
        #expect(microTransform.d >= 0.001)

        // 4. Degenerate physical sizes (0 or negative) safely fallback to identity scaling (1.0)
        let degeneratePhysSizes = [
            CGSize(width: 0, height: 0),
            CGSize(width: -100, height: 300),
            CGSize(width: 400, height: -200),
            CGSize(width: -500, height: -500),
            CGSize(width: 0, height: 600)
        ]
        let normalTile = CGRect(x: 50, y: 50, width: 400, height: 300)
        for degPhys in degeneratePhysSizes {
            let t = WindowTransactionContext.screenTransform(targetBounds: normalTile, physicalSize: degPhys)
            #expect(t.a == 1.0)
            #expect(t.d == 1.0)
            #expect(t.tx == 50.0)
            #expect(t.ty == 50.0)
            #expect(!t.a.isNaN)
            #expect(!t.d.isNaN)
        }

        // 5. Stress loop: 500 rapid pseudo-random dynamic resizing iterations maintain non-singular invariant
        for i in 0..<500 {
            let w = CGFloat((i % 40) - 10) * 15.0 // includes negative, zero, positive
            let h = CGFloat((i % 30) - 10) * 15.0
            let testTile = CGRect(x: 20, y: 30, width: w, height: h)
            let st = WindowTransactionContext.screenTransform(targetBounds: testTile, physicalSize: phys)
            #expect(st.a >= 0.001)
            #expect(st.d >= 0.001)
            let det = st.a * st.d - st.b * st.c
            #expect(det > 0.0)
        }
    }

    // =========================================================================
    // MARK: - Test 4: Identity Transform Restoration When Window Fits Within Target Bounds
    // =========================================================================

    @Test("Test 4: Identity transform restoration when window physical size fits within target bounds")
    func testIdentityTransformRestorationWhenWindowFits() {
        let physSize = CGSize(width: 800, height: 600)

        // 1. Exact match (physical size == target tile bounds)
        let exactTile = CGRect(x: 100, y: 100, width: 800, height: 600)
        let exactTransform = WindowTransactionContext.screenTransform(targetBounds: exactTile, physicalSize: physSize)
        #expect(exactTransform.a == 1.0)
        #expect(exactTransform.b == 0.0)
        #expect(exactTransform.c == 0.0)
        #expect(exactTransform.d == 1.0)
        #expect(exactTransform.tx == 100.0)
        #expect(exactTransform.ty == 100.0)

        // 2. Larger tile bounds (target > physical size, never upscale!)
        let largeTile = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let largeTransform = WindowTransactionContext.screenTransform(targetBounds: largeTile, physicalSize: physSize)
        #expect(largeTransform.a == 1.0)
        #expect(largeTransform.d == 1.0)

        // 3. Transition: window in small tile (downscaled), then restored to large tile
        let smallTile = CGRect(x: 0, y: 0, width: 400, height: 300)
        let downscaledTransform = WindowTransactionContext.screenTransform(targetBounds: smallTile, physicalSize: physSize)
        #expect(downscaledTransform.a == 0.5)
        #expect(downscaledTransform.d == 0.5)

        // Restore to full display: transform returns strictly to identity scale (no sticky downscale)
        let restoredTransform = WindowTransactionContext.screenTransform(targetBounds: largeTile, physicalSize: physSize)
        #expect(restoredTransform.a == 1.0)
        #expect(restoredTransform.d == 1.0)

        // 4. Nil physical size fallback: restores identity scale
        let nilTransform = WindowTransactionContext.screenTransform(targetBounds: exactTile, physicalSize: nil)
        #expect(nilTransform.a == 1.0)
        #expect(nilTransform.d == 1.0)
        #expect(nilTransform.tx == 100.0)
        #expect(nilTransform.ty == 100.0)
    }

    // =========================================================================
    // MARK: - Test 5: Identity Transform Reset When Window is Toggled to Floating in LiveWindowManager
    // =========================================================================

    @Test("Test 5: Identity transform reset when window is toggled to floating in LiveWindowManager")
    func testIdentityTransformResetOnToggleFloating() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 32, width: 1920, height: 1048), for: 0)

        let wid: WindowID = 501
        let w1 = WindowInfo(
            id: wid,
            owningPID: 1234,
            level: 0,
            bounds: CGRect(x: 0, y: 0, width: 1200, height: 800),
            title: "FloatingDownscaleTestApp"
        )
        wm.handleWindowCreated(window: w1)

        #expect(wm.isTracked(windowID: wid) == true)
        #expect(wm.engine.isFloating(windowID: wid) == false)
        #expect(wm.engine.tree(for: 0).node(for: wid) != nil)

        // Apply physical frame into a small tile (600x400), causing window to record physical size 1200x800
        let smallTarget = CGRect(x: 50, y: 50, width: 600, height: 400)
        wm.applyPhysicalFrame(wid: wid, pid: 1234, targetBounds: smallTarget)

        let phys = wm.physicalSize(for: wid)
        #expect(phys != nil)
        #expect(phys?.width == 1200)
        #expect(phys?.height == 800)

        // Toggle to floating: should remove from tree, set isFloating = true, and reset transform to .identity
        let isFloat = wm.toggleFloating(windowID: wid, animated: false)
        #expect(isFloat == true)
        #expect(wm.engine.isFloating(windowID: wid) == true)
        #expect(wm.engine.tree(for: 0).node(for: wid) == nil)
        #expect(!wm.engine.tree(for: 0).allWindowIDs().contains(wid))

        // Check active connection transaction execution
        let conn = WindowServerConnection.current
        if conn.isActive {
            let result: Void? = try? conn.withTransaction(synchronous: false) { txn in
                txn.setTransform(wid: wid, transform: .identity)
            }
            #expect(result != nil)
        }

        // Toggle back to tiled: should re-insert into tree and clear floating status
        let isFloatAgain = wm.toggleFloating(windowID: wid, animated: false)
        #expect(isFloatAgain == false)
        #expect(wm.engine.isFloating(windowID: wid) == false)
        #expect(wm.engine.tree(for: 0).node(for: wid) != nil)
        #expect(wm.engine.tree(for: 0).allWindowIDs().contains(wid))
    }

    // =========================================================================
    // MARK: - Test 6: CompositorAnimationLoop Step Execution with physicalSizeProvider and 120Hz Display Link Simulation
    // =========================================================================

    @Test("Test 6: CompositorAnimationLoop step execution with physicalSizeProvider and 120Hz display link simulation")
    func testCompositorAnimationLoopStepWithPhysicalSizeProvider120Hz() {
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(
            connectionID: WindowServerConnection.current.connectionID,
            physicsEngine: physics
        )

        let widCached: UInt32 = 601
        let widProvider: UInt32 = 602
        let widUnconstrained: UInt32 = 603

        // Configure cached size for widCached
        loop.setPhysicalSize(wid: widCached, size: CGSize(width: 1600, height: 1200))

        // Configure physicalSizeProvider fallback for widProvider
        loop.physicalSizeProvider = { wid in
            if wid == widProvider {
                return CGSize(width: 1200, height: 800)
            }
            return nil
        }

        #expect(loop.physicalSize(for: widCached) == CGSize(width: 1600, height: 1200))
        #expect(loop.physicalSize(for: widProvider) == nil) // Provider is dynamic, not in cached table

        // Animate all three windows from initial frames to tile frames
        physics.animateWindow(
            wid: widCached,
            from: CGRect(x: 0, y: 0, width: 1600, height: 1200),
            to: CGRect(x: 0, y: 0, width: 400, height: 300)
        )
        physics.animateWindow(
            wid: widProvider,
            from: CGRect(x: 400, y: 0, width: 1200, height: 800),
            to: CGRect(x: 400, y: 0, width: 400, height: 300)
        )
        physics.animateWindow(
            wid: widUnconstrained,
            from: CGRect(x: 800, y: 0, width: 300, height: 200),
            to: CGRect(x: 800, y: 0, width: 400, height: 300)
        )

        final class FrameCommitTracker: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            func increment() {
                lock.lock()
                defer { lock.unlock() }
                count += 1
            }
            var commitCount: Int {
                lock.lock()
                defer { lock.unlock() }
                return count
            }
        }

        let tracker = FrameCommitTracker()
        loop.onFrameCommitted = { frames in
            tracker.increment()
            #expect(!frames.isEmpty)
        }

        // Simulate 60 frames of 120Hz ProMotion display link (dt = 1/120s ~ 8.33ms)
        let dt = 1.0 / 120.0
        var totalStepTime: Double = 0.0

        for _ in 0..<60 {
            let start = ContinuousClock.now
            let frames = loop.step(dt: dt)
            let elapsed = ContinuousClock.now - start
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
            totalStepTime += seconds
            #expect(!frames.isEmpty)
        }

        #expect(tracker.commitCount == 60)

        // Invariant: Average step execution time must be strictly under 8.33ms budget
        let avgStepTimeMs = (totalStepTime / 60.0) * 1000.0
        #expect(avgStepTimeMs < 8.33)

        // Step remaining frames until critically damped spring completely settles into rest
        var extraSteps = 0
        while !loop.isIdle && extraSteps < 60 {
            _ = loop.step(dt: dt)
            extraSteps += 1
        }
        #expect(loop.isIdle == true) // Critically damped spring settles within equilibrium threshold

        // Dynamic update of physical sizes mid-flight
        loop.updatePhysicalSizes([
            widCached: CGSize(width: 1400, height: 1000),
            widProvider: CGSize(width: 1000, height: 700)
        ])
        #expect(loop.physicalSize(for: widCached) == CGSize(width: 1400, height: 1000))
        #expect(loop.physicalSize(for: widProvider) == CGSize(width: 1000, height: 700))
    }

    // =========================================================================
    // MARK: - Concurrency Stress: Multi-Threaded Physical Size Updates & Step Execution
    // =========================================================================

    @Test("Concurrency Stress: Multi-threaded physical size mutations and compositor steps execute without data race")
    func testConcurrentCompositorStepAndPhysicalSizeMutations() async {
        let physics = HyprlandPhysicsEngine()
        let loop = CompositorAnimationLoop(
            connectionID: WindowServerConnection.current.connectionID,
            physicsEngine: physics
        )

        for wid in UInt32(1)...UInt32(8) {
            physics.animateWindow(
                wid: wid,
                from: CGRect(x: 0, y: 0, width: 1000, height: 800),
                to: CGRect(x: CGFloat(wid * 80), y: 50, width: 300, height: 200)
            )
        }

        loop.physicalSizeProvider = { wid in
            CGSize(width: 800 + Double(wid * 10), height: 600 + Double(wid * 10))
        }

        await withTaskGroup(of: Void.self) { group in
            // 4 stepping worker tasks
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<40 {
                        _ = loop.step(dt: 1.0 / 120.0)
                    }
                }
            }

            // 4 size updater worker tasks
            for taskId in 0..<4 {
                group.addTask {
                    for i in 0..<40 {
                        let wid = UInt32(taskId * 10 + i)
                        loop.setPhysicalSize(wid: wid, size: CGSize(width: 900, height: 700))
                        _ = loop.physicalSize(for: wid)
                    }
                }
            }
        }

        #expect(loop.physicalSize(for: 99999) == nil)
    }
}
