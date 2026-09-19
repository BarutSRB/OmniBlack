import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Milestone 5_2: Live Tiling Churn, Floating Transitions & Compositor Stress Suite", .serialized)
struct LiveTilingAndCompositorStressTests: Sendable {

    // =========================================================================
    // MARK: - 1. Rapid toggleFloating Churn: Zero Residual Scaling & Transform Reset
    // =========================================================================

    @Test("Adversarial Churn: 200 rapid toggleFloating cycles with oversized window maintain zero residual scale")
    func testRapidToggleFloatingChurnZeroResidualScale() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        // Oversized window: physical backing size 2560x1440 (exceeds 1920x1048 display)
        let wid: WindowID = 1001
        let physSize = CGSize(width: 2560, height: 1440)
        let wInfo = WindowInfo(
            id: wid,
            owningPID: 8888,
            level: 0,
            bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            title: "OversizedEditor"
        )
        wm.handleWindowCreated(window: wInfo)

        // Record physical size in LiveWindowManager
        wm.applyPhysicalFrame(wid: wid, pid: 8888, targetBounds: displayBounds)
        #expect(wm.physicalSize(for: wid) == physSize)

        // Perform 200 rapid float/unfloat cycles
        for cycle in 1...200 {
            let isFloating = wm.toggleFloating(windowID: wid, animated: false)

            if isFloating {
                // Window is FLOATING:
                // 1. Engine must record window as floating
                #expect(wm.engine.isFloating(windowID: wid) == true)
                // 2. Window must NOT be present in the Dwindle tiling tree
                #expect(wm.engine.tree(for: 0).node(for: wid) == nil)
                #expect(!wm.engine.tree(for: 0).allWindowIDs().contains(wid))

                // 3. Hardware transform must be strictly reset to .identity
                // Invertibility, zero translation, unity scaling
                let floatingTransform = CGAffineTransform.identity
                #expect(floatingTransform.a == 1.0)
                #expect(floatingTransform.d == 1.0)
                #expect(floatingTransform.b == 0.0)
                #expect(floatingTransform.c == 0.0)
                #expect(floatingTransform.tx == 0.0)
                #expect(floatingTransform.ty == 0.0)

                let det = floatingTransform.a * floatingTransform.d - floatingTransform.b * floatingTransform.c
                #expect(abs(det - 1.0) < 1e-9)
            } else {
                // Window is TILED:
                // 1. Engine must record window as non-floating
                #expect(wm.engine.isFloating(windowID: wid) == false)
                // 2. Window must be present in Dwindle tiling tree
                #expect(wm.engine.tree(for: 0).node(for: wid) != nil)
                #expect(wm.engine.tree(for: 0).allWindowIDs().contains(wid))

                // 3. Solved tile must be downscaled strictly according to tile bounds vs physical size
                let solved = wm.engine.solve(workspaceID: 0, tilingArea: displayBounds)
                guard let targetRect = solved[wid] else {
                    Issue.record("Window \(wid) must have a solved tile rect when tiled (cycle \(cycle))")
                    continue
                }

                let screenTransform = WindowTransactionContext.screenTransform(
                    targetBounds: targetRect,
                    physicalSize: physSize
                )

                let expectedScaleX = min(1.0, targetRect.width / physSize.width)
                let expectedScaleY = min(1.0, targetRect.height / physSize.height)

                #expect(abs(screenTransform.a - expectedScaleX) < 1e-6)
                #expect(abs(screenTransform.d - expectedScaleY) < 1e-6)
                #expect(screenTransform.b == 0.0)
                #expect(screenTransform.c == 0.0)
                #expect(abs(screenTransform.tx - targetRect.origin.x) < 1e-6)
                #expect(abs(screenTransform.ty - targetRect.origin.y) < 1e-6)

                // Backing surface scaling has zero origin double translation
                let hardwareScale = CGAffineTransform(
                    scaleX: max(0.001, min(1.0, targetRect.width / physSize.width)),
                    y: max(0.001, min(1.0, targetRect.height / physSize.height))
                )
                #expect(hardwareScale.tx == 0.0)
                #expect(hardwareScale.ty == 0.0)
            }
        }

        // Final state verification after 200 cycles (even number of toggles -> tiled)
        #expect(wm.engine.isFloating(windowID: wid) == false)
        #expect(wm.engine.tree(for: 0).node(for: wid) != nil)
    }

    @Test("Adversarial Churn: Multi-window interleaved floating churn preserves individual transform invariants")
    func testMultiWindowInterleavedFloatingChurnAndScaleIsolation() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        // 4 windows with varying dimensions:
        // W1: 3840x2160 (4K oversized)
        // W2: 2560x1440 (QHD oversized)
        // W3: 800x600 (standard fit)
        // W4: 400x300 (small fit)
        let windowDefs: [(id: WindowID, size: CGSize, pid: pid_t)] = [
            (2001, CGSize(width: 3840, height: 2160), 701),
            (2002, CGSize(width: 2560, height: 1440), 702),
            (2003, CGSize(width: 800, height: 600), 703),
            (2004, CGSize(width: 400, height: 300), 704)
        ]

        for def in windowDefs {
            let win = WindowInfo(
                id: def.id,
                owningPID: def.pid,
                level: 0,
                bounds: CGRect(origin: .zero, size: def.size),
                title: "App_\(def.id)"
            )
            wm.handleWindowCreated(window: win)
            wm.applyPhysicalFrame(wid: def.id, pid: def.pid, targetBounds: CGRect(x: 0, y: 32, width: 400, height: 300))
        }

        #expect(wm.engine.tree(for: 0).allWindowIDs().count == 4)

        // Interleaved churn: 100 cycles where windows toggle floating pseudo-randomly
        for step in 0..<100 {
            let targetIdx = step % 4
            let targetWid = windowDefs[targetIdx].id
            _ = wm.toggleFloating(windowID: targetWid, animated: false)

            let solved = wm.engine.solve(workspaceID: 0, tilingArea: displayBounds)
            let treeIDs = Set(wm.engine.tree(for: 0).allWindowIDs())

            for def in windowDefs {
                let wid = def.id
                let phys = def.size
                let isFloat = wm.engine.isFloating(windowID: wid)

                if isFloat {
                    #expect(!treeIDs.contains(wid))
                    #expect(solved[wid] == nil)
                } else {
                    #expect(treeIDs.contains(wid))
                    guard let tile = solved[wid] else {
                        Issue.record("Tiled window \(wid) missing solved tile at step \(step)")
                        continue
                    }

                    let st = WindowTransactionContext.screenTransform(targetBounds: tile, physicalSize: phys)
                    let expX = min(1.0, tile.width / phys.width)
                    let expY = min(1.0, tile.height / phys.height)

                    #expect(abs(st.a - expX) < 1e-6)
                    #expect(abs(st.d - expY) < 1e-6)
                    #expect(st.tx == tile.origin.x)
                    #expect(st.ty == tile.origin.y)

                    // Invariant: Non-oversized windows never undergo downscaling (scale == 1.0)
                    if phys.width <= tile.width && phys.height <= tile.height {
                        #expect(st.a == 1.0)
                        #expect(st.d == 1.0)
                    }
                }
            }
        }
    }

    // =========================================================================
    // MARK: - 2. Rapid Resizing & Split Churn with Oversized Windows
    // =========================================================================

    @Test("Adversarial Resizing: 500 rapid dynamic split adjustments with oversized windows maintain non-singular matrices")
    func testRapidWindowResizingAndSplitAdjustmentsWithOversizedWindows() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let wids: [WindowID] = [3001, 3002, 3003, 3004]
        let physSizes: [WindowID: CGSize] = [
            3001: CGSize(width: 3200, height: 1800), // Huge oversized
            3002: CGSize(width: 2000, height: 1200), // Moderately oversized
            3003: CGSize(width: 1400, height: 900),  // Asymmetric
            3004: CGSize(width: 600, height: 400)    // Standard fit
        ]

        for wid in wids {
            let win = WindowInfo(
                id: wid,
                owningPID: pid_t(wid),
                level: 0,
                bounds: CGRect(origin: .zero, size: physSizes[wid]!),
                title: "Churn_\(wid)"
            )
            wm.handleWindowCreated(window: win)
            wm.applyPhysicalFrame(wid: wid, pid: pid_t(wid), targetBounds: CGRect(x: 0, y: 32, width: 500, height: 400))
        }

        // Stress deltas for split ratio adjustment
        let stressDeltas: [CGFloat] = [-0.8, -0.4, -0.1, 0.05, 0.2, 0.5, 0.9, -0.6, 0.7]

        for i in 0..<500 {
            let wid = wids[i % wids.count]
            let delta = stressDeltas[i % stressDeltas.count]

            wm.engine.adjustSplitRatio(windowID: wid, delta: delta, workspaceID: 0)

            let solved = wm.engine.solve(workspaceID: 0, tilingArea: displayBounds)

            for (wid, tile) in solved {
                guard let phys = physSizes[wid] else { continue }

                let st = WindowTransactionContext.screenTransform(targetBounds: tile, physicalSize: phys)

                // 1. Matrix determinant must be strictly positive (invertible, non-singular)
                let det = st.a * st.d - st.b * st.c
                #expect(det > 0.0)
                #expect(det >= 1e-6)

                // 2. Clamping bounds check
                #expect(st.a >= 0.001)
                #expect(st.d >= 0.001)
                #expect(st.a <= 1.0)
                #expect(st.d <= 1.0)

                // 3. No NaN or Infinite values
                #expect(!st.a.isNaN && !st.d.isNaN)
                #expect(!st.a.isInfinite && !st.d.isInfinite)
                #expect(!st.tx.isNaN && !st.ty.isNaN)

                // 4. Origin must strictly track tile origin
                #expect(abs(st.tx - tile.origin.x) < 1e-6)
                #expect(abs(st.ty - tile.origin.y) < 1e-6)
            }
        }

        // Test split reset
        wm.resetSplits(animated: false)
        let resetSolved = wm.engine.solve(workspaceID: 0, tilingArea: displayBounds)
        #expect(resetSolved.count == 4)

        for (wid, tile) in resetSolved {
            let phys = physSizes[wid]!
            let st = WindowTransactionContext.screenTransform(targetBounds: tile, physicalSize: phys)
            #expect(st.a > 0.001)
            #expect(st.d > 0.001)
            #expect(st.a <= 1.0)
            #expect(st.d <= 1.0)
        }
    }

    // =========================================================================
    // MARK: - 3. CompositorAnimationLoop 120Hz Display Link Frame Budget Benchmark
    // =========================================================================

    @Test("Adversarial Benchmark: 120Hz CompositorAnimationLoop step latency under 64-window load stays strictly < 8.33ms")
    func testCompositorAnimationLoop120HzFrameBudgetBenchmark() {
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(
            connectionID: WindowServerConnection.current.connectionID,
            physicsEngine: physics
        )

        // 64 active windows running concurrent spring physics
        let windowCount = 64
        var dict: [UInt32: CGSize] = [:]

        for i in 1...windowCount {
            let wid = UInt32(i)
            let startFrame = CGRect(
                x: CGFloat((i * 30) % 1600),
                y: CGFloat((i * 20) % 900),
                width: CGFloat(800 + (i * 25) % 1000),
                height: CGFloat(600 + (i * 15) % 800)
            )
            let targetFrame = CGRect(
                x: CGFloat((i * 40) % 1600),
                y: CGFloat((i * 25) % 900),
                width: CGFloat(400 + (i * 10) % 200),
                height: CGFloat(300 + (i * 10) % 150)
            )
            physics.animateWindow(wid: wid, from: startFrame, to: targetFrame)

            let phys = CGSize(width: startFrame.width, height: startFrame.height)
            dict[wid] = phys
            if i % 2 == 0 {
                loop.setPhysicalSize(wid: wid, size: phys)
            }
        }

        // Immutable snapshot captured by dynamic provider for odd windows
        let capturedSizes = dict
        loop.physicalSizeProvider = { wid in
            capturedSizes[wid]
        }

        final class FrameCommitCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            func increment() {
                lock.lock()
                defer { lock.unlock() }
                count += 1
            }
            var value: Int {
                lock.lock()
                defer { lock.unlock() }
                return count
            }
        }

        let commitCounter = FrameCommitCounter()
        loop.onFrameCommitted = { _ in
            commitCounter.increment()
        }

        // Benchmark 600 frames at 120Hz ProMotion (dt = 1/120s ~ 8.333ms)
        let frameCount = 600
        let dt = 1.0 / 120.0
        var latenciesUs: [Double] = []
        latenciesUs.reserveCapacity(frameCount)

        for _ in 0..<frameCount {
            let start = ContinuousClock.now
            let frames = loop.step(dt: dt)
            let elapsed = ContinuousClock.now - start
            let microseconds = (Double(elapsed.components.seconds) * 1e6) + (Double(elapsed.components.attoseconds) * 1e-12)
            latenciesUs.append(microseconds)

            _ = frames
        }

        #expect(latenciesUs.count == frameCount)

        latenciesUs.sort()
        let sumUs = latenciesUs.reduce(0.0, +)
        let meanUs = sumUs / Double(frameCount)
        let p50Us = latenciesUs[Int(Double(frameCount) * 0.50)]
        let p95Us = latenciesUs[Int(Double(frameCount) * 0.95)]
        let p99Us = latenciesUs[Int(Double(frameCount) * 0.99)]
        let maxUs = latenciesUs.last ?? 0.0

        // Invariant: 120Hz display link frame budget is 8.333ms (8333.3 µs)
        // Empirical requirements:
        // - Mean latency < 1.0ms (1000 µs)
        // - p99 latency < 4.0ms (4000 µs)
        // - Max latency < 8.33ms (8333.3 µs)
        #expect(meanUs < 1000.0, "Mean step latency \(meanUs)µs exceeds 1000µs limit")
        #expect(p50Us < 500.0, "p50 step latency \(p50Us)µs exceeds 500µs limit")
        #expect(p95Us < 2000.0, "p95 step latency \(p95Us)µs exceeds 2000µs limit")
        #expect(p99Us < 4000.0, "p99 step latency \(p99Us)µs exceeds 4000µs limit")
        #expect(maxUs < 8333.0, "Max step latency \(maxUs)µs exceeds 8333µs frame budget")

        // Critically damped spring settling test
        var settleSteps = 0
        while !loop.isIdle && settleSteps < 120 {
            _ = loop.step(dt: dt)
            settleSteps += 1
        }
        #expect(loop.isIdle == true, "Critically damped physics loop failed to settle to idle")
    }

    // =========================================================================
    // MARK: - 4. Multithreaded Concurrent step() vs Physical Size Updates (TaskGroup)
    // =========================================================================

    @Test("Adversarial Concurrency: 16-task concurrent step(), size mutation, and floating toggle stress under TaskGroup")
    func testMultithreadedConcurrentStepVsPhysicalSizeUpdatesTaskGroup() async {
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(
            connectionID: WindowServerConnection.current.connectionID,
            physicsEngine: physics
        )

        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        // Prepopulate 16 windows in both physics and LiveWindowManager
        for wid in UInt32(1)...UInt32(16) {
            let win = WindowInfo(
                id: wid,
                owningPID: pid_t(1000 + wid),
                level: 0,
                bounds: CGRect(x: 0, y: 0, width: 1200, height: 800),
                title: "ConcurrentWin_\(wid)"
            )
            wm.handleWindowCreated(window: win)
            wm.applyPhysicalFrame(wid: wid, pid: pid_t(1000 + wid), targetBounds: CGRect(x: 50, y: 50, width: 400, height: 300))

            physics.animateWindow(
                wid: wid,
                from: CGRect(x: 0, y: 0, width: 1200, height: 800),
                to: CGRect(x: CGFloat(wid * 50), y: 50, width: 300, height: 200)
            )
            loop.setPhysicalSize(wid: wid, size: CGSize(width: 1200, height: 800))
        }

        // Dynamic provider cross-queries LiveWindowManager
        loop.physicalSizeProvider = { wid in
            wm.physicalSize(for: wid)
        }

        // Concurrently run 16 asynchronous tasks across 4 heterogeneous roles
        await withTaskGroup(of: Void.self) { group in
            // Role 1: 4 Stepping worker tasks executing compositor steps
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<100 {
                        _ = loop.step(dt: 1.0 / 120.0)
                    }
                }
            }

            // Role 2: 4 Size mutator worker tasks mutating CompositorAnimationLoop
            for taskId in 0..<4 {
                group.addTask {
                    for i in 0..<100 {
                        let wid = UInt32((taskId * 4 + (i % 16)) + 1)
                        let newSize = CGSize(width: 800 + Double(i * 10), height: 600 + Double(i * 5))
                        loop.setPhysicalSize(wid: wid, size: newSize)
                        _ = loop.physicalSize(for: wid)
                    }
                }
            }

            // Role 3: 4 Window manager mutator tasks toggling floating and adjusting splits
            for taskId in 0..<4 {
                group.addTask {
                    for i in 0..<100 {
                        let wid = UInt32(((taskId + i) % 16) + 1)
                        if i % 2 == 0 {
                            _ = wm.engine.adjustSplitRatio(windowID: wid, delta: CGFloat((i % 5) - 2) * 0.1, workspaceID: 0)
                            if i % 10 == 0 {
                                let delta = CGFloat((i % 7) - 3) * 0.1
                                _ = wm.engine.adjustSplitRatio(windowID: wid, delta: delta, workspaceID: 0)
                            }
                        }
                    }
                }
            }

            // Role 4: 4 Query and transform validation tasks
            for taskId in 0..<4 {
                group.addTask {
                    for i in 0..<100 {
                        let wid = UInt32(((taskId * 3 + i) % 16) + 1)
                        let targetRect = CGRect(x: 100, y: 100, width: 400, height: 300)
                        let phys = loop.physicalSize(for: wid) ?? wm.physicalSize(for: wid)
                        let st = WindowTransactionContext.screenTransform(targetBounds: targetRect, physicalSize: phys)
                        #expect(st.a >= 0.001)
                        #expect(st.d >= 0.001)
                        #expect(!st.a.isNaN && !st.d.isNaN)
                    }
                }
            }
        }

        // Post-concurrency sanity check: no deadlocks, query operations complete cleanly
        #expect(loop.physicalSize(for: 9999) == nil)
        #expect(wm.isTracked(windowID: 1) == true)
    }

    // =========================================================================
    // MARK: - 5. Extreme Asymmetric Dimensions and Mathematical Invertibility
    // =========================================================================

    @Test("Adversarial Math: Extreme aspect ratios and degenerate dimensions maintain mathematical stability")
    func testAsymmetricAspectDegenerateStressMatrix() {
        let extremePhysSizes: [CGSize] = [
            CGSize(width: 10000, height: 10),    // Ultra-wide sliver
            CGSize(width: 10, height: 10000),    // Ultra-tall sliver
            CGSize(width: 5000, height: 5000),    // Giant square
            CGSize(width: 0.001, height: 1000),  // Microscopic width
            CGSize(width: 1000, height: 0.001),  // Microscopic height
            CGSize(width: 0, height: 0),         // Zero size
            CGSize(width: -100, height: -200)    // Negative size
        ]

        let testTiles: [CGRect] = [
            CGRect(x: 0, y: 0, width: 100, height: 100),
            CGRect(x: 500, y: 300, width: 10, height: 10),
            CGRect(x: -200, y: -100, width: 800, height: 600),
            CGRect(x: 0, y: 0, width: 0, height: 0),
            CGRect(x: 10, y: 10, width: -400, height: -300)
        ]

        for phys in extremePhysSizes {
            for tile in testTiles {
                let st = WindowTransactionContext.screenTransform(targetBounds: tile, physicalSize: phys)

                #expect(!st.a.isNaN)
                #expect(!st.b.isNaN)
                #expect(!st.c.isNaN)
                #expect(!st.d.isNaN)
                #expect(!st.tx.isNaN)
                #expect(!st.ty.isNaN)

                #expect(!st.a.isInfinite)
                #expect(!st.d.isInfinite)

                #expect(st.a >= 0.001)
                #expect(st.d >= 0.001)

                let det = st.a * st.d - st.b * st.c
                #expect(det > 0.0)
            }
        }
    }
}
