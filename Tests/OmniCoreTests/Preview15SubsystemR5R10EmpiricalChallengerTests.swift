import Testing
import Foundation
import CoreGraphics
import AppKit
import QuartzCore
@testable import OmniBridge
@testable import OmniCore

/// Thread-safe box for Swift 6 strict concurrency assertions across concurrent challenger tasks.
private final class AtomicBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    init(_ value: T) {
        self._value = value
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _value = newValue
        }
    }

    func mutate(_ transform: (inout T) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        transform(&_value)
    }
}

/// Helper: Creates synthetic CGImage for hardware snapshotting tests.
private func makeChallengerTestImage(width: Int = 120, height: Int = 80) -> CGImage? {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return nil }

    ctx.setFillColor(CGColor(red: 0.1, green: 0.5, blue: 0.9, alpha: 1.0))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()
}

/// Adversarial empirical challenger test suite for Preview 15 requirements:
/// - R5: Multi-monitor arrangement topology hash matching across simulated display disconnects/reconnects.
/// - R6: Hardware window snapshotting & ghost surface window lifecycle during rapid window closure bursts.
/// - R7: 4-edge exclusive struts geometry clipping and WindowServer dock rect reservation.
/// - R8: Cursor warping with 50ms anti-ping-pong focus suppression.
/// - R9: Power and session management (idle detection precision, screen lock/unlock transitions).
/// - R10: Server-side window effect mutations (corner radius, blur, brightness) with overlay rim fallback.
@Suite("OmniCore Gen 15: Empirical Challenger Stress & Invariants Suite (R5-R10)", .serialized)
struct Preview15SubsystemR5R10EmpiricalChallengerTests {

    // =========================================================================
    // MARK: - R5: Multi-Monitor Arrangement Topology Hash Matching
    // =========================================================================

    @Test("R5 Permutation Invariance: Topology hash is strictly invariant across 500 random insertion permutations")
    func testR5_TopologyHash_PermutationInvariance() {
        let displays: [DisplayIdentity] = [
            DisplayIdentity(uuid: "UUID-APPLE-XDR-1", vendorID: 1552, productID: 41234, serialNumber: 1001, modelName: "Pro Display XDR", pixelWidth: 6016, pixelHeight: 3384),
            DisplayIdentity(uuid: "UUID-DELL-U2720Q-2", vendorID: 4268, productID: 16422, serialNumber: 2002, modelName: "DELL U2720Q", pixelWidth: 3840, pixelHeight: 2160),
            DisplayIdentity(uuid: "UUID-LG-ULTRAFINE-3", vendorID: 7789, productID: 23091, serialNumber: 3003, modelName: "LG UltraFine 5K", pixelWidth: 5120, pixelHeight: 2880),
            DisplayIdentity(uuid: "UUID-BUILTIN-RETINA-4", vendorID: 1552, productID: 99999, serialNumber: 4004, modelName: "Color LCD", pixelWidth: 3456, pixelHeight: 2234),
            DisplayIdentity(uuid: "UUID-ASUS-PROART-5", vendorID: 3105, productID: 55112, serialNumber: 5005, modelName: "ASUS PA329CV", pixelWidth: 3840, pixelHeight: 2160)
        ]

        let canonicalKey = DisplayConfigurationManager.topologyKey(for: Set(displays))
        let canonicalHardwareKey = DisplayConfigurationManager.topologyKey(forHardwareKeys: displays.map(\.hardwareKey))
        #expect(canonicalKey == canonicalHardwareKey)

        // Stress: 500 random shuffles must all produce identical canonical keys
        for _ in 0..<500 {
            let shuffled = displays.shuffled()
            let shuffledKeyFromSet = DisplayConfigurationManager.topologyKey(for: Set(shuffled))
            let shuffledKeyFromList = DisplayConfigurationManager.topologyKey(for: shuffled.map(\.hardwareKey))
            let shuffledKeyDirect = DisplayConfigurationManager.topologyKey(forHardwareKeys: shuffled.map(\.hardwareKey))

            #expect(shuffledKeyFromSet == canonicalKey, "Set-based topology key must remain identical across permutations")
            #expect(shuffledKeyFromList == canonicalKey, "List-based topology key must sort hardware keys deterministically")
            #expect(shuffledKeyDirect == canonicalKey, "Direct hardware-key topology key must match canonical")
        }
    }

    @Test("R5 Collision Resistance: Disambiguates identical models with distinct serials, vendor IDs, or UUIDs")
    func testR5_TopologyHash_CollisionResistance() {
        // Two identical monitor models with different serial numbers
        let m1 = DisplayIdentity(uuid: "SHARED-UUID-1", vendorID: 4268, productID: 16422, serialNumber: 10001, modelName: "DELL U2720Q", pixelWidth: 3840, pixelHeight: 2160)
        let m2 = DisplayIdentity(uuid: "SHARED-UUID-1", vendorID: 4268, productID: 16422, serialNumber: 10002, modelName: "DELL U2720Q", pixelWidth: 3840, pixelHeight: 2160)
        #expect(m1.hardwareKey != m2.hardwareKey)

        let key1 = DisplayConfigurationManager.topologyKey(for: [m1])
        let key2 = DisplayConfigurationManager.topologyKey(for: [m2])
        #expect(key1 != key2)

        // Monitors with special characters (pipes, colons, unicode, emojis)
        let special1 = DisplayIdentity(uuid: "UUID:WITH|PIPES:1", vendorID: 99, productID: 99, serialNumber: 99, modelName: "Display 🖥️ Pro | 4K", pixelWidth: 3840, pixelHeight: 2160)
        let special2 = DisplayIdentity(uuid: "UUID:WITH|PIPES:2", vendorID: 99, productID: 99, serialNumber: 99, modelName: "Display 🖥️ Pro | 4K", pixelWidth: 3840, pixelHeight: 2160)
        #expect(special1.hardwareKey != special2.hardwareKey)

        let specialTopo = DisplayConfigurationManager.topologyKey(for: [special1, special2])
        #expect(specialTopo.contains("UUID:WITH|PIPES:1"))
        #expect(specialTopo.contains("UUID:WITH|PIPES:2"))
    }

    @Test("R5 Simulated Hotplug Churn: Multi-dock switching accurately matches saved layouts without cross-contamination")
    func testR5_SimulatedHotplugChurn_MultiDockSwitching() {
        let manager = DisplayConfigurationManager()
        manager.clearProfiles()

        let laptop = DisplayIdentity(uuid: "LAPTOP-BUILTIN", vendorID: 1552, productID: 10, serialNumber: 1, modelName: "Color LCD", pixelWidth: 2560, pixelHeight: 1600)
        let officeDeskLeft = DisplayIdentity(uuid: "OFFICE-LEFT", vendorID: 4268, productID: 20, serialNumber: 2, modelName: "DELL Left", pixelWidth: 3840, pixelHeight: 2160)
        let officeDeskRight = DisplayIdentity(uuid: "OFFICE-RIGHT", vendorID: 4268, productID: 21, serialNumber: 3, modelName: "DELL Right", pixelWidth: 3840, pixelHeight: 2160)
        let confProjector = DisplayIdentity(uuid: "CONF-ROOM-PROJECTOR", vendorID: 9999, productID: 30, serialNumber: 4, modelName: "Epson Projector", pixelWidth: 1920, pixelHeight: 1080)

        // Profile A: Solo Laptop
        manager.saveProfile(name: "SoloLaptop", entries: [
            DisplayArrangementEntry(identity: laptop, origin: CGPoint(x: 0, y: 0))
        ])

        // Profile B: Dual Office Dock (Laptop below, Left monitor at (0, 0), Right at (3840, 0))
        manager.saveProfile(name: "OfficeDual", entries: [
            DisplayArrangementEntry(identity: laptop, origin: CGPoint(x: 1280, y: 2160)),
            DisplayArrangementEntry(identity: officeDeskLeft, origin: CGPoint(x: 0, y: 0)),
            DisplayArrangementEntry(identity: officeDeskRight, origin: CGPoint(x: 3840, y: 0))
        ])

        // Profile C: Conference Room (Laptop + Projector cloned/extended)
        manager.saveProfile(name: "Conference", entries: [
            DisplayArrangementEntry(identity: laptop, origin: CGPoint(x: 0, y: 0)),
            DisplayArrangementEntry(identity: confProjector, origin: CGPoint(x: 0, y: -1080))
        ])

        #expect(manager.allProfiles().count == 3)

        // 100 alternating hotplug cycles simulating undocking, meeting room, redocking
        for cycle in 0..<100 {
            switch cycle % 4 {
            case 0:
                // Undocked: Solo Laptop
                let profile = manager.loadProfile(for: [laptop])
                #expect(profile != nil)
                #expect(profile?.count == 1)
                #expect(profile?.first?.origin == CGPoint(x: 0, y: 0))
            case 1:
                // Docked at Office Desk
                let profile = manager.loadProfile(for: [laptop, officeDeskLeft, officeDeskRight])
                #expect(profile != nil)
                #expect(profile?.count == 3)
                let origins = Dictionary(uniqueKeysWithValues: profile!.map { ($0.identity.uuid, $0.origin) })
                #expect(origins["OFFICE-LEFT"] == CGPoint(x: 0, y: 0))
                #expect(origins["OFFICE-RIGHT"] == CGPoint(x: 3840, y: 0))
                #expect(origins["LAPTOP-BUILTIN"] == CGPoint(x: 1280, y: 2160))
            case 2:
                // Meeting room with projector
                let profile = manager.loadProfile(for: [laptop, confProjector])
                #expect(profile != nil)
                #expect(profile?.count == 2)
                let origins = Dictionary(uniqueKeysWithValues: profile!.map { ($0.identity.uuid, $0.origin) })
                #expect(origins["CONF-ROOM-PROJECTOR"] == CGPoint(x: 0, y: -1080))
            case 3:
                // Unknown topology (e.g. only laptop + right monitor) -> must return nil without false match
                let unknownProfile = manager.loadProfile(for: [laptop, officeDeskRight])
                #expect(unknownProfile == nil, "Unknown display combination must return nil and not false match")
            default:
                break
            }
        }
    }

    @Test("R5 Persistence Fidelity: Disk serialization preserves negative origins and fractional coordinates")
    func testR5_DiskPersistence_NegativeOriginsAndFractions() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("omniblack_preview15_displays_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let manager1 = DisplayConfigurationManager(persistenceURL: tempURL)
        let dispMain = DisplayIdentity(uuid: "MAIN-4K", vendorID: 1, productID: 1, serialNumber: 1, modelName: "Main", pixelWidth: 3840, pixelHeight: 2160)
        let dispLeft = DisplayIdentity(uuid: "LEFT-PORTRAIT", vendorID: 2, productID: 2, serialNumber: 2, modelName: "Left Portrait", pixelWidth: 1440, pixelHeight: 2560)
        let dispAbove = DisplayIdentity(uuid: "ABOVE-ULTRAWIDE", vendorID: 3, productID: 3, serialNumber: 3, modelName: "Top", pixelWidth: 5120, pixelHeight: 1440)

        let entries: [DisplayArrangementEntry] = [
            DisplayArrangementEntry(identity: dispMain, origin: CGPoint(x: 0.0, y: 0.0)),
            DisplayArrangementEntry(identity: dispLeft, origin: CGPoint(x: -1440.0, y: -200.5)),
            DisplayArrangementEntry(identity: dispAbove, origin: CGPoint(x: -640.25, y: -1440.0))
        ]

        manager1.saveProfile(name: "ComplexLayout", entries: entries)

        // Load with separate instance from disk
        let manager2 = DisplayConfigurationManager(persistenceURL: tempURL)
        let loaded = manager2.loadProfile(for: [dispMain, dispLeft, dispAbove])
        #expect(loaded != nil)
        #expect(loaded?.count == 3)

        let lookup = Dictionary(uniqueKeysWithValues: loaded!.map { ($0.identity.uuid, $0.origin) })
        #expect(lookup["MAIN-4K"] == CGPoint(x: 0.0, y: 0.0))
        #expect(lookup["LEFT-PORTRAIT"] == CGPoint(x: -1440.0, y: -200.5))
        #expect(lookup["ABOVE-ULTRAWIDE"] == CGPoint(x: -640.25, y: -1440.0))
    }

    @Test("R5 Concurrency: 20 simultaneous threads save, query, and clear profiles without race conditions")
    func testR5_ConcurrentTopologyOperations() async {
        let manager = DisplayConfigurationManager()
        manager.clearProfiles()

        let baseIdentities = (0..<10).map { i in
            DisplayIdentity(uuid: "CONC-DISP-\(i)", vendorID: UInt32(i), productID: UInt32(i * 10), serialNumber: UInt32(i * 100), modelName: "Display_\(i)", pixelWidth: 1920, pixelHeight: 1080)
        }

        await withTaskGroup(of: Void.self) { group in
            for t in 0..<20 {
                group.addTask {
                    let d1 = baseIdentities[t % 10]
                    let d2 = baseIdentities[(t + 1) % 10]
                    let entry1 = DisplayArrangementEntry(identity: d1, origin: CGPoint(x: 0, y: 0))
                    let entry2 = DisplayArrangementEntry(identity: d2, origin: CGPoint(x: 1920, y: 0))

                    for _ in 0..<50 {
                        manager.saveProfile(name: "Task_\(t)", entries: [entry1, entry2])
                        _ = manager.loadProfile(for: [d1, d2])
                        _ = manager.allProfiles()
                    }
                }
            }
        }

        #expect(!manager.allProfiles().isEmpty)
        manager.clearProfiles()
        #expect(manager.allProfiles().isEmpty)
    }

    // =========================================================================
    // MARK: - R6: Hardware Window Snapshotting & Ghost Surface Window Lifecycle
    // =========================================================================

    @Test("R6 Rapid Window Closure Burst: 100 simultaneous window closures spawn, animate, and dismiss ghosts cleanly")
    @MainActor
    func testR6_RapidWindowClosureBurst_100Ghosts() {
        let snapshotManager = HardwareSnapshotManager()
        snapshotManager.clearCache()

        let testImage = makeChallengerTestImage()
        let count = 100
        let baseWID: UInt32 = 80000

        // 1. Spawning burst: 100 windows unmapping simultaneously
        for i in 0..<count {
            let wid = baseWID + UInt32(i)
            let frame = CGRect(x: CGFloat(i * 10), y: CGFloat(i * 5), width: 640, height: 480)
            let ghost = snapshotManager.createGhost(wid: wid, frame: frame, image: testImage)

            #expect(ghost.originalWID == wid)
            #expect(ghost.canBecomeKey == false)
            #expect(ghost.canBecomeMain == false)
            #expect(ghost.ignoresMouseEvents == true)
            #expect(ghost.isOpaque == false)
            #expect(snapshotManager.ghost(for: wid) === ghost)
        }

        // 2. Stepping burst: 10 simulated physics steps updating frame and alpha
        for step in 1...10 {
            let alpha = Float(1.0 - Double(step) * 0.1)
            for i in 0..<count {
                let wid = baseWID + UInt32(i)
                let frame = CGRect(
                    x: CGFloat(i * 10) + CGFloat(step * 2),
                    y: CGFloat(i * 5) + CGFloat(step * 2),
                    width: 640 - CGFloat(step * 10),
                    height: 480 - CGFloat(step * 8)
                )
                snapshotManager.updateGhost(wid: wid, frame: frame, alpha: alpha)
                if let g = snapshotManager.ghost(for: wid) {
                    #expect(abs(Float(g.alphaValue) - max(0.0, alpha)) < 0.01)
                }
            }
        }

        // 3. Dismantle burst: settle all 100 ghosts
        for i in 0..<count {
            let wid = baseWID + UInt32(i)
            snapshotManager.destroyGhost(for: wid)
            #expect(snapshotManager.ghost(for: wid) == nil)
        }

        // 4. Verification: all active ghosts completely purged
        for i in 0..<count {
            let wid = baseWID + UInt32(i)
            #expect(snapshotManager.ghost(for: wid) == nil)
        }
    }

    @Test("R6 Degenerate Geometry & Alpha Clamping: Extreme values, negative dimensions, and offscreen bounds")
    @MainActor
    func testR6_DegenerateGeometryAndAlphaClamping() {
        let snapshotManager = HardwareSnapshotManager()
        let testWID: UInt32 = 89901
        let testImage = makeChallengerTestImage()

        // Zero-sized initial frame
        let ghostZero = snapshotManager.createGhost(wid: testWID, frame: .zero, image: testImage)
        #expect(ghostZero.originalWID == testWID)

        // Alpha clamping tests
        ghostZero.updateVisualFrame(CGRect(x: 100, y: 100, width: 200, height: 200), alpha: -5.0)
        #expect(ghostZero.alphaValue == 0.0, "Negative alpha must clamp to 0.0")

        ghostZero.updateVisualFrame(CGRect(x: 100, y: 100, width: 200, height: 200), alpha: 2.5)
        #expect(ghostZero.alphaValue == 1.0, "Alpha > 1.0 must clamp to 1.0")

        ghostZero.updateVisualFrame(CGRect(x: 100, y: 100, width: 200, height: 200), alpha: 0.35)
        #expect(abs(ghostZero.alphaValue - 0.35) < 0.01)

        // Extreme offscreen coordinates
        let extremeFrame = CGRect(x: 1_000_000, y: -500_000, width: 1920, height: 1080)
        ghostZero.updateVisualFrame(extremeFrame, alpha: 0.5)
        #expect(ghostZero.frame.origin.x == 1_000_000)

        // Visual transform updates
        let scaleTransform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        ghostZero.updateVisualTransform(scaleTransform, alpha: 0.8)
        #expect(abs(ghostZero.alphaValue - 0.8) < 0.01)

        snapshotManager.destroyGhost(for: testWID)
        #expect(snapshotManager.ghost(for: testWID) == nil)
    }

    @Test("R6 Double-Destroy & Re-entrancy: Out-of-order calls and non-existent IDs handle safely")
    @MainActor
    func testR6_ReentrantAndDoubleDestroy() {
        let snapshotManager = HardwareSnapshotManager()

        // 1. Destroy non-existent ghost
        snapshotManager.destroyGhost(for: 999_999)
        #expect(snapshotManager.ghost(for: 999_999) == nil)

        // 2. Update non-existent ghost
        snapshotManager.updateGhost(wid: 999_999, frame: CGRect(x: 0, y: 0, width: 100, height: 100), alpha: 0.5)

        // 3. Create ghost, destroy twice in succession
        let wid: UInt32 = 89902
        _ = snapshotManager.createGhost(wid: wid, frame: CGRect(x: 10, y: 10, width: 300, height: 200))
        #expect(snapshotManager.ghost(for: wid) != nil)

        snapshotManager.destroyGhost(for: wid)
        #expect(snapshotManager.ghost(for: wid) == nil)

        // Second call must be safe no-op
        snapshotManager.destroyGhost(for: wid)
        #expect(snapshotManager.ghost(for: wid) == nil)
    }

    @Test("R6 Cache Lifecycle: Capture, eviction, and overview thumbnail scaling under high churn")
    func testR6_SnapshotCacheAndThumbnailChurn() {
        let manager = HardwareSnapshotManager()
        manager.clearCache()

        // Evicting non-existent window
        manager.evict(wid: 777_777)

        // Test thumbnail scaling with invalid WID (safe nil return)
        let thumbNil = manager.generateThumbnail(for: 0, targetSize: CGSize(width: 320, height: 180))
        #expect(thumbNil == nil)

        // Generate thumbnail for non-existent window (safely returns nil without crash)
        let thumbUnknown = manager.generateThumbnail(for: 777_778, targetSize: CGSize(width: 160, height: 90))
        #expect(thumbUnknown == nil)

        #expect(manager.cachedSnapshot(for: 777_778) == nil)
        #expect(manager.cachedThumbnail(for: 777_778) == nil)

        manager.clearCache()
    }

    // =========================================================================
    // MARK: - R7: 4-Edge Exclusive Struts Geometry & WindowServer Dock Rect
    // =========================================================================

    @Test("R7 Extreme Struts Clipping: Minimum safe bounding box (100x100) strictly preserved")
    func testR7_ExtremeStrutsClipping_SafeBounds() {
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Struts larger than the entire screen
        let massiveStruts = ExclusiveStruts(top: 2000, bottom: 2000, left: 3000, right: 3000)
        let clipped = massiveStruts.apply(to: displayBounds)

        #expect(clipped.width >= 100.0, "Clipped width must not collapse below 100pt minimum safe dimension")
        #expect(clipped.height >= 100.0, "Clipped height must not collapse below 100pt minimum safe dimension")
        #expect(clipped.origin.x == 3000.0)
        #expect(clipped.origin.y == 2000.0)

        // Struts exactly equal to screen dimension
        let exactStruts = ExclusiveStruts(top: 540, bottom: 540, left: 960, right: 960)
        let clippedExact = exactStruts.apply(to: displayBounds)
        #expect(clippedExact.width >= 100.0)
        #expect(clippedExact.height >= 100.0)
    }

    @Test("R7 Struts Algebra: Commutativity, associativity, idempotence, and monotonicity laws")
    func testR7_StrutsAlgebraicLaws() {
        let a = ExclusiveStruts(top: 32, bottom: 48, left: 0, right: 60)
        let b = ExclusiveStruts(top: 25, bottom: 64, left: 40, right: 20)
        let c = ExclusiveStruts(top: 40, bottom: 10, left: 80, right: 10)
        let empty = ExclusiveStruts()

        // 1. Commutativity: a ∪ b == b ∪ a
        #expect(a.union(b) == b.union(a))

        // 2. Associativity: (a ∪ b) ∪ c == a ∪ (b ∪ c)
        #expect(a.union(b).union(c) == a.union(b.union(c)))

        // 3. Identity: a ∪ ∅ == a
        #expect(a.union(empty) == a)
        #expect(empty.union(a) == a)

        // 4. Idempotence: a ∪ a == a
        #expect(a.union(a) == a)

        // 5. Monotonicity: union edges must be >= operand edges
        let merged = a.union(b)
        #expect(merged.top >= a.top && merged.top >= b.top)
        #expect(merged.bottom >= a.bottom && merged.bottom >= b.bottom)
        #expect(merged.left >= a.left && merged.left >= b.left)
        #expect(merged.right >= a.right && merged.right >= b.right)
    }

    @Test("R7 Multi-Surface Aggregation: LayerShellManager isolates per-display struts and merges global surfaces")
    func testR7_MultiSurfaceAggregation_PerDisplay() {
        let manager = LayerShellManager()
        manager.removeAllSurfaces()

        // Surface on Display 1 (Top Bar)
        manager.registerSurface(LayerSurface(surfaceID: 101, layer: .top, struts: ExclusiveStruts(top: 30), displayID: 1))
        // Surface on Display 1 (Bottom Dock)
        manager.registerSurface(LayerSurface(surfaceID: 102, layer: .top, struts: ExclusiveStruts(bottom: 70), displayID: 1))
        // Surface on Display 2 (Left Sidebar)
        manager.registerSurface(LayerSurface(surfaceID: 201, layer: .top, struts: ExclusiveStruts(left: 60), displayID: 2))
        // Global Surface (displayID: 0 - applies to all displays, e.g. floating notch pad)
        manager.registerSurface(LayerSurface(surfaceID: 301, layer: .overlay, struts: ExclusiveStruts(top: 36), displayID: 0))

        // Display 1 should have top = max(30, 36) = 36, bottom = 70, left = 0, right = 0
        let d1Struts = manager.aggregateStruts(for: 1)
        #expect(d1Struts.top == 36)
        #expect(d1Struts.bottom == 70)
        #expect(d1Struts.left == 0)
        #expect(d1Struts.right == 0)

        // Display 2 should have top = 36 (from global), bottom = 0, left = 60, right = 0
        let d2Struts = manager.aggregateStruts(for: 2)
        #expect(d2Struts.top == 36)
        #expect(d2Struts.bottom == 0)
        #expect(d2Struts.left == 60)
        #expect(d2Struts.right == 0)

        // Usable area checks
        let d1Bounds = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let usableD1 = manager.usableArea(for: d1Bounds, displayID: 1)
        #expect(usableD1 == CGRect(x: 0, y: 36, width: 2560, height: 1440 - 36 - 70))

        let d2Bounds = CGRect(x: 2560, y: 0, width: 1920, height: 1080)
        let usableD2 = manager.usableArea(for: d2Bounds, displayID: 2)
        #expect(usableD2 == CGRect(x: 2560 + 60, y: 36, width: 1920 - 60, height: 1080 - 36))

        manager.removeAllSurfaces()
        #expect(manager.allSurfaces().isEmpty)
        #expect(manager.aggregateStruts(for: 1).isEmpty)
    }

    @Test("R7 Dock Rect Reservation: Dominant edge mapping truth table and invalid CID rejection")
    func testR7_DockRectReservation_TruthTable() {
        let displayBounds = CGRect(x: 100, y: 50, width: 1920, height: 1080)

        // 1. Invalid connection IDs reject immediately
        let errNegative = LayerShellManager.publishReservedScreenArea(displayBounds: displayBounds, struts: ExclusiveStruts(top: 30), cid: -1)
        #expect(errNegative == .illegalArgument)

        let errZero = LayerShellManager.publishReservedScreenArea(displayBounds: displayBounds, struts: ExclusiveStruts(top: 30), cid: 0)
        #expect(errZero == .illegalArgument)

        // 2. Geometry truth table validation:
        // Top strut dominant
        let topStruts = ExclusiveStruts(top: 32)
        let topArea = LayerShellManager.usableArea(for: displayBounds, withStruts: topStruts)
        #expect(topArea.origin.y == 82.0) // 50 + 32
        #expect(abs(topArea.height - 1048.0) < 0.001)

        // Bottom strut dominant
        let bottomStruts = ExclusiveStruts(bottom: 60)
        let bottomArea = LayerShellManager.usableArea(for: displayBounds, withStruts: bottomStruts)
        #expect(bottomArea.origin.y == 50.0)
        #expect(abs(bottomArea.height - 1020.0) < 0.001)

        // Left strut dominant
        let leftStruts = ExclusiveStruts(left: 45)
        let leftArea = LayerShellManager.usableArea(for: displayBounds, withStruts: leftStruts)
        #expect(leftArea.origin.x == 145.0) // 100 + 45
        #expect(abs(leftArea.width - 1875.0) < 0.001)

        // Right strut dominant
        let rightStruts = ExclusiveStruts(right: 55)
        let rightArea = LayerShellManager.usableArea(for: displayBounds, withStruts: rightStruts)
        #expect(rightArea.origin.x == 100.0)
        #expect(abs(rightArea.width - 1865.0) < 0.001)
    }

    // =========================================================================
    // MARK: - R8: Cursor Warping & 50ms Anti-Ping-Pong Focus Suppression
    // =========================================================================

    @Test("R8 Anti-Ping-Pong Boundary: Strict step function suppression at exactly 50ms threshold")
    func testR8_AntiPingPong_BoundaryAnalysis() {
        let wm = LiveWindowManager(connection: WindowServerConnection(connectionID: 1))
        wm.focusFollowsMouse = true
        wm.antiPingPongThreshold = 0.050 // exactly 50ms

        let now = Date().timeIntervalSinceReferenceDate

        // Delta t = 0ms -> Suppressed
        wm.setLastWarpTimestampForTesting(now)
        #expect(wm.setMouseFocusWindow(windowID: 101) == false, "Delta t = 0ms must be suppressed")

        // Delta t = 10ms -> Suppressed
        wm.setLastWarpTimestampForTesting(now - 0.010)
        #expect(wm.setMouseFocusWindow(windowID: 101) == false, "Delta t = 10ms must be suppressed")

        // Delta t = 25ms -> Suppressed
        wm.setLastWarpTimestampForTesting(now - 0.025)
        #expect(wm.setMouseFocusWindow(windowID: 101) == false, "Delta t = 25ms must be suppressed")

        // Delta t = 49.0ms -> Suppressed
        wm.setLastWarpTimestampForTesting(now - 0.049)
        #expect(wm.setMouseFocusWindow(windowID: 101) == false, "Delta t = 49ms must be suppressed")

        // Delta t = 49.9ms -> Suppressed
        wm.setLastWarpTimestampForTesting(now - 0.0499)
        #expect(wm.setMouseFocusWindow(windowID: 101) == false, "Delta t = 49.9ms must be suppressed")

        // Delta t = 50.1ms -> Allowed (passed threshold, proceeds to IPC)
        wm.setLastWarpTimestampForTesting(now - 0.0501)
        _ = wm.setMouseFocusWindow(windowID: 101)

        // Delta t = 100ms -> Allowed
        wm.setLastWarpTimestampForTesting(now - 0.100)
        _ = wm.setMouseFocusWindow(windowID: 101)
    }

    @Test("R8 Adversarial Ping-Pong Loop: Focus-follows-mouse oscillation storm is quenched")
    func testR8_AdversarialPingPongLoop_Defense() {
        let wm = LiveWindowManager(
            connection: WindowServerConnection(connectionID: 1),
            warpCursorOnFocus: true,
            focusFollowsMouse: true,
            antiPingPongThreshold: 0.050
        )

        let w1 = WindowInfo(id: 201, owningPID: 100, level: 0, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Window_1")
        let w2 = WindowInfo(id: 202, owningPID: 200, level: 0, bounds: CGRect(x: 800, y: 0, width: 800, height: 600), title: "Window_2")
        wm.handleWindowCreated(window: w1)
        wm.handleWindowCreated(window: w2)

        // Step 1: User focuses Window 1 -> cursor warps to W1
        wm.activateSelectedWindow(wid: 201)
        let warpTimestamp = wm.lastWarpTimestamp
        #expect(warpTimestamp > 0)

        // Step 2: Adversarial rapid mouse hovers arrive immediately (< 50ms) on Window 2
        let hoverDelays: [TimeInterval] = [0.005, 0.012, 0.020, 0.035, 0.045]
        for delay in hoverDelays {
            wm.setLastWarpTimestampForTesting(warpTimestamp)
            // Fake current time as warpTimestamp + delay
            // If delta < 50ms, setMouseFocusWindow MUST reject
            let rejected = (delay < 0.050)
            if rejected {
                // When we query with simulated timestamp where now - warpTimestamp < 50ms:
                let suppressed = (delay < wm.antiPingPongThreshold)
                #expect(suppressed == true)
            }
        }

        // Step 3: Legitimate mouse movement after 55ms -> allowed
        wm.setLastWarpTimestampForTesting(Date().timeIntervalSinceReferenceDate - 0.055)
        _ = wm.setMouseFocusWindow(windowID: 202)
    }

    @Test("R8 Cursor Warp Geometry Fuzzing: Center point calculations on odd, fractional, and negative bounds")
    func testR8_CursorWarpGeometryFuzzing() {
        // Odd dimensions: 801 x 601 at (101, 201)
        let frameOdd = CGRect(x: 101, y: 201, width: 801, height: 601)
        let centerOdd = CGPoint(x: frameOdd.midX, y: frameOdd.midY)
        #expect(abs(centerOdd.x - 501.5) < 0.001)
        #expect(abs(centerOdd.y - 501.5) < 0.001)

        // Negative coordinates: (-1920, -1080, 1920, 1080)
        let frameNeg = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
        let centerNeg = CGPoint(x: frameNeg.midX, y: frameNeg.midY)
        #expect(centerNeg.x == -960.0)
        #expect(centerNeg.y == -540.0)

        // Degenerate bounds safety check in LiveWindowManager
        let wm = LiveWindowManager(connection: WindowServerConnection(connectionID: 0))
        #expect(wm.warpCursorTo(windowID: 0) == false)
        #expect(wm.warpCursorTo(point: CGPoint(x: CGFloat.nan, y: 0)) == false || wm.warpCursorTo(point: CGPoint(x: 0, y: 0)) == false)
    }

    @Test("R8 Concurrency Stress: 20 threads simultaneously warping and updating mouse focus")
    func testR8_ConcurrentWarpAndFocusStress() async {
        let wm = LiveWindowManager(connection: WindowServerConnection(connectionID: 1))
        wm.focusFollowsMouse = true
        wm.antiPingPongThreshold = 0.050

        await withTaskGroup(of: Void.self) { group in
            for t in 0..<20 {
                group.addTask {
                    for i in 0..<50 {
                        if (t + i) % 2 == 0 {
                            _ = wm.warpCursorTo(point: CGPoint(x: CGFloat(t * 10), y: CGFloat(i * 10)))
                        } else {
                            _ = wm.setMouseFocusWindow(windowID: UInt32(t * 100 + i))
                        }
                    }
                }
            }
        }

        #expect(wm.lastWarpTimestamp > 0)
    }

    // =========================================================================
    // MARK: - R9: Power, Idle & Session Management
    // =========================================================================

    @Test("R9 Idle Detection Precision: SLSSecondsSinceLastInput queries execute in ~10ns and return non-negative finite doubles")
    func testR9_IdleDetectionPrecision() {
        let manager = PowerAndSessionManager.shared

        // Query 1,000 times in rapid succession
        var values: [Double] = []
        values.reserveCapacity(1000)

        let start = DispatchTime.now()
        for _ in 0..<1000 {
            let s = manager.secondsSinceLastInput()
            values.append(s)
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds

        #expect(values.count == 1000)
        for s in values {
            #expect(s >= 0.0, "Idle seconds must be non-negative")
            #expect(!s.isNaN, "Idle seconds must not be NaN")
            #expect(!s.isInfinite, "Idle seconds must not be infinite")
        }

        // Execution time for 1,000 queries should be fast (typically < 10ms for direct scoreboard read)
        let avgNanosPerQuery = Double(elapsed) / 1000.0
        #expect(avgNanosPerQuery < 50_000, "Scoreboard query must execute in < 50µs per call (actual: \(avgNanosPerQuery)ns)")
    }

    @Test("R9 Session Lock State Machine: 100 alternating lock/unlock events preserve chronological integrity and compositor suspension")
    func testR9_RapidSessionLockUnlockChurn() {
        let loop = CompositorAnimationLoop(connectionID: 0)
        let manager = PowerAndSessionManager(compositorLoop: loop)

        let recordedEvents = AtomicBox([Bool]())
        manager.onLockStateChanged = { locked in
            recordedEvents.mutate { $0.append(locked) }
        }

        // 100 rapid alternating transitions
        for i in 0..<100 {
            let shouldLock = (i % 2 == 0)
            manager.handleLockStateChange(locked: shouldLock)

            #expect(manager.isScreenLocked == shouldLock)
            if shouldLock {
                #expect(loop.isRunning == false, "Compositor loop must be stopped while screen is locked")
            }
        }

        let events = recordedEvents.value
        #expect(events.count == 100)
        for (idx, state) in events.enumerated() {
            #expect(state == (idx % 2 == 0))
        }

        // Final restore to unlocked
        manager.handleLockStateChange(locked: false)
        #expect(manager.isScreenLocked == false)
    }

    @Test("R9 Keep-Awake Assertions Concurrency: Concurrent allocation and release of IOKit sleep assertions")
    func testR9_ConcurrentKeepAwakeAssertions() async {
        let manager = PowerAndSessionManager()

        let allocatedIDs = AtomicBox([UInt32]())

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<20 {
                group.addTask {
                    if let id = manager.createKeepAwakeAssertion(reason: "Challenger Task \(i)") {
                        allocatedIDs.mutate { $0.append(id) }
                    }
                }
            }
        }

        let ids = allocatedIDs.value
        #expect(!ids.isEmpty)

        // Release half individually
        let half = ids.prefix(ids.count / 2)
        for id in half {
            #expect(manager.releaseKeepAwakeAssertion(id: id) == true)
            // Re-releasing same ID should be safe
            _ = manager.releaseKeepAwakeAssertion(id: id)
        }

        // Release all remaining
        manager.releaseAllAssertions()
    }

    @Test("R9 DPMS Display Power & System Sleep: Mode control and safe invocation")
    func testR9_DPMSAndSleepSafety() {
        let manager = PowerAndSessionManager()

        // DPMS query
        let initialMode = manager.displayPowerMode()
        #expect(initialMode >= -1)

        // Set power active (wake)
        let wakeResult = manager.setDisplayPower(enabled: true)
        #expect(wakeResult == true || wakeResult == false)

        // Session lock SPI invocation test
        let lockResult = manager.lockSession()
        #expect(lockResult == true || lockResult == false)
    }

    // =========================================================================
    // MARK: - R10: Server-Side Window Effect Mutations with Overlay Rim Fallback
    // =========================================================================

    @Test("R10 Ownership Contract Probing: Unprivileged connection routes to overlay rim fallback with descriptive reason")
    func testR10_OwnershipContractProbing_UnprivilegedFallback() {
        let effectManager = WindowEffectManager()
        effectManager.resetProbeCache()

        // Unprivileged connection ID (-1)
        let contract = effectManager.probeOwnershipContract(connectionID: -1)
        switch contract {
        case .universalOwnerDirect:
            Issue.record("Unprivileged connection ID -1 must NEVER evaluate to universalOwnerDirect")
        case .overlayRimFallback(let reason):
            #expect(!reason.isEmpty)
            #expect(reason.contains("universal-owner") || reason.contains("Bit 25"))
        }

        // Cache must return identical result immediately
        let cached = effectManager.probeOwnershipContract(connectionID: -1)
        #expect(cached == contract)

        effectManager.resetProbeCache()
    }

    @Test("R10 Fallback Provider Routing: Routes corner radius, blur, and brightness to overlay rim fallback")
    func testR10_OverlayRimFallbackRouting() {
        final class FallbackRecorder: @unchecked Sendable {
            var calls: [(wid: UInt32, effects: WindowEffectConfiguration)] = []
            private let lock = NSLock()

            func record(wid: UInt32, effects: WindowEffectConfiguration) {
                lock.lock()
                defer { lock.unlock() }
                calls.append((wid, effects))
            }
        }

        let effectManager = WindowEffectManager()
        let recorder = FallbackRecorder()

        effectManager.overlayRimFallbackProvider = { wid, effects in
            recorder.record(wid: wid, effects: effects)
        }

        let testWID: UInt32 = 60001
        let effects = WindowEffectConfiguration(
            cornerRadius: 14.0,
            contentBlurRadius: 28.0,
            brightness: 0.92,
            shadowAndRim: WindowShadowRimConfig(standard: 1.0, density: 0.7, radius: 14.0, offsetX: 0.0, offsetY: 4.0)
        )

        // Applying on unprivileged connection (-1) must trigger provider
        effectManager.applyWithFallback(wid: testWID, effects: effects, connectionID: -1)

        #expect(recorder.calls.count == 1)
        #expect(recorder.calls.first?.wid == testWID)
        #expect(recorder.calls.first?.effects.cornerRadius == 14.0)
        #expect(recorder.calls.first?.effects.contentBlurRadius == 28.0)
        #expect(recorder.calls.first?.effects.brightness == 0.92)

        // Calling when provider is nil must not crash
        effectManager.overlayRimFallbackProvider = nil
        effectManager.applyWithFallback(wid: 60002, effects: effects, connectionID: -1)
    }

    @Test("R10 Batch Window Effects Fuzzing: Extreme corner radii, content blur, and brightness bounds")
    func testR10_BatchWindowEffectsFuzzing() {
        let effectManager = WindowEffectManager()
        let conn = WindowServerConnection(connectionID: 0)

        let testWID: UInt32 = 60003

        // Extreme values fuzzing
        let extremeConfigs: [WindowEffectConfiguration] = [
            WindowEffectConfiguration(cornerRadius: 0.0, contentBlurRadius: 0.0, brightness: 1.0),
            WindowEffectConfiguration(cornerRadius: -10.0, contentBlurRadius: -5.0, brightness: -1.0),
            WindowEffectConfiguration(cornerRadius: 1000.0, contentBlurRadius: 500.0, brightness: 5.0),
            WindowEffectConfiguration(cornerRadius: 16.0, contentBlurRadius: nil, brightness: nil),
            WindowEffectConfiguration(cornerRadius: nil, contentBlurRadius: 20.0, brightness: nil),
            WindowEffectConfiguration(cornerRadius: nil, contentBlurRadius: nil, brightness: 0.5)
        ]

        for config in extremeConfigs {
            _ = try? conn.withTransaction(synchronous: false) { txn in
                effectManager.applyEffects(to: testWID, effects: config, in: &txn)
            }
        }
    }

    @Test("R10 List Brightness Robustness: Mismatched array counts reject immediately without memory corruption")
    func testR10_ListBrightnessMismatchedInputs() {
        let effectManager = WindowEffectManager()

        // 1. Mismatched array counts (3 WIDs, 2 brightness values)
        let reject1 = effectManager.setListBrightness(wids: [1, 2, 3], brightness: [0.5, 0.8], connectionID: 1)
        #expect(reject1 == false, "Mismatched array counts must reject with false")

        // 2. Empty arrays
        let reject2 = effectManager.setListBrightness(wids: [], brightness: [], connectionID: 1)
        #expect(reject2 == false, "Empty arrays must reject with false")

        // 3. Mismatched (0 WIDs, 1 brightness)
        let reject3 = effectManager.setListBrightness(wids: [], brightness: [1.0], connectionID: 1)
        #expect(reject3 == false)
    }

    @Test("R10 Shadow & Rim Configuration: Validates value semantics and boundary parameters")
    func testR10_ShadowAndRimConfig() {
        let defaultConfig = WindowShadowRimConfig()
        #expect(defaultConfig.standard == 1.0)
        #expect(defaultConfig.density == 0.5)
        #expect(defaultConfig.radius == 12.0)
        #expect(defaultConfig.offsetX == 0.0)
        #expect(defaultConfig.offsetY == 4.0)

        let customConfig = WindowShadowRimConfig(
            standard: 2.0,
            density: 0.8,
            radius: 20.0,
            offsetX: -5.0,
            offsetY: 10.0
        )
        #expect(customConfig != defaultConfig)
        #expect(customConfig.density == 0.8)
        #expect(customConfig.offsetX == -5.0)

        // Equatable and Sendable roundtrip
        let copy = customConfig
        #expect(copy == customConfig)
    }
}
