import Testing
import Foundation
import CoreGraphics
#if canImport(AppKit)
import AppKit
#endif
@testable import OmniCore

@Suite("OmniCore Milestone M3 Challenger: Backdrop Lifecycle & Unmapping Exit Physics", .serialized)
struct Milestone3BackdropAndLifecycleChallengerTests: Sendable {

    // =========================================================================
    // MARK: - Helper Fixtures
    // =========================================================================

    private func makeLiveManager(
        style: AnimationStyle = .popin(minPercent: 0.87),
        disp1Area: CGRect = CGRect(x: 0, y: 32, width: 1920, height: 1048),
        disp2Area: CGRect = CGRect(x: 1920, y: 0, width: 2560, height: 1440)
    ) -> (LiveWindowManager, HyprlandPhysicsEngine) {
        let engine = DwindleLayoutEngine()
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            filterMatrix: WindowFilterMatrix(selfPID: -1),
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            ),
            defaultAnimationStyle: style
        )
        manager.setDisplayTilingArea(disp1Area, for: 1)
        manager.setDisplayTilingArea(disp2Area, for: 2)
        manager.setActiveWorkspace(1, for: 1)
        manager.setActiveWorkspace(2, for: 2)
        return (manager, physics)
    }

    // =========================================================================
    // MARK: - 1. Backdrop Panel Rapid Toggles & Churn
    // =========================================================================

#if canImport(AppKit)
    @Test("BackdropStress: 100 rapid open/close toggles preserve level 2 and visibility invariants")
    @MainActor
    func testRapidBackdropOpenClose100Cycles() async throws {
        let (wm, _) = makeLiveManager()
        let displayID: CGDirectDisplayID = 1

        wm.specialWorkspaceManager.addWindow(1001, toSpecial: "scratch")

        for cycle in 1...100 {
            // Open
            wm.toggleSpecialWorkspace(name: "scratch", on: displayID)
            #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: displayID) == "special:scratch", "Cycle \(cycle) open: activeSpecialWorkspace should be special:scratch")
            let openPanel = wm.backdropPanel(for: displayID)
            #expect(openPanel != nil, "Cycle \(cycle) open: backdrop panel must exist")
            #expect(openPanel?.level == NSWindow.Level(2), "Cycle \(cycle) open: backdrop panel must be at level 2")
            #expect(openPanel?.isVisible == true, "Cycle \(cycle) open: backdrop panel must be visible")

            // Close
            wm.toggleSpecialWorkspace(name: "scratch", on: displayID)
            #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: displayID) == nil, "Cycle \(cycle) close: activeSpecialWorkspace should be nil")
            let closedPanel = wm.backdropPanel(for: displayID)
            #expect(closedPanel?.isVisible == false, "Cycle \(cycle) close: backdrop panel must be ordered out")
        }
    }

    @Test("BackdropStress: Rapid multi-display migration churn (1 -> 2 -> 1) 50 times updates frame and level")
    @MainActor
    func testRapidMultiDisplayMigrationChurn() async throws {
        let disp1Area = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let disp2Area = CGRect(x: 1920, y: 0, width: 2560, height: 1440)
        let (wm, _) = makeLiveManager(disp1Area: disp1Area, disp2Area: disp2Area)

        wm.specialWorkspaceManager.addWindow(2001, toSpecial: "notes")

        // Initial open on display 1
        wm.toggleSpecialWorkspace(name: "notes", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:notes")
        #expect(wm.backdropPanel(for: 1)?.isVisible == true)

        for cycle in 1...50 {
            // Migrate to display 2
            wm.toggleSpecialWorkspace(name: "notes", on: 2)
            #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil, "Cycle \(cycle): Display 1 should have nil special")
            #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 2) == "special:notes", "Cycle \(cycle): Display 2 should have special:notes")

            let panel2 = wm.backdropPanel(for: 2)
            #expect(panel2 != nil, "Cycle \(cycle): Backdrop panel must exist on display 2")
            #expect(panel2?.isVisible == true, "Cycle \(cycle): Backdrop panel on display 2 must be visible")
            #expect(panel2?.level == NSWindow.Level(2), "Cycle \(cycle): Backdrop panel on display 2 must be at level 2")
            #expect(panel2?.frame == disp2Area, "Cycle \(cycle): Backdrop panel on display 2 must match display 2 tiling area")

            // Migrate back to display 1
            wm.toggleSpecialWorkspace(name: "notes", on: 1)
            #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 2) == nil, "Cycle \(cycle): Display 2 should have nil special")
            #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:notes", "Cycle \(cycle): Display 1 should have special:notes")

            let panel1 = wm.backdropPanel(for: 1)
            #expect(panel1 != nil, "Cycle \(cycle): Backdrop panel must exist on display 1")
            #expect(panel1?.isVisible == true, "Cycle \(cycle): Backdrop panel on display 1 must be visible")
            #expect(panel1?.level == NSWindow.Level(2), "Cycle \(cycle): Backdrop panel on display 1 must be at level 2")
            #expect(panel1?.frame == disp1Area, "Cycle \(cycle): Backdrop panel on display 1 must match display 1 tiling area")
        }

        // Clean close at the end
        wm.toggleSpecialWorkspace(name: "notes", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil)
        #expect(wm.backdropPanel(for: 1)?.isVisible == false)
    }

    @Test("BackdropStress: Simultaneous special workspaces on distinct displays operate independently")
    @MainActor
    func testSimultaneousSpecialWorkspacesIndependentBackdrops() async throws {
        let (wm, _) = makeLiveManager()

        wm.specialWorkspaceManager.addWindow(3001, toSpecial: "term")
        wm.specialWorkspaceManager.addWindow(3002, toSpecial: "chat")

        // Open "term" on display 1
        wm.toggleSpecialWorkspace(name: "term", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:term")
        #expect(wm.backdropPanel(for: 1)?.isVisible == true)

        // Open "chat" on display 2
        wm.toggleSpecialWorkspace(name: "chat", on: 2)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 2) == "special:chat")
        #expect(wm.backdropPanel(for: 2)?.isVisible == true)

        // Closing display 1 must NOT dismiss display 2's backdrop
        wm.toggleSpecialWorkspace(name: "term", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil)
        #expect(wm.backdropPanel(for: 1)?.isVisible == false)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 2) == "special:chat")
        #expect(wm.backdropPanel(for: 2)?.isVisible == true)

        // Close display 2
        wm.toggleSpecialWorkspace(name: "chat", on: 2)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 2) == nil)
        #expect(wm.backdropPanel(for: 2)?.isVisible == false)
    }
#endif

    // =========================================================================
    // MARK: - 2. Special Workspace Window Destruction & Autoclose Cleanup
    // =========================================================================

#if canImport(AppKit)
    @Test("BackdropCleanup: Autoclose on window destruction orders out backdrop panel and clears active state")
    @MainActor
    func testAutocloseOnWindowDestructionCleansUpBackdrop() async throws {
        let (wm, _) = makeLiveManager()
        let wid: WindowID = 4001
        let win = WindowInfo(
            id: wid,
            owningPID: 9001,
            level: 0,
            bounds: CGRect(x: 200, y: 200, width: 800, height: 600),
            title: "ScratchpadWindow"
        )
        wm.handleWindowCreated(window: win, animated: false)
        wm.specialWorkspaceManager.addWindow(wid, toSpecial: "scratch")

        // Open scratchpad on display 1
        wm.toggleSpecialWorkspace(name: "scratch", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")
        let panel = wm.backdropPanel(for: 1)
        #expect(panel != nil)
        #expect(panel?.isVisible == true, "Backdrop must be visible when scratchpad is open")

        // Destroy the only window in the special workspace
        wm.handleWindowDestroyed(wid: wid, animated: false)

        // The special workspace MUST be closed automatically
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil,
                "Special workspace must be closed when its last window is destroyed")
        #expect(panel?.isVisible == false,
                "Backdrop panel MUST be ordered out when special workspace autocloses on window destruction")
    }

    @Test("BackdropCleanup: Screen parameters change updates backdrop panel geometry")
    @MainActor
    func testScreenParametersChangedUpdatesBackdropPanelFrame() async throws {
        let initialArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)
        let (wm, _) = makeLiveManager(disp1Area: initialArea)

        wm.specialWorkspaceManager.addWindow(5001, toSpecial: "scratch")
        wm.toggleSpecialWorkspace(name: "scratch", on: 1)

        let panel = wm.backdropPanel(for: 1)
        #expect(panel != nil)
        #expect(panel?.frame == initialArea)

        // Simulate display resolution / tiling area change
        let newArea = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        wm.handleScreenParametersChanged(displayID: 1, newBounds: newArea, animated: false)

        #expect(panel?.frame == newArea,
                "Backdrop panel frame must be updated when screen parameters / display tiling area changes")
    }
#endif

    // =========================================================================
    // MARK: - 3. Unmapping Exit Physics Pipeline Stress
    // =========================================================================

    @Test("ExitPhysicsStress: Rapid burst of 200 window closures steps to completion with zero stalled springs")
    func testRapidBurst200WindowClosures() {
        let (wm, physics) = makeLiveManager()
        let count = 200

        // Create 200 windows across 2 workspaces
        for i in 1...count {
            let wid = UInt32(8000 + i)
            let win = WindowInfo(
                id: wid,
                owningPID: pid_t(10000 + i),
                level: 0,
                bounds: CGRect(x: 50, y: 50, width: 400, height: 300),
                title: "Win200_\(i)"
            )
            wm.handleWindowCreated(window: win, animated: false, bundleID: "com.omniblack.synthetic")
        }
        #expect(wm.managedWindowCount == count)

        final class SettleCollector: @unchecked Sendable {
            var settled = Set<UInt32>()
            let lock = NSLock()
            func insert(_ wid: UInt32) {
                lock.lock()
                defer { lock.unlock() }
                settled.insert(wid)
            }
            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return settled.count
            }
        }
        let collector = SettleCollector()
        wm.onDyingWindowSettled = { wid in
            collector.insert(wid)
        }

        // Destroy all 200 windows in one rapid wave
        for i in 1...count {
            wm.handleWindowDestroyed(wid: UInt32(8000 + i), animated: true)
        }

        #expect(wm.managedWindowCount == 0, "Managed window count must be 0 immediately after destruction")
        #expect(wm.dyingWindows.count == count, "All 200 windows must enter dying queue")

        // Step physics simulation loop until settled (capped at 2400 ticks = 20 seconds at 120Hz)
        var ticks = 0
        let dt = 1.0 / 120.0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: dt)
            ticks += 1
        }

        #expect(!physics.hasActiveAnimations, "All physics animations must settle cleanly")
        #expect(collector.count == count, "All 200 windows must have fired settle callbacks")
        #expect(wm.dyingWindows.isEmpty, "dyingWindows must be completely empty after full settling")
    }

    @Test("ExitPhysicsStress: Settle hook handles re-entrant destruction safely")
    func testReentrantDestructionDuringSettleHook() {
        let (wm, physics) = makeLiveManager()

        // Create 5 windows
        for i in 1...5 {
            let wid = UInt32(9000 + i)
            let win = WindowInfo(id: wid, owningPID: pid_t(11000 + i), level: 0, bounds: CGRect(x: 0, y: 32, width: 500, height: 400), title: "Reentrant_\(i)")
            wm.handleWindowCreated(window: win, animated: false, bundleID: "com.omniblack.synthetic")
        }

        // When window 9001 settles, it immediately triggers destruction of remaining windows
        wm.onDyingWindowSettled = { settledWID in
            if settledWID == 9001 {
                for nextWID in 9002...9005 {
                    wm.handleWindowDestroyed(wid: UInt32(nextWID), animated: true)
                }
            }
        }

        // Destroy 9001
        wm.handleWindowDestroyed(wid: 9001, animated: true)
        #expect(wm.dyingWindows[9001] != nil)

        // Step physics to completion
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        #expect(wm.dyingWindows.isEmpty, "All dying windows including re-entrant destructions must settle")
        #expect(wm.managedWindowCount == 0)
    }

    // =========================================================================
    // MARK: - 4. Rapid Scratchpad Toggle Re-Entrancy & Settle Protection
    // =========================================================================

    @Test("ScratchpadReentrancy: Rapid close and immediate reopen before equilibrium preserves window visibility")
    func testRapidScratchpadCloseAndReopenBeforeEquilibrium() {
        let (wm, physics) = makeLiveManager()
        let wid: WindowID = 7001
        wm.ruleV2Engine.parseAndAddRule(string: "float, title:^ScratchpadReentrant$")
        let win = WindowInfo(
            id: wid,
            owningPID: 1234,
            level: 0,
            bounds: CGRect(x: 200, y: 200, width: 800, height: 600),
            title: "ScratchpadReentrant"
        )
        wm.handleWindowCreated(window: win, animated: false)
        wm.specialWorkspaceManager.addWindow(wid, toSpecial: "scratch")

        // 1. Open scratchpad and step to equilibrium
        wm.toggleSpecialWorkspace(name: "scratch", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")

        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }
        #expect(!physics.hasActiveAnimations)

        // 2. Close scratchpad (begins exit animation)
        wm.toggleSpecialWorkspace(name: "scratch", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == nil)
        #expect(physics.hasActiveAnimations, "Exit animation must be active")

        // Step 5 ticks mid-flight (~41ms at 120Hz)
        for _ in 0..<5 {
            _ = physics.step(dt: 1.0 / 120.0)
        }
        #expect(physics.hasActiveAnimations, "Window must still be mid-flight")

        // 3. Re-open immediately mid-flight
        wm.toggleSpecialWorkspace(name: "scratch", on: 1)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")

        // 4. Step physics simulation loop until fully settled
        ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }
        #expect(!physics.hasActiveAnimations, "All springs must settle cleanly")

        // 5. Verify window state
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: 1) == "special:scratch")
        let resting = wm.physicalBounds(for: wid)
        #expect(resting == CGRect(x: 200, y: 200, width: 800, height: 600))
    }
}
