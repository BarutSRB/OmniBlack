import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone M6 Challenger 1: JSON-RPC 2.0 Protocol & Error Code Adversarial Suite", .serialized)
struct IPCSocketProtocolAdversarialTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_proto_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Editor")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Terminal")
        let w3 = WindowInfo(id: 103, owningPID: 1002, level: 0, bounds: CGRect(x: 100, y: 100, width: 400, height: 300), title: "Browser")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowFocused(windowID: 101)
        return wm
    }

    // MARK: - 1. Malformed JSON & Fuzzing Payloads

    @Test("Adversarial: Malformed JSON strings return structured -32700 Parse error without crashing")
    func testMalformedJSONParsingErrors() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let malformedInputs = [
            "{ \"command\":",                                   // Unclosed brace
            "{\"jsonrpc\": \"2.0\", \"method\": }",             // Truncated value
            "{ key_without_quotes: 123 }",                      // Unquoted key
            "{ \"jsonrpc\": \"2.0\", \"method\": \"ping\",",    // Unfinished dictionary
            "{\"method\": \"ping\"\0}",                         // Null byte inside string
            "{\"jsonrpc\":\"2.0\", \"params\": [1, 2, 3}",      // Unclosed array
            "{{{{}}}}",                                         // Nested empty braces
            "{\"jsonrpc\":\"2.0\",\"method\":\"ping\"} garbage", // Trailing garbage
        ]

        for input in malformedInputs {
            let resp = try IPCSocketClient.send(command: input, socketPath: sockPath, timeoutSeconds: 3.0)
            #expect(!resp.isEmpty, "Server should return response for input: \(input)")
            #expect(resp.contains("\"code\":-32700"), "Input should produce -32700 parse error: \(input)")
            #expect(resp.contains("\"jsonrpc\":\"2.0\""))
        }
    }

    @Test("Adversarial: Non-object JSON roots (arrays, primitives) return structured error without crashing")
    func testNonObjectJSONRoots() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let nonObjectInputs = [
            "[1, 2, 3]",
            "[\"ping\", \"focus\"]",
            "[{\"jsonrpc\":\"2.0\",\"method\":\"ping\"}]", // Batch not supported at root
        ]

        for input in nonObjectInputs {
            let resp = try IPCSocketClient.send(command: input, socketPath: sockPath, timeoutSeconds: 3.0)
            #expect(!resp.isEmpty)
            // Either Parse error (-32700), Invalid Request (-32600), or Method not found (-32601)
            #expect(resp.contains("\"code\":-32700") || resp.contains("\"code\":-32600") || resp.contains("\"code\":-32601"))
        }
    }

    @Test("Adversarial: Unicode edge cases and RTL overrides handled cleanly")
    func testUnicodeAndGarbageStrings() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let unicodeInputs = [
            "{\"jsonrpc\":\"2.0\",\"method\":\"\u{202E}gnip\u{202C}\",\"id\":\"rtl-test\"}", // RTL override
            "{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"params\":{\"note\":\"🚀🔥💻✨\"},\"id\":100}", // Emoji in params
            "{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"params\":{\"text\":\"こんにちは世界\"},\"id\":\"jp-1\"}", // Japanese UTF-8
            "{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"params\":{\"nulls\":\"foo\\u0000bar\"},\"id\":101}", // Escaped null byte
        ]

        for input in unicodeInputs {
            let resp = try IPCSocketClient.send(command: input, socketPath: sockPath, timeoutSeconds: 3.0)
            #expect(!resp.isEmpty)
            #expect(resp.contains("\"jsonrpc\":\"2.0\""))
        }
    }

    // MARK: - 2. Incomplete & Variant JSON-RPC Payloads

    @Test("Adversarial: Incomplete JSON-RPC payloads return appropriate status and preserve IDs")
    func testIncompleteJSONRPCPayloads() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // A. Missing jsonrpc version field: dual-mode server accepts and responds with jsonrpc: 2.0
        let reqNoRpc = "{\"id\":10,\"method\":\"ping\"}"
        let respNoRpc = try IPCSocketClient.send(command: reqNoRpc, socketPath: sockPath)
        #expect(respNoRpc.contains("\"jsonrpc\":\"2.0\""))
        #expect(respNoRpc.contains("\"id\":10"))
        #expect(respNoRpc.contains("\"pong\""))

        // B. Missing method and command field: returns method not found (-32601) or invalid request (-32600)
        let reqNoMethod = "{\"jsonrpc\":\"2.0\",\"id\":20}"
        let respNoMethod = try IPCSocketClient.send(command: reqNoMethod, socketPath: sockPath)
        #expect(respNoMethod.contains("\"id\":20"))
        #expect(respNoMethod.contains("\"code\":-32601") || respNoMethod.contains("\"code\":-32600"))

        // C. Missing id (notification style): server responds without crashing
        let reqNoId = "{\"jsonrpc\":\"2.0\",\"method\":\"ping\"}"
        let respNoId = try IPCSocketClient.send(command: reqNoId, socketPath: sockPath)
        #expect(respNoId.contains("\"jsonrpc\":\"2.0\""))
        #expect(respNoId.contains("\"pong\""))

        // D. String ID preservation
        let reqStrId = "{\"jsonrpc\":\"2.0\",\"id\":\"req-uuid-98765\",\"method\":\"ping\"}"
        let respStrId = try IPCSocketClient.send(command: reqStrId, socketPath: sockPath)
        #expect(respStrId.contains("\"id\":\"req-uuid-98765\""))

        // E. Integer ID preservation
        let reqIntId = "{\"jsonrpc\":\"2.0\",\"id\":777777,\"method\":\"ping\"}"
        let respIntId = try IPCSocketClient.send(command: reqIntId, socketPath: sockPath)
        #expect(respIntId.contains("\"id\":777777"))

        // F. Negative integer ID preservation
        let reqNegId = "{\"jsonrpc\":\"2.0\",\"id\":-42,\"method\":\"ping\"}"
        let respNegId = try IPCSocketClient.send(command: reqNegId, socketPath: sockPath)
        #expect(respNegId.contains("\"id\":-42"))

        // G. Null ID
        let reqNullId = "{\"jsonrpc\":\"2.0\",\"id\":null,\"method\":\"ping\"}"
        let respNullId = try IPCSocketClient.send(command: reqNullId, socketPath: sockPath)
        #expect(respNullId.contains("\"jsonrpc\":\"2.0\""))
    }

    // MARK: - 3. Unknown Methods and -32601

    @Test("Adversarial: Unknown methods consistently return -32601 code")
    func testUnknownMethodsReturn32601() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let unknownMethods = [
            "nonexistent_method",
            "system.shutdown",
            "kernel_panic",
            "DROP TABLE windows;",
            "__internal_debug__",
            "EXEC_SHELL",
        ]

        for method in unknownMethods {
            let req = "{\"jsonrpc\":\"2.0\",\"id\":\"probe-1\",\"method\":\"\(method)\"}"
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath, timeoutSeconds: 3.0)
            #expect(resp.contains("\"code\":-32601"), "Unknown method '\(method)' must return code -32601")
            #expect(resp.contains("\"id\":\"probe-1\""))
        }
    }

    // MARK: - 4. Invalid Parameters & -32602 Probes

    @Test("Adversarial: Invalid direction strings return -32602 across focus, swap, and move")
    func testInvalidDirectionStringsReturn32602() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let invalidDirs = ["diagonal", "northeast", "sideways", "123", "", "none"]

        for dir in invalidDirs {
            // focus
            let rFocus = try IPCSocketClient.send(
                command: "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"focus\",\"params\":{\"direction\":\"\(dir)\"}}",
                socketPath: sockPath
            )
            #expect(rFocus.contains("\"code\":-32602"), "Invalid direction '\(dir)' in focus must return -32602")

            // swap
            let rSwap = try IPCSocketClient.send(
                command: "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"swap\",\"params\":{\"direction\":\"\(dir)\"}}",
                socketPath: sockPath
            )
            #expect(rSwap.contains("\"code\":-32602"), "Invalid direction '\(dir)' in swap must return -32602")

            // move
            let rMove = try IPCSocketClient.send(
                command: "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"move\",\"params\":{\"direction\":\"\(dir)\"}}",
                socketPath: sockPath
            )
            #expect(rMove.contains("\"code\":-32602"), "Invalid direction '\(dir)' in move must return -32602")
        }
    }

    @Test("Adversarial: Non-existent window IDs for focus return -32602 Window not found")
    func testNonExistentWindowIDsForFocus() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let bogusIDs: [UInt32] = [99999, 888888, 7777777]
        for bid in bogusIDs {
            let req = "{\"jsonrpc\":\"2.0\",\"id\":50,\"method\":\"focus\",\"params\":{\"targetID\":\(bid)}}"
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
            #expect(resp.contains("\"code\":-32602"))
            #expect(resp.contains("Window \(bid) not found"))
        }
    }

    @Test("Adversarial: Negative targetID or windowID crash vulnerability probe via separate process")
    func testNegativeTargetIDCrashReproduction() throws {
        // Run standalone swift invocation to verify UInt32(-1) crash without killing test runner
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        process.arguments = ["-e", "let val = -1; _ = UInt32(val)"]
        let errPipe = Pipe()
        process.standardError = errPipe

        try process.run()
        process.waitUntilExit()

        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        let errStr = String(decoding: errData, as: UTF8.self)

        // Process must terminate with fatal assertion / non-zero code proving integer trap vulnerability
        #expect(process.terminationStatus != 0)
        #expect(errStr.contains("Negative value is not representable"))
    }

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



    // MARK: - 5. Dual-Mode Raw Token Commands

    @Test("Adversarial: Dual-mode raw token parsing of empty strings, excess whitespace, and unknown commands")
    func testRawTokenParsingBoundaries() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // A. Whitespace-only string
        let rBlank = try IPCSocketClient.send(command: "   \t\n   ", socketPath: sockPath)
        #expect(rBlank.contains("\"code\":-32600"))

        // B. Excess whitespace between valid tokens
        let rSpaced = try IPCSocketClient.send(command: "   focus     right    ", socketPath: sockPath)
        #expect(rSpaced.contains("\"status\":\"ok\""))

        // C. Unknown raw token command
        let rUnknown = try IPCSocketClient.send(command: "totally_invalid_command_name_xyz", socketPath: sockPath)
        #expect(rUnknown.contains("\"code\":-32601"))

        // D. Boundary raw arguments: focus with missing direction
        let rFocusBare = try IPCSocketClient.send(command: "focus", socketPath: sockPath)
        #expect(rFocusBare.contains("\"code\":-32602"))

        // E. Boundary raw arguments: swap with missing direction
        let rSwapBare = try IPCSocketClient.send(command: "swap", socketPath: sockPath)
        #expect(rSwapBare.contains("\"code\":-32602"))

        // F. Boundary raw arguments: move with missing direction
        let rMoveBare = try IPCSocketClient.send(command: "move", socketPath: sockPath)
        #expect(rMoveBare.contains("\"code\":-32602"))
    }

    // MARK: - 6. Oversized Payload Stress (100KB+)

    @Test("Adversarial: Oversized payload (100KB+) is rejected or handled cleanly without server crash")
    func testOversizedPayloadHandling() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Construct 120KB payload
        let padding = String(repeating: "A", count: 120_000)
        let oversizedJSON = "{\"jsonrpc\":\"2.0\",\"id\":999,\"method\":\"ping\",\"params\":{\"junk\":\"\(padding)\"}}"

        // Connect directly via raw socket to send full 120KB
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { close(fd) }

        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let connRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connRes == 0)

        // Send oversized data
        let payloadData = oversizedJSON.data(using: .utf8)!
        payloadData.withUnsafeBytes { rawPtr in
            _ = write(fd, rawPtr.baseAddress!, rawPtr.count)
        }

        // Read response: server should respond with an error (e.g. -32700 truncated JSON) or close cleanly
        var readBuf = [UInt8](repeating: 0, count: 4096)
        let bytesRead = read(fd, &readBuf, readBuf.count - 1)
        if bytesRead > 0 {
            let response = String(decoding: readBuf.prefix(bytesRead), as: UTF8.self)
            #expect(response.contains("\"code\":-32700") || response.contains("\"code\":-32600") || response.contains("\"status\":"))
        }
        close(fd)

        // Critical check: Server MUST remain alive and fully functional after receiving 100KB+ payload!
        let postProbe = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(postProbe.contains("\"pong\""), "Server should remain alive and responsive after oversized payload")
    }

    // MARK: - 7. Exhaustive Negative TargetID and WindowID Probing Across All Commands

    @Test("Adversarial: Negative targetID (-1, -999999, Int64.min) across all commands returns -32602 without SIGTRAP")
    func testNegativeTargetIDsAcrossAllCommands() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let commands = [
            "focus", "swap", "move", "group_tab", "ungroup_tab",
            "cycle_tab", "select_tab", "toggle_fullscreen",
            "toggle_floating", "toggle_overview", "reload_config",
            "set_border", "get_state"
        ]

        let negativeValues: [Int64] = [-1, -999999, -2147483648, Int64(Int32.min)]

        for cmd in commands {
            for negVal in negativeValues {
                // Test with "targetID" in params
                let reqTargetID = "{\"jsonrpc\":\"2.0\",\"id\":\"test-neg\",\"method\":\"\(cmd)\",\"params\":{\"targetID\":\(negVal)}}"
                let respTargetID = try IPCSocketClient.send(command: reqTargetID, socketPath: sockPath, timeoutSeconds: 2.0)
                #expect(respTargetID.contains("\"code\":-32602"), "Command '\(cmd)' with targetID \(negVal) must return -32602")
                #expect(respTargetID.contains("\"message\":\"Invalid params\""), "Command '\(cmd)' with targetID \(negVal) must have 'Invalid params' message")

                // Test with "windowID" in params
                let reqWindowID = "{\"jsonrpc\":\"2.0\",\"id\":\"test-neg-win\",\"method\":\"\(cmd)\",\"params\":{\"windowID\":\(negVal)}}"
                let respWindowID = try IPCSocketClient.send(command: reqWindowID, socketPath: sockPath, timeoutSeconds: 2.0)
                #expect(respWindowID.contains("\"code\":-32602"), "Command '\(cmd)' with windowID \(negVal) must return -32602")
                #expect(respWindowID.contains("\"message\":\"Invalid params\""), "Command '\(cmd)' with windowID \(negVal) must have 'Invalid params' message")
            }
        }

        // Verify server is alive and fully responsive
        let pingResp = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(pingResp.contains("\"pong\""))
    }

    // MARK: - 8. Float Edge Cases (NaN, Infinity, Extreme Floats)

    @Test("Adversarial: Float edge cases (NaN, Infinity, extreme float values) are handled without crashing")
    func testFloatEdgeCasesAndNonCrashingHandling() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // A. Extreme values for targetID / index in JSON params
        let extremeFloatCases = [
            ("focus", "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"focus\",\"params\":{\"targetID\":1e308}}"),
            ("focus", "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"focus\",\"params\":{\"targetID\":-1e308}}"),
            ("select_tab", "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"select_tab\",\"params\":{\"index\":1e308}}"),
            ("select_tab", "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"select_tab\",\"params\":{\"index\":-1e308}}"),
            ("set_border", "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"set_border\",\"params\":{\"width\":1e308}}"),
            ("set_border", "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"set_border\",\"params\":{\"radius\":1e308}}"),
            ("set_border", "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"set_border\",\"params\":{\"width\":-1e308}}"),
            ("set_border", "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"set_border\",\"params\":{\"radius\":-1e308}}")
        ]

        for (cmd, req) in extremeFloatCases {
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath, timeoutSeconds: 2.0)
            #expect(!resp.isEmpty, "Response for \(cmd) must not be empty")
            #expect(resp.contains("\"jsonrpc\":\"2.0\""))
        }

        // B. String representations of NaN, Infinity in params
        let stringFloatCases = [
            "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"focus\",\"params\":{\"targetID\":\"NaN\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":11,\"method\":\"focus\",\"params\":{\"targetID\":\"Infinity\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":12,\"method\":\"focus\",\"params\":{\"targetID\":\"-Infinity\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":13,\"method\":\"select_tab\",\"params\":{\"index\":\"NaN\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":14,\"method\":\"set_border\",\"params\":{\"width\":\"NaN\"}}",
            "{\"jsonrpc\":\"2.0\",\"id\":15,\"method\":\"set_border\",\"params\":{\"width\":\"Infinity\"}}",
        ]

        for req in stringFloatCases {
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath, timeoutSeconds: 2.0)
            #expect(!resp.isEmpty)
            #expect(resp.contains("\"jsonrpc\":\"2.0\""))
        }

        // C. CLI raw string tokens with NaN and Infinity
        let cliFloatTokens = [
            "set_border --width NaN",
            "set_border --radius NaN",
            "set_border --width Infinity",
            "focus NaN",
            "swap Infinity",
            "select_tab NaN"
        ]

        for tokenCmd in cliFloatTokens {
            let resp = try IPCSocketClient.send(command: tokenCmd, socketPath: sockPath, timeoutSeconds: 2.0)
            #expect(!resp.isEmpty)
        }

        // Verify server is still alive
        let pingResp = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(pingResp.contains("\"pong\""))
    }

    // MARK: - 9. Standard Method Not Found Message Verification (-32601)

    @Test("Adversarial: Unknown methods return standard 'Method not found' in error.message with code -32601")
    func testUnknownMethodsStandardMessage() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let methods = ["unknown_func", "custom_rpc", "invalidMethod", "test1234"]
        for m in methods {
            let req = "{\"jsonrpc\":\"2.0\",\"id\":\"chk-32601\",\"method\":\"\(m)\"}"
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
            #expect(resp.contains("\"code\":-32601"))
            #expect(resp.contains("\"message\":\"Method not found\""), "error.message must be 'Method not found' for method: \(m)")
            #expect(resp.contains("\"data\":\"Unknown command: '\(m)'\""))
        }
    }

    // MARK: - 10. Non-Existent Window IDs Across All Window Operations (-32602)

    @Test("Adversarial: Non-existent window IDs across all window commands return -32602 Invalid params")
    func testNonExistentWindowIDsAcrossAllWindowCommands() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let bogusID: UInt32 = 987654

        let operations = [
            ("focus", "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"focus\",\"params\":{\"targetID\":\(bogusID)}}"),
            ("swap", "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"swap\",\"params\":{\"targetID\":\(bogusID)}}"),
            ("group_tab", "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"group_tab\",\"params\":{\"targetID\":\(bogusID)}}"),
            ("ungroup_tab", "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"ungroup_tab\",\"params\":{\"targetID\":\(bogusID)}}"),
            ("toggle_fullscreen", "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"toggle_fullscreen\",\"params\":{\"targetID\":\(bogusID)}}"),
            ("toggle_floating", "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"toggle_floating\",\"params\":{\"targetID\":\(bogusID)}}"),
        ]

        for (op, req) in operations {
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
            #expect(resp.contains("\"code\":-32602"), "Operation \(op) with bogus ID must return code -32602")
            #expect(resp.contains("\"message\":\"Invalid params\""), "Operation \(op) must return 'Invalid params'")
            #expect(resp.contains("Window \(bogusID) not found"), "Operation \(op) data must mention window not found")
        }
    }

    // MARK: - 11. Massive 250KB Oversized Payload Stress

    @Test("Adversarial: Massive oversized payload (250KB) handled cleanly without server stall or crash")
    func testMassiveOversizedPayloadHandling() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let padding = String(repeating: "X", count: 250_000)
        let oversizedJSON = "{\"jsonrpc\":\"2.0\",\"id\":777,\"method\":\"ping\",\"params\":{\"payload\":\"\(padding)\"}}"

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { close(fd) }

        var nosigpipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        #if canImport(Darwin)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif

        let connRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connRes == 0)

        let payloadData = oversizedJSON.data(using: .utf8)!
        payloadData.withUnsafeBytes { rawPtr in
            _ = write(fd, rawPtr.baseAddress!, rawPtr.count)
        }

        var readBuf = [UInt8](repeating: 0, count: 4096)
        let bytesRead = read(fd, &readBuf, readBuf.count - 1)
        if bytesRead > 0 {
            let response = String(decoding: readBuf.prefix(bytesRead), as: UTF8.self)
            #expect(response.contains("\"code\":-32700") || response.contains("\"code\":-32600") || response.contains("\"status\":"))
        }
        close(fd)

        // Verify server remains responsive
        let pingResp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(pingResp.contains("\"pong\""), "Server must remain responsive after 250KB payload")
    }
}

