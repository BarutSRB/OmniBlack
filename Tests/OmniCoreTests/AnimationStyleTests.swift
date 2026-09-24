import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore M3: Animation Style & Window Animation Geometry Suite", .serialized)
struct AnimationStyleTests: Sendable {

    // =========================================================================
    // MARK: - 1. SlideDirection Parsing & Semantics
    // =========================================================================

    @Test("SlideDirection: Parsing standard and alias strings")
    func testSlideDirectionParsing() {
        #expect(SlideDirection(parsing: "top") == .top)
        #expect(SlideDirection(parsing: "UP") == .top)
        #expect(SlideDirection(parsing: "bottom") == .bottom)
        #expect(SlideDirection(parsing: "down") == .bottom)
        #expect(SlideDirection(parsing: "left") == .left)
        #expect(SlideDirection(parsing: "right") == .right)
        #expect(SlideDirection(parsing: "auto") == .auto)
        #expect(SlideDirection(parsing: "default") == .auto)

        #expect(SlideDirection(parsing: "") == nil)
        #expect(SlideDirection(parsing: "invalid") == nil)
        #expect(SlideDirection(parsing: "diagonal") == nil)
    }

    // =========================================================================
    // MARK: - 2. AnimationStyle String Parsing & Formatting
    // =========================================================================

    @Test("AnimationStyle: Parse popin variants and percentage clamping")
    func testAnimationStylePopinParsing() {
        guard case .popin(let p1) = AnimationStyle.parse(string: "popin") else {
            Issue.record("Expected .popin")
            return
        }
        #expect(abs(p1 - 0.87) < 1e-4)

        guard case .popin(let p2) = AnimationStyle.parse(string: "popin 80%") else {
            Issue.record("Expected .popin 80%")
            return
        }
        #expect(abs(p2 - 0.8) < 1e-4)

        guard case .popin(let p3) = AnimationStyle.parse(string: "popin 0.65") else {
            Issue.record("Expected .popin 0.65")
            return
        }
        #expect(abs(p3 - 0.65) < 1e-4)

        // Percentage > 1.0 without % treated as percent
        guard case .popin(let p4) = AnimationStyle.parse(string: "popin 75") else {
            Issue.record("Expected .popin 75")
            return
        }
        #expect(abs(p4 - 0.75) < 1e-4)

        // Clamping checks: minimum 1%, maximum 100%
        guard case .popin(let pMin) = AnimationStyle.parse(string: "popin 0%") else {
            Issue.record("Expected .popin clamped min")
            return
        }
        #expect(pMin >= 0.01)

        guard case .popin(let pMax) = AnimationStyle.parse(string: "popin 150%") else {
            Issue.record("Expected .popin clamped max")
            return
        }
        #expect(pMax <= 1.0)
    }

    @Test("AnimationStyle: Parse slide and slideFade variants")
    func testAnimationStyleSlideParsing() {
        #expect(AnimationStyle.parse(string: "slide") == .slide(direction: .auto))
        #expect(AnimationStyle.parse(string: "slide auto") == .slide(direction: .auto))
        #expect(AnimationStyle.parse(string: "slide top") == .slide(direction: .top))
        #expect(AnimationStyle.parse(string: "slide up") == .slide(direction: .top))
        #expect(AnimationStyle.parse(string: "slide bottom") == .slide(direction: .bottom))
        #expect(AnimationStyle.parse(string: "slide left") == .slide(direction: .left))
        #expect(AnimationStyle.parse(string: "slide right") == .slide(direction: .right))

        #expect(AnimationStyle.parse(string: "slidefade") == .slideFade(direction: .auto))
        #expect(AnimationStyle.parse(string: "slidefade top") == .slideFade(direction: .top))
        #expect(AnimationStyle.parse(string: "slideFade bottom") == .slideFade(direction: .bottom))
        #expect(AnimationStyle.parse(string: "slidefade left") == .slideFade(direction: .left))
        #expect(AnimationStyle.parse(string: "slidefade right") == .slideFade(direction: .right))
    }

    @Test("AnimationStyle: Parse fade and gnomed")
    func testAnimationStyleFadeAndGnomedParsing() {
        #expect(AnimationStyle.parse(string: "fade") == .fade)
        #expect(AnimationStyle.parse(string: "gnomed") == .gnomed)
        #expect(AnimationStyle.parse(string: "gnome") == .gnomed)

        // Invalid
        #expect(AnimationStyle.parse(string: "") == nil)
        #expect(AnimationStyle.parse(string: "unknownStyle") == nil)
    }

    @Test("AnimationStyle: String description roundtrip")
    func testAnimationStyleDescription() {
        #expect(AnimationStyle.popin(minPercent: 0.8).description == "popin 80%")
        #expect(AnimationStyle.slide(direction: .top).description == "slide top")
        #expect(AnimationStyle.slideFade(direction: .left).description == "slidefade left")
        #expect(AnimationStyle.fade.description == "fade")
        #expect(AnimationStyle.gnomed.description == "gnomed")
    }

    @Test("AnimationStyle: JSON Codable roundtrip")
    func testAnimationStyleCodable() throws {
        let styles: [AnimationStyle] = [
            .popin(minPercent: 0.85),
            .slide(direction: .bottom),
            .slideFade(direction: .right),
            .fade,
            .gnomed
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for style in styles {
            let data = try encoder.encode(style)
            let decoded = try decoder.decode(AnimationStyle.self, from: data)
            #expect(decoded == style)
        }

        // Single-string format decoding support
        let singleStringJSON = "\"popin 70%\"".data(using: .utf8)!
        let decodedSingle = try decoder.decode(AnimationStyle.self, from: singleStringJSON)
        #expect(decodedSingle == .popin(minPercent: 0.7))
    }

    // =========================================================================
    // MARK: - 3. WindowAnimationGeometry Direction & Offscreen Offsets
    // =========================================================================

    @Test("WindowAnimationGeometry: Closest monitor edge detection via Manhattan distance")
    func testClosestMonitorEdgeDetection() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Near top edge
        let topRect = CGRect(x: 800, y: 50, width: 320, height: 200)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: topRect, in: screen) == .top)

        // Near bottom edge
        let bottomRect = CGRect(x: 800, y: 900, width: 320, height: 150)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: bottomRect, in: screen) == .bottom)

        // Near left edge
        let leftRect = CGRect(x: 50, y: 400, width: 300, height: 400)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: leftRect, in: screen) == .left)

        // Near right edge
        let rightRect = CGRect(x: 1600, y: 400, width: 300, height: 400)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: rightRect, in: screen) == .right)

        // Explicit direction bypasses auto
        #expect(WindowAnimationGeometry.resolveDirection(.top, for: bottomRect, in: screen) == .top)
    }

    @Test("WindowAnimationGeometry: Edge offset rect projection")
    func testEdgeOffsetRect() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = CGRect(x: 500, y: 300, width: 800, height: 500)

        let offTop = WindowAnimationGeometry.edgeOffsetRect(for: .top, rect: rect, in: screen)
        #expect(offTop.origin.x == 500)
        #expect(offTop.origin.y == screen.minY - rect.height)
        #expect(offTop.width == 800)
        #expect(offTop.height == 500)

        let offBottom = WindowAnimationGeometry.edgeOffsetRect(for: .bottom, rect: rect, in: screen)
        #expect(offBottom.origin.x == 500)
        #expect(offBottom.origin.y == screen.maxY)

        let offLeft = WindowAnimationGeometry.edgeOffsetRect(for: .left, rect: rect, in: screen)
        #expect(offLeft.origin.x == screen.minX - rect.width)
        #expect(offLeft.origin.y == 300)

        let offRight = WindowAnimationGeometry.edgeOffsetRect(for: .right, rect: rect, in: screen)
        #expect(offRight.origin.x == screen.maxX)
        #expect(offRight.origin.y == 300)
    }

    // =========================================================================
    // MARK: - 4. makeEntrance & makeExit Geometries
    // =========================================================================

    @Test("WindowAnimationGeometry: makeEntrance for Popin, Slide, SlideFade, Fade, Gnomed")
    func testMakeEntrance() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let goal = CGRect(x: 400, y: 200, width: 1000, height: 600)

        // Popin 80%: initial frame scaled to 80% around center, alpha 0 -> 1
        let popinGeom = WindowAnimationGeometry.makeEntrance(goalRect: goal, displayBounds: screen, style: .popin(minPercent: 0.8), targetAlpha: 1.0)
        #expect(popinGeom.targetRect == goal)
        #expect(popinGeom.initialAlpha == 0.0)
        #expect(popinGeom.targetAlpha == 1.0)
        #expect(abs(popinGeom.initialRect.width - 800) < 1.0)
        #expect(abs(popinGeom.initialRect.height - 480) < 1.0)
        #expect(abs(popinGeom.initialRect.midX - goal.midX) < 1e-4)
        #expect(abs(popinGeom.initialRect.midY - goal.midY) < 1e-4)

        // Slide: offscreen initial frame, opacity stays full (1.0 -> 1.0)
        let slideGeom = WindowAnimationGeometry.makeEntrance(goalRect: goal, displayBounds: screen, style: .slide(direction: .left), targetAlpha: 1.0)
        #expect(slideGeom.targetRect == goal)
        #expect(slideGeom.initialRect.maxX <= screen.minX)
        #expect(slideGeom.initialAlpha == 1.0)
        #expect(slideGeom.targetAlpha == 1.0)

        // SlideFade: offscreen initial frame, opacity fades (0.0 -> 1.0)
        let slideFadeGeom = WindowAnimationGeometry.makeEntrance(goalRect: goal, displayBounds: screen, style: .slideFade(direction: .top), targetAlpha: 1.0)
        #expect(slideFadeGeom.targetRect == goal)
        #expect(slideFadeGeom.initialRect.maxY <= screen.minY)
        #expect(slideFadeGeom.initialAlpha == 0.0)
        #expect(slideFadeGeom.targetAlpha == 1.0)

        // Fade: in-place alpha fade (0.0 -> 1.0)
        let fadeGeom = WindowAnimationGeometry.makeEntrance(goalRect: goal, displayBounds: screen, style: .fade, targetAlpha: 1.0)
        #expect(fadeGeom.initialRect == goal)
        #expect(fadeGeom.targetRect == goal)
        #expect(fadeGeom.initialAlpha == 0.0)
        #expect(fadeGeom.targetAlpha == 1.0)

        // Gnomed: collapsed horizontal slit at midpoint (0.0 -> 1.0)
        let gnomeGeom = WindowAnimationGeometry.makeEntrance(goalRect: goal, displayBounds: screen, style: .gnomed, targetAlpha: 1.0)
        #expect(gnomeGeom.targetRect == goal)
        #expect(gnomeGeom.initialRect.width == goal.width)
        #expect(gnomeGeom.initialRect.height == 1.0)
        #expect(abs(gnomeGeom.initialRect.midY - goal.midY) < 1.0)
        #expect(gnomeGeom.initialAlpha == 0.0)
        #expect(gnomeGeom.targetAlpha == 1.0)
    }

    @Test("WindowAnimationGeometry: makeExit for Popin, Slide, SlideFade, Fade, Gnomed")
    func testMakeExit() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let current = CGRect(x: 400, y: 200, width: 1000, height: 600)

        // Popin exit: shrinks to 80% around center, alpha 1 -> 0
        let popinExit = WindowAnimationGeometry.makeExit(currentRect: current, displayBounds: screen, currentAlpha: 1.0, style: .popin(minPercent: 0.8))
        #expect(popinExit.initialRect == current)
        #expect(abs(popinExit.targetRect.width - 800) < 1.0)
        #expect(abs(popinExit.targetRect.height - 480) < 1.0)
        #expect(abs(popinExit.targetRect.midX - current.midX) < 1e-4)
        #expect(abs(popinExit.targetRect.midY - current.midY) < 1e-4)
        #expect(popinExit.initialAlpha == 1.0)
        #expect(popinExit.targetAlpha == 0.0)

        // Slide exit: slides offscreen, alpha stays 1.0 -> 1.0
        let slideExit = WindowAnimationGeometry.makeExit(currentRect: current, displayBounds: screen, currentAlpha: 1.0, style: .slide(direction: .right))
        #expect(slideExit.initialRect == current)
        #expect(slideExit.targetRect.origin.x >= screen.maxX)
        #expect(slideExit.initialAlpha == 1.0)
        #expect(slideExit.targetAlpha == 1.0)

        // SlideFade exit: slides offscreen, alpha fades 1.0 -> 0.0
        let slideFadeExit = WindowAnimationGeometry.makeExit(currentRect: current, displayBounds: screen, currentAlpha: 1.0, style: .slideFade(direction: .bottom))
        #expect(slideFadeExit.initialRect == current)
        #expect(slideFadeExit.targetRect.origin.y >= screen.maxY)
        #expect(slideFadeExit.initialAlpha == 1.0)
        #expect(slideFadeExit.targetAlpha == 0.0)

        // Fade exit: in-place fade 1.0 -> 0.0
        let fadeExit = WindowAnimationGeometry.makeExit(currentRect: current, displayBounds: screen, currentAlpha: 1.0, style: .fade)
        #expect(fadeExit.initialRect == current)
        #expect(fadeExit.targetRect == current)
        #expect(fadeExit.initialAlpha == 1.0)
        #expect(fadeExit.targetAlpha == 0.0)

        // Gnomed exit: collapses to slit at midpoint, alpha 1.0 -> 0.0
        let gnomeExit = WindowAnimationGeometry.makeExit(currentRect: current, displayBounds: screen, currentAlpha: 1.0, style: .gnomed)
        #expect(gnomeExit.initialRect == current)
        #expect(gnomeExit.targetRect.height == 1.0)
        #expect(abs(gnomeExit.targetRect.midY - current.midY) < 1.0)
        #expect(gnomeExit.initialAlpha == 1.0)
        #expect(gnomeExit.targetAlpha == 0.0)
    }

    @Test("WindowAnimationGeometry: Sanitization handles NaN and infinity")
    func testSanitization() {
        let nanRect = CGRect(x: CGFloat.nan, y: CGFloat.infinity, width: -50, height: CGFloat.nan)
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let geom = WindowAnimationGeometry.makeEntrance(goalRect: nanRect, displayBounds: screen, style: .fade, targetAlpha: Float.nan)

        #expect(!geom.initialRect.origin.x.isNaN)
        #expect(!geom.initialRect.origin.y.isNaN)
        #expect(!geom.initialRect.width.isNaN && geom.initialRect.width > 0)
        #expect(!geom.initialRect.height.isNaN && geom.initialRect.height > 0)
        #expect(!geom.targetAlpha.isNaN)
        #expect(geom.targetAlpha == 1.0)
    }
}
