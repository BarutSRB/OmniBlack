import Testing
import CoreGraphics
import Foundation
import OmniBridge
@testable import OmniCore

@Suite("OmniCore Dwindle Layout Engine Tests")
struct DwindleTests {

    private func makeWindow(id: UInt32, bounds: CGRect = .zero, title: String? = nil, level: Int32 = 0) -> WindowInfo {
        WindowInfo(id: id, owningPID: 1000, level: level, bounds: bounds, title: title ?? "Window \(id)")
    }

    // MARK: - 1. Single Window

    @Test("Single Window Fullscreen Mode Takes Full Tiling Area")
    func testSingleWindowFullscreen() {
        let tree = DwindleTree()
        tree.settings.singleWindowMode = .fullscreen
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        let w1 = makeWindow(id: 1)
        tree.insert(window: w1)

        #expect(tree.count == 1)
        #expect(tree.isEmpty == false)

        let solved = tree.solve(in: area)
        #expect(solved.count == 1)
        #expect(solved[1] == area)

        let node1 = tree.node(for: 1)
        #expect(node1 != nil)
        #expect(node1?.isLeaf == true)
        #expect(node1?.windowID == 1)
        #expect(node1?.rect == area)
    }

    @Test("Single Window Tiled Mode Respects Outer Gaps")
    func testSingleWindowTiledWithOuterGaps() {
        var settings = DwindleSettings.default
        settings.singleWindowMode = .tiled
        settings.outerGaps = GapInsets(top: 10, left: 15, bottom: 20, right: 25)
        let tree = DwindleTree(settings: settings)

        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        tree.insert(window: makeWindow(id: 1))

        let solved = tree.solve(in: area)
        let expected = CGRect(
            x: 15,
            y: 10,
            width: 1920 - 15 - 25,
            height: 1080 - 10 - 20
        )
        #expect(solved[1] == expected)
    }

    @Test("Single Window Fit Mode Maintains Aspect Square")
    func testSingleWindowFitMode() {
        var settings = DwindleSettings.default
        settings.singleWindowMode = .fit
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)

        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        tree.insert(window: makeWindow(id: 1))

        let solved = tree.solve(in: area)
        let frame = solved[1]!
        #expect(frame.width == frame.height)
        #expect(frame.height == 1080)
        #expect(frame.midX == area.midX)
        #expect(frame.midY == area.midY)
    }

    // MARK: - 2. Two Windows Split

    @Test("Two Windows Split Horizontally on Landscape Screen")
    func testTwoWindowsSplit() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        settings.defaultSplitRatio = 1.0 // equal 50/50
        let tree = DwindleTree(settings: settings)

        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)

        tree.insert(window: makeWindow(id: 2))
        let solved = tree.solve(in: area)

        #expect(tree.count == 2)
        #expect(solved.count == 2)

        let frame1 = solved[1]!
        let frame2 = solved[2]!

        // Side-by-side
        #expect(frame1.origin.x == 0)
        #expect(frame1.origin.y == 0)
        #expect(frame1.width == 960)
        #expect(frame1.height == 1080)

        #expect(frame2.origin.x == 960)
        #expect(frame2.origin.y == 0)
        #expect(frame2.width == 960)
        #expect(frame2.height == 1080)
    }

    @Test("Two Windows With Inner and Outer Gaps")
    func testTwoWindowsWithGaps() {
        var settings = DwindleSettings.default
        settings.innerGap = 12
        settings.outerGap = 16
        settings.defaultSplitRatio = 1.0
        let tree = DwindleTree(settings: settings)

        let area = CGRect(x: 0, y: 0, width: 1000, height: 600)
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))

        let solved = tree.solve(in: area)
        let f1 = solved[1]!
        let f2 = solved[2]!

        // Check outer gap
        #expect(abs(f1.minX - 16) < 0.5)
        #expect(abs(f1.minY - 16) < 0.5)
        #expect(abs(f1.maxY - (600 - 16)) < 0.5)

        #expect(abs(f2.maxX - (1000 - 16)) < 0.5)
        #expect(abs(f2.minY - 16) < 0.5)
        #expect(abs(f2.maxY - (600 - 16)) < 0.5)

        // Check inner gap between windows
        let gapBetween = f2.minX - f1.maxX
        #expect(abs(gapBetween - 12) < 0.5)
    }

    // MARK: - 3. Three-Window Spiral

    @Test("Three Windows Form Dwindle Fibonacci Spiral")
    func testThreeWindowSpiral() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        settings.smartSplit = true
        settings.splitWidthMultiplier = 1.0
        let tree = DwindleTree(settings: settings)

        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)

        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        // Window 2 was 960x1080 (width < height) -> vertical split
        tree.insert(window: makeWindow(id: 3), target: 2)
        let solved = tree.solve(in: area)

        #expect(tree.count == 3)
        let f1 = solved[1]!
        let f2 = solved[2]!
        let f3 = solved[3]!

        // W1 left half
        #expect(f1 == CGRect(x: 0, y: 0, width: 960, height: 1080))

        // W2 top right
        #expect(f2 == CGRect(x: 960, y: 0, width: 960, height: 540))

        // W3 bottom right
        #expect(f3 == CGRect(x: 960, y: 540, width: 960, height: 540))
    }

    // MARK: - 4. Four-Window Spiral

    @Test("Four Windows Complete Spiral Cycle Clockwise")
    func testFourWindowSpiral() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        settings.smartSplit = true
        settings.splitWidthMultiplier = 1.0
        let tree = DwindleTree(settings: settings)

        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)

        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        tree.insert(window: makeWindow(id: 3), target: 2)
        _ = tree.solve(in: area)

        // W3 was 960x540 (width >= height) -> horizontal split
        tree.insert(window: makeWindow(id: 4), target: 3)
        let solved = tree.solve(in: area)

        #expect(tree.count == 4)
        let f1 = solved[1]!
        let f2 = solved[2]!
        let f3 = solved[3]!
        let f4 = solved[4]!

        #expect(f1 == CGRect(x: 0, y: 0, width: 960, height: 1080))
        #expect(f2 == CGRect(x: 960, y: 0, width: 960, height: 540))
        #expect(f3 == CGRect(x: 960, y: 540, width: 480, height: 540))
        #expect(f4 == CGRect(x: 1440, y: 540, width: 480, height: 540))
    }

    // MARK: - 5. Node Removal & Tree Collapse

    @Test("Removing Windows Promotes Siblings and Collapses Branches Cleanly")
    func testNodeRemovalAndTreeCollapse() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 3), target: 2)
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 4), target: 3)
        _ = tree.solve(in: area)

        #expect(tree.count == 4)

        // Step 1: Remove window 4 -> window 3 expands to full bottom-right half (960x540)
        let removed4 = tree.remove(windowID: 4)
        #expect(removed4 == true)
        #expect(tree.count == 3)

        var solved = tree.solve(in: area)
        #expect(solved[4] == nil)
        #expect(solved[3] == CGRect(x: 960, y: 540, width: 960, height: 540))
        #expect(solved[2] == CGRect(x: 960, y: 0, width: 960, height: 540))
        #expect(solved[1] == CGRect(x: 0, y: 0, width: 960, height: 1080))

        // Step 2: Remove window 3 -> window 2 expands to full right half (960x1080)
        let removed3 = tree.remove(windowID: 3)
        #expect(removed3 == true)
        #expect(tree.count == 2)

        solved = tree.solve(in: area)
        #expect(solved[3] == nil)
        #expect(solved[2] == CGRect(x: 960, y: 0, width: 960, height: 1080))
        #expect(solved[1] == CGRect(x: 0, y: 0, width: 960, height: 1080))

        // Step 3: Remove window 2 -> window 1 becomes root leaf (1920x1080)
        let removed2 = tree.remove(windowID: 2)
        #expect(removed2 == true)
        #expect(tree.count == 1)
        #expect(tree.root?.isLeaf == true)

        solved = tree.solve(in: area)
        #expect(solved[2] == nil)
        #expect(solved[1] == area)

        // Step 4: Remove window 1 -> tree is empty
        let removed1 = tree.remove(windowID: 1)
        #expect(removed1 == true)
        #expect(tree.count == 0)
        #expect(tree.isEmpty == true)
        #expect(tree.root == nil)

        solved = tree.solve(in: area)
        #expect(solved.isEmpty == true)
    }

    @Test("Removing First Child Promotes Second Child Correctly")
    func testRemoveFirstChildPromotion() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        tree.insert(window: makeWindow(id: 10))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 20))
        _ = tree.solve(in: area)

        #expect(tree.count == 2)

        // Remove window 10 (the first child)
        let ok = tree.remove(windowID: 10)
        #expect(ok == true)
        #expect(tree.count == 1)
        #expect(tree.root?.windowID == 20)

        let solved = tree.solve(in: area)
        #expect(solved[20] == area)
    }

    // MARK: - 6. Gap Calculations & Non-overlapping

    @Test("Gaps Guarantee Non-overlapping Window Rectangles")
    func testGapsCalculationsNoOverlap() {
        var settings = DwindleSettings.default
        settings.innerGap = 16
        settings.outerGap = 20
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)

        for id in 1...6 {
            tree.insert(window: makeWindow(id: UInt32(id)))
            _ = tree.solve(in: area)
        }

        let solved = tree.solve(in: area)
        #expect(solved.count == 6)

        // Verify all windows are within display area minus outer gap
        let usable = CGRect(x: 20, y: 20, width: 2560 - 40, height: 1440 - 40)
        for (wid, frame) in solved {
            #expect(frame.minX >= usable.minX - 0.1, "Window \(wid) violates left outer gap")
            #expect(frame.minY >= usable.minY - 0.1, "Window \(wid) violates top outer gap")
            #expect(frame.maxX <= usable.maxX + 0.1, "Window \(wid) violates right outer gap")
            #expect(frame.maxY <= usable.maxY + 0.1, "Window \(wid) violates bottom outer gap")
        }

        // Verify pairwise non-overlap (strict intersection area must be 0)
        let pairs = Array(solved)
        for i in 0..<pairs.count {
            for j in (i + 1)..<pairs.count {
                let rectA = pairs[i].value
                let rectB = pairs[j].value
                let intersection = rectA.intersection(rectB)
                #expect(intersection.isNull || intersection.width <= 0.01 || intersection.height <= 0.01,
                        "Windows \(pairs[i].key) and \(pairs[j].key) overlap: \(intersection)")
            }
        }
    }

    // MARK: - 7. Ratio Adjustments

    @Test("Adjusting Split Ratio Resizes Active Container")
    func testRatioAdjustments() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        // Initially 50/50: each is 500 wide
        var solved = tree.solve(in: area)
        #expect(solved[1]?.width == 500)
        #expect(solved[2]?.width == 500)

        // Grow window 1 by +0.2 -> split ratio becomes 1.2 (fraction 0.6)
        let adjusted = tree.adjustSplitRatio(windowID: 1, delta: 0.2)
        #expect(adjusted == true)

        solved = tree.solve(in: area)
        #expect(solved[1]?.width == 600)
        #expect(solved[2]?.width == 400)

        // Grow window 2 by +0.4 -> window 2 should get 400 + 200 = 600
        _ = tree.adjustSplitRatio(windowID: 2, delta: 0.4)
        solved = tree.solve(in: area)
        #expect(solved[1]?.width == 400)
        #expect(solved[2]?.width == 600)

        // Clamping check (clamp at 1.9 max)
        _ = tree.adjustSplitRatio(windowID: 2, delta: 10.0)
        solved = tree.solve(in: area)
        #expect(solved[2]?.width == 950) // 1.9 / 2.0 = 0.95 fraction
        #expect(solved[1]?.width == 50)
    }

    // MARK: - 8. Directional Navigation

    @Test("Spatial Directional Navigation in 4-Window Spiral")
    func testDirectionalNavigation() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 3), target: 2)
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 4), target: 3)
        _ = tree.solve(in: area)

        // Solved layout:
        // W1: [0, 0, 960, 1080]
        // W2: [960, 0, 960, 540]
        // W3: [960, 540, 480, 540]
        // W4: [1440, 540, 480, 540]

        // From W1 going right: should find W2 or W3
        let rightOf1 = tree.findNeighbor(from: 1, direction: .right)
        #expect(rightOf1 == 2 || rightOf1 == 3)

        // From W2 going left: should find W1
        let leftOf2 = tree.findNeighbor(from: 2, direction: .left)
        #expect(leftOf2 == 1)

        // From W2 going down: should find W3 or W4
        let downOf2 = tree.findNeighbor(from: 2, direction: .down)
        #expect(downOf2 == 3 || downOf2 == 4)

        // From W3 going right: should find W4
        let rightOf3 = tree.findNeighbor(from: 3, direction: .right)
        #expect(rightOf3 == 4)

        // From W4 going left: should find W3
        let leftOf4 = tree.findNeighbor(from: 4, direction: .left)
        #expect(leftOf4 == 3)

        // From W3 going up: should find W2
        let upOf3 = tree.findNeighbor(from: 3, direction: .up)
        #expect(upOf3 == 2)

        // From W4 going up: should find W2
        let upOf4 = tree.findNeighbor(from: 4, direction: .up)
        #expect(upOf4 == 2)

        // From W3 going left: should find W1
        let leftOf3 = tree.findNeighbor(from: 3, direction: .left)
        #expect(leftOf3 == 1)

        // Move into display edges: returns nil
        #expect(tree.findNeighbor(from: 1, direction: .left) == nil)
        #expect(tree.findNeighbor(from: 2, direction: .up) == nil)
        #expect(tree.findNeighbor(from: 4, direction: .right) == nil)
        #expect(tree.findNeighbor(from: 4, direction: .down) == nil)

        // moveInDirection updates focusedWindowID
        let moved = tree.moveInDirection(windowID: 3, direction: .right)
        #expect(moved == 4)
        #expect(tree.focusedWindowID == 4)
    }

    // MARK: - 9. Window Swapping

    @Test("Swapping Windows Swaps Solved Frames")
    func testWindowSwapping() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        let before = tree.solve(in: area)

        let initial1 = before[1]!
        let initial2 = before[2]!

        let swapped = tree.swap(windowA: 1, windowB: 2)
        #expect(swapped == true)

        let after = tree.solve(in: area)
        #expect(after[1] == initial2)
        #expect(after[2] == initial1)
    }

    // MARK: - 10. Fullscreen & Pseudo Tiling

    @Test("Fullscreen Window Overrides Other Partitions")
    func testFullscreenOverride() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        tree.setFullscreen(windowID: 2, isFullscreen: true)
        let solved = tree.solve(in: area)

        #expect(solved[2] == area)

        tree.setFullscreen(windowID: 2, isFullscreen: false)
        let unfullscreen = tree.solve(in: area)
        #expect(unfullscreen[2]?.width == 960)
    }

    // MARK: - 11. Compositor Integration & Layout Engine

    @Test("DwindleLayoutEngine Multi-Workspace Integration")
    func testLayoutEngineMultiWorkspace() {
        let engine = DwindleLayoutEngine()
        let area1 = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let area2 = CGRect(x: 0, y: 0, width: 2560, height: 1440)

        engine.insert(window: makeWindow(id: 101), workspaceID: 1)
        engine.insert(window: makeWindow(id: 102), workspaceID: 1)

        engine.insert(window: makeWindow(id: 201), workspaceID: 2)
        engine.insert(window: makeWindow(id: 202), workspaceID: 2)
        engine.insert(window: makeWindow(id: 203), workspaceID: 2)

        let solved1 = engine.solve(workspaceID: 1, tilingArea: area1)
        let solved2 = engine.solve(workspaceID: 2, tilingArea: area2)

        #expect(solved1.count == 2)
        #expect(solved2.count == 3)
    }

    @Test("DwindleLayoutEngine Event Dispatch Loop")
    func testEventDispatchLoop() throws {
        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Event: windowCreated
        let res1 = try engine.dispatch(
            event: .windowCreated(makeWindow(id: 1), workspaceID: 0),
            tilingArea: area
        )
        #expect(res1?.count == 1)

        // Event: second windowCreated
        let res2 = try engine.dispatch(
            event: .windowCreated(makeWindow(id: 2), workspaceID: 0),
            tilingArea: area
        )
        #expect(res2?.count == 2)

        // Event: directionalMove
        let res3 = try engine.dispatch(
            event: .directionalMove(1, .right, workspaceID: 0),
            tilingArea: area
        )
        #expect(res3 != nil)
        #expect(engine.tree(for: 0).focusedWindowID == 2)

        // Event: windowDestroyed
        let res4 = try engine.dispatch(
            event: .windowDestroyed(1, workspaceID: 0),
            tilingArea: area
        )
        #expect(res4?.count == 1)
        #expect(res4?[2] == area)
    }

    @Test("Floating Windows Excluded from Tiling Engine")
    func testFloatingWindowExclusions() {
        let engine = DwindleLayoutEngine()
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Standard window
        engine.insert(window: makeWindow(id: 1, level: 0), workspaceID: 0)

        // Floating utility palette (level 3)
        engine.insert(window: makeWindow(id: 99, title: "Palette", level: 3), workspaceID: 0)

        #expect(engine.isFloating(windowID: 99) == true)
        #expect(engine.isFloating(windowID: 1) == false)

        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved.count == 1)
        #expect(solved[1] != nil)
        #expect(solved[99] == nil)
    }

    @Test("ApplyLayout with PhysicsEngine Sets Up Animated Windows")
    func testApplyLayoutWithPhysicsEngine() {
        let engine = DwindleLayoutEngine()
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        engine.insert(window: makeWindow(id: 1, bounds: CGRect(x: 100, y: 100, width: 400, height: 300)), workspaceID: 0)
        engine.insert(window: makeWindow(id: 2, bounds: CGRect(x: 600, y: 100, width: 400, height: 300)), workspaceID: 0)

        // Direct physics animation test (unconditional)
        engine.applyLayout(
            workspaceID: 0,
            displayID: 0,
            tilingArea: area,
            physicsEngine: physics,
            animated: true
        )
        #expect(physics.hasActiveAnimations == true)

        // Test with live connection if active
        let connection = WindowServerConnection.current
        if connection.isActive {
            _ = try? connection.withTransaction(synchronous: false) { context in
                engine.applyLayout(
                    workspaceID: 0,
                    displayID: 0,
                    tilingArea: area,
                    transaction: &context,
                    physicsEngine: physics,
                    animated: true
                )
            }
        }
    }

    // MARK: - 12. Batch Insertion Without Intermediate Solves

    @Test("Batch Insertion Without Solves Maintains Node Identity and Correct Spiral")
    func testBatchInsertionPreservesIdentityAndSpiral() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Set tiling area initially
        _ = tree.solve(in: area)

        // Insert 1, 2, 3, 4 sequentially WITHOUT calling tree.solve() between inserts
        let node1 = tree.insert(window: makeWindow(id: 1))
        let initialUUID1 = node1.id

        let node2 = tree.insert(window: makeWindow(id: 2))
        let initialUUID2 = node2.id

        // Verify node1 kept its exact UUID identity after node2 was split beside it
        #expect(tree.node(for: 1)?.id == initialUUID1)
        #expect(tree.node(for: 1)?.windowID == 1)
        #expect(tree.node(for: 1)?.isLeaf == true)

        let node3 = tree.insert(window: makeWindow(id: 3), target: 2)
        let node4 = tree.insert(window: makeWindow(id: 4), target: 3)

        // Verify all 4 nodes preserved their identity
        #expect(tree.node(for: 1)?.id == initialUUID1)
        #expect(tree.node(for: 2)?.id == initialUUID2)
        #expect(tree.node(for: 3)?.id == node3.id)
        #expect(tree.node(for: 4)?.id == node4.id)

        // Solve and verify the spiral geometry is 100% correct
        let solved = tree.solve(in: area)
        #expect(solved[1] == CGRect(x: 0, y: 0, width: 960, height: 1080))
        #expect(solved[2] == CGRect(x: 960, y: 0, width: 960, height: 540))
        #expect(solved[3] == CGRect(x: 960, y: 540, width: 480, height: 540))
        #expect(solved[4] == CGRect(x: 1440, y: 540, width: 480, height: 540))
    }

    // MARK: - 13. Pseudo-Tiled Mode

    @Test("Pseudo-Tiled Window Preserves Natural Bounds Centered in Tile")
    func testPseudoTiledMode() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        let naturalBounds = CGRect(x: 50, y: 50, width: 400, height: 300)
        tree.insert(window: makeWindow(id: 1, bounds: naturalBounds))
        tree.setPseudo(windowID: 1, isPseudo: true)

        let solved = tree.solve(in: area)
        let frame1 = solved[1]!
        #expect(frame1.width == 400)
        #expect(frame1.height == 300)
        #expect(abs(frame1.midX - area.midX) < 0.5)
        #expect(abs(frame1.midY - area.midY) < 0.5)

        // Toggle pseudo off -> expands to full area
        tree.togglePseudo(windowID: 1)
        let unpseudo = tree.solve(in: area)
        #expect(unpseudo[1] == area)
    }

    // MARK: - 14. Single Window ToggleSplit and PreserveSplit

    @Test("ToggleSplit on Single Window Preserves Orientation on Next Insertion")
    func testSingleWindowToggleSplitPreserved() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 1))

        // On landscape 1920x1080, smart_split would normally pick .horizontal.
        // User explicitly toggles split on window 1 to .vertical before window 2 opens.
        let toggled = tree.toggleSplit(windowID: 1)
        #expect(toggled == true)

        tree.insert(window: makeWindow(id: 2))
        let solved = tree.solve(in: area)

        // Because split was toggled to .vertical, windows should be stacked top-to-bottom!
        let f1 = solved[1]!
        let f2 = solved[2]!
        #expect(f1.width == 1920)
        #expect(f1.height == 540)
        #expect(f2.width == 1920)
        #expect(f2.height == 540)
        #expect(f1.minY == 0)
        #expect(f2.minY == 540)
    }

    // MARK: - 15. Promotion Geometry Refresh

    @Test("Sibling Promotion Refreshes Geometry for Subsequent Splits")
    func testPromotionGeometryRefresh() {
        var settings = DwindleSettings.default
        settings.innerGap = 0
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)

        // Remove window 2 -> window 1 promoted to root covering 1920x1080
        tree.remove(windowID: 2)

        // Insert window 3 without manual solve() beforehand
        tree.insert(window: makeWindow(id: 3))
        let solved = tree.solve(in: area)

        // Window 1 was promoted to root (1920x1080, landscape).
        // It must split horizontally (side-by-side, 960 each), NOT vertically!
        #expect(solved[1]?.width == 960)
        #expect(solved[1]?.height == 1080)
        #expect(solved[3]?.width == 960)
        #expect(solved[3]?.height == 1080)
    }

    // MARK: - 16. Underflow and Tiny Geometry Clamping

    @Test("Layout Solver Never Emits Negative Dimensions in Constrained Area")
    func testConstrainedAreaNoNegativeDimensions() {
        var settings = DwindleSettings.default
        settings.innerGap = 20
        settings.outerGap = 10
        settings.minWindowSize = CGSize(width: 50, height: 50)
        let tree = DwindleTree(settings: settings)

        // Screen area smaller than minWindowSize + gaps
        let tinyArea = CGRect(x: 0, y: 0, width: 40, height: 40)

        for id in 1...5 {
            tree.insert(window: makeWindow(id: UInt32(id)))
        }

        let solved = tree.solve(in: tinyArea)
        #expect(solved.count == 5)
        for (wid, frame) in solved {
            #expect(frame.width >= 1, "Window \(wid) has invalid width: \(frame.width)")
            #expect(frame.height >= 1, "Window \(wid) has invalid height: \(frame.height)")
            #expect(!frame.origin.x.isNaN)
            #expect(!frame.origin.y.isNaN)
        }
    }

    // MARK: - 17. Directional Disambiguation

    @Test("Directional Down Movement Chooses Directly Aligned Window Over Disjoint Window")
    func testDirectionalDownDisambiguation() {
        var settings = DwindleSettings.default
        settings.innerGap = 10
        settings.outerGap = 0
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Manually configure 3 leaves to test directional disambiguation
        tree.insert(window: makeWindow(id: 1))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 2))
        _ = tree.solve(in: area)
        tree.insert(window: makeWindow(id: 3), target: 2)
        _ = tree.solve(in: area)

        // From W2 (top right: [965, 0, 955, 535]), moving down:
        // W3 is directly below ([965, 545, 955, 535]).
        // Moving down MUST choose W3, not W1.
        let downFrom2 = tree.findNeighbor(from: 2, direction: .down)
        #expect(downFrom2 == 3)

        // From W3, moving up MUST choose W2
        let upFrom3 = tree.findNeighbor(from: 3, direction: .up)
        #expect(upFrom3 == 2)
    }

    // MARK: - 18. Dynamic Display ID Resolution in Dispatch Loop

    @Test("Dispatch Resolves Non-Zero Display IDs Automatically")
    func testDispatchNonZeroDisplayID() throws {
        let engine = DwindleLayoutEngine()
        let displayID: CGDirectDisplayID = 1
        let bounds = CGRect(x: 0, y: 0, width: 2560, height: 1440)

        // Register display 1
        _ = try engine.dispatch(
            event: .screenParametersChanged(displayID: displayID, newBounds: bounds, workspaceID: 5)
        )
        engine.setActiveWorkspace(5, for: displayID)

        // Insert window into workspace 5 without passing tilingArea
        let res = try engine.dispatch(
            event: .windowCreated(makeWindow(id: 501), workspaceID: 5)
        )

        #expect(res != nil)
        #expect(res?.count == 1)
        #expect(res?[501] == bounds)
    }

    // MARK: - 19. Ultra-Wide 32:9 Stress Test (12 Windows)

    @Test("Ultra-wide Display Layout Correctly Places 12 Windows Without Overlap")
    func testUltraWideStressTest() {
        var settings = DwindleSettings.default
        settings.innerGap = 8
        settings.outerGap = 12
        let tree = DwindleTree(settings: settings)
        let area = CGRect(x: 0, y: 0, width: 5120, height: 1440)

        for id in 1...12 {
            tree.insert(window: makeWindow(id: UInt32(id)))
        }

        let solved = tree.solve(in: area)
        #expect(solved.count == 12)

        let pairs = Array(solved)
        for i in 0..<pairs.count {
            let rA = pairs[i].value
            #expect(rA.width >= 1)
            #expect(rA.height >= 1)

            for j in (i + 1)..<pairs.count {
                let rB = pairs[j].value
                let inter = rA.intersection(rB)
                #expect(inter.isNull || inter.width <= 0.01 || inter.height <= 0.01,
                        "Collision detected between window \(pairs[i].key) and \(pairs[j].key)")
            }
        }
    }
}
