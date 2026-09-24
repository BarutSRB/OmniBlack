import Testing
import Foundation
import CoreGraphics
#if canImport(AppKit)
import AppKit
#endif
@testable import OmniCore

@Suite("OmniCore M3: SpecialWorkspaceManager Suite", .serialized)
struct SpecialWorkspaceManagerTests: Sendable {

    // =========================================================================
    // MARK: - 1. Name Normalization & Constants
    // =========================================================================

    @Test("SpecialWorkspaceManager: Stacking level constants match WindowServer architecture")
    func testLevelConstants() {
        #expect(SpecialWorkspaceManager.floatingWindowLevel == 3)
        #expect(SpecialWorkspaceManager.backdropWindowLevel == 2)
    }

    @Test("SpecialWorkspaceManager: Normalization prepends special: prefix")
    func testNormalization() {
        #expect(SpecialWorkspaceManager.normalizeName("scratch") == "special:scratch")
        #expect(SpecialWorkspaceManager.normalizeName("special:scratch") == "special:scratch")
        #expect(SpecialWorkspaceManager.normalizeName("  term  ") == "special:term")
        #expect(SpecialWorkspaceManager.normalizeName("special:music") == "special:music")
    }

    // =========================================================================
    // MARK: - 2. Membership & Focus Tracking
    // =========================================================================

    @Test("SpecialWorkspaceManager: Window membership tracking and reassignment")
    func testWindowMembership() {
        let mgr = SpecialWorkspaceManager()

        mgr.addWindow(101, toSpecial: "scratch")
        mgr.addWindow(102, toSpecial: "scratch")

        #expect(mgr.isWindowInSpecialWorkspace(101) == "special:scratch")
        #expect(mgr.isWindowInSpecialWorkspace(102) == "special:scratch")
        #expect(mgr.isWindowInSpecialWorkspace(999) == nil)

        let wids = mgr.windowsInSpecialWorkspace("scratch")
        #expect(wids.count == 2)
        #expect(wids.contains(101))
        #expect(wids.contains(102))

        // Reassign window 101 to special:term -> removed from special:scratch
        mgr.addWindow(101, toSpecial: "term")
        #expect(mgr.isWindowInSpecialWorkspace(101) == "special:term")
        #expect(!mgr.windowsInSpecialWorkspace("scratch").contains(101))
        #expect(mgr.windowsInSpecialWorkspace("term").contains(101))
    }

    // =========================================================================
    // MARK: - 3. Toggle State Machine: Open, Close, Migrate
    // =========================================================================

    @Test("SpecialWorkspaceManager: Toggle opens, closes, and restores previous focus")
    func testToggleOpenCloseFocusRestoration() {
        let mgr = SpecialWorkspaceManager()
        mgr.addWindow(501, toSpecial: "scratch")
        mgr.addWindow(502, toSpecial: "scratch")
        mgr.setWindowLastFocused(502, inSpecial: "scratch")

        let display1: CGDirectDisplayID = 1
        let normalFocusedWindow: WindowID = 200

        // 1. OPEN on display 1
        let t1 = mgr.toggleSpecialWorkspace(name: "scratch", on: display1, currentlyFocused: normalFocusedWindow)
        guard case .open(let name1, let wids1, let d1) = t1.action else {
            Issue.record("Expected .open action")
            return
        }
        #expect(name1 == "special:scratch")
        #expect(wids1.count == 2)
        #expect(d1 == display1)
        #expect(t1.windowToFocus == 502) // last focused in special
        #expect(mgr.activeSpecialWorkspace(for: display1) == "special:scratch")

        // 2. CLOSE by toggling again on display 1
        let t2 = mgr.toggleSpecialWorkspace(name: "scratch", on: display1, currentlyFocused: 502)
        guard case .close(let name2, let wids2, let d2) = t2.action else {
            Issue.record("Expected .close action")
            return
        }
        #expect(name2 == "special:scratch")
        #expect(wids2.count == 2)
        #expect(d2 == display1)
        #expect(t2.windowToFocus == normalFocusedWindow) // restored normal window focus
        #expect(mgr.activeSpecialWorkspace(for: display1) == nil)
    }

    @Test("SpecialWorkspaceManager: Toggle migrates from remote display to active display")
    func testToggleMultiDisplayMigration() {
        let mgr = SpecialWorkspaceManager()
        mgr.addWindow(601, toSpecial: "notes")

        let display1: CGDirectDisplayID = 1
        let display2: CGDirectDisplayID = 2

        // Open on display 1
        _ = mgr.toggleSpecialWorkspace(name: "notes", on: display1, currentlyFocused: 100)
        #expect(mgr.activeSpecialWorkspace(for: display1) == "special:notes")
        #expect(mgr.activeSpecialWorkspace(for: display2) == nil)

        // Toggle on display 2 -> triggers migrate
        let tMigrate = mgr.toggleSpecialWorkspace(name: "notes", on: display2, currentlyFocused: 200)
        guard case .migrate(let name, let wids, let fromD, let toD) = tMigrate.action else {
            Issue.record("Expected .migrate action")
            return
        }
        #expect(name == "special:notes")
        #expect(wids.contains(601))
        #expect(fromD == display1)
        #expect(toD == display2)
        #expect(tMigrate.windowToFocus == 601)

        // Now active on display 2, inactive on display 1
        #expect(mgr.activeSpecialWorkspace(for: display1) == nil)
        #expect(mgr.activeSpecialWorkspace(for: display2) == "special:notes")
    }

    // =========================================================================
    // MARK: - 4. Autoclose On Empty
    // =========================================================================

    @Test("SpecialWorkspaceManager: Autoclose when last window is removed")
    func testAutocloseOnEmpty() {
        let mgr = SpecialWorkspaceManager()
        mgr.addWindow(701, toSpecial: "temp")
        let display1: CGDirectDisplayID = 1

        _ = mgr.toggleSpecialWorkspace(name: "temp", on: display1, currentlyFocused: 10)
        #expect(mgr.activeSpecialWorkspace(for: display1) == "special:temp")

        // Remove the only window
        let res = mgr.removeWindow(701)
        #expect(res != nil)
        #expect(res?.specialName == "special:temp")
        #expect(res?.shouldClose == true)

        // Workspace should now be closed automatically on display 1
        #expect(mgr.activeSpecialWorkspace(for: display1) == nil)
        #expect(mgr.windowsInSpecialWorkspace("temp").isEmpty)
    }

    // =========================================================================
    // MARK: - 5. Multi-Monitor Migration Coordinate Math
    // =========================================================================

    @Test("SpecialWorkspaceManager: Multi-monitor coordinate translation and bounds clamping")
    func testMigrateRect() {
        let mon1 = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mon2 = CGRect(x: 1920, y: 0, width: 2560, height: 1440)

        let initialRect = CGRect(x: 200, y: 150, width: 800, height: 600)
        let migrated = SpecialWorkspaceManager.migrateRect(rect: initialRect, from: mon1, to: mon2)

        // Delta is (+1920, 0)
        #expect(abs(migrated.origin.x - 2120.0) < 1e-4)
        #expect(abs(migrated.origin.y - 150.0) < 1e-4)
        #expect(abs(migrated.width - 800.0) < 1e-4)
        #expect(abs(migrated.height - 600.0) < 1e-4)

        // Test out-of-bounds recentering:
        // Window on mon1 near edge translates to position outside mon3
        let mon3 = CGRect(x: 5000, y: 5000, width: 1000, height: 1000)
        let farRect = CGRect(x: 1800, y: 1000, width: 800, height: 600)
        let recentered = SpecialWorkspaceManager.migrateRect(rect: farRect, from: mon1, to: mon3)

        #expect(mon3.contains(CGPoint(x: recentered.midX, y: recentered.midY)))
        #expect(recentered.width <= mon3.width)
        #expect(recentered.height <= mon3.height)
    }

    // =========================================================================
    // MARK: - 6. Thread Safety & Stale Focus Cleanup
    // =========================================================================

    @Test("SpecialWorkspaceManager: displayHostingSpecial returns correct display ID")
    func testDisplayHostingSpecial() {
        let mgr = SpecialWorkspaceManager()
        mgr.addWindow(801, toSpecial: "term")
        _ = mgr.toggleSpecialWorkspace(name: "term", on: 42, currentlyFocused: nil)
        #expect(mgr.displayHostingSpecial("term") == 42)
        #expect(mgr.displayHostingSpecial("special:term") == 42)
        #expect(mgr.displayHostingSpecial("other") == nil)
    }

    @Test("SpecialWorkspaceManager: removeWindow clears previousFocusedNormalWindow to prevent stale focus")
    func testRemoveWindowClearsPreviousFocusedNormalWindow() {
        let mgr = SpecialWorkspaceManager()
        let displayID: CGDirectDisplayID = 10
        let normalWID: WindowID = 999

        mgr.addWindow(1001, toSpecial: "scratch")
        _ = mgr.toggleSpecialWorkspace(name: "scratch", on: displayID, currentlyFocused: normalWID)
        #expect(mgr.previousNormalWindow(on: displayID) == normalWID)

        // Normal window is destroyed while scratchpad is open
        mgr.removeWindow(normalWID)
        #expect(mgr.previousNormalWindow(on: displayID) == nil, "previousNormalWindow must be purged when destroyed")

        // Closing scratchpad now has nil for restored focus instead of stale destroyed window ID
        let closeTransition = mgr.toggleSpecialWorkspace(name: "scratch", on: displayID, currentlyFocused: 1001)
        #expect(closeTransition.windowToFocus == nil)
    }

#if canImport(AppKit)
    @Test("LiveWindowManager: Level 2 backdrop panel instantiated on open, dismissed on close, updated on migrate")
    @MainActor
    func testLiveWindowManagerBackdropPanelLifecycle() async throws {
        let wm = LiveWindowManager()
        let display1: CGDirectDisplayID = 1
        let display2: CGDirectDisplayID = 2

        wm.specialWorkspaceManager.addWindow(2001, toSpecial: "scratch")

        // 1. Open on display 1 -> backdrop panel created and ordered at level 2
        wm.toggleSpecialWorkspace(name: "scratch", on: display1)
        let panel1 = wm.backdropPanel(for: display1)
        #expect(panel1 != nil, "Backdrop panel must be instantiated for display 1 on open")
        #expect(panel1?.level == NSWindow.Level(2), "Backdrop panel must be at level 2")

        // 2. Migrate to display 2 -> backdrop panel moved to display 2
        wm.toggleSpecialWorkspace(name: "scratch", on: display2)
        let panel2 = wm.backdropPanel(for: display2)
        #expect(panel2 != nil, "Backdrop panel must exist for display 2 after migration")

        // 3. Close on display 2 -> backdrop panel dismissed
        wm.toggleSpecialWorkspace(name: "scratch", on: display2)
        #expect(wm.specialWorkspaceManager.activeSpecialWorkspace(for: display2) == nil)
    }
#endif
}
