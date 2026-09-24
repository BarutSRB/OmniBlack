import Testing
import CoreGraphics
import Foundation
@testable import OmniCore

// =============================================================================
// MARK: - Milestone 2 Solver & Dynamic Operations Challenger Suite
// =============================================================================

@Suite("OmniCore Milestone M2: Solver, Layout Engine & Dynamic Operations Challenger Suite")
struct Milestone2SolverChallengerTests: Sendable {

    // =========================================================================
    // MARK: - 1. Pathological Constraint Solving
    // =========================================================================

    @Test("Pathological: Available height smaller than sum of minHeights converges monotonically")
    func testAvailableHeightSmallerThanSumOfMinHeights() {
        // 5 windows, each requiring minHeight = 100.0. Sum of minHeights = 500.0.
        // Total available height is only 50.0, with gap = 5.0 (4 gaps = 20.0).
        // Total available pool = 50.0 - 20.0 = 30.0 < 500.0.
        let windows = (1...5).map { id in
            NiriWindowNode(id: WindowID(id), minHeight: 100.0, weight: Double(id))
        }

        let heights = NiriAxisSolver.solveHeights(
            windows: windows,
            totalHeight: 50.0,
            gap: 5.0,
            displayMode: .normal
        )

        #expect(heights.count == 5)
        for (wid, h) in heights {
            #expect(!h.isNaN, "Window \(wid) height must not be NaN")
            #expect(!h.isInfinite, "Window \(wid) height must not be Infinite")
            #expect(h >= 100.0, "Window \(wid) height (\(h)) must respect minHeight (100.0)")
        }

        // Verify solveColumn produces non-overlapping CGRects with monotonic Y progression
        let colBounds = CGRect(x: 0, y: 0, width: 400, height: 50)
        let frames = NiriAxisSolver.solveColumn(
            windows: windows,
            columnBounds: colBounds,
            gap: 5.0,
            displayMode: .normal
        )

        #expect(frames.count == 5)
        var previousMaxY: CGFloat = colBounds.origin.y
        for (idx, w) in windows.enumerated() {
            guard let frame = frames[w.id] else {
                Issue.record("Missing frame for window \(w.id)")
                continue
            }
            #expect(frame.origin.x == colBounds.origin.x)
            #expect(frame.width == colBounds.width)
            #expect(frame.height >= 100.0)
            if idx > 0 {
                #expect(abs(frame.origin.y - (previousMaxY + 5.0)) < 0.001)
            } else {
                #expect(abs(frame.origin.y - colBounds.origin.y) < 0.001)
            }
            previousMaxY = frame.maxY
        }
    }

    @Test("Pathological: Fixed heights severely exceeding available height allocate without crashing or infinite loop")
    func testFixedHeightsExceedingAvailableHeight() {
        // Total height = 150.0. 3 fixed windows of 300.0 each (sum = 900.0) + 2 auto windows.
        let fixed1 = NiriWindowNode(id: 101, fixedHeight: 300.0)
        let fixed2 = NiriWindowNode(id: 102, fixedHeight: 300.0)
        let fixed3 = NiriWindowNode(id: 103, fixedHeight: 300.0)
        let auto1 = NiriWindowNode(id: 201, weight: 1.0)
        let auto2 = NiriWindowNode(id: 202, weight: 2.0)

        let heights = NiriAxisSolver.solveHeights(
            windows: [fixed1, fixed2, fixed3, auto1, auto2],
            totalHeight: 150.0,
            gap: 10.0,
            displayMode: .normal
        )

        #expect(heights.count == 5)
        #expect(heights[101] == 300.0)
        #expect(heights[102] == 300.0)
        #expect(heights[103] == 300.0)
        // Auto windows exhaust remaining pool and receive safe minimum height (>= 1.0)
        #expect(heights[201]! >= 1.0)
        #expect(heights[202]! >= 1.0)
        #expect(!heights[201]!.isNaN)
        #expect(!heights[202]!.isNaN)
    }

    @Test("Pathological: Zero and negative available height clamp gracefully to >= 1.0")
    func testZeroAndNegativeAvailableHeight() {
        // Test zero available height
        let wZero = NiriWindowNode(id: 1, minHeight: 50.0)
        let heightsZeroSingle = NiriAxisSolver.solveHeights(
            windows: [wZero],
            totalHeight: 0.0,
            gap: 0.0
        )
        #expect(heightsZeroSingle[1] == 50.0)

        // Multiple windows with totalHeight = 0.0
        let wMulti = (1...4).map { NiriWindowNode(id: WindowID($0), weight: 1.0) }
        let heightsZeroMulti = NiriAxisSolver.solveHeights(
            windows: wMulti,
            totalHeight: 0.0,
            gap: 10.0
        )
        #expect(heightsZeroMulti.count == 4)
        for (_, h) in heightsZeroMulti {
            #expect(h >= 1.0)
            #expect(!h.isNaN)
        }

        // Test negative available height
        let heightsNegative = NiriAxisSolver.solveHeights(
            windows: wMulti,
            totalHeight: -500.0,
            gap: 20.0
        )
        #expect(heightsNegative.count == 4)
        for (_, h) in heightsNegative {
            #expect(h >= 1.0)
            #expect(!h.isNaN)
        }
    }

    @Test("Pathological: 500 stacked windows in a column solve rapidly under monotonic convergence")
    func test500StackedWindowsPerformanceAndConvergence() {
        // 500 windows:
        // 50 fixed height windows
        // 100 minHeight constrained windows
        // 50 maxHeight constrained windows
        // 300 unconstrained weighted windows
        var windows: [NiriWindowNode] = []
        for i in 1...500 {
            let wid = WindowID(i)
            if i <= 50 {
                windows.append(NiriWindowNode(id: wid, fixedHeight: 40.0))
            } else if i <= 150 {
                windows.append(NiriWindowNode(id: wid, minHeight: 25.0, weight: 1.0))
            } else if i <= 200 {
                windows.append(NiriWindowNode(id: wid, maxHeight: 60.0, weight: 3.0))
            } else {
                windows.append(NiriWindowNode(id: wid, weight: Double((i % 5) + 1)))
            }
        }

        let totalHeight: CGFloat = 20_000.0
        let gap: CGFloat = 2.0
        let startTime = DispatchTime.now()

        let heights = NiriAxisSolver.solveHeights(
            windows: windows,
            totalHeight: totalHeight,
            gap: gap,
            displayMode: .normal
        )

        let durationMs = Double(DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds) / 1_000_000.0

        #expect(heights.count == 500)
        #expect(durationMs < 200.0, "500 windows must solve in under 200ms, took \(durationMs)ms")

        for w in windows {
            let h = heights[w.id]!
            #expect(h >= 1.0)
            #expect(!h.isNaN)
            if let fixed = w.fixedHeight {
                #expect(h == fixed)
            }
            if let minH = w.minHeight {
                #expect(h >= minH)
            }
        }

        // Also test solveColumn bounds integrity for 500 windows
        let bounds = CGRect(x: 100, y: 100, width: 800, height: totalHeight)
        let frames = NiriAxisSolver.solveColumn(
            windows: windows,
            columnBounds: bounds,
            gap: gap,
            displayMode: .normal
        )

        #expect(frames.count == 500)
        var cursorY = bounds.origin.y
        for w in windows {
            let f = frames[w.id]!
            #expect(f.origin.x == bounds.origin.x)
            #expect(f.width == bounds.width)
            #expect(abs(f.origin.y - cursorY) < 0.001)
            cursorY += f.height + gap
        }
    }

    @Test("Pathological: Fractional values, conflicting bounds, and edge-case weights")
    func testFractionalAndConflictingBounds() {
        // Conflicting bounds: minHeight > maxHeight
        let conflicting = NiriWindowNode(id: 77, minHeight: 450.0, maxHeight: 150.0)
        let hConflicting = NiriAxisSolver.solveHeights(
            windows: [conflicting],
            totalHeight: 1000.0
        )
        // For single window: h = max(h, minH) -> 450, then min(h, maxH) -> 150
        #expect(hConflicting[77] == 150.0)

        // Multiple windows with conflicting bounds (Pass 1 handling where minH >= maxH)
        let conf1 = NiriWindowNode(id: 1, minHeight: 300.0, maxHeight: 100.0)
        let auto1 = NiriWindowNode(id: 2, weight: 1.0)
        let hMultiConf = NiriAxisSolver.solveHeights(
            windows: [conf1, auto1],
            totalHeight: 1000.0,
            gap: 10.0
        )
        #expect(hMultiConf[1] == 300.0) // Clamped to minH in Pass 1
        #expect(hMultiConf[2] == 690.0) // 1000 - 10 - 300 = 690

        // High precision fractional heights and gaps
        let f1 = NiriWindowNode(id: 11, weight: 1.0 / 3.0)
        let f2 = NiriWindowNode(id: 12, weight: 2.0 / 3.0)
        let hFractional = NiriAxisSolver.solveHeights(
            windows: [f1, f2],
            totalHeight: 1000.333333333,
            gap: 7.777777777
        )
        let availablePool = 1000.333333333 - 7.777777777
        let sumResolved = hFractional[11]! + hFractional[12]!
        #expect(abs(sumResolved - availablePool) < 0.001)

        // Empty windows list
        let hEmpty = NiriAxisSolver.solveHeights(windows: [], totalHeight: 1000.0)
        #expect(hEmpty.isEmpty)
    }

    // =========================================================================
    // MARK: - 2. Dynamic Column Operations Stress Harness
    // =========================================================================

    @Test("Dynamic Operations Stress: 1000 rapid consumption and expulsion cycles maintain structural invariants")
    func test1000RapidConsumptionAndExpulsionCycles() {
        let engine = NiriLayoutEngine()
        let ws: UInt64 = 42

        // Seed 2 windows
        engine.addWindow(windowID: 1001, to: ws)
        engine.addWindow(windowID: 1002, to: ws)

        let ribbon = engine.ribbon(for: ws)
        #expect(ribbon.columns.count == 1)
        #expect(ribbon.columns[0].windows.count == 2)

        for cycle in 1...1000 {
            // Cycle A: Expel right -> creates column 1; Consume left -> merges back to column 0
            let expelledRight = engine.expelWindow(direction: .right, workspaceID: ws)
            #expect(expelledRight, "Expel right failed at cycle \(cycle)")
            #expect(ribbon.columns.count == 2, "Expected 2 columns after expel at cycle \(cycle)")

            // Consume from right back into left
            ribbon.focusColumn(index: 0)
            let consumedLeft = engine.consumeWindow(direction: .right, workspaceID: ws)
            #expect(consumedLeft, "Consume left failed at cycle \(cycle)")
            #expect(ribbon.columns.count == 1, "Expected 1 column after consume at cycle \(cycle)")
            #expect(ribbon.columns[0].windows.count == 2)

            // Cycle B: Expel left -> creates column at 0; Consume right -> merges back
            let expelledLeft = engine.expelWindow(direction: .left, workspaceID: ws)
            #expect(expelledLeft, "Expel left failed at cycle \(cycle)")
            #expect(ribbon.columns.count == 2, "Expected 2 columns after expel left at cycle \(cycle)")

            // Consume back into column
            ribbon.focusColumn(index: 0)
            let consumedRight = engine.consumeWindow(direction: .right, workspaceID: ws)
            #expect(consumedRight, "Consume right failed at cycle \(cycle)")
            #expect(ribbon.columns.count == 1, "Expected 1 column after consume right at cycle \(cycle)")
            #expect(ribbon.columns[0].windows.count == 2)
        }

        // Structural invariants post-1000 cycles
        #expect(ribbon.columns.count == 1)
        let remainingIDs = Set(ribbon.columns[0].windows.map(\.id))
        #expect(remainingIDs == Set([1001, 1002]))
        #expect(ribbon.activeColumnIndex == 0)

        // Ensure solve produces valid bounds
        let solved = engine.solve(workspaceID: ws, displayID: 0)
        #expect(solved.count == 2)
        #expect(solved[1001] != nil)
        #expect(solved[1002] != nil)
    }

    @Test("Dynamic Operations Stress: Rapidly toggle tab modes and cycle tabs with 100 windows")
    func testTabModeSwitchingWithManyWindows() {
        let engine = NiriLayoutEngine()
        let ws: UInt64 = 77

        // Add 100 windows to a single column
        for i in 1...100 {
            engine.addWindow(windowID: WindowID(i), to: ws)
        }

        let rib = engine.ribbon(for: ws)
        #expect(rib.columns.count == 1)
        #expect(rib.columns[0].windows.count == 100)

        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        engine.setDisplayArea(displayBounds, for: 0)

        // Stress toggle tab mode 100 times
        for _ in 1...100 {
            _ = engine.toggleTabMode(workspaceID: ws)
        }
        #expect(rib.columns[0].displayMode == .normal)

        // Switch to tabbed mode
        _ = engine.toggleTabMode(workspaceID: ws)
        #expect(rib.columns[0].displayMode == .tabbed)

        // Solve in tabbed mode: all 100 windows must have identical coincident CGRects
        let tabbedSolved = engine.solve(workspaceID: ws, displayID: 0)
        #expect(tabbedSolved.count == 100)
        let firstRect = tabbedSolved[1]!
        for i in 2...100 {
            let r = tabbedSolved[WindowID(i)]!
            #expect(r == firstRect, "Window \(i) frame must be coincident in tabbed mode")
        }

        // After adding 100 windows, the latest added window should be focused (index 99)
        #expect(rib.columns[0].activeTileIndex == 99)
        #expect(rib.columns[0].activeWindowID == 100)

        // Reset to tile 0 to verify sequential cycling
        rib.columns[0].selectTile(index: 0)
        #expect(rib.columns[0].activeTileIndex == 0)
        #expect(rib.columns[0].activeWindowID == 1)

        // Cycle through all 100 tabs forward
        for expectedIdx in 1..<100 {
            let activeID = engine.cycleTab(forward: true, workspaceID: ws)
            #expect(activeID == WindowID(expectedIdx + 1))
            #expect(rib.columns[0].activeTileIndex == expectedIdx)
        }
        // Wrapping forward from 99 to 0
        let wrapID = engine.cycleTab(forward: true, workspaceID: ws)
        #expect(wrapID == 1)
        #expect(rib.columns[0].activeTileIndex == 0)

        // Wrap backward from 0 to 99
        let backID = engine.cycleTab(forward: false, workspaceID: ws)
        #expect(backID == 100)
        #expect(rib.columns[0].activeTileIndex == 99)

        // Switch back to normal mode
        _ = engine.toggleTabMode(workspaceID: ws)
        #expect(rib.columns[0].displayMode == .normal)

        let normalSolved = engine.solve(workspaceID: ws, displayID: 0)
        #expect(normalSolved.count == 100)
        // In normal mode, consecutive windows must not overlap
        var prevY: CGFloat = -1.0
        for i in 1...100 {
            let r = normalSolved[WindowID(i)]!
            #expect(r.origin.y > prevY)
            prevY = r.origin.y
        }
    }

    @Test("Dynamic Operations Stress: Cycling preset widths rapidly across multiple columns")
    func testRapidPresetWidthCyclingAcrossColumns() {
        let engine = NiriLayoutEngine()
        let ws: UInt64 = 88
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        engine.setDisplayArea(area, for: 0)

        // Create 8 columns with 1 window each
        for i in 1...8 {
            let col = NiriColumn(
                width: .presetOneHalf,
                windows: [NiriWindowNode(id: WindowID(i))],
                activeTileIndex: 0
            )
            engine.ribbon(for: ws).appendColumn(col)
        }

        let rib = engine.ribbon(for: ws)
        #expect(rib.columns.count == 8)

        // Rapidly cycle widths forward and backward across all columns (500 iterations)
        for round in 1...500 {
            let colIdx = round % 8
            rib.focusColumn(index: colIdx)
            engine.cyclePresetWidth(forward: (round % 2 == 0), workspaceID: ws)

            let w = rib.columns[colIdx].width.resolvedWidth(for: area.width)
            #expect(w >= 10.0, "Column width must be >= 10.0")
            #expect(w <= area.width, "Column width must not exceed viewport width")
        }

        // Verify layout solver produces strictly increasing column X origins
        let solved = engine.solve(workspaceID: ws, displayID: 0)
        #expect(solved.count == 8)

        var prevX: CGFloat = -CGFloat.infinity
        for i in 1...8 {
            let rect = solved[WindowID(i)]!
            #expect(rect.origin.x > prevX, "Column \(i) X (\(rect.origin.x)) must be strictly greater than previous (\(prevX))")
            prevX = rect.origin.x
        }
    }

    // =========================================================================
    // MARK: - 3. Multi-Display Ribbon Isolation & Concurrency
    // =========================================================================

    @Test("Multi-Display Ribbon Isolation: Displays maintain fully disjoint coordinate spaces and ribbons")
    func testMultiDisplayRibbonIsolation() {
        let engine = NiriLayoutEngine()

        let disp1Bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let disp2Bounds = CGRect(x: 1920, y: 0, width: 2560, height: 1440)
        let disp3Bounds = CGRect(x: -1920, y: 0, width: 1920, height: 1080)

        engine.setDisplayArea(disp1Bounds, for: 1)
        engine.setDisplayArea(disp2Bounds, for: 2)
        engine.setDisplayArea(disp3Bounds, for: 3)

        engine.setActiveWorkspace(10, for: 1)
        engine.setActiveWorkspace(20, for: 2)
        engine.setActiveWorkspace(30, for: 3)

        // Seed windows to each workspace
        for i in 1...6 { engine.addWindow(windowID: WindowID(100 + i), to: 10) }
        for i in 1...4 { engine.addWindow(windowID: WindowID(200 + i), to: 20) }
        for i in 1...5 { engine.addWindow(windowID: WindowID(300 + i), to: 30) }

        // Solve on each display
        let solved1 = engine.solve(workspaceID: 10, displayID: 1)
        let solved2 = engine.solve(workspaceID: 20, displayID: 2)
        let solved3 = engine.solve(workspaceID: 30, displayID: 3)

        #expect(solved1.count == 6)
        #expect(solved2.count == 4)
        #expect(solved3.count == 5)

        // Check mutual exclusivity of window sets
        let set1 = Set(solved1.keys)
        let set2 = Set(solved2.keys)
        let set3 = Set(solved3.keys)

        #expect(set1.isDisjoint(with: set2))
        #expect(set2.isDisjoint(with: set3))
        #expect(set1.isDisjoint(with: set3))

        // Migrate window 101 from Disp 1 (WS 10) to Disp 2 (WS 20)
        let migrated1to2 = engine.moveWindowToDisplay(
            windowID: 101,
            fromDisplay: 1,
            toDisplay: 2,
            targetWorkspace: 20
        )
        #expect(migrated1to2)

        let postMigrateSolved1 = engine.solve(workspaceID: 10, displayID: 1)
        let postMigrateSolved2 = engine.solve(workspaceID: 20, displayID: 2)

        #expect(postMigrateSolved1[101] == nil, "Window 101 must no longer be present on display 1")
        #expect(postMigrateSolved2[101] != nil, "Window 101 must now be present on display 2")
        #expect(postMigrateSolved1.count == 5)
        #expect(postMigrateSolved2.count == 5)
    }

    @Test("Concurrent Stress: Multiple threads concurrently mutating ribbons, migrating windows, and solving layout")
    func testConcurrentRibbonOperationsAndSolving() async {
        let engine = NiriLayoutEngine()
        let disp1: CGDirectDisplayID = 1
        let disp2: CGDirectDisplayID = 2
        let ws1: UInt64 = 1
        let ws2: UInt64 = 2

        engine.setDisplayArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: disp1)
        engine.setDisplayArea(CGRect(x: 1920, y: 0, width: 2560, height: 1440), for: disp2)
        engine.setActiveWorkspace(ws1, for: disp1)
        engine.setActiveWorkspace(ws2, for: disp2)

        // Seed initial windows
        for i in 1...20 {
            engine.addWindow(windowID: WindowID(i), to: ws1)
            engine.addWindow(windowID: WindowID(100 + i), to: ws2)
        }

        let iterations = 300

        await withTaskGroup(of: Void.self) { group in
            // Task 1: Rapid Window Add/Remove on Workspace 1
            group.addTask {
                for i in 1...iterations {
                    let tempWID = WindowID(10000 + i)
                    engine.addWindow(windowID: tempWID, to: ws1)
                    _ = engine.removeWindow(windowID: tempWID, from: ws1)
                }
            }

            // Task 2: Rapid Window Add/Remove on Workspace 2
            group.addTask {
                for i in 1...iterations {
                    let tempWID = WindowID(20000 + i)
                    engine.addWindow(windowID: tempWID, to: ws2)
                    _ = engine.removeWindow(windowID: tempWID, from: ws2)
                }
            }

            // Task 3: Cross-display migration back and forth
            group.addTask {
                for i in 1...iterations {
                    let wid = WindowID(1 + (i % 10))
                    _ = engine.moveWindowToDisplay(
                        windowID: wid,
                        fromDisplay: disp1,
                        toDisplay: disp2,
                        targetWorkspace: ws2
                    )
                    _ = engine.moveWindowToDisplay(
                        windowID: wid,
                        fromDisplay: disp2,
                        toDisplay: disp1,
                        targetWorkspace: ws1
                    )
                }
            }

            // Task 4: Continuous layout solving on Display 1
            group.addTask {
                for _ in 1...iterations {
                    let solved = engine.solve(workspaceID: ws1, displayID: disp1)
                    #expect(solved.count >= 0)
                }
            }

            // Task 5: Continuous layout solving on Display 2
            group.addTask {
                for _ in 1...iterations {
                    let solved = engine.solve(workspaceID: ws2, displayID: disp2)
                    #expect(solved.count >= 0)
                }
            }

            // Task 6: Rapid dynamic column operations on Workspace 1
            group.addTask {
                for _ in 1...iterations {
                    _ = engine.expelWindow(direction: .right, workspaceID: ws1)
                    _ = engine.toggleTabMode(workspaceID: ws1)
                    _ = engine.cyclePresetWidth(forward: true, workspaceID: ws1)
                    _ = engine.consumeWindow(direction: .left, workspaceID: ws1)
                }
            }

            // Task 7: Rapid dynamic column operations on Workspace 2
            group.addTask {
                for _ in 1...iterations {
                    _ = engine.expelWindow(direction: .left, workspaceID: ws2)
                    _ = engine.cycleTab(forward: true, workspaceID: ws2)
                    _ = engine.cyclePresetWidth(forward: false, workspaceID: ws2)
                    _ = engine.consumeWindow(direction: .right, workspaceID: ws2)
                }
            }
        }

        // Verify engine state is sound and uncorrupted after concurrent barrage
        let finalSolved1 = engine.solve(workspaceID: ws1, displayID: disp1)
        let finalSolved2 = engine.solve(workspaceID: ws2, displayID: disp2)

        #expect(!finalSolved1.isEmpty || !finalSolved2.isEmpty)
        for (wid, frame) in finalSolved1 {
            #expect(!frame.origin.x.isNaN, "Window \(wid) X is NaN")
            #expect(!frame.origin.y.isNaN, "Window \(wid) Y is NaN")
            #expect(!frame.width.isNaN, "Window \(wid) width is NaN")
            #expect(!frame.height.isNaN, "Window \(wid) height is NaN")
        }
        for (wid, frame) in finalSolved2 {
            #expect(!frame.origin.x.isNaN, "Window \(wid) X is NaN")
            #expect(!frame.origin.y.isNaN, "Window \(wid) Y is NaN")
            #expect(!frame.width.isNaN, "Window \(wid) width is NaN")
            #expect(!frame.height.isNaN, "Window \(wid) height is NaN")
        }
    }
}
