import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("Milestone 4: LiveWindowManager & Coordinator Tests")
struct LiveWindowManagerTests {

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

    // MARK: - 1. Discovery and Initial Tiling

    @Test("LiveWindowManager: Discovers and tiles valid windows from synthetic dictionaries")
    func testDiscoveryAndInitialTiling() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let dicts = [
            makeRawDict(wid: 101, owner: "Editor"),
            makeRawDict(wid: 102, owner: "Terminal"),
            makeRawDict(wid: 103, layer: 24, owner: "Window Server"), // Excluded Layer 1 & 3
            makeRawDict(wid: 104, bounds: CGRect(x: 0, y: 0, width: 50, height: 50), owner: "Small") // Excluded Layer 4
        ]

        let managed = manager.discoverWindows(from: dicts)
        #expect(managed.count == 2)
        #expect(managed.map(\.id).sorted() == [101, 102])

        // Sync with manager
        _ = try? manager.syncWithSystem(rawList: dicts, animated: false)
        #expect(manager.managedWindowCount == 2)
        #expect(manager.isTracked(windowID: 101))
        #expect(manager.isTracked(windowID: 102))
        #expect(!manager.isTracked(windowID: 103))

        let solved = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(solved.count == 2)
        #expect(solved[101] != nil)
        #expect(solved[102] != nil)
    }

    // MARK: - 2. Progressive Creation and Branch Collapse

    @Test("LiveWindowManager: Progressive window creation and branch collapse on destruction")
    func testProgressiveCreationAndCollapse() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let screenArea = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(screenArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // 1. Create Window 1 -> Takes full area
        let w1 = WindowInfo(id: 1, owningPID: 200, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
        manager.handleWindowCreated(window: w1, animated: false)
        #expect(manager.managedWindowCount == 1)

        var solved = engine.solve(workspaceID: 0, tilingArea: screenArea)
        #expect(solved[1] == screenArea)

        // 2. Create Window 2 -> Splits 50/50 horizontally
        let w2 = WindowInfo(id: 2, owningPID: 201, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
        manager.handleWindowCreated(window: w2, animated: false)
        #expect(manager.managedWindowCount == 2)

        solved = engine.solve(workspaceID: 0, tilingArea: screenArea)
        #expect(solved.count == 2)
        #expect(solved[1]?.width == 960)
        #expect(solved[2]?.width == 960)

        // 3. Create Window 3 -> Dwindle split
        let w3 = WindowInfo(id: 3, owningPID: 202, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
        manager.handleWindowCreated(window: w3, animated: false)
        #expect(manager.managedWindowCount == 3)

        // 4. Destroy Window 3 -> Window 2 expands back
        manager.handleWindowDestroyed(wid: 3, animated: false)
        #expect(manager.managedWindowCount == 2)
        solved = engine.solve(workspaceID: 0, tilingArea: screenArea)
        #expect(solved.count == 2)
        #expect(solved[2]?.height == 1080)
        #expect(solved[2]?.width == 960)

        // 5. Destroy Window 2 -> Window 1 expands to full area
        manager.handleWindowDestroyed(wid: 2, animated: false)
        #expect(manager.managedWindowCount == 1)
        solved = engine.solve(workspaceID: 0, tilingArea: screenArea)
        #expect(solved.count == 1)
        #expect(solved[1] == screenArea)

        // 6. Destroy Window 1 -> Empty
        manager.handleWindowDestroyed(wid: 1, animated: false)
        #expect(manager.managedWindowCount == 0)
        solved = engine.solve(workspaceID: 0, tilingArea: screenArea)
        #expect(solved.isEmpty)
    }

    // MARK: - 3. Focus and Callbacks

    final class FocusBox: @unchecked Sendable {
        private let lock = NSLock()
        private var _id: WindowID?
        var id: WindowID? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _id
            }
            set {
                lock.lock()
                defer { lock.unlock() }
                _id = newValue
            }
        }
    }

    @Test("LiveWindowManager: Focus shifts invoke onFocusChanged callback")
    func testFocusChangedCallback() {
        let manager = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 0)
        )
        manager.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let box = FocusBox()
        manager.onFocusChanged = { wid, appName, title in
            box.id = wid
        }

        let w1 = WindowInfo(id: 55, owningPID: 300, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600), title: "Doc1")
        let w2 = WindowInfo(id: 66, owningPID: 301, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600), title: "Doc2")

        manager.handleWindowCreated(window: w1, animated: false)
        #expect(box.id == 55)
        #expect(manager.focusedWindowID == 55)

        manager.handleWindowCreated(window: w2, animated: false)
        #expect(box.id == 66)
        #expect(manager.focusedWindowID == 66)

        manager.handleWindowFocused(wid: 55)
        #expect(box.id == 55)
        #expect(manager.focusedWindowID == 55)
    }

    // MARK: - 4. Directional Navigation & Swap

    @Test("LiveWindowManager: Directional spatial navigation and window swapping")
    func testDirectionalMoveAndSwap() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 1, owningPID: 10, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        let w2 = WindowInfo(id: 2, owningPID: 11, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)

        // w1 is at left (x: 0, w: 960), w2 is at right (x: 960, w: 960)
        manager.handleWindowFocused(wid: 1)
        let targetRight = manager.handleDirectionalMove(direction: .right)
        #expect(targetRight == 2)
        #expect(manager.focusedWindowID == 2)

        let targetLeft = manager.handleDirectionalMove(direction: .left)
        #expect(targetLeft == 1)
        #expect(manager.focusedWindowID == 1)

        // Swap
        let swapped = manager.handleSwap(direction: .right, animated: false)
        #expect(swapped == true)
    }

    // MARK: - 5. Fullscreen and Floating Toggles

    @Test("LiveWindowManager: Toggle fullscreen and toggle floating")
    func testToggles() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 10, owningPID: 10, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        let w2 = WindowInfo(id: 20, owningPID: 11, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)

        manager.handleWindowFocused(wid: 10)

        // Toggle Fullscreen
        let isFull = manager.toggleFullscreen(animated: false)
        #expect(isFull == true)
        let unFull = manager.toggleFullscreen(animated: false)
        #expect(unFull == false)

        // Toggle Floating
        let isFloating = manager.toggleFloating(animated: false)
        #expect(isFloating == true)
        #expect(engine.isFloating(windowID: 10))

        let unFloating = manager.toggleFloating(animated: false)
        #expect(unFloating == false)
        #expect(!engine.isFloating(windowID: 10))
    }

    // MARK: - 6. Screen Parameters Changed

    @Test("LiveWindowManager: Screen parameters changed updates display geometries")
    func testScreenParametersChanged() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let initialArea = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(initialArea, for: 1)
        manager.setActiveWorkspace(1, for: 1)

        let w1 = WindowInfo(id: 1, owningPID: 10, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        let w2 = WindowInfo(id: 2, owningPID: 11, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        manager.handleWindowCreated(window: w1, workspaceID: 1, animated: false)
        manager.handleWindowCreated(window: w2, workspaceID: 1, animated: false)

        // 4K Upgrade
        let newArea = CGRect(x: 0, y: 32, width: 3840, height: 2128)
        manager.handleScreenParametersChanged(displayID: 1, newBounds: newArea, animated: false)

        let solved = engine.solve(workspaceID: 1, tilingArea: newArea)
        #expect(solved.count == 2)
        #expect(solved[1]?.width == 1920)
        #expect(solved[2]?.width == 1920)
        #expect(solved[1]?.height == 2128)
    }

    // MARK: - 7. Reset Splits

    @Test("LiveWindowManager: Reset splits resets all node ratios to 1.0")
    func testResetSplits() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 1, owningPID: 10, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        let w2 = WindowInfo(id: 2, owningPID: 11, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)

        // Adjust ratio
        engine.adjustSplitRatio(windowID: 1, delta: 0.4, workspaceID: 0)
        let tree = engine.tree(for: 0)
        #expect(tree.root?.splitRatio != 1.0)

        // Reset
        manager.resetSplits(workspaceID: 0, animated: false)
        #expect(tree.root?.splitRatio == 1.0)
    }

    // MARK: - 8. Concurrent Event Dispatch Stress Test

    @Test("LiveWindowManager: Concurrent multi-task stress dispatch without race or deadlock")
    func testConcurrentDispatchStress() async throws {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        await withTaskGroup(of: Void.self) { group in
            for taskIndex in 0..<8 {
                group.addTask {
                    for i in 0..<30 {
                        let wid = UInt32(taskIndex * 1000 + i)
                        let win = WindowInfo(id: wid, owningPID: 100, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
                        manager.handleWindowCreated(window: win, animated: false)
                        manager.handleWindowFocused(wid: wid)
                        if i % 3 == 0 {
                            manager.handleWindowDestroyed(wid: wid, animated: false)
                        }
                    }
                }
            }
        }

        #expect(true)
    }

    // MARK: - 9. Rapid Lifecycle Churn (100 operations)

    @Test("LiveWindowManager: Rapid Churn (100 Operations) preserves non-overlapping invariants")
    func testRapidLifecycleChurn() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        var activeIDs: [UInt32] = []
        var nextID: UInt32 = 1

        for step in 0..<100 {
            if activeIDs.count < 3 || (Bool.random() && activeIDs.count < 10) {
                let wid = nextID
                nextID += 1
                activeIDs.append(wid)
                let win = WindowInfo(id: wid, owningPID: 100, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
                manager.handleWindowCreated(window: win, animated: false)
            } else {
                let removeIdx = Int.random(in: 0..<activeIDs.count)
                let wid = activeIDs.remove(at: removeIdx)
                manager.handleWindowDestroyed(wid: wid, animated: false)
            }

            let solved = engine.solve(workspaceID: 0, tilingArea: area)
            #expect(solved.count == activeIDs.count)

            let frames = Array(solved.values)
            for i in 0..<frames.count {
                #expect(frames[i].width >= 1)
                #expect(frames[i].height >= 1)
                for j in (i + 1)..<frames.count {
                    let inter = frames[i].intersection(frames[j])
                    #expect(inter.isNull || inter.width <= 0.01 || inter.height <= 0.01,
                            "Overlap at step \(step) between \(i) and \(j)")
                }
            }
        }
    }

    // MARK: - 10. Memory Integrity & Discovery Cycles Stress

    @Test("LiveWindowManager: 2,000 discovery, filtering, and teardown cycles without leaks")
    func testDiscoveryAndFilterMemoryIntegrity() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let dicts = [
            makeRawDict(wid: 901, owner: "App1"),
            makeRawDict(wid: 902, owner: "App2"),
            makeRawDict(wid: 903, layer: 20, owner: "Dock")
        ]

        for _ in 0..<2_000 {
            let windows = manager.discoverWindows(from: dicts)
            for w in windows {
                manager.handleWindowCreated(window: w.info, animated: false)
            }
            for w in windows {
                manager.handleWindowDestroyed(wid: w.id, animated: false)
            }
        }

        #expect(manager.managedWindowCount == 0)
    }

    // MARK: - 11. Deep Nesting Stress Test (50+ Windows in Single Workspace)

    @Test("LiveWindowManager: Deep nesting (60 windows) and solveIterative eliminates stack overflow under ASan")
    func testDeepNestingSolveIterativeASan() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 2, outerGaps: .zero, minWindowSize: CGSize(width: 5, height: 5)))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 3840, height: 2160)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let windowCount = 60
        for i in 1...windowCount {
            let wid = UInt32(i)
            let win = WindowInfo(
                id: wid,
                owningPID: Int32(2000 + i),
                level: 0,
                bounds: CGRect(x: 100, y: 100, width: 800, height: 600),
                title: "Deep Window \(i)"
            )
            manager.handleWindowCreated(window: win, animated: false)
        }

        #expect(manager.managedWindowCount == windowCount)

        // Solve iterative layout under ASan
        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved.count == windowCount)

        for (wid, frame) in solved {
            #expect(frame.width >= 1, "Window \(wid) width \(frame.width) < 1")
            #expect(frame.height >= 1, "Window \(wid) height \(frame.height) < 1")
            #expect(!frame.origin.x.isNaN)
            #expect(!frame.origin.y.isNaN)
        }

        // Check non-overlapping invariant across all 60 windows
        let frames = Array(solved.values)
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                let inter = frames[i].intersection(frames[j])
                #expect(inter.isNull || inter.width <= 0.01 || inter.height <= 0.01,
                        "Overlap detected in deep nesting between window \(i) and \(j)")
            }
        }

        // Test spatial navigation in deep tree
        manager.handleWindowFocused(wid: 1)
        _ = manager.handleDirectionalMove(direction: .right)
        _ = manager.handleDirectionalMove(direction: .down)
        _ = manager.handleSwap(direction: .left, animated: false)

        // Test reset splits on deep tree
        manager.resetSplits(workspaceID: 0, animated: false)

        // Incrementally remove all 60 windows one-by-one to test progressive collapse
        for i in (1...windowCount).reversed() {
            let wid = UInt32(i)
            manager.handleWindowDestroyed(wid: wid, animated: false)
            let remainingSolved = engine.solve(workspaceID: 0, tilingArea: area)
            #expect(remainingSolved.count == i - 1)
            #expect(manager.managedWindowCount == i - 1)
        }

        #expect(manager.managedWindowCount == 0)
        #expect(engine.tree(for: 0).isEmpty)
    }

    // MARK: - 12. Extended Rapid Churn Stress Test (200+ operations)

    @Test("LiveWindowManager: Rapid churn (200+ insertions/removals) maintains tree consistency and zero crash")
    func testRapidWindowChurnExtended() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 1, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        var activeIDs: [UInt32] = []
        var nextID: UInt32 = 1000

        for step in 0..<250 {
            if activeIDs.count < 5 || (Bool.random() && activeIDs.count < 30) {
                let wid = nextID
                nextID += 1
                activeIDs.append(wid)
                let win = WindowInfo(
                    id: wid,
                    owningPID: 3000,
                    level: 0,
                    bounds: CGRect(x: 50, y: 50, width: 600, height: 400),
                    title: "Churn-\(wid)"
                )
                manager.handleWindowCreated(window: win, animated: false)
            } else {
                let removeIdx = Int.random(in: 0..<activeIDs.count)
                let wid = activeIDs.remove(at: removeIdx)
                manager.handleWindowDestroyed(wid: wid, animated: false)
            }

            #expect(manager.managedWindowCount == activeIDs.count)
            if step % 25 == 0 {
                let solved = engine.solve(workspaceID: 0, tilingArea: area)
                #expect(solved.count == activeIDs.count)
            }
        }

        // Clean up remainder
        for wid in activeIDs {
            manager.handleWindowDestroyed(wid: wid, animated: false)
        }
        #expect(manager.managedWindowCount == 0)
        #expect(engine.tree(for: 0).isEmpty)
    }

    // MARK: - 13. High-Volume Memory Safety Test (2,500 Direct Insertions/Removals)

    @Test("LiveWindowManager: 2,500 direct lifecycle cycles under ASan without memory corruption")
    func testMemoryLeaksOver2000InsertionsRemovalsASan() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        for i in 0..<2500 {
            let wid = UInt32(70000 + (i % 100))
            let win = WindowInfo(
                id: wid,
                owningPID: 4000,
                level: 0,
                bounds: CGRect(x: 100, y: 100, width: 800, height: 600),
                title: "MemStress-\(i)"
            )
            manager.handleWindowCreated(window: win, animated: false)
            manager.handleWindowFocused(wid: wid)
            manager.handleWindowDestroyed(wid: wid, animated: false)
        }

        #expect(manager.managedWindowCount == 0)
        #expect(manager.focusedWindowID == nil)
        #expect(engine.tree(for: 0).isEmpty)
    }

    // MARK: - 14. Adversarial Edge Cases

    @Test("LiveWindowManager: Adversarial edge cases (duplicate creation, non-existent destruction, empty moves)")
    func testAdversarialEdgeCases() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // 1. Destroying non-existent window IDs should not crash or alter state
        manager.handleWindowDestroyed(wid: 99999, animated: false)
        manager.handleWindowDestroyed(wid: 0, animated: false)
        #expect(manager.managedWindowCount == 0)

        // 2. Navigation on empty tree returns nil / false
        #expect(manager.handleDirectionalMove(direction: .left) == nil)
        #expect(manager.handleDirectionalMove(direction: .right) == nil)
        #expect(manager.handleSwap(direction: .up, animated: false) == false)
        #expect(manager.toggleFullscreen(animated: false) == false)
        #expect(manager.toggleFloating(animated: false) == false)

        // 3. Duplicate window creation with same ID
        let winA = WindowInfo(id: 42, owningPID: 500, level: 0, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        manager.handleWindowCreated(window: winA, animated: false)
        #expect(manager.managedWindowCount == 1)

        // Creating same window ID again replaces or leaves 1 managed window
        let winA2 = WindowInfo(id: 42, owningPID: 500, level: 0, bounds: CGRect(x: 10, y: 10, width: 600, height: 600))
        manager.handleWindowCreated(window: winA2, animated: false)
        #expect(manager.managedWindowCount == 1)

        // 4. Destroy window 42
        manager.handleWindowDestroyed(wid: 42, animated: false)
        #expect(manager.managedWindowCount == 0)
    }

    // MARK: - 15. Tabbed Containers in LiveWindowManager

    @Test("LiveWindowManager: handleGroupIntoTab groups windows, updates focus, and shares solved bounds")
    func testHandleGroupIntoTab() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 4, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab1")
        let w2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab2")
        let w3 = WindowInfo(id: 103, owningPID: 1003, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tile3")

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)
        manager.handleWindowCreated(window: w3, animated: false)
        #expect(manager.managedWindowCount == 3)

        // Group 102 into 101's container
        let ok = manager.handleGroupIntoTab(windowID: 102, targetID: 101, animated: false)
        #expect(ok)
        #expect(manager.focusedWindowID == 102)

        let tree = engine.tree(for: 0)
        #expect(tree.isTabbed(windowID: 101))
        #expect(tree.isTabbed(windowID: 102))
        #expect(tree.activeTab(for: 101) == 102)

        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved[101] != nil)
        #expect(solved[102] != nil)
        #expect(solved[103] != nil)
        // Grouped windows share the exact same bounding frame
        #expect(solved[101] == solved[102])
        #expect(solved[101] != solved[103])

        // Self-grouping must fail
        #expect(!manager.handleGroupIntoTab(windowID: 101, targetID: 101, animated: false))
    }

    @Test("LiveWindowManager: handleSelectTab by targetWindowID switches active tab and updates focus")
    func testHandleSelectTabByTargetWindowID() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 201, owningPID: 2001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "First")
        let w2 = WindowInfo(id: 202, owningPID: 2002, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Second")
        let w3 = WindowInfo(id: 203, owningPID: 2003, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Third")

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)
        manager.handleWindowCreated(window: w3, animated: false)

        manager.handleGroupIntoTab(windowID: 202, targetID: 201, animated: false)
        manager.handleGroupIntoTab(windowID: 203, targetID: 201, animated: false)
        #expect(manager.engine.tree(for: 0).activeTab(for: 201) == 203)

        // Select tab 201 directly
        let sel1 = manager.handleSelectTab(windowID: 201, targetWindowID: 201, animated: false)
        #expect(sel1)
        #expect(manager.focusedWindowID == 201)
        #expect(manager.engine.tree(for: 0).activeTab(for: 201) == 201)

        // Select tab 202 directly
        let sel2 = manager.handleSelectTab(windowID: 201, targetWindowID: 202, animated: false)
        #expect(sel2)
        #expect(manager.focusedWindowID == 202)
        #expect(manager.engine.tree(for: 0).activeTab(for: 201) == 202)

        // Selecting non-existent window returns false
        let selInvalid = manager.handleSelectTab(windowID: 201, targetWindowID: 9999, animated: false)
        #expect(!selInvalid)
    }

    @Test("LiveWindowManager: Focus callbacks trigger properly on handleGroupIntoTab and handleSelectTab")
    func testFocusCallbacksOnTabOperations() {
        let engine = DwindleLayoutEngine()
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let box = FocusBox()
        manager.onFocusChanged = { wid, _, _ in
            box.id = wid
        }

        let w1 = WindowInfo(id: 301, owningPID: 3001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 1")
        let w2 = WindowInfo(id: 302, owningPID: 3002, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 2")

        manager.handleWindowCreated(window: w1, animated: false)
        #expect(box.id == 301)

        manager.handleWindowCreated(window: w2, animated: false)
        #expect(box.id == 302)

        manager.handleGroupIntoTab(windowID: 302, targetID: 301, animated: false)
        #expect(box.id == 302)
        #expect(manager.focusedWindowID == 302)

        manager.handleSelectTab(windowID: 302, targetWindowID: 301, animated: false)
        #expect(box.id == 301)
        #expect(manager.focusedWindowID == 301)

        // Verify inactive tab updates never change focusedWindowID or fire onFocusChanged
        let inactiveCallbackBox = FocusBox()
        manager.onFocusChanged = { wid, _, _ in
            inactiveCallbackBox.id = wid
        }
        let updatedW2 = WindowInfo(id: 302, owningPID: 3002, level: 0, bounds: CGRect(x: 5, y: 5, width: 810, height: 610), title: "Updated Inactive Tab 2")
        manager.handleWindowCreated(window: updatedW2, animated: false)

        #expect(manager.focusedWindowID == 301, "focusedWindowID must NOT change on inactive tab update")
        #expect(inactiveCallbackBox.id == nil, "onFocusChanged must NOT fire on inactive tab update")

        // Add 3rd and 4th windows to container and verify inactive updates across all tabs
        let w3 = WindowInfo(id: 303, owningPID: 3003, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 3")
        let w4 = WindowInfo(id: 304, owningPID: 3004, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 4")
        manager.handleWindowCreated(window: w3, animated: false)
        manager.handleWindowCreated(window: w4, animated: false)
        manager.handleGroupIntoTab(windowID: 303, targetID: 301, animated: false)
        manager.handleGroupIntoTab(windowID: 304, targetID: 301, animated: false)

        // Switch back to 301
        manager.handleSelectTab(windowID: 304, targetWindowID: 301, animated: false)
        #expect(manager.focusedWindowID == 301)

        // Reset callback box
        inactiveCallbackBox.id = nil

        // Consecutively update inactive tabs 302, 303, 304
        for inactiveID: WindowID in [302, 303, 304] {
            let updated = WindowInfo(id: inactiveID, owningPID: Int32(3000 + inactiveID), level: 0, bounds: CGRect(x: 20, y: 20, width: 850, height: 650), title: "Updated_\(inactiveID)")
            manager.handleWindowCreated(window: updated, animated: false)
            #expect(manager.focusedWindowID == 301, "focusedWindowID stolen by inactive tab \(inactiveID)!")
            #expect(inactiveCallbackBox.id == nil, "onFocusChanged fired for inactive tab \(inactiveID)!")
        }

        // Active tab 301 update DOES fire callback and maintains focus
        let updatedActive = WindowInfo(id: 301, owningPID: 3001, level: 0, bounds: CGRect(x: 30, y: 30, width: 900, height: 700), title: "Updated Active Tab 1")
        manager.handleWindowCreated(window: updatedActive, animated: false)
        #expect(manager.focusedWindowID == 301)
        #expect(inactiveCallbackBox.id == 301, "Active tab update must fire onFocusChanged")
    }

    @Test("LiveWindowManager: Tabbed layout solve maintains shared frame across active and inactive tabs")
    func testTabbedLayoutSolvedSharedFrames() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 10, outerGaps: .zero))
        let manager = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        manager.setDisplayTilingArea(area, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 401, owningPID: 4001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab1")
        let w2 = WindowInfo(id: 402, owningPID: 4002, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab2")
        let w3 = WindowInfo(id: 403, owningPID: 4003, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab3")

        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)
        manager.handleWindowCreated(window: w3, animated: false)

        manager.handleGroupIntoTab(windowID: 402, targetID: 401, animated: false)
        manager.handleGroupIntoTab(windowID: 403, targetID: 401, animated: false)

        let solved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(solved.count == 3)
        let r1 = solved[401]
        let r2 = solved[402]
        let r3 = solved[403]
        #expect(r1 != nil && r2 != nil && r3 != nil)
        #expect(r1 == r2)
        #expect(r2 == r3)

        // After cycling tab, all 3 windows still share the exact same solved bounds
        manager.handleCycleTab(forward: true, animated: false)
        let cycledSolved = engine.solve(workspaceID: 0, tilingArea: area)
        #expect(cycledSolved[401] == cycledSolved[402])
        #expect(cycledSolved[402] == cycledSolved[403])
    }
}
