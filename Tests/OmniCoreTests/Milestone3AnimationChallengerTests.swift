import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Milestone M3 Challenger: Animation Styles & Unmapping Exit Physics Suite", .serialized)
struct Milestone3AnimationChallengerTests: Sendable {

    // =========================================================================
    // MARK: - Helper Fixtures
    // =========================================================================

    private func makeTilingManager(
        style: AnimationStyle = .popin(minPercent: 0.87),
        tilingArea: CGRect = CGRect(x: 0, y: 32, width: 1920, height: 1048)
    ) -> (LiveWindowManager, HyprlandPhysicsEngine) {
        let engine = DwindleLayoutEngine()
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            ),
            defaultAnimationStyle: style
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)
        return (manager, physics)
    }

    // =========================================================================
    // MARK: - 1. Closest Edge Vector Calculation & Geometric Edge Cases
    // =========================================================================

    @Test("EdgeVector: Centered windows resolve ties with deterministic bottom-first priority")
    func testScreenCenterTieBreaking() {
        // 1. Square monitor: 1000x1000, window centered at (450, 450, 100, 100) -> midX = 500, midY = 500
        // Manhattan distance to all 4 edges: Top = 500, Right = 500, Bottom = 500, Left = 500
        let squareMon = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let centeredWindow = CGRect(x: 450, y: 450, width: 100, height: 100)
        let dirSquare = WindowAnimationGeometry.resolveDirection(.auto, for: centeredWindow, in: squareMon)
        #expect(dirSquare == .bottom, "Strict tie among all 4 edges must resolve to .bottom priority")

        // 2. Standard 16:9 monitor (1920x1080) with centered window (midX = 960, midY = 540)
        // distTop = 540, distBottom = 540, distLeft = 960, distRight = 960
        // Tie between Top and Bottom (540) must resolve to .bottom
        let wideMon = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let wideWindow = CGRect(x: 860, y: 490, width: 200, height: 100)
        let dirWide = WindowAnimationGeometry.resolveDirection(.auto, for: wideWindow, in: wideMon)
        #expect(dirWide == .bottom, "Tie between top and bottom must resolve to .bottom")

        // 3. Off-center directional biases
        // Biased slightly toward Top (midY = 530 vs 540)
        let topBiased = CGRect(x: 860, y: 480, width: 200, height: 100)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: topBiased, in: wideMon) == .top)

        // Biased slightly toward Left (midX = 400, midY = 540 -> distLeft = 400 vs distBottom = 540)
        let leftBiased = CGRect(x: 350, y: 490, width: 100, height: 100)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: leftBiased, in: wideMon) == .left)

        // Biased slightly toward Right (midX = 1600, midY = 540 -> distRight = 320 vs distBottom = 540)
        let rightBiased = CGRect(x: 1550, y: 490, width: 100, height: 100)
        #expect(WindowAnimationGeometry.resolveDirection(.auto, for: rightBiased, in: wideMon) == .right)
    }

    @Test("EdgeVector: Multi-monitor arrangements and cross-monitor seam spanning")
    func testMultiMonitorCrossDisplaySpanning() {
        // Multi-monitor: Monitor 1 is primary (0, 0, 1920, 1080), Monitor 2 is secondary to the left (-1920, 0, 1920, 1080)
        let primaryMon = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Window straddling the seam between secondary and primary: x from -200 to +400 (midX = 100)
        let seamWindow = CGRect(x: -200, y: 300, width: 600, height: 400)
        let seamDir = WindowAnimationGeometry.resolveDirection(.auto, for: seamWindow, in: primaryMon)
        #expect(seamDir == .left, "Window centered closest to x=0 seam must exit left")

        let exitLeft = WindowAnimationGeometry.edgeOffsetRect(for: .auto, rect: seamWindow, in: primaryMon)
        #expect(exitLeft.maxX <= primaryMon.minX, "Window exiting left must be completely off primary monitor (maxX <= 0)")
        #expect(exitLeft.origin.x == -600.0)

        // Window straddling the right seam of primary: x from 1720 to 2320 (midX = 2020)
        let rightSeamWindow = CGRect(x: 1720, y: 300, width: 600, height: 400)
        let rightDir = WindowAnimationGeometry.resolveDirection(.auto, for: rightSeamWindow, in: primaryMon)
        #expect(rightDir == .right, "Window centered closest to x=1920 seam must exit right")

        let exitRight = WindowAnimationGeometry.edgeOffsetRect(for: .auto, rect: rightSeamWindow, in: primaryMon)
        #expect(exitRight.minX >= primaryMon.maxX, "Window exiting right must be completely off primary monitor (minX >= 1920)")
        #expect(exitRight.origin.x == 1920.0)

        // Secondary monitor with purely negative coordinate space: (-2560, -1440, 2560, 1440)
        let negativeMon = CGRect(x: -2560, y: -1440, width: 2560, height: 1440)
        let negWindow = CGRect(x: -2400, y: -1000, width: 600, height: 400) // midX = -2100, midY = -800
        // Distances:
        // Left: abs(-2100 - (-2560)) = 460
        // Right: abs(0 - (-2100)) = 2100
        // Top: abs(-800 - (-1440)) = 640
        // Bottom: abs(0 - (-800)) = 800
        let negDir = WindowAnimationGeometry.resolveDirection(.auto, for: negWindow, in: negativeMon)
        #expect(negDir == .left)

        let negExit = WindowAnimationGeometry.edgeOffsetRect(for: .auto, rect: negWindow, in: negativeMon)
        #expect(negExit.maxX <= negativeMon.minX, "Window must project to x <= -2560")
        #expect(abs(negExit.origin.x - (-3160.0)) < 1e-4)
    }

    @Test("EdgeVector: Zero and negative monitor dimensions handle gracefully without NaN or Inf")
    func testZeroAndNegativeMonitorDimensions() {
        let win = CGRect(x: 100, y: 100, width: 400, height: 300)

        // 1. Zero dimensions: CGRect.zero
        let zeroMon = CGRect.zero
        let dirZero = WindowAnimationGeometry.resolveDirection(.auto, for: win, in: zeroMon)
        #expect([SlideDirection.top, .bottom, .left, .right].contains(dirZero))
        let exitZero = WindowAnimationGeometry.edgeOffsetRect(for: dirZero, rect: win, in: zeroMon)
        #expect(!exitZero.origin.x.isNaN && !exitZero.origin.y.isNaN)
        #expect(exitZero.width == win.width && exitZero.height == win.height)

        // 2. Negative width/height dimensions
        let negMon = CGRect(x: 0, y: 0, width: -1920, height: -1080)
        let dirNeg = WindowAnimationGeometry.resolveDirection(.auto, for: win, in: negMon)
        #expect([SlideDirection.top, .bottom, .left, .right].contains(dirNeg))

        let geomExit = WindowAnimationGeometry.makeExit(currentRect: win, displayBounds: negMon, style: .slide(direction: .auto))
        #expect(!geomExit.targetRect.origin.x.isNaN && !geomExit.targetRect.origin.y.isNaN)
        #expect(!geomExit.targetRect.width.isNaN && !geomExit.targetRect.height.isNaN)
        #expect(geomExit.targetRect.width > 0 && geomExit.targetRect.height > 0)

        // 3. Degenerate window geometry with NaN and Infinity
        let degenerateWindow = CGRect(x: Double.nan, y: Double.infinity, width: -500, height: Double.nan)
        let sanitizedExit = WindowAnimationGeometry.makeExit(
            currentRect: degenerateWindow,
            displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            style: .popin(minPercent: 0.8)
        )
        #expect(!sanitizedExit.fromRect.origin.x.isNaN && !sanitizedExit.fromRect.origin.y.isNaN)
        #expect(!sanitizedExit.toRect.origin.x.isNaN && !sanitizedExit.toRect.origin.y.isNaN)
        #expect(sanitizedExit.fromRect.width > 0 && sanitizedExit.fromRect.height > 0)
        #expect(sanitizedExit.toRect.width > 0 && sanitizedExit.toRect.height > 0)
    }

    @Test("EdgeVector: 100-sample randomized oracle guarantees zero visual overlap on offscreen exit")
    func testRandomizedOffscreenProjectionInvariant() {
        let display = CGRect(x: 100, y: 200, width: 2560, height: 1440)

        for i in 0..<100 {
            let wx = display.minX + CGFloat(i * 23 % 2000)
            let wy = display.minY + CGFloat(i * 17 % 1000)
            let ww = CGFloat(100 + (i * 13 % 600))
            let wh = CGFloat(100 + (i * 11 % 500))
            let rect = CGRect(x: wx, y: wy, width: ww, height: wh)

            for dir in [SlideDirection.top, .bottom, .left, .right, .auto] {
                let offscreen = WindowAnimationGeometry.edgeOffsetRect(for: dir, rect: rect, in: display)
                let intersection = offscreen.intersection(display)

                // Overlap area must be strictly zero (disjoint or sharing edge line)
                let overlapArea = (intersection.isNull || intersection.isEmpty) ? 0.0 : (intersection.width * intersection.height)
                #expect(overlapArea == 0.0, "Offscreen projection for \(dir) leaked into display! Overlap area: \(overlapArea)")
            }
        }
    }

    @Test("AnimationStyle: Exhaustive verification across popin, slide, slideFade, fade, and gnomed")
    func testAllAnimationStylesEntranceAndExitGeometry() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let rect = CGRect(x: 400, y: 300, width: 800, height: 600)

        // 1. Popin: Center is strictly invariant
        let popinExit = WindowAnimationGeometry.makeExit(currentRect: rect, displayBounds: display, style: .popin(minPercent: 0.5))
        #expect(abs(popinExit.fromRect.midX - popinExit.toRect.midX) < 1e-6)
        #expect(abs(popinExit.fromRect.midY - popinExit.toRect.midY) < 1e-6)
        #expect(abs(popinExit.toRect.width - 400.0) < 1e-6)
        #expect(abs(popinExit.toRect.height - 300.0) < 1e-6)
        #expect(popinExit.fromAlpha == 1.0)
        #expect(popinExit.toAlpha == 0.0)

        // 2. Slide: Alpha is fully retained throughout
        let slideExit = WindowAnimationGeometry.makeExit(currentRect: rect, displayBounds: display, currentAlpha: 0.9, style: .slide(direction: .top))
        #expect(slideExit.fromAlpha == 0.9)
        #expect(slideExit.toAlpha == 0.9)
        #expect(slideExit.toRect.maxY <= display.minY)

        // 3. SlideFade: Offscreen translation + alpha fade to 0.0
        let slideFadeExit = WindowAnimationGeometry.makeExit(currentRect: rect, displayBounds: display, currentAlpha: 0.9, style: .slideFade(direction: .bottom))
        #expect(slideFadeExit.fromAlpha == 0.9)
        #expect(slideFadeExit.toAlpha == 0.0)
        #expect(slideFadeExit.toRect.minY >= display.maxY)

        // 4. Fade: Rect completely stationary, only alpha fades
        let fadeExit = WindowAnimationGeometry.makeExit(currentRect: rect, displayBounds: display, currentAlpha: 0.9, style: .fade)
        #expect(fadeExit.fromRect == rect)
        #expect(fadeExit.toRect == rect)
        #expect(fadeExit.fromAlpha == 0.9)
        #expect(fadeExit.toAlpha == 0.0)

        // 5. Gnomed: Collapses to 1px slit at horizontal midpoint
        let gnomedExit = WindowAnimationGeometry.makeExit(currentRect: rect, displayBounds: display, currentAlpha: 1.0, style: .gnomed)
        #expect(gnomedExit.toRect.width == rect.width)
        #expect(gnomedExit.toRect.height == 1.0)
        #expect(abs(gnomedExit.toRect.origin.y - (rect.origin.y + rect.height / 2.0)) < 1e-6)
        #expect(gnomedExit.toAlpha == 0.0)
    }

    // =========================================================================
    // MARK: - 2. Mass-Destruction Bursts (100 Simultaneous Windows)
    // =========================================================================

    @Test("ExitPhysics: Rapid mass-destruction burst of 100 windows steps to completion with zero leaks")
    func testMassDestructionBurst100Windows() {
        let (wm, physics) = makeTilingManager()
        let count = 100

        // 1. Create and tile 100 windows
        for i in 1...count {
            let wid = UInt32(1000 + i)
            let win = WindowInfo(id: wid, owningPID: pid_t(5000 + i), level: 0, bounds: CGRect(x: 0, y: 32, width: 800, height: 600), title: "BurstWin_\(i)")
            wm.handleWindowCreated(window: win, animated: false)
        }
        #expect(wm.managedWindowCount == count)

        // 2. Track settle callbacks
        final class SettleRecorder: @unchecked Sendable {
            var settledIDs = Set<UInt32>()
            let lock = NSLock()

            func record(_ wid: UInt32) {
                lock.lock()
                defer { lock.unlock() }
                settledIDs.insert(wid)
            }

            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return settledIDs.count
            }
        }

        let recorder = SettleRecorder()
        wm.onDyingWindowSettled = { settledWID in
            recorder.record(settledWID)
        }

        // 3. Mass destruction burst: Destroy all 100 windows in rapid succession
        for i in 1...count {
            let wid = UInt32(1000 + i)
            wm.handleWindowDestroyed(wid: wid, animated: true)
        }

        // Invariants immediately after burst:
        // All windows must be cleared from trackedWindows and layout engine immediately
        #expect(wm.managedWindowCount == 0, "Tracked windows must immediately be empty so remaining windows retile")
        #expect(wm.engine.tree(for: 0).allWindowIDs().isEmpty, "Dwindle tree must immediately have 0 windows")
        // All 100 windows must now be in dyingWindows awaiting physics
        #expect(wm.dyingWindows.count == count, "All 100 destroyed windows must be registered in dyingWindows")
        #expect(physics.hasActiveAnimations, "Physics engine must have active exit springs")

        // 4. Step physics simulation loop until all springs settle
        let dt = 1.0 / 120.0
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: dt)
            ticks += 1
        }

        // 5. Invariants after complete settling:
        #expect(!physics.hasActiveAnimations, "All 100 physics springs must be completely settled")
        #expect(recorder.count == count, "Exactly 100 windows must have fired onDyingWindowSettled")
        #expect(wm.dyingWindows.isEmpty, "dyingWindows registry must be completely purged of all settled windows")
        #expect(wm.managedWindowCount == 0, "Tracked windows must remain empty")
    }

    @Test("ExitPhysics: Interleaved destruction during active exit animation")
    func testInterleavedDestructionDuringInFlightExit() {
        let (wm, physics) = makeTilingManager()

        // Create 40 windows
        for i in 1...40 {
            let wid = UInt32(3000 + i)
            let win = WindowInfo(id: wid, owningPID: pid_t(6000 + i), level: 0, bounds: CGRect(x: 0, y: 32, width: 400, height: 300), title: "Interleaved_\(i)")
            wm.handleWindowCreated(window: win, animated: false)
        }

        final class Counter: @unchecked Sendable {
            var count = 0
            let lock = NSLock()
            func inc() {
                lock.lock()
                defer { lock.unlock() }
                count += 1
            }
        }
        let counter = Counter()
        wm.onDyingWindowSettled = { _ in counter.inc() }

        // Phase 1: Destroy first 20 windows
        for i in 1...20 {
            wm.handleWindowDestroyed(wid: UInt32(3000 + i), animated: true)
        }
        #expect(wm.dyingWindows.count == 20)
        #expect(wm.managedWindowCount == 20)

        // Advance 10 ticks (windows in mid-air exit)
        for _ in 0..<10 {
            _ = physics.step(dt: 1.0 / 120.0)
        }

        // Phase 2: Destroy remaining 20 windows while first batch is still in flight
        for i in 21...40 {
            wm.handleWindowDestroyed(wid: UInt32(3000 + i), animated: true)
        }
        #expect(wm.dyingWindows.count == 40)
        #expect(wm.managedWindowCount == 0)

        // Advance to full settling
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        #expect(wm.dyingWindows.isEmpty)
        #expect(counter.count == 40)
    }

    // =========================================================================
    // MARK: - 3. Dying Window Resurrection (Window Recreated Mid-Exit)
    // =========================================================================

    @Test("Resurrection: Window recreated before exit animation settles cancels exit and aborts order out")
    func testDyingWindowResurrectionMidFlight() {
        let (wm, physics) = makeTilingManager()

        let wid: UInt32 = 4001
        let win = WindowInfo(id: wid, owningPID: 7001, level: 0, bounds: CGRect(x: 100, y: 100, width: 600, height: 400), title: "ResurrectTarget")
        wm.handleWindowCreated(window: win, animated: false)
        #expect(wm.managedWindowCount == 1)

        final class SettleFlag: @unchecked Sendable {
            var settledFired = false
            let lock = NSLock()
            func mark() {
                lock.lock()
                defer { lock.unlock() }
                settledFired = true
            }
        }
        let flag = SettleFlag()
        wm.onDyingWindowSettled = { settledWID in
            if settledWID == wid {
                flag.mark()
            }
        }

        // 1. Destroy window with animation
        wm.handleWindowDestroyed(wid: wid, animated: true)
        #expect(wm.dyingWindows[wid] != nil, "Window must enter dyingWindows")
        #expect(!wm.isTracked(windowID: wid), "Window must leave trackedWindows")
        #expect(physics.hasActiveAnimations)

        // 2. Advance 5 ticks into exit animation
        for _ in 0..<5 {
            _ = physics.step(dt: 1.0 / 120.0)
        }
        #expect(wm.dyingWindows[wid] != nil)

        // 3. RESURRECTION: Window is recreated before settling!
        let resurrectedWin = WindowInfo(id: wid, owningPID: 7001, level: 0, bounds: CGRect(x: 200, y: 200, width: 600, height: 400), title: "ResurrectTarget")
        wm.handleWindowCreated(window: resurrectedWin, animated: true)

        // Critical Resurrection Invariants:
        #expect(wm.dyingWindows[wid] == nil, "Resurrected window must be immediately removed from dyingWindows")
        #expect(wm.isTracked(windowID: wid), "Resurrected window must be back in trackedWindows")
        #expect(wm.engine.tree(for: 0).allWindowIDs().contains(wid), "Resurrected window must be re-added to layout engine")

        // 4. Advance physics until any pending springs settle
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        // 5. Invariant: onDyingWindowSettled MUST NOT have fired for the resurrected window
        #expect(!flag.settledFired, "onDyingWindowSettled must NEVER be invoked for a resurrected window!")
        #expect(wm.isTracked(windowID: wid), "Window must remain active and managed")
        #expect(wm.dyingWindows.isEmpty, "dyingWindows must remain empty")
    }

    @Test("Resurrection: Rapid cycle of Destroy -> Resurrect -> Destroy -> Settle")
    func testRapidCycleResurrectionAndSubsequentDestruction() {
        let (wm, physics) = makeTilingManager()

        let wid: UInt32 = 4002
        let win = WindowInfo(id: wid, owningPID: 7002, level: 0, bounds: CGRect(x: 50, y: 50, width: 500, height: 400), title: "CycleWin")
        wm.handleWindowCreated(window: win, animated: false)

        final class SettleRecorder: @unchecked Sendable {
            var count = 0
            let lock = NSLock()
            func inc() {
                lock.lock()
                defer { lock.unlock() }
                count += 1
            }
        }
        let recorder = SettleRecorder()
        wm.onDyingWindowSettled = { _ in recorder.inc() }

        // Step 1: Destroy (1st time)
        wm.handleWindowDestroyed(wid: wid, animated: true)
        #expect(wm.dyingWindows[wid] != nil)

        // Advance 3 ticks
        for _ in 0..<3 { _ = physics.step(dt: 1.0 / 120.0) }

        // Step 2: Resurrect
        wm.handleWindowCreated(window: win, animated: true)
        #expect(wm.dyingWindows[wid] == nil)
        #expect(wm.isTracked(windowID: wid))

        // Advance 3 ticks
        for _ in 0..<3 { _ = physics.step(dt: 1.0 / 120.0) }

        // Step 3: Destroy again (2nd time)
        wm.handleWindowDestroyed(wid: wid, animated: true)
        #expect(wm.dyingWindows[wid] != nil)
        #expect(!wm.isTracked(windowID: wid))

        // Step 4: Advance to completion
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        #expect(wm.dyingWindows.isEmpty)
        #expect(recorder.count == 1, "Exactly one exit animation must settle (the second destruction)")
    }

    @Test("Resurrection: 50-window mass burst with 50% resurrection halfway through")
    func testMassResurrectionUnderBurst() {
        let (wm, physics) = makeTilingManager()
        let total = 50

        for i in 1...total {
            let wid = UInt32(5000 + i)
            let win = WindowInfo(id: wid, owningPID: pid_t(8000 + i), level: 0, bounds: CGRect(x: 0, y: 32, width: 400, height: 300), title: "Burst_\(i)")
            wm.handleWindowCreated(window: win, animated: false)
        }

        final class SettleRecorder: @unchecked Sendable {
            var settled = Set<UInt32>()
            let lock = NSLock()
            func record(_ wid: UInt32) {
                lock.lock()
                defer { lock.unlock() }
                settled.insert(wid)
            }
        }
        let recorder = SettleRecorder()
        wm.onDyingWindowSettled = { wid in recorder.record(wid) }

        // Destroy all 50 windows
        for i in 1...total {
            wm.handleWindowDestroyed(wid: UInt32(5000 + i), animated: true)
        }
        #expect(wm.dyingWindows.count == total)

        // Advance 5 ticks
        for _ in 0..<5 { _ = physics.step(dt: 1.0 / 120.0) }

        // Resurrect even-numbered windows (25 windows)
        for i in stride(from: 2, through: total, by: 2) {
            let wid = UInt32(5000 + i)
            let win = WindowInfo(id: wid, owningPID: pid_t(8000 + i), level: 0, bounds: CGRect(x: 0, y: 32, width: 400, height: 300), title: "Burst_\(i)")
            wm.handleWindowCreated(window: win, animated: true)
        }

        #expect(wm.dyingWindows.count == 25)
        #expect(wm.managedWindowCount == 25)

        // Advance to settle
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        #expect(wm.dyingWindows.isEmpty)
        #expect(recorder.settled.count == 25, "Exactly the 25 non-resurrected windows must settle")
        for i in stride(from: 2, through: total, by: 2) {
            let wid = UInt32(5000 + i)
            #expect(!recorder.settled.contains(wid), "Resurrected window \(wid) must NOT have settled as dying")
        }
    }

    // =========================================================================
    // MARK: - 4. Zero Ghost Surfaces & Exact Order Out Verification
    // =========================================================================

    @Test("GhostPrevention: physicalBounds returns restingFrame while dying, and nil immediately on settle")
    func testPhysicalBoundsDyingLifecycle() {
        let (wm, physics) = makeTilingManager()

        let wid: UInt32 = 6001
        let initialBounds = CGRect(x: 100, y: 100, width: 800, height: 600)
        let win = WindowInfo(id: wid, owningPID: 9001, level: 0, bounds: initialBounds, title: "GhostCheck")
        wm.handleWindowCreated(window: win, animated: false)

        // While active, physicalBounds returns solved frame
        #expect(wm.physicalBounds(for: wid) != nil)

        // Trigger animated destruction
        wm.handleWindowDestroyed(wid: wid, animated: true)

        // While dying, physicalBounds MUST still return restingFrame so callers never get unexpected nil
        #expect(wm.physicalBounds(for: wid) != nil, "physicalBounds must return resting frame while dying")
        #expect(wm.dyingWindows[wid] != nil)

        // Settle the window
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        // After settle: physicalBounds must be nil, dyingWindows must be empty, zero ghost entries
        #expect(wm.physicalBounds(for: wid) == nil, "Settled window must return nil physicalBounds")
        #expect(wm.dyingWindows[wid] == nil)
        #expect(!wm.isTracked(windowID: wid))
        #expect(physics.presentedRect(for: wid) == nil)
        #expect(physics.presentedAlpha(for: wid) == nil)
    }

    @Test("GhostPrevention: Immediate destruction (animated: false) bypasses dyingWindows completely")
    func testImmediateDestructionBypassesDyingQueue() {
        let (wm, physics) = makeTilingManager()

        let wid: UInt32 = 6002
        let win = WindowInfo(id: wid, owningPID: 9002, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600), title: "ImmediateDestruction")
        wm.handleWindowCreated(window: win, animated: false)

        wm.handleWindowDestroyed(wid: wid, animated: false)

        #expect(wm.dyingWindows.isEmpty, "Immediate destruction must never create a dying window entry")
        #expect(!wm.isTracked(windowID: wid))
        #expect(!physics.hasActiveAnimations)
        #expect(wm.physicalBounds(for: wid) == nil)
    }

    @Test("GhostPrevention: Layout engine switch during active exit physics does not contaminate new engine")
    func testLayoutSwitchDuringDyingWindows() {
        let (wm, physics) = makeTilingManager()

        let wid1: UInt32 = 7001
        let wid2: UInt32 = 7002
        let win1 = WindowInfo(id: wid1, owningPID: 9101, level: 0, bounds: CGRect(x: 0, y: 32, width: 800, height: 600), title: "W1")
        let win2 = WindowInfo(id: wid2, owningPID: 9102, level: 0, bounds: CGRect(x: 800, y: 32, width: 800, height: 600), title: "W2")
        wm.handleWindowCreated(window: win1, animated: false)
        wm.handleWindowCreated(window: win2, animated: false)

        // Destroy W1 with animation
        wm.handleWindowDestroyed(wid: wid1, animated: true)
        #expect(wm.dyingWindows[wid1] != nil)

        // Switch to Niri ribbon layout while W1 is in mid-exit!
        wm.setLayoutType(.ribbon)
        #expect(wm.activeLayoutType == .ribbon)

        // Settle W1
        var ticks = 0
        while physics.hasActiveAnimations && ticks < 2400 {
            _ = physics.step(dt: 1.0 / 120.0)
            ticks += 1
        }

        #expect(wm.dyingWindows.isEmpty)
        #expect(wm.managedWindowCount == 1)
        #expect(wm.isTracked(windowID: wid2))
        let ribbonWIDs = wm.niriEngine.ribbon(for: 0).columns.flatMap(\.windows).map(\.id)
        #expect(ribbonWIDs.contains(wid2))
        #expect(!ribbonWIDs.contains(wid1), "Dying window must not leak into Niri ribbon")
    }
}
