import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Milestone 5: Overview Layout Engine, Dynamic Grid & Selection Tests")
struct OverviewLayoutEngineTests {

    // =========================================================================
    // MARK: - Suite 1: Dynamic Window Count Grid Solver Matrix (N in [0..32])
    // =========================================================================

    @Test("Dynamic Grid: Solver Handles N in [0, 1, 2, 3, 4, 7, 16, 32] with Zero Pairwise Overlaps")
    func testDynamicWindowGridSolverMatrix() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(
            displayBounds: display,
            spacesBarHeight: 80.0,
            gridMargin: 40.0,
            cellSpacing: 24.0
        )

        let testCounts = [0, 1, 2, 3, 4, 7, 16, 32]

        for count in testCounts {
            engine.removeAll()
            #expect(engine.windowCount == 0)

            if count == 0 {
                let res = engine.step(dt: 1.0 / 120.0)
                #expect(res.frames.isEmpty, "N=0 must return empty frames without crash")
                #expect(engine.openFrame(for: 1) == nil)
                #expect(engine.selectWindow(at: CGPoint(x: 500, y: 500)) == nil)
                #expect(engine.navigateSelection(direction: .left) == nil)
                continue
            }

            for i in 1...count {
                let closed = CGRect(
                    x: CGFloat(50 + (i * 25) % 800),
                    y: CGFloat(50 + (i * 15) % 400),
                    width: CGFloat(600 + (i * 10) % 300),
                    height: CGFloat(400 + (i * 10) % 200)
                )
                engine.registerWindow(windowID: UInt32(i), closedFrame: closed, title: "Window_\(i)", appName: "App_\(i)")
            }

            #expect(engine.windowCount == count)
            #expect(engine.registeredWindowIDs.count == count)
            #expect(engine.allWindows.count == count)

            var openFrames: [CGRect] = []
            for i in 1...count {
                guard let f = engine.openFrame(for: UInt32(i)) else {
                    #expect(Bool(false), "Missing openFrame for window \(i) with N=\(count)")
                    continue
                }
                openFrames.append(f)

                // Strict boundary enforcement: must remain inside display margins and below Spaces Bar
                #expect(f.minX >= display.minX + 39.0, "Window \(i) left boundary violation in N=\(count)")
                #expect(f.maxX <= display.maxX - 39.0, "Window \(i) right boundary violation in N=\(count)")
                #expect(f.minY >= display.minY + 119.0, "Window \(i) Spaces Bar clearance violation in N=\(count)")
                #expect(f.maxY <= display.maxY - 39.0, "Window \(i) bottom boundary violation in N=\(count)")
                #expect(f.width >= 5.0 && f.height >= 5.0, "Degenerate dimensions for window \(i) in N=\(count)")
            }

            // Mathematical Proof of Zero Pairwise Overlaps
            for a in 0..<openFrames.count {
                for b in (a + 1)..<openFrames.count {
                    let inter = openFrames[a].intersection(openFrames[b])
                    let overlapArea = (inter.isNull || inter.isEmpty) ? 0.0 : (inter.width * inter.height)
                    #expect(
                        overlapArea < 0.001,
                        "Window \(a+1) overlaps with window \(b+1) in N=\(count) grid: overlapArea=\(overlapArea), rectA=\(openFrames[a]), rectB=\(openFrames[b])"
                    )
                }
            }
        }
    }

    // =========================================================================
    // MARK: - Suite 2: Aspect Ratio Diversity & Geometry Adherence
    // =========================================================================

    @Test("Aspect Ratio: Native Aspect Ratios Preserved Across Diverse Window Form Factors")
    func testAspectRatioDiversityPreservation() {
        let display = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let engine = OverviewLayoutEngine(displayBounds: display)

        let testWindows: [(id: UInt32, frame: CGRect, label: String)] = [
            (1, CGRect(x: 50, y: 50, width: 2100, height: 900), "Ultrawide 21:9"),
            (2, CGRect(x: 100, y: 100, width: 540, height: 960), "Portrait 9:16"),
            (3, CGRect(x: 200, y: 150, width: 800, height: 800), "Square 1:1"),
            (4, CGRect(x: 300, y: 200, width: 1920, height: 1080), "Standard 16:9"),
            (5, CGRect(x: 400, y: 250, width: 1024, height: 768), "Classic 4:3"),
            (6, CGRect(x: 500, y: 300, width: 1600, height: 450), "Banner 32:9"),
            (7, CGRect(x: 600, y: 350, width: 300, height: 900), "Tall Column 1:3")
        ]

        for item in testWindows {
            engine.registerWindow(windowID: item.id, closedFrame: item.frame, title: item.label)
        }

        for item in testWindows {
            guard let open = engine.openFrame(for: item.id) else {
                #expect(Bool(false), "Missing openFrame for \(item.label)")
                continue
            }
            let closedAspect = item.frame.width / item.frame.height
            let openAspect = open.width / open.height
            let aspectDelta = abs(closedAspect - openAspect)
            #expect(
                aspectDelta < 0.01,
                "\(item.label) aspect ratio distortion: expected \(closedAspect), got \(openAspect), delta=\(aspectDelta)"
            )
        }
    }

    // =========================================================================
    // MARK: - Suite 3: Quartz Display Coordinate Hit-Testing & Spatial Navigation
    // =========================================================================

    @Test("Hit-Testing: Accurate Window Tile, Spaces Bar, and Background Detection")
    func testHitTestingPrecision() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display, spacesBarHeight: 80.0)

        engine.registerWindow(windowID: 10, closedFrame: CGRect(x: 50, y: 50, width: 800, height: 500))
        engine.registerWindow(windowID: 20, closedFrame: CGRect(x: 900, y: 50, width: 800, height: 500))

        // Open overview fully
        engine.openOverview()
        var t = 0.0
        let dt = 1.0 / 120.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(engine.isOverviewActive)

        guard let f1 = engine.currentFrame(for: 10), let f2 = engine.currentFrame(for: 20) else {
            #expect(Bool(false), "Open frames missing after opening")
            return
        }

        // 1. Direct hit on center of Window 10
        let center1 = CGPoint(x: f1.midX, y: f1.midY)
        #expect(engine.hitTest(at: center1) == .window(10))
        #expect(engine.selectWindow(at: center1) == 10)
        #expect(engine.selectedWindowID == 10)

        // 2. Direct hit on center of Window 20
        let center2 = CGPoint(x: f2.midX, y: f2.midY)
        #expect(engine.hitTest(at: center2) == .window(20))
        #expect(engine.selectWindow(at: center2) == 20)
        #expect(engine.selectedWindowID == 20)

        // 3. Hit inside Spaces Bar region (y = 40pt)
        let spacesPoint = CGPoint(x: display.midX, y: 40.0)
        #expect(engine.hitTest(at: spacesPoint) == .spacesBar)
        #expect(engine.selectWindow(at: spacesPoint) == nil)

        // 4. Hit in background gap between windows
        let gapPoint = CGPoint(x: (f1.maxX + f2.minX) / 2.0, y: f1.midY)
        #expect(engine.hitTest(at: gapPoint) == .background)
        #expect(engine.selectWindow(at: gapPoint) == nil)

        // 5. When overview is closed, hit-test returns .background
        engine.closeOverview()
        t = 0.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(!engine.isOverviewActive)
        #expect(engine.hitTest(at: center1) == .background)
    }

    @Test("Spatial Navigation: 2D Directional Traversal and Boundary Clamping")
    func testSpatialKeyboardNavigation() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display)

        // 4 windows arranged in 2x2 grid:
        // [1] [2]
        // [3] [4]
        for i in 1...4 {
            engine.registerWindow(windowID: UInt32(i), closedFrame: CGRect(x: 100, y: 100, width: 600, height: 400))
        }

        // Boundary Clamping (wrap: false)
        #expect(engine.windowInDirection(from: 1, direction: .right) == 2)
        #expect(engine.windowInDirection(from: 1, direction: .down) == 3)
        #expect(engine.windowInDirection(from: 1, direction: .left) == nil)
        #expect(engine.windowInDirection(from: 1, direction: .up) == nil)

        #expect(engine.windowInDirection(from: 2, direction: .left) == 1)
        #expect(engine.windowInDirection(from: 2, direction: .down) == 4)
        #expect(engine.windowInDirection(from: 2, direction: .right) == nil)
        #expect(engine.windowInDirection(from: 2, direction: .up) == nil)

        #expect(engine.windowInDirection(from: 3, direction: .up) == 1)
        #expect(engine.windowInDirection(from: 3, direction: .right) == 4)
        #expect(engine.windowInDirection(from: 3, direction: .left) == nil)
        #expect(engine.windowInDirection(from: 3, direction: .down) == nil)

        #expect(engine.windowInDirection(from: 4, direction: .left) == 3)
        #expect(engine.windowInDirection(from: 4, direction: .up) == 2)
        #expect(engine.windowInDirection(from: 4, direction: .right) == nil)
        #expect(engine.windowInDirection(from: 4, direction: .down) == nil)

        // Wrapping Navigation (wrap: true)
        #expect(engine.windowInDirection(from: 1, direction: .left, wrap: true) == 2)
        #expect(engine.windowInDirection(from: 1, direction: .up, wrap: true) == 3)
        #expect(engine.windowInDirection(from: 4, direction: .right, wrap: true) == 3)
        #expect(engine.windowInDirection(from: 4, direction: .down, wrap: true) == 2)

        // Interactive Selection Traversal State Updates
        engine.setSelectedWindowID(1)
        #expect(engine.selectedWindowID == 1)

        #expect(engine.navigateSelection(direction: .right) == 2)
        #expect(engine.selectedWindowID == 2)

        #expect(engine.navigateSelection(direction: .down) == 4)
        #expect(engine.selectedWindowID == 4)

        // Clamped at bottom boundary: returns nil, selectedWindowID stays 4
        #expect(engine.navigateSelection(direction: .down) == nil)
        #expect(engine.selectedWindowID == 4)

        #expect(engine.navigateSelection(direction: .left) == 3)
        #expect(engine.selectedWindowID == 3)

        #expect(engine.navigateSelection(direction: .up) == 1)
        #expect(engine.selectedWindowID == 1)
    }

    // =========================================================================
    // MARK: - Suite 4: Enter, Selection & Round-Trip Frame Restoration Lifecycle
    // =========================================================================

    @Test("Lifecycle Restoration: Full Round-Trip Frame Restoration (< 1e-3 pt drift)")
    func testEnterSelectAndExitFrameRestorationFidelity() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display)

        let initialFrames: [UInt32: CGRect] = [
            101: CGRect(x: 48.5,  y: 62.0,  width: 885.0, height: 462.5),
            102: CGRect(x: 955.0, y: 62.0,  width: 915.0, height: 462.5),
            103: CGRect(x: 48.5,  y: 540.0, width: 885.0, height: 490.0),
            104: CGRect(x: 955.0, y: 540.0, width: 915.0, height: 490.0)
        ]

        for (wid, frame) in initialFrames {
            engine.registerWindow(windowID: wid, closedFrame: frame, title: "Win_\(wid)")
            #expect(engine.closedFrame(for: wid) == frame)
        }

        // Phase 1: Open overview
        engine.openOverview()
        #expect(engine.isOverviewActive)

        var t = 0.0
        let dt = 1.0 / 120.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }

        #expect(abs(engine.currentProgress - 1.0) < 0.001)

        // All windows must reach their openFrames
        for (wid, _) in initialFrames {
            let current = engine.currentFrame(for: wid)!
            let open = engine.openFrame(for: wid)!
            #expect(abs(current.origin.x - open.origin.x) < 0.001)
            #expect(abs(current.origin.y - open.origin.y) < 0.001)
            #expect(abs(current.width - open.width) < 0.001)
            #expect(abs(current.height - open.height) < 0.001)
        }

        // Phase 2: Close overview (simulating selection confirmation or cancel)
        engine.closeOverview()

        t = 0.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }

        #expect(!engine.isOverviewActive)
        #expect(abs(engine.currentProgress - 0.0) < 0.001)

        // Phase 3: Verify 100% of windows restored to exact closedFrames (< 1e-3 pt drift)
        for (wid, expectedClosed) in initialFrames {
            guard let restored = engine.currentFrame(for: wid) else {
                #expect(Bool(false), "Missing frame after close for window \(wid)")
                continue
            }
            let deltaX = abs(restored.origin.x - expectedClosed.origin.x)
            let deltaY = abs(restored.origin.y - expectedClosed.origin.y)
            let deltaW = abs(restored.width - expectedClosed.width)
            let deltaH = abs(restored.height - expectedClosed.height)

            #expect(deltaX < 0.001, "Window \(wid) X restoration drift: \(deltaX) pt")
            #expect(deltaY < 0.001, "Window \(wid) Y restoration drift: \(deltaY) pt")
            #expect(deltaW < 0.001, "Window \(wid) Width restoration drift: \(deltaW) pt")
            #expect(deltaH < 0.001, "Window \(wid) Height restoration drift: \(deltaH) pt")
        }
    }

    // =========================================================================
    // MARK: - Suite 5: Gestures, Continuous Progress & Velocity Continuity
    // =========================================================================

    @Test("Gestures: Multi-Touch Swipe Up/Down, Continuous Progress & Velocity Handoff")
    func testMultiTouchGestureInterpolationAndVelocityContinuity() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(
            overviewEngine: overviewEngine,
            workspaceCoordinator: workspaceCoordinator,
            gatingHysteresis: 10.0
        )

        let initialFrame1 = CGRect(x: 50, y: 50, width: 800, height: 600)
        let initialFrame2 = CGRect(x: 900, y: 50, width: 800, height: 600)
        overviewEngine.registerWindow(windowID: 1, closedFrame: initialFrame1)
        overviewEngine.registerWindow(windowID: 2, closedFrame: initialFrame2)

        guard let open1 = overviewEngine.openFrame(for: 1) else {
            #expect(Bool(false), "Missing openFrame for window 1")
            return
        }

        // 1. Begin gesture with 3 fingers
        gestureEngine.touchBegan(fingerCount: 3, timestamp: 1.0)

        // 2. Continuous upward swipe passes hysteresis (accumulatedDy = 150pt -> ~0.5 progress)
        gestureEngine.touchMoved(dx: 0, dy: 15.0, vx: 0, vy: 100.0, fingerCount: 3, timestamp: 1.01)
        #expect(gestureEngine.activeMode == .verticalOverview)
        #expect(overviewEngine.isOverviewActive)

        // Interpolation correctness at intermediate progress
        let p = overviewEngine.currentProgress
        #expect(p > 0.0 && p < 1.0)
        let interpFrame = overviewEngine.currentFrame(for: 1)!
        let expectedX = initialFrame1.origin.x + CGFloat(p) * (open1.origin.x - initialFrame1.origin.x)
        #expect(abs(interpFrame.origin.x - expectedX) < 0.001)

        // 3. Fast flick upward (vy = +250 pt/s > 150 pt/s threshold)
        gestureEngine.touchEnded(vx: 0, vy: 250.0, fingerCount: 3, timestamp: 1.05)

        // Settle spring
        var t = 0.0
        let dt = 1.0 / 120.0
        while !overviewEngine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(abs(overviewEngine.currentProgress - 1.0) < 0.001, "Fast flick up must commit to open (1.0)")

        // 4. Swipe down from open overview
        gestureEngine.touchBegan(fingerCount: 3, timestamp: 2.0)
        gestureEngine.touchMoved(dx: 0, dy: -20.0, vx: 0, vy: -120.0, fingerCount: 3, timestamp: 2.02)
        #expect(gestureEngine.activeMode == .verticalOverview)

        // Fast flick downward (vy = -300 pt/s < -150 pt/s threshold)
        gestureEngine.touchEnded(vx: 0, vy: -300.0, fingerCount: 3, timestamp: 2.05)

        t = 0.0
        while !overviewEngine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(abs(overviewEngine.currentProgress - 0.0) < 0.001, "Fast flick down must commit to closed (0.0)")
        #expect(!overviewEngine.isOverviewActive)
    }

    // =========================================================================
    // MARK: - Suite 6: Bulk Window Population & LiveWindowManager Sync
    // =========================================================================

    @Test("Live Synchronization: Bulk populate and LiveWindowManager Integration")
    func testBulkPopulationAndLiveSync() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display)

        let win1 = ManagedWindow(
            info: WindowInfo(id: 201, owningPID: 1234, level: 0, bounds: CGRect(x: 50, y: 50, width: 800, height: 500), title: "Terminal"),
            bundleID: "com.apple.Terminal",
            ownerName: "Terminal",
            displayID: 1,
            workspaceID: 1,
            decision: .tile,
            isFocused: true
        )

        let win2 = ManagedWindow(
            info: WindowInfo(id: 202, owningPID: 5678, level: 0, bounds: CGRect(x: 900, y: 50, width: 800, height: 500), title: "Safari"),
            bundleID: "com.apple.Safari",
            ownerName: "Safari",
            displayID: 1,
            workspaceID: 1,
            decision: .tile,
            isFocused: false
        )

        let excludedWin = ManagedWindow(
            info: WindowInfo(id: 999, owningPID: 9999, level: 100, bounds: CGRect(x: 0, y: 0, width: 100, height: 100), title: "Overlay"),
            bundleID: nil,
            ownerName: "System",
            displayID: 1,
            workspaceID: 1,
            decision: .exclude(reason: .invalidLayer),
            isFocused: false
        )

        engine.populate(windows: [win1, win2, excludedWin], in: display)

        // Excluded window must NOT be in overview
        #expect(engine.windowCount == 2)
        #expect(engine.registeredWindowIDs == [201, 202])
        #expect(engine.selectedWindowID == 201)

        let item1 = engine.windowItem(for: 201)
        #expect(item1?.appName == "Terminal")
        #expect(item1?.closedFrame == CGRect(x: 50, y: 50, width: 800, height: 500))

        let item2 = engine.windowItem(for: 202)
        #expect(item2?.appName == "Safari")
        #expect(item2?.closedFrame == CGRect(x: 900, y: 50, width: 800, height: 500))

        // Open and verify both calculate non-overlapping openFrames
        guard let o1 = engine.openFrame(for: 201), let o2 = engine.openFrame(for: 202) else {
            #expect(Bool(false), "Missing open frames")
            return
        }
        let inter = o1.intersection(o2)
        let area = (inter.isNull || inter.isEmpty) ? 0.0 : (inter.width * inter.height)
        #expect(area < 0.001)
    }

    // =========================================================================
    // MARK: - Suite 7: Concurrency & Stress Validation Under High Throughput
    // =========================================================================

    @Test("Concurrency: Multi-Threaded Registration, Hit-Testing and Frame Stepping")
    func testConcurrentOperationsUnderAnimation() async {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display)

        for i in 1...6 {
            engine.registerWindow(windowID: UInt32(i), closedFrame: CGRect(x: CGFloat(i * 60), y: 100, width: 500, height: 350))
        }

        engine.openOverview()

        await withTaskGroup(of: Void.self) { group in
            // Task 1: 120Hz frame step iterations
            group.addTask {
                for _ in 0..<200 {
                    _ = engine.step(dt: 1.0 / 120.0)
                    try? await Task.sleep(nanoseconds: 500_000)
                }
            }

            // Task 2: Dynamic window additions
            group.addTask {
                for i in 100..<140 {
                    engine.registerWindow(windowID: UInt32(i), closedFrame: CGRect(x: 100, y: 100, width: 400, height: 300))
                    try? await Task.sleep(nanoseconds: 1_000_000)
                }
            }

            // Task 3: Window unregistrations
            group.addTask {
                for i in 100..<130 {
                    engine.unregisterWindow(windowID: UInt32(i))
                    try? await Task.sleep(nanoseconds: 1_200_000)
                }
            }

            // Task 4: Continuous hit-testing and spatial navigation
            group.addTask {
                for _ in 0..<100 {
                    _ = engine.hitTest(at: CGPoint(x: 500, y: 400))
                    _ = engine.navigateSelection(direction: .right)
                    _ = engine.navigateSelection(direction: .down)
                    try? await Task.sleep(nanoseconds: 800_000)
                }
            }
        }

        // Close overview and verify clean convergence without deadlocks
        engine.closeOverview()
        var t = 0.0
        let dt = 1.0 / 120.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(!engine.isOverviewActive)
    }
}
