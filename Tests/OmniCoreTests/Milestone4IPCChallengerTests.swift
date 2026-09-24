import Testing
import Foundation
import CoreGraphics
#if canImport(Darwin)
import Darwin
#endif
@testable import OmniCore

@Suite("Milestone M4: IPC & CLI Challenger Verification Suite", .serialized)
struct Milestone4IPCChallengerTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_challenger_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    // MARK: - 1. Proportional Geometry & Dynamic Split Ratios (Feature 18)

    @Test("Challenger 1: Dynamic split ratio (+0.1, -0.1, absolute 0.6, bounds clamping) maintains exact proportional geometry")
    func testDynamicSplitRatioProportionalGeometry() throws {
        let sockPath = makeTemporarySocketPath()
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let engine = DwindleLayoutEngine(settings: settings)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "WinA")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "WinB")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowFocused(windowID: 101)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Initial baseline: 50/50 split (fraction 0.5)
        let initialW1 = wm.getAllManagedWindows().first(where: { $0.id == 101 })!.info.bounds
        let initialW2 = wm.getAllManagedWindows().first(where: { $0.id == 102 })!.info.bounds
        #expect(initialW1.width == 960)
        #expect(initialW2.width == 960)

        // 1. Relative increase: splitratio +0.1 on WinA (first child)
        // fraction becomes (1.0 + 0.1) / 2 = 0.55 -> 1056 vs 864
        let resp1 = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
        #expect(resp1.contains("\"status\":\"ok\""))

        let afterPlus = wm.getAllManagedWindows()
        let w1Plus = afterPlus.first(where: { $0.id == 101 })!.info.bounds
        let w2Plus = afterPlus.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1Plus.width == 1056, "W1 width should expand to 1056 (55% of 1920)")
        #expect(w2Plus.width == 864, "W2 width should shrink to 864 (45% of 1920)")
        #expect(w1Plus.width + w2Plus.width == 1920, "Total width must remain exactly 1920")

        // 2. Relative decrease: splitratio -0.1 on WinA
        // returns to baseline 50/50
        let resp2 = try IPCSocketClient.send(command: "splitratio -0.1", socketPath: sockPath)
        #expect(resp2.contains("\"status\":\"ok\""))

        let afterMinus = wm.getAllManagedWindows()
        let w1Minus = afterMinus.first(where: { $0.id == 101 })!.info.bounds
        let w2Minus = afterMinus.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1Minus.width == 960, "W1 width should return to 960 (50%)")
        #expect(w2Minus.width == 960, "W2 width should return to 960 (50%)")

        // 3. Absolute splitratio 0.6 via JSON-RPC
        // fraction becomes 0.6 / 2 = 0.3 (30%) -> W1 = 576, W2 = 1344
        let reqAbs = #"{"jsonrpc":"2.0","id":10,"method":"split_ratio","params":{"ratio":0.6}}"#
        let resp3 = try IPCSocketClient.send(command: reqAbs, socketPath: sockPath)
        #expect(resp3.contains("\"status\":\"ok\""))

        let afterAbs = wm.getAllManagedWindows()
        let w1Abs = afterAbs.first(where: { $0.id == 101 })!.info.bounds
        let w2Abs = afterAbs.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1Abs.width == 576, "W1 with splitRatio 0.6 should be 30% = 576")
        #expect(w2Abs.width == 1344, "W2 with splitRatio 0.6 should be 70% = 1344")

        // 4. Clamping safety: splitratio +10.0 (must clamp to 1.9 -> fraction 0.95)
        let respClamp = try IPCSocketClient.send(command: "splitratio +10.0", socketPath: sockPath)
        #expect(respClamp.contains("\"status\":\"ok\""))

        let afterClamp = wm.getAllManagedWindows()
        let w1Clamp = afterClamp.first(where: { $0.id == 101 })!.info.bounds
        let w2Clamp = afterClamp.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1Clamp.width == 1920 * 0.95, "W1 should be clamped to 95% = 1824")
        #expect(w2Clamp.width == 1920 * 0.05, "W2 should be clamped to 5% = 96")
        #expect(w1Clamp.width + w2Clamp.width == 1920)

        // 5. Lower bound clamping: splitratio -10.0 (must clamp to 0.1 -> fraction 0.05)
        let respLowClamp = try IPCSocketClient.send(command: "splitratio -10.0", socketPath: sockPath)
        #expect(respLowClamp.contains("\"status\":\"ok\""))

        let afterLowClamp = wm.getAllManagedWindows()
        let w1LowClamp = afterLowClamp.first(where: { $0.id == 101 })!.info.bounds
        let w2LowClamp = afterLowClamp.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1LowClamp.width == 1920 * 0.05, "W1 should be clamped to 5% = 96")
        #expect(w2LowClamp.width == 1920 * 0.95, "W2 should be clamped to 95% = 1824")
        #expect(w1LowClamp.width + w2LowClamp.width == 1920)

        // 6. Absolute clamping below lower bound: ratio 0.01 (must clamp to 0.1 -> fraction 0.05)
        let reqLowAbs = #"{"jsonrpc":"2.0","id":11,"method":"split_ratio","params":{"ratio":0.01}}"#
        let respLowAbs = try IPCSocketClient.send(command: reqLowAbs, socketPath: sockPath)
        #expect(respLowAbs.contains("\"status\":\"ok\""))

        let afterLowAbs = wm.getAllManagedWindows()
        let w1LowAbs = afterLowAbs.first(where: { $0.id == 101 })!.info.bounds
        let w2LowAbs = afterLowAbs.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1LowAbs.width == 96)
        #expect(w2LowAbs.width == 1824)

        // 7. Absolute clamping above upper bound: ratio 5.0 (must clamp to 1.9 -> fraction 0.95)
        let reqHighAbs = #"{"jsonrpc":"2.0","id":12,"method":"split_ratio","params":{"ratio":5.0}}"#
        let respHighAbs = try IPCSocketClient.send(command: reqHighAbs, socketPath: sockPath)
        #expect(respHighAbs.contains("\"status\":\"ok\""))

        let afterHighAbs = wm.getAllManagedWindows()
        let w1HighAbs = afterHighAbs.first(where: { $0.id == 101 })!.info.bounds
        let w2HighAbs = afterHighAbs.first(where: { $0.id == 102 })!.info.bounds
        #expect(w1HighAbs.width == 1824)
        #expect(w2HighAbs.width == 96)

        // 8. Second-child inversion: focusing second child and increasing splitratio grows second child
        wm.handleWindowFocused(windowID: 102)
        let reqReset = #"{"jsonrpc":"2.0","id":13,"method":"split_ratio","params":{"ratio":1.0}}"#
        _ = try IPCSocketClient.send(command: reqReset, socketPath: sockPath)

        let respGrowSecond = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
        #expect(respGrowSecond.contains("\"status\":\"ok\""))

        let afterGrowSecond = wm.getAllManagedWindows()
        let w1Grow = afterGrowSecond.first(where: { $0.id == 101 })!.info.bounds
        let w2Grow = afterGrowSecond.first(where: { $0.id == 102 })!.info.bounds
        #expect(w2Grow.width == 1056, "Focused second child should expand to 1056 (55%)")
        #expect(w1Grow.width == 864, "First child should contract to 864 (45%)")
        #expect(w1Grow.width + w2Grow.width == 1920)
    }

    // MARK: - 2. Special Workspace Toggle & Migration via IPC (Feature 17)

    @Test("Challenger 2: Special workspace migration and toggle operations via JSON-RPC and CLI")
    func testSpecialWorkspaceToggleAndMigrationViaIPC() throws {
        let sockPath = makeTemporarySocketPath()
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let w1 = WindowInfo(id: 201, owningPID: 2000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "NormalApp")
        let w2 = WindowInfo(id: 202, owningPID: 2001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "ScratchTerminal")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowFocused(windowID: 201)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // 1. Move window 202 to special:scratch via JSON-RPC
        let reqMove = #"{"jsonrpc":"2.0","id":1,"method":"move_to_workspace","params":{"workspace":"special:scratch","targetID":202}}"#
        let moveResp = try IPCSocketClient.send(command: reqMove, socketPath: sockPath)
        #expect(moveResp.contains("\"status\":\"ok\""))
        #expect(wm.specialWorkspaceManager.isWindowInSpecialWorkspace(202) == "special:scratch")
        #expect(wm.engine.tree(for: 0).root?.findNode(for: 202) == nil, "Window must be removed from tiling tree")

        // 2. Toggle special workspace open via JSON-RPC
        let reqOpen = #"{"jsonrpc":"2.0","id":2,"method":"toggle_special_workspace","params":{"name":"special:scratch"}}"#
        let openResp = try IPCSocketClient.send(command: reqOpen, socketPath: sockPath)
        #expect(openResp.contains("\"status\":\"ok\""))
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 0) == "special:scratch")
        #expect(wm.currentFocusedWindowID == 202, "Scratchpad window must be focused")

        // 3. Toggle special workspace closed via CLI command
        let closeResp = try IPCSocketClient.send(command: "togglespecialworkspace scratch", socketPath: sockPath)
        #expect(closeResp.contains("\"status\":\"ok\""))
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 0) == nil, "Special workspace must close")
        #expect(wm.currentFocusedWindowID == 201, "Focus must be restored to previous normal window")
    }

    // MARK: - 3. Window Rules v2 Dynamic Injection & Evaluation via IPC (Feature 17)

    @Test("Challenger 3: Window rules v2 dynamic injection, query, and runtime evaluation via IPC")
    func testWindowRulesV2InjectionAndEvaluationViaIPC() throws {
        let sockPath = makeTemporarySocketPath()
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // 1. Inject float rule via CLI command: windowrulev2 "float, title:^Calculator$"
        let addResp1 = try IPCSocketClient.send(
            command: "windowrulev2 \"float, title:^Calculator$\"",
            socketPath: sockPath
        )
        #expect(addResp1.contains("\"status\":\"ok\""))

        // 2. Query rules via get_rules
        let getResp = try IPCSocketClient.send(command: "get_rules", socketPath: sockPath)
        #expect(getResp.contains("\"status\":\"ok\""))
        #expect(getResp.contains("Calculator"))

        // 3. Evaluate rule via WindowRuleV2Engine
        let effects = wm.ruleV2Engine.evaluate(title: "Calculator")
        #expect(effects.floating == true, "Rule effect for Calculator must be floating")

        // 4. Create window matching the injected rule
        let calcWin = WindowInfo(
            id: 301,
            owningPID: 3000,
            level: 0,
            bounds: CGRect(x: 100, y: 100, width: 300, height: 400),
            title: "Calculator"
        )
        wm.handleWindowCreated(window: calcWin)

        let managedCalc = wm.getAllManagedWindows().first(where: { $0.id == 301 })
        #expect(managedCalc != nil)
        #expect(managedCalc?.decision.isFloating == true, "Window matching dynamic rule must be floating")
        #expect(wm.engine.tree(for: 0).root?.findNode(for: 301) == nil, "Floating window must not be inserted into Dwindle tree")
    }

    // MARK: - 4. Niri Ribbon Dynamic Operations via IPC (Feature 17)

    @Test("Challenger 4: Niri column focus, width presets, column movement, consumption and expulsion via IPC")
    func testNiriRibbonDynamicOperationsViaIPC() throws {
        let sockPath = makeTemporarySocketPath()
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, activeLayoutType: .ribbon)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let w1 = WindowInfo(id: 401, owningPID: 4000, level: 0, bounds: CGRect(x: 0, y: 0, width: 960, height: 1080), title: "Col1")
        let w2 = WindowInfo(id: 402, owningPID: 4001, level: 0, bounds: CGRect(x: 960, y: 0, width: 960, height: 1080), title: "Col2")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)

        // Set up 2 distinct columns in the ribbon
        let rib = wm.niriEngine.ribbon(for: 0)
        while !rib.columns.isEmpty {
            rib.removeColumn(at: 0)
        }
        rib.appendColumn(NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 401)]))
        rib.appendColumn(NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 402)]))
        rib.activeColumnIndex = 0
        wm.handleWindowFocused(windowID: 401)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        #expect(rib.columns.count == 2)
        #expect(rib.activeColumnIndex == 0)

        // 1. Focus next column via IPC: focus-col right
        let focusResp = try IPCSocketClient.send(command: "focus-col right", socketPath: sockPath)
        #expect(focusResp.contains("\"status\":\"ok\""))
        #expect(rib.activeColumnIndex == 1)
        #expect(wm.currentFocusedWindowID == 402)

        // 2. Set column width via IPC: set-column-width 2/3
        let widthResp = try IPCSocketClient.send(command: "set-column-width 2/3", socketPath: sockPath)
        #expect(widthResp.contains("\"status\":\"ok\""))
        #expect(rib.columns[1].width == .presetTwoThirds)

        let solvedWidth = wm.niriEngine.solve(workspaceID: 0, displayID: 0)[402]?.width ?? 0
        #expect(abs(solvedWidth - (1920.0 * 2.0 / 3.0)) < 1.0, "Solved width must equal 2/3 of 1920 = 1280")

        // 3. Move column via JSON-RPC: move_column left
        let reqMove = #"{"jsonrpc":"2.0","id":44,"method":"move_column","params":{"direction":"left"}}"#
        let moveResp = try IPCSocketClient.send(command: reqMove, socketPath: sockPath)
        #expect(moveResp.contains("\"status\":\"ok\""))
        #expect(rib.activeColumnIndex == 0)
        #expect(rib.columns[0].windows.first?.id == 402)

        // 4. Consume window into active column: consume-col right
        let consumeResp = try IPCSocketClient.send(command: "consume-col right", socketPath: sockPath)
        #expect(consumeResp.contains("\"status\":\"ok\""))
        #expect(rib.columns.count == 1, "Right column must have merged into active column")
        #expect(rib.columns[0].windows.count == 2, "Merged column must now contain 2 windows")

        // 5. Expel window out into new column: expel-col right
        let expelResp = try IPCSocketClient.send(command: "expel-col right", socketPath: sockPath)
        #expect(expelResp.contains("\"status\":\"ok\""))
        #expect(rib.columns.count == 2, "Column must be split back into 2 columns")
    }

    // MARK: - 5. Dual-Mode Layout Switching via IPC (Feature 17)

    @Test("Challenger 5: Dual-mode layout switching between dwindle and ribbon via IPC")
    func testLayoutModeSwitchingViaIPC() throws {
        let sockPath = makeTemporarySocketPath()
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, activeLayoutType: .dwindle)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let w1 = WindowInfo(id: 501, owningPID: 5000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "AppA")
        let w2 = WindowInfo(id: 502, owningPID: 5001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "AppB")
        let w3 = WindowInfo(id: 503, owningPID: 5002, level: 0, bounds: CGRect(x: 400, y: 400, width: 800, height: 600), title: "AppC")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        #expect(wm.activeLayoutType == .dwindle)

        // 1. Switch to ribbon via CLI: set-layout ribbon
        let switchResp1 = try IPCSocketClient.send(command: "set-layout ribbon", socketPath: sockPath)
        #expect(switchResp1.contains("\"status\":\"ok\""))
        #expect(wm.activeLayoutType == .ribbon)

        // 2. Switch back to dwindle via JSON-RPC: set_layout dwindle
        let reqDwindle = #"{"jsonrpc":"2.0","id":99,"method":"set_layout","params":{"layout":"dwindle"}}"#
        let switchResp2 = try IPCSocketClient.send(command: reqDwindle, socketPath: sockPath)
        #expect(switchResp2.contains("\"status\":\"ok\""))
        #expect(wm.activeLayoutType == .dwindle)

        // 3. Invalid layout name error checking -> -32602
        let badResp = try IPCSocketClient.send(command: "set-layout non_existent_engine", socketPath: sockPath)
        #expect(badResp.contains("\"code\":-32602"))
    }

    // MARK: - 6. Concurrent Request Burst (Stress Verification)

    @Test("Challenger 6: 30 concurrent task group IPC requests complete with zero dropped connections")
    func testConcurrentIPCRequestsBurst() async throws {
        let sockPath = makeTemporarySocketPath()
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 601, owningPID: 6000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Stress1")
        let w2 = WindowInfo(id: 602, owningPID: 6001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Stress2")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowFocused(windowID: 601)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        let clientCount = 30
        let commands = [
            "ping",
            "get_state",
            "get_rules",
            "splitratio +0.01",
            "splitratio -0.01",
            #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"get_state"}"#,
            #"{"jsonrpc":"2.0","id":3,"method":"get_rules"}"#,
            #"{"jsonrpc":"2.0","id":4,"method":"split_ratio","params":{"delta":0.01}}"#,
            "focus right",
            "focus left"
        ]

        let results = try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for i in 0..<clientCount {
                let cmd = commands[i % commands.count]
                let path = sockPath
                group.addTask {
                    let resp = try IPCSocketClient.send(command: cmd, socketPath: path)
                    return (i, resp)
                }
            }

            var collector: [(Int, String)] = []
            for try await item in group {
                collector.append(item)
            }
            return collector
        }

        #expect(results.count == clientCount, "All 30 concurrent requests must complete")
        for (_, resp) in results {
            #expect(!resp.isEmpty, "Response must not be empty")
            #expect(resp.contains("\"status\"") || resp.contains("pong") || resp.contains("activeWorkspaceID"))
        }

        // Post-burst health check
        let finalPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(finalPing.contains("pong") || finalPing.contains("\"status\":\"ok\""))
    }

    // MARK: - 7. Broken Pipe & Oversized Payload Resilience

    @Test("Challenger 7: Broken pipe disconnect during write and oversized 256KB payload handling")
    func testBrokenPipeAndOversizedPayload() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = LiveWindowManager(engine: DwindleLayoutEngine(settings: .default))
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // 1. Broken Pipe: Client connects, sends request, and immediately closes fd without reading
        #if canImport(Darwin)
        let sockFD = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(sockFD >= 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = sockPath.utf8CString
        let maxPathLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxPathLen else { return }

        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            let raw = UnsafeMutableRawPointer(ptr)
            pathBytes.withUnsafeBytes { src in
                raw.copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(sockFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if connectRes == 0 {
            let msg = "get_state\n"
            _ = msg.utf8CString.withUnsafeBufferPointer { p in
                Darwin.write(sockFD, p.baseAddress!, p.count - 1)
            }
            // Abrupt close causing broken pipe when server writes response
            Darwin.close(sockFD)
        }
        #endif

        // Verify server survives broken pipe and serves honest client
        Thread.sleep(forTimeInterval: 0.05)
        let honestPing = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(honestPing.contains("pong") || honestPing.contains("\"status\":\"ok\""))

        // 2. Oversized Payload: Send 256KB payload to server
        let oversizedGarbage = "{\"jsonrpc\":\"2.0\",\"id\":999,\"method\":\"add_rule\",\"params\":{\"rule\":\"" + String(repeating: "A", count: 262144) + "\"}}\n"
        do {
            let oversizedResp = try IPCSocketClient.send(command: oversizedGarbage, socketPath: sockPath)
            #expect(!oversizedResp.isEmpty)
            // Must return either a parse error (-32700) or error response without crashing
            #expect(oversizedResp.contains("\"error\"") || oversizedResp.contains("\"code\":-32700") || oversizedResp.contains("\"code\":-32602"))
        } catch let err as POSIXError {
            #expect(err.code == .EPIPE || err.code == .ECONNRESET)
        }

        // Verify server remains healthy after oversized payload
        let postOversizePing = try IPCSocketClient.send(command: "ping", socketPath: sockPath)
        #expect(postOversizePing.contains("pong") || postOversizePing.contains("\"status\":\"ok\""))
    }

    // MARK: - 8. Single-Window & Empty Workspace Safety (Feature 18)

    @Test("Challenger 8: Single-window and empty workspaces safely handle splitratio commands without crashing or corrupting frames")
    func testSingleWindowAndEmptyWorkspaceSplitRatioSafety() throws {
        let sockPath = makeTemporarySocketPath()
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let engine = DwindleLayoutEngine(settings: settings)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // 1. Empty workspace: splitratio commands must safely return noop without crash
        let emptyResp1 = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
        #expect(emptyResp1.contains("\"status\":\"noop\""))

        let emptyResp2 = try IPCSocketClient.send(
            command: #"{"jsonrpc":"2.0","id":80,"method":"split_ratio","params":{"ratio":0.6}}"#,
            socketPath: sockPath
        )
        #expect(emptyResp2.contains("\"status\":\"noop\""))

        // 2. Single-window workspace: window fills display
        let wSolo = WindowInfo(id: 701, owningPID: 7000, level: 0, bounds: CGRect(x: 50, y: 50, width: 600, height: 400), title: "Solo")
        wm.handleWindowCreated(window: wSolo)
        wm.handleWindowFocused(windowID: 701)

        let initialFrame = wm.getAllManagedWindows().first(where: { $0.id == 701 })!.info.bounds
        #expect(initialFrame == CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // 3. splitratio +0.1 on single window
        let soloResp1 = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
        #expect(soloResp1.contains("\"status\":\"noop\""))
        let frameAfter1 = wm.getAllManagedWindows().first(where: { $0.id == 701 })!.info.bounds
        #expect(frameAfter1 == CGRect(x: 0, y: 0, width: 1920, height: 1080), "Single window frame must remain full display bounds")

        // 4. splitratio -0.1 on single window
        let soloResp2 = try IPCSocketClient.send(command: "splitratio -0.1", socketPath: sockPath)
        #expect(soloResp2.contains("\"status\":\"noop\""))
        let frameAfter2 = wm.getAllManagedWindows().first(where: { $0.id == 701 })!.info.bounds
        #expect(frameAfter2 == CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // 5. Absolute splitratio 0.6 on single window
        let soloResp3 = try IPCSocketClient.send(
            command: #"{"jsonrpc":"2.0","id":81,"method":"split_ratio","params":{"ratio":0.6}}"#,
            socketPath: sockPath
        )
        #expect(soloResp3.contains("\"status\":\"noop\""))
        let frameAfter3 = wm.getAllManagedWindows().first(where: { $0.id == 701 })!.info.bounds
        #expect(frameAfter3 == CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // 6. Extreme clamping splitratio +10.0 and -10.0 on single window
        let soloResp4 = try IPCSocketClient.send(command: "splitratio +10.0", socketPath: sockPath)
        #expect(soloResp4.contains("\"status\":\"noop\""))
        let soloResp5 = try IPCSocketClient.send(command: "splitratio -10.0", socketPath: sockPath)
        #expect(soloResp5.contains("\"status\":\"noop\""))
        let frameAfter5 = wm.getAllManagedWindows().first(where: { $0.id == 701 })!.info.bounds
        #expect(frameAfter5 == CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    // MARK: - 9. Multi-Window Nested Dwindle BSP Split Geometry (Feature 18)

    @Test("Challenger 9: Multi-window nested Dwindle BSP splits maintain proportional frame integrity across hierarchy")
    func testMultiWindowNestedSplitRatioProportionalGeometry() throws {
        let sockPath = makeTemporarySocketPath()
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let engine = DwindleLayoutEngine(settings: settings)
        let wm = LiveWindowManager(engine: engine)
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        wm.setDisplayTilingArea(displayBounds, for: 0)

        let w1 = WindowInfo(id: 801, owningPID: 8000, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "W1")
        let w2 = WindowInfo(id: 802, owningPID: 8001, level: 0, bounds: CGRect(x: 400, y: 0, width: 400, height: 400), title: "W2")
        let w3 = WindowInfo(id: 803, owningPID: 8002, level: 0, bounds: CGRect(x: 800, y: 0, width: 400, height: 400), title: "W3")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)

        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)
        try server.start()
        defer { server.stop() }

        // Initial 3-window layout:
        // W1 is left half (960 x 1080)
        // Right half (960 x 1080) is split between W2 and W3 (each 960 x 540)
        let initialWindows = wm.getAllManagedWindows()
        let initialW1 = initialWindows.first(where: { $0.id == 801 })!.info.bounds
        let initialW2 = initialWindows.first(where: { $0.id == 802 })!.info.bounds
        let initialW3 = initialWindows.first(where: { $0.id == 803 })!.info.bounds

        #expect(initialW1.width == 960)
        #expect(initialW1.height == 1080)
        #expect(initialW2.width == 960)
        #expect(initialW3.width == 960)
        #expect(initialW2.height == 540)
        #expect(initialW3.height == 540)

        // Adjust inner split on W2: splitratio +0.1 on W2 (first child of inner vertical split)
        // Inner height is 1080: W2 fraction becomes 0.55 -> 594, W3 becomes 486
        wm.handleWindowFocused(windowID: 802)
        let innerResp = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
        #expect(innerResp.contains("\"status\":\"ok\""))

        let afterInner = wm.getAllManagedWindows()
        let w1AfterInner = afterInner.first(where: { $0.id == 801 })!.info.bounds
        let w2AfterInner = afterInner.first(where: { $0.id == 802 })!.info.bounds
        let w3AfterInner = afterInner.first(where: { $0.id == 803 })!.info.bounds

        #expect(w1AfterInner.width == 960, "W1 frame must be untouched by inner split changes")
        #expect(w1AfterInner.height == 1080)
        #expect(w2AfterInner.height == 594, "W2 height should expand to 55% of 1080 = 594")
        #expect(w3AfterInner.height == 486, "W3 height should shrink to 45% of 1080 = 486")
        #expect(w2AfterInner.height + w3AfterInner.height == 1080)

        // Adjust outer split on W1: splitratio +0.1 on W1
        // Root horizontal split expands W1 to 55% = 1056, right container shrinks to 45% = 864
        wm.handleWindowFocused(windowID: 801)
        let outerResp = try IPCSocketClient.send(command: "splitratio +0.1", socketPath: sockPath)
        #expect(outerResp.contains("\"status\":\"ok\""))

        let afterOuter = wm.getAllManagedWindows()
        let w1AfterOuter = afterOuter.first(where: { $0.id == 801 })!.info.bounds
        let w2AfterOuter = afterOuter.first(where: { $0.id == 802 })!.info.bounds
        let w3AfterOuter = afterOuter.first(where: { $0.id == 803 })!.info.bounds

        #expect(w1AfterOuter.width == 1056, "W1 should expand to 55% = 1056")
        #expect(w2AfterOuter.width == 864, "W2 width should shrink to 864")
        #expect(w3AfterOuter.width == 864, "W3 width should shrink to 864")
        #expect(w1AfterOuter.width + w2AfterOuter.width == 1920)
        #expect(w2AfterOuter.height == 594, "Inner vertical proportions preserved")
        #expect(w3AfterOuter.height == 486, "Inner vertical proportions preserved")
    }
}
