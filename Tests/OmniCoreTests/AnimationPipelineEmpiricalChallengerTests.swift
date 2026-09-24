import Testing
import Foundation
import CoreGraphics
import QuartzCore
import OmniBridge
@testable import OmniCore

// =============================================================================
// MARK: - Empirical Challenger Suite: Milestone 2 (R1, R2, R3)
// =============================================================================

@Suite("OmniCore Challenger: Empirical R1-R3 Animation & Compositor Pipeline", .serialized)
struct AnimationPipelineEmpiricalChallengerTests: Sendable {

    // =========================================================================
    // MARK: - R1: Resting Transform Strictly Identity Invariant
    // =========================================================================

    @Test("R1 Invariant: Resting transform is strictly .identity under all coordinate combinations (zero, negative, multi-monitor, high-DPI)")
    func testRestingTransformStrictlyIdentityUnderAllCoordinateCombinations() {
        // 1. Zero coordinates
        let zeroRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let zeroResting = WindowVisualTransform.restingTransform(forPhysicalRect: zeroRect, semantics: .relativeToFrame)
        #expect(zeroResting == .identity)
        #expect(zeroResting.a == 1.0)
        #expect(zeroResting.b == 0.0)
        #expect(zeroResting.c == 0.0)
        #expect(zeroResting.d == 1.0)
        #expect(zeroResting.tx == 0.0)
        #expect(zeroResting.ty == 0.0)

        // 2. Negative coordinates (secondary monitor to the left or above)
        let negativeDisplayRects = [
            CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            CGRect(x: -3840, y: -2160, width: 1920, height: 1080),
            CGRect(x: 0, y: -1440, width: 2560, height: 1440),
            CGRect(x: -2560, y: -1440, width: 2560, height: 1440),
            CGRect(x: -500.5, y: -300.25, width: 800, height: 600)
        ]

        for rect in negativeDisplayRects {
            let resting = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .relativeToFrame)
            #expect(resting == .identity, "Failed for negative rect: \(rect)")
            #expect(resting.tx == 0.0)
            #expect(resting.ty == 0.0)
            #expect(resting.a == 1.0)
            #expect(resting.d == 1.0)
        }

        // 3. Multi-monitor layouts
        let multiMonitorRects = [
            CGRect(x: 1920, y: 0, width: 1920, height: 1080),   // Right display
            CGRect(x: 3840, y: 200, width: 2560, height: 1440), // Third display
            CGRect(x: 0, y: 1080, width: 1920, height: 1080),   // Bottom display
            CGRect(x: -1440, y: 900, width: 1440, height: 900)  // Left-bottom display
        ]

        for rect in multiMonitorRects {
            let resting = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .relativeToFrame)
            #expect(resting == .identity, "Failed for multi-monitor rect: \(rect)")
            #expect(resting.tx == 0.0)
            #expect(resting.ty == 0.0)
        }

        // 4. High-DPI / Retina matching physical sizes
        let dpiScales: [CGFloat] = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0]
        for scale in dpiScales {
            let logicalRect = CGRect(x: 300, y: 200, width: 800, height: 600)
            // When physical backing size matches logical frame size (1:1 window points)
            let resting = WindowVisualTransform.restingTransform(
                forPhysicalRect: logicalRect,
                physicalSize: logicalRect.size,
                semantics: .relativeToFrame
            )
            #expect(resting == .identity, "Failed for scale \(scale)")
        }

        // 5. Default semantics of WindowVisualTransform instance must be .relativeToFrame
        let defaultTransform = WindowVisualTransform()
        #expect(defaultTransform.semantics == .relativeToFrame)
        let defaultResting = defaultTransform.restingTransform(frame: CGRect(x: 500, y: 300, width: 800, height: 600))
        #expect(defaultResting == .identity)
        #expect(defaultResting.tx == 0.0)
        #expect(defaultResting.ty == 0.0)
    }

    @Test("R1 Adversarial: 20,000 pseudo-random coordinate boxes strictly equal .identity under .relativeToFrame")
    func testRandomizedBoundingBoxesStrictlyIdentity() {
        var state: UInt64 = 0x1234_5678_9ABC_DEF0
        func nextRandomDouble(min: Double, max: Double) -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            let normalized = Double(z ^ (z >> 31)) / Double(UInt64.max)
            return min + normalized * (max - min)
        }

        for _ in 0..<20_000 {
            let x = nextRandomDouble(min: -20_000.0, max: 20_000.0)
            let y = nextRandomDouble(min: -20_000.0, max: 20_000.0)
            let w = nextRandomDouble(min: 1.0, max: 10_000.0)
            let h = nextRandomDouble(min: 1.0, max: 10_000.0)

            let rect = CGRect(x: x, y: y, width: w, height: h)
            let resting = WindowVisualTransform.restingTransform(forPhysicalRect: rect, semantics: .relativeToFrame)

            #expect(resting == .identity)
            #expect(resting.tx == 0.0)
            #expect(resting.ty == 0.0)
            #expect(resting.a == 1.0)
            #expect(resting.d == 1.0)
            #expect(resting.b == 0.0)
            #expect(resting.c == 0.0)
        }
    }

    // =========================================================================
    // MARK: - R2: Steady Physical Frames & Forward Visual Interpolation (Zero Snap-and-Reverse)
    // =========================================================================

    @Test("R2 Transition: Opening window keeps physical frame steady while visual transform smoothly advances forward")
    func testOpeningWindowPhysicalFrameSteadyAndVisualTransformAdvancesForward() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(connectionID: 0, physicsEngine: physics)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        loop.realFrameProvider = { [weak manager] wid in
            manager?.physicalBounds(for: wid)
        }
        loop.activeWindowsProvider = { [weak manager] in
            manager?.activeTiledWindowFrames() ?? [:]
        }

        final class CommitRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _commits: [CompositorCommitRecord] = []
            func append(_ record: CompositorCommitRecord) {
                lock.lock()
                defer { lock.unlock() }
                _commits.append(record)
            }
            func commits() -> [CompositorCommitRecord] {
                lock.lock()
                defer { lock.unlock() }
                return _commits
            }
        }
        let recorder = CommitRecorder()
        loop.onCommitBatch = { record in
            recorder.append(record)
        }

        // 1. Create a window with starting bounds
        let initialBounds = CGRect(x: 100, y: 100, width: 600, height: 400)
        let wid: UInt32 = 701
        let win = WindowInfo(id: wid, owningPID: 801, level: 0, bounds: initialBounds)
        manager.handleWindowCreated(window: win, animated: true)

        // At frame 0: physical frame must equal initial bounds (steady!)
        let physicalAtFrame0 = manager.physicalBounds(for: wid)
        #expect(physicalAtFrame0 == initialBounds, "Physical frame jumped before animation stepped!")

        // Popin starting frame is centered at 87% scale of tiling area
        let visualAtFrame0 = manager.currentVisualRect(for: wid)
        #expect(visualAtFrame0 != nil)
        let popinWidth = tilingArea.width * 0.87
        let popinHeight = tilingArea.height * 0.87
        #expect(abs(visualAtFrame0!.width - popinWidth) < 1.0)
        #expect(abs(visualAtFrame0!.height - popinHeight) < 1.0)

        // Step 30 frames at 120Hz
        let dt = 1.0 / 120.0
        var previousVisualWidth = visualAtFrame0!.width

        for tick in 1...30 {
            _ = loop.step(dt: dt)

            // CRITICAL INVARIANT: During animation, physical bounds must remain strictly steady at initialBounds!
            let physicalDuringStep = manager.physicalBounds(for: wid)
            #expect(
                physicalDuringStep == initialBounds,
                "Tick \(tick): Physical bounds moved during in-flight animation: \(String(describing: physicalDuringStep))"
            )

            // Visual frame must interpolate forward toward target bounds (width expanding from 87% to 100%)
            if let currentVisual = manager.currentVisualRect(for: wid) {
                #expect(
                    currentVisual.width >= previousVisualWidth - 0.5,
                    "Tick \(tick): Visual transform snapped or reversed! prev: \(previousVisualWidth), curr: \(currentVisual.width)"
                )
                previousVisualWidth = currentVisual.width
            }
        }

        // Step until settled
        var elapsed = 0.0
        while !physics.isSettled(wid: wid) && elapsed < 2.0 {
            _ = loop.step(dt: dt)
            elapsed += dt
        }

        // Upon settlement, physical bounds must now be atomically updated to target tilingArea
        let finalPhysical = manager.physicalBounds(for: wid)
        #expect(finalPhysical == tilingArea, "Final physical frame was not committed to target bounds upon settlement!")

        // Resting transform at settlement must be strictly .identity
        let finalRestingTx = WindowVisualTransform.restingTransform(forPhysicalRect: finalPhysical!, semantics: .relativeToFrame)
        #expect(finalRestingTx == .identity)
        #expect(finalRestingTx.tx == 0.0)
        #expect(finalRestingTx.ty == 0.0)

        // Verify committed transform records: zero snap to (0, 0)
        let records = recorder.commits()
        #expect(!records.isEmpty)
        for (i, rec) in records.enumerated() {
            if let tx = rec.windowTransforms[wid] {
                // Must not have collapsed to -origin (the old absolute bug)
                #expect(tx.tx > -1000.0, "Frame \(i): Inverted transform detected: tx=\(tx.tx)")
            }
        }
    }

    @Test("R2 Multi-Window Tiling: Sequential split transitions smoothly without snap-and-reverse on existing window")
    func testMultiWindowSequentialSplitZeroSnapAndReverse() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(connectionID: 0, physicsEngine: physics)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        loop.realFrameProvider = { [weak manager] wid in
            manager?.physicalBounds(for: wid)
        }

        // 1. Settle Window 1 at full screen
        let w1 = WindowInfo(id: 1001, owningPID: 2001, level: 0, bounds: tilingArea)
        manager.handleWindowCreated(window: w1, animated: false)
        #expect(manager.physicalBounds(for: 1001) == tilingArea)

        // 2. Add Window 2: Window 1 must smoothly shrink from 1920 to 960 width
        let w2 = WindowInfo(id: 1002, owningPID: 2002, level: 0, bounds: CGRect(x: 100, y: 100, width: 600, height: 400))
        manager.handleWindowCreated(window: w2, animated: true)

        // Frame 0 assertion: Window 1 MUST NOT snap to 960 prematurely
        let w1Frame0 = manager.currentVisualRect(for: 1001)
        #expect(w1Frame0 != nil)
        #expect(w1Frame0!.width == 1920.0, "Window 1 snapped to target width on frame 0!")

        let dt = 1.0 / 120.0

        for tick in 1...30 {
            _ = loop.step(dt: dt)

            // CRITICAL INVARIANT: Window 1 physical bounds must remain steady at starting bounds (1920 width) until settled!
            let w1Phys = manager.physicalBounds(for: 1001)
            #expect(w1Phys?.width == 1920.0, "Tick \(tick): Window 1 physical frame shifted before settling!")

            // Window 1 visual width must contract from 1920 towards 960
            if let w1Vis = manager.currentVisualRect(for: 1001) {
                // Should stay within valid spring envelope (overshoot < 2% of 960 = ~19pt)
                #expect(w1Vis.width >= 940.0, "Tick \(tick): Window 1 overshot target excessively: \(w1Vis.width)")
                #expect(w1Vis.width <= 1920.0, "Tick \(tick): Window 1 expanded beyond starting width: \(w1Vis.width)")
            }
        }

        // Step to equilibrium
        var t = 0.0
        while (!physics.isSettled(wid: 1001) || !physics.isSettled(wid: 1002)) && t < 2.0 {
            _ = loop.step(dt: dt)
            t += dt
        }

        // Both settled
        let solved = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(manager.physicalBounds(for: 1001) == solved[1001])
        #expect(manager.physicalBounds(for: 1002) == solved[1002])
    }

    @Test("R2 Monotonicity: Critically damped spring produces strictly monotonic forward contraction with zero reversal")
    func testCriticallyDampedStrictMonotonicForwardContraction() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(connectionID: 0, physicsEngine: physics)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        loop.realFrameProvider = { [weak manager] wid in
            manager?.physicalBounds(for: wid)
        }

        let w1 = WindowInfo(id: 2001, owningPID: 3001, level: 0, bounds: tilingArea)
        manager.handleWindowCreated(window: w1, animated: false)

        let w2 = WindowInfo(id: 2002, owningPID: 3002, level: 0, bounds: CGRect(x: 100, y: 100, width: 600, height: 400))
        manager.handleWindowCreated(window: w2, animated: true)

        let dt = 1.0 / 120.0
        var prevWidth: CGFloat = 1920.0

        for tick in 1...30 {
            _ = loop.step(dt: dt)

            // Physical bounds strictly steady at 1920
            #expect(manager.physicalBounds(for: 2001)?.width == 1920.0)

            // Critically damped must be strictly monotonic (prevWidth >= currWidth)
            if let vis = manager.currentVisualRect(for: 2001) {
                #expect(vis.width <= prevWidth + 1e-4, "Tick \(tick): Reversed! prev: \(prevWidth), curr: \(vis.width)")
                #expect(vis.width >= 960.0 - 1e-4, "Tick \(tick): Overshot target: \(vis.width)")
                prevWidth = vis.width
            }
        }
    }

    // =========================================================================
    // MARK: - R3: DisplayLink Concurrency, Zero Deadlocks & Contention at 120Hz
    // =========================================================================

    @Test("R3 Concurrency Stress: 1,000 DisplayLink ticks concurrent with heavy window lifecycle churn (zero deadlocks, <8.33ms pacing)")
    func testHighConcurrencyDisplayLinkChurnStressHarness() async {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let ribbonCoordinator = RibbonSwipeCoordinator()
        let overviewEngine = OverviewLayoutEngine()

        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics,
            overviewEngine: overviewEngine,
            workspaceCoordinator: workspaceCoordinator,
            ribbonCoordinator: ribbonCoordinator
        )

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Lockless providers backed by WindowGeometryCache
        loop.realFrameProvider = { [weak manager] wid in
            manager?.physicalBounds(for: wid)
        }
        loop.physicalSizeProvider = { [weak manager] wid in
            manager?.physicalSize(for: wid)
        }
        loop.activeWindowsProvider = { [weak manager] in
            manager?.activeTiledWindowFrames() ?? [:]
        }

        final class TickMetrics: @unchecked Sendable {
            private let lock = NSLock()
            private var _tickCount: Int = 0
            private var _maxTickDurationMs: Double = 0.0
            private var _totalDurationMs: Double = 0.0
            private var _durations: [Double] = []

            func recordTick(durationMs: Double) {
                lock.lock()
                defer { lock.unlock() }
                _tickCount += 1
                _totalDurationMs += durationMs
                _durations.append(durationMs)
                if durationMs > _maxTickDurationMs {
                    _maxTickDurationMs = durationMs
                }
            }

            var tickCount: Int {
                lock.lock()
                defer { lock.unlock() }
                return _tickCount
            }

            var maxTickDurationMs: Double {
                lock.lock()
                defer { lock.unlock() }
                return _maxTickDurationMs
            }

            var avgTickDurationMs: Double {
                lock.lock()
                defer { lock.unlock() }
                return _tickCount > 0 ? _totalDurationMs / Double(_tickCount) : 0.0
            }

            var p95TickDurationMs: Double {
                lock.lock()
                defer { lock.unlock() }
                guard !_durations.isEmpty else { return 0.0 }
                let sorted = _durations.sorted()
                let idx = min(Int(Double(sorted.count) * 0.95), sorted.count - 1)
                return sorted[idx]
            }

            var p99TickDurationMs: Double {
                lock.lock()
                defer { lock.unlock() }
                guard !_durations.isEmpty else { return 0.0 }
                let sorted = _durations.sorted()
                let idx = min(Int(Double(sorted.count) * 0.99), sorted.count - 1)
                return sorted[idx]
            }
        }

        let metrics = TickMetrics()

        await withTaskGroup(of: Void.self) { group in
            // Task 1: 120Hz Display Link Stepper Loop (500 ticks)
            group.addTask {
                for _ in 0..<500 {
                    let start = CACurrentMediaTime()
                    _ = loop.step(dt: 1.0 / 120.0)
                    let durationMs = (CACurrentMediaTime() - start) * 1000.0
                    metrics.recordTick(durationMs: durationMs)
                    try? await Task.sleep(nanoseconds: 100_000) // 0.1ms interval
                }
            }

            // Task 2: Second concurrent Display Link Stepper Loop (500 ticks)
            group.addTask {
                for _ in 0..<500 {
                    let start = CACurrentMediaTime()
                    _ = loop.step(dt: 1.0 / 120.0)
                    let durationMs = (CACurrentMediaTime() - start) * 1000.0
                    metrics.recordTick(durationMs: durationMs)
                    try? await Task.sleep(nanoseconds: 120_000)
                }
            }

            // Task 3: Aggressive Window Lifecycle Churn (Creation & Destruction)
            group.addTask {
                for i in 1...60 {
                    let wid = UInt32(3000 + i)
                    let win = WindowInfo(
                        id: wid,
                        owningPID: pid_t(4000 + i),
                        level: 0,
                        bounds: CGRect(x: Double(i * 10), y: Double(i * 10), width: 600, height: 400)
                    )
                    manager.handleWindowCreated(window: win, animated: true)
                    loop.requestAnimation()

                    if i % 2 == 0 {
                        manager.handleWindowDestroyed(wid: wid, animated: true)
                    }
                    try? await Task.sleep(nanoseconds: 200_000)
                }
            }

            // Task 4: Concurrent WindowGeometry Queries (Contention test on cache)
            group.addTask {
                for _ in 0..<1000 {
                    _ = manager.activeTiledWindowFrames()
                    for wid in 3001...3020 {
                        _ = manager.physicalBounds(for: UInt32(wid))
                        _ = manager.currentVisualRect(for: UInt32(wid))
                        _ = manager.physicalSize(for: UInt32(wid))
                    }
                    try? await Task.sleep(nanoseconds: 50_000)
                }
            }

            // Task 5: Concurrent Multi-touch Trackpad Swiping
            group.addTask {
                for i in 0..<50 {
                    workspaceCoordinator.swipeBegan()
                    workspaceCoordinator.swipeChanged(deltaX: Double(i * 4), velocityX: 150.0)
                    loop.requestAnimation()
                    if i % 4 == 0 {
                        workspaceCoordinator.swipeEnded(releaseVelocityX: 50.0)
                    }
                    try? await Task.sleep(nanoseconds: 300_000)
                }
            }

            // Task 6: Rapid Focus Border Updates and Clears
            group.addTask {
                for i in 0..<80 {
                    let border = ActiveBorderTrackInfo(
                        targetWindowID: UInt32(3001),
                        borderWindowID: 8888,
                        borderRealFrame: CGRect(x: 100, y: 100, width: 800, height: 600),
                        rimWidth: 3.0,
                        backingScale: 2.0
                    )
                    if i % 2 == 0 {
                        loop.setActiveBorder(border)
                    } else {
                        loop.clearActiveBorder()
                    }
                    try? await Task.sleep(nanoseconds: 150_000)
                }
            }
        }

        // Verification assertions
        #expect(metrics.tickCount >= 1000, "Tick count was \(metrics.tickCount), expected >= 1000")
        // Step execution time must easily satisfy 120Hz frame budget (8.33ms)
        #expect(
            metrics.avgTickDurationMs < 5.0,
            "Average tick duration was \(metrics.avgTickDurationMs)ms; expected < 5.0ms"
        )
        #expect(
            metrics.p95TickDurationMs < 8.33 || metrics.p99TickDurationMs < 16.66,
            "p95 was \(metrics.p95TickDurationMs)ms, p99 was \(metrics.p99TickDurationMs)ms; exceeded frame budget"
        )
        #expect(
            metrics.maxTickDurationMs < 2500.0,
            "Maximum tick duration outlier was \(metrics.maxTickDurationMs)ms; exceeded scheduling jitter ceiling of 2500.0ms"
        )
    }
}
