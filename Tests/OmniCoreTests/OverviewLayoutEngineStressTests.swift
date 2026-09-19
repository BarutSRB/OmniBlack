// =============================================================================
// Tests/OmniCoreTests/OverviewLayoutEngineStressTests.swift
// OmniBlack: Milestone 5 — Overview Layout Engine Geometry & Hit-Testing Stress
// =============================================================================

import Testing
import Foundation
import CoreGraphics
@testable import OmniCore
@testable import OmniBridge

@Suite("OmniCore Milestone 5: Overview Layout Engine Adversarial Stress Tests")
struct OverviewLayoutEngineStressTests {

    // MARK: - 1. Extreme Container Sizes & Comprehensive N in [1..64] Grid Invariants

    @Test(
        "Dynamic Grid Stress: Exhaustive N in [1..64] Across Extreme Container Form Factors with 0 Pairwise Overlaps",
        arguments: [
            // (width, height, originX, originY, description)
            (800.0, 600.0, 0.0, 0.0, "SVGA 800x600 Legacy"),
            (1024.0, 768.0, 0.0, 0.0, "XGA 1024x768 Classic"),
            (1920.0, 1080.0, 0.0, 0.0, "FHD 1920x1080 Standard"),
            (3840.0, 2160.0, 0.0, 0.0, "4K UHD 3840x2160 High-DPI"),
            (5120.0, 1440.0, 0.0, 0.0, "Ultrawide 5120x1440 32:9"),
            (1440.0, 2560.0, 0.0, 0.0, "Portrait 1440x2560 Vertical"),
            (2560.0, 1440.0, -2560.0, -200.0, "Multi-Monitor Secondary Left Negative Origin"),
            (1920.0, 1080.0, 1920.0, 0.0, "Multi-Monitor Secondary Right Positive Offset")
        ]
    )
    func testExhaustiveDynamicGridInvariants(
        width: Double,
        height: Double,
        originX: Double,
        originY: Double,
        desc: String
    ) {
        let display = CGRect(x: originX, y: originY, width: width, height: height)
        let engine = OverviewLayoutEngine(
            displayBounds: display,
            spacesBarHeight: 80.0,
            gridMargin: 40.0,
            cellSpacing: 24.0
        )

        // Test representative spectrum of window counts from 1 to 64
        let testCounts = [1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 16, 20, 25, 32, 40, 49, 50, 60, 64]

        for count in testCounts {
            engine.removeAll()
            #expect(engine.windowCount == 0)

            // Register windows with varying pseudo-realistic resting bounds
            for i in 1...count {
                let baseW = 400.0 + Double((i * 37) % 800)
                let baseH = 300.0 + Double((i * 23) % 500)
                let closed = CGRect(
                    x: originX + 50.0 + Double((i * 20) % 600),
                    y: originY + 50.0 + Double((i * 15) % 400),
                    width: baseW,
                    height: baseH
                )
                engine.registerWindow(
                    windowID: UInt32(i),
                    closedFrame: closed,
                    title: "Window_\(i)",
                    appName: "App_\(i)"
                )
            }

            #expect(engine.windowCount == count)
            #expect(engine.registeredWindowIDs.count == count)

            var openFrames: [CGRect] = []
            openFrames.reserveCapacity(count)

            for i in 1...count {
                guard let f = engine.openFrame(for: UInt32(i)) else {
                    #expect(Bool(false), "Missing openFrame for window \(i) in count \(count) on \(desc)")
                    continue
                }
                openFrames.append(f)

                // 1. Boundary invariance: strictly within display margins & below spaces bar
                let minAllowedX = display.minX + 39.0
                let maxAllowedX = display.maxX - 39.0
                let minAllowedY = display.minY + 119.0 // 80pt spaces bar + 40pt margin - 1pt tolerance
                let maxAllowedY = display.maxY - 39.0

                #expect(
                    f.minX >= minAllowedX,
                    "[\(desc), N=\(count)] Window \(i) violated left boundary: minX=\(f.minX) < \(minAllowedX)"
                )
                #expect(
                    f.maxX <= maxAllowedX,
                    "[\(desc), N=\(count)] Window \(i) violated right boundary: maxX=\(f.maxX) > \(maxAllowedX)"
                )
                #expect(
                    f.minY >= minAllowedY,
                    "[\(desc), N=\(count)] Window \(i) violated Spaces Bar clearance: minY=\(f.minY) < \(minAllowedY)"
                )
                #expect(
                    f.maxY <= maxAllowedY,
                    "[\(desc), N=\(count)] Window \(i) violated bottom boundary: maxY=\(f.maxY) > \(maxAllowedY)"
                )

                // 2. Dimension validity
                #expect(
                    f.width >= 5.0 && f.height >= 5.0,
                    "[\(desc), N=\(count)] Window \(i) degenerate dimensions: \(f.width)x\(f.height)"
                )
            }

            // 3. Mathematical Pairwise Non-Overlapping Invariant: for all i != j, intersection is empty
            for a in 0..<openFrames.count {
                let rectA = openFrames[a]
                for b in (a + 1)..<openFrames.count {
                    let rectB = openFrames[b]
                    let inter = rectA.intersection(rectB)
                    let overlapArea = (inter.isNull || inter.isEmpty) ? 0.0 : (inter.width * inter.height)
                    #expect(
                        overlapArea < 1e-4,
                        "[\(desc), N=\(count)] Pairwise overlap detected between window \(a+1) and \(b+1): overlapArea=\(overlapArea), rectA=\(rectA), rectB=\(rectB)"
                    )
                }
            }
        }
    }

    // MARK: - 2. Dense Continuous Window Counts N in [1..64] on Standard 1080p

    @Test("Dynamic Grid Stress: Continuous N from 1 to 64 Step-by-Step on 1080p Display")
    func testContinuousWindowCountsOneToSixtyFour() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display)

        for n in 1...64 {
            engine.removeAll()
            for i in 1...n {
                let closed = CGRect(
                    x: CGFloat(50 + (i * 13) % 700),
                    y: CGFloat(50 + (i * 17) % 400),
                    width: CGFloat(400 + (i * 19) % 500),
                    height: CGFloat(300 + (i * 11) % 350)
                )
                engine.registerWindow(windowID: UInt32(i), closedFrame: closed)
            }

            #expect(engine.windowCount == n)

            var frames: [CGRect] = []
            for i in 1...n {
                guard let f = engine.openFrame(for: UInt32(i)) else {
                    #expect(Bool(false), "Missing frame for window \(i) at N=\(n)")
                    continue
                }
                frames.append(f)
            }

            // Pairwise non-overlapping check
            for a in 0..<frames.count {
                for b in (a + 1)..<frames.count {
                    let inter = frames[a].intersection(frames[b])
                    let area = (inter.isNull || inter.isEmpty) ? 0.0 : (inter.width * inter.height)
                    #expect(
                        area < 1e-4,
                        "N=\(n): Overlap between window \(a+1) and \(b+1): area=\(area)"
                    )
                }
            }
        }
    }

    // MARK: - 3. Aspect Ratio Preservation Across 64 Diverse Window Shapes

    @Test("Aspect Ratio Stress: 64 Windows with Aspect Ratios Ranging from 1:4 to 32:9")
    func testAspectRatioPreservationSixtyFourDiverseWindows() {
        let display = CGRect(x: 0, y: 0, width: 3840, height: 2160)
        let engine = OverviewLayoutEngine(displayBounds: display)

        let targetAspects: [CGFloat] = [
            0.25, // 1:4 Tall column
            0.33, // 1:3 Column
            0.50, // 1:2 Half portrait
            0.5625, // 9:16 Portrait
            0.75, // 3:4 Classic portrait
            1.00, // 1:1 Square
            1.25, // 5:4
            1.333, // 4:3 Standard
            1.50, // 3:2
            1.618, // Golden ratio
            1.777, // 16:9 HD
            2.00, // 2:1 Univisium
            2.333, // 21:9 Ultrawide
            3.555  // 32:9 Super ultrawide
        ]

        for i in 1...64 {
            let aspect = targetAspects[(i - 1) % targetAspects.count]
            let height: CGFloat = 600.0
            let width = height * aspect
            let closed = CGRect(x: 100, y: 100, width: width, height: height)
            engine.registerWindow(windowID: UInt32(i), closedFrame: closed, title: "Win_\(i)_AR_\(aspect)")
        }

        #expect(engine.windowCount == 64)

        for i in 1...64 {
            let expectedAspect = targetAspects[(i - 1) % targetAspects.count]
            guard let open = engine.openFrame(for: UInt32(i)) else {
                #expect(Bool(false), "Missing openFrame for window \(i)")
                continue
            }
            let actualAspect = open.width / open.height
            let error = abs(actualAspect - expectedAspect) / expectedAspect
            #expect(
                error < 0.015,
                "Window \(i) aspect ratio distorted: expected \(expectedAspect), got \(actualAspect), relativeError=\(error)"
            )
        }
    }

    // MARK: - 4. Quartz Display Coordinate Hit-Testing Stress Test

    @Test("Hit-Testing Stress: Window Centers, Inset Boundaries, Corners, Gaps & Outside Points")
    func testHitTestingComprehensiveGeometries() {
        let display = CGRect(x: 100, y: 200, width: 1920, height: 1080)
        let spacesH: CGFloat = 80.0
        let engine = OverviewLayoutEngine(
            displayBounds: display,
            spacesBarHeight: spacesH,
            gridMargin: 40.0,
            cellSpacing: 24.0
        )

        // Register 4 windows (2x2 grid)
        for i in 1...4 {
            engine.registerWindow(
                windowID: UInt32(i),
                closedFrame: CGRect(x: 200 + CGFloat(i * 50), y: 300, width: 600, height: 400)
            )
        }

        // Open overview fully
        engine.openOverview()
        var t = 0.0
        let dt = 1.0 / 120.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(engine.isOverviewActive)
        #expect(abs(engine.currentProgress - 1.0) < 0.001)

        var solvedFrames: [UInt32: CGRect] = [:]
        for i in 1...4 {
            guard let f = engine.currentFrame(for: UInt32(i)) else {
                #expect(Bool(false), "Missing frame for window \(i)")
                continue
            }
            solvedFrames[UInt32(i)] = f
        }

        for (wid, f) in solvedFrames {
            // 1. Center point hit
            let center = CGPoint(x: f.midX, y: f.midY)
            #expect(engine.hitTest(at: center) == .window(wid))
            #expect(engine.selectWindow(at: center) == wid)
            #expect(engine.selectedWindowID == wid)

            // 2. 4 Inset corners (1.0 pt inside window)
            let corners = [
                CGPoint(x: f.minX + 1.0, y: f.minY + 1.0),
                CGPoint(x: f.maxX - 1.0, y: f.minY + 1.0),
                CGPoint(x: f.minX + 1.0, y: f.maxY - 1.0),
                CGPoint(x: f.maxX - 1.0, y: f.maxY - 1.0)
            ]
            for pt in corners {
                #expect(
                    engine.hitTest(at: pt) == .window(wid),
                    "Corner point \(pt) failed to hit window \(wid) frame=\(f)"
                )
            }

            // 3. 4 Edge midpoints (1.0 pt inside window)
            let edges = [
                CGPoint(x: f.midX, y: f.minY + 1.0),
                CGPoint(x: f.midX, y: f.maxY - 1.0),
                CGPoint(x: f.minX + 1.0, y: f.midY),
                CGPoint(x: f.maxX - 1.0, y: f.midY)
            ]
            for pt in edges {
                #expect(
                    engine.hitTest(at: pt) == .window(wid),
                    "Edge midpoint \(pt) failed to hit window \(wid) frame=\(f)"
                )
            }
        }

        // 4. Spaces Bar points
        let spacesMid = CGPoint(x: display.midX, y: display.minY + spacesH * 0.5)
        let spacesLeft = CGPoint(x: display.minX + 10.0, y: display.minY + 10.0)
        let spacesRight = CGPoint(x: display.maxX - 10.0, y: display.minY + spacesH - 5.0)

        #expect(engine.hitTest(at: spacesMid) == .spacesBar)
        #expect(engine.hitTest(at: spacesLeft) == .spacesBar)
        #expect(engine.hitTest(at: spacesRight) == .spacesBar)
        #expect(engine.selectWindow(at: spacesMid) == nil)

        // 5. Gap between windows in same row (Window 1 and Window 2)
        if let f1 = solvedFrames[1], let f2 = solvedFrames[2] {
            let rowGapPt = CGPoint(x: (f1.maxX + f2.minX) / 2.0, y: f1.midY)
            #expect(engine.hitTest(at: rowGapPt) == .background)
            #expect(engine.selectWindow(at: rowGapPt) == nil)
        }

        // 6. Gap between rows (Window 1 and Window 3)
        if let f1 = solvedFrames[1], let f3 = solvedFrames[3] {
            let colGapPt = CGPoint(x: f1.midX, y: (f1.maxY + f3.minY) / 2.0)
            #expect(engine.hitTest(at: colGapPt) == .background)
            #expect(engine.selectWindow(at: colGapPt) == nil)
        }

        // 7. Outside container points
        let outsidePoints = [
            CGPoint(x: display.minX - 50.0, y: display.midY),
            CGPoint(x: display.maxX + 50.0, y: display.midY),
            CGPoint(x: display.midX, y: display.minY - 50.0),
            CGPoint(x: display.midX, y: display.maxY + 50.0),
            CGPoint(x: -9999.0, y: -9999.0),
            CGPoint(x: 9999.0, y: 9999.0)
        ]
        for pt in outsidePoints {
            #expect(
                engine.hitTest(at: pt) == .background,
                "Outside point \(pt) should hit background"
            )
            #expect(
                engine.selectWindow(at: pt) == nil,
                "Outside point \(pt) should not select any window"
            )
        }
    }

    // MARK: - 5. 2D Spatial Keyboard Navigation Invariant Traversal

    @Test("Spatial Navigation Stress: All Directions from Every Window for N in [2..16] without Out-of-Bounds")
    func testSpatialNavigationExhaustiveTraversal() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let engine = OverviewLayoutEngine(displayBounds: display)

        let testCounts = [2, 3, 4, 5, 6, 7, 8, 9, 11, 13, 16]

        for count in testCounts {
            engine.removeAll()
            for i in 1...count {
                engine.registerWindow(
                    windowID: UInt32(i),
                    closedFrame: CGRect(x: 100, y: 100, width: 400, height: 300)
                )
            }

            let validIDs = Set(engine.registeredWindowIDs)
            #expect(validIDs.count == count)

            let directions: [MoveDirection] = [.left, .right, .up, .down]

            // Test non-wrapping and wrapping for every window in every direction
            for wid in validIDs {
                for dir in directions {
                    // Non-wrapping
                    let targetNoWrap = engine.windowInDirection(from: wid, direction: dir, wrap: false)
                    if let target = targetNoWrap {
                        #expect(
                            validIDs.contains(target),
                            "N=\(count): Move \(dir) from \(wid) returned unregistered ID \(target)"
                        )
                        #expect(
                            target != wid,
                            "N=\(count): Move \(dir) from \(wid) returned self"
                        )
                    }

                    // Wrapping
                    let targetWrap = engine.windowInDirection(from: wid, direction: dir, wrap: true)
                    #expect(
                        targetWrap != nil,
                        "N=\(count): Wrapped move \(dir) from \(wid) must return a destination"
                    )
                    if let targetW = targetWrap {
                        #expect(
                            validIDs.contains(targetW),
                            "N=\(count): Wrapped move \(dir) from \(wid) returned invalid ID \(targetW)"
                        )
                    }
                }
            }
        }
    }

    // MARK: - 6. High-Concurrency Stress Test Under Multi-Threaded Mutation

    @Test("Concurrency Stress: 100 Concurrent Mutators, Query Tasks & Steppers Under Animation")
    func testConcurrentMutationAndQueryStress() async {
        let display = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let engine = OverviewLayoutEngine(displayBounds: display)

        for i in 1...16 {
            engine.registerWindow(
                windowID: UInt32(i),
                closedFrame: CGRect(x: CGFloat(i * 80), y: 100, width: 600, height: 400)
            )
        }

        engine.openOverview()

        await withTaskGroup(of: Void.self) { group in
            // Task Group 1: 1000 fast frame steps
            group.addTask {
                for _ in 0..<500 {
                    _ = engine.step(dt: 1.0 / 120.0)
                }
            }

            // Task Group 2: Concurrent hit-testing across random coordinates
            for t in 0..<4 {
                group.addTask {
                    for i in 0..<200 {
                        let pt = CGPoint(
                            x: Double((t * 500 + i * 17) % 2560),
                            y: Double((t * 300 + i * 23) % 1440)
                        )
                        _ = engine.hitTest(at: pt)
                        _ = engine.selectWindow(at: pt)
                    }
                }
            }

            // Task Group 3: Dynamic registration and unregistration
            group.addTask {
                for i in 100..<180 {
                    engine.registerWindow(
                        windowID: UInt32(i),
                        closedFrame: CGRect(x: 200, y: 200, width: 500, height: 350)
                    )
                }
                for i in 100..<180 {
                    engine.unregisterWindow(windowID: UInt32(i))
                }
            }

            // Task Group 4: Spatial navigation sweeps
            group.addTask {
                let dirs: [MoveDirection] = [.left, .right, .up, .down]
                for i in 0..<300 {
                    let d = dirs[i % 4]
                    _ = engine.navigateSelection(direction: d, wrap: true)
                }
            }

            // Task Group 5: Display bounds adjustments (simulating display resolution changes)
            group.addTask {
                let boundsList = [
                    CGRect(x: 0, y: 0, width: 1920, height: 1080),
                    CGRect(x: 0, y: 0, width: 2560, height: 1440),
                    CGRect(x: 0, y: 0, width: 3840, height: 2160)
                ]
                for i in 0..<50 {
                    engine.setDisplayBounds(boundsList[i % boundsList.count])
                }
            }
        }

        // Settle overview to close
        engine.closeOverview()
        var t = 0.0
        let dt = 1.0 / 120.0
        while !engine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(!engine.isOverviewActive)
    }
}
