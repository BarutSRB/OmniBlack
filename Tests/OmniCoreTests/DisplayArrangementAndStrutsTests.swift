//
//  DisplayArrangementAndStrutsTests.swift
//  OmniCoreTests
//
//  Created for OmniBlack.
//  Verification suite for R5 (Multi-Monitor Display Persistence & Arrangement)
//  and R7 (Shell Surfaces, Exclusive Struts & Layer Abstraction).
//

import Testing
import CoreGraphics
import Foundation
@testable import OmniCore
import OmniBridge

@Suite("OmniCore Milestone M3: Display Arrangement, Persistence & Exclusive Struts Tests")
struct DisplayArrangementAndStrutsTests {

    // MARK: - 1. DisplayIdentity & Hardware Keys (R5)

    @Test("DisplayIdentity creates valid composite hardware keys")
    func testDisplayIdentityHardwareKey() {
        let identity = DisplayIdentity(
            uuid: "30C9C10D-C731-4D38-A348-F0A267FC21E4",
            vendorID: 1715,
            productID: 10018,
            serialNumber: 16843009,
            modelName: "VG27A",
            pixelWidth: 2560,
            pixelHeight: 1440
        )

        #expect(identity.uuid == "30C9C10D-C731-4D38-A348-F0A267FC21E4")
        #expect(identity.vendorID == 1715)
        #expect(identity.productID == 10018)
        #expect(identity.serialNumber == 16843009)
        #expect(identity.modelName == "VG27A")
        #expect(identity.pixelWidth == 2560)
        #expect(identity.pixelHeight == 1440)
        #expect(identity.hardwareKey == "1715:10018:16843009:30C9C10D-C731-4D38-A348-F0A267FC21E4")
    }

    @Test("DisplayIdentity adheres to Hashable and Equatable contracts")
    func testDisplayIdentityHashingAndEquality() {
        let id1 = DisplayIdentity(
            uuid: "UUID-A",
            vendorID: 100,
            productID: 200,
            serialNumber: 300,
            modelName: "Display A",
            pixelWidth: 1920,
            pixelHeight: 1080
        )
        let id2 = DisplayIdentity(
            uuid: "UUID-A",
            vendorID: 100,
            productID: 200,
            serialNumber: 300,
            modelName: "Display A",
            pixelWidth: 1920,
            pixelHeight: 1080
        )
        let id3 = DisplayIdentity(
            uuid: "UUID-B",
            vendorID: 101,
            productID: 201,
            serialNumber: 301,
            modelName: "Display B",
            pixelWidth: 3840,
            pixelHeight: 2160
        )

        #expect(id1 == id2)
        #expect(id1 != id3)
        #expect(id1.hashValue == id2.hashValue)

        var set = Set<DisplayIdentity>()
        set.insert(id1)
        set.insert(id2)
        #expect(set.count == 1)
        set.insert(id3)
        #expect(set.count == 2)
    }

    @Test("DisplayIdentity survives JSON Codable roundtrip cleanly")
    func testDisplayIdentityCodable() throws {
        let original = DisplayIdentity(
            uuid: "UUID-TEST-1234",
            vendorID: 42,
            productID: 99,
            serialNumber: 8888,
            modelName: "Pro Display XDR",
            pixelWidth: 6016,
            pixelHeight: 3384
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DisplayIdentity.self, from: data)

        #expect(decoded == original)
        #expect(decoded.hardwareKey == original.hardwareKey)
    }

    @Test("DisplayIdentity queries live system displays via SkyLight bindings")
    func testDisplayIdentityLiveQuery() {
        let mainDID = CGMainDisplayID()
        let identity = DisplayIdentity.current(for: mainDID)

        #expect(!identity.uuid.isEmpty, "Live display identity must produce a non-empty UUID")
        #expect(identity.pixelWidth > 0, "Display pixel width must be positive")
        #expect(identity.pixelHeight > 0, "Display pixel height must be positive")
        #expect(!identity.hardwareKey.isEmpty)
    }

    // MARK: - 2. Display Arrangements & Persistence Profiles (R5)

    @Test("DisplayProfile generates deterministic sorted topology keys")
    func testTopologyKeyGeneration() {
        let idA = DisplayIdentity(uuid: "A", vendorID: 1, productID: 1, serialNumber: 1, modelName: "A", pixelWidth: 1920, pixelHeight: 1080)
        let idB = DisplayIdentity(uuid: "B", vendorID: 2, productID: 2, serialNumber: 2, modelName: "B", pixelWidth: 2560, pixelHeight: 1440)

        let key1 = DisplayConfigurationManager.topologyKey(for: [idA, idB])
        let key2 = DisplayConfigurationManager.topologyKey(for: [idB, idA])
        #expect(key1 == key2, "Topology key must be deterministic regardless of insertion order")

        let keyDirect = DisplayConfigurationManager.topologyKey(forHardwareKeys: [idB.hardwareKey, idA.hardwareKey])
        #expect(key1 == keyDirect)
    }

    @Test("DisplayConfigurationManager saves, loads, and clears profiles in memory")
    func testDisplayProfileMemoryPersistence() {
        let manager = DisplayConfigurationManager()
        let idA = DisplayIdentity(uuid: "A", vendorID: 10, productID: 20, serialNumber: 30, modelName: "A", pixelWidth: 1920, pixelHeight: 1080)
        let idB = DisplayIdentity(uuid: "B", vendorID: 40, productID: 50, serialNumber: 60, modelName: "B", pixelWidth: 2560, pixelHeight: 1440)

        let entryA = DisplayArrangementEntry(identity: idA, origin: CGPoint(x: 0, y: 0))
        let entryB = DisplayArrangementEntry(identity: idB, origin: CGPoint(x: 1920, y: 0))

        manager.saveProfile(name: "DualMonitorWorkspace", entries: [entryA, entryB])

        let loaded = manager.loadProfile(for: [idA, idB])
        #expect(loaded != nil)
        #expect(loaded?.count == 2)
        #expect(loaded?[0].origin == CGPoint(x: 0, y: 0))
        #expect(loaded?[1].origin == CGPoint(x: 1920, y: 0))

        let byKeys = manager.loadProfile(forHardwareKeys: [idA.hardwareKey, idB.hardwareKey])
        #expect(byKeys != nil)
        #expect(byKeys?.count == 2)

        let idMissing = DisplayIdentity(uuid: "C", vendorID: 99, productID: 99, serialNumber: 99, modelName: "C", pixelWidth: 800, pixelHeight: 600)
        #expect(manager.loadProfile(for: [idA, idMissing]) == nil)

        #expect(manager.allProfiles().count == 1)
        manager.clearProfiles()
        #expect(manager.allProfiles().isEmpty)
    }

    @Test("DisplayConfigurationManager serializes and deserializes profiles to disk")
    func testDisplayProfileDiskPersistence() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("omniblack_test_displays_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let manager1 = DisplayConfigurationManager(persistenceURL: tempURL)
        let idA = DisplayIdentity(uuid: "DISK-A", vendorID: 1, productID: 2, serialNumber: 3, modelName: "Disk Monitor", pixelWidth: 1920, pixelHeight: 1080)
        let entryA = DisplayArrangementEntry(identity: idA, origin: CGPoint(x: 100, y: 200))

        manager1.saveProfile(name: "DiskProfile", entries: [entryA])
        #expect(FileManager.default.fileExists(atPath: tempURL.path))

        // Create new manager instance reading from the same file
        let manager2 = DisplayConfigurationManager(persistenceURL: tempURL)
        let loaded = manager2.loadProfile(for: [idA])
        #expect(loaded != nil)
        #expect(loaded?.first?.origin == CGPoint(x: 100, y: 200))
    }

    // MARK: - 3. Multi-Monitor Arrangement Pipeline (R5)

    @Test("arrangeDisplays with empty input succeeds safely")
    func testArrangeDisplaysEmpty() {
        let manager = DisplayConfigurationManager()
        #expect(manager.arrangeDisplays([:]))
    }

    @Test("arrangeDisplays applies configuration through restricted SkyLight pipeline")
    func testArrangeDisplaysSkyLightPipeline() {
        let manager = DisplayConfigurationManager()
        let mainDID = CGMainDisplayID()
        let mainBounds = CGDisplayBounds(mainDID)

        // Arrange main display at its current origin
        let result = manager.arrangeDisplays([mainDID: mainBounds.origin], permanent: false)
        #expect(result, "Restricted SkyLight display arrangement pipeline must succeed for current display origin")
    }

    @Test("restorePermanentDisplayConfiguration executes without crash")
    func testRestorePermanentDisplayConfiguration() {
        let manager = DisplayConfigurationManager()
        _ = manager.restorePermanentDisplayConfiguration()
    }

    @Test("DisplayConfigurationManager observation lifecycle attaches and detaches cleanly")
    func testObservationLifecycle() {
        let manager = DisplayConfigurationManager()
        manager.startObserving { arrangements in
            _ = arrangements
        }
        manager.stopObserving()
        // Double stop should be safe
        manager.stopObserving()
    }

    // MARK: - 4. ExclusiveStruts Geometry & Model (R7)

    @Test("ExclusiveStruts initializes with sanitized non-negative margins")
    func testExclusiveStrutsInit() {
        let s1 = ExclusiveStruts()
        #expect(s1.isEmpty)
        #expect(s1.top == 0)
        #expect(s1.bottom == 0)
        #expect(s1.left == 0)
        #expect(s1.right == 0)

        let s2 = ExclusiveStruts(top: -10, bottom: 20, left: -5, right: 30)
        #expect(s2.top == 0, "Negative strut margins must clamp to 0")
        #expect(s2.bottom == 20)
        #expect(s2.left == 0)
        #expect(s2.right == 30)
        #expect(!s2.isEmpty)
    }

    @Test("ExclusiveStruts applies insets accurately to display bounds")
    func testExclusiveStrutsApply() {
        let displayBounds = CGRect(x: 100, y: 50, width: 2560, height: 1440)
        let struts = ExclusiveStruts(top: 32, bottom: 48, left: 60, right: 80)

        let usable = struts.apply(to: displayBounds)
        #expect(usable.origin.x == 160) // 100 + 60
        #expect(usable.origin.y == 82)  // 50 + 32
        #expect(usable.width == 2420)  // 2560 - (60 + 80)
        #expect(usable.height == 1360) // 1440 - (32 + 48)

        // Extreme struts clamping to 100x100
        let extremeStruts = ExclusiveStruts(top: 1000, bottom: 1000, left: 1500, right: 1500)
        let clamped = extremeStruts.apply(to: displayBounds)
        #expect(clamped.width >= 100.0)
        #expect(clamped.height >= 100.0)
    }

    @Test("ExclusiveStruts union takes per-edge maximums")
    func testExclusiveStrutsUnion() {
        let s1 = ExclusiveStruts(top: 30, bottom: 0, left: 10, right: 50)
        let s2 = ExclusiveStruts(top: 25, bottom: 40, left: 20, right: 0)

        let merged = s1.union(s2)
        #expect(merged.top == 30)
        #expect(merged.bottom == 40)
        #expect(merged.left == 20)
        #expect(merged.right == 50)
    }

    // MARK: - 5. ShellLayer & LayerShellManager (R7)

    @Test("ShellLayer maps accurately to WindowServer system window levels")
    func testShellLayerWindowLevels() {
        #expect(ShellLayer.background.windowLevel == -2147483603) // kCGDesktopWindowLevel
        #expect(ShellLayer.bottom.windowLevel == 0)               // kCGBaseWindowLevel
        #expect(ShellLayer.top.windowLevel == 25)                 // kCGStatusWindowLevel
        #expect(ShellLayer.overlay.windowLevel == 102)            // kCGOverlayWindowLevel
    }

    @Test("LayerShellManager manages surface registrations and aggregates struts")
    func testLayerShellManagerSurfaces() {
        let manager = LayerShellManager()

        let barSurface = LayerSurface(
            surfaceID: 1001,
            layer: .top,
            struts: ExclusiveStruts(top: 32),
            displayID: 1
        )
        let dockSurface = LayerSurface(
            surfaceID: 1002,
            layer: .top,
            struts: ExclusiveStruts(bottom: 60),
            displayID: 1
        )
        let sidebarSurface = LayerSurface(
            surfaceID: 1003,
            layer: .top,
            struts: ExclusiveStruts(left: 45),
            displayID: 2 // Different display
        )

        manager.registerSurface(barSurface)
        manager.registerSurface(dockSurface)
        manager.registerSurface(sidebarSurface)

        #expect(manager.allSurfaces().count == 3)
        #expect(manager.surface(for: 1001)?.layer == .top)

        // Aggregation for display 1
        let d1Struts = manager.aggregateStruts(for: 1)
        #expect(d1Struts.top == 32)
        #expect(d1Struts.bottom == 60)
        #expect(d1Struts.left == 0)
        #expect(d1Struts.right == 0)

        // Aggregation for display 2
        let d2Struts = manager.aggregateStruts(for: 2)
        #expect(d2Struts.left == 45)
        #expect(d2Struts.top == 0)

        // Usable area calculation
        let display1Bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let usable1 = manager.usableArea(for: display1Bounds, displayID: 1)
        #expect(usable1.origin.y == 32)
        #expect(usable1.height == CGFloat(1080 - 32 - 60))

        // Manual struts incorporation
        manager.setManualStruts(ExclusiveStruts(right: 50), for: 1)
        let d1Updated = manager.aggregateStruts(for: 1)
        #expect(d1Updated.right == 50)
        #expect(d1Updated.top == 32)

        // Unregister
        let removed = manager.unregisterSurface(surfaceID: 1001)
        #expect(removed?.surfaceID == 1001)
        #expect(manager.aggregateStruts(for: 1).top == 0)

        manager.removeAllSurfaces()
        #expect(manager.allSurfaces().isEmpty)
    }

    @Test("LayerShellManager publishes reserved screen area via SLSSetDockRectWithReason")
    func testPublishReservedScreenArea() {
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let struts = ExclusiveStruts(top: 32)

        // Calling with invalid CID (< 0) returns error
        let errInvalid = LayerShellManager.publishReservedScreenArea(
            displayBounds: displayBounds,
            struts: struts,
            cid: -1
        )
        #expect(errInvalid == .illegalArgument)

        // Calling with valid main connection ID
        let cid = OmniBridge_GetConnectionID()
        if cid > 0 {
            let err = LayerShellManager.publishReservedScreenArea(
                displayBounds: displayBounds,
                struts: struts,
                cid: cid
            )
            #expect(err == .success, "Publishing reserved screen area to WindowServer must succeed")
        }
    }

    // MARK: - 6. Dynamic Menubar Height & Engine Integration (R7)

    @Test("OmniBridge_GetDisplayMenubarHeight returns positive hardware height")
    func testMenubarHeightQuery() {
        let mainDID = CGMainDisplayID()
        let height = OmniBridge_GetDisplayMenubarHeight(mainDID)
        #expect(height >= 20.0, "Dynamic menubar height must be at least 20pt (actual: \(height))")

        // Querying non-existent display ID 0 falls back to 25.0
        let fallbackHeight = OmniBridge_GetDisplayMenubarHeight(0)
        #expect(fallbackHeight >= 20.0)
    }

    @Test("LiveWindowManager incorporates struts and dynamic menubar height into usable area")
    func testLiveWindowManagerStrutsIntegration() {
        let displayBounds = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let mainDID = CGMainDisplayID()

        // Usable area with explicit struts
        let customStruts = ExclusiveStruts(top: 40, bottom: 70, left: 50, right: 50)
        let usable = LiveWindowManager.calculateUsableTilingArea(
            displayBounds: displayBounds,
            hasStatusBar: false,
            statusBarHeight: 32.0,
            menuBarHeight: 25.0,
            displayID: mainDID,
            struts: customStruts
        )

        #expect(usable.origin.x == 50)
        #expect(usable.origin.y >= 40)
        #expect(usable.width == CGFloat(2560 - 100))
        #expect(usable.height == CGFloat(1440) - (usable.origin.y - displayBounds.origin.y) - 70.0)
    }

    @Test("NiriLayoutEngine incorporates struts and dynamic menubar height into usable area")
    func testNiriLayoutEngineStrutsIntegration() {
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mainDID = CGMainDisplayID()
        let struts = ExclusiveStruts(bottom: 55, left: 30, right: 30)

        let area = NiriLayoutEngine.calculateUsableTilingArea(
            displayBounds: displayBounds,
            menuBarHeight: 25.0,
            hasStatusBar: false,
            statusBarHeight: 32.0,
            dock: nil,
            notchInsetTop: 0.0,
            borderClearance: 0.0,
            displayID: mainDID,
            struts: struts
        )

        #expect(area.origin.x == 30)
        #expect(area.width == CGFloat(1920 - 60))
        #expect(area.height == CGFloat(1080) - (area.origin.y - displayBounds.origin.y) - 55.0)
    }

    @Test("LiveWindowManager refreshDisplayGeometries synchronizes with LayerShellManager")
    func testLiveWindowManagerRefreshDisplayGeometries() {
        let layerShell = LayerShellManager()
        let lwm = LiveWindowManager(layerShellManager: layerShell)

        layerShell.registerSurface(LayerSurface(
            surfaceID: 9999,
            layer: .top,
            struts: ExclusiveStruts(top: 36, bottom: 64),
            displayID: 0
        ))

        lwm.refreshDisplayGeometries()

        let areas = lwm.getAllDisplayTilingAreas()
        #expect(!areas.isEmpty, "Usable tiling areas must be populated after refresh")
        for (did, area) in areas {
            let bounds = (did > 0) ? CGDisplayBounds(did) : CGRect(x: 0, y: 0, width: 1920, height: 1080)
            #expect(area.origin.y >= bounds.origin.y + 36, "Usable area top origin must respect registered strut top relative to display bounds")
        }
    }
}
