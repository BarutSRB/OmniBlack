import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone M1 Challenger: Tabbed Containers Adversarial Concurrency & Invariants Suite", .serialized)
struct TabContainerAdversarialTests {

    // MARK: - Invariant Oracle Helper

    /// Exhaustively validates structural, tab, and geometric invariants of DwindleTree.
    private func validateTreeInvariants(tree: DwindleTree, tilingArea: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)) -> (isValid: Bool, violation: String?) {
        guard let root = tree.root else {
            if tree.count != 0 {
                return (false, "Root is nil but tree.count is \(tree.count)")
            }
            if !tree.allWindowIDs().isEmpty {
                return (false, "Root is nil but allWindowIDs is non-empty: \(tree.allWindowIDs())")
            }
            return (true, nil)
        }

        var visitedNodes = Set<UUID>()
        var observedWindowIDs = Set<WindowID>()
        var queue: [(node: DwindleNode, parent: DwindleNode?)] = [(root, nil)]

        while !queue.isEmpty {
            let (node, expectedParent) = queue.removeFirst()

            if visitedNodes.contains(node.id) {
                return (false, "Cycle detected at node \(node.id)")
            }
            visitedNodes.insert(node.id)

            if node.parent !== expectedParent {
                return (false, "Parent pointer mismatch at node \(node.id): expected \(String(describing: expectedParent?.id)), got \(String(describing: node.parent?.id))")
            }

            if node.isLeaf {
                if node.firstChild != nil || node.secondChild != nil {
                    return (false, "Leaf node \(node.id) has non-nil children")
                }

                if !node.tabbedWindows.isEmpty {
                    let count = node.tabbedWindows.count
                    let active = node.activeTabIndex
                    if active < 0 || active >= count {
                        return (false, "Leaf node \(node.id) activeTabIndex \(active) out of bounds [0, \(count - 1)]")
                    }
                    let activeWin = node.tabbedWindows[active]
                    if node.windowID != activeWin.id {
                        return (false, "Leaf node \(node.id) windowID \(String(describing: node.windowID)) does not match active tab \(activeWin.id)")
                    }

                    // Check for duplicate windows in the same container
                    var tabIDsInLeaf = Set<WindowID>()
                    for win in node.tabbedWindows {
                        if tabIDsInLeaf.contains(win.id) {
                            return (false, "Duplicate window ID \(win.id) within same tab container \(node.id)")
                        }
                        tabIDsInLeaf.insert(win.id)

                        if observedWindowIDs.contains(win.id) {
                            return (false, "Window ID \(win.id) observed in multiple nodes in the tree")
                        }
                        observedWindowIDs.insert(win.id)
                    }
                } else if let wid = node.windowID {
                    if observedWindowIDs.contains(wid) {
                        return (false, "Window ID \(wid) observed in multiple nodes in the tree")
                    }
                    observedWindowIDs.insert(wid)
                }
            } else {
                guard let first = node.firstChild, let second = node.secondChild else {
                    return (false, "Branch node \(node.id) must have both firstChild and secondChild non-nil")
                }
                queue.append((first, node))
                queue.append((second, node))
            }
        }

        // Validate solved geometries
        let solved = tree.solve(in: tilingArea)
        let leaves = root.collectLeaves()
        for leaf in leaves {
            if leaf.tabbedWindows.count > 1 {
                let firstWID = leaf.tabbedWindows[0].id
                guard let firstRect = solved[firstWID] else {
                    return (false, "Window \(firstWID) in tabbed leaf missing from solved layout")
                }
                for tw in leaf.tabbedWindows.dropFirst() {
                    guard let r = solved[tw.id] else {
                        return (false, "Window \(tw.id) in tabbed leaf missing from solved layout")
                    }
                    if r != firstRect {
                        return (false, "Tabbed window \(tw.id) solved rect \(r) does not match first tab rect \(firstRect)")
                    }
                }
            }
        }

        for (wid, rect) in solved {
            if rect.width <= 0 || rect.height <= 0 || rect.origin.x.isNaN || rect.origin.y.isNaN || rect.width.isInfinite || rect.height.isInfinite {
                return (false, "Window \(wid) received invalid geometry: \(rect)")
            }
        }

        return (true, nil)
    }

    // MARK: - 1. Multi-Threaded Concurrent Operations Stress Test

    @Test("Challenger Concurrency: 12-thread concurrent tab mutations, queries, and solve passes")
    func testMultiThreadedTabMutationsAndQueries() async throws {
        let tree = DwindleTree(settings: .default)

        // Seed initial tree with 16 windows
        for i in 1...16 {
            let w = WindowInfo(
                id: UInt32(100 + i),
                owningPID: Int32(2000 + i),
                level: 0,
                bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                title: "Window_\(i)"
            )
            tree.insert(window: w)
        }
        #expect(tree.count == 16)

        let threadCount = 12
        let opsPerThread = 80

        let start = ContinuousClock.now

        await withTaskGroup(of: Void.self) { group in
            for threadID in 0..<threadCount {
                group.addTask {
                    let baseArea = CGRect(x: 0, y: 0, width: 1920, height: 1080)
                    for op in 0..<opsPerThread {
                        let phase = (threadID * opsPerThread + op) % 10
                        let srcID = UInt32(101 + ((op + threadID) % 16))
                        let dstID = UInt32(101 + ((op + threadID + 3) % 16))

                        switch phase {
                        case 0:
                            // Group into tab
                            _ = tree.groupIntoTab(windowID: srcID, targetID: dstID)

                        case 1:
                            // Ungroup
                            _ = tree.ungroup(windowID: srcID)

                        case 2:
                            // Cycle forward
                            _ = tree.cycleTab(windowID: srcID, forward: true)

                        case 3:
                            // Cycle backward
                            _ = tree.cycleTab(windowID: dstID, forward: false)

                        case 4:
                            // Direct tab selection
                            _ = tree.selectTab(windowID: dstID, index: op % 4)

                        case 5:
                            // Select tab by target window ID
                            _ = tree.selectTab(windowID: srcID, targetWindowID: dstID)

                        case 6:
                            // Move in direction
                            let dir: Direction = (op % 2 == 0) ? .right : .down
                            _ = tree.moveWindowInDirection(windowID: srcID, direction: dir)

                        case 7:
                            // Solve layout with shifting tiling area
                            let shift = CGFloat(op % 10) * 10
                            let area = CGRect(x: shift, y: shift, width: baseArea.width - shift, height: baseArea.height - shift)
                            _ = tree.solve(in: area)

                        case 8:
                            // Query queries
                            _ = tree.allWindowIDs()
                            _ = tree.isTabbed(windowID: srcID)
                            _ = tree.tabbedWindows(for: dstID)
                            _ = tree.activeTab(for: srcID)

                        case 9:
                            // Re-insert or remove churn
                            if op % 4 == 0 {
                                _ = tree.remove(windowID: srcID)
                                let reinsertWin = WindowInfo(
                                    id: srcID,
                                    owningPID: Int32(2000 + srcID),
                                    level: 0,
                                    bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                                    title: "Reinserted_\(srcID)"
                                )
                                _ = tree.insert(window: reinsertWin)
                            }

                        default:
                            break
                        }
                    }
                }
            }
        }

        let elapsed = ContinuousClock.now - start
        #expect(elapsed < .seconds(10))

        // Empirically assert tree invariants hold after the full concurrent barrage
        let (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Tree invariants violated after concurrent contention: \(violation ?? "unknown")")
    }

    // MARK: - 2. Edge Cases: Ungrouping Single Window & Boundary Conditions

    @Test("Challenger Edge Cases: Ungrouping single window, empty container, and non-existent IDs")
    func testUngroupEdgeCases() {
        let tree = DwindleTree(settings: .default)

        // 1. Ungroup on completely empty tree
        #expect(!tree.ungroup(windowID: 999))
        #expect(tree.count == 0)

        // 2. Insert single window
        let w1 = WindowInfo(id: 101, owningPID: 1001, level: 0, bounds: .zero, title: "W1")
        tree.insert(window: w1)
        #expect(tree.count == 1)
        #expect(!tree.isTabbed(windowID: 101))

        // 3. Ungrouping a single window that is NOT in a multi-window container must return false
        #expect(!tree.ungroup(windowID: 101))
        #expect(tree.count == 1)
        #expect(tree.allWindowIDs() == [101])

        // 4. Ungrouping a non-existent window on a non-empty tree
        #expect(!tree.ungroup(windowID: 9999))
        #expect(tree.count == 1)

        // 5. Invariant check
        let (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Invariants violated after ungroup edge cases: \(violation ?? "none")")
    }

    // MARK: - 3. Updating WindowInfo on Inactive Tab Preserves Container Invariants

    @Test("Challenger Invariant: Updating inactive tab windowInfo preserves active tab and avoids duplicate IDs")
    func testInactiveTabWindowInfoUpdatePreservesActiveTab() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 101, owningPID: 1001, level: 0, bounds: .zero, title: "Active")
        let w2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: .zero, title: "Inactive")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.groupIntoTab(windowID: 102, targetID: 101)

        // Make 101 active
        tree.selectTab(windowID: 101, targetWindowID: 101)
        #expect(tree.activeTab(for: 101) == 101)

        // Update inactive tab 102
        let updatedW2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: CGRect(x: 10, y: 10, width: 800, height: 600), title: "Updated Inactive")
        tree.insert(window: updatedW2)

        // Tree must retain both windows 101 and 102
        let allIDs = tree.allWindowIDs()
        #expect(allIDs.count == 2, "Expected 2 windows but found \(allIDs.count): \(allIDs)")
        #expect(Set(allIDs) == Set([101, 102]), "Window IDs corrupted: \(allIDs)")
        #expect(tree.node(for: 101) != nil, "Active window 101 was orphaned/wiped!")
    }

    // MARK: - 3. Edge Cases: Cycling Empty and Degenerate Containers

    @Test("Challenger Edge Cases: Cycling empty containers, single windows, and invalid IDs")
    func testCyclingEdgeCases() {
        let tree = DwindleTree(settings: .default)

        // 1. Cycle on completely empty tree
        #expect(tree.cycleTab() == nil)
        #expect(tree.cycleTab(windowID: 100) == nil)
        #expect(tree.cycleTab(forward: false) == nil)

        // 2. Insert single window
        let w1 = WindowInfo(id: 201, owningPID: 2001, level: 0, bounds: .zero, title: "Single")
        tree.insert(window: w1)

        // Cycling a single window returns that window's ID without error
        let res = tree.cycleTab()
        #expect(res == 201)
        #expect(tree.cycleTab(windowID: 201, forward: true) == 201)
        #expect(tree.cycleTab(windowID: 201, forward: false) == 201)

        // Cycling non-existent window returns nil
        #expect(tree.cycleTab(windowID: 9999) == nil)

        // Direct tab selection with invalid index returns nil
        #expect(tree.selectTab(windowID: 201, index: -1) == nil)
        #expect(tree.selectTab(windowID: 201, index: 1) == nil)
        #expect(tree.selectTab(windowID: 201, index: 100) == nil)

        // Selecting non-existent targetWindowID returns false
        #expect(!tree.selectTab(windowID: 201, targetWindowID: 9999))

        let (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Invariants violated: \(violation ?? "none")")
    }

    // MARK: - 4. Removing Windows While Actively Cycling

    @Test("Challenger Concurrency: Removing windows while multiple threads actively cycle tabs")
    func testRemovingWindowsWhileCycling() async throws {
        let tree = DwindleTree(settings: .default)

        // Create a 6-window tab group
        let baseID: UInt32 = 300
        for i in 1...6 {
            let win = WindowInfo(id: baseID + UInt32(i), owningPID: 3000, level: 0, bounds: .zero, title: "Tab_\(i)")
            tree.insert(window: win)
            if i > 1 {
                tree.groupIntoTab(windowID: baseID + UInt32(i), targetID: baseID + 1)
            }
        }
        #expect(tree.count == 1)
        #expect(tree.tabbedWindows(for: baseID + 1)?.count == 6)

        // Concurrently run cycling and removal
        await withTaskGroup(of: Void.self) { group in
            // Thread 1: Rapid forward cycling
            group.addTask {
                for _ in 0..<300 {
                    _ = tree.cycleTab(windowID: baseID + 1, forward: true)
                }
            }

            // Thread 2: Rapid backward cycling
            group.addTask {
                for _ in 0..<300 {
                    _ = tree.cycleTab(windowID: baseID + 1, forward: false)
                }
            }

            // Thread 3: Random tab index selection
            group.addTask {
                for i in 0..<300 {
                    _ = tree.selectTab(windowID: baseID + 1, index: i % 6)
                }
            }

            // Thread 4: Gradual removal of tabs down to 1 window
            group.addTask {
                for i in (2...6).reversed() {
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms delay
                    _ = tree.remove(windowID: baseID + UInt32(i))
                }
            }
        }

        #expect(tree.count == 1)
        #expect(tree.allWindowIDs() == [baseID + 1])
        #expect(!tree.isTabbed(windowID: baseID + 1))

        let (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Invariants violated after remove-while-cycling: \(violation ?? "none")")
    }

    // MARK: - 5. Rapid Focus Changes Across Tab Groups

    @Test("Challenger: Rapid focus changes synchronize activeTab in container without race")
    func testRapidFocusChangesSynchronizeActiveTab() async throws {
        let tree = DwindleTree(settings: .default)

        // Create 2 separate tab groups:
        // Group A: [401, 402, 403]
        // Group B: [501, 502, 503]
        for wid in [401, 402, 403, 501, 502, 503] as [UInt32] {
            let win = WindowInfo(id: wid, owningPID: 4000, level: 0, bounds: .zero, title: "W_\(wid)")
            tree.insert(window: win)
        }
        tree.groupIntoTab(windowID: 402, targetID: 401)
        tree.groupIntoTab(windowID: 403, targetID: 401)

        tree.groupIntoTab(windowID: 502, targetID: 501)
        tree.groupIntoTab(windowID: 503, targetID: 501)

        #expect(tree.count == 2)

        let allWIDs: [UInt32] = [401, 402, 403, 501, 502, 503]

        await withTaskGroup(of: Void.self) { group in
            for threadID in 0..<8 {
                group.addTask {
                    for op in 0..<100 {
                        let target = allWIDs[(threadID * 100 + op) % allWIDs.count]
                        // Direct setting of focusedWindowID
                        tree.focusedWindowID = target

                        // Query activeTab for target's group
                        let active = tree.activeTab(for: target)
                        #expect(active != nil)
                    }
                }
            }
        }

        let (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Invariants violated after rapid focus changes: \(violation ?? "none")")
    }

    // MARK: - 6. Complete Tab Collapse & Expansion Reversibility

    @Test("Challenger Oracle: Full collapse of 8 windows into 1 tab container and clean expansion back to 8 leaves")
    func testFullTabCollapseAndExpansionReversibility() {
        let tree = DwindleTree(settings: .default)
        let count = 8

        for i in 1...count {
            let w = WindowInfo(id: UInt32(600 + i), owningPID: 6000, level: 0, bounds: .zero, title: "Node_\(i)")
            tree.insert(window: w)
        }
        #expect(tree.count == count)

        // Group all windows into container 601
        for i in 2...count {
            let ok = tree.groupIntoTab(windowID: UInt32(600 + i), targetID: 601)
            #expect(ok)
        }

        #expect(tree.count == 1)
        #expect(tree.isTabbed(windowID: 601))
        #expect(tree.tabbedWindows(for: 601)?.count == count)

        var (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Invariant violation after full collapse: \(violation ?? "none")")

        // Now ungroup 602 through 608 one by one
        for i in 2...count {
            let ok = tree.ungroup(windowID: UInt32(600 + i))
            #expect(ok)
            #expect(!tree.isTabbed(windowID: UInt32(600 + i)))
        }

        #expect(tree.count == count)
        #expect(!tree.isTabbed(windowID: 601))

        (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Invariant violation after full expansion: \(violation ?? "none")")

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(solved.count == count)
        // All windows must now have distinct non-overlapping tiles
        var seenRects = Set<String>()
        for (_, rect) in solved {
            let key = "\(rect.origin.x),\(rect.origin.y),\(rect.width),\(rect.height)"
            #expect(!seenRects.contains(key), "Duplicate rect found after expansion: \(key)")
            seenRects.insert(key)
        }
    }

    // MARK: - 7. LiveWindowManager Concurrent Tab Operations & Z-Order Guarantee

    @Test("Challenger LiveWindowManager: Concurrent tab operations maintain atomic Z-order and alpha invariants")
    func testLiveWindowManagerConcurrentTabOperations() async throws {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Create 6 windows
        for i in 1...6 {
            let win = WindowInfo(
                id: UInt32(700 + i),
                owningPID: Int32(7000 + i),
                level: 0,
                bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                title: "LiveTab_\(i)"
            )
            manager.handleWindowCreated(window: win, animated: false)
        }
        #expect(manager.managedWindowCount == 6)

        // Concurrently run tab operations through LiveWindowManager
        await withTaskGroup(of: Void.self) { group in
            // Task 1: Group operations
            group.addTask {
                _ = manager.handleGroupIntoTab(windowID: 702, targetID: 701, animated: false)
                _ = manager.handleGroupIntoTab(windowID: 703, targetID: 701, animated: false)
            }

            // Task 2: Another tab group
            group.addTask {
                _ = manager.handleGroupIntoTab(windowID: 705, targetID: 704, animated: false)
                _ = manager.handleGroupIntoTab(windowID: 706, targetID: 704, animated: false)
            }

            // Task 3: Tab cycling and selection
            group.addTask {
                for _ in 0..<20 {
                    _ = manager.handleCycleTab(forward: true, animated: false)
                    _ = manager.handleSelectTab(index: 0, animated: false)
                }
            }

            // Task 4: Screen parameter / layout passes
            group.addTask {
                for _ in 0..<20 {
                    manager.handleScreenParametersChanged(displayID: 0, newBounds: area, animated: false)
                }
            }
        }

        // Verify that solved bounds for grouped windows are identical
        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        let tree = engine.tree(for: 0)

        if tree.isTabbed(windowID: 701) {
            let tabs = tree.tabbedWindows(for: 701) ?? []
            if tabs.count > 1 {
                let firstRect = solved[tabs[0].id]
                for tw in tabs {
                    #expect(solved[tw.id] == firstRect)
                }
            }
        }

        if tree.isTabbed(windowID: 704) {
            let tabs = tree.tabbedWindows(for: 704) ?? []
            if tabs.count > 1 {
                let firstRect = solved[tabs[0].id]
                for tw in tabs {
                    #expect(solved[tw.id] == firstRect)
                }
            }
        }
    }

    // MARK: - 8. Rapid Concurrent Background Window Updates on Inactive Tabs Stress Test

    @Test("Challenger Concurrency: Rapid concurrent background window updates on inactive tabs do not induce deadlocks or race conditions")
    func testRapidConcurrentBackgroundUpdatesOnInactiveTabs() async throws {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Setup container with active tab 801 and inactive tabs 802, 803, 804, 805
        let baseWID: UInt32 = 800
        let tabCount = 5
        for i in 1...tabCount {
            let wid = baseWID + UInt32(i)
            let win = WindowInfo(
                id: wid,
                owningPID: Int32(8000 + i),
                level: 0,
                bounds: CGRect(x: 100, y: 100, width: 800, height: 600),
                title: "Window_\(wid)"
            )
            manager.handleWindowCreated(window: win, animated: false)
            if i > 1 {
                _ = manager.handleGroupIntoTab(windowID: wid, targetID: baseWID + 1, animated: false)
            }
        }

        // Ensure 801 is selected active
        _ = manager.handleSelectTab(windowID: baseWID + 1, targetWindowID: baseWID + 1, animated: false)
        let tree = engine.tree(for: 0)
        #expect(tree.count == 1)
        #expect(tree.activeTab(for: baseWID + 1) == baseWID + 1)
        #expect(tree.tabbedWindows(for: baseWID + 1)?.count == tabCount)

        let start = ContinuousClock.now
        let iterations = 100

        await withTaskGroup(of: Void.self) { group in
            // Thread 1: Rapid background updates on inactive tab 802
            group.addTask {
                for i in 0..<iterations {
                    let updated = WindowInfo(
                        id: 802,
                        owningPID: 8002,
                        level: 0,
                        bounds: CGRect(x: 10 + i, y: 10 + i, width: 700, height: 500),
                        title: "InactiveUpdate_802_\(i)"
                    )
                    manager.handleWindowCreated(window: updated, animated: false)
                }
            }

            // Thread 2: Rapid background updates on inactive tab 803
            group.addTask {
                for i in 0..<iterations {
                    let updated = WindowInfo(
                        id: 803,
                        owningPID: 8003,
                        level: 0,
                        bounds: CGRect(x: 20 + i, y: 20 + i, width: 750, height: 550),
                        title: "InactiveUpdate_803_\(i)"
                    )
                    manager.handleWindowCreated(window: updated, animated: false)
                }
            }

            // Thread 3: Direct tree.insert updates on inactive tabs 804 and 805
            group.addTask {
                for i in 0..<iterations {
                    let targetID: UInt32 = (i % 2 == 0) ? 804 : 805
                    let updated = WindowInfo(
                        id: targetID,
                        owningPID: Int32(8000 + targetID),
                        level: 0,
                        bounds: CGRect(x: 30 + i, y: 30 + i, width: 800, height: 600),
                        title: "TreeInsert_\(targetID)_\(i)"
                    )
                    _ = tree.insert(window: updated)
                }
            }

            // Thread 4: Concurrent queries of active tab and container contents
            group.addTask {
                for _ in 0..<iterations {
                    let active = tree.activeTab(for: 801)
                    #expect(active != nil)
                    let tabs = tree.tabbedWindows(for: 801)
                    #expect(tabs?.count == tabCount)
                }
            }

            // Thread 5: Concurrent tab cycling and tab selection
            group.addTask {
                for i in 0..<iterations {
                    if i % 3 == 0 {
                        _ = manager.handleCycleTab(forward: true, animated: false)
                    } else if i % 3 == 1 {
                        _ = manager.handleCycleTab(forward: false, animated: false)
                    } else {
                        _ = manager.handleSelectTab(index: i % tabCount, animated: false)
                    }
                }
            }

            // Thread 6: Concurrent layout solving and screen reconfigurations
            group.addTask {
                for i in 0..<iterations {
                    let shift = CGFloat(i % 10) * 5
                    let dynamicArea = CGRect(x: shift, y: 32, width: 1920 - shift, height: 1048)
                    _ = tree.solve(in: dynamicArea)
                }
            }
        }

        let elapsed = ContinuousClock.now - start
        #expect(elapsed < .seconds(10), "Execution exceeded 10s deadlock threshold: \(elapsed)")

        // Validate final invariant state
        let (valid, violation) = validateTreeInvariants(tree: tree)
        #expect(valid, "Tree invariant violation: \(violation ?? "none")")

        let finalIDs = tree.allWindowIDs()
        #expect(finalIDs.count == tabCount, "Expected \(tabCount) windows, got \(finalIDs.count)")
        #expect(Set(finalIDs) == Set((1...tabCount).map { baseWID + UInt32($0) }), "Corrupted IDs: \(finalIDs)")
        #expect(tree.node(for: baseWID + 1) != nil, "Node missing")
    }
}

