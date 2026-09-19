import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Milestone 2: Live Multi-Touch Trackpad Hardware Ingestion & Routing Tests")
struct HardwareTouchListenerTests {

    // MARK: - Helper Contact Generator

    private func makeContact(
        id: Int32,
        state: Int32 = 4, // kOmniTouchStateTouching
        x: Float,
        y: Float,
        vx: Float = 0.0,
        vy: Float = 0.0,
        pressure: Float = 1.0
    ) -> OmniTouchContact {
        OmniTouchContact(
            fingerID: id,
            state: state,
            posX: x,
            posY: y,
            velX: vx,
            velY: vy,
            pressure: pressure
        )
    }

    // =========================================================================
    // MARK: - Suite 1: Touch Listener Lifecycle & Null Safety
    // =========================================================================

    @Test("Lifecycle: C Bridge Null Pointer Safety")
    func testTouchListenerNullSafety() {
        // NULL callback must safely return NULL
        let nullListener = OmniBridge_CreateTouchListener(nil, nil)
        #expect(nullListener == nil)

        let nullMock = OmniBridge_CreateMockTouchListener(nil, nil)
        #expect(nullMock == nil)

        // NULL pointer lifecycle methods must not crash
        #expect(!OmniBridge_StartTouchListener(nil))
        #expect(!OmniBridge_StopTouchListener(nil))
        OmniBridge_DestroyTouchListener(nil) // Void return, must not crash

        // Injecting to NULL listener must not crash
        let contact = makeContact(id: 1, x: 0.5, y: 0.5)
        let contacts = [contact]
        contacts.withUnsafeBufferPointer { buf in
            OmniBridge_InjectTouchFrameForTesting(nil, buf.baseAddress, Int32(buf.count), 1.0, 1)
        }
    }

    @Test("Lifecycle: Start / Stop Idempotency & Clean Re-entry")
    func testTouchListenerStartStopIdempotency() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)

        #expect(!listener.isRunning)

        // Start mock listener
        let started = listener.startMock()
        #expect(started)
        #expect(listener.isRunning)

        // Redundant start must be idempotent and return true
        let restarted = listener.startMock()
        #expect(restarted)
        #expect(listener.isRunning)

        // Stop listener
        listener.stop()
        #expect(!listener.isRunning)

        // Redundant stop must be a safe no-op
        listener.stop()
        #expect(!listener.isRunning)

        // Restarting after stop must succeed cleanly
        let resumed = listener.startMock()
        #expect(resumed)
        #expect(listener.isRunning)

        listener.stop()
        #expect(!listener.isRunning)
    }

    @Test("Lifecycle: Graceful Fallback When Physical Hardware Not Present")
    func testGracefulFallbackWithoutHardware() {
        let callback: OmniTouchFrameCallback = { _, _, _, _, _ in }
        // Directly test C bridge creation without OMNIBLACK_MOCK_TOUCH env
        // In headless CI or environments without trackpad, returns NULL safely without crashing
        let listener = OmniBridge_CreateTouchListener(callback, nil)
        if let ptr = listener {
            // Hardware exists on host Mac (e.g. MacBook trackpad)
            #expect(OmniBridge_StartTouchListener(ptr))
            #expect(OmniBridge_StopTouchListener(ptr))
            OmniBridge_DestroyTouchListener(ptr)
        } else {
            // No physical trackpad attached (e.g. Mac mini / headless container)
            #expect(listener == nil)
        }
    }

    @Test("Lifecycle: Custom Travel Distance and Gain Scaling")
    func testCustomGainConfiguration() {
        let engine = MultiTouchGestureEngine()
        let defaultListener = HardwareTouchListener(gestureEngine: engine)
        #expect(abs(defaultListener.travelDistance - 300.0) < 1e-6)
        #expect(abs(defaultListener.gainScaleFactor - 1.5) < 1e-6)
        #expect(abs(defaultListener.effectiveScaleFactor - 450.0) < 1e-6)
        #expect(abs(defaultListener.gain - 450.0) < 1e-6)

        let customListener = HardwareTouchListener(gestureEngine: engine, gain: 600.0)
        #expect(abs(customListener.effectiveScaleFactor - 600.0) < 1e-6)
        #expect(abs(customListener.gain - 600.0) < 1e-6)
    }

    // =========================================================================
    // MARK: - Suite 2: Centroid Math & Kinematics Tests
    // =========================================================================

    @Test("Centroid Math: Three Collinear Fingers Compute Exact Mean")
    func testCentroidThreeFingersCollinear() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // 3 contacts at (0.2, 0.5), (0.3, 0.5), (0.4, 0.5)
        // Mean X = (0.2 + 0.3 + 0.4) / 3 = 0.30, Mean Y = 0.50
        let frame1 = [
            makeContact(id: 1, x: 0.2, y: 0.5),
            makeContact(id: 2, x: 0.3, y: 0.5),
            makeContact(id: 3, x: 0.4, y: 0.5)
        ]
        listener.injectTestFrame(contacts: frame1, timestamp: 1.0)
        #expect(gestureEngine.activeMode == .none, "First frame initiates began without displacement")

        // Frame 2: Move upward by deltaNormY = +0.10 (Mean Y = 0.60)
        // With scale = 450.0 pt, dy = +45.0 pt (exceeds 10pt hysteresis)
        let frame2 = [
            makeContact(id: 1, x: 0.2, y: 0.6),
            makeContact(id: 2, x: 0.3, y: 0.6),
            makeContact(id: 3, x: 0.4, y: 0.6)
        ]
        listener.injectTestFrame(contacts: frame2, timestamp: 1.05)
        #expect(gestureEngine.activeMode == .verticalOverview)
    }

    @Test("Centroid Math: Four Rectangle Fingers Compute Exact Center")
    func testCentroidFourFingersRectangle() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // 4 contacts forming a box: Mean X = (0.2+0.6+0.2+0.6)/4 = 0.40, Mean Y = (0.3+0.3+0.7+0.7)/4 = 0.50
        let frame1 = [
            makeContact(id: 1, x: 0.2, y: 0.3),
            makeContact(id: 2, x: 0.6, y: 0.3),
            makeContact(id: 3, x: 0.2, y: 0.7),
            makeContact(id: 4, x: 0.6, y: 0.7)
        ]
        listener.injectTestFrame(contacts: frame1, timestamp: 1.0)

        // Move horizontally right by deltaNormX = +0.10
        // Expected displacement dx = 0.10 * 450.0 = +45.0 pt
        let frame2 = [
            makeContact(id: 1, x: 0.3, y: 0.3),
            makeContact(id: 2, x: 0.7, y: 0.3),
            makeContact(id: 3, x: 0.3, y: 0.7),
            makeContact(id: 4, x: 0.7, y: 0.7)
        ]
        listener.injectTestFrame(contacts: frame2, timestamp: 1.05)
        #expect(gestureEngine.activeMode == .horizontalWorkspace)
    }

    @Test("Centroid Math: Filters Out Hover, Lifted, and Palm Contacts")
    func testCentroidActiveStateFiltering() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // 4 contacts, but only 2 are active (State 3/4)
        // State 2 = HoverInRange, State 5 = BreakTouch
        let mixedFrame = [
            makeContact(id: 1, state: 4, x: 0.2, y: 0.5), // Touching
            makeContact(id: 2, state: 4, x: 0.4, y: 0.5), // Touching
            makeContact(id: 3, state: 2, x: 0.6, y: 0.5), // Hover (must be ignored)
            makeContact(id: 4, state: 5, x: 0.8, y: 0.5)  // Lifted (must be ignored)
        ]
        listener.injectTestFrame(contacts: mixedFrame, timestamp: 1.0)
        // 2 active contacts < 3 finger threshold -> must NOT start tracking
        #expect(gestureEngine.activeMode == .none)
    }

    @Test("Centroid Math: Finger Liftoff Dispatches touchEnded With Velocity")
    func testFingerLiftoffDispatchesTouchEnded() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // Touch began
        let frame1 = [
            makeContact(id: 1, x: 0.5, y: 0.5),
            makeContact(id: 2, x: 0.5, y: 0.5),
            makeContact(id: 3, x: 0.5, y: 0.5)
        ]
        listener.injectTestFrame(contacts: frame1, timestamp: 1.0)

        // Move upward with positive velocity
        let frame2 = [
            makeContact(id: 1, x: 0.5, y: 0.6, vy: 2.0),
            makeContact(id: 2, x: 0.5, y: 0.6, vy: 2.0),
            makeContact(id: 3, x: 0.5, y: 0.6, vy: 2.0)
        ]
        listener.injectTestFrame(contacts: frame2, timestamp: 1.05)
        #expect(gestureEngine.activeMode == .verticalOverview)

        // Liftoff: 0 contacts
        listener.injectTestFrame(contacts: [], timestamp: 1.08)
        // Mode resets to .none upon finger liftoff
        #expect(gestureEngine.activeMode == .none)
    }

    // =========================================================================
    // MARK: - Suite 3: 3-Finger Horizontal Swipe -> Workspace Coordinator Tests
    // =========================================================================

    @Test("Horizontal Swipe: 3 Fingers Lock Horizontal Workspace Mode")
    func testThreeFingerHorizontalSwipeLocksWorkspaceMode() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.50),
            makeContact(id: 2, x: 0.55, y: 0.50),
            makeContact(id: 3, x: 0.60, y: 0.50)
        ], timestamp: 1.0)

        // Swipe horizontally to the left by -0.08 normalized units (dx = -36.0 pt)
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.42, y: 0.50),
            makeContact(id: 2, x: 0.47, y: 0.50),
            makeContact(id: 3, x: 0.52, y: 0.50)
        ], timestamp: 1.05)

        #expect(gestureEngine.activeMode == .horizontalWorkspace)
        #expect(overviewEngine.currentProgress == 0.0, "Overview grid must remain completely closed")
    }

    @Test("Horizontal Swipe: Swiping Left Switches to Next Workspace")
    func testThreeFingerSwipeLeftSwitchesToNextWorkspace() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator(initialWorkspace: 1, minWorkspace: 1, maxWorkspace: 5, displayWidth: 1920.0)
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.60, y: 0.50),
            makeContact(id: 2, x: 0.65, y: 0.50),
            makeContact(id: 3, x: 0.70, y: 0.50)
        ], timestamp: 1.0)

        // Strong leftward flick: dx = -0.30 * 450 = -135 pt, vx = -400 pt/s
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.30, y: 0.50, vx: -1.0),
            makeContact(id: 2, x: 0.35, y: 0.50, vx: -1.0),
            makeContact(id: 3, x: 0.40, y: 0.50, vx: -1.0)
        ], timestamp: 1.05)

        // Liftoff fingers
        listener.injectTestFrame(contacts: [], timestamp: 1.08)

        // Step transition physics until settled
        var frame = 0
        while frame < 120 {
            let res = workspaceCoordinator.step(dt: 1.0 / 120.0)
            if res.isSettled {
                #expect(res.activeWorkspace == 2, "Swiping left from workspace 1 must settle at workspace 2")
                break
            }
            frame += 1
        }
        #expect(frame < 120, "Physics must settle within 1.0 second")
    }

    @Test("Horizontal Swipe: Swiping Right Switches to Previous Workspace")
    func testThreeFingerSwipeRightSwitchesToPreviousWorkspace() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator(initialWorkspace: 3, minWorkspace: 1, maxWorkspace: 5, displayWidth: 1920.0)
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.30, y: 0.50),
            makeContact(id: 2, x: 0.35, y: 0.50),
            makeContact(id: 3, x: 0.40, y: 0.50)
        ], timestamp: 1.0)

        // Rightward swipe: dx = +0.25 * 450 = +112.5 pt, vx = +300 pt/s
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.55, y: 0.50, vx: 0.8),
            makeContact(id: 2, x: 0.60, y: 0.50, vx: 0.8),
            makeContact(id: 3, x: 0.65, y: 0.50, vx: 0.8)
        ], timestamp: 1.05)

        // Liftoff
        listener.injectTestFrame(contacts: [], timestamp: 1.08)

        var frame = 0
        while frame < 120 {
            let res = workspaceCoordinator.step(dt: 1.0 / 120.0)
            if res.isSettled {
                #expect(res.activeWorkspace == 2, "Swiping right from workspace 3 must settle at workspace 2")
                break
            }
            frame += 1
        }
        #expect(frame < 120)
    }

    @Test("Horizontal Swipe: Boundary Rubber-Banding Resists Overshoot")
    func testHorizontalBoundaryRubberBanding() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator(initialWorkspace: 1, minWorkspace: 1, maxWorkspace: 5, displayWidth: 1920.0)
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.20, y: 0.50),
            makeContact(id: 2, x: 0.25, y: 0.50),
            makeContact(id: 3, x: 0.30, y: 0.50)
        ], timestamp: 1.0)

        // Swipe right past workspace 1 (raw delta = +0.50 * 450 = +225 pt)
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.70, y: 0.50),
            makeContact(id: 2, x: 0.75, y: 0.50),
            makeContact(id: 3, x: 0.80, y: 0.50)
        ], timestamp: 1.05)

        // Due to rubber-banding, offset must be strictly less than raw 225 pt
        let resistedOffset = workspaceCoordinator.currentOffset
        #expect(resistedOffset > 0.0)
        #expect(resistedOffset < 200.0, "Boundary rubber-band filter must compress overshoot")

        // Release with 0 velocity -> snaps back cleanly to workspace 1
        listener.injectTestFrame(contacts: [], timestamp: 1.10)
        var frame = 0
        while frame < 120 {
            let res = workspaceCoordinator.step(dt: 1.0 / 120.0)
            if res.isSettled {
                #expect(res.activeWorkspace == 1, "Snap-back must keep workspace at 1")
                #expect(abs(res.offset) < 1e-4)
                break
            }
            frame += 1
        }
    }

    // =========================================================================
    // MARK: - Suite 4: 3/4-Finger Vertical Swipe -> Overview Engine Tests
    // =========================================================================

    @Test("Vertical Overview: 3 Fingers Swipe Up Locks Vertical Overview")
    func testThreeFingerSwipeUpLocksOverview() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.30),
            makeContact(id: 2, x: 0.55, y: 0.30),
            makeContact(id: 3, x: 0.60, y: 0.30)
        ], timestamp: 1.0)

        // Move upward by deltaNormY = +0.10 (dy = +45.0 pt)
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.40),
            makeContact(id: 2, x: 0.55, y: 0.40),
            makeContact(id: 3, x: 0.60, y: 0.40)
        ], timestamp: 1.05)

        #expect(gestureEngine.activeMode == .verticalOverview)
        #expect(workspaceCoordinator.currentOffset == 0.0, "Workspace swipe must remain untouched")
    }

    @Test("Vertical Overview: 4 Fingers Swipe Up Engages Overview")
    func testFourFingerSwipeUpEngagesOverview() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.30, y: 0.30),
            makeContact(id: 2, x: 0.45, y: 0.30),
            makeContact(id: 3, x: 0.60, y: 0.30),
            makeContact(id: 4, x: 0.75, y: 0.30)
        ], timestamp: 1.0)

        // Move upward by deltaNormY = +0.10
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.30, y: 0.40),
            makeContact(id: 2, x: 0.45, y: 0.40),
            makeContact(id: 3, x: 0.60, y: 0.40),
            makeContact(id: 4, x: 0.75, y: 0.40)
        ], timestamp: 1.05)

        #expect(gestureEngine.activeMode == .verticalOverview)
    }

    @Test("Vertical Overview: Interactive Progress Scales Smoothly")
    func testInteractiveOverviewProgressAndWindowInterpolation() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let overviewEngine = OverviewLayoutEngine(displayBounds: display)
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        overviewEngine.registerWindow(windowID: 10, closedFrame: CGRect(x: 100, y: 100, width: 800, height: 500), title: "Win1")

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.20),
            makeContact(id: 2, x: 0.55, y: 0.20),
            makeContact(id: 3, x: 0.60, y: 0.20)
        ], timestamp: 1.0)

        // Move upward step 1: +0.20 norm (dy = +90 pt -> progress ~ 90/300 = 0.30)
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.40),
            makeContact(id: 2, x: 0.55, y: 0.40),
            makeContact(id: 3, x: 0.60, y: 0.40)
        ], timestamp: 1.05)

        let p1 = overviewEngine.currentProgress
        #expect(p1 > 0.15 && p1 < 0.45, "Progress must track ~0.30, got \(p1)")

        // Move upward step 2: +0.20 norm more (progress ~ 0.60)
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.60),
            makeContact(id: 2, x: 0.55, y: 0.60),
            makeContact(id: 3, x: 0.60, y: 0.60)
        ], timestamp: 1.10)

        let p2 = overviewEngine.currentProgress
        #expect(p2 > p1, "Progress must increase monotonically")
        #expect(p2 > 0.45 && p2 < 0.75, "Progress must track ~0.60, got \(p2)")
    }

    @Test("Vertical Overview: Bidirectional Tracking Reverses Cleanly")
    func testBidirectionalVerticalGestureReversal() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.20),
            makeContact(id: 2, x: 0.55, y: 0.20),
            makeContact(id: 3, x: 0.60, y: 0.20)
        ], timestamp: 1.0)

        // Swipe up to ~0.60
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.60),
            makeContact(id: 2, x: 0.55, y: 0.60),
            makeContact(id: 3, x: 0.60, y: 0.60)
        ], timestamp: 1.05)

        let peakProgress = overviewEngine.currentProgress
        #expect(peakProgress > 0.40)

        // Swipe back down without lifting fingers
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.35),
            makeContact(id: 2, x: 0.55, y: 0.35),
            makeContact(id: 3, x: 0.60, y: 0.35)
        ], timestamp: 1.10)

        let reversedProgress = overviewEngine.currentProgress
        #expect(reversedProgress < peakProgress, "Reversing finger motion must decrease overview progress smoothly")
    }

    @Test("Vertical Overview: Upward Release Commits to Fully Open")
    func testVerticalReleaseUpwardCommitsToOpen() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.20),
            makeContact(id: 2, x: 0.55, y: 0.20),
            makeContact(id: 3, x: 0.60, y: 0.20)
        ], timestamp: 1.0)

        // Fast upward swipe: vy = +2.0 norm/s (vy_pt = +900 pt/s)
        listener.injectTestFrame(contacts: [
            makeContact(id: 1, x: 0.50, y: 0.50, vy: 2.0),
            makeContact(id: 2, x: 0.55, y: 0.50, vy: 2.0),
            makeContact(id: 3, x: 0.60, y: 0.50, vy: 2.0)
        ], timestamp: 1.05)

        // Liftoff fingers
        listener.injectTestFrame(contacts: [], timestamp: 1.08)

        // Step physics to completion
        var frame = 0
        while frame < 120 {
            let res = overviewEngine.step(dt: 1.0 / 120.0)
            if res.isSettled {
                #expect(overviewEngine.currentProgress == 1.0, "Overview must settle fully open at progress 1.0")
                break
            }
            frame += 1
        }
        #expect(frame < 120)
    }

    // =========================================================================
    // MARK: - Suite 5: Concurrency, ASan & High-Throughput Stress Tests
    // =========================================================================

    @Test("Concurrency: Multi-Task Concurrent Touch Frame Ingestion Under Contention")
    func testConcurrentTouchFrameIngestionStress() async {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // Spawn 8 concurrent tasks injecting 250 frames each = 2,000 frames under contention
        await withTaskGroup(of: Void.self) { group in
            for taskIndex in 0..<8 {
                group.addTask {
                    for frameIdx in 0..<250 {
                        let y = Float(0.2 + 0.001 * Double(frameIdx % 100))
                        let contacts = [
                            OmniTouchContact(fingerID: 1, state: 4, posX: 0.5, posY: y, velX: 0, velY: 0, pressure: 1.0),
                            OmniTouchContact(fingerID: 2, state: 4, posX: 0.55, posY: y, velX: 0, velY: 0, pressure: 1.0),
                            OmniTouchContact(fingerID: 3, state: 4, posX: 0.60, posY: y, velX: 0, velY: 0, pressure: 1.0)
                        ]
                        listener.injectTestFrame(contacts: contacts, timestamp: Double(taskIndex * 1000 + frameIdx) * 0.001)
                    }
                }
            }
        }

        // Clean completion with zero data race or crash
        listener.stop()
        #expect(!listener.isRunning)
    }

    @Test("Concurrency: Rapid Start / Stop Churn During Concurrent Frame Streaming")
    func testStartStopRaceStress() async {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)

        // Task 1 rapidly toggles startMock / stop
        // Task 2 streams frames concurrently
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for _ in 0..<50 {
                    _ = listener.startMock()
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
                    listener.stop()
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
                }
            }

            group.addTask {
                for i in 0..<200 {
                    let y = Float(0.3 + 0.001 * Double(i))
                    let contacts = [
                        OmniTouchContact(fingerID: 1, state: 4, posX: 0.5, posY: y, velX: 0, velY: 0, pressure: 1.0),
                        OmniTouchContact(fingerID: 2, state: 4, posX: 0.55, posY: y, velX: 0, velY: 0, pressure: 1.0),
                        OmniTouchContact(fingerID: 3, state: 4, posX: 0.60, posY: y, velX: 0, velY: 0, pressure: 1.0)
                    ]
                    listener.injectTestFrame(contacts: contacts, timestamp: Double(i) * 0.005)
                    try? await Task.sleep(nanoseconds: 500_000) // 0.5ms
                }
            }
        }

        listener.stop()
        #expect(!listener.isRunning)
    }

    @Test("ASan & Throughput: 10,000 High-Throughput Touch Frames Burst")
    func testHighThroughputBurstASanCompliance() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        var t = 1.0
        for i in 0..<10_000 {
            t += 0.008
            let offset = Float(i % 500) * 0.0005
            let contacts = [
                makeContact(id: 1, x: 0.20 + offset, y: 0.50),
                makeContact(id: 2, x: 0.25 + offset, y: 0.50),
                makeContact(id: 3, x: 0.30 + offset, y: 0.50)
            ]
            listener.injectTestFrame(contacts: contacts, timestamp: t, frameID: i)
        }

        #expect(listener.isRunning)
    }
}
