import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Milestone 2: Hardware Touch Ingestion Empirical Adversarial Stress Suite")
struct HardwareTouchAdversarialTests {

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
    // MARK: - 1. Rapid Start / Stop Cycles & Concurrency Lifecycle
    // =========================================================================

    @Test("Lifecycle Stress: 500 Rapid C-Bridge Mock Creation & Destruction Cycles")
    func testRapidStartStopCyclesDirectCBridge() {
        let callback: OmniTouchFrameCallback = { _, _, _, _, _ in }
        for _ in 0..<500 {
            guard let listener = OmniBridge_CreateMockTouchListener(callback, nil) else {
                Issue.record("Failed to create mock touch listener")
                return
            }
            #expect(OmniBridge_StartTouchListener(listener))
            #expect(OmniBridge_StopTouchListener(listener))
            OmniBridge_DestroyTouchListener(listener)
        }
    }

    @Test("Lifecycle Stress: 50 Rapid Physical Device Hardware Creation & Destruction Cycles")
    func testRapidHardwareDeviceCreationCycles() {
        let callback: OmniTouchFrameCallback = { _, _, _, _, _ in }
        for _ in 0..<50 {
            // In environments with physical hardware, tests dynamic MultitouchSupport allocation
            // In headless environments, returns nil gracefully
            if let listener = OmniBridge_CreateTouchListener(callback, nil) {
                #expect(OmniBridge_StartTouchListener(listener))
                #expect(OmniBridge_StopTouchListener(listener))
                OmniBridge_DestroyTouchListener(listener)
            }
        }
    }

    @Test("Lifecycle Stress: 200 Sequential Start / Stop Cycles on Single HardwareTouchListener")
    func testSequentialStartStopOnSingleInstance() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)

        for _ in 0..<200 {
            #expect(listener.startMock())
            #expect(listener.isRunning)
            listener.stop()
            #expect(!listener.isRunning)
        }
    }

    @Test("Lifecycle Stress: 200 Deallocations Without Explicit Stop (Deinit Integrity)")
    func testDeinitWithoutExplicitStop() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)

        for _ in 0..<200 {
            let listener = HardwareTouchListener(gestureEngine: gestureEngine)
            #expect(listener.startMock())
            #expect(listener.isRunning)
            // Allow listener to go out of scope and deinit while running
        }
    }

    @Test("Lifecycle Stress: Idempotency Under Multiple Consecutive Starts and Stops")
    func testConsecutiveStartsAndStops() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)

        // Multiple starts
        for _ in 0..<20 {
            #expect(listener.startMock())
            #expect(listener.isRunning)
        }

        // Multiple stops
        for _ in 0..<20 {
            listener.stop()
            #expect(!listener.isRunning)
        }
    }

    @Test("Lifecycle Stress: High-Contention Multi-Threaded Start / Stop / Frame Ingestion Race")
    func testConcurrentStartStopContentionStress() async {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)

        await withTaskGroup(of: Void.self) { group in
            // 4 Tasks churning lifecycle
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<100 {
                        _ = listener.startMock()
                        listener.stop()
                    }
                }
            }

            // 4 Tasks streaming frames
            for taskIdx in 0..<4 {
                group.addTask {
                    for frameIdx in 0..<150 {
                        let y = Float(0.2 + Double(frameIdx % 50) * 0.005)
                        let contacts = [
                            OmniTouchContact(fingerID: 1, state: 4, posX: 0.4, posY: y, velX: 0, velY: 0, pressure: 1.0),
                            OmniTouchContact(fingerID: 2, state: 4, posX: 0.5, posY: y, velX: 0, velY: 0, pressure: 1.0),
                            OmniTouchContact(fingerID: 3, state: 4, posX: 0.6, posY: y, velX: 0, velY: 0, pressure: 1.0)
                        ]
                        listener.injectTestFrame(contacts: contacts, timestamp: Double(taskIdx * 1000 + frameIdx) * 0.001)
                    }
                }
            }
        }

        listener.stop()
        #expect(!listener.isRunning)
    }

    // =========================================================================
    // MARK: - 2. Extreme Inputs: 0, 1, 2, 32, >32, Negative Counts
    // =========================================================================

    @Test("Extreme Inputs: Zero Contacts Ingestion When Idle and When Active")
    func testZeroContactsHandling() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // 1. Zero contacts when idle: must be clean no-op
        listener.injectTestFrame(contacts: [], timestamp: 1.0)
        #expect(gestureEngine.activeMode == .none)

        // 2. Direct call with nil pointer and count = 0
        listener.handleTouchFrame(contacts: nil, count: 0, timestamp: 1.01)
        #expect(gestureEngine.activeMode == .none)

        // 3. Initiate active 3-finger gesture
        let activeFrame = [
            makeContact(id: 1, x: 0.5, y: 0.3),
            makeContact(id: 2, x: 0.55, y: 0.3),
            makeContact(id: 3, x: 0.6, y: 0.3)
        ]
        listener.injectTestFrame(contacts: activeFrame, timestamp: 1.05)

        let moveFrame = [
            makeContact(id: 1, x: 0.5, y: 0.45),
            makeContact(id: 2, x: 0.55, y: 0.45),
            makeContact(id: 3, x: 0.6, y: 0.45)
        ]
        listener.injectTestFrame(contacts: moveFrame, timestamp: 1.10)
        #expect(gestureEngine.activeMode == .verticalOverview)

        // 4. Ingest 0 contacts (liftoff): must end gesture cleanly
        listener.injectTestFrame(contacts: [], timestamp: 1.15)
        #expect(gestureEngine.activeMode == .none)
    }

    @Test("Extreme Inputs: Single Contact Never Triggers Multi-Touch Gesture")
    func testSingleContactNeverTriggersGesture() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // Move 1 contact across the trackpad in 20 steps
        for step in 0..<20 {
            let pos = Float(step) * 0.04
            let contact = [makeContact(id: 1, x: pos, y: pos)]
            listener.injectTestFrame(contacts: contact, timestamp: 1.0 + Double(step) * 0.01)
            #expect(gestureEngine.activeMode == .none)
            #expect(workspaceCoordinator.currentOffset == 0.0)
            #expect(overviewEngine.currentProgress == 0.0)
        }

        // Liftoff
        listener.injectTestFrame(contacts: [], timestamp: 1.25)
        #expect(gestureEngine.activeMode == .none)
    }

    @Test("Extreme Inputs: Two Contacts (Scroll Simulation) Never Triggers Gesture")
    func testTwoContactsNeverTriggersGesture() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        for step in 0..<20 {
            let y = Float(0.2 + Double(step) * 0.03)
            let contacts = [
                makeContact(id: 1, x: 0.4, y: y),
                makeContact(id: 2, x: 0.6, y: y)
            ]
            listener.injectTestFrame(contacts: contacts, timestamp: 1.0 + Double(step) * 0.01)
            #expect(gestureEngine.activeMode == .none)
        }
    }

    @Test("Extreme Inputs: Exactly 32 Contacts (Maximum Buffer Limit)")
    func testExactlyThirtyTwoContacts() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // Generate 32 contacts in a 8x4 grid
        var frame1: [OmniTouchContact] = []
        for i in 0..<32 {
            let col = Float(i % 8)
            let row = Float(i / 8)
            frame1.append(makeContact(id: Int32(i + 1), x: 0.1 + col * 0.1, y: 0.1 + row * 0.1))
        }
        #expect(frame1.count == 32)
        listener.injectTestFrame(contacts: frame1, timestamp: 1.0)

        // Move all 32 contacts upward by +0.10
        var frame2: [OmniTouchContact] = []
        for i in 0..<32 {
            let col = Float(i % 8)
            let row = Float(i / 8)
            frame2.append(makeContact(id: Int32(i + 1), x: 0.1 + col * 0.1, y: 0.2 + row * 0.1))
        }
        listener.injectTestFrame(contacts: frame2, timestamp: 1.05)

        #expect(gestureEngine.activeMode == .verticalOverview)
        #expect(overviewEngine.currentProgress > 0.0)

        // Liftoff
        listener.injectTestFrame(contacts: [], timestamp: 1.10)
        #expect(gestureEngine.activeMode == .none)
    }

    @Test("Extreme Inputs: Greater Than 32 Contacts (Stack Buffer Saturation Guard)")
    func testGreaterThanThirtyTwoContacts() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // 1. Ingest 48 contacts directly into Swift listener
        var frame48: [OmniTouchContact] = []
        for i in 0..<48 {
            frame48.append(makeContact(id: Int32(i + 1), x: 0.5, y: 0.5))
        }
        listener.injectTestFrame(contacts: frame48, timestamp: 1.0)

        // 2. Ingest 64 contacts directly through C bridge injection
        var frame64: [OmniTouchContact] = []
        for i in 0..<64 {
            frame64.append(makeContact(id: Int32(i + 1), x: 0.5, y: 0.5))
        }
        // Test handleTouchFrame with large buffer pointer
        frame64.withUnsafeBufferPointer { buf in
            listener.handleTouchFrame(contacts: buf.baseAddress, count: buf.count, timestamp: 1.05)
        }

        // Test C bridge injection pass-through safety under ASan
        let callback: OmniTouchFrameCallback = { _, contacts, count, _, _ in
            #expect(count == 64, "C bridge testing injection dispatches full frame count to callback without heap/stack violation")
            #expect(contacts != nil)
        }
        if let mock = OmniBridge_CreateMockTouchListener(callback, nil) {
            #expect(OmniBridge_StartTouchListener(mock))
            frame64.withUnsafeBufferPointer { buf in
                OmniBridge_InjectTouchFrameForTesting(mock, buf.baseAddress, Int32(buf.count), 1.0, 1)
            }
            OmniBridge_DestroyTouchListener(mock)
        }
    }

    @Test("Extreme Inputs: Negative Contact Count Guard")
    func testNegativeContactCount() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        let contacts = [makeContact(id: 1, x: 0.5, y: 0.5)]
        contacts.withUnsafeBufferPointer { buf in
            // Negative count in Swift handler
            listener.handleTouchFrame(contacts: buf.baseAddress, count: -5, timestamp: 1.0)

            // Negative count in C bridge
            let callback: OmniTouchFrameCallback = { _, _, _, _, _ in
                Issue.record("Callback must not be invoked for negative count")
            }
            if let mock = OmniBridge_CreateMockTouchListener(callback, nil) {
                #expect(OmniBridge_StartTouchListener(mock))
                OmniBridge_InjectTouchFrameForTesting(mock, buf.baseAddress, -5, 1.0, 1)
                OmniBridge_DestroyTouchListener(mock)
            }
        }

        #expect(gestureEngine.activeMode == .none)
    }

    // =========================================================================
    // MARK: - 3. Invalid Contact States
    // =========================================================================

    @Test("Invalid States: Non-Tracking States (Hover, BreakTouch, OutOfRange, Negative, Out-of-Enum)")
    func testInvalidContactStates() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        let invalidStates: [Int32] = [
            0,   // kOmniTouchStateNotTracking
            1,   // kOmniTouchStateStartInRange
            2,   // kOmniTouchStateHoverInRange
            5,   // kOmniTouchStateBreakTouch
            6,   // kOmniTouchStateLingerInRange
            7,   // kOmniTouchStateOutOfRange
            -1,  // Negative state
            -99, // Highly negative state
            8,   // Out of enum upper bound
            999, // Arbitrary invalid state
            Int32.max
        ]

        for state in invalidStates {
            // Frame with 4 contacts of this invalid state
            let frame = [
                makeContact(id: 1, state: state, x: 0.3, y: 0.3),
                makeContact(id: 2, state: state, x: 0.4, y: 0.3),
                makeContact(id: 3, state: state, x: 0.5, y: 0.3),
                makeContact(id: 4, state: state, x: 0.6, y: 0.3)
            ]
            listener.injectTestFrame(contacts: frame, timestamp: 1.0)
            #expect(gestureEngine.activeMode == .none, "State \(state) must not be treated as active contact")
        }

        // Mixed frame: 2 valid active contacts (states 3, 4) + 5 invalid contacts
        let mixedFrame = [
            makeContact(id: 1, state: 3, x: 0.3, y: 0.3), // MakeTouch (active)
            makeContact(id: 2, state: 4, x: 0.4, y: 0.3), // Touching (active)
            makeContact(id: 3, state: 2, x: 0.5, y: 0.3), // Hover
            makeContact(id: 4, state: 5, x: 0.6, y: 0.3), // BreakTouch
            makeContact(id: 5, state: -1, x: 0.7, y: 0.3),
            makeContact(id: 6, state: 999, x: 0.8, y: 0.3),
            makeContact(id: 7, state: 0, x: 0.9, y: 0.3)
        ]
        listener.injectTestFrame(contacts: mixedFrame, timestamp: 1.05)
        #expect(gestureEngine.activeMode == .none, "Only 2 active contacts -> must not meet 3-finger threshold")
    }

    // =========================================================================
    // MARK: - 4. Pathological Coordinates: NaN, Infinity, Zero/Negative dt
    // =========================================================================

    @Test("Pathological Coordinates: NaN Position and Velocity Values")
    func testNaNCoordinatesHandling() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        // Ingest frame with NaN posX/posY
        let nanFrame = [
            makeContact(id: 1, x: Float.nan, y: Float.nan, vx: Float.nan, vy: Float.nan),
            makeContact(id: 2, x: Float.nan, y: Float.nan, vx: Float.nan, vy: Float.nan),
            makeContact(id: 3, x: Float.nan, y: Float.nan, vx: Float.nan, vy: Float.nan)
        ]
        // Must not trap, crash, or abort
        listener.injectTestFrame(contacts: nanFrame, timestamp: 1.0)

        // Liftoff
        listener.injectTestFrame(contacts: [], timestamp: 1.05)
        #expect(gestureEngine.activeMode == .none)
    }

    @Test("Pathological Coordinates: Infinity Position and Velocity Values")
    func testInfinityCoordinatesHandling() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        let infFrame = [
            makeContact(id: 1, x: Float.infinity, y: -Float.infinity, vx: Float.infinity, vy: -Float.infinity),
            makeContact(id: 2, x: Float.infinity, y: -Float.infinity, vx: Float.infinity, vy: -Float.infinity),
            makeContact(id: 3, x: Float.infinity, y: -Float.infinity, vx: Float.infinity, vy: -Float.infinity)
        ]
        listener.injectTestFrame(contacts: infFrame, timestamp: 1.0)

        listener.injectTestFrame(contacts: [], timestamp: 1.05)
        #expect(gestureEngine.activeMode == .none)
    }

    @Test("Pathological Timing: Zero and Negative dt (Identical or Reversed Timestamps)")
    func testZeroAndNegativeDeltaTiming() {
        let overviewEngine = OverviewLayoutEngine()
        let workspaceCoordinator = WorkspaceSwipeCoordinator()
        let gestureEngine = MultiTouchGestureEngine(overviewEngine: overviewEngine, workspaceCoordinator: workspaceCoordinator)
        let listener = HardwareTouchListener(gestureEngine: gestureEngine)
        listener.startMock()
        defer { listener.stop() }

        let contacts = [
            makeContact(id: 1, x: 0.5, y: 0.3),
            makeContact(id: 2, x: 0.55, y: 0.3),
            makeContact(id: 3, x: 0.6, y: 0.3)
        ]
        listener.injectTestFrame(contacts: contacts, timestamp: 1.0)

        // Same timestamp dt = 0.0
        let moveContacts = [
            makeContact(id: 1, x: 0.5, y: 0.45),
            makeContact(id: 2, x: 0.55, y: 0.45),
            makeContact(id: 3, x: 0.6, y: 0.45)
        ]
        listener.injectTestFrame(contacts: moveContacts, timestamp: 1.0) // dt = 0

        // Negative timestamp dt < 0
        listener.injectTestFrame(contacts: moveContacts, timestamp: 0.5) // reversed time

        listener.injectTestFrame(contacts: [], timestamp: 1.1)
        #expect(gestureEngine.activeMode == .none)
    }
}
