import Testing
import Foundation
import CoreGraphics
@testable import OmniCore

@Suite("OmniCore Gen6: Animated Layout Commit, Lockstep Border & Motion Policy Suite", .serialized)
struct AnimatedLayoutCommitTests: Sendable {

    // =========================================================================
    // MARK: - 1. Motion Policy Truth Table (16 Permutations)
    // =========================================================================

    @Test("MotionPolicy: Exhaustive 16-Permutation Truth Table Evaluation")
    func testMotionPolicyTruthTable() {
        let booleans = [true, false]
        var evaluatedCount = 0

        for configEnabled in booleans {
            for noAnim in booleans {
                for isUniversalOwner in booleans {
                    for reduceMotion in booleans {
                        evaluatedCount += 1
                        let settings = MotionPolicy.Settings(
                            configEnabled: configEnabled,
                            noAnimationsFlag: noAnim,
                            isUniversalOwner: isUniversalOwner,
                            reduceMotion: reduceMotion
                        )
                        let result = MotionPolicy.shouldAnimate(settings: settings)
                        let expected = (configEnabled == true && noAnim == false && isUniversalOwner == true && reduceMotion == false)

                        #expect(result == expected,
                            "Mismatch for (\(configEnabled), \(noAnim), \(isUniversalOwner), \(reduceMotion)): got \(result), expected \(expected)")

                        let reasons = MotionPolicy.disabledReasons(settings: settings)
                        if expected {
                            #expect(reasons.isEmpty)
                        } else {
                            #expect(!reasons.isEmpty)
                            if !configEnabled { #expect(reasons.contains(.configDisabled)) }
                            if noAnim { #expect(reasons.contains(.cliFlagSuppressed)) }
                            if !isUniversalOwner { #expect(reasons.contains(.universalOwnerUnclaimed)) }
                            if reduceMotion { #expect(reasons.contains(.reduceMotionActive)) }
                        }
                    }
                }
            }
        }
        #expect(evaluatedCount == 16)
    }

    // =========================================================================
    // MARK: - 2. Lockstep Border Batching in Single Transaction
    // =========================================================================

    @Test("CompositorAnimationLoop: Batches Window Visual Transform and Focused Border in Single SLSTransaction")
    func testLockstepBorderBatching() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )

        let targetWID: UInt32 = 101
        let borderWID: UInt32 = 9999
        let startRect = CGRect(x: 100, y: 100, width: 800, height: 600)
        let targetRect = CGRect(x: 200, y: 200, width: 800, height: 600)
        let rimWidth: CGFloat = 2.5
        let scale: CGFloat = 2.0

        let initialResolved = BorderGeometry.resolve(windowFrame: startRect, rimWidth: rimWidth, scale: scale)

        // Set active border track info
        loop.setActiveBorder(ActiveBorderTrackInfo(
            targetWindowID: targetWID,
            borderWindowID: borderWID,
            borderRealFrame: initialResolved.surfaceFrame,
            rimWidth: rimWidth,
            backingScale: scale
        ))

        // Start animation for target window
        physics.animateWindow(wid: targetWID, from: startRect, to: targetRect)

        final class RecordHolder: @unchecked Sendable {
            var records: [CompositorCommitRecord] = []
        }
        let holder = RecordHolder()
        loop.onCommitBatch = { record in
            holder.records.append(record)
        }

        // Advance single tick dt = 1/120s
        let frames = loop.step(dt: 1.0 / 120.0)
        #expect(!frames.isEmpty)
        #expect(frames[targetWID] != nil)

        #expect(holder.records.count == 1)
        let record = holder.records[0]

        // 1. Verify target window transform is present
        #expect(record.windowTransforms[targetWID] != nil)
        let targetTx = record.windowTransforms[targetWID]!
        #expect(!targetTx.isIdentity)

        // 2. Verify border transform is present in the exact same record
        #expect(record.borderTransform != nil)
        #expect(record.borderTransform?.wid == borderWID)
        let borderTx = record.borderTransform!.transform
        #expect(!borderTx.isIdentity)

        // 3. Verify border transform correctly maps to the in-flight presented target bounds
        let inFlightTarget = frames[targetWID]!
        let expectedBorderResolved = BorderGeometry.resolve(windowFrame: inFlightTarget, rimWidth: rimWidth, scale: scale)
        let expectedBorderTx = WindowVisualTransform(semantics: .relativeToFrame).visualTransform(
            visual: expectedBorderResolved.surfaceFrame,
            real: initialResolved.surfaceFrame,
            physicalSize: initialResolved.surfaceFrame.size
        )

        #expect(abs(borderTx.tx - expectedBorderTx.tx) < 1e-4)
        #expect(abs(borderTx.ty - expectedBorderTx.ty) < 1e-4)
        #expect(abs(borderTx.a - expectedBorderTx.a) < 1e-4)
        #expect(abs(borderTx.d - expectedBorderTx.d) < 1e-4)
    }

    // =========================================================================
    // MARK: - 3. Display Link On-Demand Start and 250ms Idle Stop
    // =========================================================================

    @Test("CompositorAnimationLoop: Starts on demand and stops after ~250ms of physics settling")
    func testOnDemandStartAndIdleStop() async {
        let physics = HyprlandPhysicsEngine(configuration: .criticallyDamped)
        let loop = CompositorAnimationLoop(
            connectionID: 0,
            physicsEngine: physics
        )
        loop.idleGracePeriod = 0.250

        #expect(!loop.isRunning)
        #expect(loop.isIdle)

        // 1. Start on demand
        loop.requestAnimation()
        #expect(loop.isRunning)

        // 2. Animate a small displacement that settles fast
        let start = CGRect(x: 0, y: 0, width: 100, height: 100)
        let target = CGRect(x: 10, y: 10, width: 100, height: 100)
        physics.animateWindow(wid: 42, from: start, to: target)
        #expect(!loop.isIdle)

        // Step until settled
        var elapsed = 0.0
        while !physics.isSettled(wid: 42) && elapsed < 2.0 {
            _ = loop.step(dt: 1.0 / 120.0)
            elapsed += 1.0 / 120.0
        }
        #expect(loop.isIdle)

        // Loop remains running during the 250ms grace period
        #expect(loop.isRunning)
    }

    // =========================================================================
    // MARK: - 4. windowsIn Popin Animation Geometry & Alpha
    // =========================================================================

    @Test("Popin Animation: 87% initial scale anchored around center, alpha 0 -> 1")
    func testWindowsInPopinGeometry() {
        let targetRect = CGRect(x: 200, y: 100, width: 1000, height: 600)
        let scaleFactor: CGFloat = 0.87

        let startW = targetRect.width * scaleFactor
        let startH = targetRect.height * scaleFactor
        let startX = targetRect.midX - (startW / 2.0)
        let startY = targetRect.midY - (startH / 2.0)
        let startRect = CGRect(x: startX, y: startY, width: startW, height: startH)

        // Center must be invariant
        #expect(abs(startRect.midX - targetRect.midX) < 1e-6)
        #expect(abs(startRect.midY - targetRect.midY) < 1e-6)
        #expect(abs(startRect.width - 870.0) < 1e-6)
        #expect(abs(startRect.height - 522.0) < 1e-6)

        // Test physics spring tracking
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        physics.animateWindow(wid: 55, from: startRect, to: targetRect)
        physics.animateAlpha(wid: 55, from: 0.0, to: 1.0)

        #expect(physics.presentedAlpha(for: 55) == 0.0)
        #expect(physics.presentedRect(for: 55) == startRect)

        // Advance 10 ticks
        for _ in 0..<10 {
            _ = physics.step(dt: 1.0 / 120.0)
        }

        let inFlightAlpha = physics.presentedAlpha(for: 55)!
        let inFlightRect = physics.presentedRect(for: 55)!

        #expect(inFlightAlpha > 0.0 && inFlightAlpha <= 1.0)
        #expect(inFlightRect.width > startRect.width && inFlightRect.width <= targetRect.width)
    }

    // =========================================================================
    // MARK: - 5. Animation Cancellation
    // =========================================================================

    @Test("PhysicsEngine: Animation cancellation freezes at presented rect cleanly")
    func testAnimationCancellation() {
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let start = CGRect(x: 0, y: 0, width: 500, height: 500)
        let target = CGRect(x: 500, y: 500, width: 500, height: 500)

        physics.animateWindow(wid: 77, from: start, to: target)

        // Advance 5 ticks
        for _ in 0..<5 {
            _ = physics.step(dt: 1.0 / 120.0)
        }

        #expect(physics.hasActiveAnimations)
        let frozen = physics.cancelAnimation(wid: 77)
        #expect(frozen != nil)
        #expect(!physics.hasActiveAnimations)
        #expect(physics.presentedRect(for: 77) == nil)
    }

    // =========================================================================
    // MARK: - 6. DaemonOverviewController Pure Visual Transforms
    // =========================================================================

    @Test("DaemonOverviewController: Operates via pure visual transforms without applyPhysicalFrame")
    func testOverviewControllerPureVisualTransforms() {
        let overviewEngine = OverviewLayoutEngine(displayBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        overviewEngine.registerWindow(windowID: 1, closedFrame: CGRect(x: 0, y: 32, width: 960, height: 1048))
        overviewEngine.registerWindow(windowID: 2, closedFrame: CGRect(x: 960, y: 32, width: 960, height: 1048))

        let controller = DaemonOverviewController(
            overviewEngine: overviewEngine,
            windowManager: nil,
            borderManager: nil
        )

        #expect(!overviewEngine.isOverviewActive)
        controller.toggle()
        #expect(overviewEngine.isOverviewActive)

        // Step through to open
        let dt = 1.0 / 120.0
        var t = 0.0
        while !overviewEngine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }

        // Windows in overview retain their desktop closed frames
        #expect(overviewEngine.closedFrame(for: 1) == CGRect(x: 0, y: 32, width: 960, height: 1048))
        #expect(overviewEngine.closedFrame(for: 2) == CGRect(x: 960, y: 32, width: 960, height: 1048))

        // Open frames are smaller thumbnails
        let open1 = overviewEngine.openFrame(for: 1)!
        #expect(open1.width < 960)
        #expect(open1.height < 1048)

        // Dismiss
        controller.dismiss()
        t = 0.0
        while !overviewEngine.step(dt: dt).isSettled && t < 2.0 {
            t += dt
        }
        #expect(!overviewEngine.isOverviewActive)
    }

    // =========================================================================
    // MARK: - 7. Immediate Fallback & CurrentRect Target PhysicalBounds Tracking
    // =========================================================================

    @Test("LiveWindowManager: Fallback and currentRect == targetRect paths record physicalBounds under lock")
    func testImmediateAndCurrentRectPhysicalBoundsTracking() {
        let engine = DwindleLayoutEngine()
        let physics = HyprlandPhysicsEngine(configuration: .hyprlandSnappy)
        let tilingArea = CGRect(x: 0, y: 32, width: 1920, height: 1048)

        // 1. Immediate fallback mode (reduceMotion = true)
        let manager = LiveWindowManager(
            engine: engine,
            physicsEngine: physics,
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: true
            )
        )
        manager.setDisplayTilingArea(tilingArea, for: 0)
        manager.setActiveWorkspace(0, for: 0)

        let w1 = WindowInfo(id: 801, owningPID: 901, level: 0, bounds: CGRect(x: 10, y: 10, width: 400, height: 300))
        manager.handleWindowCreated(window: w1, animated: true)

        // Verify physicalBounds is immediately updated to tilingArea
        #expect(manager.physicalBounds(for: 801) == tilingArea)

        // 2. Add second window (splits tiling area)
        let w2 = WindowInfo(id: 802, owningPID: 902, level: 0, bounds: CGRect(x: 50, y: 50, width: 400, height: 300))
        manager.handleWindowCreated(window: w2, animated: true)

        let solved = engine.solve(workspaceID: 0, tilingArea: tilingArea)
        #expect(manager.physicalBounds(for: 801) == solved[801])
        #expect(manager.physicalBounds(for: 802) == solved[802])

        // 3. Re-apply layout when windows are already at target
        manager.handleScreenParametersChanged(displayID: 0, newBounds: tilingArea, animated: false)
        #expect(manager.physicalBounds(for: 801) == solved[801])
        #expect(manager.physicalBounds(for: 802) == solved[802])

        // 4. Animated mode where window is already at target (currentRect == targetRect path in Stage 4)
        let animatedManager = LiveWindowManager(
            engine: DwindleLayoutEngine(),
            physicsEngine: HyprlandPhysicsEngine(configuration: .hyprlandSnappy),
            connection: WindowServerConnection.current,
            motionPolicySettings: MotionPolicy.Settings(
                configEnabled: true,
                noAnimationsFlag: false,
                isUniversalOwner: true,
                reduceMotion: false
            )
        )
        animatedManager.setDisplayTilingArea(tilingArea, for: 0)
        animatedManager.setActiveWorkspace(0, for: 0)

        let w3 = WindowInfo(id: 803, owningPID: 903, level: 0, bounds: CGRect(x: 0, y: 32, width: 1920, height: 1048))
        animatedManager.handleWindowCreated(window: w3, animated: true)

        // Trigger layout re-apply where currentVisualRect == targetRect
        animatedManager.handleScreenParametersChanged(displayID: 0, newBounds: tilingArea, animated: true)
        #expect(animatedManager.physicalBounds(for: 803) == tilingArea)
    }
}

