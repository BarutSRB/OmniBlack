import Foundation
import CoreGraphics
import Testing
@testable import OmniCore

@Suite("OmniCore Tabbed Window Containers & Window Manipulation Tests")
struct TabContainerTests {

    @Test("Group Two Windows Into A Tab Container")
    func testGroupTwoWindowsIntoTab() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 101, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Terminal 1")
        let w2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Terminal 2")

        tree.insert(window: w1)
        tree.insert(window: w2)
        #expect(tree.count == 2)

        let success = tree.groupIntoTab(windowID: 102, targetID: 101)
        #expect(success)
        #expect(tree.count == 1)
        #expect(tree.isTabbed(windowID: 101))
        #expect(tree.isTabbed(windowID: 102))

        let tabs = tree.tabbedWindows(for: 101)
        #expect(tabs?.count == 2)
        #expect(tabs?.map(\.id) == [101, 102])

        // Solved frames: both windows receive the exact same rectangular geometry
        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(solved[101] != nil)
        #expect(solved[102] != nil)
        #expect(solved[101] == solved[102])
    }

    @Test("Group In Direction Merges Neighboring Window Into Tab")
    func testGroupInDirection() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 201, owningPID: 2001, level: 0, bounds: .zero, title: "Left")
        let w2 = WindowInfo(id: 202, owningPID: 2002, level: 0, bounds: .zero, title: "Right")

        tree.insert(window: w1)
        tree.insert(window: w2)
        _ = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // Window 202 is to the right of 201
        let success = tree.groupInDirection(windowID: 202, direction: .left)
        #expect(success)
        #expect(tree.count == 1)
        #expect(tree.isTabbed(windowID: 201))
        #expect(tree.isTabbed(windowID: 202))
    }

    @Test("Cycle Tabs Forward and Backward in Tabbed Container")
    func testCycleTabs() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 301, owningPID: 3001, level: 0, bounds: .zero, title: "Tab 1")
        let w2 = WindowInfo(id: 302, owningPID: 3002, level: 0, bounds: .zero, title: "Tab 2")
        let w3 = WindowInfo(id: 303, owningPID: 3003, level: 0, bounds: .zero, title: "Tab 3")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.groupIntoTab(windowID: 302, targetID: 301)

        tree.insert(window: w3)
        tree.groupIntoTab(windowID: 303, targetID: 301)

        #expect(tree.count == 1)
        #expect(tree.tabbedWindows(for: 301)?.count == 3)

        // Initial active tab after last group is 303
        #expect(tree.activeTab(for: 301) == 303)

        // Cycle forward: 303 -> 301 -> 302 -> 303
        let next1 = tree.cycleTab(windowID: 301, forward: true)
        #expect(next1 == 301)
        #expect(tree.focusedWindowID == 301)

        let next2 = tree.cycleTab(windowID: 301, forward: true)
        #expect(next2 == 302)
        #expect(tree.focusedWindowID == 302)

        let next3 = tree.cycleTab(windowID: 301, forward: true)
        #expect(next3 == 303)

        // Cycle backward: 303 -> 302
        let prev1 = tree.cycleTab(windowID: 301, forward: false)
        #expect(prev1 == 302)
    }

    @Test("Direct Tab Selection By Index and Window ID")
    func testSelectTab() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 401, owningPID: 4001, level: 0, bounds: .zero, title: "A")
        let w2 = WindowInfo(id: 402, owningPID: 4002, level: 0, bounds: .zero, title: "B")
        let w3 = WindowInfo(id: 403, owningPID: 4003, level: 0, bounds: .zero, title: "C")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)
        tree.groupIntoTab(windowID: 402, targetID: 401)
        tree.groupIntoTab(windowID: 403, targetID: 401)

        // Select by index 0 (window 401)
        let sel0 = tree.selectTab(windowID: 401, index: 0)
        #expect(sel0 == 401)
        #expect(tree.activeTab(for: 401) == 401)

        // Select by window ID 402
        let selB = tree.selectTab(windowID: 401, targetWindowID: 402)
        #expect(selB)
        #expect(tree.activeTab(for: 401) == 402)
    }

    @Test("Ungroup Tab Extracts Window Into Separate Tile")
    func testUngroupTab() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 501, owningPID: 5001, level: 0, bounds: .zero, title: "Editor")
        let w2 = WindowInfo(id: 502, owningPID: 5002, level: 0, bounds: .zero, title: "Browser")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.groupIntoTab(windowID: 502, targetID: 501)
        #expect(tree.count == 1)

        // Ungroup window 502
        let ok = tree.ungroup(windowID: 502)
        #expect(ok)
        #expect(tree.count == 2)
        #expect(!tree.isTabbed(windowID: 501))
        #expect(!tree.isTabbed(windowID: 502))

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(solved[501] != nil)
        #expect(solved[502] != nil)
        #expect(solved[501] != solved[502]) // Distinct split tiles
    }

    @Test("Removing One Tab From 3-Tab Group Preserves Remaining 2 Tabs")
    func testRemoveOneTabPreservesGroup() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 601, owningPID: 6001, level: 0, bounds: .zero, title: "Tab 1")
        let w2 = WindowInfo(id: 602, owningPID: 6002, level: 0, bounds: .zero, title: "Tab 2")
        let w3 = WindowInfo(id: 603, owningPID: 6003, level: 0, bounds: .zero, title: "Tab 3")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)
        tree.groupIntoTab(windowID: 602, targetID: 601)
        tree.groupIntoTab(windowID: 603, targetID: 601)

        #expect(tree.count == 1)
        #expect(tree.tabbedWindows(for: 601)?.count == 3)

        // Remove tab 602
        let removed = tree.remove(windowID: 602)
        #expect(removed)
        #expect(tree.count == 1)
        #expect(tree.isTabbed(windowID: 601))
        #expect(tree.tabbedWindows(for: 601)?.count == 2)
        #expect(tree.tabbedWindows(for: 601)?.map(\.id) == [601, 603])
    }

    @Test("Move Window In Direction Repositions Window Beside Neighbor")
    func testMoveWindowInDirection() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 701, owningPID: 7001, level: 0, bounds: .zero, title: "Left")
        let w2 = WindowInfo(id: 702, owningPID: 7002, level: 0, bounds: .zero, title: "Right Top")
        let w3 = WindowInfo(id: 703, owningPID: 7003, level: 0, bounds: .zero, title: "Right Bottom")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)
        _ = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(tree.count == 3)

        // Move 701 to the right beside its neighbor
        let ok = tree.moveWindowInDirection(windowID: 701, direction: .right)
        #expect(ok)
        #expect(tree.count == 3)
        #expect(tree.focusedWindowID == 701)

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(solved.count == 3)
    }

    @Test("Tab removal shifts activeTabIndex correctly when removed tab precedes active tab")
    func testActiveIndexShiftOnTabRemoval() {
        let node = DwindleNode(windowID: 1)
        let w2 = WindowInfo(id: 2, owningPID: 100, level: 0, bounds: .zero, title: "W2")
        let w3 = WindowInfo(id: 3, owningPID: 100, level: 0, bounds: .zero, title: "W3")
        let w4 = WindowInfo(id: 4, owningPID: 100, level: 0, bounds: .zero, title: "W4")

        node.addTab(window: w2, makeActive: false)
        node.addTab(window: w3, makeActive: false)
        node.addTab(window: w4, makeActive: false)
        #expect(node.tabbedWindows.count == 4)

        // Select W3 (index 2)
        node.selectTab(at: 2)
        #expect(node.activeTabIndex == 2)
        #expect(node.windowID == 3)

        // Remove W1 (index 0) which is < activeTabIndex (2)
        let removed = node.removeTab(windowID: 1)
        #expect(removed)
        #expect(node.tabbedWindows.count == 3)
        // activeTabIndex must shift from 2 to 1, still pointing to W3!
        #expect(node.activeTabIndex == 1)
        #expect(node.windowID == 3)

        // Select W4 (index 2) and remove W4 (tail active tab)
        node.selectTab(at: 2)
        #expect(node.activeTabIndex == 2)
        #expect(node.windowID == 4)
        node.removeTab(windowID: 4)
        #expect(node.tabbedWindows.count == 2)
        // activeTabIndex must clamp to 1, pointing to W3
        #expect(node.activeTabIndex == 1)
        #expect(node.windowID == 3)
    }

    @Test("addTab with existing window selects existing index instead of appending duplicate")
    func testAddTabDuplicateIndex() {
        let node = DwindleNode(windowID: 10)
        let w2 = WindowInfo(id: 20, owningPID: 200, level: 0, bounds: .zero, title: "W20")
        let w3 = WindowInfo(id: 30, owningPID: 200, level: 0, bounds: .zero, title: "W30")

        node.addTab(window: w2, makeActive: false)
        node.addTab(window: w3, makeActive: false)
        #expect(node.tabbedWindows.count == 3)
        #expect(node.activeTabIndex == 0)

        // Re-add W20 with makeActive = true
        node.addTab(window: w2, makeActive: true)
        #expect(node.tabbedWindows.count == 3)
        // Must point to index 1 (W20), NOT index 2 (count - 1)
        #expect(node.activeTabIndex == 1)
        #expect(node.windowID == 20)

        // Re-add W10 with makeActive = true
        let w1 = WindowInfo(id: 10, owningPID: 200, level: 0, bounds: .zero, title: "W10-updated")
        node.addTab(window: w1, makeActive: true)
        #expect(node.tabbedWindows.count == 3)
        #expect(node.activeTabIndex == 0)
        #expect(node.windowID == 10)
    }

    @Test("findNeighbor from inactive tab in container excludes its own container")
    func testFindNeighborExcludesSelfContainerForInactiveTab() {
        let tree = DwindleTree(settings: DwindleSettings(innerGap: 8, outerGaps: .zero))
        let w1 = WindowInfo(id: 801, owningPID: 8001, level: 0, bounds: .zero, title: "Tab 1 (Left)")
        let w2 = WindowInfo(id: 802, owningPID: 8002, level: 0, bounds: .zero, title: "Tab 2 (Left Inactive)")
        let w3 = WindowInfo(id: 803, owningPID: 8003, level: 0, bounds: .zero, title: "Tile 3 (Right)")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)
        _ = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // Group 802 into 801's container
        let grouped = tree.groupIntoTab(windowID: 802, targetID: 801)
        #expect(grouped)
        _ = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // Make 801 active, so 802 is an inactive tab
        tree.selectTab(windowID: 801, targetWindowID: 801)
        #expect(tree.activeTab(for: 801) == 801)

        // Find neighbor from inactive tab 802 toward the right
        // Must find 803 and NOT consider container 801/802 as a candidate for itself
        let neighbor = tree.findNeighbor(from: 802, direction: .right)
        #expect(neighbor == 803)

        // Toward the left, there is no neighbor
        let leftNeighbor = tree.findNeighbor(from: 802, direction: .left)
        #expect(leftNeighbor == nil)
    }

    @Test("focusedWindowID didSet automatically synchronizes active tab in container")
    func testFocusedWindowIDSyncsActiveTab() {
        let tree = DwindleTree(settings: .default)
        let w1 = WindowInfo(id: 901, owningPID: 9001, level: 0, bounds: .zero, title: "Tab 1")
        let w2 = WindowInfo(id: 902, owningPID: 9002, level: 0, bounds: .zero, title: "Tab 2")
        let w3 = WindowInfo(id: 903, owningPID: 9003, level: 0, bounds: .zero, title: "Tab 3")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)
        tree.groupIntoTab(windowID: 902, targetID: 901)
        tree.groupIntoTab(windowID: 903, targetID: 901)

        // Make 901 active
        tree.selectTab(windowID: 901, targetWindowID: 901)
        #expect(tree.activeTab(for: 901) == 901)

        // Directly assign focusedWindowID to inactive tab 902
        tree.focusedWindowID = 902
        #expect(tree.activeTab(for: 901) == 902)
        #expect(tree.node(for: 901)?.activeTabIndex == 1)

        // Directly assign focusedWindowID to inactive tab 903
        tree.focusedWindowID = 903
        #expect(tree.activeTab(for: 901) == 903)
        #expect(tree.node(for: 901)?.activeTabIndex == 2)

        // Directly assign focusedWindowID back to tab 901
        tree.focusedWindowID = 901
        #expect(tree.activeTab(for: 901) == 901)
        #expect(tree.node(for: 901)?.activeTabIndex == 0)
    }
}
