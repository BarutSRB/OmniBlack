import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Tier 3: Niri Layout Operations Tests")
struct Tier3NiriLayoutTests {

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

    // MARK: - 1. In-Place Window Swapping

    @Test("swapWindowInPlace swaps target window with active tile in adjacent column in-place")
    func testSwapWindowInPlaceBasic() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let rib = engine.ribbon(for: 0)

        // Col 0: Windows 1, 2. Col 1: Windows 3, 4
        var col0 = NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 1), NiriWindowNode(id: 2)])
        var col1 = NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 3), NiriWindowNode(id: 4)])
        col0.activeTileIndex = 0 // W1 is active in Col 0
        col1.activeTileIndex = 0 // W3 is active in Col 1

        rib.appendColumn(col0)
        rib.appendColumn(col1)
        rib.focusColumn(index: 0)

        #expect(rib.columns[0].windows.map(\.id) == [1, 2])
        #expect(rib.columns[1].windows.map(\.id) == [3, 4])

        // Swap W1 right into Col 1
        let ok = engine.swapWindowInPlace(windowID: 1, direction: .right, in: 0)
        #expect(ok == true)

        // Col 0 now has [3, 2], Col 1 now has [1, 4]
        #expect(rib.columns[0].windows.map(\.id) == [3, 2])
        #expect(rib.columns[1].windows.map(\.id) == [1, 4])

        // Focus tracks moved window into Col 1
        #expect(rib.activeColumnIndex == 1)
        #expect(rib.columns[1].activeTileIndex == 0)

        // Swap W1 back left into Col 0
        let okBack = engine.swapWindowInPlace(windowID: 1, direction: .left, in: 0)
        #expect(okBack == true)

        // Original positions restored
        #expect(rib.columns[0].windows.map(\.id) == [1, 2])
        #expect(rib.columns[1].windows.map(\.id) == [3, 4])
        #expect(rib.activeColumnIndex == 0)
    }

    @Test("swapWindowInPlace boundary checks and invalid directions return false")
    func testSwapWindowInPlaceBoundaries() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let rib = engine.ribbon(for: 0)

        rib.appendColumn(NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 10)]))
        rib.appendColumn(NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 20)]))

        // Swap Col 0 left -> out of bounds
        #expect(engine.swapWindowInPlace(windowID: 10, direction: .left, in: 0) == false)

        // Swap Col 1 right -> out of bounds
        #expect(engine.swapWindowInPlace(windowID: 20, direction: .right, in: 0) == false)

        // Vertical directions are invalid for in-place column swaps
        #expect(engine.swapWindowInPlace(windowID: 10, direction: .up, in: 0) == false)
        #expect(engine.swapWindowInPlace(windowID: 10, direction: .down, in: 0) == false)

        // Non-existent window
        #expect(engine.swapWindowInPlace(windowID: 9999, direction: .right, in: 0) == false)
    }

    // MARK: - 2. Column Maximization

    @Test("maximizeColumn toggles active column between saved width and full viewport width")
    func testMaximizeColumn() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let rib = engine.ribbon(for: 0)

        rib.appendColumn(NiriColumn(width: .presetOneThird, windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .presetOneThird, windows: [NiriWindowNode(id: 2)]))
        rib.focusColumn(index: 0)

        #expect(rib.columns[0].isMaximized == false)
        #expect(rib.columns[0].width == .presetOneThird)

        // 1. Maximize active column
        #expect(engine.maximizeColumn(workspaceID: 0) == true)
        #expect(rib.columns[0].isMaximized == true)
        #expect(rib.columns[0].width == .proportion(1.0))
        #expect(rib.columns[0].unmaximizedWidth == .presetOneThird)

        // 2. Unmaximize restores saved width
        #expect(engine.maximizeColumn(workspaceID: 0) == true)
        #expect(rib.columns[0].isMaximized == false)
        #expect(rib.columns[0].width == .presetOneThird)
        #expect(rib.columns[0].unmaximizedWidth == nil)
    }

    // MARK: - 3. Expand Column to Available Width

    @Test("expandColumnToAvailableWidth calculates remaining width from visible neighbors")
    func testExpandColumnToAvailableWidth() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 20.0))
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        engine.setDisplayArea(area, for: 0)

        let rib = engine.ribbon(for: 0)
        rib.appendColumn(NiriColumn(width: .fixed(600.0), windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .fixed(400.0), windows: [NiriWindowNode(id: 2)]))
        rib.focusColumn(index: 1)

        // Both columns fit in 1920 viewport (600 + 20 + 400 = 1020 <= 1920)
        // Col 0 is visible alongside active Col 1.
        // Available width for Col 1 = 1920 - 600 - 20 (gap) = 1300.0
        #expect(engine.expandColumnToAvailableWidth(workspaceID: 0, displayID: 0) == true)

        if case let .fixed(expandedW) = rib.columns[1].width {
            #expect(abs(expandedW - 1300.0) < 1.0)
        } else {
            Issue.record("Expected .fixed width on expanded column")
        }
    }

    @Test("expandColumnToAvailableWidth on single column sets full proportion")
    func testExpandColumnSingleColumnFallback() {
        let engine = NiriLayoutEngine()
        let rib = engine.ribbon(for: 0)
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 1)]))

        #expect(engine.expandColumnToAvailableWidth(workspaceID: 0, displayID: 0) == true)
        #expect(rib.columns[0].width == .proportion(1.0))
    }

    // MARK: - 4. Camera Centering

    @Test("centerColumn centers active column in viewport")
    func testCenterColumn() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0, centerMode: .never))
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        engine.setDisplayArea(area, for: 0)

        let rib = engine.ribbon(for: 0)
        rib.appendColumn(NiriColumn(width: .fixed(400.0), windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .fixed(400.0), windows: [NiriWindowNode(id: 2)]))
        rib.appendColumn(NiriColumn(width: .fixed(400.0), windows: [NiriWindowNode(id: 3)]))

        // Focus middle column (Col 1, world X = 400, width = 400)
        rib.focusColumn(index: 1)

        #expect(engine.centerColumn(workspaceID: 0, displayID: 0) == true)

        let solved = engine.solve(workspaceID: 0, displayID: 0)
        let frame2 = solved[2]!
        // When centered in 1000pt viewport: (1000 - 400) / 2 = 300.0
        #expect(abs(frame2.minX - 300.0) < 1.0)
        #expect(abs(frame2.maxX - 700.0) < 1.0)
    }

    @Test("centerVisibleColumns centers cluster of visible columns in viewport")
    func testCenterVisibleColumns() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0, centerMode: .never))
        let area = CGRect(x: 0, y: 0, width: 1200, height: 1000)
        engine.setDisplayArea(area, for: 0)

        let rib = engine.ribbon(for: 0)
        // Two columns of 400pt each = 800pt cluster < 1200pt viewport
        rib.appendColumn(NiriColumn(width: .fixed(400.0), windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .fixed(400.0), windows: [NiriWindowNode(id: 2)]))
        rib.focusColumn(index: 0)

        #expect(engine.centerVisibleColumns(workspaceID: 0, displayID: 0) == true)

        let solved = engine.solve(workspaceID: 0, displayID: 0)
        let frame1 = solved[1]!
        let frame2 = solved[2]!

        // Combined cluster is 800pt. Centered in 1200pt: left margin = (1200 - 800) / 2 = 200.0
        #expect(abs(frame1.minX - 200.0) < 1.0)
        #expect(abs(frame2.maxX - 1000.0) < 1.0)
    }

    // MARK: - 5. Window Height Adjustment and Reset

    @Test("setWindowHeight and resetWindowHeight dynamically manipulate tile height")
    func testSetAndResetWindowHeight() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        engine.setDisplayArea(area, for: 0)

        let rib = engine.ribbon(for: 0)
        let w1 = NiriWindowNode(id: 1, minHeight: 100, maxHeight: 800)
        let w2 = NiriWindowNode(id: 2)
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [w1, w2]))

        // Initial solve: 2 windows in 1000pt height = 500pt each
        let solvedInitial = engine.solve(workspaceID: 0, displayID: 0)
        #expect(abs(solvedInitial[1]!.height - 500.0) < 1.0)
        #expect(abs(solvedInitial[2]!.height - 500.0) < 1.0)

        // Increase W1 height by +150pt
        #expect(engine.setWindowHeight(windowID: 1, delta: 150.0, in: 0, displayID: 0) == true)
        #expect(rib.columns[0].windows[0].fixedHeight == 650.0)

        let solvedModified = engine.solve(workspaceID: 0, displayID: 0)
        #expect(abs(solvedModified[1]!.height - 650.0) < 1.0)
        #expect(abs(solvedModified[2]!.height - 350.0) < 1.0)

        // Reset W1 height to proportional auto
        #expect(engine.resetWindowHeight(windowID: 1, in: 0) == true)
        #expect(rib.columns[0].windows[0].fixedHeight == nil)

        let solvedReset = engine.solve(workspaceID: 0, displayID: 0)
        #expect(abs(solvedReset[1]!.height - 500.0) < 1.0)
        #expect(abs(solvedReset[2]!.height - 500.0) < 1.0)
    }

    // MARK: - 6. LiveWindowManager & IPC Integration

    @Test("LiveWindowManager delegates Tier 3 operations in ribbon layout mode")
    func testLiveWindowManagerTier3Operations() {
        let niriEngine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let lwm = LiveWindowManager(
            niriEngine: niriEngine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)
        lwm.setLayoutType(.ribbon)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 10, owner: "Editor"),
            makeRawDict(wid: 20, owner: "Terminal")
        ], animated: false)

        lwm.handleWindowFocused(wid: 10)

        // Expel window 20 to create a second column
        #expect(niriEngine.expelWindow(direction: .right, workspaceID: 0) == true)
        let rib = niriEngine.ribbon(for: 0)
        #expect(rib.columns.count == 2)

        // 1. In-place swap (window 10 is in Col 1, swap left into Col 0)
        #expect(lwm.handleSwapWindowInPlace(direction: .left, windowID: 10, animated: false) == true)

        // 2. Maximize column
        #expect(lwm.maximizeColumn(animated: false) == true)

        // 3. Expand column
        #expect(lwm.expandColumnToAvailableWidth(animated: false) == true)

        // 4. Center column
        #expect(lwm.centerColumn(animated: false) == true)

        // 5. Center visible columns
        #expect(lwm.centerVisibleColumns(animated: false) == true)

        // 6. Set window height
        #expect(lwm.setWindowHeight(windowID: 10, delta: 50.0, animated: false) == true)

        // 7. Reset window height
        #expect(lwm.resetWindowHeight(windowID: 10, animated: false) == true)
    }

    @Test("IPCSocketServer handles Tier 3 JSON-RPC commands and raw tokens")
    func testIPCSocketServerTier3Commands() {
        let niriEngine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let lwm = LiveWindowManager(
            niriEngine: niriEngine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)
        lwm.setLayoutType(.ribbon)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 100, owner: "App1"),
            makeRawDict(wid: 200, owner: "App2")
        ], animated: false)
        lwm.handleWindowFocused(wid: 100)

        // Expel window 200 to second column
        _ = niriEngine.expelWindow(direction: .right, workspaceID: 0)

        let server = IPCSocketServer(socketPath: "/tmp/test_omniblack_tier3.sock", windowManager: lwm)

        // 1. swap_window_in_place (window 100 in Col 1 swaps left into Col 0)
        let respSwap = server.execute(request: IPCRequest(command: "swap_window_in_place", direction: "left", id: .int(1), jsonrpc: "2.0"))
        #expect(respSwap.contains("\"status\":\"ok\""))

        // 1b. swap_window_in_place invalid direction -> -32602
        let respSwapInvalid = server.execute(request: IPCRequest(command: "swap_window_in_place", direction: "up", id: .int(101), jsonrpc: "2.0"))
        #expect(respSwapInvalid.contains("\"code\":-32602"))

        // 2. maximize_column
        let respMax = server.execute(request: IPCRequest(command: "maximize_column", id: .int(2), jsonrpc: "2.0"))
        #expect(respMax.contains("\"status\":\"ok\""))

        // 3. expand_column
        let respExp = server.execute(request: IPCRequest(command: "expand_column", id: .int(3), jsonrpc: "2.0"))
        #expect(respExp.contains("\"status\":\"ok\""))

        // 4. center_column
        let respCenter = server.execute(request: IPCRequest(command: "center_column", id: .int(4), jsonrpc: "2.0"))
        #expect(respCenter.contains("\"status\":\"ok\""))

        // 5. center_visible_columns
        let respCenterVis = server.execute(request: IPCRequest(command: "center_visible_columns", id: .int(5), jsonrpc: "2.0"))
        #expect(respCenterVis.contains("\"status\":\"ok\""))

        // 6. set_window_height
        let respSetH = server.execute(request: IPCRequest(command: "set_window_height", targetID: 100, delta: 40.0, id: .int(6), jsonrpc: "2.0"))
        #expect(respSetH.contains("\"status\":\"ok\""))

        // 6b. set_window_height missing delta -> -32602
        let respSetHNoDelta = server.execute(request: IPCRequest(command: "set_window_height", targetID: 100, id: .int(106), jsonrpc: "2.0"))
        #expect(respSetHNoDelta.contains("\"code\":-32602"))

        // 7. reset_window_height
        let respResetH = server.execute(request: IPCRequest(command: "reset_window_height", targetID: 100, id: .int(7), jsonrpc: "2.0"))
        #expect(respResetH.contains("\"status\":\"ok\""))

        // 8. Bogus window ID returns -32602
        let respBogus = server.execute(request: IPCRequest(command: "set_window_height", targetID: 999999, delta: 50.0, id: .int(8), jsonrpc: "2.0"))
        #expect(respBogus.contains("\"code\":-32602"))
        #expect(respBogus.contains("Window 999999 not found"))
    }

    // MARK: - 7. Robustness & Challenger Invariants

    @Test("swapWindowInPlace defends against out-of-bounds activeTileIndex")
    func testSwapWindowInPlaceWithCorruptActiveIndex() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let rib = engine.ribbon(for: 0)

        let col0 = NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 1)])
        var col1 = NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 2), NiriWindowNode(id: 3)])
        // Artificially corrupt activeTileIndex beyond window count
        col1.activeTileIndex = 999

        rib.appendColumn(col0)
        rib.appendColumn(col1)

        // Must not crash, safely clamps neighbor index and swaps
        #expect(engine.swapWindowInPlace(windowID: 1, direction: .right, in: 0) == true)
        #expect(rib.columns[1].windows.contains(where: { $0.id == 1 }))
    }

    @Test("LiveWindowManager handleSwap supports vertical tile reordering in ribbon mode")
    func testHandleSwapVerticalInRibbonMode() {
        let niriEngine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let lwm = LiveWindowManager(
            niriEngine: niriEngine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        lwm.setDisplayTilingArea(area, for: 0)
        lwm.setLayoutType(.ribbon)

        _ = try? lwm.syncWithSystem(rawList: [
            makeRawDict(wid: 10, owner: "App1"),
            makeRawDict(wid: 20, owner: "App2")
        ], animated: false)

        lwm.handleWindowFocused(wid: 10)
        let rib = niriEngine.ribbon(for: 0)
        #expect(rib.columns[0].windows.map(\.id) == [10, 20])

        // Swap down: window 10 should swap with window 20
        #expect(lwm.handleSwap(direction: .down, animated: false) == true)
        #expect(rib.columns[0].windows.map(\.id) == [20, 10])

        // Swap back up
        #expect(lwm.handleSwap(direction: .up, animated: false) == true)
        #expect(rib.columns[0].windows.map(\.id) == [10, 20])
    }

    @Test("nextPresetWidth clears unmaximizedWidth state on column")
    func testPresetWidthClearsMaximizedState() {
        var col = NiriColumn(width: .presetOneThird, windows: [NiriWindowNode(id: 1)])
        col.toggleMaximize()
        #expect(col.isMaximized == true)
        #expect(col.width == .proportion(1.0))

        col.nextPresetWidth()
        #expect(col.isMaximized == false)
        #expect(col.unmaximizedWidth == nil)
    }

    @Test("setWindowHeight and resetWindowHeight resolve windows across secondary workspaces")
    func testWindowHeightCrossWorkspaceSearch() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0))
        let rib = engine.ribbon(for: 5)
        rib.appendColumn(NiriColumn(width: .presetOneHalf, windows: [NiriWindowNode(id: 50)]))

        // Window 50 is in workspace 5, but call setWindowHeight with default workspace 0
        #expect(engine.setWindowHeight(windowID: 50, delta: 100.0, in: 0) == true)
        #expect(rib.columns[0].windows[0].fixedHeight != nil)

        // Reset across workspace
        #expect(engine.resetWindowHeight(windowID: 50, in: 0) == true)
        #expect(rib.columns[0].windows[0].fixedHeight == nil)
    }

    @Test("Tier 3 LiveWindowManager operations reject when dwindle layout is active")
    func testTier3LayoutTypeGuard() {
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

        // Active layout is dwindle
        #expect(lwm.activeLayoutType == .dwindle)

        #expect(lwm.handleSwapWindowInPlace(direction: .left, windowID: 10, animated: false) == false)
        #expect(lwm.maximizeColumn(animated: false) == false)
        #expect(lwm.expandColumnToAvailableWidth(animated: false) == false)
        #expect(lwm.centerColumn(animated: false) == false)
        #expect(lwm.centerVisibleColumns(animated: false) == false)
        #expect(lwm.setWindowHeight(windowID: 10, delta: 50.0, animated: false) == false)
        #expect(lwm.resetWindowHeight(windowID: 10, animated: false) == false)
    }
}
