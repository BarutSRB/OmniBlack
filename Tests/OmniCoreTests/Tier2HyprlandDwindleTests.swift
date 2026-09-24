import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Tier 2: Hyprland Dwindle Operations Tests")
struct Tier2HyprlandDwindleTests {

    private func makeWindow(id: UInt32, bounds: CGRect = .zero, title: String? = nil) -> WindowInfo {
        WindowInfo(id: id, owningPID: 1000, level: 0, bounds: bounds, title: title ?? "Window \(id)")
    }

    private func makeRawDict(
        wid: UInt32,
        pid: Int32 = 1000,
        layer: Int32 = 0,
        bounds: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600),
        owner: String = "TestApp",
        alpha: Double = 1.0
    ) -> [String: Any] {
        [
            kCGWindowNumber as String: wid,
            kCGWindowOwnerPID as String: pid,
            kCGWindowLayer as String: layer,
            kCGWindowBounds as String: bounds.dictionaryRepresentation,
            kCGWindowOwnerName as String: owner,
            kCGWindowAlpha as String: alpha,
            kCGWindowIsOnscreen as String: true
        ]
    }

    // MARK: - 1. SwapSplit

    @Test("swapsplit swaps firstChild and secondChild and inverts splitRatio in DwindleTree")
    func testSwapSplitInTree() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        settings.defaultSplitRatio = 1.2 // 60% first, 40% second
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        let initialSolved = tree.solve(in: area)

        let node1 = tree.node(for: 1)!
        let parent = node1.parent!
        #expect(parent.firstChild?.windowID == 1)
        #expect(parent.secondChild?.windowID == 2)
        #expect(abs(parent.splitRatio - 1.2) < 0.001)

        let initialFrame1 = initialSolved[1]!
        let initialFrame2 = initialSolved[2]!
        #expect(initialFrame1.minX < initialFrame2.minX)

        // Perform swapsplit on window 1
        let success = tree.swapSplit(windowID: 1)
        #expect(success == true)

        #expect(parent.firstChild?.windowID == 2)
        #expect(parent.secondChild?.windowID == 1)
        // Split ratio should be inverted
        #expect(abs(parent.splitRatio - (1.0 / 1.2)) < 0.01)

        let afterSolved = tree.solve(in: area)
        let afterFrame1 = afterSolved[1]!
        let afterFrame2 = afterSolved[2]!

        // Window 2 is now firstChild (on the left), Window 1 is secondChild (on the right)
        #expect(afterFrame2.minX < afterFrame1.minX)
        let expectedWidth2 = 1000.0 * (parent.splitRatio / 2.0)
        let expectedWidth1 = 1000.0 * (1.0 - parent.splitRatio / 2.0)
        #expect(abs(afterFrame2.width - expectedWidth2) < 1.0)
        #expect(abs(afterFrame1.width - expectedWidth1) < 1.0)
    }

    @Test("swapsplit on single window without parent returns false")
    func testSwapSplitSingleWindow() {
        let tree = DwindleTree()
        tree.insert(window: makeWindow(id: 1))
        #expect(tree.swapSplit(windowID: 1) == false)
        #expect(tree.swapSplit(windowID: 999) == false)
    }

    @Test("swapsplit via DwindleLayoutEngine and LiveWindowManager")
    func testSwapSplitEngineAndManager() {
        let engine = DwindleLayoutEngine()
        let lwm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 10, owner: "Editor"),
            makeRawDict(wid: 20, owner: "Terminal")
        ], animated: false)

        #expect(lwm.handleSwapSplit(windowID: 10, animated: false) == true)
        let tree = engine.tree(for: 0)
        let node10 = tree.node(for: 10)!
        #expect(node10.isSecondChild == true)
    }

    // MARK: - 2. RotateSplit

    @Test("rotatesplit rotates split orientation between horizontal and vertical")
    func testRotateSplit() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        settings.defaultSplitRatio = 1.0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        let node1 = tree.node(for: 1)!
        let parent = node1.parent!
        #expect(parent.splitType == .horizontal)

        // 1. Clockwise rotation: Horizontal -> Vertical (no swap)
        #expect(tree.rotateSplit(windowID: 1, clockwise: true) == true)
        #expect(parent.splitType == .vertical)
        #expect(parent.firstChild?.windowID == 1)
        #expect(parent.secondChild?.windowID == 2)

        let solvedV = tree.solve(in: area)
        #expect(solvedV[1]!.minY < solvedV[2]!.minY) // Window 1 is on top

        // 2. Clockwise rotation: Vertical -> Horizontal (swaps children)
        #expect(tree.rotateSplit(windowID: 1, clockwise: true) == true)
        #expect(parent.splitType == .horizontal)
        #expect(parent.firstChild?.windowID == 2)
        #expect(parent.secondChild?.windowID == 1)

        let solvedH2 = tree.solve(in: area)
        #expect(solvedH2[2]!.minX < solvedH2[1]!.minX) // Window 2 is on the left

        // 3. Counter-Clockwise rotation: Horizontal -> Vertical (swaps children)
        #expect(tree.rotateSplit(windowID: 1, clockwise: false) == true)
        #expect(parent.splitType == .vertical)
        #expect(parent.firstChild?.windowID == 1)
        #expect(parent.secondChild?.windowID == 2)

        // 4. Counter-Clockwise rotation: Vertical -> Horizontal (no swap)
        #expect(tree.rotateSplit(windowID: 1, clockwise: false) == true)
        #expect(parent.splitType == .horizontal)
        #expect(parent.firstChild?.windowID == 1)
        #expect(parent.secondChild?.windowID == 2)
    }

    @Test("4 consecutive clockwise rotations return exactly to initial tree state")
    func testRotateSplit360Cycle() {
        let tree = DwindleTree()
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        let initial = tree.solve(in: area)

        for _ in 0..<4 {
            #expect(tree.rotateSplit(windowID: 1, clockwise: true) == true)
        }

        let after360 = tree.solve(in: area)
        #expect(abs(initial[1]!.minX - after360[1]!.minX) < 1.0)
        #expect(abs(initial[1]!.minY - after360[1]!.minY) < 1.0)
        #expect(abs(initial[2]!.minX - after360[2]!.minX) < 1.0)
        #expect(abs(initial[2]!.minY - after360[2]!.minY) < 1.0)
    }

    // MARK: - 3. MoveToRoot

    @Test("movetoroot detaches nested window and promotes to primary root branch")
    func testMoveToRoot() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        settings.defaultSplitRatio = 1.0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        // Insert 3 windows forming a spiral tree:
        // Root (H)
        //   ├── Node 1
        //   └── Split (V)
        //         ├── Node 2
        //         └── Node 3
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 3))
        let initialSolved = tree.solve(in: area)

        #expect(tree.count == 3)
        let node3 = tree.node(for: 3)!
        #expect(node3.parent !== tree.root) // Node 3 is deeply nested

        // Initial frame of window 3 occupies quarter screen
        #expect(initialSolved[3]!.width <= 501)
        #expect(initialSolved[3]!.height <= 501)

        // Move window 3 to root
        let ok = tree.moveToRoot(windowID: 3)
        #expect(ok == true)

        let root = tree.root!
        #expect(root.firstChild?.windowID == 3 || root.secondChild?.windowID == 3)

        let afterSolved = tree.solve(in: area)
        let frame3 = afterSolved[3]!

        // Window 3 is now a primary branch taking half the screen
        #expect(abs(frame3.width - 500.0) < 1.0 || abs(frame3.height - 500.0) < 1.0)
        #expect(tree.count == 3)
    }

    @Test("movetoroot on single window or existing root child is a clean no-op")
    func testMoveToRootEdgeCases() {
        let tree = DwindleTree()
        tree.insert(window: makeWindow(id: 1))
        #expect(tree.moveToRoot(windowID: 1) == true)

        tree.insert(window: makeWindow(id: 2))
        // Window 2 is already a direct child of root
        #expect(tree.moveToRoot(windowID: 2) == true)
        #expect(tree.moveToRoot(windowID: 999) == false)
    }

    // MARK: - 4. Preselection

    @Test("preselect dictates split orientation and child placement on next insert")
    func testPreselectDirections() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        // Test 1: preselect .left (new window should be placed on the left / firstChild)
        do {
            let tree = DwindleTree()
            tree.settings.innerGap = 0
            tree.settings.outerGap = 0
            tree.insert(window: makeWindow(id: 1))
            _ = tree.solve(in: area)

            tree.preselect(direction: .left, windowID: 1)
            #expect(tree.preselection(for: 1) == .left)

            tree.insert(window: makeWindow(id: 2))
            let solved = tree.solve(in: area)

            // Window 2 on left (minX == 0), Window 1 on right (minX == 500)
            #expect(solved[2]!.minX < solved[1]!.minX)
            #expect(tree.preselection(for: 1) == nil) // Consumed
        }

        // Test 2: preselect .right (new window should be placed on the right / secondChild)
        do {
            let tree = DwindleTree()
            tree.settings.innerGap = 0
            tree.settings.outerGap = 0
            tree.insert(window: makeWindow(id: 1))
            _ = tree.solve(in: area)

            tree.preselect(direction: .right, windowID: 1)
            tree.insert(window: makeWindow(id: 2))
            let solved = tree.solve(in: area)

            #expect(solved[1]!.minX < solved[2]!.minX)
        }

        // Test 3: preselect .up (new window placed on top / firstChild)
        do {
            let tree = DwindleTree()
            tree.settings.innerGap = 0
            tree.settings.outerGap = 0
            tree.insert(window: makeWindow(id: 1))
            _ = tree.solve(in: area)

            tree.preselect(direction: .up, windowID: 1)
            tree.insert(window: makeWindow(id: 2))
            let solved = tree.solve(in: area)

            #expect(solved[2]!.minY < solved[1]!.minY)
        }

        // Test 4: preselect .down (new window placed on bottom / secondChild)
        do {
            let tree = DwindleTree()
            tree.settings.innerGap = 0
            tree.settings.outerGap = 0
            tree.insert(window: makeWindow(id: 1))
            _ = tree.solve(in: area)

            tree.preselect(direction: .down, windowID: 1)
            tree.insert(window: makeWindow(id: 2))
            let solved = tree.solve(in: area)

            #expect(solved[1]!.minY < solved[2]!.minY)
        }
    }

    @Test("clearPreselection cancels pending direction")
    func testClearPreselection() {
        let tree = DwindleTree()
        tree.insert(window: makeWindow(id: 1))
        tree.preselect(direction: .up, windowID: 1)
        #expect(tree.preselection(for: 1) == .up)

        tree.clearPreselection(windowID: 1)
        #expect(tree.preselection(for: 1) == nil)
    }

    // MARK: - 5. IPC Server Protocol Tests

    @Test("IPCSocketServer handles Tier 2 JSON-RPC commands and raw tokens")
    func testIPCServerTier2Commands() {
        let engine = DwindleLayoutEngine()
        let lwm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 100, owner: "App1"),
            makeRawDict(wid: 200, owner: "App2")
        ], animated: false)
        lwm.handleWindowFocused(wid: 100)

        let server = IPCSocketServer(socketPath: "/tmp/test_omniblack_tier2.sock", windowManager: lwm)

        // 1. swapsplit
        let respSwap = server.execute(request: IPCRequest(command: "swapsplit", id: .int(1), jsonrpc: "2.0"))
        #expect(respSwap.contains("\"status\":\"ok\""))

        // 2. rotatesplit
        let respRotate = server.execute(request: IPCRequest(command: "rotatesplit", clockwise: true, id: .int(2), jsonrpc: "2.0"))
        #expect(respRotate.contains("\"status\":\"ok\""))

        // 3. movetoroot
        let respRoot = server.execute(request: IPCRequest(command: "movetoroot", targetID: 100, id: .int(3), jsonrpc: "2.0"))
        #expect(respRoot.contains("\"status\":\"ok\""))

        // 4. preselect
        let respPre = server.execute(request: IPCRequest(command: "preselect", direction: "right", id: .int(4), jsonrpc: "2.0"))
        #expect(respPre.contains("\"status\":\"ok\""))

        // 5. Bogus window ID returns -32602
        let respBogus = server.execute(request: IPCRequest(command: "swapsplit", targetID: 999999, id: .int(5), jsonrpc: "2.0"))
        #expect(respBogus.contains("\"code\":-32602"))
        #expect(respBogus.contains("Window 999999 not found"))
    }

    // MARK: - 6. Robustness & Challenger Invariants

    @Test("movetoroot extracts window from tabbed group and creates primary branch")
    func testMoveToRootOnTabbedWindow() {
        let tree = DwindleTree()
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        // Tab window 2 into window 1
        #expect(tree.groupIntoTab(windowID: 2, targetID: 1) == true)
        #expect(tree.isTabbed(windowID: 1) == true)
        #expect(tree.count == 1) // 1 leaf node containing both tabs
        #expect(tree.allWindowIDs().count == 2)
        #expect(tree.root?.isLeaf == true) // Root is a single tabbed leaf holding 1 and 2

        // Move window 2 to root
        #expect(tree.moveToRoot(windowID: 2) == true)
        #expect(tree.count == 2) // Now 2 leaf nodes in container root!
        #expect(tree.allWindowIDs().count == 2)
        #expect(tree.root?.isContainer == true) // Root is now a container!
        #expect(tree.root?.firstChild?.windowID == 2 || tree.root?.secondChild?.windowID == 2)
        #expect(tree.isTabbed(windowID: 1) == false)
        #expect(tree.isTabbed(windowID: 2) == false)
    }

    @Test("clearPreselection without windowID clears all preselection across the tree")
    func testClearPreselectionGlobal() {
        let tree = DwindleTree()
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        tree.insert(window: makeWindow(id: 1))
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        tree.preselect(direction: .left, windowID: 1)
        tree.preselect(direction: .up, windowID: 2)
        tree.pendingPreselection = .down

        #expect(tree.preselection(for: 1) == .left)
        #expect(tree.preselection(for: 2) == .up)

        tree.clearPreselection(windowID: nil)

        #expect(tree.preselection(for: 1) == nil)
        #expect(tree.preselection(for: 2) == nil)
        #expect(tree.pendingPreselection == nil)
    }

    @Test("swapSplit and rotateSplit guard against near-zero splitRatio without division by zero")
    func testZeroSplitRatioGuards() {
        let tree = DwindleTree()
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        tree.insert(window: makeWindow(id: 1))
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        let node1 = tree.node(for: 1)!
        let parent = node1.parent!
        parent.splitRatio = 0.0001 // Artificially small ratio

        #expect(tree.swapSplit(windowID: 1) == true)
        #expect(parent.splitRatio >= 0.1 && parent.splitRatio <= 1.9)

        parent.splitRatio = 0.0001
        #expect(tree.rotateSplit(windowID: 1, clockwise: true) == true)
        #expect(parent.splitRatio >= 0.1 && parent.splitRatio <= 1.9)
    }

    @Test("IPCSocketServer handles clear_preselect and preselect clear")
    func testIPCSocketServerClearPreselect() {
        let engine = DwindleLayoutEngine()
        let lwm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 100, owner: "App1"),
            makeRawDict(wid: 200, owner: "App2")
        ], animated: false)
        lwm.handleWindowFocused(wid: 100)

        let server = IPCSocketServer(socketPath: "/tmp/test_omniblack_tier2_clear.sock", windowManager: lwm)

        // 1. Preselect right
        _ = server.execute(request: IPCRequest(command: "preselect", direction: "right", id: .int(1), jsonrpc: "2.0"))
        #expect(engine.preselection(for: 100, workspaceID: 0) == .right)

        // 2. clear_preselect
        let respClear = server.execute(request: IPCRequest(command: "clear_preselect", id: .int(2), jsonrpc: "2.0"))
        #expect(respClear.contains("\"status\":\"ok\""))
        #expect(respClear.contains("\"action\":\"clear_preselect\""))
        #expect(engine.preselection(for: 100, workspaceID: 0) == nil)

        // 3. preselect clear
        _ = server.execute(request: IPCRequest(command: "preselect", direction: "down", id: .int(3), jsonrpc: "2.0"))
        #expect(engine.preselection(for: 100, workspaceID: 0) == .down)
        let respPreClear = server.execute(request: IPCRequest(command: "preselect", direction: "clear", id: .int(4), jsonrpc: "2.0"))
        #expect(respPreClear.contains("\"status\":\"ok\""))
        #expect(engine.preselection(for: 100, workspaceID: 0) == nil)
    }

    @Test("Tier 2 LiveWindowManager operations reject when ribbon layout is active")
    func testTier2LayoutTypeGuard() {
        let engine = DwindleLayoutEngine()
        let niriEngine = NiriLayoutEngine()
        let lwm = LiveWindowManager(
            engine: engine,
            niriEngine: niriEngine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 10, owner: "App1"),
            makeRawDict(wid: 20, owner: "App2")
        ], animated: false)

        lwm.setLayoutType(.ribbon)

        #expect(lwm.handleSwapSplit(windowID: 10, animated: false) == false)
        #expect(lwm.handleRotateSplit(windowID: 10, animated: false) == false)
        #expect(lwm.handleMoveToRoot(windowID: 10, animated: false) == false)
    }
}
