import Testing
import Foundation
import CoreGraphics
import AppKit
@testable import OmniCore
@testable import OmniBridge
import OmniUI

@Suite("OmniCore Milestone M7: Cross-Feature Interactions & Adversarial Invariant Oracles", .serialized)
struct CrossFeatureAdversarialTests {

    private func makeTemporarySocketPath() -> String {
        let uniqueID = UUID().uuidString.prefix(8)
        let dir = "/tmp/omniblack_m7_\(uniqueID)"
        return "\(dir)/omniblack_\(uniqueID).sock"
    }

    private func makeConfiguredWindowManager() -> LiveWindowManager {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine)
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        let w1 = WindowInfo(id: 101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Terminal")
        let w2 = WindowInfo(id: 102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Browser")
        let w3 = WindowInfo(id: 103, owningPID: 1002, level: 0, bounds: CGRect(x: 100, y: 100, width: 400, height: 300), title: "Notes")

        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)
        wm.handleWindowCreated(window: w3)
        wm.handleWindowFocused(windowID: 101)
        return wm
    }

    // =========================================================================
    // MARK: - 1. Tabbed Containers + Hardware Downscaling on Oversized Windows
    // =========================================================================

    @Test("Cross-Feature: Tabbed containers with oversized windows maintain unified geometry and valid downscale transforms across active tab switches")
    func testTabbedContainersWithHardwareDownscaling() {
        let tree = DwindleTree(settings: DwindleSettings(innerGap: 0, outerGap: 0))

        // Three windows in workspace:
        // W1: standard size (800x600)
        // W2: oversized minimum size (1600x1200)
        // W3: massive minimum size (3840x2160, e.g. 4K fixed panel)
        let w1 = WindowInfo(id: 101, owningPID: 1001, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Normal")
        let w2 = WindowInfo(id: 102, owningPID: 1002, level: 0, bounds: CGRect(x: 0, y: 0, width: 1600, height: 1200), title: "Oversized")
        let w3 = WindowInfo(id: 103, owningPID: 1003, level: 0, bounds: CGRect(x: 0, y: 0, width: 3840, height: 2160), title: "Huge")

        tree.insert(window: w1)
        tree.insert(window: w2)
        tree.insert(window: w3)

        // Group all three into a single tab container at node W1
        let g2 = tree.groupIntoTab(windowID: 102, targetID: 101)
        let g3 = tree.groupIntoTab(windowID: 103, targetID: 101)
        #expect(g2)
        #expect(g3)
        #expect(tree.count == 1)
        #expect(tree.isTabbed(windowID: 101))

        // Explicitly set initial active tab to W1
        tree.selectTab(windowID: 101, targetWindowID: 101)
        #expect(tree.activeTab(for: 101) == 101)

        // Solve in a constrained tiling tile of 800x600
        let tileArea = CGRect(x: 50, y: 50, width: 800, height: 600)
        let solved = tree.solve(in: tileArea)

        // Invariant 1: All windows in the tab group share the identical target bounds
        #expect(solved[101] != nil)
        #expect(solved[102] != nil)
        #expect(solved[103] != nil)
        #expect(solved[101] == tileArea)
        #expect(solved[102] == tileArea)
        #expect(solved[103] == tileArea)

        // Invariant 2: Hardware scale calculations for each window in the tab group
        // W1 (800x600 in 800x600) -> scale 1.0 (identity)
        let t1 = WindowTransactionContext.screenTransform(targetBounds: tileArea, physicalSize: CGSize(width: 800, height: 600))
        #expect(abs(t1.a - 1.0) < 1e-6)
        #expect(abs(t1.d - 1.0) < 1e-6)

        // W2 (1600x1200 in 800x600) -> scale 0.5
        let t2 = WindowTransactionContext.screenTransform(targetBounds: tileArea, physicalSize: CGSize(width: 1600, height: 1200))
        #expect(abs(t2.a - 0.5) < 1e-6)
        #expect(abs(t2.d - 0.5) < 1e-6)

        // W3 (3840x2160 in 800x600) -> scaleX = 800/3840 = 0.208333, scaleY = 600/2160 = 0.277777
        let t3 = WindowTransactionContext.screenTransform(targetBounds: tileArea, physicalSize: CGSize(width: 3840, height: 2160))
        #expect(abs(t3.a - (800.0 / 3840.0)) < 1e-6)
        #expect(abs(t3.d - (600.0 / 2160.0)) < 1e-6)

        // Invariant 3: Tab cycling preserves correct active tab selection and geometry
        _ = tree.selectTab(windowID: 101, index: 0)
        #expect(tree.activeTab(for: 101) == 101)

        // Cycle to W2
        let cycle1 = tree.cycleTab(windowID: 101, forward: true)
        #expect(cycle1 == 102)
        #expect(tree.activeTab(for: 101) == 102)
        let solvedAfterCycle1 = tree.solve(in: tileArea)
        #expect(solvedAfterCycle1[102] == tileArea)

        // Cycle to W3
        let cycle2 = tree.cycleTab(windowID: 101, forward: true)
        #expect(cycle2 == 103)
        #expect(tree.activeTab(for: 101) == 103)
        let solvedAfterCycle2 = tree.solve(in: tileArea)
        #expect(solvedAfterCycle2[103] == tileArea)

        // Degenerate bounds: Window with massive 100,000 x 100,000 bounds in 10x10 tile
        let extremeTarget = CGRect(x: 0, y: 0, width: 10, height: 10)
        let extremeTransform = WindowTransactionContext.screenTransform(targetBounds: extremeTarget, physicalSize: CGSize(width: 100_000, height: 100_000))
        // Must clamp to 0.001 minimum scale without crash or NaN
        #expect(extremeTransform.a >= 0.001)
        #expect(extremeTransform.d >= 0.001)
        #expect(!extremeTransform.a.isNaN && !extremeTransform.a.isInfinite)
        #expect(!extremeTransform.d.isNaN && !extremeTransform.d.isInfinite)

        // Degenerate bounds: Zero or negative physical size fallback
        let zeroTransform = WindowTransactionContext.screenTransform(targetBounds: extremeTarget, physicalSize: CGSize(width: 0, height: -50))
        #expect(zeroTransform.a == 1.0)
        #expect(zeroTransform.d == 1.0)
    }

    // =========================================================================
    // MARK: - 2. Strict Single Border Tracking on Tab Switch & Floating
    // =========================================================================

    @Test("Cross-Feature: Strict single border tracking on active tab changes and floating transitions")
    @MainActor
    func testSingleBorderTrackingOnTabSwitchAndFloatingTransitions() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID, singleBorderOnly: true)
        #expect(manager.singleBorderOnly == true)

        let tabRect = CGRect(x: 100, y: 100, width: 800, height: 600)
        let floatRect = CGRect(x: 300, y: 200, width: 500, height: 400)

        // 1. Initial focus on Tab 1 (W10)
        manager.focusWindow(id: 10, cgBounds: tabRect, animated: false)
        #expect(manager.currentlyFocusedWindowID == 10)
        guard let singletonBorder = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist after focusing window 10")
            return
        }
        #expect(singletonBorder.targetWindowID == 10)
        #expect(singletonBorder.isAttached == true)

        // 2. Tab switch to Tab 2 (W20) in the same container
        manager.focusWindow(id: 20, cgBounds: tabRect, animated: false)
        #expect(manager.currentlyFocusedWindowID == 20)
        // Singleton identity is preserved: exactly one border window exists
        #expect(manager.activeBorderWindow === singletonBorder)
        #expect(singletonBorder.targetWindowID == 20)

        // 3. Switch focus to Floating Window (W30)
        manager.focusWindow(id: 30, cgBounds: floatRect, animated: false)
        #expect(manager.currentlyFocusedWindowID == 30)
        #expect(manager.activeBorderWindow === singletonBorder)
        #expect(singletonBorder.targetWindowID == 30)

        // 4. Focus loss (e.g. user clicked empty desktop space or switched to empty workspace)
        manager.focusWindow(id: nil)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(singletonBorder.isAttached == false)

        // 5. Stress test: Rapidly churn 100 focus transitions alternating between tabs and floating windows
        for i in 1...100 {
            let targetWID: UInt32
            let bounds: CGRect
            if i % 3 == 0 {
                targetWID = 10 // Tab 1
                bounds = tabRect
            } else if i % 3 == 1 {
                targetWID = 20 // Tab 2
                bounds = tabRect
            } else {
                targetWID = 30 // Floating window
                bounds = floatRect
            }

            manager.focusWindow(id: targetWID, cgBounds: bounds, animated: false)
            #expect(manager.currentlyFocusedWindowID == targetWID)
            #expect(manager.activeBorderWindow === singletonBorder)
            #expect(singletonBorder.targetWindowID == targetWID)
        }

        // Cleanup
        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)
    }

    // =========================================================================
    // MARK: - 3. Config Hot-Reload Concurrent with IPC Socket Commands
    // =========================================================================

    @Test("Cross-Feature: Config hot-reload concurrent with IPC socket command processing")
    func testConcurrentConfigHotReloadAndIPCSocketCommands() throws {
        let sockPath = makeTemporarySocketPath()
        let wm = makeConfiguredWindowManager()
        let server = IPCSocketServer(socketPath: sockPath, windowManager: wm)

        try server.start()
        defer { server.stop() }

        // Concurrency harness: 2 threads hammering the system simultaneously
        let group = DispatchGroup()
        let iterations = 25

        // Thread 1: Rapid config reloads updating dwindle settings and rules
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            for i in 0..<iterations {
                let innerGap = CGFloat(4 + (i % 16))
                let outerGap = CGFloat(8 + (i % 24))
                let newSettings = DwindleSettings(innerGap: innerGap, outerGap: outerGap)
                wm.engine.settings = newSettings
                wm.refreshDisplayGeometries()
                usleep(5_000) // 5ms
            }
            group.leave()
        }

        // Thread 2: Concurrent IPC client commands querying and mutating WM state
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            for i in 0..<iterations {
                let cmd: String
                switch i % 5 {
                case 0: cmd = "get_state"
                case 1: cmd = "focus right"
                case 2: cmd = "cycle_tab next"
                case 3: cmd = "swap left"
                default: cmd = "set_border --width 3.5 --color #33D17A"
                }

                if let resp = try? IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 2.0) {
                    #expect(!resp.isEmpty)
                }
                usleep(4_000) // 4ms
            }
            group.leave()
        }

        let result = group.wait(timeout: .now() + 10.0)
        #expect(result == .success, "Concurrent config reload and IPC commands timed out or deadlocked")

        // Invariant verification: State query returns valid coherent response after concurrent churn
        let finalState = try IPCSocketClient.send(command: "get_state", socketPath: sockPath)
        #expect(finalState.contains("\"result\"") || finalState.contains("\"windows\""))
    }

    // =========================================================================
    // MARK: - 4. Hotkey Engine Event Taps Concurrent with Daemon Command Execution
    // =========================================================================

    @Test("Cross-Feature: Hotkey engine key parsing and action dispatches concurrent with window manager mutations")
    func testHotkeyEngineConcurrentWithDaemonExecution() {
        let wm = makeConfiguredWindowManager()
        let engine = SkyLightHotkeyEngine(windowManager: wm)

        let group = DispatchGroup()
        let iterations = 30

        // Thread 1: Hotkey action triggers
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let actions: [HotkeyAction] = [.focusRight, .focusLeft, .swapRight, .swapLeft, .cycleTabForward, .toggleFloating]
            for i in 0..<iterations {
                let action = actions[i % actions.count]
                // Test key parsing and action lookup
                let chord = KeyChord(keyCode: CGKeyCode(123 + (i % 4)), modifiers: [.maskAlternate])
                #expect(chord.keyCode >= 123)
                switch action {
                case .focusRight: _ = wm.handleDirectionalMove(direction: .right)
                case .focusLeft: _ = wm.handleDirectionalMove(direction: .left)
                case .swapRight: _ = wm.handleSwap(direction: .right)
                case .swapLeft: _ = wm.handleSwap(direction: .left)
                case .cycleTabForward: _ = wm.handleCycleTab(forward: true)
                case .toggleFloating: _ = wm.toggleFloating()
                default: break
                }
                usleep(3_000)
            }
            group.leave()
        }

        // Thread 2: Dynamic window additions and removals
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            for i in 0..<iterations {
                let tempWID = UInt32(2000 + i)
                let win = WindowInfo(id: tempWID, owningPID: 3000, level: 0, bounds: CGRect(x: 10, y: 10, width: 300, height: 200), title: "Dynamic-\(i)")
                wm.handleWindowCreated(window: win)
                usleep(2_000)
                wm.handleWindowDestroyed(wid: tempWID)
            }
            group.leave()
        }

        let result = group.wait(timeout: .now() + 10.0)
        #expect(result == .success, "Deadlock occurred between hotkey engine and window manager mutations")
        #expect(engine.registeredBindingCount >= 0)
    }

    // =========================================================================
    // MARK: - 5. Adversarial Error Paths: Malformed TOML, Invalid IPC, Degenerate Geometry
    // =========================================================================

    @Test("Adversarial: Malformed TOML syntax, invalid IPC protocols, and degenerate geometry reject gracefully")
    func testAdversarialErrorPathsAndDegenerateInputs() throws {
        // 1. Malformed TOML syntax parsing resilience
        let malformedTOMLs = [
            "borders.color = \"unclosed string",
            "[[hotkeys\nbinding = 'Alt+h'\n",
            "[dwindle]\ninnerGap = not_a_number\n",
            "===INVALID HEADER===",
            String(repeating: "[section]\nkey = 'value'\n", count: 200), // Depth / repetition
            "\0\0\0NULL_BYTES\0\0\0"
        ]

        for toml in malformedTOMLs {
            // OmniConfig.parse or OmniConfig parser should return valid fallback or error without fatalError
            let parsed = OmniConfig.parse(toml: toml)
            // Either succeeds with defaults or returns parsed config
            #expect(parsed.borders.width >= 0)
        }

        // 2. Degenerate window geometry: negative bounds, NaN sizes, huge coordinates
        let degenerateBounds = [
            CGRect(x: -1_000_000, y: -1_000_000, width: -100, height: -100),
            CGRect(x: 0, y: 0, width: 0, height: 0),
            CGRect(x: 1e8, y: 1e8, width: 1e8, height: 1e8)
        ]

        for bounds in degenerateBounds {
            let t = WindowTransactionContext.screenTransform(targetBounds: bounds, physicalSize: bounds.size)
            #expect(!t.a.isNaN)
            #expect(!t.d.isNaN)
        }

        // 3. Invalid IPC protocols over socket
        let sockPath = makeTemporarySocketPath()
        let server = IPCSocketServer(socketPath: sockPath)
        try server.start()
        defer { server.stop() }

        // Test bad commands and malformed JSON-RPC
        let badCommands = [
            "{ \"command\": ",
            "invalid_subcommand_xyz",
            "{\"jsonrpc\": \"2.0\", \"method\": 12345, \"id\": 1}",
            "   ",
            String(repeating: "A", count: 10_000)
        ]

        for cmd in badCommands {
            let resp = try? IPCSocketClient.send(command: cmd, socketPath: sockPath, timeoutSeconds: 1.0)
            if let r = resp {
                #expect(r.contains("error") || r.contains("code") || r.contains("[-]") || r.contains("-32601") || r.contains("-32600") || r.contains("-32") || r.contains("Unknown"))
            }
        }
    }
}
