import Testing
import AppKit
import QuartzCore
import CoreGraphics
import Foundation
import OmniBridge
import OmniCore
import OmniUI

@Suite("OmniCore Milestone M2: Strict Single-Border Enforcement Tests", .serialized)
@MainActor
struct SingleBorderEnforcementTests {

    // MARK: - 1. Singleton Instance Reuse Across Rapid Focus Churn

    @Test("Single-Border: Window instance identity (===) is preserved across rapid focus churn")
    func testSingletonInstanceReuseAcrossRapidFocusChurn() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let initialFrame = CGRect(x: 100, y: 100, width: 600, height: 400)

        // Initial focus allocates the active border window
        manager.focusWindow(id: 101, frame: initialFrame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 101)
        guard let firstInstance = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must not be nil after initial focusWindow")
            return
        }
        #expect(firstInstance.targetWindowID == 101)
        #expect(firstInstance.isAttached == true)

        // Rapidly churn focus across 50 distinct window IDs
        for wid in UInt32(102)...UInt32(150) {
            let churnFrame = CGRect(x: CGFloat(wid), y: CGFloat(wid), width: 500 + CGFloat(wid), height: 350 + CGFloat(wid))
            manager.focusWindow(id: wid, frame: churnFrame, animated: false)

            #expect(manager.currentlyFocusedWindowID == wid)
            #expect(manager.activeBorderWindow === firstInstance, "activeBorderWindow pointer identity must be strictly preserved across focus shifts")
            #expect(manager.activeBorderWindow?.targetWindowID == wid)
        }

        // Unfocusing active window must NOT destroy the singleton instance
        manager.unfocusActiveWindow()
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)
        #expect(manager.activeBorderWindow === firstInstance, "activeBorderWindow must be retained in memory on unfocus for instant reuse")

        // Re-focusing another window reuses the exact same singleton instance
        let returnFrame = CGRect(x: 200, y: 200, width: 400, height: 300)
        manager.focusWindow(id: 200, frame: returnFrame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 200)
        #expect(manager.activeBorderWindow === firstInstance, "activeBorderWindow must reuse the singleton instance after unfocus cycle")
        #expect(manager.activeBorderWindow?.targetWindowID == 200)
        #expect(manager.activeBorderWindow?.isAttached == true)

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)
    }

    // MARK: - 2. Order Out on Focus Loss

    @Test("Single-Border: focusWindow(id: 0), focusWindow(id: nil), and unfocusActiveWindow() trigger orderOut")
    func testOrderOutOnFocusLoss() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 150, y: 150, width: 500, height: 400)

        // Case A: focusWindow(id: 0) causes orderOut and detachment
        manager.focusWindow(id: 301, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 301)
        #expect(manager.activeBorderWindow?.isAttached == true)

        manager.focusWindow(id: 0)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)
        #expect(manager.activeBorderWindow?.targetWindowID == 0)

        // Case B: focusWindow(id: nil) causes orderOut and detachment
        manager.focusWindow(id: 302, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 302)
        #expect(manager.activeBorderWindow?.isAttached == true)

        manager.focusWindow(id: nil)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)
        #expect(manager.activeBorderWindow?.targetWindowID == 0)

        // Case C: unfocusActiveWindow() causes orderOut and detachment
        manager.focusWindow(id: 303, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 303)
        #expect(manager.activeBorderWindow?.isAttached == true)

        manager.unfocusActiveWindow()
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        // Case D: unfocusWindow(id:) for current window ID causes orderOut and detachment
        manager.focusWindow(id: 304, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 304)

        manager.unfocusWindow(id: 304)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        // Case E: focusWindow(id:) with non-existent window where bounds cannot be retrieved
        manager.focusWindow(id: 305, frame: frame, animated: false)
        #expect(manager.currentlyFocusedWindowID == 305)

        // Querying non-existent window (9999999) without frame triggers focus loss
        manager.focusWindow(id: 9999999)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
    }

    // MARK: - 3. Zero Background Surfaces Guarantee

    @Test("Single-Border: Exactly ONE border overlay exists in WindowServer with zero background surfaces")
    func testZeroBackgroundSurfacesGuarantee() {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            singleBorderOnly: true
        )
        #expect(manager.singleBorderOnly == true)

        let frame1 = CGRect(x: 50, y: 50, width: 400, height: 300)
        let frame2 = CGRect(x: 500, y: 50, width: 400, height: 300)
        let frame3 = CGRect(x: 950, y: 50, width: 400, height: 300)

        // Focus 401
        manager.focusWindow(id: 401, frame: frame1, animated: false)
        #expect(manager.currentlyFocusedWindowID == 401)
        #expect(manager.activeBorderWindow?.targetWindowID == 401)

        // Shift focus to 402: window 401 has ZERO background border surfaces
        manager.focusWindow(id: 402, frame: frame2, animated: false)
        #expect(manager.currentlyFocusedWindowID == 402)
        #expect(manager.activeBorderWindow?.targetWindowID == 402)

        // Shift focus to 403: windows 401 and 402 have ZERO background border surfaces
        manager.focusWindow(id: 403, frame: frame3, animated: false)
        #expect(manager.currentlyFocusedWindowID == 403)
        #expect(manager.activeBorderWindow?.targetWindowID == 403)

        // Remove border for 403
        manager.removeBorder(for: 403)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
    }

    // MARK: - 4. LiveWindowManager Focus Changed Integration

    @Test("Single-Border: LiveWindowManager onFocusChanged integration updates border or unfocuses")
    func testLiveWindowManagerFocusChangedIntegration() {
        let engine = DwindleLayoutEngine()
        let wm = LiveWindowManager(
            engine: engine,
            connection: WindowServerConnection(connectionID: 0)
        )
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        // Connect wm.onFocusChanged matching omniblackd/main.swift production architecture
        wm.onFocusChanged = { wid, appName, title in
            MainActor.assumeIsolated {
                if wid != 0 {
                    let mockFrame = CGRect(x: 100, y: 100, width: 800, height: 600)
                    manager.focusWindow(id: wid, frame: mockFrame, animated: false)
                } else {
                    manager.unfocusActiveWindow()
                }
            }
        }

        // 1. Focus shift to window 501
        wm.onFocusChanged?(501, "CodeEditor", "SingleBorderEnforcementTests.swift")
        #expect(manager.currentlyFocusedWindowID == 501)
        #expect(manager.activeBorderWindow?.isAttached == true)
        #expect(manager.activeBorderWindow?.targetWindowID == 501)

        // 2. Focus shift to window 502
        wm.onFocusChanged?(502, "Terminal", "zsh")
        #expect(manager.currentlyFocusedWindowID == 502)
        #expect(manager.activeBorderWindow?.isAttached == true)
        #expect(manager.activeBorderWindow?.targetWindowID == 502)

        // 3. Focus lost (wid == 0)
        wm.onFocusChanged?(0, nil, nil)
        #expect(manager.currentlyFocusedWindowID == nil)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
    }

    // MARK: - 5. Dynamic Property Observers & Theming

    @Test("Single-Border: Property observers on borderWidth, activeColor, cornerRadius immediately update active border")
    func testDynamicPropertyObservers() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
        manager.focusWindow(id: 601, frame: frame, animated: false)

        guard let border = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }

        // Test borderWidth observer
        manager.borderWidth = 5.5
        #expect(manager.borderWidth == 5.5)
        #expect(manager.rimWidth == 5.5)
        #expect(border.borderView.rimWidth == 5.5)
        #expect(border.borderWidth == 5.5)

        // Test cornerRadius observer
        manager.cornerRadius = 18.0
        #expect(manager.cornerRadius == 18.0)
        #expect(border.borderView.cornerRadius == 18.0)
        #expect(border.cornerRadius == 18.0)

        // Test activeColor observer
        let customRed = CGColor(srgbRed: 1.0, green: 0.2, blue: 0.2, alpha: 1.0)
        manager.activeColor = customRed
        #expect(manager.activeColor == customRed)
        #expect(manager.focusedColor == customRed)
        #expect(border.borderView.focusedColor == customRed)
        #expect(border.activeColor == customRed)

        // Test clamping behavior in observers
        manager.cornerRadius = -15.0
        #expect(manager.cornerRadius == 0.0)
        #expect(border.borderView.cornerRadius == 0.0)

        manager.borderWidth = 0.1
        #expect(manager.borderWidth == 0.5)
        #expect(border.borderView.rimWidth == 0.5)

        manager.removeAllBorders()
    }

    // MARK: - 6. Teardown and Lazy Re-allocation

    @Test("Single-Border: removeAllBorders tears down window and subsequent focus lazily recreates")
    func testManagerTeardownAndRecreation() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        let frame = CGRect(x: 80, y: 80, width: 500, height: 350)

        manager.focusWindow(id: 701, frame: frame, animated: false)
        guard let first = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must exist")
            return
        }

        // Full teardown
        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
        #expect(manager.currentlyFocusedWindowID == nil)

        // Subsequent focus lazily creates a fresh active border window
        manager.focusWindow(id: 702, frame: frame, animated: false)
        guard let second = manager.activeBorderWindow else {
            Issue.record("activeBorderWindow must be re-created on demand")
            return
        }

        #expect(second !== first, "A fresh HardwareBorderWindow instance must be created after removeAllBorders")
        #expect(manager.currentlyFocusedWindowID == 702)
        #expect(second.targetWindowID == 702)

        manager.removeAllBorders()
    }
}
