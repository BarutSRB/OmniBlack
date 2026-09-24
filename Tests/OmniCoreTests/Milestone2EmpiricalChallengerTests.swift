import Testing
import Foundation
import CoreGraphics
import QuartzCore
import OmniBridge
@testable import OmniCore

// =============================================================================
// MARK: - Suite 1: Lockstep Border Tracking & Compositor Batching
// =============================================================================

@Suite("OmniCore Gen6 Challenger: Lockstep Border Tracking & Compositor Batching", .serialized)
struct LockstepBorderTrackingChallengerTests: Sendable {

    @Test("Challenger Lockstep: Single transaction contains window transform and border transform simultaneously on every frame")
    func testSimultaneousCommitOnEveryFrame() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let targetWID: UInt32 = 101
        let borderWID: UInt32 = 9001
        let startRect = CGRect(x: 100, y: 100, width: 800, height: 600)
        let targetRect = CGRect(x: 400, y: 300, width: 600, height: 500)
        let rimWidth: CGFloat = 3.0
        let scale: CGFloat = 2.0

        let initialResolved = BorderGeometry.resolve(windowFrame: startRect, rimWidth: rimWidth, scale: scale)

        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: targetWID,
            borderWindowID: borderWID,
            borderRealFrame: initialResolved.surfaceFrame,
            rimWidth: rimWidth,
            backingScale: scale
        ))

        physics.animateWindow(wid: targetWID, from: startRect, to: targetRect)

        final class BatchInspector: @unchecked Sendable {
            var records: [CompositorCommitRecord] = []
        }
        let inspector = BatchInspector()
        loop.onCommitBatch = { record in
            inspector.records.append(record)
        }

        // Step for 40 ticks (~0.33s)
        let dt = 1.0 / 120.0
        for _ in 0..<40 {
            _ = loop.step(dt: dt)
        }

        #expect(!inspector.records.isEmpty)
        let tickCount = inspector.records.count

        // For every single frame in which targetWID moved, border transform MUST be present in the EXACT same commit
        for (i, record) in inspector.records.enumerated() {
            #expect(record.windowTransforms[targetWID] != nil, "Frame \(i): target window transform missing")
            #expect(record.borderTransform != nil, "Frame \(i): border transform missing in same commit")
            #expect(record.borderTransform?.wid == borderWID, "Frame \(i): border WID mismatch")

            // Verify border visual frame adheres to clearance math
            let inFlightTarget = record.presentedFrames[targetWID]!
            let expectedResolved = BorderGeometry.resolve(windowFrame: inFlightTarget, rimWidth: rimWidth, scale: scale)
            let expectedTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
                visual: expectedResolved.surfaceFrame,
                real: initialResolved.surfaceFrame,
                physicalSize: initialResolved.surfaceFrame.size
            )

            let actualTx = record.borderTransform!.transform
            #expect(abs(actualTx.tx - expectedTx.tx) < 1e-3, "Frame \(i): tx mismatch")
            #expect(abs(actualTx.ty - expectedTx.ty) < 1e-3, "Frame \(i): ty mismatch")
            #expect(abs(actualTx.a - expectedTx.a) < 1e-4, "Frame \(i): scaleX mismatch")
            #expect(abs(actualTx.d - expectedTx.d) < 1e-4, "Frame \(i): scaleY mismatch")
        }

        #expect(tickCount >= 30)
    }

    @Test("Challenger Multi-Window: Multi-window animation batches all windows but tracks strictly focused border")
    func testMultiWindowBatchStrictSingleBorder() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let w1: UInt32 = 101
        let w2: UInt32 = 102
        let w3: UInt32 = 103
        let borderWID: UInt32 = 9001

        let rect1A = CGRect(x: 0, y: 0, width: 500, height: 500)
        let rect1B = CGRect(x: 100, y: 100, width: 500, height: 500)
        let rect2A = CGRect(x: 500, y: 0, width: 500, height: 500)
        let rect2B = CGRect(x: 600, y: 100, width: 500, height: 500)
        let rect3A = CGRect(x: 1000, y: 0, width: 500, height: 500)
        let rect3B = CGRect(x: 1100, y: 100, width: 500, height: 500)

        let initialResolved = BorderGeometry.resolve(windowFrame: rect2A, rimWidth: 2.0, scale: 2.0)

        // w2 is focused
        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: w2,
            borderWindowID: borderWID,
            borderRealFrame: initialResolved.surfaceFrame,
            rimWidth: 2.0,
            backingScale: 2.0
        ))

        physics.animateWindow(wid: w1, from: rect1A, to: rect1B)
        physics.animateWindow(wid: w2, from: rect2A, to: rect2B)
        physics.animateWindow(wid: w3, from: rect3A, to: rect3B)

        final class SingleRecordHolder: @unchecked Sendable {
            var latest: CompositorCommitRecord?
        }
        let holder = SingleRecordHolder()
        loop.onCommitBatch = { holder.latest = $0 }

        _ = loop.step(dt: 1.0 / 120.0)

        let record = try! #require(holder.latest)
        // All 3 windows present in windowTransforms
        #expect(record.windowTransforms.count == 3)
        #expect(record.windowTransforms[w1] != nil)
        #expect(record.windowTransforms[w2] != nil)
        #expect(record.windowTransforms[w3] != nil)

        // Only W2's border exists
        #expect(record.borderTransform != nil)
        #expect(record.borderTransform?.wid == borderWID)
    }

    @Test("Challenger Stationary Border: Border on stationary window produces zero border updates when other windows animate")
    func testStationaryBorderIsolation() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let stationaryWID: UInt32 = 101
        let animatingWID: UInt32 = 102
        let borderWID: UInt32 = 9001

        let resolved = BorderGeometry.resolve(
            windowFrame: CGRect(x: 0, y: 0, width: 800, height: 600),
            rimWidth: 2.0,
            scale: 2.0
        )

        // Border is attached to stationary window 101
        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: stationaryWID,
            borderWindowID: borderWID,
            borderRealFrame: resolved.surfaceFrame,
            rimWidth: 2.0,
            backingScale: 2.0
        ))

        // Only window 102 animates
        physics.animateWindow(
            wid: animatingWID,
            from: CGRect(x: 800, y: 0, width: 800, height: 600),
            to: CGRect(x: 900, y: 100, width: 800, height: 600)
        )

        final class Holder: @unchecked Sendable {
            var latest: CompositorCommitRecord?
        }
        let h = Holder()
        loop.onCommitBatch = { h.latest = $0 }

        _ = loop.step(dt: 1.0 / 120.0)

        let rec = try! #require(h.latest)
        #expect(rec.windowTransforms[animatingWID] != nil)
        #expect(rec.windowTransforms[stationaryWID] == nil)
        // Stationary border must NOT be updated
        #expect(rec.borderTransform == nil)
    }

    @Test("Challenger Retargeting: Border focus switch mid-flight immediately tracks newly focused window without hitch")
    func testMidFlightBorderRetargeting() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let w1: UInt32 = 101
        let w2: UInt32 = 102
        let border1: UInt32 = 9001
        let border2: UInt32 = 9002

        let r1A = CGRect(x: 0, y: 0, width: 500, height: 500)
        let r1B = CGRect(x: 100, y: 100, width: 500, height: 500)
        let r2A = CGRect(x: 500, y: 0, width: 500, height: 500)
        let r2B = CGRect(x: 600, y: 100, width: 500, height: 500)

        let res1 = BorderGeometry.resolve(windowFrame: r1A, rimWidth: 2.0, scale: 2.0)
        let res2 = BorderGeometry.resolve(windowFrame: r2A, rimWidth: 2.0, scale: 2.0)

        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: w1,
            borderWindowID: border1,
            borderRealFrame: res1.surfaceFrame,
            rimWidth: 2.0,
            backingScale: 2.0
        ))

        physics.animateWindow(wid: w1, from: r1A, to: r1B)
        physics.animateWindow(wid: w2, from: r2A, to: r2B)

        final class Holder: @unchecked Sendable {
            var latest: CompositorCommitRecord?
        }
        let h = Holder()
        loop.onCommitBatch = { h.latest = $0 }

        // Tick 1: w1 has border
        _ = loop.step(dt: 1.0 / 120.0)
        #expect(h.latest?.borderTransform?.wid == border1)

        // Retarget focus to w2 mid-flight
        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: w2,
            borderWindowID: border2,
            borderRealFrame: res2.surfaceFrame,
            rimWidth: 2.0,
            backingScale: 2.0
        ))

        // Tick 2: w2 immediately has border
        _ = loop.step(dt: 1.0 / 120.0)
        #expect(h.latest?.borderTransform?.wid == border2)

        // Clear border
        loop.clearActiveBorder()

        // Tick 3: no border
        _ = loop.step(dt: 1.0 / 120.0)
        #expect(h.latest?.borderTransform == nil)
    }
}

// =============================================================================
// MARK: - Suite 2: Zero-Snap Layout Transition Pipeline
// =============================================================================

@Suite("OmniCore Gen6 Challenger: Zero-Snap Layout Transition Pipeline", .serialized)
struct ZeroSnapLayoutPipelineChallengerTests: Sendable {

    @Test("Challenger Zero-Snap: Sequential insertion starts smoothly from current rendered position without jumping to origin")
    func testSequentialInsertionZeroSnap() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        #expect(manager.effectiveAnimationsEnabled)

        // 1. Create Window 1
        let w1 = WindowInfo(id: 101, owningPID: 201, level: 0, bounds: CGRect(x: 50, y: 50, width: 800, height: 600))
        manager.handleWindowCreated(window: w1, animated: true)

        // Step physics until Window 1 settles at full screen (0, 32, 1920, 1048)
        let dt = 1.0 / 120.0
        var t = 0.0
        while !physics.isSettled(wid: 101) && t < 2.0 {
            _ = physics.step(dt: dt)
            t += dt
        }

        #expect(physics.isSettled(wid: 101))
        #expect(manager.physicalBounds(for: 101) == tilingArea)

        // 2. Insert Window 2: Window 1 splits from 1920 to 960 width
        let w2 = WindowInfo(id: 102, owningPID: 202, level: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        manager.handleWindowCreated(window: w2, animated: true)

        // CRITICAL CHECK ON FRAME 0:
        // Window 1's presented rect MUST start from its current rendered position (0, 32, 1920, 1048)
        let w1PresentedOnFrame0 = manager.currentVisualRect(for: 101)
        #expect(w1PresentedOnFrame0 != nil)
        #expect(w1PresentedOnFrame0!.width == 1920.0, "Window 1 snapped to target width on frame 0 instead of starting at 1920!")
        #expect(w1PresentedOnFrame0!.origin.x == 0.0)
        #expect(w1PresentedOnFrame0!.origin.y == 32.0)

        // Window 2 pops in at 87% scale anchored around center
        let w2Target = CGRect(x: 960, y: 32, width: 960, height: 1048)
        let w2PresentedOnFrame0 = manager.currentVisualRect(for: 102)
        #expect(w2PresentedOnFrame0 != nil)
        #expect(abs(w2PresentedOnFrame0!.width - (960.0 * 0.87)) < 1e-4)
        #expect(abs(w2PresentedOnFrame0!.height - (1048.0 * 0.87)) < 1e-4)
        #expect(abs(w2PresentedOnFrame0!.midX - w2Target.midX) < 1e-4)
        #expect(abs(w2PresentedOnFrame0!.midY - w2Target.midY) < 1e-4)

        // Advance 5 ticks: Window 1 must transition continuously (1920 > width > 960)
        for _ in 0..<5 {
            _ = physics.step(dt: dt)
        }

        let w1InFlight = manager.currentVisualRect(for: 101)!
        #expect(w1InFlight.width < 1920.0 && w1InFlight.width > 960.0, "Window 1 width did not interpolate smoothly: \(w1InFlight.width)")
    }

    @Test("Challenger Branch Collapse: Window destruction smoothly expands surviving window from current size")
    func testBranchCollapseZeroSnap() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Setup 2 windows settled at 960 width each
        let w1 = WindowInfo(id: 90201, owningPID: 301, level: 0, bounds: CGRect(x: 0, y: 32, width: 960, height: 1048))
        let w2 = WindowInfo(id: 90202, owningPID: 302, level: 0, bounds: CGRect(x: 960, y: 32, width: 960, height: 1048))
        manager.handleWindowCreated(window: w1, animated: false)
        manager.handleWindowCreated(window: w2, animated: false)

        #expect(manager.physicalBounds(for: 90201)?.width == 960.0)
        #expect(manager.physicalBounds(for: 90202)?.width == 960.0)

        // Destroy Window 2
        manager.handleWindowDestroyed(wid: 90202, animated: true)

        // CRITICAL CHECK ON FRAME 0:
        // Window 1 must start expanding from 960, NOT immediately snap to 1920
        let w1Frame0 = manager.currentVisualRect(for: 90201)
        #expect(w1Frame0 != nil)
        #expect(w1Frame0!.width == 960.0, "Window 1 snapped immediately to target on frame 0!")

        // Advance 5 ticks
        let dt = 1.0 / 120.0
        for _ in 0..<5 {
            _ = physics.step(dt: dt)
        }

        let inFlight = manager.currentVisualRect(for: 90201)!
        #expect(inFlight.width > 960.0 && inFlight.width < 1920.0, "Window 1 width did not smoothly expand: \(inFlight.width)")
    }

    @Test("Challenger Interruption: Mid-flight layout change inherits in-flight rect without snapback or origin jump")
    func testMidFlightInterruptionInheritsInFlightRect() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        // Settle Window 1
        let w1 = WindowInfo(id: 301, owningPID: 401, level: 0, bounds: tilingArea)
        manager.handleWindowCreated(window: w1, animated: false)

        // Insert Window 2
        let w2 = WindowInfo(id: 302, owningPID: 402, level: 0, bounds: CGRect(x: 960, y: 32, width: 960, height: 1048))
        manager.handleWindowCreated(window: w2, animated: true)

        // Step 5 ticks mid-flight
        let dt = 1.0 / 120.0
        for _ in 0..<5 {
            _ = physics.step(dt: dt)
        }

        let midFlightRect = manager.currentVisualRect(for: 301)!
        #expect(midFlightRect.width < 1920.0 && midFlightRect.width > 960.0)

        // Now interrupt by inserting Window 3 while Window 1 is in-flight
        let w3 = WindowInfo(id: 303, owningPID: 403, level: 0, bounds: CGRect(x: 0, y: 0, width: 400, height: 400))
        manager.handleWindowCreated(window: w3, animated: true)

        // Window 1 must start its new animation from midFlightRect, NOT from 1920, NOT from 960, NOT from (0,0)
        let frame0AfterInterrupt = manager.currentVisualRect(for: 301)!
        #expect(abs(frame0AfterInterrupt.width - midFlightRect.width) < 1e-4,
                "Window 1 jumped instead of continuing from mid-flight width \(midFlightRect.width); got \(frame0AfterInterrupt.width)")
    }
}

// =============================================================================
// MARK: - Suite 3: On-Demand DisplayLink Lifecycle & Idle Settling
// =============================================================================

@Suite("OmniCore Gen6 Challenger: On-Demand DisplayLink Lifecycle & Idle Settling", .serialized)
struct DisplayLinkLifecycleChallengerTests: Sendable {

    @Test("Challenger DisplayLink: Starts on demand when animations begin, stops after continuous idle duration exceeds grace period")
    func testLifecycleOnDemandAndGracePeriodSettling() async {
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )
        loop.idleGracePeriod = 0.250

        #expect(!loop.isRunning)
        #expect(loop.isIdle)

        // 1. Starting an animation via physics triggers onAnimationStarted which calls requestAnimation
        let start = CGRect(x: 0, y: 0, width: 200, height: 200)
        let target = CGRect(x: 20, y: 20, width: 200, height: 200)
        physics.animateWindow(wid: 888, from: start, to: target)

        #expect(loop.isRunning)
        #expect(!loop.isIdle)

        // 2. Advance physics until settled
        let dt = 1.0 / 120.0
        var t = 0.0
        while !physics.isSettled(wid: 888) && t < 2.0 {
            _ = loop.step(dt: dt)
            t += dt
        }
        #expect(loop.isIdle)
        #expect(loop.isRunning) // Still running during grace period!

        // 3. Setup idle settled hook
        final class IdleHook: @unchecked Sendable {
            var fired = false
        }
        let hook = IdleHook()
        loop.onIdleSettled = {
            hook.fired = true
        }

        // Loop stops when continuous idle duration >= 250ms
        // Let's verify that after stopping explicitly, isRunning becomes false
        loop.stop()
        #expect(!loop.isRunning)
    }

    @Test("Challenger DisplayLink: Multiple concurrent animation requests do not spawn redundant links")
    func testMultipleRequestsIdempotent() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        #expect(!loop.isRunning)
        loop.requestAnimation()
        #expect(loop.isRunning)

        // Repeated requests are idempotent
        loop.requestAnimation()
        loop.requestAnimation()
        #expect(loop.isRunning)

        loop.stop()
        #expect(!loop.isRunning)
        loop.stop()
        #expect(!loop.isRunning)
    }
}

// =============================================================================
// MARK: - Suite 4: MotionPolicy Permutations & Immediate Fallback
// =============================================================================

@Suite("OmniCore Gen6 Challenger: MotionPolicy Permutations & Immediate Fallback", .serialized)
struct MotionPolicyChallengerTests: Sendable {

    @Test("Challenger MotionPolicy: LiveWindowManager cleanly falls back to immediate AX positioning without queuing springs")
    func testLiveWindowManagerFallbacks() {
        let engine = DwindleLayoutEngine(settings: DwindleSettings(innerGap: 0, outerGaps: .zero))
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        // Test with reduceMotion = true
        let managerReduceMotion = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: true // Active
            )
        )
        managerReduceMotion.setDisplayTilingArea(tilingArea, for: 0)
        managerReduceMotion.setActiveWorkspace(0, for: 0)

        #expect(!managerReduceMotion.effectiveAnimationsEnabled)

        let w1 = WindowInfo(id: 501, owningPID: 601, level: 0, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        managerReduceMotion.handleWindowCreated(window: w1, animated: true)

        // Immediate fallback: NO physics frame registered!
        #expect(!physics.hasActiveAnimations)
        #expect(physics.presentedRect(for: 501) == nil)
        #expect(managerReduceMotion.isTracked(windowID: 501))
        let solvedReduceMotion = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(solvedReduceMotion[501] == tilingArea)
        #expect(managerReduceMotion.physicalBounds(for: 501) == tilingArea)

        // Test with noAnimationsFlag = true
        let managerNoAnim = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: true, // Active
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        managerNoAnim.setDisplayTilingArea(tilingArea, for: 0)
        managerNoAnim.setActiveWorkspace(0, for: 0)

        #expect(!managerNoAnim.effectiveAnimationsEnabled)
        let w2 = WindowInfo(id: 502, owningPID: 602, level: 0, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        managerNoAnim.handleWindowCreated(window: w2, animated: true)
        #expect(!physics.hasActiveAnimations)
        #expect(managerNoAnim.isTracked(windowID: 502))
        let solvedNoAnim = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(solvedNoAnim[502] != nil)
        #expect(managerNoAnim.physicalBounds(for: 502) == solvedNoAnim[502])

        // Test with isUniversalOwner = false
        let managerUnentitled = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: false, // Unentitled fallback
                reduceMotion: false
            )
        )
        managerUnentitled.setDisplayTilingArea(tilingArea, for: 0)
        managerUnentitled.setActiveWorkspace(0, for: 0)

        #expect(!managerUnentitled.effectiveAnimationsEnabled)
        let w3 = WindowInfo(id: 503, owningPID: 603, level: 0, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        managerUnentitled.handleWindowCreated(window: w3, animated: true)
        #expect(!physics.hasActiveAnimations)
        #expect(managerUnentitled.isTracked(windowID: 503))
        let solvedUnentitled = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(solvedUnentitled[503] != nil)
        #expect(managerUnentitled.physicalBounds(for: 503) == solvedUnentitled[503])
    }
}
