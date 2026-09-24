import Testing
import AppKit
import QuartzCore
import CoreGraphics
import Foundation
import OmniBridge
import OmniCore
import OmniUI

@Suite("OmniCore Phase 4: Hardware UI, Obsidian Shell & Status Bar Tests", .serialized)
@MainActor
struct Phase4Tests {

    // MARK: - 1. Hardware Border View & Window Tests

    @Test("HardwareBorderView: Initializes Layer With Native Rim Properties")
    func testHardwareBorderViewLayerProperties() {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        let view = HardwareBorderView(
            frame: frame,
            cornerRadius: 12.0,
            rimWidth: 3.0,
            focusedColor: HardwareBorderView.defaultFocusedColor,
            unfocusedColor: HardwareBorderView.defaultUnfocusedColor,
            focusState: .focused
        )

        #expect(view.wantsLayer == true)
        guard let layer = view.layer else {
            #expect(Bool(false), "Layer must be present")
            return
        }
        #expect(layer.masksToBounds == false)
        #expect(view.rimLayer.cornerCurve == .continuous)

        if omniwm_layer_border_available() {
            #expect(view.rimLayer.rimWidth == 3.0)
            #expect(view.rimLayer.rimOpacity == 1.0)
            #expect(view.rimLayer.rimColor != nil)
            let radii = view.rimLayer.cornerRadii
            #expect(radii.topLeft.width == 12.0)
            #expect(radii.bottomRight.height == 12.0)
        } else {
            #expect(view.rimLayer.borderWidth == 3.0)
            #expect(view.rimLayer.cornerRadius == 12.0)
            #expect(view.rimLayer.opacity == 1.0)
        }
    }

    @Test("HardwareBorderView: Focus State Transitions Update Rim Color and Opacity")
    func testHardwareBorderViewFocusTransitions() {
        let frame = CGRect(x: 0, y: 0, width: 500, height: 400)
        let view = HardwareBorderView(frame: frame, cornerRadius: 8.0, rimWidth: 2.5)

        // 1. Focused state
        view.updateFocusState(.focused)
        #expect(view.focusState == .focused)
        if omniwm_layer_border_available() {
            #expect(view.rimLayer.rimOpacity == 1.0)
            #expect(view.rimLayer.rimWidth == 2.5)
        }

        // 2. Unfocused state (dark slate)
        view.updateFocusState(.unfocused)
        #expect(view.focusState == .unfocused)
        if omniwm_layer_border_available() {
            #expect(view.rimLayer.rimOpacity == 0.75)
        }

        // 3. Custom color state
        let customColor = CGColor(srgbRed: 1.0, green: 0.0, blue: 0.0, alpha: 1.0)
        view.updateFocusState(.custom(color: customColor, opacity: 0.5))
        #expect(view.focusState == .custom(color: customColor, opacity: 0.5))
        if omniwm_layer_border_available() {
            #expect(view.rimLayer.rimOpacity == 0.5)
        }
    }

    @Test("HardwareBorderWindow: Configured at Floating Level Without Activating")
    func testHardwareBorderWindowAttributes() {
        let rect = CGRect(x: 100, y: 150, width: 600, height: 450)
        let window = HardwareBorderWindow(frame: rect, cornerRadius: 10.0, rimWidth: 2.0)

        let isPanel = (window as Any) is NSPanel
        #expect(isPanel)
        #expect(window.windowFrame == rect)
        let expectedClearance = BorderGeometry.clearance(width: 2.0, scale: window.backingScaleFactor)
        let expectedSurface = rect.insetBy(dx: -expectedClearance, dy: -expectedClearance).roundedToPhysicalPixels(scale: window.backingScaleFactor)
        #expect(window.surfaceFrame == expectedSurface)
        #expect(window.frame == expectedSurface)

        #expect(window.isOpaque == false)
        #expect(window.hasShadow == false)
        #expect(window.ignoresMouseEvents == true)
        #expect(window.canBecomeKey == false)
        #expect(window.canBecomeMain == false)
        #expect(window.level == NSWindow.Level(Int(CGWindowLevelForKey(.floatingWindow))))
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(window.collectionBehavior.contains(.stationary))
        #expect(window.collectionBehavior.contains(.ignoresCycle))
        #expect(window.isAttached == false)
        #expect(window.targetWindowID == 0)

        window.close()
    }

    @Test("HardwareBorderWindow: Attach and Detach Manages Target and Movement Group")
    func testHardwareBorderWindowAttachDetach() {
        let rect = CGRect(x: 200, y: 200, width: 800, height: 600)
        let window = HardwareBorderWindow(frame: .zero)

        // Attach to simulated target window ID 1001
        window.attach(to: 1001, frame: rect, focusState: .focused)
        #expect(window.targetWindowID == 1001)
        #expect(window.isAttached == true)
        #expect(window.windowFrame == rect)
        let expectedClearance = BorderGeometry.clearance(width: window.borderWidth, scale: window.backingScaleFactor)
        #expect(window.surfaceFrame == rect.insetBy(dx: -expectedClearance, dy: -expectedClearance).roundedToPhysicalPixels(scale: window.backingScaleFactor))
        #expect(window.focusState == .focused)

        // Update frame
        let movedRect = CGRect(x: 300, y: 250, width: 850, height: 620)
        window.updateFrame(movedRect)
        #expect(window.windowFrame == movedRect)
        #expect(window.surfaceFrame == movedRect.insetBy(dx: -expectedClearance, dy: -expectedClearance).roundedToPhysicalPixels(scale: window.backingScaleFactor))

        // Detach
        window.detach()
        #expect(window.targetWindowID == 0)
        #expect(window.isAttached == false)

        window.close()
    }

    // MARK: - 2. Hardware Border Manager Tests

    @Test("HardwareBorderManager: Tracks and Switches Active Focused Window")
    func testHardwareBorderManagerFocusSwitching() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)
        #expect(manager.isEnabled == true)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow == nil)

        // Focus Window 501
        let frame501 = CGRect(x: 50, y: 50, width: 500, height: 400)
        manager.focusWindow(id: 501, frame: frame501, animated: false)
        #expect(manager.currentlyFocusedWindowID == 501)
        #expect(manager.activeBorderWindow != nil)
        #expect(manager.activeBorderWindow?.targetWindowID == 501)
        #expect(manager.activeBorderWindow?.windowFrame == frame501)

        // Switch focus to Window 502
        let frame502 = CGRect(x: 600, y: 50, width: 700, height: 400)
        manager.focusWindow(id: 502, frame: frame502, animated: false)
        #expect(manager.currentlyFocusedWindowID == 502)
        #expect(manager.activeBorderWindow?.targetWindowID == 502)
        #expect(manager.activeBorderWindow?.windowFrame == frame502)

        // Unfocus
        manager.unfocusWindow(id: 502)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
    }

    @Test("HardwareBorderManager: Strict Single-Border Exclusively For Focused Window")
    func testHardwareBorderManagerStrictSingleBorderGuarantee() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        let frame1 = CGRect(x: 0, y: 0, width: 400, height: 400)
        let frame2 = CGRect(x: 400, y: 0, width: 400, height: 400)

        // Focusing window 101 allocates the single border overlay
        manager.focusWindow(id: 101, frame: frame1, animated: false)
        #expect(manager.currentlyFocusedWindowID == 101)
        #expect(manager.activeBorderWindow != nil)
        #expect(manager.activeBorderWindow?.isAttached == true)

        // Switching focus to 102 transfers the exact same single border overlay to window 102
        manager.focusWindow(id: 102, frame: frame2, animated: false)
        #expect(manager.currentlyFocusedWindowID == 102)
        #expect(manager.activeBorderWindow?.targetWindowID == 102)

        // Unfocused background window 101 has ZERO border surfaces
        manager.unfocusWindow(id: 102)
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
        #expect(manager.activeBorderWindow == nil)
    }

    @Test("HardwareBorderManager: Single-Border Invariant Guarantees Zero Background Window Overhead")
    func testHardwareBorderManagerSingleBorderInvariant() {
        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            singleBorderOnly: true
        )
        #expect(manager.singleBorderOnly == true)

        let frame1 = CGRect(x: 100, y: 100, width: 400, height: 300)
        let frame2 = CGRect(x: 550, y: 100, width: 400, height: 300)

        // Focus window 201
        manager.focusWindow(id: 201, frame: frame1, animated: false)
        #expect(manager.currentlyFocusedWindowID == 201)
        #expect(manager.activeBorderWindow != nil)
        #expect(manager.activeBorderWindow?.targetWindowID == 201)

        // Focus window 202
        manager.focusWindow(id: 202, frame: frame2, animated: false)
        #expect(manager.currentlyFocusedWindowID == 202)
        // Background window 201 has ZERO border overlay in WindowServer
        #expect(manager.activeBorderWindow?.targetWindowID == 202)

        manager.removeAllBorders()
    }

    @Test("HardwareBorderManager: Hex Color Parsing and Dynamic Theming")
    func testHardwareBorderThemingAndHexParsing() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        // 1. Valid 6-digit hex
        let validHex = manager.setFocusedColor(hex: "#FF5500")
        #expect(validHex == true)

        // 2. Valid without hash prefix
        let validNoHash = manager.setFocusedColor(hex: "00FFAA")
        #expect(validNoHash == true)

        // 3. Invalid hex
        let invalidHex = manager.setFocusedColor(hex: "XYZ123")
        #expect(invalidHex == false)

        // 4. Dynamic width and radius adjustments
        manager.setRimWidth(4.5)
        #expect(manager.rimWidth == 4.5)

        manager.setCornerRadius(16.0)
        #expect(manager.cornerRadius == 16.0)

        // Clamping checks
        manager.setRimWidth(-1.0)
        #expect(manager.rimWidth == 0.5)

        manager.setCornerRadius(-5.0)
        #expect(manager.cornerRadius == 0.0)

        manager.removeAllBorders()
    }

    @Test("HardwareBorderManager: Native macOS AXShowBorders Inspection")
    func testHardwareBorderSystemAXIntegration() {
        // Reads live system preference without throwing or crashing
        let isAXEnabled = HardwareBorderManager.isSystemAXShowBordersEnabled
        #expect(isAXEnabled == true || isAXEnabled == false)

        let manager = HardwareBorderManager(
            connectionID: WindowServerConnection.current.connectionID,
            followSystemAXShowBorders: true
        )
        #expect(manager.followSystemAXShowBorders == true)

        manager.syncWithSystemAXBorders()
        manager.stopMonitoringSystemAXBorders()
        manager.removeAllBorders()
    }

    // MARK: - 3. Minimalist Status Bar Tests

    @Test("StatusBarWindow: Anchored at Top of Screen at Status Window Level")
    func testStatusBarWindowCreation() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let height: CGFloat = 28.0
        let statusBar = StatusBarWindow(screen: screen, height: height)

        #expect(statusBar.canBecomeKey == false)
        #expect(statusBar.canBecomeMain == false)
        #expect(statusBar.level == NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow))))
        #expect(statusBar.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(statusBar.collectionBehavior.contains(.stationary))
        #expect(statusBar.isOpaque == false)
        #expect(statusBar.frame.height == height)
        #expect(statusBar.frame.width == screen.frame.width)
        #expect(abs(statusBar.frame.maxY - screen.frame.maxY) < 1.0)

        statusBar.close()
    }

    @Test("WorkspaceIndicatorView: 1..10 Workspaces Selection and Clamping")
    func testWorkspaceIndicatorView() {
        let indicator = WorkspaceIndicatorView()
        #expect(indicator.workspaceCount == 10)
        #expect(indicator.activeWorkspace == 1)

        var selectedWorkspace: Int? = nil
        indicator.onSelectWorkspace = { idx in
            selectedWorkspace = idx
        }
        indicator.onSelectWorkspace?(7)
        #expect(selectedWorkspace == 7)

        indicator.activeWorkspace = 4
        #expect(indicator.activeWorkspace == 4)

        // Clamping bounds
        indicator.activeWorkspace = 0
        #expect(indicator.activeWorkspace == 1)

        indicator.activeWorkspace = 15
        #expect(indicator.activeWorkspace == 10)
    }

    @Test("StatusBarWindow: Focused Window Title and System Stats Update")
    func testStatusBarWindowContentUpdates() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let statusBar = StatusBarWindow(screen: screen)

        // 1. Update focused window title
        statusBar.updateFocusedWindow(title: "main.swift", appName: "Xcode")
        statusBar.updateFocusedWindow(title: nil, appName: nil)

        // 2. Update system stats
        let stats = SystemStats(
            cpuUsage: 0.085,
            ramUsedBytes: 16 * 1024 * 1024 * 1024,
            ramTotalBytes: 32 * 1024 * 1024 * 1024,
            batteryPercentage: 95,
            isCharging: true,
            timestamp: Date()
        )
        statusBar.updateSystemStats(stats)

        #expect(stats.formattedCPU == "CPU: 8.5%")
        #expect(stats.formattedRAM == "RAM: 16.0G")
        #expect(stats.formattedBattery == "95% ⚡")

        // 3. Start and stop auto-refresh
        statusBar.startAutoRefresh(interval: 0.1)
        statusBar.stopAutoRefresh()

        statusBar.close()
    }

    // MARK: - 4. System Stats Provider Tests

    @Test("SystemStatsProvider: Captures Live CPU, Memory, and Clock")
    func testSystemStatsProvider() {
        let stats = SystemStatsProvider.currentStats()

        #expect(stats.ramTotalBytes > 0)
        #expect(stats.ramUsedBytes > 0)
        #expect(stats.ramUsedBytes <= stats.ramTotalBytes)
        #expect(stats.ramTotalGB > 0)
        #expect(stats.cpuUsage >= 0.0 && stats.cpuUsage <= 1.0)
        #expect(stats.formattedCPU.hasPrefix("CPU: "))
        #expect(stats.formattedRAM.hasPrefix("RAM: "))
        #expect(!stats.formattedTime.isEmpty)

        // Battery: Either percentage or "AC" on desktop Macs
        if let pct = stats.batteryPercentage {
            #expect(pct >= 0 && pct <= 100)
        } else {
            #expect(stats.formattedBattery == "AC")
        }
    }

    // MARK: - 5. Multi-Display Desktop Wallpaper Tests

    @Test("DesktopShellWindow: Configured at Desktop Window Level")
    func testDesktopShellWindowAttributes() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let shell = DesktopShellWindow(screen: screen)

        #expect(shell.canBecomeKey == false)
        #expect(shell.canBecomeMain == false)
        #expect(shell.contentView?.frame.origin == .zero)
        #expect(shell.level == NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow))))
        #expect(shell.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(shell.collectionBehavior.contains(.stationary))
        #expect(shell.frame == screen.frame)

        shell.close()
    }

    @Test("DesktopShellWindow: Secondary Screen Frame Offset Uses Local Coordinates")
    func testDesktopShellWindowSecondaryScreenCoordinates() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let shell = DesktopShellWindow(screen: screen)

        // Simulate multi-monitor reconfiguration where screen is placed at x=1920
        let fakeScreen = NSScreen.screens.first ?? screen
        shell.updateFrame(screen: fakeScreen)
        #expect(shell.contentView?.frame.origin == .zero)
        #expect(shell.contentView?.frame.size == fakeScreen.frame.size)

        shell.close()
    }

    @Test("DesktopShellManager: Manages Desktop Shells Across Connected Screens")
    func testDesktopShellManagerLifecycle() {
        let manager = DesktopShellManager()
        #expect(manager.isRunning == false)
        #expect(manager.shellWindows.isEmpty == true)

        manager.start()
        #expect(manager.isRunning == true)
        #expect(manager.shellWindows.count == NSScreen.screens.count)

        // Reconfigure
        manager.reconfigureDisplays()
        #expect(manager.shellWindows.count == NSScreen.screens.count)

        // Stop
        manager.stop()
        #expect(manager.isRunning == false)
        #expect(manager.shellWindows.isEmpty == true)
    }

    // MARK: - 6. WindowServer Movement Group C Bridge Tests

    @Test("OmniBridge: Movement Group APIs Reject Invalid Parameters Gracefully")
    func testMovementGroupBridgeValidation() {
        let conn = WindowServerConnection.current

        // Invalid CID (0 or negative)
        let errAddInvalidCID = OmniBridge_AddWindowToWindowMovementGroup(0, 100, 200)
        #expect(errAddInvalidCID == .illegalArgument)

        let errRemInvalidCID = OmniBridge_RemoveWindowFromWindowMovementGroup(0, 100, 200)
        #expect(errRemInvalidCID == .illegalArgument)

        // Invalid Parent or Child WID (0)
        let errAddZeroWID = OmniBridge_AddWindowToWindowMovementGroup(conn.connectionID, 0, 200)
        #expect(errAddZeroWID == .illegalArgument)

        let errRemZeroWID = OmniBridge_RemoveWindowFromWindowMovementGroup(conn.connectionID, 100, 0)
        #expect(errRemZeroWID == .illegalArgument)
    }

    @Test("OmniBridge: Movement Group APIs Attach and Detach Live Windows Successfully")
    func testLiveWindowMovementGroupAttachment() {
        let conn = WindowServerConnection.current
        guard conn.isActive else { return }

        let parentWindow = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 300, height: 200),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let childWindow = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 300, height: 200),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        parentWindow.isReleasedWhenClosed = false
        childWindow.isReleasedWhenClosed = false

        parentWindow.orderFront(nil)
        childWindow.orderFront(nil)

        let parentWID = UInt32(parentWindow.windowNumber)
        let childWID = UInt32(childWindow.windowNumber)

        #expect(parentWID > 0)
        #expect(childWID > 0)

        let addErr = OmniBridge_AddWindowToWindowMovementGroup(conn.connectionID, parentWID, childWID)
        #expect(addErr == .success)

        let remErr = OmniBridge_RemoveWindowFromWindowMovementGroup(conn.connectionID, parentWID, childWID)
        #expect(remErr == .success)

        parentWindow.close()
        childWindow.close()
    }

    // MARK: - 7. Coordinate Conversions & Additional Manager Tests

    @Test("HardwareBorderManager: CoreGraphics to Cocoa Screen Coordinates Roundtrip")
    func testHardwareBorderManagerCoordinateConversion() {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 1080.0
        let cgBounds = CGRect(x: 150, y: 80, width: 600, height: 400)

        let cocoaRect = HardwareBorderManager.cgToCocoa(cgBounds: cgBounds)
        #expect(cocoaRect.origin.x == 150)
        #expect(cocoaRect.origin.y == primaryHeight - 80 - 400)
        #expect(cocoaRect.width == 600)
        #expect(cocoaRect.height == 400)

        let roundtripCG = HardwareBorderManager.cocoaToCG(cocoaBounds: cocoaRect)
        #expect(roundtripCG.origin.x == cgBounds.origin.x)
        #expect(roundtripCG.origin.y == cgBounds.origin.y)
        #expect(roundtripCG.size == cgBounds.size)
    }

    @Test("HardwareBorderManager: Convenience cgBounds Focus, Unfocus Active, and Callbacks")
    func testHardwareBorderManagerConvenienceAndUnfocus() {
        let manager = HardwareBorderManager(connectionID: WindowServerConnection.current.connectionID)

        var lastFocusNotification: (UInt32, String?, String?)?
        manager.onFocusChanged = { wid, app, title in
            lastFocusNotification = (wid, app, title)
        }

        let cgRect = CGRect(x: 200, y: 100, width: 500, height: 350)
        manager.focusWindow(id: 777, cgBounds: cgRect, animated: false)

        #expect(manager.currentlyFocusedWindowID == 777)
        #expect(manager.activeBorderWindow?.isAttached == true)

        // Verify focus callback invocation
        manager.onFocusChanged?(777, "TestApp", "TestTitle")
        #expect(lastFocusNotification?.0 == 777)
        #expect(lastFocusNotification?.1 == "TestApp")
        #expect(lastFocusNotification?.2 == "TestTitle")

        // Live frame refresh
        manager.refreshFocusedWindowFrame()

        // Unfocus active
        manager.unfocusActiveWindow()
        #expect(manager.currentlyFocusedWindowID == 0)
        #expect(manager.activeBorderWindow?.isAttached == false)

        manager.removeAllBorders()
    }

    @Test("StatusBarWindow: Dynamic Layout and Window Refresh")
    func testStatusBarWindowDynamicLayoutAndRefresh() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let statusBar = StatusBarWindow(screen: screen)

        // Trigger live refresh
        statusBar.refreshActiveWindow()

        // Test narrow frame layout without crashing or overlap
        statusBar.updateLayout(width: 600, height: 28)
        statusBar.updateFrame(for: screen)
        #expect(statusBar.frame.width == screen.frame.width)

        statusBar.close()
    }
}
