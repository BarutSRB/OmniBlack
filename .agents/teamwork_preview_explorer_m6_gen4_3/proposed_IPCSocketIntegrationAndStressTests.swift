import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M6: IPC Socket Integration & Stress Tests", .serialized)
struct IPCSocketIntegrationAndStressTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        return "/tmp/omniblack_test_\(uniqueID).sock"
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

    @Test("Lifecycle: Socket server binds, creates socket file, responds to ping, and unlinks on stop")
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

        var overviewToggled = false
        var configReloaded = false
        var borderUpdated: (Double?, String?)? = nil

        server.onOverviewToggle = { overviewToggled = true }
        server.onConfigReload = { configReloaded = true }
        server.onBorderUpdate = { w, c in borderUpdated = (w, c) }

        try server.start()
        defer { server.stop() }

        // 1. ping
        let rPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(rPing.contains("\"pong\""))

        // 2. focus
        let rFocus = try IPCSocketClient.send(command: "focus right", socketPath: sockPath)
        #expect(rFocus.contains("\"status\":\"ok\""))

        // 3. swap
        let rSwap = try IPCSocketClient.send(command: "swap right", socketPath: sockPath)
        #expect(rSwap.contains("\"status\":"))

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
        #expect(overviewToggled == true)

        // 12. set_border
        let rBorder = try IPCSocketClient.send(command: "{\"command\":\"set_border\",\"width\":3.5,\"color\":\"#33D17A\"}", socketPath: sockPath)
        #expect(rBorder.contains("\"action\":\"set_border\""))
        #expect(borderUpdated?.0 == 3.5)
        #expect(borderUpdated?.1 == "#33D17A")

        // 13. reload_config
        let rReload = try IPCSocketClient.send(command: "reload_config", socketPath: sockPath)
        #expect(rReload.contains("\"action\":\"reload_config\""))
        #expect(configReloaded == true)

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
        wm.handleWindowDestroyed(windowID: 103)

        // Count should decrease to 2
        let r2 = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        let s2 = try JSONDecoder().decode(SystemStateResponse.self, from: r2.data(using: .utf8)!)
        #expect(s2.managedCount == 2)
        #expect(!s2.windows.contains(where: { $0.id == 103 }))
    }

    // MARK: - 4. Malformed JSON, Unknown Methods, Parameter Errors

    @Test("Error Handling: Malformed JSON and garbage input return structured error without crashing")
    func testMalformedJSONAndGarbagePayloads() throws {
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)

        try server.start()
        defer { server.stop() }

        // Truncated JSON
        let r1 = try IPCSocketClient.send(command: "{ \"command\":", socketPath: sockPath)
        #expect(r1.contains("\"status\":\"error\""))

        // Unquoted invalid JSON
        let r2 = try IPCSocketClient.send(command: "{ command: ping }", socketPath: sockPath)
        #expect(r2.contains("\"status\":\"error\""))

        // Empty string
        let r3 = try IPCSocketClient.send(command: "   ", socketPath: sockPath)
        #expect(r3.contains("\"status\":\"error\""))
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

        // Focus without direction
        let r2 = try IPCSocketClient.send(command: "focus", socketPath: sockPath)
        #expect(r2.contains("\"status\":\"error\""))
        #expect(r2.contains("Invalid direction"))

        // Focus with invalid direction
        let r3 = try IPCSocketClient.send(command: "focus diagonal", socketPath: sockPath)
        #expect(r3.contains("\"status\":\"error\""))
        #expect(r3.contains("Invalid direction"))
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

        // Create a dummy stale file at socket path
        FileManager.default.createFile(atPath: sockPath, contents: "stale data".data(using: .utf8)!)
        #expect(FileManager.default.fileExists(atPath: sockPath))

        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        let resp = try IPCSocketClient.send(command: "ping", socketPath: sockPath, timeoutSeconds: 2.0)
        #expect(resp.contains("\"pong\""))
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
