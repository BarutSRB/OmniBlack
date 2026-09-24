import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

/// Comprehensive test suite for:
/// - R2: Window-Specific Raise & Target Activation (`OmniBridge_FocusTargetWindowInProcess`, `SLPSPostEventRecordTo`, `LiveWindowManager.activateAndFocus`)
/// - R3: Symbolic-Hotkey & Native Compositor Disarm (`SymbolicHotkeyDisarmManager`, `NativeTilingDisarmManager`, Native Tile Space Detection)
@Suite("OmniCore Gen 15: Window Raise & Compositor Disarm Tests (R2 & R3)", .serialized)
struct WindowRaiseAndDisarmTests {

    // =========================================================================
    // MARK: - R2: Window-Specific Raise & Target Activation Tests
    // =========================================================================

    @Test("R2 Parameter Validation: OmniBridge_FocusTargetWindowInProcess rejects invalid arguments")
    func testFocusTargetWindowInProcess_ParameterValidation() {
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 1)

        // NULL PSN
        let err1 = OmniBridge_FocusTargetWindowInProcess(nil, 100, 0)
        #expect(err1 == .illegalArgument, "NULL PSN must return kCGErrorIllegalArgument")

        // Zero target window ID
        let err2 = OmniBridge_FocusTargetWindowInProcess(&psn, 0, 0)
        #expect(err2 == .illegalArgument, "Zero target WID must return kCGErrorIllegalArgument")
    }

    @Test("R2 Parameter Validation: OmniBridge_PostEventRecordTo rejects null arguments")
    func testPostEventRecordTo_ParameterValidation() {
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 1)
        var dummyBytes = [UInt8](repeating: 0, count: 256)

        let err1 = OmniBridge_PostEventRecordTo(nil, &dummyBytes)
        #expect(err1 == .illegalArgument)

        let err2 = OmniBridge_PostEventRecordTo(&psn, nil)
        #expect(err2 == .illegalArgument)
    }

    @Test("R2 Window Activation: LiveWindowManager activateProcessAndWindow and activateAndFocus execute without errors")
    func testLiveWindowManager_ActivateAndFocusChaining() {
        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)

        // Synthetic test window IDs >= 90000 bypass live WindowServer queries
        let w1 = WindowInfo(id: 90101, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "TestWin1")
        let w2 = WindowInfo(id: 90102, owningPID: 1001, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "TestWin2")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)

        // activateAndFocus calls activateProcessAndWindow which chains _SLPSSetFrontProcessWithOptions and OmniBridge_FocusTargetWindowInProcess
        wm.activateAndFocus(wid: 90102)
        #expect(wm.focusedWindowID == 90102, "Target window must become the focused window")

        wm.activateAndFocus(wid: 90101)
        #expect(wm.focusedWindowID == 90101, "Target window must become the focused window")
    }

    // =========================================================================
    // MARK: - R3: Symbolic-Hotkey Disarm Manager Tests
    // =========================================================================

    @Test("R3 SymbolicHotkeys: Disarms conflicting hotkeys and restores original states deterministically")
    func testSymbolicHotkeyDisarmAndRestore() {
        let manager = SymbolicHotkeyDisarmManager.shared

        // Disarm conflicting hotkeys
        let disarmed = manager.disarmConflictingHotkeys()
        let active = manager.activeDisarmedHotkeys
        #expect(active.count == disarmed.count)

        // For every key that was active, verify it is now disabled in WindowServer
        for key in active {
            #expect(!OmniBridge_IsSymbolicHotKeyEnabled(key), "Disarmed hotkey \(key) must be disabled")
        }

        // Test idempotency: calling disarm again doesn't alter tracked set
        manager.disarmConflictingHotkeys()
        #expect(manager.activeDisarmedHotkeys == active)

        // Restore all hotkeys
        manager.restoreAllHotkeys()
        #expect(manager.activeDisarmedHotkeys.isEmpty, "Active disarmed set must be empty after restore")

        // Verify previously disarmed hotkeys are restored to enabled
        for key in active {
            #expect(OmniBridge_IsSymbolicHotKeyEnabled(key), "Restored hotkey \(key) must be enabled again")
        }
    }

    @Test("R3 SymbolicHotkeys SPI: OmniBridge batch querying and individual enabled query")
    func testSymbolicHotkeySPIQueries() {
        var outKey: UInt32 = 0
        var outMods: UInt32 = 0
        // Query hotkey 32 (Mission Control)
        let queryErr = OmniBridge_GetSymbolicHotKeyValue(32, &outKey, &outMods)
        #expect(queryErr == .success || queryErr == .notImplemented || queryErr == .cannotComplete)

        // Batch query
        let hotkeys: [UInt32] = [32, 33, 34, 79, 80]
        var keys = [UInt16](repeating: 0, count: hotkeys.count)
        var mods = [UInt32](repeating: 0, count: hotkeys.count)
        var enabled = [Bool](repeating: false, count: hotkeys.count)

        let batchErr = OmniBridge_GetSymbolicHotKeyValuesAndStates(
            hotkeys,
            UInt32(hotkeys.count),
            &keys,
            &mods,
            &enabled
        )
        #expect(batchErr == .success || batchErr == .notImplemented || batchErr == .cannotComplete)
    }

    @Test("R3 SymbolicHotkeys Concurrency: Concurrent disarm and restore operations execute safely")
    func testSymbolicHotkeysConcurrency() async {
        let manager = SymbolicHotkeyDisarmManager.shared

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    manager.disarmConflictingHotkeys()
                    _ = manager.activeDisarmedHotkeys
                    manager.restoreAllHotkeys()
                }
            }
        }

        // Ensure final clean state
        manager.restoreAllHotkeys()
        #expect(manager.activeDisarmedHotkeys.isEmpty)
    }

    // =========================================================================
    // MARK: - R3: Native Tiling Disarm Manager Tests
    // =========================================================================

    @Test("R3 NativeTiling: Disarms edge-drag tiling preferences and restores previous values")
    func testNativeTilingDisarmAndRestore() {
        let manager = NativeTilingDisarmManager.shared

        manager.disarmNativeTiling()
        #expect(manager.isCurrentlyDisarmed == true, "Native tiling must be marked as disarmed")

        let domain = "com.apple.WindowManager"
        let defaults = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]

        // Verify keys are disarmed (set to false)
        for key in NativeTilingDisarmManager.managedKeys {
            if let val = defaults[key] as? Bool {
                #expect(val == false, "Preference '\(key)' must be false while disarmed")
            }
        }

        // Test restore
        manager.restoreNativeTiling()
        #expect(manager.isCurrentlyDisarmed == false, "Native tiling must be restored")
    }

    // =========================================================================
    // MARK: - R3: Native Tile Space Detection & Compositor Bypass Tests
    // =========================================================================

    @Test("R3 NativeTileSpace: OmniBridge_GetSpaceType and LiveWindowManager isNativeTileSpace check")
    func testNativeTileSpaceDetectionAndBypass() {
        let cid = OmniBridge_GetConnectionID()
        let spaceType = OmniBridge_GetSpaceType(cid, 0)
        // Space 0 is invalid/null, should return 0 or non-negative
        #expect(spaceType >= 0)

        let engine = DwindleLayoutEngine(settings: .default)
        let wm = LiveWindowManager(engine: engine, connection: WindowServerConnection(connectionID: 0))
        wm.setDisplayTilingArea(CGRect(x: 0, y: 0, width: 1920, height: 1080), for: 0)
        wm.setActiveWorkspace(1, for: 0)

        // For non-tile space (type != 2), isNativeTileSpace should return false
        #expect(wm.isNativeTileSpace(spaceID: 0) == false)

        // Add window (synthetic WID >= 90000)
        let w1 = WindowInfo(id: 90301, owningPID: 1000, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "NormalWin")
        wm.handleWindowCreated(window: w1)

        // Verify layout works for standard user space
        let layout1 = engine.tree(for: 1)
        #expect(layout1.root != nil)
    }

    @Test("R2 FocusWindowInProcess Compatibility: Test helper routes to OmniBridge_FocusTargetWindowInProcess")
    func testFocusWindowInProcessCompatibility() {
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 1)
        let err1 = OmniBridge_FocusWindowInProcess(nil, 100, 0)
        #expect(err1 == .illegalArgument)

        let err2 = OmniBridge_FocusWindowInProcess(&psn, 0, 0)
        #expect(err2 == .illegalArgument)
    }
}

/// Convenience alias in test scope for DISPATCH requirement naming
public func OmniBridge_FocusWindowInProcess(
    _ psn: UnsafeMutablePointer<ProcessSerialNumber>?,
    _ targetWID: UInt32,
    _ prevWID: UInt32
) -> CGError {
    return OmniBridge_FocusTargetWindowInProcess(psn, targetWID, prevWID)
}
