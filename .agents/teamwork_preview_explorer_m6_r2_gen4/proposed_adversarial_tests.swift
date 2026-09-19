import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

extension IPCSocketProtocolAdversarialTests {

    @Test("Adversarial: Negative targetID in params does not crash server and returns -32602")
    func testNegativeTargetIDInParamsReturns32602Direct() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let req = "{\"jsonrpc\":\"2.0\",\"id\":99,\"method\":\"focus\",\"params\":{\"targetID\":-1}}"
        let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
        #expect(resp.contains("\"code\":-32602"), "Negative targetID must return code -32602")
        #expect(resp.contains("\"jsonrpc\":\"2.0\""))
        #expect(resp.contains("\"error\""))
    }

    @Test("Adversarial: Out-of-range tab indices return -32602 Invalid params")
    func testOutOfRangeTabIndexReturns32602Direct() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let reqNeg = "{\"jsonrpc\":\"2.0\",\"id\":101,\"method\":\"select_tab\",\"params\":{\"index\":-5}}"
        let respNeg = try IPCSocketClient.send(command: reqNeg, socketPath: sockPath)
        #expect(respNeg.contains("\"code\":-32602"), "Negative tab index must return -32602")

        let reqHuge = "{\"jsonrpc\":\"2.0\",\"id\":102,\"method\":\"select_tab\",\"params\":{\"index\":99999}}"
        let respHuge = try IPCSocketClient.send(command: reqHuge, socketPath: sockPath)
        #expect(respHuge.contains("\"code\":-32602"), "Non-existent tab index must return -32602")
    }

    @Test("Adversarial: Non-existent window ID for swap returns -32602")
    func testNonExistentWindowIDForSwapReturns32602Direct() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let req = "{\"jsonrpc\":\"2.0\",\"id\":103,\"method\":\"swap\",\"params\":{\"targetID\":99999}}"
        let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
        #expect(resp.contains("\"code\":-32602"), "Non-existent targetID for swap must return -32602")
        #expect(resp.contains("Window 99999 not found"))
    }

    @Test("Protocol: get_state wraps structured payload inside result member for JSON-RPC 2.0")
    func testGetStateWrapsResultMemberDirect() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let req = "{\"jsonrpc\":\"2.0\",\"id\":\"state-probe-1\",\"method\":\"get_state\"}"
        let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
        #expect(resp.contains("\"result\":{"), "get_state response must envelop payload in result member")
        #expect(resp.contains("\"id\":\"state-probe-1\""))
        #expect(resp.contains("\"jsonrpc\":\"2.0\""))

        guard let data = resp.data(using: .utf8) else {
            Issue.record("Response is not valid UTF-8")
            return
        }
        let decoded = try JSONDecoder().decode(SystemStateResponse.self, from: data)
        #expect(decoded.status == "ok")
        #expect(decoded.managedCount == 3)
    }
}
