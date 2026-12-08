import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

@Suite("OmniCore Milestone M2: Niri Layout Engine Tests")
struct NiriLayoutEngineTests {

    // MARK: - 1. ColumnWidth & Preset Cycling

    @Test("ColumnWidth presets resolve correct pixel widths")
    func testColumnWidthResolution() {
        let viewportW: CGFloat = 1920.0
        #expect(abs(ColumnWidth.presetOneThird.resolvedWidth(for: viewportW) - 640.0) < 1.0)
        #expect(abs(ColumnWidth.presetOneHalf.resolvedWidth(for: viewportW) - 960.0) < 1.0)
        #expect(abs(ColumnWidth.presetTwoThirds.resolvedWidth(for: viewportW) - 1280.0) < 1.0)
        #expect(abs(ColumnWidth.presetFull.resolvedWidth(for: viewportW) - 1920.0) < 1.0)

        let fixed = ColumnWidth.fixed(500.0)
        #expect(fixed.resolvedWidth(for: viewportW) == 500.0)
    }

    @Test("ColumnWidth preset forward and backward cycling wraps correctly")
    func testColumnWidthPresetCycling() {
        var w = ColumnWidth.presetOneThird
        w = w.nextPreset()
        #expect(w == .presetOneHalf)
        w = w.nextPreset()
        #expect(w == .presetTwoThirds)
        w = w.nextPreset()
        #expect(w == .presetFull)
        w = w.nextPreset()
        #expect(w == .presetOneThird)

        // Backward cycling
        w = w.prevPreset()
        #expect(w == .presetFull)
        w = w.prevPreset()
        #expect(w == .presetTwoThirds)
        w = w.prevPreset()
        #expect(w == .presetOneHalf)
        w = w.prevPreset()
        #expect(w == .presetOneThird)
    }

    // MARK: - 2. Usable Tiling Bounds Calculation

    @Test("calculateUsableTilingArea subtracts menu bar, dock, notch, and border clearance")
    func testUsableTilingArea() {
        let displayBounds = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let dock = DockReservation(edge: .bottom, size: 70.0)

        let area = NiriLayoutEngine.calculateUsableTilingArea(
            displayBounds: displayBounds,
            menuBarHeight: 25.0,
            hasStatusBar: true,
            statusBarHeight: 32.0,
            dock: dock,
            notchInsetTop: 0.0,
            borderClearance: 4.0
        )

        #expect(abs(area.origin.x - 4.0) < 0.001)
        #expect(abs(area.origin.y - 36.0) < 0.001)
        #expect(abs(area.width - 2552.0) < 0.001)
        #expect(abs(area.height - 1330.0) < 0.001)
    }

    @Test("calculateUsableTilingArea handles left dock reservation")
    func testUsableTilingAreaLeftDock() {
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let dock = DockReservation(edge: .left, size: 60.0)

        let area = NiriLayoutEngine.calculateUsableTilingArea(
            displayBounds: displayBounds,
            menuBarHeight: 25.0,
            hasStatusBar: false,
            dock: dock,
            borderClearance: 0.0
        )

        #expect(abs(area.origin.x - 60.0) < 0.001)
        #expect(abs(area.origin.y - 25.0) < 0.001)
        #expect(abs(area.width - 1860.0) < 0.001)
        #expect(abs(area.height - 1055.0) < 0.001)
    }

    // MARK: - 3. Centering Policies in Coordinate Solving

    @Test("Centering policy .always centers focused column in viewport")
    func testCenterModeAlways() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0, centerMode: .always))
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        engine.setDisplayArea(area, for: 0)

        // Col 0: 500pt, Col 1: 500pt
        let rib = engine.ribbon(for: 0)
        rib.centerMode = .always
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 2)]))

        // Focus Col 0: should be centered in 1000pt viewport -> x = 250
        rib.focusColumn(index: 0)
        let solved0 = engine.solve(workspaceID: 0, displayID: 0)
        #expect(solved0[1]?.origin.x == 250.0)
        #expect(solved0[2]?.origin.x == 750.0)

        // Focus Col 1: should be centered in 1000pt viewport -> x = 250
        rib.focusColumn(index: 1)
        let solved1 = engine.solve(workspaceID: 0, displayID: 0)
        #expect(solved1[1]?.origin.x == -250.0)
        #expect(solved1[2]?.origin.x == 250.0)
    }

    @Test("Centering policy .onOverflow fits adjacent pair when viewport is wide enough")
    func testCenterModeOnOverflowFitsPair() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0, centerMode: .onOverflow))
        let area = CGRect(x: 0, y: 0, width: 1200, height: 1000)
        engine.setDisplayArea(area, for: 0)

        let rib = engine.ribbon(for: 0)
        rib.centerMode = .onOverflow
        // Two columns of 500pt each. Combined = 1000pt <= 1200pt viewport!
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 2)]))

        rib.focusColumn(index: 0)
        let solved = engine.solve(workspaceID: 0, displayID: 0)

        // Both columns fit simultaneously without overflowing:
        // Col 0 and Col 1 are both visible
        #expect(solved[1]!.origin.x >= 0.0)
        #expect(solved[2]!.maxX <= 1200.0)
    }

    @Test("Centering policy .onOverflow centers active column when combined width overflows")
    func testCenterModeOnOverflowCentersWhenOverflowing() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0.0, centerMode: .onOverflow))
        let area = CGRect(x: 0, y: 0, width: 800, height: 1000)
        engine.setDisplayArea(area, for: 0)

        let rib = engine.ribbon(for: 0)
        rib.centerMode = .onOverflow
        // Two columns of 500pt each. Combined = 1000pt > 800pt viewport!
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 1)]))
        rib.appendColumn(NiriColumn(width: .fixed(500.0), windows: [NiriWindowNode(id: 2)]))

        rib.focusColumn(index: 0)
        let solved = engine.solve(workspaceID: 0, displayID: 0)
        // Overflows -> centers Col 0: (800 - 500) / 2 = 150
        #expect(solved[1]?.origin.x == 150.0)
    }

    @Test("Ribbon camera stays put for visible columns and scrolls only enough to reveal the next")
    func testFocusPreservesVisibleViewport() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0, centerMode: .never))
        engine.setDisplayArea(CGRect(x: 0, y: 0, width: 1000, height: 800), for: 0)

        engine.addWindow(windowID: 1, startNewColumn: true, columnWidth: .fixed(400))
        engine.addWindow(windowID: 2, startNewColumn: true, columnWidth: .fixed(400))
        let visible = engine.solve()
        #expect(visible[1]?.minX == 0)
        #expect(visible[2]?.minX == 400)

        engine.addWindow(windowID: 3, startNewColumn: true, columnWidth: .fixed(400))
        let scrolled = engine.solve()
        #expect(scrolled[1]?.minX == -200)
        #expect(scrolled[2]?.minX == 200)
        #expect(scrolled[3]?.minX == 600)

        engine.focusColumn(index: 1)
        let stillVisible = engine.solve()
        #expect(stillVisible[2]?.minX == 200)

        #expect(engine.focusWindow(windowID: 1))
        let returned = engine.solve()
        #expect(returned[1]?.minX == 0)
    }

    @Test("Closing a column left of focus keeps the focused column and camera position")
    func testCloseColumnLeftOfFocus() {
        let engine = NiriLayoutEngine(settings: NiriSettings(gap: 0, centerMode: .never))
        engine.setDisplayArea(CGRect(x: 0, y: 0, width: 1000, height: 800), for: 0)
        for id in [WindowID(1), WindowID(2), WindowID(3)] {
            engine.addWindow(windowID: id, startNewColumn: true, columnWidth: .fixed(400))
        }

        let before = engine.solve()
        #expect(before[2]?.minX == 200)
        #expect(before[3]?.minX == 600)

        #expect(engine.removeWindow(windowID: 1))
        let ribbon = engine.ribbon(for: 0)
        let after = engine.solve()
        #expect(ribbon.activeColumnIndex == 1)
        #expect(ribbon.activeWindowID == 3)
        #expect(after[2]?.minX == before[2]?.minX)
        #expect(after[3]?.minX == before[3]?.minX)
    }

    // MARK: - 4. Dynamic Operations (Feature 9)

    @Test("New ribbon windows open immediately after the focused column")
    func testNewColumnPlacement() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 1, startNewColumn: true)
        engine.addWindow(windowID: 2, startNewColumn: true)
        #expect(engine.focusWindow(windowID: 1))
        engine.addWindow(windowID: 3, startNewColumn: true)

        let ribbon = engine.ribbon(for: 0)
        #expect(ribbon.columns.map { $0.windows[0].id } == [1, 3, 2])
        #expect(ribbon.activeWindowID == 3)
    }

    @Test("Native size ribbon preserves client dimensions and disables presentation resize")
    func testNativeSizeRibbon() {
        let manager = LiveWindowManager(activeLayoutType: .ribbon, preserveNativeWindowSizeInRibbon: true)
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 1)
        manager.setActiveWorkspace(1, for: 1)
        let window = WindowInfo(id: 90001, owningPID: 100, level: 0, bounds: CGRect(x: 10, y: 10, width: 850, height: 600), title: "Native")
        manager.handleWindowCreated(window: window, workspaceID: 1, animated: false)

        let ribbon = manager.niriEngine.ribbon(for: 1)
        #expect(ribbon.columns.count == 1)
        #expect(ribbon.columns[0].width.resolvedWidth(for: 1920) == 850)
        #expect(ribbon.columns[0].windows[0].fixedHeight == 600)
        #expect(manager.setColumnWidth(.presetOneHalf, animated: false) == false)
    }

    @Test("Window consumption merges adjacent window into active column and prunes empty column")
    func testWindowConsumption() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 10, to: 0)
        engine.addWindow(windowID: 20, to: 0)

        let rib = engine.ribbon(for: 0)
        // Expel window 20 to create a second column
        #expect(engine.expelWindow(direction: .right, workspaceID: 0) == true)
        #expect(rib.columns.count == 2)

        // Focus col 0 and consume right
        rib.focusColumn(index: 0)
        #expect(engine.consumeWindow(direction: .right, workspaceID: 0) == true)

        // Column 1 should be merged into Column 0 and pruned
        #expect(rib.columns.count == 1)
        #expect(rib.columns[0].windows.count == 2)
        #expect(rib.columns[0].windows.map(\.id) == [10, 20])
    }

    @Test("Window expulsion creates new adjacent column and retains source focus")
    func testWindowExpulsion() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 1, to: 0)
        engine.addWindow(windowID: 2, to: 0)

        let rib = engine.ribbon(for: 0)
        #expect(rib.columns.count == 1)
        #expect(rib.columns[0].windows.count == 2)

        let ok = engine.expelWindow(direction: .right, workspaceID: 0)
        #expect(ok == true)
        #expect(rib.columns.count == 2)
        #expect(rib.columns[0].windows.count == 1)
        #expect(rib.columns[1].windows.count == 1)
        #expect(rib.activeColumnIndex == 0)
    }

    @Test("Toggle tab mode switches active column between normal and tabbed")
    func testToggleTabMode() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 100, to: 0)
        let rib = engine.ribbon(for: 0)

        #expect(rib.columns[0].displayMode == .normal)
        engine.toggleTabMode(workspaceID: 0)
        #expect(rib.columns[0].displayMode == .tabbed)
        engine.toggleTabMode(workspaceID: 0)
        #expect(rib.columns[0].displayMode == .normal)
    }

    @Test("cyclePresetWidth updates active column width through presets")
    func testCyclePresetWidth() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 100, to: 0)
        let rib = engine.ribbon(for: 0)

        rib.columns[0].width = .presetOneThird
        engine.cyclePresetWidth(forward: true, workspaceID: 0)
        #expect(rib.columns[0].width == .presetOneHalf)
        engine.cyclePresetWidth(forward: true, workspaceID: 0)
        #expect(rib.columns[0].width == .presetTwoThirds)
        engine.cyclePresetWidth(forward: false, workspaceID: 0)
        #expect(rib.columns[0].width == .presetOneHalf)
    }

    // MARK: - 5. Spatial Navigation & Movement

    @Test("moveWindow moves window up and down within column")
    func testMoveWindowVertical() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 1, to: 0)
        engine.addWindow(windowID: 2, to: 0)

        let rib = engine.ribbon(for: 0)
        #expect(rib.columns[0].windows.map(\.id) == [1, 2])

        // Move window 2 up
        #expect(engine.moveWindow(windowID: 2, direction: .up, in: 0) == true)
        #expect(rib.columns[0].windows.map(\.id) == [2, 1])

        // Move window 2 down
        #expect(engine.moveWindow(windowID: 2, direction: .down, in: 0) == true)
        #expect(rib.columns[0].windows.map(\.id) == [1, 2])
    }

    @Test("moveWindow moves window horizontally to adjacent columns or creates new column")
    func testMoveWindowHorizontal() {
        let engine = NiriLayoutEngine()
        engine.addWindow(windowID: 1, to: 0)
        engine.addWindow(windowID: 2, to: 0)

        let rib = engine.ribbon(for: 0)
        // Move window 2 right -> creates new column
        #expect(engine.moveWindow(windowID: 2, direction: .right, in: 0) == true)
        #expect(rib.columns.count == 2)
        #expect(rib.columns[0].windows.map(\.id) == [1])
        #expect(rib.columns[1].windows.map(\.id) == [2])

        // Move window 2 left -> merges back into column 0
        #expect(engine.moveWindow(windowID: 2, direction: .left, in: 0) == true)
        #expect(rib.columns.count == 1)
        #expect(rib.columns[0].windows.map(\.id) == [1, 2])
    }

    // MARK: - 6. Cross-Display Migration (Feature 11)

    @Test("moveWindowToDisplay migrates window across displays and workspaces")
    func testCrossDisplayMigration() {
        let engine = NiriLayoutEngine()
        engine.setDisplayArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 1)
        engine.setDisplayArea(CGRect(x: 1920, y: 0, width: 1920, height: 1080), for: 2)
        engine.setActiveWorkspace(10, for: 1)
        engine.setActiveWorkspace(20, for: 2)

        engine.addWindow(windowID: 55, to: 10)
        #expect(engine.ribbon(for: 10).columns.count == 1)
        #expect(engine.ribbon(for: 20).columns.count == 0)

        let migrated = engine.moveWindowToDisplay(
            windowID: 55,
            fromDisplay: 1,
            toDisplay: 2,
            targetWorkspace: 20
        )
        #expect(migrated == true)

        #expect(engine.ribbon(for: 10).columns.count == 0)
        #expect(engine.ribbon(for: 20).columns.count == 1)
        #expect(engine.ribbon(for: 20).columns[0].windows[0].id == 55)
    }

    // MARK: - 7. LiveWindowManager Plumbing & Layout Switching

    @Test("LiveWindowManager switches layout engine and synchronizes windows")
    func testLiveWindowManagerLayoutSwitching() {
        let lwm = LiveWindowManager()
        #expect(lwm.activeLayoutType == .dwindle)

        lwm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 1)
        lwm.setActiveWorkspace(1, for: 1)

        let w1 = WindowInfo(id: 101, owningPID: 100, level: 0, bounds: CGRect(x: 100, y: 100, width: 400, height: 300), title: "Test 1")
        let w2 = WindowInfo(id: 102, owningPID: 100, level: 0, bounds: CGRect(x: 500, y: 100, width: 400, height: 300), title: "Test 2")

        lwm.handleWindowCreated(window: w1, workspaceID: 1, animated: false)
        lwm.handleWindowCreated(window: w2, workspaceID: 1, animated: false)

        #expect(lwm.isTracked(windowID: 101))
        #expect(lwm.isTracked(windowID: 102))

        // Switch layout to ribbon
        lwm.setLayoutType(.ribbon)
        #expect(lwm.activeLayoutType == .ribbon)

        // Dynamic operations in ribbon mode
        #expect(lwm.expelWindow(direction: .right, animated: false) == true)
        #expect(lwm.toggleTabMode(animated: false) == true)
        #expect(lwm.cyclePresetWidth(forward: true, animated: false) == true)
        #expect(lwm.consumeWindow(direction: .right, animated: false) == true)

        // Switch back to dwindle
        lwm.setLayoutType(.dwindle)
        #expect(lwm.activeLayoutType == .dwindle)
    }
}
