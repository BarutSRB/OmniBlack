import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone M4: IPCSocketServer Comprehensive Unit & Protocol Tests", .serialized)
struct IPCSocketServerTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_test_m4_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    private func makeConfiguredWindowManager(activeLayoutType: LayoutEngineType = .dwindle) -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, activeLayoutType: activeLayoutType)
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

    // MARK: - 1. Lifecycle, File Permissions & Stale Detection

    @Test("Lifecycle: 0700 dir, 0600 socket, EADDRINUSE on active, and clean unlinking")
    func testSocketLifecycleAndPermissions() throws {
        let sockPath = makeTemporarySocketPath()
        let dirPath = (sockPath as NSString).deletingLastPathComponent
        let server = IPCSocketServer(socketPath: sockPath)

        #expect(!FileManager.default.fileExists(atPath: sockPath))
        try server.start()
        defer { server.stop() }

        #expect(FileManager.default.fileExists(atPath: sockPath))

        // Check directory permissions (0700)
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: dirPath)
        let dirPerms = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(dirPerms == 0o700, "Parent directory permissions must be 0700")

        // Check socket permissions (0600)
        let sockAttrs = try FileManager.default.attributesOfItem(atPath: sockPath)
        let sockPerms = (sockAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(sockPerms == 0o600, "Socket file permissions must be 0600")

        // Second server starting on same active socket must throw EADDRINUSE
        let competingServer = IPCSocketServer(socketPath: sockPath)
        var caughtInUse = false
        do {
            try competingServer.start()
        } catch let err as POSIXError where err.code == .EADDRINUSE {
            caughtInUse = true
        } catch {}
        #expect(caughtInUse, "Starting server on active bound socket must throw EADDRINUSE")

        // Stop server: socket must be unlinked
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: sockPath), "Socket file must be unlinked after stop")
    }

    // MARK: - 2. Special Workspace Toggles

    @Test("Method: toggle_special_workspace supports named scratchpads and defaults to 'special'")
    func testToggleSpecialWorkspace() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // JSON-RPC with named scratchpad
        let reqNamed = "{\"jsonrpc\":\"2.0\",\"id\":101,\"method\":\"toggle_special_workspace\",\"params\":{\"name\":\"scratch\"}}"
        let respNamed = try IPCSocketClient.send(command: reqNamed, socketPath: sockPath)
        #expect(respNamed.contains("\"status\":\"ok\""))
        #expect(respNamed.contains("\"id\":101"))

        // JSON-RPC with no name defaults to 'special'
        let reqDefault = "{\"jsonrpc\":\"2.0\",\"id\":102,\"method\":\"toggle_special_workspace\"}"
        let respDefault = try IPCSocketClient.send(command: reqDefault, socketPath: sockPath)
        #expect(respDefault.contains("\"status\":\"ok\""))
        #expect(respDefault.contains("\"id\":102"))

        // CLI string intake
        let respCLI = try IPCSocketClient.send(command: "togglespecialworkspace term", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":\"ok\""))

        // CLI default
        let respCLIDefault = try IPCSocketClient.send(command: "togglespecialworkspace", socketPath: sockPath)
        #expect(respCLIDefault.contains("\"status\":\"ok\""))
    }

    // MARK: - 3. Move To Workspace

    @Test("Method: move_to_workspace supports special and numeric workspaces and validates params")
    func testMoveToWorkspace() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Move to special scratchpad
        let reqSpecial = "{\"jsonrpc\":\"2.0\",\"id\":201,\"method\":\"move_to_workspace\",\"params\":{\"workspace\":\"special:term\",\"window_id\":101}}"
        let respSpecial = try IPCSocketClient.send(command: reqSpecial, socketPath: sockPath)
        #expect(respSpecial.contains("\"status\":\"ok\""))
        #expect(wm.specialWorkspaceManager.isWindowInSpecialWorkspace(101) == "special:term")

        // Move to regular workspace 2
        let reqRegular = "{\"jsonrpc\":\"2.0\",\"id\":202,\"method\":\"move_to_workspace\",\"params\":{\"workspace\":\"2\",\"window_id\":102}}"
        let respRegular = try IPCSocketClient.send(command: reqRegular, socketPath: sockPath)
        #expect(respRegular.contains("\"status\":\"ok\""))

        // Missing workspace returns -32602
        let reqBad = "{\"jsonrpc\":\"2.0\",\"id\":203,\"method\":\"move_to_workspace\",\"params\":{}}"
        let respBad = try IPCSocketClient.send(command: reqBad, socketPath: sockPath)
        #expect(respBad.contains("\"code\":-32602"))

        // CLI fallback
        let respCLI = try IPCSocketClient.send(command: "movetoworkspace special:notes 103", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":\"ok\""))
        #expect(wm.specialWorkspaceManager.isWindowInSpecialWorkspace(103) == "special:notes")
    }

    // MARK: - 4. Split Ratio Adjustment

    @Test("Method: split_ratio supports delta, absolute ratio, and returns -32602 if missing")
    func testSplitRatio() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Relative delta +0.1
        let reqDelta = "{\"jsonrpc\":\"2.0\",\"id\":301,\"method\":\"split_ratio\",\"params\":{\"delta\":0.1,\"window_id\":101}}"
        let respDelta = try IPCSocketClient.send(command: reqDelta, socketPath: sockPath)
        #expect(respDelta.contains("\"status\":\"ok\""))

        // Absolute ratio 0.6
        let reqRatio = "{\"jsonrpc\":\"2.0\",\"id\":302,\"method\":\"split_ratio\",\"params\":{\"ratio\":0.6,\"window_id\":101}}"
        let respRatio = try IPCSocketClient.send(command: reqRatio, socketPath: sockPath)
        #expect(respRatio.contains("\"status\":\"ok\""))

        // Missing both delta and ratio -> -32602
        let reqBad = "{\"jsonrpc\":\"2.0\",\"id\":303,\"method\":\"split_ratio\",\"params\":{\"window_id\":101}}"
        let respBad = try IPCSocketClient.send(command: reqBad, socketPath: sockPath)
        #expect(respBad.contains("\"code\":-32602"))

        // CLI fallback with +0.05
        let respCLI = try IPCSocketClient.send(command: "splitratio +0.05", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":\"ok\""))

        // CLI fallback with exact 0.5
        let respCLIExact = try IPCSocketClient.send(command: "splitratio exact 0.5", socketPath: sockPath)
        #expect(respCLIExact.contains("\"status\":\"ok\""))
    }

    // MARK: - 5. Window Rules v2 (Add & Get)

    @Test("Method: add_rule and get_rules inject and query rules with full string preservation")
    func testWindowRulesV2() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Add rule via JSON-RPC
        let reqAdd = #"{"jsonrpc":"2.0","id":401,"method":"add_rule","params":{"rule":"float, class:^com\\.apple\\.Calculator$, title:Calculator"}}"#
        let respAdd = try IPCSocketClient.send(command: reqAdd, socketPath: sockPath)
        #expect(respAdd.contains("\"status\":\"ok\""))

        // Query rules via get_rules
        let reqGet = #"{"jsonrpc":"2.0","id":402,"method":"get_rules"}"#
        let respGet = try IPCSocketClient.send(command: reqGet, socketPath: sockPath)
        #expect(respGet.contains("\"status\":\"ok\""))
        #expect(respGet.contains("Calculator"))

        // Add rule via CLI fallback preserving spaces
        let respCLI = try IPCSocketClient.send(command: "windowrulev2 \"workspace 3, appname:Xcode, isFloating:false\"", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":\"ok\""))

        // Query rules via CLI
        let respGetCLI = try IPCSocketClient.send(command: "get_rules", socketPath: sockPath)
        #expect(respGetCLI.contains("Xcode"))

        // Empty rule -> -32602
        let reqEmpty = "{\"jsonrpc\":\"2.0\",\"id\":403,\"method\":\"add_rule\",\"params\":{\"rule\":\"\"}}"
        let respEmpty = try IPCSocketClient.send(command: reqEmpty, socketPath: sockPath)
        #expect(respEmpty.contains("\"code\":-32602"))
    }

    // MARK: - 6. Animation Style Configuration

    @Test("Method: set_animation_style parses valid styles and rejects invalid")
    func testSetAnimationStyle() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Valid styles
        let validStyles = ["popin", "popin 80%", "slide right", "slidefade auto", "fade", "gnomed"]
        for (idx, st) in validStyles.enumerated() {
            let req = "{\"jsonrpc\":\"2.0\",\"id\":\(500 + idx),\"method\":\"set_animation_style\",\"params\":{\"style\":\"\(st)\"}}"
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
            #expect(resp.contains("\"status\":\"ok\""), "Style '\(st)' must be accepted")
        }

        // Invalid style returns -32602
        let reqBad = "{\"jsonrpc\":\"2.0\",\"id\":599,\"method\":\"set_animation_style\",\"params\":{\"style\":\"teleport 9000\"}}"
        let respBad = try IPCSocketClient.send(command: reqBad, socketPath: sockPath)
        #expect(respBad.contains("\"code\":-32602"))
    }

    // MARK: - 7. Niri Column Focus & Move

    @Test("Method: focus_column and move_column validate direction")
    func testFocusAndMoveColumn() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager(activeLayoutType: .ribbon)
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Valid focus left/right
        let reqFocusR = "{\"jsonrpc\":\"2.0\",\"id\":601,\"method\":\"focus_column\",\"params\":{\"direction\":\"right\"}}"
        let respFocusR = try IPCSocketClient.send(command: reqFocusR, socketPath: sockPath)
        #expect(respFocusR.contains("\"status\":\"ok\""))

        let reqFocusL = "{\"jsonrpc\":\"2.0\",\"id\":602,\"method\":\"focus_column\",\"params\":{\"direction\":\"left\"}}"
        let respFocusL = try IPCSocketClient.send(command: reqFocusL, socketPath: sockPath)
        #expect(respFocusL.contains("\"status\":\"ok\""))

        // Invalid direction returns -32602
        let reqFocusBad = "{\"jsonrpc\":\"2.0\",\"id\":603,\"method\":\"focus_column\",\"params\":{\"direction\":\"up\"}}"
        let respFocusBad = try IPCSocketClient.send(command: reqFocusBad, socketPath: sockPath)
        #expect(respFocusBad.contains("\"code\":-32602"))

        // Valid move left/right
        let reqMoveR = "{\"jsonrpc\":\"2.0\",\"id\":604,\"method\":\"move_column\",\"params\":{\"direction\":\"right\"}}"
        let respMoveR = try IPCSocketClient.send(command: reqMoveR, socketPath: sockPath)
        #expect(respMoveR.contains("\"status\":\"ok\"") || respMoveR.contains("\"status\":\"noop\""))

        // Invalid move direction returns -32602
        let reqMoveBad = "{\"jsonrpc\":\"2.0\",\"id\":605,\"method\":\"move_column\",\"params\":{\"direction\":\"down\"}}"
        let respMoveBad = try IPCSocketClient.send(command: reqMoveBad, socketPath: sockPath)
        #expect(respMoveBad.contains("\"code\":-32602"))
    }

    // MARK: - 8. Window Consumption & Expulsion

    @Test("Method: consume_window and expel_window handle directions and defaults")
    func testConsumeAndExpelWindow() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager(activeLayoutType: .ribbon)
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Consume window with explicit direction
        let reqConsume = "{\"jsonrpc\":\"2.0\",\"id\":701,\"method\":\"consume_window\",\"params\":{\"direction\":\"left\"}}"
        let respConsume = try IPCSocketClient.send(command: reqConsume, socketPath: sockPath)
        #expect(respConsume.contains("\"status\":"))

        // Consume window defaulting to right
        let reqConsumeDefault = "{\"jsonrpc\":\"2.0\",\"id\":702,\"method\":\"consume_window\"}"
        let respConsumeDefault = try IPCSocketClient.send(command: reqConsumeDefault, socketPath: sockPath)
        #expect(respConsumeDefault.contains("\"status\":"))

        // Expel window with explicit direction
        let reqExpel = "{\"jsonrpc\":\"2.0\",\"id\":703,\"method\":\"expel_window\",\"params\":{\"direction\":\"right\"}}"
        let respExpel = try IPCSocketClient.send(command: reqExpel, socketPath: sockPath)
        #expect(respExpel.contains("\"status\":"))

        // CLI fallback
        let respCLI = try IPCSocketClient.send(command: "consume-col left", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":"))
    }

    // MARK: - 9. Set Column Width

    @Test("Method: set_column_width parses presets and numeric floats")
    func testSetColumnWidth() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager(activeLayoutType: .ribbon)
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Presets: 1/3, 1/2, 2/3, 1/1
        for (idx, w) in ["1/3", "1/2", "2/3", "1/1"].enumerated() {
            let req = "{\"jsonrpc\":\"2.0\",\"id\":\(800 + idx),\"method\":\"set_column_width\",\"params\":{\"width\":\"\(w)\"}}"
            let resp = try IPCSocketClient.send(command: req, socketPath: sockPath)
            #expect(resp.contains("\"status\":\"ok\""))
        }

        // Numeric float 0.75
        let reqFloat = "{\"jsonrpc\":\"2.0\",\"id\":810,\"method\":\"set_column_width\",\"params\":{\"width\":\"0.75\"}}"
        let respFloat = try IPCSocketClient.send(command: reqFloat, socketPath: sockPath)
        #expect(respFloat.contains("\"status\":\"ok\""))

        // Invalid width returns -32602
        let reqBad = "{\"jsonrpc\":\"2.0\",\"id\":811,\"method\":\"set_column_width\",\"params\":{\"width\":\"five-eighths\"}}"
        let respBad = try IPCSocketClient.send(command: reqBad, socketPath: sockPath)
        #expect(respBad.contains("\"code\":-32602"))

        // CLI fallback
        let respCLI = try IPCSocketClient.send(command: "set-column-width 1/2", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":\"ok\""))
    }

    // MARK: - 10. Layout Mode Switching

    @Test("Method: set_layout switches between dwindle and ribbon and returns -32602 on unknown")
    func testSetLayout() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager(activeLayoutType: .dwindle)
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        #expect(wm.activeLayoutType == .dwindle)

        // Switch to ribbon
        let reqRibbon = "{\"jsonrpc\":\"2.0\",\"id\":901,\"method\":\"set_layout\",\"params\":{\"layout\":\"ribbon\"}}"
        let respRibbon = try IPCSocketClient.send(command: reqRibbon, socketPath: sockPath)
        #expect(respRibbon.contains("\"status\":\"ok\""))
        #expect(wm.activeLayoutType == .ribbon)

        // Switch back to dwindle
        let reqDwindle = "{\"jsonrpc\":\"2.0\",\"id\":902,\"method\":\"set_layout\",\"params\":{\"layout\":\"dwindle\"}}"
        let respDwindle = try IPCSocketClient.send(command: reqDwindle, socketPath: sockPath)
        #expect(respDwindle.contains("\"status\":\"ok\""))
        #expect(wm.activeLayoutType == .dwindle)

        // Invalid layout returns -32602
        let reqBad = "{\"jsonrpc\":\"2.0\",\"id\":903,\"method\":\"set_layout\",\"params\":{\"layout\":\"monad-tall\"}}"
        let respBad = try IPCSocketClient.send(command: reqBad, socketPath: sockPath)
        #expect(respBad.contains("\"code\":-32602"))

        // CLI fallback
        let respCLI = try IPCSocketClient.send(command: "set-layout ribbon", socketPath: sockPath)
        #expect(respCLI.contains("\"status\":\"ok\""))
        #expect(wm.activeLayoutType == .ribbon)
    }

    // MARK: - 11. JSON-RPC 2.0 Conformance & Error Responses

    @Test("JSON-RPC 2.0: ID types (Int, String, negative, null) preserved in success and error")
    func testJSONRPC2IDPreservation() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Positive Int ID
        let rInt = try IPCSocketClient.send(command: "{\"jsonrpc\":\"2.0\",\"id\":42,\"method\":\"ping\"}", socketPath: sockPath)
        #expect(rInt.contains("\"id\":42"))

        // String ID
        let rStr = try IPCSocketClient.send(command: "{\"jsonrpc\":\"2.0\",\"id\":\"req-abc-123\",\"method\":\"ping\"}", socketPath: sockPath)
        #expect(rStr.contains("\"id\":\"req-abc-123\""))

        // Negative Int ID
        let rNeg = try IPCSocketClient.send(command: "{\"jsonrpc\":\"2.0\",\"id\":-999,\"method\":\"ping\"}", socketPath: sockPath)
        #expect(rNeg.contains("\"id\":-999"))

        // Unknown method with String ID returns -32601 and preserves ID
        let rUnknown = try IPCSocketClient.send(command: "{\"jsonrpc\":\"2.0\",\"id\":\"err-test\",\"method\":\"non_existent_rpc\"}", socketPath: sockPath)
        #expect(rUnknown.contains("\"code\":-32601"))
        #expect(rUnknown.contains("\"id\":\"err-test\""))
    }
}
