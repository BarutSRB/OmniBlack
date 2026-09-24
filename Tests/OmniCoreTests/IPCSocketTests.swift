import XCTest
import CoreGraphics
@testable import OmniCore

final class IPCSocketTests: XCTestCase {

    func testSocketServerCommandProcessing() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 201, owningPID: 2000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "TermA")
        let w2 = WindowInfo(id: 202, owningPID: 2001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "TermB")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)

        let server = IPCSocketServer(socketPath: "/tmp/omniblack_test_unused.sock", windowManager: wm)

        // Test ping
        let pingResp = server.processRequestString("ping")
        XCTAssertTrue(pingResp.contains("\"status\":\"ok\""))
        XCTAssertTrue(pingResp.contains("\"message\":\"pong\""))

        // Test JSON request
        let jsonPing = server.processRequestString("{\"command\":\"ping\"}")
        XCTAssertTrue(jsonPing.contains("\"message\":\"pong\""))

        // Test focus command
        let focusResp = server.processRequestString("focus left")
        XCTAssertTrue(focusResp.contains("\"status\":"))

        // Test swap command
        let swapResp = server.processRequestString("swap right")
        XCTAssertTrue(swapResp.contains("\"status\":"))

        // Test group-tab command
        let groupResp = server.processRequestString("group-tab right")
        XCTAssertTrue(groupResp.contains("\"status\":"))

        // Test cycle-tab command
        let cycleResp = server.processRequestString("cycle-tab next")
        XCTAssertTrue(cycleResp.contains("\"status\":"))

        // Test get-state command
        let stateResp = server.processRequestString("get-state")
        XCTAssertTrue(stateResp.contains("\"status\":\"ok\""))
        XCTAssertTrue(stateResp.contains("\"windows\":"))
        XCTAssertTrue(stateResp.contains("TermA") || stateResp.contains("TermB"))

        // Test toggle fullscreen
        let fullResp = server.processRequestString("toggle-fullscreen")
        XCTAssertTrue(fullResp.contains("\"isFullscreen\":true"))

        // Test toggle floating
        let floatResp = server.processRequestString("toggle-floating")
        XCTAssertTrue(floatResp.contains("\"isFloating\":true"))

        // Test unknown command returns error
        let unknownResp = server.processRequestString("unknown-foo-bar")
        XCTAssertTrue(unknownResp.contains("\"status\":\"error\""))
    }

    func testSocketServerEndToEndCommunication() throws {
        let socketPath = "/tmp/ob_\(UInt32.random(in: 1000...999999)).sock"

        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 301, owningPID: 3000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Browser")
        wm.handleWindowCreated(window: w1)

        let server = IPCSocketServer(socketPath: socketPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Send ping over UNIX domain socket
        let response1 = try IPCSocketClient.send(command: "ping", socketPath: socketPath)
        XCTAssertTrue(response1.contains("\"message\":\"pong\""))

        // Send get-state over UNIX domain socket
        let response2 = try IPCSocketClient.send(command: "get-state", socketPath: socketPath)
        XCTAssertTrue(response2.contains("\"status\":\"ok\""))
        XCTAssertTrue(response2.contains("Browser"))

        // Send fullscreen toggle over UNIX domain socket
        let response3 = try IPCSocketClient.send(command: "{\"command\":\"toggle_fullscreen\"}", socketPath: socketPath)
        XCTAssertTrue(response3.contains("\"isFullscreen\":true"))
    }

    func testSetAnimationsRequestTokenParsing() {
        let server = IPCSocketServer(socketPath: "/tmp/ob_unused.sock")

        final class CapturedState: @unchecked Sendable {
            private let lock = NSLock()
            var enabled: Bool?
            var windowMove: String?
            var overview: String?

            func record(e: Bool?, wm: String?, ov: String?) {
                lock.lock()
                defer { lock.unlock() }
                enabled = e
                windowMove = wm
                overview = ov
            }

            func snapshot() -> (Bool?, String?, String?) {
                lock.lock()
                defer { lock.unlock() }
                return (enabled, windowMove, overview)
            }
        }

        let captured = CapturedState()
        server.onAnimationsUpdate = { e, wm, ov, _, _, _ in
            captured.record(e: e, wm: wm, ov: ov)
        }

        // Test 1: plain CLI tokens "set_animations enabled false"
        let r1 = server.processRequestString("set_animations enabled false")
        XCTAssertTrue(r1.contains("\"status\":\"ok\""))
        XCTAssertEqual(captured.snapshot().0, false)

        // Test 2: flag style "--enable --window-move hyprlandSnappy"
        let r2 = server.processRequestString("set_animations --enable --window-move hyprlandSnappy --overview missionControl")
        XCTAssertTrue(r2.contains("\"status\":\"ok\""))
        let snap2 = captured.snapshot()
        XCTAssertEqual(snap2.0, true)
        XCTAssertEqual(snap2.1, "hyprlandSnappy")
        XCTAssertEqual(snap2.2, "missionControl")

        // Test 3: hyphenated alias "set-animations"
        let r3 = server.processRequestString("set-animations disable")
        XCTAssertTrue(r3.contains("\"status\":\"ok\""))
        XCTAssertEqual(captured.snapshot().0, false)

        // Test 4: JSON-RPC with params dictionary
        let jsonReq = """
        {
          "jsonrpc": "2.0",
          "id": 99,
          "method": "set_animations",
          "params": {
            "enabled": true,
            "window_move": "hyprlandEasy"
          }
        }
        """
        let r4 = server.processRequestString(jsonReq)
        XCTAssertTrue(r4.contains("\"status\":\"ok\""))
        let snap4 = captured.snapshot()
        XCTAssertEqual(snap4.0, true)
        XCTAssertEqual(snap4.1, "hyprlandEasy")
    }

    func testSetAnimationsMissingParamsReturnsError() {
        let server = IPCSocketServer(socketPath: "/tmp/ob_unused.sock")
        let r = server.processRequestString("set_animations")
        XCTAssertTrue(r.contains("\"status\":\"error\""))
        XCTAssertTrue(r.contains("-32602"))
    }

    func testGetStateAnimationFieldsSchemaAndFidelity() throws {
        let sockPath = "/tmp/ob_state_\(UInt32.random(in: 1000...999999)).sock"
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        server.animationsEnabledProvider = { true }
        server.motionPolicySettingsProvider = {
            MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        }
        server.compositorStateProvider = {
            CompositorStatePayload(
                isRunning: true,
                isIdle: true,
                idleDurationMs: 250.0,
                activeSpringsCount: 0
            )
        }
        server.borderLiveStateProvider = {
            BorderLiveStatePayload(
                active: true,
                targetWID: 101,
                order: "below",
                rimColor: "#33D17A",
                width: 2.5,
                enabled: true,
                color: "#33D17A",
                radius: 10.0,
                followSystemAXBorders: false
            )
        }

        try server.start()
        defer { server.stop() }

        let stateJSON = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        guard let data = stateJSON.data(using: .utf8) else {
            XCTFail("get_state returned invalid UTF-8")
            return
        }

        let state = try JSONDecoder().decode(SystemStateResponse.self, from: data)

        // 1. Root animation switch
        XCTAssertTrue(state.animationsEnabled)

        // 2. Motion policy state verification
        XCTAssertFalse(state.motionPolicyState.reduceMotion)
        XCTAssertTrue(state.motionPolicyState.isUniversalOwner)
        XCTAssertFalse(state.motionPolicyState.noAnimationsFlag)
        XCTAssertTrue(state.motionPolicyState.effectiveEnabled)

        // 3. Compositor telemetry verification
        XCTAssertTrue(state.compositor.isRunning)
        XCTAssertTrue(state.compositor.isIdle)
        XCTAssertEqual(state.compositor.idleDurationMs, 250.0)
        XCTAssertEqual(state.compositor.activeSpringsCount, 0)

        // 4. Border live tracking verification
        XCTAssertTrue(state.border.active)
        XCTAssertEqual(state.border.targetWID, 101)
        XCTAssertEqual(state.border.order, "below")
        XCTAssertEqual(state.border.rimColor, "#33D17A")
        XCTAssertEqual(state.border.width, 2.5)

        // 5. Backward compatibility assertions
        XCTAssertEqual(state.border.color, "#33D17A")
        XCTAssertTrue(state.border.enabled)
    }

    func testSetAnimationsDynamicMutationRoundtrip() throws {
        let sockPath = "/tmp/ob_mut_\(UInt32.random(in: 1000...999999)).sock"
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        final class LiveDaemonState: @unchecked Sendable {
            private let lock = NSLock()
            private var _animationsEnabled = true
            private var _windowMove = "hyprlandSnappy"

            var animationsEnabled: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _animationsEnabled }
                set { lock.lock(); defer { lock.unlock() }; _animationsEnabled = newValue }
            }
            var windowMove: String {
                get { lock.lock(); defer { lock.unlock() }; return _windowMove }
                set { lock.lock(); defer { lock.unlock() }; _windowMove = newValue }
            }
        }

        let daemonState = LiveDaemonState()
        server.animationsEnabledProvider = { daemonState.animationsEnabled }
        server.motionPolicySettingsProvider = {
            MotionPolicy.Settings(
                configEnabled: daemonState.animationsEnabled,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        }
        server.onAnimationsUpdate = { e, wm, _, _, _, _ in
            if let e = e { daemonState.animationsEnabled = e }
            if let wm = wm { daemonState.windowMove = wm }
        }

        try server.start()
        defer { server.stop() }

        // Initial state: animations enabled
        let r1 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s1 = try JSONDecoder().decode(SystemStateResponse.self, from: r1.data(using: .utf8)!)
        XCTAssertTrue(s1.animationsEnabled)
        XCTAssertTrue(s1.motionPolicyState.effectiveEnabled)

        // Step 1: Send set_animations enabled false
        let rDisable = try IPCSocketClient.send(command: "set_animations enabled false", socketPath: sockPath)
        XCTAssertTrue(rDisable.contains("\"status\":\"ok\""))
        XCTAssertFalse(daemonState.animationsEnabled)

        // Step 2: Query get_state; verify immediate mutation
        let r2 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s2 = try JSONDecoder().decode(SystemStateResponse.self, from: r2.data(using: .utf8)!)
        XCTAssertFalse(s2.animationsEnabled)
        XCTAssertFalse(s2.motionPolicyState.effectiveEnabled)

        // Step 3: Re-enable with curve preset
        let rEnable = try IPCSocketClient.send(command: "set_animations --enable --window-move hyprlandEasy", socketPath: sockPath)
        XCTAssertTrue(rEnable.contains("\"status\":\"ok\""))
        XCTAssertTrue(daemonState.animationsEnabled)
        XCTAssertEqual(daemonState.windowMove, "hyprlandEasy")

        // Step 4: Query get_state; verify restored
        let r3 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s3 = try JSONDecoder().decode(SystemStateResponse.self, from: r3.data(using: .utf8)!)
        XCTAssertTrue(s3.animationsEnabled)
        XCTAssertTrue(s3.motionPolicyState.effectiveEnabled)
    }
}
