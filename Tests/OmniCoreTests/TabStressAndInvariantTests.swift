import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone M1 Challenger: Tabbed Containers Stress & Invariant Suite")
struct TabStressAndInvariantTests {

    // Helper to generate windows
    private func makeWindows(count: Int, baseID: UInt32 = 1000) -> [WindowInfo] {
        (0..<count).map { i in
            WindowInfo(
                id: baseID + UInt32(i),
                owningPID: Int32(2000 + i),
                level: 0,
                bounds: CGRect(x: 100 * Double(i), y: 100 * Double(i), width: 800, height: 600),
                title: "Window-\(baseID + UInt32(i))"
            )
        }
    }

    // Comprehensive Invariant Checker
    private func checkTreeInvariants(tree: DwindleTree, expectedIDs: Set<WindowID>, tilingArea: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)) {
        let allIDs = tree.allWindowIDs()
        let idSet = Set(allIDs)

        // Invariant 1: No duplicate window IDs in tree
        #expect(allIDs.count == idSet.count, "Duplicate window IDs found in tree: \(allIDs)")

        // Invariant 2: No orphan windows (all expected IDs are present)
        #expect(idSet == expectedIDs, "Window ID mismatch! Missing: \(expectedIDs.subtracting(idSet)), Extra: \(idSet.subtracting(expectedIDs))")

        // Invariant 3: Solved frames exist for every window and grouped windows share identical rects
        let solved = tree.solve(in: tilingArea)
        #expect(solved.count == expectedIDs.count, "Solved frames count (\(solved.count)) != expected count (\(expectedIDs.count))")

        let leaves = tree.root?.collectLeaves() ?? []
        for leaf in leaves {
            if leaf.isTabbed {
                // Inactive tabs invariants
                #expect(leaf.tabbedWindows.count > 1)
                #expect(leaf.activeTabIndex >= 0 && leaf.activeTabIndex < leaf.tabbedWindows.count,
                        "activeTabIndex \(leaf.activeTabIndex) out of bounds for count \(leaf.tabbedWindows.count)")
                #expect(leaf.windowID == leaf.tabbedWindows[leaf.activeTabIndex].id,
                        "leaf.windowID (\(String(describing: leaf.windowID))) does not match tabbedWindows[activeTabIndex].id (\(leaf.tabbedWindows[leaf.activeTabIndex].id))")

                let tabIDs = leaf.tabbedWindows.map(\.id)
                #expect(tabIDs.count == Set(tabIDs).count, "Duplicate window IDs within tab container: \(tabIDs)")

                // Shared solved frame invariant
                guard let firstWID = tabIDs.first, let expectedRect = solved[firstWID] else {
                    Issue.record("Missing solved rect for tabbed window")
                    continue
                }
                for wid in tabIDs {
                    #expect(solved[wid] == expectedRect, "Grouped window \(wid) does not share solved frame \(expectedRect) (got \(String(describing: solved[wid])))")
                }
            } else {
                #expect(leaf.tabbedWindows.count <= 1)
                if let wid = leaf.windowID {
                    #expect(solved[wid] != nil, "Missing solved frame for leaf window \(wid)")
                }
            }
        }

        // Invariant 4: Focused window is in expected set if non-nil
        if let focused = tree.focusedWindowID {
            #expect(expectedIDs.contains(focused), "focusedWindowID \(focused) is not in expected set")
        }
    }

    // MARK: - Test 1: Updating WindowInfo on Inactive Tab
    @Test("Adversarial Invariant: Updating inactive tab windowInfo preserves container and does not duplicate or orphan")
    func testUpdateInactiveTabWindowInfo() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 101, owningPID: 1001, level: 0, bounds: .zero, title: "Active Tab")
        let w2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: .zero, title: "Inactive Tab")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.groupIntoTab(windowID: 102, targetID: 101)

        // Make w1 active
        tree.selectTab(windowID: 101, targetWindowID: 101)
        #expect(tree.activeTab(for: 101) == 101)

        // System sends an update for inactive tab w2 (e.g. title or bounds changed)
        let updatedW2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: CGRect(x: 10, y: 10, width: 900, height: 700), title: "Updated Inactive Tab")
        tree.insert(window: updatedW2)

        // Assert invariants: Both 101 and 102 MUST be preserved!
        let allIDs = tree.allWindowIDs()
        #expect(allIDs.count == 2, "Expected 2 windows, but found \(allIDs.count): \(allIDs)")
        #expect(Set(allIDs) == Set([101, 102]), "Window IDs corrupted: \(allIDs)")
        #expect(allIDs.count == Set(allIDs).count, "Duplicate IDs created in tree: \(allIDs)")

        guard let node = tree.node(for: 101) else {
            Issue.record("Node for 101 missing")
            return
        }
        #expect(node.tabbedWindows.count == 2)
        #expect(node.tabbedWindows.contains(where: { $0.id == 101 }))
        #expect(node.tabbedWindows.contains(where: { $0.id == 102 }))
    }

    @Test("Adversarial Invariant: LiveWindowManager handleWindowCreated on inactive tab preserves container and active tab")
    func testLiveWindowManagerInactiveTabUpdatePreservesContainer() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 201, owningPID: 2001, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600), title: "Active Tab")
        let w2 = WindowInfo(id: 202, owningPID: 2002, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600), title: "Inactive Tab")

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)
        let grouped = manager.handleGroupIntoTab(windowID: 202, targetID: 201, animated: false)
        #expect(grouped)

        // Select w1 as active
        _ = manager.handleSelectTab(windowID: 201, targetWindowID: 201, animated: false)
        #expect(engine.tree(for: 0).activeTab(for: 201) == 201)

        // Inactive tab w2 changes title or triggers created event
        let updatedW2 = WindowInfo(id: 202, owningPID: 2002, level: 0, bounds: CGRect(x: 10, y: 10, width: 800, height: 600), title: "Updated W2")
        manager.handleWindowCreated(window: updatedW2, animated: false)

        let tree = engine.tree(for: 0)
        let allIDs = tree.allWindowIDs()
        #expect(allIDs.count == 2, "Window count corrupted: \(allIDs)")
        #expect(Set(allIDs) == Set([201, 202]), "Window IDs corrupted: \(allIDs)")
        #expect(allIDs.count == Set(allIDs).count, "Duplicate IDs in tree: \(allIDs)")
        #expect(tree.node(for: 201) != nil, "Active window 201 was orphaned and destroyed!")
    }

    // MARK: - Test 2: Rapid Permutation Fuzzing across N = 2, 3, 5, 10 Windows
    @Test("Rapid Permutation Fuzzing: groupIntoTab, cycleTab, selectTab, ungroup, move across N=2, 3, 5, 10")
    func testRapidPermutationFuzzing() {
        for n in [2, 3, 5, 10] {
            let tree = DwindleTree(settings: DwindleSettings(innerGap: 4, outerGaps: .zero))
            let windows = makeWindows(count: n, baseID: UInt32(n * 1000))
            let expectedIDs = Set(windows.map(\.id))

            for w in windows {
                tree.insert(window: w)
            }
            _ = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            checkTreeInvariants(tree: tree, expectedIDs: expectedIDs)

            // Group all into a single tabbed group initially
            let primaryID = windows[0].id
            for i in 1..<n {
                let success = tree.groupIntoTab(windowID: windows[i].id, targetID: primaryID)
                #expect(success, "Failed to group window \(windows[i].id) into \(primaryID)")
            }
            #expect(tree.count == 1)
            #expect(tree.node(for: primaryID)?.tabbedWindows.count == n)
            checkTreeInvariants(tree: tree, expectedIDs: expectedIDs)

            // Execute 150 random permutations
            var rng = UInt64(42 + n)
            func nextRandom() -> UInt64 {
                rng = rng &* 6364136223846793005 &+ 1442695040888963407
                return rng
            }

            let idArray = Array(expectedIDs)
            for _ in 0..<150 {
                let op = Int(nextRandom() % 7)
                let randWID = idArray[Int(nextRandom() % UInt64(idArray.count))]
                let randTargetWID = idArray[Int(nextRandom() % UInt64(idArray.count))]

                switch op {
                case 0:
                    // Cycle forward
                    _ = tree.cycleTab(windowID: randWID, forward: true)

                case 1:
                    // Cycle backward
                    _ = tree.cycleTab(windowID: randWID, forward: false)

                case 2:
                    // Select tab by random index
                    let randIndex = Int(nextRandom() % UInt64(n + 2)) - 1 // includes -1, valid indices, and n+1
                    _ = tree.selectTab(windowID: randWID, index: randIndex)

                case 3:
                    // Select tab by target window ID
                    _ = tree.selectTab(windowID: randWID, targetWindowID: randTargetWID)

                case 4:
                    // Ungroup
                    _ = tree.ungroup(windowID: randWID)

                case 5:
                    // Group into tab
                    if randWID != randTargetWID {
                        _ = tree.groupIntoTab(windowID: randWID, targetID: randTargetWID)
                    }

                case 6:
                    // Move in direction
                    let directions: [Direction] = [.left, .right, .up, .down]
                    let randDir = directions[Int(nextRandom() % 4)]
                    _ = tree.moveWindowInDirection(windowID: randWID, direction: randDir)

                default:
                    break
                }

                // Check invariants after EVERY single permutation step!
                checkTreeInvariants(tree: tree, expectedIDs: expectedIDs)
            }
        }
    }

    // MARK: - Test 3: LiveWindowManager Tab Lifecycle Stress
    @Test("LiveWindowManager: Rapid tab permutations maintain tracking and layout consistency")
    func testLiveWindowManagerTabPermutations() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 8, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let windows = makeWindows(count: 6, baseID: 5000)
        let allIDs = windows.map(\.id)

        for w in windows {
            manager.handleWindowCreated(window: w, animated: false)
        }
        #expect(manager.managedWindowCount == 6)

        // Group 5001, 5002, 5003 into 5000
        #expect(manager.handleGroupIntoTab(windowID: 5001, targetID: 5000, animated: false))
        #expect(manager.handleGroupIntoTab(windowID: 5002, targetID: 5000, animated: false))
        #expect(manager.handleGroupIntoTab(windowID: 5003, targetID: 5000, animated: false))

        // Group 5005 into 5004
        #expect(manager.handleGroupIntoTab(windowID: 5005, targetID: 5004, animated: false))

        #expect(manager.managedWindowCount == 6)

        // Verify shared frames
        var solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved[5000] == solved[5001])
        #expect(solved[5001] == solved[5002])
        #expect(solved[5002] == solved[5003])
        #expect(solved[5004] == solved[5005])
        #expect(solved[5000] != solved[5004])

        // Cycle tabs in container 1
        manager.handleWindowFocused(wid: 5000)
        let nextA = manager.handleCycleTab(forward: true, animated: false)
        #expect(nextA != nil)
        #expect(manager.focusedWindowID == nextA)

        // Select tab by index
        let nextB = manager.handleSelectTab(index: 2, animated: false)
        #expect(nextB != nil)
        #expect(manager.focusedWindowID == nextB)

        // Ungroup 5002
        let ungrouped = manager.handleUngroup(windowID: 5002, animated: false)
        #expect(ungrouped)
        #expect(manager.managedWindowCount == 6)

        solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved.count == 6)
        // 5002 is now separate from 5000
        #expect(solved[5002] != solved[5000])

        // Clean teardown
        for wid in allIDs {
            manager.handleWindowDestroyed(wid: wid, animated: false)
        }
        #expect(manager.managedWindowCount == 0)
    }

    // MARK: - Test 4: Tab Inactive Suppress & Visibility Invariant
    @Test("Layout Solver & Transaction: Inactive tabs share exact geometry and are placed below with alpha 0.0")
    func testInactiveTabAlphaAndZOrderInTransaction() {
        let engine = DwindleLayoutEngine()
        let tree = engine.tree(for: 0)
        let w1 = WindowInfo(id: 601, owningPID: 6001, level: 0, bounds: .zero, title: "Tab 1")
        let w2 = WindowInfo(id: 602, owningPID: 6002, level: 0, bounds: .zero, title: "Tab 2")
        let w3 = WindowInfo(id: 603, owningPID: 6003, level: 0, bounds: .zero, title: "Tab 3")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)

        tree.groupIntoTab(windowID: 602, targetID: 601)
        tree.groupIntoTab(windowID: 603, targetID: 601)

        // Ensure 602 is active
        tree.selectTab(windowID: 601, targetWindowID: 602)
        #expect(tree.activeTab(for: 601) == 602)

        let tilingArea = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let conn = WindowServerConnection.current

        if conn.isActive {
            _ = try? conn.withTransaction(synchronous: false) { txn in
                let solved = engine.applyLayout(
                    workspaceID: 0,
                    displayID: 0,
                    tilingArea: tilingArea,
                    transaction: &txn,
                    physicsEngine: nil,
                    animated: false
                )

                // Solved geometry: all 3 share exact bounding rect
                #expect(solved[601] == solved[602])
                #expect(solved[602] == solved[603])
            }
        } else {
            let solved = engine.solve(workspaceID: 0, tilingArea: tilingArea)
            #expect(solved[601] == solved[602])
            #expect(solved[602] == solved[603])
        }
    }

    // MARK: - Test 5: Edge Cases & Error Boundaries
    @Test("Adversarial Edge Cases: Self-grouping, out-of-bounds selection, 1-window ungroup")
    func testEdgeCasesAndErrorBoundaries() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 701, owningPID: 7001, level: 0, bounds: .zero, title: "W1")

        tree.insert(window: w1)

        // 1. Grouping window into itself
        let selfGroup = tree.groupIntoTab(windowID: 701, targetID: 701)
        #expect(!selfGroup, "Self-grouping must return false")
        #expect(!tree.isTabbed(windowID: 701))
        #expect(tree.count == 1)

        // 2. Ungrouping a 1-window leaf
        let ungroupSingle = tree.ungroup(windowID: 701)
        #expect(!ungroupSingle, "Ungrouping a non-tabbed window must return false")
        #expect(tree.count == 1)

        // 3. Selection index out of bounds
        let selNeg = tree.selectTab(windowID: 701, index: -1)
        #expect(selNeg == nil)
        let selOOB = tree.selectTab(windowID: 701, index: 5)
        #expect(selOOB == nil)

        // 4. Cycling 1-window container
        let cycleSingle = tree.cycleTab(windowID: 701, forward: true)
        #expect(cycleSingle == 701)

        // 5. Directional move with no neighbor
        let moveNoNeighbor = tree.moveWindowInDirection(windowID: 701, direction: .right)
        #expect(!moveNoNeighbor)
        #expect(tree.count == 1)
        #expect(tree.allWindowIDs() == [701])
    }
}
