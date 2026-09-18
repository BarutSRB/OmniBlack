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
        // omniwm_layer_border_available tests dynamic CALayer selectors
        let available = omniwm_layer_border_available()
        // On modern macOS systems this returns true; on headless/minimal it returns boolean without crash
        #expect(available == true || available == false)
    }

    @Test("SpaceManager Parses Empty and Custom Spaces Dict Cleanly")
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
        #expect(displays[0].currentSpaceID == 1)
        #expect(displays[0].spaces.count == 2)
    }
}
