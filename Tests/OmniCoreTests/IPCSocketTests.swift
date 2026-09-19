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
}
