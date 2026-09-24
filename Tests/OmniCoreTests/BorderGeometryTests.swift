import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Border Geometry & Clearance Tests")
struct BorderGeometryTests {

    @Test("Clearance Calculation for Retina, Standard, and 3x Displays")
    func testClearanceCalculation() {
        // Retina (scale = 2.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 2.0) == 2.5) // 5 px -> 2.5 pt
        #expect(BorderGeometry.clearance(width: 2.3, scale: 2.0) == 2.5) // ceil(4.6) = 5 -> 2.5 pt
        #expect(BorderGeometry.clearance(width: 2.0, scale: 2.0) == 2.0) // 4 px -> 2.0 pt
        #expect(BorderGeometry.clearance(width: 1.1, scale: 2.0) == 1.5) // ceil(2.2) = 3 -> 1.5 pt

        // Standard Display (scale = 1.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 1.0) == 3.0) // ceil(2.5) = 3 -> 3.0 pt
        #expect(BorderGeometry.clearance(width: 2.0, scale: 1.0) == 2.0) // 2 px -> 2.0 pt
        #expect(BorderGeometry.clearance(width: 0.5, scale: 1.0) == 1.0) // ceil(0.5) = 1 -> 1.0 pt

        // 3x Display (scale = 3.0)
        let c3 = BorderGeometry.clearance(width: 2.1, scale: 3.0)
        #expect(abs(c3 - (7.0 / 3.0)) < 1e-6) // ceil(6.3) = 7 -> 7/3 pt
    }

    @Test("Clearance Boundary and Degenerate Values")
    func testClearanceDegenerateValues() {
        #expect(BorderGeometry.clearance(width: 0.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: -2.0, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: 0.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.5, scale: -2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: .nan, scale: 2.0) == 0.0)
        #expect(BorderGeometry.clearance(width: 2.0, scale: .nan) == 0.0)
        #expect(BorderGeometry.clearance(width: .infinity, scale: 2.0) == 0.0)
    }

    @Test("Physical Pixel Rounding Snaps Edges Accurately")
    func testPixelRounding() {
        let rect = CGRect(x: 100.25, y: 150.75, width: 400.33, height: 300.66)
        let snappedRetina = rect.roundedToPhysicalPixels(scale: 2.0)

        // On scale 2.0, step is 0.5 pt
        #expect(snappedRetina.minX == 100.5) // round(200.5) = 201 -> 100.5
        #expect(snappedRetina.minY == 151.0) // round(301.5) = 302 -> 151.0
        #expect(snappedRetina.maxX == 500.5) // maxX was 500.58 -> round(1001.16) = 1001 -> 500.5
        #expect(snappedRetina.width == 400.0)
    }

    @Test("Resolve Outsets Surface Frame by Clearance and Centers Rim Layer")
    func testResolveGeometry() {
        let windowFrame = CGRect(x: 200, y: 200, width: 800, height: 600)
        let rimWidth: CGFloat = 2.5
        let scale: CGFloat = 2.0

        let resolved = BorderGeometry.resolve(windowFrame: windowFrame, rimWidth: rimWidth, scale: scale)

        // Clearance should be 2.5 pt
        #expect(resolved.clearance == 2.5)
        #expect(resolved.backingScale == 2.0)

        // Surface frame outset by 2.5 on all sides: origin (197.5, 197.5), size (805, 605)
        #expect(resolved.surfaceFrame.origin.x == 197.5)
        #expect(resolved.surfaceFrame.origin.y == 197.5)
        #expect(resolved.surfaceFrame.width == 805.0)
        #expect(resolved.surfaceFrame.height == 605.0)

        // rimLayerFrame in view-local coordinates: origin (2.5, 2.5), size (800, 600)
        #expect(resolved.rimLayerFrame.origin.x == 2.5)
        #expect(resolved.rimLayerFrame.origin.y == 2.5)
        #expect(resolved.rimLayerFrame.width == 800.0)
        #expect(resolved.rimLayerFrame.height == 600.0)
        #expect(resolved.rimBounds == resolved.rimLayerFrame)

        // Exact Cancellation: surface origin + rimLayer origin == target window origin
        #expect(resolved.surfaceFrame.origin.x + resolved.rimLayerFrame.origin.x == windowFrame.origin.x)
        #expect(resolved.surfaceFrame.origin.y + resolved.rimLayerFrame.origin.y == windowFrame.origin.y)
    }

    @Test("Resolve with Zero Rim Width Collapses to Target Window Frame")
    func testResolveZeroRimWidth() {
        let windowFrame = CGRect(x: 100, y: 100, width: 400, height: 300)
        let resolved = BorderGeometry.resolve(windowFrame: windowFrame, rimWidth: 0.0, scale: 2.0)

        #expect(resolved.clearance == 0.0)
        #expect(resolved.surfaceFrame == windowFrame)
        #expect(resolved.rimLayerFrame.origin == .zero)
        #expect(resolved.rimLayerFrame.size == windowFrame.size)
        #expect(resolved.rimBounds == resolved.rimLayerFrame)
    }

    @Test("High-DPI Multi-Display Consistency: Physical pixel product is always an exact integer")
    func testHighDPIBackingScales() {
        let scales: [CGFloat] = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0]
        let testWidths: [CGFloat] = [1.0, 1.5, 2.0, 2.5, 3.3, 4.7]

        for scale in scales {
            for width in testWidths {
                let clearance = BorderGeometry.clearance(width: width, scale: scale)
                #expect(clearance >= width)
                let pixelCount = clearance * scale
                #expect(abs(pixelCount.rounded() - pixelCount) < 1e-6, "Pixel count \(pixelCount) was not an integer at scale \(scale)")
            }
        }
    }
}

// MARK: - Dwindle Window Inset Tests

@Suite("OmniCore Gen6: Dwindle Window Inset Tests")
struct DwindleWindowInsetTests {

    @Test("Leaf rects inset by windowInset in multi-window layout")
    func testLeafRectsInsetByWindowInset() {
        var settings = DwindleSettings.default
        settings.innerGap = 10.0
        settings.outerGaps = .zero
        settings.windowInset = 3.0

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 100, level: 0, bounds: .zero, title: "W1"))
        tree.insert(window: WindowInfo(id: 2, owningPID: 100, level: 0, bounds: .zero, title: "W2"))

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        guard let r1 = solved[1], let r2 = solved[2] else {
            Issue.record("Failed to solve frames")
            return
        }

        // Expected width before inset: (1920 - 10)/2 = 955
        // After insetBy(dx: 3.0, dy: 3.0): 955 - 6 = 949
        #expect(abs(r1.width - 949.0) < 1e-5)
        #expect(abs(r2.width - 949.0) < 1e-5)
        #expect(abs(r1.origin.x - 3.0) < 1e-5)
        #expect(abs(r2.origin.x - 968.0) < 1e-5) // 955.0 + 10.0 + 3.0
        #expect(abs((r2.minX - r1.maxX) - 16.0) < 1e-5) // 10.0 + 2 * 3.0
    }

    @Test("Single window tiled with windowInset")
    func testSingleWindowTiledWithWindowInset() {
        var settings = DwindleSettings.default
        settings.singleWindowMode = .tiled
        settings.outerGap = 10.0
        settings.windowInset = 2.5

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 100, level: 0, bounds: .zero, title: "W1"))

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1000, height: 800))
        guard let r1 = solved[1] else {
            Issue.record("Failed to solve frame")
            return
        }

        // outerGap 10 + windowInset 2.5 = 12.5 origin
        #expect(abs(r1.origin.x - 12.5) < 1e-5)
        #expect(abs(r1.origin.y - 12.5) < 1e-5)
        #expect(abs(r1.width - 975.0) < 1e-5)
        #expect(abs(r1.height - 775.0) < 1e-5)
    }

    @Test("Fullscreen toggled window bypasses windowInset")
    func testFullscreenToggledWindowBypassesWindowInset() {
        var settings = DwindleSettings.default
        settings.windowInset = 3.0

        let tree = DwindleTree(settings: settings)
        tree.insert(window: WindowInfo(id: 1, owningPID: 100, level: 0, bounds: .zero, title: "W1"))
        tree.insert(window: WindowInfo(id: 2, owningPID: 100, level: 0, bounds: .zero, title: "W2"))
        _ = tree.toggleFullscreen(windowID: 1)

        let solved = tree.solve(in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        guard let r1 = solved[1] else {
            Issue.record("Failed to solve frame")
            return
        }

        #expect(r1 == CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test("LayoutEngine setWindowInset propagates to all workspace trees")
    func testLayoutEngineSetWindowInset() {
        let engine = DwindleLayoutEngine()
        _ = engine.tree(for: 1)
        _ = engine.tree(for: 2)

        engine.setWindowInset(rimWidth: 2.5, backingScale: 2.0)
        #expect(engine.settings.windowInset == 2.5)
        #expect(engine.tree(for: 1).settings.windowInset == 2.5)
        #expect(engine.tree(for: 2).settings.windowInset == 2.5)
    }
}

