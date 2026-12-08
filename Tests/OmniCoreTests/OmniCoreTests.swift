import Testing
import CoreGraphics
import Foundation
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Physics & Architecture Tests")
struct OmniCoreTests {

    @Test("HyprlandPhysicsEngine Snappy Spring Settles on Target")
    func testPhysicsSpringConvergence() {
        let engine = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let initial = CGRect(x: 100, y: 100, width: 800, height: 600)
        let target = CGRect(x: 300, y: 200, width: 1200, height: 800)

        engine.animateWindow(wid: 101, from: initial, to: target)
        #expect(engine.hasActiveAnimations == true)

        // Advance 120Hz frames (dt = 0.00833s) up to 2 seconds
        let dt = 1.0 / 120.0
        var finalRect: CGRect = initial
        for _ in 0..<240 {
            let updated = engine.step(dt: dt)
            if let r = updated[101] {
                finalRect = r
            }
        }

        #expect(engine.hasActiveAnimations == false)
        #expect(abs(finalRect.origin.x - target.origin.x) < 0.5)
        #expect(abs(finalRect.origin.y - target.origin.y) < 0.5)
        #expect(abs(finalRect.size.width - target.size.width) < 0.5)
        #expect(abs(finalRect.size.height - target.size.height) < 0.5)
    }

    @Test("HyprlandPhysicsEngine Preserves Velocity on Retargeting (C1 Continuity)")
    func testPhysicsC1Continuity() {
        let engine = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let initial = CGRect(x: 0, y: 0, width: 500, height: 500)
        let target1 = CGRect(x: 1000, y: 0, width: 500, height: 500)
        let target2 = CGRect(x: 500, y: 500, width: 500, height: 500)

        engine.animateWindow(wid: 202, from: initial, to: target1)

        // Step a few frames to build up velocity
        for _ in 0..<10 {
            _ = engine.step(dt: 1.0 / 120.0)
        }

        // Retarget mid-flight
        let currentBeforeRetarget = engine.step(dt: 1.0 / 120.0)[202] ?? initial
        engine.animateWindow(wid: 202, from: currentBeforeRetarget, to: target2)

        // Check that next frame position changes smoothly without huge jump
        let nextFrame = engine.step(dt: 1.0 / 120.0)[202] ?? currentBeforeRetarget
        let jump = hypot(nextFrame.origin.x - currentBeforeRetarget.origin.x,
                         nextFrame.origin.y - currentBeforeRetarget.origin.y)
        #expect(jump < 150.0) // Continuity maintained
    }

    @Test("MissionControl Spring Physics Analytical Step")
    func testMissionControlSpring() {
        let spring = MissionControlSpring(
            response: MissionControlConstants.exposeSpringResponse,
            dampingRatio: MissionControlConstants.exposeSpringDampingRatio,
            initialVelocity: 0.0,
            startValue: 0.0,
            targetValue: 1.0,
            mass: MissionControlConstants.springMass
        )

        let stateAtZero = spring.evaluate(at: 0)
        #expect(abs(stateAtZero.position - 0.0) < 1e-6)
        #expect(abs(stateAtZero.velocity - 0.0) < 1e-6)

        // After 1 second (4x time constant), critically damped spring should have reached target (1.0)
        let posAt1s = spring.evaluatePosition(at: 1.0)
        #expect(abs(posAt1s - 1.0) < 0.001)
    }

    @Test("WindowServerConnection Validity")
    func testWindowServerConnection() {
        let conn = WindowServerConnection.current
        #expect(conn.connectionID > 0)
        #expect(conn.isActive == true)
        #expect(OmniBridge_IsSkyLightLoaded() == true)
    }

    @Test("Hardware Border Layer Runtime Check")
    func testHardwareBorderLayerRuntime() {
        let available = omniwm_layer_border_available()
        #expect(available == true)
    }

    @Test("SpaceManager Parses Custom Spaces Dict with Full Bounds and Convenience Properties")
    func testSpaceManagerParser() throws {
        let mockDict: [[String: Any]] = [
            [
                "Display Identifier": "MainDisplay-UUID-1234",
                "Current Space": ["id64": 1],
                "Spaces": [
                    ["id64": 1, "type": 0, "ManagedSpaceID": 1],
                    ["id64": 2, "type": 0, "ManagedSpaceID": 2]
                ],
                "id": 1,
                "bounds": ["X": 0, "Y": 0, "Width": 1920, "Height": 1080]
            ]
        ]

        let displays = try SpaceManager.parseDisplaySpaces(mockDict)
        #expect(displays.count == 1)
        #expect(displays[0].uuid == "MainDisplay-UUID-1234")
        #expect(displays[0].uuidString == "MainDisplay-UUID-1234")
        #expect(displays[0].displayIdentifier == "MainDisplay-UUID-1234")
        #expect(displays[0].currentSpaceID == 1)
        #expect(displays[0].activeSpaceID == 1)
        #expect(displays[0].spaces.count == 2)
        #expect(displays[0].spaceIDs == [1, 2])
        #expect(displays[0].spaceCount == 2)
        #expect(displays[0].bounds == CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(displays[0].frame == CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test("SpaceManager Queries Live WindowServer Displays")
    func testSpaceManagerLiveQueries() throws {
        let sm = SpaceManager()
        let activeSID = sm.getActiveSpaceID()
        #expect(activeSID > 0)

        let displays = try sm.getDisplaySpaces()
        #expect(!displays.isEmpty)
        for disp in displays {
            #expect(!disp.uuid.isEmpty)
            #expect(disp.bounds.width > 0)
            #expect(disp.bounds.height > 0)
            #expect(!disp.spaces.isEmpty)
        }
    }

    @Test("Mach IPC Demux for GetRectAndOrientation (96519) Matches Real Dock Layout")
    func testMachDemuxGetRectAndOrientation() {
        var req = mach_msg_header_t()
        req.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
        req.msgh_remote_port = 12345
        req.msgh_local_port = 0
        req.msgh_id = 96519 // DOCK_MSG_GET_RECT_AND_ORIENTATION

        var rep = OmniMIGGetRectReply()
        let handled = withUnsafePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    UnsafeMutablePointer(mutating: reqPtr),
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96619)
        #expect(rep.head.msgh_size == 76) // Exactly 0x4c matching Dock.app disassembly
        #expect(rep.head.msgh_remote_port == 12345)
        #expect(rep.retCode == KERN_SUCCESS)
        #expect(rep.orientation == 1) // bottom
        #expect(rep.pinning == 2)     // middle
        #expect(rep.rect.origin.x == 0)
        #expect(rep.rect.origin.y == 0)
        #expect(rep.rect.size.width == 0)
        #expect(rep.rect.size.height == 0)
    }

    @Test("Mach IPC Demux for Generic Dock Routine and Bad Msg ID")
    func testMachDemuxGenericAndBadID() {
        var req = mach_msg_header_t()
        req.msgh_bits = OmniBridge_MachMsghBits(mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND), mach_msg_type_name_t(MACH_MSG_TYPE_MAKE_SEND_ONCE))
        req.msgh_size = mach_msg_size_t(MemoryLayout<mach_msg_header_t>.size)
        req.msgh_remote_port = 54321
        req.msgh_id = 96501 // BounceAppTile

        var rep = OmniMIGSimpleReply()
        let handled = withUnsafePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    UnsafeMutablePointer(mutating: reqPtr),
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }

        #expect(handled == 1)
        #expect(rep.head.msgh_id == 96601)
        #expect(rep.head.msgh_size == 36)
        #expect(rep.retCode == KERN_SUCCESS)

        // Test bad ID
        req.msgh_id = 99999
        let handledBad = withUnsafePointer(to: &req) { reqPtr in
            withUnsafeMutablePointer(to: &rep) { repPtr in
                OmniBridge_DockMachDemux(
                    UnsafeMutablePointer(mutating: reqPtr),
                    repPtr.withMemoryRebound(to: mach_msg_header_t.self, capacity: 1) { $0 }
                )
            }
        }
        #expect(handledBad == 1)
        #expect(rep.retCode == MIG_BAD_ID)
    }

    @Test("HyprlandPhysicsEngine Preserves Width and Height Velocities on Mid-flight Retargeting")
    func testPhysicsPreservesSizeVelocity() {
        let engine = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let initial = CGRect(x: 0, y: 0, width: 200, height: 200)
        let target1 = CGRect(x: 100, y: 100, width: 800, height: 800)
        let target2 = CGRect(x: 200, y: 200, width: 400, height: 400)

        engine.animateWindow(wid: 303, from: initial, to: target1)

        // Step a few frames so width/height develop significant velocity
        for _ in 0..<8 {
            _ = engine.step(dt: 1.0 / 120.0)
        }

        let midRect = engine.step(dt: 1.0 / 120.0)[303] ?? initial
        engine.animateWindow(wid: 303, from: midRect, to: target2)

        let nextRect = engine.step(dt: 1.0 / 120.0)[303] ?? midRect
        let widthDelta = abs(nextRect.size.width - midRect.size.width)
        let heightDelta = abs(nextRect.size.height - midRect.size.height)
        // With velocity preserved, size continues moving smoothly with non-zero delta
        #expect(widthDelta > 0.1)
        #expect(heightDelta > 0.1)
    }

    @Test("SIPStatus and WindowServerAuthenticator Live Verification")
    func testSIPStatusAndAuth() {
        let conn = WindowServerConnection.current
        let status = SIPStatus.current(connection: conn)
        #expect(status.connectionID > 0)
        #expect(status.isConnectionActive == true)
        #expect(status.mode == "universal-owner" || status.mode == "accessibility-hybrid")

        let auth = WindowServerAuthenticator(connection: conn)
        let liveStatus = auth.getAuthStatus()
        #expect(liveStatus.connectionID > 0)
        #expect(liveStatus.isConnectionActive == true)
        #expect(liveStatus.universalOwnerStatus == .claimed || liveStatus.universalOwnerStatus == .unentitled)
    }

    @Test("WindowTransaction withTransaction Context Batching")
    func testWindowTransaction() throws {
        let conn = WindowServerConnection.current
        try conn.withTransaction(synchronous: false) { ctx in
            ctx.setTransform(wid: 1, transform: .identity)
            ctx.setAlpha(wid: 1, alpha: 0.95)
            ctx.order(wid: 1, mode: .orderIn)
        }
    }
}
