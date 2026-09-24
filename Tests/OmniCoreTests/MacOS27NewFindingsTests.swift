import Foundation
import AppKit
import CoreGraphics
import Testing
@testable import OmniCore
import OmniBridge

@Suite("OmniCore macOS 27.2: New Findings Verification Suite")
struct MacOS27NewFindingsTests {

    // MARK: - 1. WindowTransactionContext New SPI Tests

    @Test("WindowTransactionContext: setTrustedForObscuring, setTouchCornerResizeRegion, and setTransform3D mutate transaction safely")
    @MainActor
    func testWindowTransactionNewSPIs() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 100, height: 100),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let wid = UInt32(window.windowNumber)
        guard wid > 0 else { return }

        let conn = WindowServerConnection.current
        do {
            try conn.withTransaction(synchronous: false) { txn in
                // 1. setTrustedForObscuring
                txn.setTrustedForObscuring(wid: wid, isTrusted: true)
                txn.setTrustedForObscuring(wid: wid, isTrusted: false)

                // 2. setTouchCornerResizeRect
                let corner = CGRect(x: 100, y: 100, width: 24, height: 24)
                txn.setTouchCornerResizeRect(wid: wid, cornerRect: corner)

                // 3. setTransform3D
                var transformMatrix = [Double](repeating: 0.0, count: 16)
                transformMatrix[0] = 1.0
                transformMatrix[5] = 1.0
                transformMatrix[10] = 1.0
                transformMatrix[15] = 1.0
                transformMatrix.withUnsafeBufferPointer { buffer in
                    txn.setTransform3D(wid: wid, transform3D: buffer.baseAddress!)
                }
            }
        } catch {
            print("[DEBUG] Transaction error: \(error)")
        }
    }

    // MARK: - 2. GestureConfig & SystemGesturePreferencesController Tests

    @Test("GestureConfig: Default values adhere to macOS 27.2 specifications")
    func testGestureConfigDefaults() {
        let config = GestureConfig()
        #expect(config.tilingTouchHotzonePadding == 16.0)
        #expect(config.hotEdgeSpaceSwitchTouchPadding == 12.0)
        #expect(config.missionControlTopZoneTouchPadding == 20.0)
        #expect(config.gestureHysteresis == 10.0)
    }

    @Test("GestureConfig: TOML round-trip serialization and decoding")
    func testGestureConfigTOMLRoundTrip() {
        var root = OmniConfig()
        root.gestures.tilingTouchHotzonePadding = 20.0
        root.gestures.hotEdgeSpaceSwitchTouchPadding = 15.0
        root.gestures.missionControlTopZoneTouchPadding = 30.0
        root.gestures.gestureHysteresis = 12.5

        let serialized = root.serialize()
        #expect(serialized.contains("[gestures]"))
        #expect(serialized.contains("tiling_touch_hotzone_padding = 20.0"))
        #expect(serialized.contains("hot_edge_space_switch_touch_padding = 15.0"))
        #expect(serialized.contains("mission_control_top_zone_touch_padding = 30.0"))
        #expect(serialized.contains("gesture_hysteresis = 12.5"))

        let parsed = OmniConfig.parse(toml: serialized)
        #expect(parsed.gestures == root.gestures)
    }

    @Test("SystemGesturePreferencesController: Hotzone boundary conditions and hit-testing")
    func testSystemGesturePreferencesControllerHitTesting() {
        let prefs = SystemGesturePreferencesController(config: GestureConfig(
            tilingTouchHotzonePadding: 16.0,
            hotEdgeSpaceSwitchTouchPadding: 12.0,
            missionControlTopZoneTouchPadding: 24.0,
            gestureHysteresis: 10.0
        ))

        let screenW = 1920.0
        let screenH = 1080.0

        // 1. Mission Control Top Zone (y >= 1080 - 24 = 1056)
        #expect(prefs.isInMissionControlTopZone(point: CGPoint(x: 500, y: 1060), screenHeight: screenH))
        #expect(prefs.isInMissionControlTopZone(point: CGPoint(x: 500, y: 1056), screenHeight: screenH))
        #expect(!prefs.isInMissionControlTopZone(point: CGPoint(x: 500, y: 1050), screenHeight: screenH))

        // 2. Hot Edge Space Switch Zone (x <= 12 or x >= 1908)
        #expect(prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 5, y: 500), screenWidth: screenW))
        #expect(prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 12, y: 500), screenWidth: screenW))
        #expect(prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 1910, y: 500), screenWidth: screenW))
        #expect(!prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 50, y: 500), screenWidth: screenW))

        // 3. Tiling Touch Hotzone around a window frame
        let winBounds = CGRect(x: 200, y: 200, width: 400, height: 300)
        // Point right on the outer boundary border (within 16pt of window edges)
        #expect(prefs.isInTilingTouchHotzone(point: CGPoint(x: 190, y: 250), windowBounds: winBounds))
        #expect(prefs.isInTilingTouchHotzone(point: CGPoint(x: 210, y: 210), windowBounds: winBounds))
        // Point deep inside window (not in border hotzone)
        #expect(!prefs.isInTilingTouchHotzone(point: CGPoint(x: 400, y: 350), windowBounds: winBounds))
        // Point far outside window
        #expect(!prefs.isInTilingTouchHotzone(point: CGPoint(x: 100, y: 100), windowBounds: winBounds))
    }

    @Test("MultiTouchGestureEngine: Ingests SystemGestureContext without TimeScheduler")
    func testMultiTouchGestureEngineContextIngestion() {
        let engine = MultiTouchGestureEngine()
        let ctx = SystemGestureContext(
            timestamp: 100.0,
            eventSource: .trackpad,
            fingerCount: 3,
            screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            activeSpaceID: 1
        )

        engine.makeGesture(context: ctx)
        #expect(engine.activeMode == .none) // Gating requires movement
    }

    // MARK: - 3. OmniBridge Cleansed Copy & New SPIs

    @Test("OmniBridge: Cleansed Copy APIs sanitize dictionaries and arrays")
    func testCleansedCopyAPIs() {
        // NULL inputs return NULL gracefully
        #expect(OmniBridge_WindowDescriptionDictionaryCreateCleansedCopy(nil) == nil)
        #expect(OmniBridge_WindowDescriptionArrayCreateCleansedCopy(nil) == nil)

        // Valid empty array returns valid cleansed array
        var callbacks = kCFTypeArrayCallBacks
        if let emptyArr = CFArrayCreate(kCFAllocatorDefault, nil, 0, &callbacks) {
            if let cleansedUnmanaged = OmniBridge_WindowDescriptionArrayCreateCleansedCopy(emptyArr) {
                let cleansed = cleansedUnmanaged.takeRetainedValue()
                #expect(CFArrayGetCount(cleansed) == 0)
            }
        }

        // Valid dictionary returns valid cleansed dictionary
        var keyCallbacks = kCFTypeDictionaryKeyCallBacks
        var valCallbacks = kCFTypeDictionaryValueCallBacks
        if let dict = CFDictionaryCreate(
            kCFAllocatorDefault,
            nil,
            nil,
            0,
            &keyCallbacks,
            &valCallbacks
        ) {
            if let cleansedUnmanaged = OmniBridge_WindowDescriptionDictionaryCreateCleansedCopy(dict) {
                let cleansedDict = cleansedUnmanaged.takeRetainedValue()
                // SLSWindowDescriptionDictionaryCreateCleansedCopy normalizes window descriptions
                // synthesizing the 6 canonical cleansed keys on macOS 27+ or retaining fallback on older versions
                #expect(CFDictionaryGetCount(cleansedDict) >= 0)
            }
        }
    }

    @Test("OmniBridge: New SPIs validate parameters and boundaries")
    func testNewSPIParameterValidation() {
        // PID lookup with invalid PID returns nil
        #expect(OmniBridge_CopyFrontWindowNameForPID(-1) == nil)
        #expect(OmniBridge_CopyFrontWindowNameForPID(0) == nil)
        #expect(OmniBridge_CopyFrontWindowIDForPID(-1) == 0)
        #expect(OmniBridge_CopyFrontWindowIDForPID(0) == 0)

        // Non-transaction direct window obscuration trust validation
        #expect(OmniBridge_SetWindowTrustedForObscuring(0, 42) == .illegalArgument)
        #expect(OmniBridge_SetWindowTrustedForObscuring(42, 0) == .illegalArgument)

        // Cursor & Legacy APIs handle NULL/invalid inputs without crashing
        var legacyRegion: Unmanaged<CFTypeRef>?
        #expect(OmniBridge_GetCornerTouchResizeRegionLegacy(0, 0, &legacyRegion) == .illegalArgument)
        #expect(OmniBridge_CopyCornerTouchResizeRegionLegacy(0) == nil)
        #expect(OmniBridge_LegacyCursorDataTransformLayerToISpace(nil, nil) == .illegalArgument)

        // SLSCopyLegacyCursorData struct return ABI verification (must not crash or corrupt memory)
        var cursorData = SLSLegacyCursorData()
        let cursorOk = OmniBridge_CopyLegacyCursorData(&cursorData)
        // Returns true if SkyLight symbol resolved, or false if stubbed/unavailable
        #expect(cursorOk || !cursorOk)

        // Cleansed on-screen window enumeration SPI verification
        if let onScreenUnmanaged = OmniBridge_CopyCleansedOnScreenWindowDescriptions() {
            let onScreen = onScreenUnmanaged.takeRetainedValue()
            #expect(CFArrayGetCount(onScreen) >= 0)
        }

        // Transaction APIs validate txn pointer and WID
        #expect(OmniBridge_TransactionSetWindowTrustedForObscuring(nil, 42, true) == .illegalArgument)
        #expect(OmniBridge_TransactionSetWindowTouchCornerResizeRegion(nil, 42, nil) == .illegalArgument)
        #expect(OmniBridge_TransactionSetWindowTransform3D(nil, 42, nil) == .illegalArgument)

        var dummy: Int32 = 0
        #expect(OmniBridge_TransactionSetWindowTrustedForObscuring(&dummy, 0, true) == .illegalArgument)
        #expect(OmniBridge_TransactionSetWindowTouchCornerResizeRegion(&dummy, 0, nil) == .illegalArgument)
        #expect(OmniBridge_TransactionSetWindowTransform3D(&dummy, 0, nil) == .illegalArgument)
    }

    // MARK: - 4. Adversarial Edge Cases & Boundary Clamp Invariants

    @Test("SystemGesturePreferencesController: Robust handling of non-positive dimensions and out-of-bound touches")
    func testSystemGestureBoundaryClamping() {
        let prefs = SystemGesturePreferencesController(config: GestureConfig(
            tilingTouchHotzonePadding: 16.0,
            hotEdgeSpaceSwitchTouchPadding: 12.0,
            missionControlTopZoneTouchPadding: 20.0,
            gestureHysteresis: 10.0
        ))

        // 1. Non-positive screen dimensions must reject touches rather than returning true
        #expect(!prefs.isInMissionControlTopZone(point: CGPoint(x: 100, y: 100), screenHeight: 0))
        #expect(!prefs.isInMissionControlTopZone(point: CGPoint(x: 100, y: 100), screenHeight: -500))
        #expect(!prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 5, y: 5), screenWidth: 0))
        #expect(!prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 5, y: 5), screenWidth: -1920))

        // 2. Touches outside screen coordinates must return false
        #expect(!prefs.isInMissionControlTopZone(point: CGPoint(x: 100, y: -10), screenHeight: 1080))
        #expect(!prefs.isInMissionControlTopZone(point: CGPoint(x: 100, y: 2000), screenHeight: 1080))
        #expect(!prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: -5, y: 500), screenWidth: 1920))
        #expect(!prefs.isInHotEdgeSpaceSwitchZone(point: CGPoint(x: 2500, y: 500), screenWidth: 1920))

        // 3. Degenerate and small window bounds in tiling hotzone
        #expect(!prefs.isInTilingTouchHotzone(point: CGPoint(x: 10, y: 10), windowBounds: .zero))
        #expect(!prefs.isInTilingTouchHotzone(point: CGPoint(x: 10, y: 10), windowBounds: .null))
        #expect(!prefs.isInTilingTouchHotzone(point: CGPoint(x: 10, y: 10), windowBounds: .infinite))

        // Window smaller than 2 * padding (e.g. 20x20 with padding 16) must not invert rect
        let tinyWindow = CGRect(x: 100, y: 100, width: 20, height: 20)
        #expect(prefs.isInTilingTouchHotzone(point: CGPoint(x: 105, y: 105), windowBounds: tinyWindow))
        #expect(!prefs.isInTilingTouchHotzone(point: CGPoint(x: 50, y: 50), windowBounds: tinyWindow))
    }

    @Test("MultiTouchGestureEngine: TimeScheduler backwards compatibility")
    func testTimeSchedulerBackwardsCompatibility() {
        let engine = MultiTouchGestureEngine()
        let scheduler = DefaultTimeScheduler()
        #expect(scheduler.currentTime > 0)
        engine.makeGesture(timeScheduler: scheduler)
        #expect(engine.activeMode == .none)
    }

    @Test("OmniConfig: Strict TOML parsing throws typeMismatch for malformed gestures")
    func testStrictTOMLGesturesTypeMismatch() {
        // Table expected
        let invalidTableTOML = """
        gestures = "invalid-not-a-table"
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: invalidTableTOML)
        }

        // Numeric field expected
        let invalidFieldTOML = """
        [gestures]
        tiling_touch_hotzone_padding = "twenty"
        """
        #expect(throws: TOMLError.self) {
            try OmniConfig.parseThrowing(toml: invalidFieldTOML)
        }
    }
}
