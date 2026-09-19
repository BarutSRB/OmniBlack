import Testing
import AppKit
import QuartzCore
import CoreGraphics
import Foundation
import OmniBridge
@testable import OmniCore
import OmniUI

@Suite("OmniCore Milestone M2 Challenger: Single-Border Invariants & Adversarial Churn", .serialized)
@MainActor
struct SingleBorderAdversarialTests {

    // MARK: - 1. Rapid Focus Churn (50+ Windows) and Singleton Pointer Identity

    @Test("Challenger: Rapid focus churn across 100 windows strictly preserves singleton pointer identity")
    func testRapidFocusChurn100WindowsPreservesSingleton() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let baseFrame = CGRect(x: 100, y: 100, width: 640, height: 480)

        // Initial focus allocates the singleton HardwareBorderWindow
        manager.focusWindow(id: 1000, frame: baseFrame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 1000)
        guard let singletonWindow = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist after focusWindow")
            return
        }
        #expect(singletonWindow.targetWindowID == 1000)
        #expect(singletonWindow.isAttached == true)

        // Stress: Rapidly shift focus across 100 distinct windows
        for i in 1...100 {
            let wid = UInt32(1000 + i)
            let frame = CGRect(x: 50 + CGFloat(i % 20), y: 50 + CGFloat(i % 15), width: 500 + CGFloat(i), height: 400 + CGFloat(i))
            manager.focusWindow(id: wid, frame: frame, animated: false)

            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(manager.activeBorderWindow === singletonWindow, "Pointer identity must NOT mutate across focus switches (leak check)")
            #expect(singletonWindow.targetWindowID == wid)
            #expect(singletonWindow.isAttached == true)
        }

        // Stress: Re-focus previously seen windows in non-sequential order
        let shuffleWIDs: [UInt32] = [1042, 1010, 1099, 1001, 1055, 1023, 1077, 1005]
        for wid in shuffleWIDs {
            manager.focusWindow(id: wid, frame: baseFrame, animated: false)
            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(manager.activeBorderWindow === singletonWindow)
            #expect(singletonWindow.targetWindowID == wid)
        }

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)
    }

    // MARK: - 2. Focus Loss & OrderOut Invariants

    @Test("Challenger: Focus loss via focusWindow(0), focusWindow(nil), and unfocusActiveWindow triggers orderOut")
    func testFocusLossAndOrderOutInvariants() {
        let conn = WindowServerConnection.current
        let manager = HardwareBorderManager(connectionID: conn.connectionID)

        // Create a real live NSWindow so WindowServer has an authentic windowNumber
        let realTarget = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 400, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        realTarget.isReleasedWhenClosed = false
        realTarget.orderFront(nil)
        defer { realTarget.close() }

        let realWID = UInt32(realTarget.windowNumber)
        #expect(realWID > 0)

        // Focus the real live window
        manager.focusWindow(id: realWID, frame: realTarget.frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == realWID)
        guard let borderWin = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }
        #expect(borderWin.isAttached == true)
        #expect(borderWin.targetWindowID == realWID)

        // Test 2A: unfocusActiveWindow() orders out and detaches movement group
        manager.unfocusActiveWindow()
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(borderWin.isAttached == false)
        #expect(borderWin.targetWindowID == 0)
        #expect(borderWin.isVisible == false, "activeBorderWindow must not be visible after unfocusActiveWindow()")

        // Re-focus real window
        manager.focusWindow(id: realWID, frame: realTarget.frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == realWID)
        #expect(borderWin.isAttached == true)

        // Test 2B: focusWindow(id: 0) orders out
        manager.focusWindow(id: 0)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(borderWin.isAttached == false)
        #expect(borderWin.isVisible == false, "activeBorderWindow must not be visible after focusWindow(id: 0)")

        // Re-focus real window
        manager.focusWindow(id: realWID, frame: realTarget.frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == realWID)

        // Test 2C: focusWindow(id: nil) orders out
        manager.focusWindow(id: nil)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(borderWin.isAttached == false)
        #expect(borderWin.isVisible == false, "activeBorderWindow must not be visible after focusWindow(id: nil)")

        // Test 2D: focusWindow with non-existent WID and no frame orders out due to bounds failure
        manager.focusWindow(id: realWID, frame: realTarget.frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == realWID)
        manager.focusWindow(id: 999_999_999)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(borderWin.isAttached == false)
        #expect(borderWin.isVisible == false, "activeBorderWindow must not be visible after query failure")

        manager.removeAllBorders()
    }

    // MARK: - 3. Movement Group Lifecycle with Real Live Windows

    @Test("Challenger: WindowServer movement group attaches on focus and detaches cleanly on unfocus")
    func testLiveWindowMovementGroupAttachmentAndDetachment() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let manager = HardwareBorderManager(connectionID: conn.connectionID)

        let targetWindow = NSWindow(
            contentRect: NSRect(x: 150, y: 150, width: 500, height: 350),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        targetWindow.isReleasedWhenClosed = false
        targetWindow.orderFront(nil)
        defer { targetWindow.close() }

        let targetWID = UInt32(targetWindow.windowNumber)
        #expect(targetWID > 0)

        // Attach via focusWindow
        manager.focusWindow(id: targetWID, frame: targetWindow.frame, animated: false)
        guard let border = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }
        let borderWID = UInt32(border.windowNumber)
        #expect(borderWID > 0)
        #expect(border.isAttached == true)
        #expect(border.targetWindowID == targetWID)

        // Verify that movement group detachment on unfocusActiveWindow leaves clean state
        manager.unfocusActiveWindow()
        #expect(border.isAttached == false)
        #expect(border.targetWindowID == 0)
        #expect(border.isVisible == false)

        manager.removeAllBorders()
    }

    // MARK: - 4. Tabbed Container Integration: Single Border Tracks Active Tab Only

    @Test("Challenger: Tabbed container integration updates single border to active tab and leaves zero borders on inactive tabs")
    func testTabbedContainerSingleBorderTracking() {
        let engine = DwindleLayoutEngine()
        let conn = WindowServerConnection(connectionID: 0)
        let wm = LiveWindowManager(engine: engine, connection: conn)
        let bm = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        // Connect wm.onFocusChanged to bm matching daemon architecture
        wm.onFocusChanged = { wid, appName, title in
            MainActor.assumeIsolated {
                if wid != 0 {
                    let frame = CGRect(x: 100, y: 100, width: 800, height: 600)
                    bm.focusWindow(id: wid, frame: frame, animated: false)
                } else {
                    bm.unfocusActiveWindow()
                }
            }
        }

        // Create 3 windows in a tabbed container
        let w1 = WindowInfo(id: 2001, owningPID: 301, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 1")
        let w2 = WindowInfo(id: 2002, owningPID: 302, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 2")
        let w3 = WindowInfo(id: 2003, owningPID: 303, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Tab 3")

        wm.handleWindowCreated(window: w1, workspaceID: 1, animated: false)
        wm.handleWindowCreated(window: w2, workspaceID: 1, animated: false)
        wm.handleWindowCreated(window: w3, workspaceID: 1, animated: false)

        // Group into tabs: 2002 -> 2001, 2003 -> 2001
        wm.handleGroupIntoTab(windowID: 2002, targetID: 2001, animated: false)
        wm.handleGroupIntoTab(windowID: 2003, targetID: 2001, animated: false)

        guard let initialBorder = bm.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }

        // Active tab is initially 2003 (last grouped)
        #expect(bm.currentlyFocusedWindowID == 2003)
        #expect(initialBorder.targetWindowID == 2003)
        #expect(initialBorder.isAttached == true)

        // 4A: Select Tab 1 (2001)
        let sel1 = wm.handleSelectTab(windowID: 2003, targetWindowID: 2001, animated: false)
        #expect(sel1 == true)
        #expect(bm.currentlyFocusedWindowID == 2001)
        #expect(bm.activeBorderWindow === initialBorder, "Singleton instance preserved during tab switch")
        #expect(bm.activeBorderWindow?.targetWindowID == 2001)

        // Invariant: Inactive tabs 2002 and 2003 have NO separate borders
        #expect(bm.singleBorderOnly == true)

        // 4B: Select Tab 2 (2002)
        let sel2 = wm.handleSelectTab(windowID: 2001, targetWindowID: 2002, animated: false)
        #expect(sel2 == true)
        #expect(bm.currentlyFocusedWindowID == 2002)
        #expect(bm.activeBorderWindow === initialBorder)
        #expect(bm.activeBorderWindow?.targetWindowID == 2002)

        // 4C: Cycle tabs forward (2002 -> 2003)
        let nextTab = wm.handleCycleTab(forward: true, animated: false)
        #expect(nextTab == 2003)
        #expect(bm.currentlyFocusedWindowID == 2003)
        #expect(bm.activeBorderWindow === initialBorder)
        #expect(bm.activeBorderWindow?.targetWindowID == 2003)

        // 4D: Unfocus active window (e.g. workspace switch or focus loss)
        bm.unfocusActiveWindow()
        #expect(bm.currentlyFocusedWindowID == nil)
        #expect(bm.currentlyFocusedWindowID == 0)
        #expect(initialBorder.isAttached == false)
        #expect(initialBorder.isVisible == false)

        // Re-focusing container tab restores single border without creating new windows
        bm.focusWindow(id: 2001, frame: CGRect(x: 100, y: 100, width: 800, height: 600), animated: false)
        #expect(bm.currentlyFocusedWindowID == 2001)
        #expect(bm.activeBorderWindow === initialBorder)

        bm.removeAllBorders()
        #expect(bm.activeBorderWindow == nil)
    }

    // MARK: - 5. Zero Background Surfaces Invariant Oracle

    @Test("Challenger: Strict single-border invariant oracle asserts exactly one border surface exists")
    func testZeroBackgroundSurfacesInvariantOracle() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        // Setup 20 pseudo-windows
        let windowIDs: [UInt32] = (3001...3020).map { UInt32($0) }

        for wid in windowIDs {
            let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
            manager.focusWindow(id: wid, frame: frame, animated: false)

            // Oracle assertions:
            // 1. Exactly one active border window reference exists
            #expect(manager.activeBorderWindow != nil)
            // 2. The active border window is attached to exactly the current focused window
            #expect(manager.activeBorderWindow?.targetWindowID == wid)
            #expect(manager.currentlyFocusedWindowID == wid)
            // 3. Manager enforces singleBorderOnly
            #expect(manager.singleBorderOnly == true)
        }

        // On teardown, zero surfaces exist
        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)
    }

    // MARK: - 6. Rapid Focus/Unfocus Loop Stress (500 Cycles)

    @Test("Challenger: 500 consecutive focus/unfocus cycles preserve singleton identity and leak zero surfaces")
    func testRapidFocusLossLoopStress500Cycles() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 200, y: 150, width: 600, height: 400)

        manager.focusWindow(id: 4001, frame: frame, animated: false)
        guard let singleton = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }

        for cycle in 1...500 {
            let wid = UInt32(4000 + (cycle % 50) + 1)

            // Focus
            manager.focusWindow(id: wid, frame: frame, animated: false)
            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(manager.activeBorderWindow === singleton)
            #expect(singleton.targetWindowID == wid)
            #expect(singleton.isAttached == true)

            // Unfocus
            manager.unfocusActiveWindow()
            #expect(manager.currentlyFocusedWindowID == nil)
            #expect(manager.activeBorderWindow === singleton)
            #expect(singleton.targetWindowID == 0)
            #expect(singleton.isAttached == false)
            #expect(singleton.isVisible == false)
        }

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
    }

    // MARK: - 7. Disabled Manager and Boundary Geometry Stress

    @Test("Challenger: isEnabled = false immediately tears down borders and rejects new focus")
    func testDisabledManagerBehavior() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 100, y: 100, width: 500, height: 350)

        manager.focusWindow(id: 5001, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 5001)
        #expect(manager.activeBorderWindow != nil)

        // Disable manager
        manager.isEnabled = false
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)

        // Attempting to focus while disabled must be a no-op
        manager.focusWindow(id: 5002, frame: frame, animated: false)
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)

        // Re-enabling allows focus again
        manager.isEnabled = true
        manager.focusWindow(id: 5003, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 5003)
        #expect(manager.activeBorderWindow != nil)

        manager.removeAllBorders()
    }

    // MARK: - 8. Dynamic Theming Stress During Rapid Focus Churn

    @Test("Challenger: Concurrent theming adjustments during rapid focus churn apply without state corruption")
    func testDynamicThemingStressUnderFocusChurn() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 100, y: 100, width: 500, height: 350)

        manager.focusWindow(id: 6001, frame: frame, animated: false)
        guard let border = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }

        let hexPalette = ["#FF5733", "#33FF57", "#3357FF", "#F1C40F", "#9B59B6", "#E67E22"]

        for i in 0..<60 {
            let wid = UInt32(6000 + i)
            let colorHex = hexPalette[i % hexPalette.count]
            let width = CGFloat(1.0 + Double(i % 10))
            let radius = CGFloat(Double(i % 25))

            manager.focusWindow(id: wid, frame: frame, animated: false)
            manager.setFocusedColor(hex: colorHex)
            manager.borderWidth = width
            manager.cornerRadius = radius

            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(manager.activeBorderWindow === border)
            #expect(border.borderWidth == width)
            #expect(border.cornerRadius == radius)
            #expect(border.borderView.rimWidth == width)
            #expect(border.borderView.cornerRadius == radius)
        }

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
    }
}

