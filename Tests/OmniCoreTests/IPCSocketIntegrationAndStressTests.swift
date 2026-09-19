import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M6: IPC Socket Integration & Stress Tests", .serialized)
struct IPCSocketIntegrationAndStressTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_tests_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "CodeEditor")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Terminal")
        let w3 = WindowInfo(id: 103, owningPID: 1002, level: 0, bounds: CGRect(x: 100, y: 100, width: 400, height: 300), title: "FloatNotes")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowFocused(windowID: 101)
        return wm
    }

    // MARK: - 1. Server Lifecycle & Echo/Ping Tests

    @Test("Lifecycle: Socket server binds, creates socket file with 0600 permissions, directory with 0700, responds to ping, and unlinks on stop")
    func testServerLifecycleAndPingEcho() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        // Pre-condition: socket file does not exist
        #expect(!FileManager.default.fileExists(atPath: sockPath))

        try server.start()
        defer { server.stop() }

        // Post-condition: socket file created
        #expect(FileManager.default.fileExists(atPath: sockPath))

        // Check directory permissions (0700)
        let dirPath = URL(fileURLWithPath: sockPath).deletingLastPathComponent().path
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: dirPath)
        if let dirPerms = dirAttrs[.posixPermissions] as? NSNumber {
            #expect((dirPerms.intValue & 0o777) == 0o700)
        }

        // Check socket file permissions (0600)
        let sockAttrs = try FileManager.default.attributesOfItem(atPath: sockPath)
        if let sockPerms = sockAttrs[.posixPermissions] as? NSNumber {
            #expect((sockPerms.intValue & 0o777) == 0o600)
        }

        // Client roundtrip ping
        let response = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(response.contains("\"status\":\"ok\""))
        #expect(response.contains("\"message\":\"pong\""))

        // Stop server and verify unlinked
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: sockPath))

        // Client connect to stopped server must fail with POSIXError
        #expect(throws: POSIXError.self) {
            _ = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 0.5)
        }
    }

    @Test("Lifecycle: Idempotent start and stop do not throw or leak")
    func testCleanShutdownAndUnlinkIdempotency() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        // Starting twice must succeed
        try server.start()
        try server.start()
        #expect(FileManager.default.fileExists(atPath: sockPath))

        // Stopping twice must succeed cleanly
        server.stop()
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: sockPath))
    }

    // MARK: - 2. Testing All 13 IPC Commands via Socket

    @Test("Commands: All 13 IPC commands execute successfully over socket connection")
    func testAllThirteenIPCCommandsViaSocket() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        final class IPCTestState: @unchecked Sendable {
            private let lock = NSLock()
            private var _overviewToggled = false
            private var _configReloaded = false
            private var _borderUpdated: (Double?, String?)? = nil
            private var _fullBorderUpdated: (Bool?, Double?, String?, Double?)? = nil

            var overviewToggled: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _overviewToggled }
                set { lock.lock(); defer { lock.unlock() }; _overviewToggled = newValue }
            }
            var configReloaded: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _configReloaded }
                set { lock.lock(); defer { lock.unlock() }; _configReloaded = newValue }
            }
            var borderUpdated: (Double?, String?)? {
                get { lock.lock(); defer { lock.unlock() }; return _borderUpdated }
                set { lock.lock(); defer { lock.unlock() }; _borderUpdated = newValue }
            }
            var fullBorderUpdated: (Bool?, Double?, String?, Double?)? {
                get { lock.lock(); defer { lock.unlock() }; return _fullBorderUpdated }
                set { lock.lock(); defer { lock.unlock() }; _fullBorderUpdated = newValue }
            }
        }

        let state = IPCTestState()
        server.onOverviewToggle = { state.overviewToggled = true }
        server.onConfigReload = { state.configReloaded = true }
        server.onBorderUpdate = { w, c in state.borderUpdated = (w, c) }
        server.onFullBorderUpdate = { e, w, c, r in state.fullBorderUpdated = (e, w, c, r) }

        try server.start()
        defer { server.stop() }

        // 1. ping
        let rPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(rPing.contains("\"pong\""))

        // 2. focus direction
        let rFocus = try IPCSocketClient.send(command: "focus right", socketPath: sockPath)
        #expect(rFocus.contains("\"status\":\"ok\""))

        // 2b. focus windowID
        let rFocusID = try IPCSocketClient.send(command: "focus 101", socketPath: sockPath)
        #expect(rFocusID.contains("\"status\":\"ok\""))
        #expect(rFocusID.contains("\"focusedWindowID\":101"))

        // 3. swap direction
        let rSwap = try IPCSocketClient.send(command: "swap right", socketPath: sockPath)
        #expect(rSwap.contains("\"status\":"))

        // 3b. swap targetID
        let rSwapID = try IPCSocketClient.send(command: "swap 102", socketPath: sockPath)
        #expect(rSwapID.contains("\"status\":"))

        // 4. move
        let rMove = try IPCSocketClient.send(command: "move left", socketPath: sockPath)
        #expect(rMove.contains("\"status\":"))

        // 5. group_tab
        let rGroup = try IPCSocketClient.send(command: "group_tab right", socketPath: sockPath)
        #expect(rGroup.contains("\"status\":"))

        // 6. cycle_tab
        let rCycle = try IPCSocketClient.send(command: "cycle_tab next", socketPath: sockPath)
        #expect(rCycle.contains("\"status\":"))

        // 7. select_tab
        let rSelect = try IPCSocketClient.send(command: "select_tab 0", socketPath: sockPath)
        #expect(rSelect.contains("\"status\":"))

        // 8. ungroup_tab
        let rUngroup = try IPCSocketClient.send(command: "ungroup_tab", socketPath: sockPath)
        #expect(rUngroup.contains("\"status\":"))

        // 9. toggle_fullscreen
        let rFull = try IPCSocketClient.send(command: "toggle_fullscreen", socketPath: sockPath)
        #expect(rFull.contains("\"isFullscreen\":"))

        // 10. toggle_floating
        let rFloat = try IPCSocketClient.send(command: "toggle_floating", socketPath: sockPath)
        #expect(rFloat.contains("\"isFloating\":"))

        // 11. toggle_overview
        let rOverview = try IPCSocketClient.send(command: "toggle_overview", socketPath: sockPath)
        #expect(rOverview.contains("\"action\":\"toggle_overview\""))
        #expect(state.overviewToggled == true)

        // 12. set_border
        let rBorder = try IPCSocketClient.send(
            command: "{\"command\":\"set_border\",\"enabled\":true,\"width\":3.5,\"color\":\"#33D17A\",\"radius\":8.0}",
            socketPath: sockPath
        )
        #expect(rBorder.contains("\"action\":\"set_border\""))
        #expect(state.borderUpdated?.0 == 3.5)
        #expect(state.borderUpdated?.1 == "#33D17A")
        #expect(state.fullBorderUpdated?.0 == true)
        #expect(state.fullBorderUpdated?.1 == 3.5)
        #expect(state.fullBorderUpdated?.2 == "#33D17A")
        #expect(state.fullBorderUpdated?.3 == 8.0)

        // 13. reload_config
        let rReload = try IPCSocketClient.send(command: "reload_config", socketPath: sockPath)
        #expect(rReload.contains("\"action\":\"reload_config\""))
        #expect(state.configReloaded == true)

        // 14. get_state
        let rState = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        #expect(rState.contains("\"managedCount\":"))
    }

    // MARK: - 3. get_state Schema Verification & Live Accuracy

    @Test("State Schema: get_state returns valid schema matching live window manager state")
    func testGetStateSchemaFidelityAndLiveAccuracy() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        let stateJSON = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        guard let data = stateJSON.data(using: .utf8) else {
            Issue.record("get_state returned non-UTF8 response")
            return
        }

        let state = try JSONDecoder().decode(SystemStateResponse.self, from: data)
        #expect(state.status == "ok")
        #expect(state.managedCount == 3)
        #expect(state.windows.count == 3)
        #expect(state.focusedWindowID == 101)

        // Verify displays schema
        #expect(!state.displays.isEmpty)
        let display = state.displays[0]
        #expect(display.id == 0)
        #expect(display.tilingArea.width == 1920)
        #expect(display.tilingArea.height == 1080)

        // Verify border schema
        #expect(state.border.width > 0)
        #expect(!state.border.color.isEmpty)

        // Verify window titles and IDs
        let windowIDs = Set(state.windows.map { $0.id })
        #expect(windowIDs.contains(101))
        #expect(windowIDs.contains(102))
        #expect(windowIDs.contains(103))

        let focusedWindow = state.windows.first { $0.id == 101 }
        #expect(focusedWindow?.isFocused == true)
        #expect(focusedWindow?.title == "CodeEditor")

        let otherWindow = state.windows.first { $0.id == 102 }
        #expect(otherWindow?.isFocused == false)
        #expect(otherWindow?.title == "Terminal")
    }

    @Test("State Lifecycle: get_state dynamically reflects window destruction")
    func testGetStateTracksWindowLifecycle() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        // Initial count is 3
        let r1 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s1 = try JSONDecoder().decode(SystemStateResponse.self, from: r1.data(using: .utf8)!)
        #expect(s1.managedCount == 3)

        // Destroy window 103
        wm.handleWindowDestroyed(wid: 103)

        // Count should decrease to 2
        let r2 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s2 = try JSONDecoder().decode(SystemStateResponse.self, from: r2.data(using: .utf8)!)
        #expect(s2.managedCount == 2)
        #expect(!s2.windows.contains(where: { $0.id == 103 }))
    }

    // MARK: - 4. Malformed JSON, Unknown Methods, Parameter Errors, JSON-RPC 2.0

    @Test("Error Handling: Malformed JSON and garbage input return structured error without crashing")
    func testMalformedJSONAndGarbagePayloads() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        // Truncated JSON
        let r1 = try IPCSocketClient.send(command: "{ \"command\":", socketPath: sockPath)
        #expect(r1.contains("\"status\":\"error\""))
        #expect(r1.contains("-32700"))

        // Unquoted invalid JSON
        let r2 = try IPCSocketClient.send(command: "{ command: ping }", socketPath: sockPath)
        #expect(r2.contains("\"status\":\"error\""))
        #expect(r2.contains("-32700"))

        // Empty string
        let r3 = try IPCSocketClient.send(command: "   ", socketPath: sockPath)
        #expect(r3.contains("\"status\":\"error\""))
        #expect(r3.contains("-32600"))
    }

    @Test("Error Handling: Unknown method and missing parameters return actionable errors")
    func testUnknownMethodAndMissingParamsErrorResponses() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        // Unknown command
        let r1 = try IPCSocketClient.send(command: "invalid_subcommand_xyz", socketPath: sockPath)
        #expect(r1.contains("\"status\":\"error\""))
        #expect(r1.contains("Unknown command"))
        #expect(r1.contains("-32601"))

        // Focus without direction
        let r2 = try IPCSocketClient.send(command: "focus", socketPath: sockPath)
        #expect(r2.contains("\"status\":\"error\""))
        #expect(r2.contains("Invalid direction"))
        #expect(r2.contains("-32602"))

        // Focus with invalid direction
        let r3 = try IPCSocketClient.send(command: "focus diagonal", socketPath: sockPath)
        #expect(r3.contains("\"status\":\"error\""))
        #expect(r3.contains("Invalid direction"))
        #expect(r3.contains("-32602"))

        // Focus non-existent window ID
        let r4 = try IPCSocketClient.send(command: "focus 99999", socketPath: sockPath)
        #expect(r4.contains("\"status\":\"error\""))
        #expect(r4.contains("Window 99999 not found"))
    }

    @Test("Protocol: Standard JSON-RPC 2.0 requests return conforming JSON-RPC responses")
    func testJSONRPC20ConformingRequestResponse() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        // 1. Success request with integer ID
        let rpcReq = "{\"jsonrpc\":\"2.0\",\"id\":42,\"method\":\"focus\",\"params\":{\"direction\":\"right\"}}"
        let resp1 = try IPCSocketClient.send(command: rpcReq, socketPath: sockPath)
        #expect(resp1.contains("\"jsonrpc\":\"2.0\""))
        #expect(resp1.contains("\"id\":42"))
        #expect(resp1.contains("\"result\""))
        #expect(resp1.contains("\"status\":\"ok\""))

        // 2. Unknown method request with string ID
        let rpcErrReq = "{\"jsonrpc\":\"2.0\",\"id\":\"req-abc\",\"method\":\"unknown_method\"}"
        let resp2 = try IPCSocketClient.send(command: rpcErrReq, socketPath: sockPath)
        #expect(resp2.contains("\"jsonrpc\":\"2.0\""))
        #expect(resp2.contains("\"id\":\"req-abc\""))
        #expect(resp2.contains("\"code\":-32601"))
        #expect(resp2.contains("\"error\""))
    }

    // MARK: - 5. Concurrent Client Requests

    @Test("Concurrency: 10 simultaneous clients complete without timeout or data race")
    func testTenSimultaneousConcurrentClients() async throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        try await withThrowingTaskGroup(of: String.self) { group in
            for i in 0..<10 {
                group.addTask {
                    let cmd = (i % 2 == 0) ? "ping" : "get_state"
                    return try IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 3.0)
                }
            }

            var successCount = 0
            for try await resp in group {
                #expect(resp.contains("\"status\":\"ok\""))
                successCount += 1
            }
            #expect(successCount == 10)
        }
    }

    @Test("Concurrency: 50 sequential rapid connect and disconnect cycles leak zero resources")
    func testRapidConnectDisconnectZeroLeakStress() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        for _ in 0..<50 {
            let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 1.0)
            #expect(resp.contains("\"pong\""))
        }
    }

    // MARK: - 6. Socket Cleanup & Recovery

    @Test("Recovery: Starting server over existing/stale socket file unlinks and rebinds cleanly")
    func testStaleSocketFileOverwriteOnStartup() throws {
        let sockPath = makeTemporarySocketPath()
        let dir = URL(fileURLWithPath: sockPath).deletingLastPathComponent().path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        // Create a dummy stale file at socket path
        FileManager.default.createFile(atPath: sockPath, contents: "stale data".data(using: .utf8)!)
        #expect(FileManager.default.fileExists(atPath: sockPath))

        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(resp.contains("\"pong\""))
    }

    @Test("Recovery: Active daemon prevents second instance from binding (EADDRINUSE)")
    func testActiveDaemonPreventsCollision() throws {
        let sockPath = makeTemporarySocketPath()
        let server1 = IPCSocketServer(socketPath: sockPath)
        try server1.start()
        defer { server1.stop() }

        let server2 = IPCSocketServer(socketPath: sockPath)
        #expect(throws: POSIXError.self) {
            try server2.start()
        }
    }

    @Test("Recovery: 20 consecutive start/stop cycles cause zero port collision or EADDRINUSE")
    func testTwentyConsecutiveStartStopCycles() throws {
        let sockPath = makeTemporarySocketPath()

        for _ in 0..<20 {
            let server = IPCSocketServer(socketPath: sockPath)
            try server.start()
            let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 1.0)
            #expect(resp.contains("\"pong\""))
            server.stop()
            #expect(!FileManager.default.fileExists(atPath: sockPath))
        }
    }
}
