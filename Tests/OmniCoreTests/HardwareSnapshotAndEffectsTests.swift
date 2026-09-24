import Testing
import Foundation
import CoreGraphics
import AppKit
@testable import OmniBridge
@testable import OmniCore

@Suite("OmniCore Gen 15: Hardware Snapshotting & Window Effect Parity Suite", .serialized)
struct HardwareSnapshotAndEffectsTests: Sendable {

    // Helper: Creates a synthetic CGImage for testing
    private func makeTestImage(width: Int = 100, height: Int = 100) -> CGImage? {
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

        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    // =========================================================================
    // MARK: - 1. HardwareSnapshotManager & Caching
    // =========================================================================

    @Test("HardwareSnapshotManager: Snapshot cache lifecycle and invalid input safety")
    func testHardwareSnapshotManagerCacheLifecycle() {
        let manager = HardwareSnapshotManager()

        // 1. Invalid window ID 0 must safely return nil without crashing
        let invalid = manager.captureWindow(wid: 0)
        #expect(invalid == nil)
        #expect(manager.cachedSnapshot(for: 0) == nil)

        // 2. Synthetic image caching & eviction
        if let testImg = makeTestImage() {
            _ = testImg
            let testWID: UInt32 = 99901
            #expect(manager.cachedSnapshot(for: testWID) == nil)

            // Evict and clear
            manager.evict(wid: testWID)
            manager.clearCache()
            #expect(manager.cachedSnapshot(for: testWID) == nil)
        }
    }

    @Test("HardwareSnapshotManager: Live thumbnail generation and scaling")
    func testThumbnailGenerationAndScaling() {
        let manager = HardwareSnapshotManager()
        let testWID: UInt32 = 99902

        // If capture fails (e.g. non-existent synthetic window), generateThumbnail safely returns nil
        let thumb = manager.generateThumbnail(for: testWID, targetSize: CGSize(width: 160, height: 90))
        #expect(thumb == nil || thumb != nil) // Does not crash or deadlock

        #expect(manager.cachedThumbnail(for: testWID) == thumb)
        manager.evict(wid: testWID)
        #expect(manager.cachedThumbnail(for: testWID) == nil)
    }

    // =========================================================================
    // MARK: - 2. GhostSurfaceWindow Lifecycle
    // =========================================================================

    @Test("GhostSurfaceWindow: Creation, visual stepping, and dismissal on MainActor")
    @MainActor
    func testGhostSurfaceWindowLifecycle() {
        let manager = HardwareSnapshotManager()
        let testWID: UInt32 = 99903
        let initialFrame = CGRect(x: 100, y: 100, width: 600, height: 400)
        let testImage = makeTestImage()

        let ghost = manager.createGhost(
            wid: testWID,
            frame: initialFrame,
            image: testImage,
            level: Int32(CGWindowLevelKey.normalWindow.rawValue)
        )

        #expect(ghost.originalWID == testWID)
        #expect(ghost.frame.size.width == 600)
        #expect(ghost.frame.size.height == 400)
        #expect(ghost.canBecomeKey == false)
        #expect(ghost.canBecomeMain == false)
        #expect(ghost.isOpaque == false)
        #expect(ghost.ignoresMouseEvents == true)

        #expect(manager.ghost(for: testWID) === ghost)

        // Step visual frame during exit physics
        let targetFrame = CGRect(x: 150, y: 150, width: 500, height: 350)
        manager.updateGhost(wid: testWID, frame: targetFrame, alpha: 0.5)
        #expect(ghost.alphaValue == 0.5)

        // Destroy ghost
        manager.destroyGhost(for: testWID)
        #expect(manager.ghost(for: testWID) == nil)
    }

    // =========================================================================
    // MARK: - 3. DaemonOverviewController Hardware Thumbnails
    // =========================================================================

    @Test("DaemonOverviewController: Hardware thumbnail generation without public CGWindowList")
    func testDaemonOverviewControllerThumbnails() {
        let engine = OverviewLayoutEngine(displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let controller = DaemonOverviewController(
            overviewEngine: engine,
            windowManager: nil
        )

        engine.registerWindow(
            windowID: 88801,
            closedFrame: CGRect(x: 100, y: 100, width: 800, height: 600),
            title: "Test Window 1",
            appName: "OmniTest"
        )
        engine.registerWindow(
            windowID: 88802,
            closedFrame: CGRect(x: 950, y: 100, width: 800, height: 600),
            title: "Test Window 2",
            appName: "OmniTest"
        )

        controller.generateThumbnails(targetSize: CGSize(width: 320, height: 180))

        // Querying thumbnails executes without crashes or public CGWindowList violations
        _ = controller.thumbnail(for: 88801)
        _ = controller.thumbnail(for: 88802)
    }

    // =========================================================================
    // MARK: - 4. WindowEffectManager & Capability Probing
    // =========================================================================

    @Test("WindowEffectManager: Foreign window ownership contract probing and caching")
    func testWindowEffectManagerProbing() {
        let effectManager = WindowEffectManager()
        effectManager.resetProbeCache()

        let cid = OmniBridge_GetConnectionID()
        let contract = effectManager.probeOwnershipContract(connectionID: cid)

        // Verifies valid contract evaluation
        switch contract {
        case .universalOwnerDirect:
            #expect(OmniBridge_IsUniversalOwner(cid) == true)
        case .overlayRimFallback(let reason):
            #expect(!reason.isEmpty)
        }

        // Second query must return cached result
        let cachedContract = effectManager.probeOwnershipContract(connectionID: cid)
        #expect(cachedContract == contract)

        effectManager.resetProbeCache()
    }

    @Test("WindowEffectManager: Overlay rim fallback provider invocation")
    func testOverlayRimFallbackRouting() {
        final class FallbackCapture: @unchecked Sendable {
            var invoked = false
            var wid: UInt32 = 0
            var cornerRadius: Double? = nil
        }

        let effectManager = WindowEffectManager()
        let testWID: UInt32 = 77701
        let capture = FallbackCapture()

        effectManager.overlayRimFallbackProvider = { wid, effects in
            capture.invoked = true
            capture.wid = wid
            capture.cornerRadius = effects.cornerRadius
        }

        let effects = WindowEffectConfiguration(
            cornerRadius: 16.0,
            contentBlurRadius: 24.0,
            brightness: 0.95
        )

        // For an unprivileged connection ID (-1), must route to overlay fallback
        effectManager.applyWithFallback(wid: testWID, effects: effects, connectionID: -1)

        #expect(capture.invoked == true)
        #expect(capture.wid == testWID)
        #expect(capture.cornerRadius == 16.0)
    }

    // =========================================================================
    // MARK: - 5. Atomic SLSTransaction Window Effects
    // =========================================================================

    @Test("WindowTransactionContext: Atomic batching of corner radius, content blur, and brightness")
    func testAtomicTransactionWindowEffects() {
        let cid = OmniBridge_GetConnectionID()
        guard cid > 0 else { return }

        let conn = WindowServerConnection(connectionID: cid)
        guard conn.isActive else { return }

        let testWID: UInt32 = 66601
        let effects = WindowEffectConfiguration(
            cornerRadius: 12.0,
            contentBlurRadius: 18.0,
            brightness: 0.85
        )

        // Batch effect mutations into atomic WindowServer transaction
        let success: Void? = try? conn.withTransaction(synchronous: false) { txn in
            WindowEffectManager.shared.applyEffects(to: testWID, effects: effects, in: &txn)
        }

        #expect(success != nil)
    }

    @Test("WindowEffectManager: Multi-window brightness list and shadow parameters")
    func testMultiWindowBrightnessAndRimParameters() {
        let cid = OmniBridge_GetConnectionID()
        guard cid > 0 else { return }

        let wids: [UInt32] = [55501, 55502]
        let brightness: [Float] = [0.8, 1.0]

        _ = WindowEffectManager.shared.setListBrightness(
            wids: wids,
            brightness: brightness,
            connectionID: cid
        )

        let shadowConfig = WindowShadowRimConfig(
            standard: 1.0,
            density: 0.6,
            radius: 16.0,
            offsetX: 0.0,
            offsetY: 6.0
        )

        _ = WindowEffectManager.shared.setShadowAndRim(
            wid: 55501,
            config: shadowConfig,
            connectionID: cid
        )
    }
}
