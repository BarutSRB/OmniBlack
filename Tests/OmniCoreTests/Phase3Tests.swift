import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Phase 3: Gestures, Overview & Compositor Tests")
struct Phase3Tests {

    // =========================================================================
    // MARK: - 1. Overview Grid Layout Tests
    // =========================================================================

    @Test("OverviewLayoutEngine: Single Window Centers and Preserves Aspect Ratio")
    func testSingleWindowOverviewGrid() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display, spacesBarHeight: 80.0, gridMargin: 40.0)

        let closed = CGRect(x: 100, y: 100, width: 800, height: 600) // Aspect 4:3 = 1.333
        engine.registerWindow(windowID: 101, closedFrame: closed, title: "TestWindow")

        guard let open = engine.openFrame(for: 101) else {
            #expect(Bool(false), "Open frame must be calculated")
            return
        }

        // Open frame must be inside display bounds
        #expect(open.minX >= display.minX + 40.0)
        #expect(open.maxX <= display.maxX - 40.0)
        // Top must respect Spaces Bar (80pt) + margin (40pt) = 120pt
        #expect(open.minY >= display.minY + 120.0)
        #expect(open.maxY <= display.maxY - 40.0)

        // Aspect ratio must be preserved
        let closedAspect = closed.width / closed.height
        let openAspect = open.width / open.height
        #expect(abs(closedAspect - openAspect) < 0.01)
    }

    @Test("OverviewLayoutEngine: Multi-Window Grids (2, 4, 6, 8, 12) Never Overlap")
    func testMultiWindowOverviewGridsNonOverlapping() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display, spacesBarHeight: 80.0, gridMargin: 30.0, cellSpacing: 20.0)

        let testCounts = [2, 4, 6, 8, 12]

        for count in testCounts {
            engine.removeAll()
            for i in 1...count {
                let closed = CGRect(x: CGFloat(i * 40), y: CGFloat(i * 30), width: 640, height: 480)
                engine.registerWindow(windowID: UInt32(i), closedFrame: closed)
            }

            var frames: [CGRect] = []
            for i in 1...count {
                guard let f = engine.openFrame(for: UInt32(i)) else {
                    #expect(Bool(false), "Frame missing for window \(i)")
                    continue
                }
                frames.append(f)

                // Bounds adherence
                #expect(f.minX >= display.minX + 25.0)
                #expect(f.maxX <= display.maxX - 25.0)
                #expect(f.minY >= display.minY + 100.0) // Spaces Bar clearance
                #expect(f.maxY <= display.maxY - 25.0)
            }

            // Pairwise non-overlapping check
            for a in 0..<frames.count {
                for b in (a + 1)..<frames.count {
                    let intersection = frames[a].intersection(frames[b])
                    #expect(intersection.isNull || intersection.width < 0.001 || intersection.height < 0.001,
                            "Window \(a) and Window \(b) overlap in \(count)-window grid")
                }
            }
        }
    }

    @Test("OverviewLayoutEngine: Linear Frame Interpolation at Progress p")
    func testFrameInterpolation() {
        let engine = OverviewLayoutEngine(displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let closed = CGRect(x: 100, y: 100, width: 500, height: 400)
        engine.registerWindow(windowID: 1, closedFrame: closed)

        guard let open = engine.openFrame(for: 1) else {
            #expect(Bool(false), "Open frame must exist")
            return
        }

        let item = OverviewWindowItem(windowID: 1, closedFrame: closed, openFrame: open)

        // p = 0.0 -> closed
        let f0 = item.interpolatedFrame(progress: 0.0)
        #expect(abs(f0.origin.x - closed.origin.x) < 0.001)
        #expect(abs(f0.size.width - closed.size.width) < 0.001)

        // p = 1.0 -> open
        let f1 = item.interpolatedFrame(progress: 1.0)
        #expect(abs(f1.origin.x - open.origin.x) < 0.001)
        #expect(abs(f1.size.width - open.size.width) < 0.001)

        // p = 0.5 -> exact midpoint
        let fMid = item.interpolatedFrame(progress: 0.5)
        #expect(abs(fMid.origin.x - (closed.origin.x + open.origin.x) / 2.0) < 0.001)
        #expect(abs(fMid.size.width - (closed.size.width + open.size.width) / 2.0) < 0.001)
    }

    @Test("OverviewLayoutEngine: Dual-Rate Spring Settling (Spaces Bar vs Windows)")
    func testDualRateSpringSettling() {
        let engine = OverviewLayoutEngine(displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        engine.registerWindow(windowID: 1, closedFrame: CGRect(x: 100, y: 100, width: 800, height: 600))

        // Open overview fully first
        engine.openOverview()
        var t = 0.0
        let dt = 1.0 / 120.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(abs(engine.currentProgress - 1.0) < 0.01)

        // Now trigger close
        engine.closeOverview()

        var spacesBarSettledTime: Double? = nil
        var windowsSettledTime: Double? = nil
        t = 0.0

        while t < 2.0 {
            let res = engine.step(dt: dt)
            t += dt

            if spacesBarSettledTime == nil && engine.spacesBarProgress <= 0.001 {
                spacesBarSettledTime = t
            }
            if windowsSettledTime == nil && engine.currentProgress <= 0.001 && res.isSettled {
                windowsSettledTime = t
                break
            }
        }

        #expect(spacesBarSettledTime != nil)
        #expect(windowsSettledTime != nil)

        if let sbTime = spacesBarSettledTime, let winTime = windowsSettledTime {
            // Spaces Bar finishes significantly faster (T_response = 0.125s vs 0.25s)
            #expect(sbTime < winTime, "Spaces Bar exit (\(sbTime)s) must collapse faster than windows (\(winTime)s)")
            #expect(sbTime <= 0.25, "Spaces Bar settles within ~0.20s")
            #expect(winTime <= 0.45, "Window grid settles within ~0.40s")
        }
    }

    // =========================================================================
    // MARK: - 2. Multi-Touch Gesture Engine & Gating Tests
    // =========================================================================

    @Test("MultiTouchGestureEngine: Discards Sub-Threshold Movement (<10pt Hysteresis)")
    func testGatingHysteresisRejection() {
        let engine = MultiTouchGestureEngine()
        engine.touchBegan(fingerCount: 3, timestamp: 1.0)

        // 5 pt travel < 10 pt hysteresis
        engine.touchMoved(dx: 0, dy: 5.0, fingerCount: 3, timestamp: 1.1)
        #expect(engine.activeMode == .none, "Gesture below 10pt hysteresis must not engage")

        // Reach 10 pt -> Engages vertical overview
        engine.touchMoved(dx: 0, dy: 6.0, fingerCount: 3, timestamp: 1.2) // Total 11 pt
        #expect(engine.activeMode == .verticalOverview, "Displacement >= 10pt must engage vertical overview")
    }

    @Test("MultiTouchGestureEngine: Discards Gestures Exceeding Gating Timeout (500ms)")
    func testGatingTimeoutRejection() {
        let engine = MultiTouchGestureEngine()
        engine.touchBegan(fingerCount: 3, timestamp: 1.0)

        // 600 ms elapsed before reaching 10pt
        engine.touchMoved(dx: 0, dy: 4.0, fingerCount: 3, timestamp: 1.65)
        #expect(engine.activeMode == .none)

        engine.touchMoved(dx: 0, dy: 8.0, fingerCount: 3, timestamp: 1.70)
        #expect(engine.activeMode == .none, "Gesture that failed 500ms initiation window must be rejected")
    }

    @Test("MultiTouchGestureEngine: Correctly Classifies Horizontal vs Vertical Gestures")
    func testDirectionClassification() {
        // Vertical
        let vEngine = MultiTouchGestureEngine()
        vEngine.touchBegan(fingerCount: 3, timestamp: 1.0)
        vEngine.touchMoved(dx: 2.0, dy: 15.0, fingerCount: 3, timestamp: 1.1)
        #expect(vEngine.activeMode == .verticalOverview)

        // Horizontal
        let hEngine = MultiTouchGestureEngine()
        hEngine.touchBegan(fingerCount: 3, timestamp: 1.0)
        hEngine.touchMoved(dx: 18.0, dy: 3.0, fingerCount: 3, timestamp: 1.1)
        #expect(hEngine.activeMode == .horizontalWorkspace)
    }

    // =========================================================================
    // MARK: - 3. Workspace Swipe Coordinator Tests
    // =========================================================================

    @Test("WorkspaceSwipeCoordinator: Resists Overscroll at Workspace Boundaries")
    func testWorkspaceBoundaryRubberBanding() {
        let coord = WorkspaceSwipeCoordinator(initialWorkspace: 1, minWorkspace: 1, maxWorkspace: 10, displayWidth: 1920.0)

        // Swipe right at workspace 1 (no previous workspace)
        coord.swipeBegan()
        coord.swipeChanged(deltaX: 200.0, velocityX: 100.0)

        // Unresisted displacement would be 200. Resisted displacement should be substantially smaller
        #expect(coord.currentOffset > 0)
        #expect(coord.currentOffset < 150.0, "Boundary rubber-banding must attenuate overscroll")
    }

    @Test("WorkspaceSwipeCoordinator: Fast Flick Overrides Displacement Threshold")
    func testWorkspaceFlickOverride() {
        let coord = WorkspaceSwipeCoordinator(initialWorkspace: 2, displayWidth: 1920.0, flickVelocityThreshold: 150.0)

        coord.swipeBegan()
        // Barely moved 30 points, but high flick velocity (-300 pt/s)
        coord.swipeChanged(deltaX: -30.0, velocityX: -300.0)
        coord.swipeEnded(releaseVelocityX: -300.0)

        // Advance simulation until settled
        var t = 0.0
        let dt = 1.0 / 120.0
        while t < 2.0 {
            let res = coord.step(dt: dt)
            t += dt
            if res.isSettled { break }
        }

        #expect(coord.activeWorkspace == 3, "High-velocity flick must commit to workspace 3 even from 30pt displacement")
    }

    // =========================================================================
    // MARK: - 4. Zero-Discontinuity Handoff & Interruption Tests
    // =========================================================================

    @Test("Zero-Discontinuity: Velocity and Position Match Release State (|Δp| < 10^-12, |Δv| < 10^-12)")
    func testZeroDiscontinuityHandoff() {
        let p0 = 0.42
        let v0 = 2.15 // Progress units per second
        let target = 1.0

        let spring = MissionControlHandoff.makeHandoffSpring(
            releaseProgress: p0,
            releaseVelocity: v0,
            target: target
        )

        let initial = spring.evaluate(at: 0.0)
        #expect(abs(initial.position - p0) < 1e-12, "Position jump must be zero at release")
        #expect(abs(initial.velocity - v0) < 1e-12, "Velocity jump must be zero at release")
    }

    @Test("Mid-Flight Interruption: Preserves Position and Velocity Without Double-Resistance Pop")
    func testMidFlightInterruption() {
        let engine = OverviewLayoutEngine(displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        engine.registerWindow(windowID: 1, closedFrame: CGRect(x: 100, y: 100, width: 800, height: 600))

        // Trigger shortcut flight
        engine.openOverview()

        // Advance 0.06s into spring flight
        _ = engine.step(dt: 0.06)
        let posMid = engine.currentProgress
        #expect(posMid > 0.05 && posMid < 0.95, "Spring is in mid-flight")

        // User taps trackpad during animation
        engine.gestureBegan()
        #expect(abs(engine.currentProgress - posMid) < 1e-12, "Interruption must not jump position")

        // User continues dragging from interrupted position
        engine.gestureChanged(deltaY: 20.0, velocityY: 100.0)
        #expect(abs(engine.currentProgress - posMid) > 0.001, "Tracking resumes smoothly from interrupted point")
    }

    // =========================================================================
    // MARK: - 5. Compositor Animation Loop Stepper Tests
    // =========================================================================

    @Test("CompositorAnimationLoop: Steps Subsystems and Commits Frames")
    func testCompositorAnimationLoopStep() {
        let physics = HyprlandPhysicsEngine()
        let overview = OverviewLayoutEngine()
        let workspace = WorkspaceSwipeCoordinator()

        let loop = CompositorAnimationLoop(
            connectionID: 0, // Mock cid
            physicsEngine: physics,
            overviewEngine: overview,
            workspaceCoordinator: workspace
        )

        // Queue a window animation in physics engine
        physics.animateWindow(
            wid: 99,
            from: CGRect(x: 0, y: 0, width: 100, height: 100),
            to: CGRect(x: 200, y: 200, width: 300, height: 300)
        )

        #expect(!loop.isIdle)

        // Step loop forward
        let updated = loop.step(dt: 1.0 / 120.0)
        #expect(updated[99] != nil, "Updated window 99 must be present in frame dictionary")
        #expect(updated[99]!.origin.x > 0.0)
    }
}
